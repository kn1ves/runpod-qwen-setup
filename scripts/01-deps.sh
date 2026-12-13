#!/usr/bin/env bash
# System packages + hf CLI. Idempotent; safe to re-run.
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env

echo "== apt (update first: fresh containers have empty package lists) =="
apt-get update -qq
apt-get install -y tmux curl ca-certificates git pciutils procps iproute2 \
  || apt-get install -y tmux curl ca-certificates git pciutils
# Basalt's server ships its own Python requirements in a venv; the venv module is the one apt piece it needs.
apt-get install -y python3-venv 2>/dev/null \
  || apt-get install -y python3.12-venv 2>/dev/null \
  || echo "NOTE: no python3-venv package installed — 'make engines' falls back to pip's virtualenv."

echo "== pip bootstrap (only if missing) =="
if ! python3 -m pip --version >/dev/null 2>&1; then
  python3 -m ensurepip --upgrade >/dev/null 2>&1 \
    || { curl -fsSL https://bootstrap.pypa.io/get-pip.py -o /tmp/get-pip.py \
         && python3 /tmp/get-pip.py -q --break-system-packages; }
fi

echo "== hf CLI (the 'cli' extra warning on hub >= 2.x is cosmetic) =="
python3 -m pip install -q --break-system-packages -U "huggingface_hub[cli]" \
  || python3 -m pip install -q -U "huggingface_hub[cli]"

export PATH="$HOME/.local/bin:$PATH"
command -v hf >/dev/null 2>&1 || [ -x "$HOME/.local/bin/hf" ] || { echo "hf not found" >&2; exit 1; }
echo "deps OK: hf=$(command -v hf || echo "$HOME/.local/bin/hf")"
