#!/usr/bin/env bash
# Writes the OpenCode config (Strata primary on $PORT, llama.cpp fallback on
# $LLAMACPP_PORT) and shell profile entries. OpenCode reloads config on save.
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env

MODEL_ID="$EXPECTED_MODEL_ID"
mkdir -p "$HOME/.config/opencode"

cat > "$HOME/.config/opencode/opencode.json" <<EOF
{
  "\$schema": "https://opencode.ai/config.json",
  "model": "strata/${MODEL_ID}",
  "small_model": "strata/${MODEL_ID}",
  "providers": {
    "strata": {
      "name": "Strata (primary)",
      "package": "@opencode/ai/providers/openai-compatible",
      "settings": { "baseURL": "http://127.0.0.1:${PORT}/v1", "apiKey": "${API_KEY}" },
      "models": {
        "${MODEL_ID}": {
          "name": "Qwen4 35B-A3B (${QUANT})",
          "limit": { "context": ${CONTEXT}, "output": 16384 },
          "capabilities": { "tools": true },
          "body": { "reasoning_effort": "high" }
        }
      }
    },
    "llamacpp": {
      "name": "llama.cpp (fallback/AB)",
      "package": "@opencode/ai/providers/openai-compatible",
      "settings": { "baseURL": "http://127.0.0.1:${LLAMACPP_PORT}/v1" },
      "models": {
        "${MODEL_ID}": {
          "name": "Qwen4 35B-A3B (llama.cpp)",
          "limit": { "context": ${CONTEXT}, "output": 16384 },
          "capabilities": { "tools": true },
          "body": { "reasoning_effort": "high" }
        }
      }
    }
  }
}
EOF

grep -q 'STRATA_API_KEY' "$HOME/.bashrc" 2>/dev/null \
  || printf 'export STRATA_API_KEY=%s\n' "$API_KEY" >> "$HOME/.bashrc"
grep -q '\.local/bin' "$HOME/.bashrc" 2>/dev/null \
  || printf 'export PATH="%s/.local/bin:$PATH"\n' "$HOME" >> "$HOME/.bashrc"

echo "config OK: $HOME/.config/opencode/opencode.json (model id: $MODEL_ID)"
echo "NOTE: if a running server reports a different id in /v1/models, reconcile this file."
