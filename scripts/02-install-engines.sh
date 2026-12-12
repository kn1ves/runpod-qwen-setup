#!/usr/bin/env bash
# Strata (primary engine) + OpenCode. Skips anything already installed.
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env
export PATH="$HOME/.local/bin:$PATH"

if command -v strata >/dev/null 2>&1; then
  echo "strata already installed: $(strata --version 2>&1 | head -1)"
else
  echo "== installing Strata =="
  curl -fsSL --connect-timeout 15 --max-time 120 \
    https://github.com/Niko1221/Strata/releases/latest/download/install.sh -o /tmp/strata-install.sh
  sh /tmp/strata-install.sh
fi

if command -v opencode >/dev/null 2>&1; then
  echo "opencode already installed: $(command -v opencode)"
else
  echo "== installing OpenCode =="
  curl -fsSL https://opencode.ai/install | bash
fi

echo "== shell profile entries =="
grep -q 'STRATA_API_KEY' "$HOME/.bashrc" 2>/dev/null \
  || printf 'export STRATA_API_KEY=%s\n' "$API_KEY" >> "$HOME/.bashrc"
grep -q '\.local/bin' "$HOME/.bashrc" 2>/dev/null \
  || printf 'export PATH="%s/.local/bin:$PATH"\n' "$HOME" >> "$HOME/.bashrc"
echo "engines OK"
