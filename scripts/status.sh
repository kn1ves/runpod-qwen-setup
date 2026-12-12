#!/usr/bin/env bash
# One-screen report: API up? which model? GPU / RAM / disk.
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env

if curl -sf -m 3 "http://127.0.0.1:${PORT}/v1/models" -H "Authorization: Bearer ${API_KEY}" >/dev/null 2>&1; then
  echo "API:       UP   http://127.0.0.1:${PORT}/v1"
  curl -s "http://127.0.0.1:${PORT}/v1/models" -H "Authorization: Bearer ${API_KEY}" \
    | python3 -c 'import json,sys;d=json.load(sys.stdin)["data"][0];print("model:    ",d["id"],"| ctx:",d.get("context_length"))'
else
  echo "API:       down (tmux session 'strata' holds the launcher; log: $TMUX_LOG_DIR/strata.log)"
fi
echo "tmux:      $(tmux ls 2>/dev/null | tr '\n' ' ' || echo 'no sessions')"
echo "GPU:       $(nvidia-smi --query-gpu=memory.used,memory.total --format=csv,noheader)"
awk '/^anon /{printf "RAM anon:  %.1f GB\n", $2/1e9}' /sys/fs/cgroup/memory.stat 2>/dev/null || true
echo "Disk:      $(df -h / | tail -1 | awk '{print $3" used / "$4" free"}')"
