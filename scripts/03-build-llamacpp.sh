#!/usr/bin/env bash
# llama.cpp CUDA build (reference/fallback engine). Takes ~20-40 min.
# BUILD_JOBS is pinned in config.env — NEVER $(nproc): RunPod reports the host's 80 cores
# and would start 80 compilers and exhaust the container's RAM.
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env

if [ -x "$HOME/llama.cpp/llama-server" ] && [ "${FORCE:-0}" != "1" ]; then
  echo "llama.cpp already built ($HOME/llama.cpp/llama-server). Re-run with FORCE=1 to rebuild."
  exit 0
fi

if [ ! -d "$HOME/llama.cpp/.git" ]; then
  git clone --depth 1 https://github.com/ggml-org/llama.cpp "$HOME/llama.cpp"
fi

cmake -S "$HOME/llama.cpp" -B "$HOME/llama.cpp/build" -DBUILD_SHARED_LIBS=OFF -DGGML_CUDA=ON
cmake --build "$HOME/llama.cpp/build" --config Release -j"$BUILD_JOBS" --clean-first \
  --target llama-cli llama-mtmd-cli llama-server llama-gguf-split
cp "$HOME/llama.cpp"/build/bin/llama-* "$HOME/llama.cpp/"
echo "llama.cpp OK: $HOME/llama.cpp/llama-server"
