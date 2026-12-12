#!/usr/bin/env bash
# Read-only checks. Run before anything is installed or downloaded.
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env

fail() { echo "FAIL: $*" >&2; exit 1; }
warn() { echo "WARN: $*" >&2; }

command -v nvidia-smi >/dev/null 2>&1 || fail "nvidia-smi not found — no GPU driver on this machine?"
echo "GPU:        $(nvidia-smi --query-gpu=name,memory.total --format=csv,noheader)"
GPU_USED=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits)
if [ "$GPU_USED" -gt 2000 ]; then
  warn "GPU already holds ${GPU_USED} MiB — another engine may be loaded (one-engine rule)."
fi

MEM_MAX=$(cat /sys/fs/cgroup/memory.max 2>/dev/null || echo "unknown")
CPU_MAX=$(cat /sys/fs/cgroup/cpu.max 2>/dev/null || echo "unknown")
echo "memory.max: $MEM_MAX"
echo "cpu.max:    $CPU_MAX   (never trust free/nproc inside containers)"
if [ "$MEM_MAX" != "unknown" ] && [ "$MEM_MAX" != "max" ]; then
  MEM_GIB=$(( MEM_MAX / 1024 / 1024 / 1024 ))
  if [ "$MEM_GIB" -lt 30 ]; then
    warn "Only ${MEM_GIB} GiB RAM allowed by cgroup; this model wants ~22 GB anon. Context may need lowering."
  fi
fi

DISK_AVAIL_GB=$(df --output=avail -BG / | tail -1 | tr -dc '0-9')
echo "Disk free:  ${DISK_AVAIL_GB} GB"
if [ "$DISK_AVAIL_GB" -lt 55 ]; then
  fail "Need >= 55 GB free for the full setup (30 model + ~21 Strata prep + ~3 build + tools). Have ${DISK_AVAIL_GB} GB."
fi

command -v tmux >/dev/null 2>&1 || fail "tmux missing — install it (make deps does)."
echo "Preflight OK."
