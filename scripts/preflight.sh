#!/usr/bin/env bash
# Read-only checks. Run before anything is installed or downloaded.
# The Basalt gates follow upstream's platform notes for the v0.7.x release archives: Blackwell
# sm_120, driver R580+, glibc >= 2.38 with GLIBCXX_3.4.32, cuBLAS 13, Python >= 3.12.
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env

fail() { echo "FAIL: $*" >&2; exit 1; }
warn() { echo "WARN: $*" >&2; }
ok()   { echo "  ok: $*"; }
gq()   { nvidia-smi --query-gpu="$1" --format=csv,noheader 2>/dev/null | head -1 || true; }
# at_least HAVE NEED — true when HAVE sorts at or after NEED as a version
at_least() { [ -n "$1" ] && [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | sed -n 2p)" = "$1" ]; }

# --- GPU and driver (the driver belongs to the pod's host: it cannot be changed from inside) ---
command -v nvidia-smi >/dev/null 2>&1 || fail "nvidia-smi not found — no GPU driver on this machine?"
GPU_NAME=$(gq name); GPU_TOTAL_MIB=$(gq memory.total); GPU_USED_MIB=$(gq memory.used)
DRIVER=$(gq driver_version); COMPUTE_CAP=$(gq compute_cap)
[ -n "$GPU_TOTAL_MIB" ] || fail "nvidia-smi did not answer the memory.total query."
echo "GPU:        $GPU_NAME — ${GPU_TOTAL_MIB} MiB, compute capability ${COMPUTE_CAP:-unknown}, driver ${DRIVER:-unknown}"
echo "Power/PCIe: $(nvidia-smi --query-gpu=power.limit,pcie.link.gen.max,pcie.link.width.current,pcie.link.width.max --format=csv,noheader 2>/dev/null | head -1 || true)  (power.limit W, pcie gen max, width current/max)"

case "$COMPUTE_CAP" in
  12.0) ok "Blackwell sm_120 — the architecture Basalt is built for" ;;
  "")   fail "Could not read the compute capability. Basalt needs a Blackwell card (sm_120)." ;;
  *)    fail "Compute capability $COMPUTE_CAP: Basalt runs on Blackwell sm_120 only." ;;
esac
case "$DRIVER" in ""|*[!0-9.]*) fail "Unreadable driver version '$DRIVER'." ;; esac
at_least "$DRIVER" 580 || fail "Driver $DRIVER is older than the R580 branch Basalt needs. The driver belongs to the pod's host — terminate and pick another host or template."
if [ "${DRIVER%%.*}" = "615" ] && ! at_least "$DRIVER" 615.71.09; then
  fail "Driver $DRIVER: upstream's platform notes say Linux 615 builds before 615.71.09 make every reply loop endlessly. Same remedy: another host."
fi
ok "driver $DRIVER (R580 or newer)"
[ "${GPU_USED_MIB:-0}" -le 2000 ] || warn "GPU already holds ${GPU_USED_MIB} MiB — an engine may be loaded (one-engine rule: 'make stop')."

# --- CPU and RAM (cgroup files, never nproc or free) ---
grep -qw avx2 /proc/cpuinfo || fail "No AVX2 flag in /proc/cpuinfo — Basalt's Linux x64 build needs it."
CPU_MAX=$(cat /sys/fs/cgroup/cpu.max 2>/dev/null || echo "unknown")
echo "cpu.max:    $CPU_MAX   ($(awk '{ if ($1 == "max") print "unlimited"; else printf "%.2f cores", $1 / $2 }' <<< "$CPU_MAX"); never trust nproc inside containers)"
MEM_MAX=$(cat /sys/fs/cgroup/memory.max 2>/dev/null || echo "unknown")
echo "memory.max: $MEM_MAX"
if [ "$MEM_MAX" != "unknown" ] && [ "$MEM_MAX" != "max" ]; then
  MEM_GIB=$(( MEM_MAX / 1024 / 1024 / 1024 ))
  echo "            ≈ ${MEM_GIB} GiB (judge pressure by anon in memory.stat, not memory.current)"
  [ "$MEM_GIB" -ge 24 ] || warn "Only ${MEM_GIB} GiB of RAM: --ple-io ram alone locks 10.73 GiB, and a 16 GB-sized run keeps the experts the card lacks in RAM."
fi

# --- User space the release archive needs ---
GLIBC=$(ldd --version 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+[[:space:]]*$' | tr -d '[:space:]' || true)
at_least "$GLIBC" 2.38 || fail "glibc ${GLIBC:-unknown} is older than 2.38: Basalt's prebuilt Linux archive will not start. Use a pod template on Ubuntu 24.04 (RunPod ships its CUDA 13.2 images on 24.04), or build Basalt from source (GCC 13+, CMake 3.24+)."
ok "glibc $GLIBC"
LIBSTDCXX=$(ldconfig -p 2>/dev/null | awk '/libstdc\+\+\.so\.6 /{print $NF; exit}' || true)
if [ -n "$LIBSTDCXX" ] && grep -aq 'GLIBCXX_3\.4\.32' "$LIBSTDCXX"; then
  ok "libstdc++ provides GLIBCXX_3.4.32 ($LIBSTDCXX)"
else
  fail "libstdc++ (${LIBSTDCXX:-not found}) does not provide GLIBCXX_3.4.32: same remedy as a glibc that is too old."
fi
if ldconfig -p 2>/dev/null | grep -qE 'libcublas(Lt)?\.so\.13'; then
  ok "cuBLAS 13 is on the loader's path"
elif ls /usr/local/cuda*/lib64/libcublas.so.13 >/dev/null 2>&1; then
  warn "cuBLAS 13 is in /usr/local/cuda*/lib64 but not on the loader's path — 'make engines' adds it to LD_LIBRARY_PATH in ~/.bashrc."
else
  warn "libcublas.so.13 not found — install the CUDA 13 cuBLAS package; 'bin/basalt doctor' names what is missing and its fix."
fi
PYV=$(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null || true)
at_least "$PYV" 3.12 || warn "python3 is ${PYV:-missing}; Basalt's server needs 3.12+ ('make engines' looks for python3.12)."

# --- Disk: the pack alone is 34.4 GB; an installed one only needs headroom ---
DISK_AVAIL_GB=$(( $(df --output=avail -B1 "$HOME" | tail -1) / 1000000000 ))
PACK_PRESENT=no
if [ -f "$PACK_PATH" ] && [ "$(stat -c %s "$PACK_PATH" 2>/dev/null || echo 0)" = "$PACK_BYTES" ]; then PACK_PRESENT=yes; fi
NEED_GB="$MIN_FREE_SETUP_GB"; [ "$PACK_PRESENT" = yes ] && NEED_GB="$MIN_FREE_GB"
echo "Disk free:  ${DISK_AVAIL_GB} GB under $HOME (pack present: $PACK_PRESENT, needs ${NEED_GB} GB)"
[ "$DISK_AVAIL_GB" -ge "$NEED_GB" ] || fail "Need >= ${NEED_GB} GB free ($([ "$PACK_PRESENT" = yes ] && echo 'headroom' || echo 'a 34.4 GB pack plus room')). Have ${DISK_AVAIL_GB} GB."

# --- Port and tools ---
ss -tln 2>/dev/null | grep -qE "[:.]${PORT}[[:space:]]" && fail "port ${PORT} is already listening — find its owner (ss -tlnp) or change PORT in config.env."
command -v tmux >/dev/null 2>&1 || warn "tmux is missing — 'make deps' installs it."
echo "Preflight OK."
