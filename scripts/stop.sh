#!/usr/bin/env bash
# Stops the Basalt server and confirms the GPU is released. Safe to run when nothing is up.
# Interrupts first (the server saves what it means to save), then terminates, and never signals
# the shell that called it.
set -uo pipefail
cd "$(dirname "$0")/.." && source ./config.env

SERVER="$BASALT_DIR/bin/basalt serve"
# The server is the launcher (bin/basalt serve) or the Python it starts; both carry the config path.
CONFIG_ARG="$CONFIG_DIR/basalt_config.json"
# PIDs matching a pattern, minus this script and every shell above it.
OWN=$$
mine() { local p=$OWN; while [ "$p" -gt 1 ]; do echo "$p"; p=$(awk '{print $4}' "/proc/$p/stat" 2>/dev/null || echo 1); done; }
others() { pgrep -f -- "$1" | grep -vxFf <(mine) || true; }
server_pids() { { others "$SERVER"; others "$CONFIG_ARG"; } | sort -u | grep -x '[0-9]*' || true; }
server_alive() { [ -n "$(server_pids)" ]; }
signal_pids() { local pids=$2; [ -n "$pids" ] && kill -"$1" $(echo $pids) 2>/dev/null; }

if ! server_alive; then
  echo "no basalt server process is running"
else
  if tmux has-session -t basalt 2>/dev/null; then
    tmux send-keys -t basalt C-c
    for _ in $(seq 1 20); do server_alive || break; sleep 1; done
  fi
  if server_alive; then
    signal_pids TERM "$(server_pids)"
    for _ in $(seq 1 10); do server_alive || break; sleep 1; done
  fi
  server_alive && signal_pids KILL "$(server_pids)"
fi
tmux kill-session -t basalt 2>/dev/null

# Anything else out of the install folder (an engine the server started, a bench) — reported, then stopped.
LEFT=$(others "$BASALT_DIR/")
if [ -n "$LEFT" ]; then
  echo "still running from $BASALT_DIR:"; ps -o pid,etimes,cmd -p $(echo $LEFT) 2>/dev/null
  signal_pids KILL "$LEFT"
fi

for _ in $(seq 1 20); do
  GPU_USED=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | head -1)
  [ "${GPU_USED:-0}" -le 2000 ] && break
  sleep 1
done
if [ "${GPU_USED:-0}" -le 2000 ]; then
  echo "stopped; GPU holds ${GPU_USED} MiB"
else
  echo "GPU still holds ${GPU_USED} MiB — something other than Basalt is using it (nvidia-smi)" >&2
  exit 1
fi
