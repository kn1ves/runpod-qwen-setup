#!/usr/bin/env bash
# OPTIONAL A/B engine: llama.cpp on $LLAMACPP_PORT (8082).
#
# FLAG CAVEAT: --moe-cache-mib / --spec-type / --spec-draft-n-max names come from a
# community guide and were NOT verified against this build. If llama-server rejects
# a flag: drop --moe-cache-mib and replace -ngl 999 with -ngl 28 (manual offload).
#
# REQUIRES Strata to be stopped first — one engine per GPU; 15 GiB VRAM cannot hold both.
# Stop with: make stop
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env

GPU_USED=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits)
if [ "${GPU_USED:-0}" -gt 2000 ]; then
  echo "GPU holds ${GPU_USED} MiB — stop Strata first: make stop" >&2
  exit 1
fi
[ -x "$HOME/llama.cpp/llama-server" ] || { echo "llama.cpp not built — run 'make llamacpp'" >&2; exit 1; }

SHARD1="$(ls "$QUANT_DIR" | grep '00001-of' | head -1)"
[ -n "$SHARD1" ] || { echo "no shard1 GGUF in $QUANT_DIR" >&2; exit 1; }

echo "starting llama.cpp A/B on 127.0.0.1:${LLAMACPP_PORT} (Ctrl+C to stop)"
echo "NOTE: llama.cpp's /v1/models id may differ from Strata's — reconcile opencode.json if you switch."
exec "$HOME/llama.cpp/llama-server" \
  --model "$QUANT_DIR/$SHARD1" \
  --jinja \
  --moe-cache-mib 8500 \
  --spec-type draft-mtp --spec-draft-n-max 2 \
  -c "$CONTEXT" \
  --cache-type-k q8_0 --cache-type-v q8_0 \
  -fa on -ngl 999 \
  --load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0 \
  --host 127.0.0.1 --port "$LLAMACPP_PORT"
