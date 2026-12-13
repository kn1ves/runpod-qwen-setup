#!/usr/bin/env bash
# Launches Basalt inside a tmux session (name: basalt) and waits until the model is loaded.
# Loading reads the 32 GiB pack into VRAM, so the first request waits a while. Logs to
# $TMUX_LOG_DIR/basalt.log; the engine's own log is under ~/.cache/basalt/<id>/engine.log
# (the server names the path at start).
#
# Profiles:
#   default           the card as it is (on a 32 GB card Basalt keeps every expert in VRAM)
#   EMU_16GB=1        "make emu": keep VRAM free so the engine sizes itself for a 16 GB card
#   EXTRA_FLAGS="..." further engine flags for one experiment, e.g. '--drafter mtp' or '--kv nvfp4'
#                     (the server itself refuses an unknown engine flag at start)
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env

die() { echo "ERROR: $*" >&2; exit 1; }
[ -x "$BASALT_DIR/bin/basalt" ] || die "basalt missing — run 'make engines'"
command -v tmux >/dev/null 2>&1 || die "tmux missing — run 'make deps'"
[ -f "$PACK_PATH" ] || die "pack missing — run 'make model'"
[ -f "$CONFIG_DIR/basalt_config.json" ] || die "config missing — run 'make config'"

if ss -tln 2>/dev/null | grep -qE "[:.]${PORT}[[:space:]]"; then
  die "port ${PORT} is already listening — an engine may be up ('make status', then 'make stop')."
fi
GPU_USED=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | head -1)
[ "${GPU_USED:-0}" -le 2000 ] || die "GPU holds ${GPU_USED} MiB — another engine is loaded. One engine at a time; 'make stop' first."
FREE_GB=$(( $(df --output=avail -B1 "$HOME" | tail -1) / 1000000000 ))
[ "$FREE_GB" -ge "$MIN_FREE_GB" ] || die "Only ${FREE_GB} GB free (< ${MIN_FREE_GB})."

# --- engine flags for this launch ---
ENGINE_FLAGS=()
PROFILE="native"
if [ "${EMU_16GB:-0}" = "1" ]; then
  GPU_TOTAL_MIB=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits | head -1)
  EMU_RESERVE=$(( GPU_TOTAL_MIB - EMU_CARD_MIB + EMU_RESERVE_MIB ))
  { [ "$EMU_RESERVE" -gt 0 ] && [ "$EMU_RESERVE" -lt "$GPU_TOTAL_MIB" ]; } \
    || die "emu: the card has ${GPU_TOTAL_MIB} MiB, so a ${EMU_CARD_MIB} MiB budget cannot be carved out"
  ENGINE_FLAGS+=(--vram-reserve-mib "$EMU_RESERVE")
  PROFILE="emu16 (--vram-reserve-mib $EMU_RESERVE: a ${EMU_CARD_MIB} MiB budget, the rest of the card kept free)"
fi
if [ -n "${EXTRA_FLAGS:-}" ]; then
  # shellcheck disable=SC2206  # word splitting is the point
  ENGINE_FLAGS+=($EXTRA_FLAGS)
fi

# --- gate: each engine flag we pass is one this build lists (--list-flags touches no GPU).
# The server makes the same check at start; this only catches a typo before a model load.
LIST_FLAGS="$BASALT_DIR/list-flags.txt"
[ -s "$LIST_FLAGS" ] || "$BASALT_DIR/bin/basalt" --list-flags > "$LIST_FLAGS" 2>&1 || true
KNOWN=$(tr '[:upper:]' '[:lower:]' < "$LIST_FLAGS" | tr -dc 'a-z0-9')
norm() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -dc 'a-z0-9'; }
check_flag() {
  local raw=$1 n s
  n=$(norm "${raw#--}")
  for s in $SERVER_FLAGS; do [ "$(norm "$s")" = "$n" ] && return 0; done
  case "$KNOWN" in *"$n"*) return 0 ;; esac
  die "flag '$raw' is not in this build's flag list (see $LIST_FLAGS). Nothing was launched."
}
SERVER_FLAGS="host port api-key api-key-file request-lines health-loading web-port max-running vision config"
if [ -n "$KNOWN" ]; then
  for f in --kv --max-context --ple-io ${ENGINE_FLAGS[@]+"${ENGINE_FLAGS[@]}"}; do
    case "$f" in --*) check_flag "$f" ;; esac
  done
