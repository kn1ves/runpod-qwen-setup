#!/usr/bin/env bash
# Launches Strata inside a tmux session (name: strata) and waits until the API answers.
# First launch downloads the GPU engine and prepares ~21 GB of model data (trunk),
# so it can take 10-30 minutes. Logs to $TMUX_LOG_DIR/strata.log.
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env
export PATH="$HOME/.local/bin:$PATH"

command -v strata >/dev/null 2>&1 || { echo "strata missing — run 'make engines'" >&2; exit 1; }
command -v tmux  >/dev/null 2>&1 || { echo "tmux missing — run 'make deps'" >&2; exit 1; }

if ss -tln 2>/dev/null | grep -q ":${PORT} "; then
  echo "port ${PORT} is already listening — an engine may already be up ('make status')." >&2
  exit 1
fi
GPU_USED=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits)
if [ "${GPU_USED:-0}" -gt 2000 ]; then
  echo "GPU holds ${GPU_USED} MiB — another engine is loaded. One engine at a time; 'make stop' first." >&2
  exit 1
fi
FREE_GB=$(df --output=avail -BG / | tail -1 | tr -dc '0-9')
if [ "$FREE_GB" -lt "$MIN_FREE_GB" ]; then
  echo "Only ${FREE_GB} GB free (< ${MIN_FREE_GB}). First launch writes ~21 GB of prepared files." >&2
  exit 1
fi
if [ "$FREE_GB" -lt 30 ]; then
  echo "WARN: ${FREE_GB} GB free is tight for first launch (~21 GB prepared trunk)." >&2
fi

LOG="$TMUX_LOG_DIR/strata.log"
tmux kill-session -t strata 2>/dev/null || true
CMD="export PATH=\"\$HOME/.local/bin:\$PATH\"; strata launch \
  --model-path '$QUANT_DIR' --model '$MODEL_SIZE' --family '$FAMILY' \
  --context '$CONTEXT' --kv int8 --mtp on --drafting mtp \
  --vision off --parallel 1 --no-tui \
  --access local --port '$PORT' --api-key '$API_KEY' \
  > '$LOG' 2>&1; echo STRATA_EXIT:\$? >> '$LOG'"
tmux new-session -d -s strata "$CMD"
echo "launched in tmux session 'strata'; log: $LOG"

WAIT="${WAIT_TIMEOUT_SECS:-1800}"; i=0
while [ "$i" -lt "$WAIT" ]; do
  sleep 15; i=$((i + 15))
  if curl -sf -m 3 "http://127.0.0.1:${PORT}/v1/models" \
       -H "Authorization: Bearer ${API_KEY}" >/dev/null 2>&1; then
    echo "READY: http://127.0.0.1:${PORT}/v1 (after ${i}s)"
    tail -3 "$LOG"
    exit 0
  fi
  if grep -q '^STRATA_EXIT:' "$LOG" 2>/dev/null; then
    CODE=$(sed -n 's/^STRATA_EXIT:\([0-9]*\)$/\1/p' "$LOG" | tail -1)
    if [ "$CODE" != "0" ]; then
      echo "launch failed (exit $CODE):" >&2; tail -8 "$LOG" >&2; exit "$CODE"
    fi
    # daemonized but API not answering yet — keep waiting
  fi
  if [ $((i % 60)) -eq 0 ]; then
    printf '%5ds  %-70s  free: %s\n' "$i" "$(tail -1 "$LOG" | cut -c1-70)" \
      "$(df --output=avail -BG / | tail -1 | tr -d ' ')"
  fi
done
echo "timed out after ${WAIT}s — check $LOG and 'make status'" >&2
exit 1
