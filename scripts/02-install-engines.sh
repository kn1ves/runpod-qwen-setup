#!/usr/bin/env bash
# Basalt (engine + OpenAI/Anthropic-compatible server) and OpenCode. Skips anything already installed.
# Installs the prebuilt Linux release archive pinned in config.env and the Python environment the
# server needs inside its folder (.venv, which bin/basalt serve picks up by itself).
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env
export PATH="$HOME/.local/bin:$PATH"

BASE="basalt-v${BASALT_VERSION}-linux-x64"
ARCHIVE_URL="https://github.com/jesdga95/basalt/releases/download/v${BASALT_VERSION}/${BASE}.tar.gz"
STAMP="$BASALT_DIR/.pod-setup-version"

# The first Python of 3.12 or newer on the system, or nothing.
pick_python() {
  local c
  for c in python3.12 python3.13 python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 12) else 1)'; then
      echo "$c"; return 0
    fi
  done
  return 1
}

if [ -x "$BASALT_DIR/bin/basalt" ] && [ "$(cat "$STAMP" 2>/dev/null || true)" = "$BASALT_VERSION" ]; then
  echo "basalt already installed: $BASALT_DIR"
else
  echo "== downloading Basalt $BASALT_VERSION =="
  TMP=$(mktemp -d)
  curl -fL --retry 5 --retry-delay 5 --connect-timeout 20 -o "$TMP/$BASE.tar.gz" "$ARCHIVE_URL"
  echo "$BASALT_ARCHIVE_SHA256  $TMP/$BASE.tar.gz" | sha256sum -c - \
    || { echo "archive checksum mismatch — not installing" >&2; rm -rf "$TMP"; exit 1; }
  tar -xzf "$TMP/$BASE.tar.gz" -C "$TMP"
  TOP="$(dirname "$(dirname "$(find "$TMP" -type f -path '*/bin/basalt' | head -1)")")"
  [ -x "$TOP/bin/basalt" ] || { echo "archive layout not recognised: no bin/basalt under $TMP" >&2; exit 1; }
  rm -rf "$BASALT_DIR"; mv "$TOP" "$BASALT_DIR"; rm -rf "$TMP"
  mkdir -p "$BASALT_DIR"; echo "$BASALT_VERSION" > "$STAMP"
fi

echo "== Python environment for the server =="
cd "$BASALT_DIR"
if [ -x .venv/bin/python ] && .venv/bin/python -c 'import sys; sys.exit(0 if sys.version_info >= (3, 12) else 1)'; then
  echo "venv present: $BASALT_DIR/.venv"
elif [ -f pyproject.toml ] && command -v uv >/dev/null 2>&1; then
  uv sync
elif PY=$(pick_python); then
  "$PY" -m venv .venv \
    || { apt-get update -qq; apt-get install -y python3.12-venv python3-venv 2>/dev/null || true; "$PY" -m venv .venv; }
  .venv/bin/pip install -q -r requirements.txt
else
  echo "no Python >= 3.12 on this machine: providing one with uv" >&2
  curl -LsSf https://astral.sh/uv/install.sh | sh
  export PATH="$HOME/.local/bin:$PATH"
  uv venv --python 3.12 .venv
  uv pip install --python .venv/bin/python -r requirements.txt
fi
.venv/bin/python -c 'import jinja2, numpy, pypdf, psutil, regex, tqdm, yaml, PIL'
[ -x .venv/bin/pip ] && .venv/bin/pip check      # a venv made by uv carries no pip

echo "== basalt doctor (one line per missing piece, with its fix) =="
"$BASALT_DIR/bin/basalt" doctor || { echo "basalt doctor reported the problems above — fix them before 'make launch'" >&2; exit 1; }
"$BASALT_DIR/bin/basalt" --list-flags > "$BASALT_DIR/list-flags.txt" 2>&1 || true

if command -v opencode >/dev/null 2>&1; then
  echo "opencode already installed: $(command -v opencode)"
else
  echo "== installing OpenCode =="
  curl -fsSL https://opencode.ai/install | bash
fi

echo "== shell profile entries =="
add_line() { grep -qF -- "$1" "$HOME/.bashrc" 2>/dev/null || printf '%s\n' "$1" >> "$HOME/.bashrc"; }
add_line "export BASALT_API_KEY=$API_KEY"
add_line "export BASALT_DIR=$BASALT_DIR"
add_line "export PATH=\"$BASALT_DIR/bin:$HOME/.local/bin:\$PATH\""
if ! ldconfig -p 2>/dev/null | grep -qE 'libcublas(Lt)?\.so\.13'; then
  CUBLAS_SO=$(ls /usr/local/cuda*/lib64/libcublas.so.13 2>/dev/null | head -1 || true)
  [ -n "$CUBLAS_SO" ] && add_line "export LD_LIBRARY_PATH=\"$(dirname "$CUBLAS_SO"):\${LD_LIBRARY_PATH:-}\""
fi
echo "engines OK: $BASALT_DIR/bin/basalt"
