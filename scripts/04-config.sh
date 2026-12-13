#!/usr/bin/env bash
# Writes Basalt's config (basalt_config.json, version 2), the key file the server reads, and
# OpenCode's config. The API stays on loopback: this script refuses to write any other host.
# OpenCode reloads its config on save; Basalt reads its config at start ('make restart').
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env

[ "$HOST" = "127.0.0.1" ] || { echo "refusing to write a config for host '$HOST': the API stays on loopback" >&2; exit 1; }
[ -f "$PACK_PATH" ] || { echo "pack missing ($PACK_PATH) — run 'make model' first" >&2; exit 1; }
mkdir -p "$CONFIG_DIR" "$HOME/.config/opencode"

# --api-key-file reads the first line; 0600 so only this user can read it
( umask 077; printf '%s\n' "$API_KEY" > "$CONFIG_DIR/api-key" )

cat > "$CONFIG_DIR/basalt_config.json" <<EOF
{
  "version": 2,
  "models": [{
    "model": "$PACK_PATH",
    "alias": "$ALIAS",
    "max-context": $CONTEXT,
    "kv": "$KV",
    "ple-io": "$PLE_IO"
  }],
  "server": { "host": "$HOST", "port": $PORT, "request-lines": true }
}
EOF
python3 -m json.tool "$CONFIG_DIR/basalt_config.json" >/dev/null || { echo "basalt_config.json does not parse" >&2; exit 1; }

cat > "$HOME/.config/opencode/opencode.json" <<EOF
{
  "\$schema": "https://opencode.ai/config.json",
  "model": "basalt/$ALIAS",
  "small_model": "basalt/$ALIAS",
  "providers": {
    "basalt": {
      "name": "Basalt (primary)",
      "package": "@opencode/ai/providers/openai-compatible",
      "settings": { "baseURL": "http://127.0.0.1:${PORT}/v1", "apiKey": "${API_KEY}" },
      "models": {
        "${ALIAS}": {
          "name": "Qwen4 35B-A3B (Basalt NVFP4)",
          "limit": { "context": ${CONTEXT}, "output": ${MAX_OUTPUT_TOKENS} },
          "capabilities": { "tools": true },
          "body": { "reasoning_effort": "${REASONING_EFFORT}" }
        }
      }
    }
  }
}
EOF
python3 -m json.tool "$HOME/.config/opencode/opencode.json" >/dev/null || { echo "opencode.json does not parse" >&2; exit 1; }

grep -q 'BASALT_API_KEY' "$HOME/.bashrc" 2>/dev/null \
  || printf 'export BASALT_API_KEY=%s\n' "$API_KEY" >> "$HOME/.bashrc"
grep -qF '.local/bin' "$HOME/.bashrc" 2>/dev/null \
  || printf 'export PATH="%s/.local/bin:$PATH"\n' "$HOME" >> "$HOME/.bashrc"

echo "config OK: $CONFIG_DIR/basalt_config.json (model id: $ALIAS, context $CONTEXT, kv $KV, ple-io $PLE_IO)"
echo "          $HOME/.config/opencode/opencode.json (provider basalt, reasoning_effort $REASONING_EFFORT)"

# If a server is up, what it serves must match what was just written.
LIVE=$(curl -s -m 3 "http://${HOST}:${PORT}/v1/models" -H "Authorization: Bearer ${API_KEY}" 2>/dev/null || true)
if [ -n "$LIVE" ]; then
  printf '%s' "$LIVE" | python3 -c '
import json, sys
rows = json.load(sys.stdin).get("data", [])
for r in rows:
    print("live server:", r.get("id"), "| context_length:", r.get("context_length"), "| status:", r.get("status"),
          "| reasoning efforts:", (r.get("reasoning") or {}).get("supported_efforts"))
' || echo "NOTE: a server answers on the port but not with a model list"
  case "$LIVE" in *"\"$ALIAS\""*) ;; *) echo "NOTE: the live server does not list '$ALIAS' — 'make restart' picks up the new config." >&2 ;; esac
fi
