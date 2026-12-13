#!/usr/bin/env bash
# One-screen report: API up? which model and profile? GPU / RAM / disk / logs.
set -uo pipefail
cd "$(dirname "$0")/.." && source ./config.env
BASE="http://${HOST}:${PORT}"

if MODELS=$(curl -sf -m 3 "$BASE/v1/models" -H "Authorization: Bearer ${API_KEY}" 2>/dev/null); then
  echo "API:       UP   $BASE/v1"
  printf '%s' "$MODELS" | python3 -c '
import json, sys
for d in json.load(sys.stdin).get("data", []):
    print("model:    ", d.get("id"), "| ctx:", d.get("context_length"), "| status:", d.get("status"))
' 2>/dev/null || echo "model:     (unparsed model list)"
else
  echo "API:       down (tmux session 'basalt' holds the server; log: $TMUX_LOG_DIR/basalt.log)"
fi
if HEALTH=$(curl -s -m 3 "$BASE/health" 2>/dev/null) && [ -n "$HEALTH" ]; then
  echo "health:    $(printf '%s' "$HEALTH" | python3 -c '
import json, sys
d = json.load(sys.stdin)
print({k: d[k] for k in ("loaded", "load", "version") if k in d} or "no loaded/load/version fields")
' 2>/dev/null || printf '%s' "$HEALTH" | head -c 200)"
fi
# The server's command lines: the launcher's and the Python server it starts, both carrying the config path.
server_cmd() { { pgrep -af -- "$BASALT_DIR/bin/basalt serve"; pgrep -af -- "$CONFIG_DIR/basalt_config.json"; } 2>/dev/null | sort -u; }
if server_cmd | grep -q -- '--vram-reserve-mib'; then
  echo "profile:   emu16 (sized for a 16 GB card)"
elif [ -n "$(server_cmd)" ]; then
  echo "profile:   native"
fi
echo "tmux:      $(tmux ls 2>/dev/null | tr '\n' ' ' || echo 'no sessions')"
echo "GPU:       $(nvidia-smi --query-gpu=memory.used,memory.total,power.limit,temperature.gpu --format=csv,noheader)"
awk '/^anon /{printf "RAM anon:  %.1f GB\n", $2/1e9}' /sys/fs/cgroup/memory.stat 2>/dev/null || true
echo "Disk:      $(df -h "$HOME" | tail -1 | awk '{print $3" used / "$4" free"}')"
ENGINE_LOG=$(ls -t "$HOME"/.cache/basalt/*/engine.log 2>/dev/null | head -1)
[ -n "$ENGINE_LOG" ] && echo "engine log: $ENGINE_LOG"
[ -f "$TMUX_LOG_DIR/basalt.log" ] && { echo "server log (last 3):"; tail -3 "$TMUX_LOG_DIR/basalt.log" | sed 's/^/  /'; }
exit 0