else
  echo "WARN: --list-flags printed nothing; skipping the flag gate (the server checks flags at start)" >&2
fi

# --- launch ---
LOG="$TMUX_LOG_DIR/basalt.log"
[ -f "$LOG" ] && mv -f "$LOG" "$LOG.1"
Q() { printf "'%s' " "$@"; }
ARGS=(serve --config "$CONFIG_DIR/basalt_config.json" --api-key-file "$CONFIG_DIR/api-key" ${ENGINE_FLAGS[@]+"${ENGINE_FLAGS[@]}"})
CMD="export NO_COLOR=1; cd $(Q "$BASALT_DIR"); $(Q "$BASALT_DIR/bin/basalt") $(Q "${ARGS[@]}")> $(Q "$LOG") 2>&1; echo BASALT_EXIT:\$? >> $(Q "$LOG")"
tmux kill-session -t basalt 2>/dev/null || true
tmux new-session -d -s basalt "$CMD"
echo "launched in tmux session 'basalt' [$PROFILE]; log: $LOG"

# --- wait until /health reports loaded, or the server exits, or the timeout passes ---
BASE="http://${HOST}:${PORT}"
WAIT="${WAIT_TIMEOUT_SECS}"; i=0
while [ "$i" -lt "$WAIT" ]; do
  sleep 5; i=$((i + 5))
  HEALTH=$(curl -s -m 3 "$BASE/health" 2>/dev/null || true)
  if printf '%s' "$HEALTH" | grep -Eq '"loaded"[[:space:]]*:[[:space:]]*true'; then
    echo "READY: $BASE/v1 (after ${i}s)"
    echo "--- /v1/models ---"
    curl -s -m 10 "$BASE/v1/models" -H "Authorization: Bearer ${API_KEY}" 2>/dev/null | python3 -c '
import json, sys
for r in json.load(sys.stdin).get("data", []):
    print("model:", r.get("id"), "| context_length:", r.get("context_length"), "| status:", r.get("status"),
          "| reasoning efforts:", (r.get("reasoning") or {}).get("supported_efforts"))
' 2>/dev/null || echo "(no model list yet)"
    echo "--- GPU / RAM ---"
    nvidia-smi --query-gpu=memory.used,memory.total,power.limit --format=csv,noheader
    awk '/^anon /{printf "RAM anon:  %.1f GB\n", $2/1e9}' /sys/fs/cgroup/memory.stat
    echo "--- start-up log (first 40 lines) ---"
    head -40 "$LOG"
    [ "$PROFILE" = native ] || echo "emu16: expect the expert cache to hold only part of the 10,240 experts and VRAM in use well under 16 GB. If the log shows every expert in VRAM, the reserve did not bite — record it in context.md §8."
    exit 0
  fi
  if grep -q '^BASALT_EXIT:' "$LOG" 2>/dev/null; then
    CODE=$(sed -n 's/^BASALT_EXIT:\([0-9]*\).*$/\1/p' "$LOG" | tail -1)
    echo "server exited (code ${CODE:-?}) after ${i}s — last lines of $LOG:" >&2
    tail -15 "$LOG" >&2; exit 1
  fi
  if [ $((i % 30)) -eq 0 ]; then
    PCT=$(printf '%s' "$HEALTH" | sed -n 's/.*"percent"[[:space:]]*:[[:space:]]*\([0-9][0-9.]*\).*/\1/p')
    printf '%5ds  load: %s  %-60s\n' "$i" "${PCT:-?}%" "$(tail -1 "$LOG" 2>/dev/null | cut -c1-60)"
  fi
done
echo "timed out after ${WAIT}s — check $LOG and 'make status'" >&2
exit 1
