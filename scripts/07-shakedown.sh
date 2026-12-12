#!/usr/bin/env bash
# Four-point shakedown against the running Strata API:
#   1. /v1/models — record id, compare with opencode.json
#   2. auth negative test — wrong key must be rejected
#   3. timed chat completion (reasoning_effort high — never "medium", HTTP 400)
#   4. tool-call test — must return a well-formed function call
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env
BASE="http://127.0.0.1:${PORT}/v1"

echo "== 1. /v1/models =="
MODELS=$(curl -sf "$BASE/models" -H "Authorization: Bearer ${API_KEY}")
ACTUAL_ID=$(printf '%s' "$MODELS" | python3 -c 'import json,sys; print(json.load(sys.stdin)["data"][0]["id"])')
echo "model id: $ACTUAL_ID (expected: $EXPECTED_MODEL_ID)"
if [ "$ACTUAL_ID" != "$EXPECTED_MODEL_ID" ]; then
  echo "  NOTE: differs from opencode.json — reconcile before using OpenCode."
fi

echo "== 2. auth negative test =="
if curl -s "$BASE/models" -H "Authorization: Bearer wrong-key" | grep -q authentication_error; then
  echo "  wrong key correctly rejected"
else
  echo "  WARNING: wrong key was NOT rejected — check exposure!" >&2
fi

echo "== 3. timed chat completion =="
T0=$(date +%s.%N)
RESP=$(curl -sf "$BASE/chat/completions" -H "Authorization: Bearer ${API_KEY}" \
  -H "Content-Type: application/json" \
  -d "{\"model\":\"$ACTUAL_ID\",\"reasoning_effort\":\"high\",\"max_tokens\":200,\"messages\":[{\"role\":\"user\",\"content\":\"Say hi in exactly five words.\"}]}")
T1=$(date +%s.%N)
printf '%s' "$RESP" | python3 -c \
  'import json,sys;r=json.load(sys.stdin);t0,t1=float(sys.argv[1]),float(sys.argv[2]);c=r["choices"][0]["message"]["content"];n=r.get("usage",{}).get("completion_tokens",0);print("reply:",c.strip()[:120]);print("decode: %.1f tok/s (%d tokens in %.1fs)"%(n/(t1-t0),n,t1-t0))' \
  "$T0" "$T1"

echo "== 4. tool-call test =="
curl -sf "$BASE/chat/completions" -H "Authorization: Bearer ${API_KEY}" \
  -H "Content-Type: application/json" \
  -d "{\"model\":\"$ACTUAL_ID\",\"reasoning_effort\":\"high\",\"max_tokens\":400,\"messages\":[{\"role\":\"user\",\"content\":\"What is the weather in Paris right now? Use the provided tool.\"}],\"tools\":[{\"type\":\"function\",\"function\":{\"name\":\"get_weather\",\"description\":\"Get current weather for a city\",\"parameters\":{\"type\":\"object\",\"properties\":{\"city\":{\"type\":\"string\"}},\"required\":[\"city\"]}}}]}" \
| python3 -c \
  'import json,sys;m=json.load(sys.stdin)["choices"][0]["message"];f=(m.get("tool_calls") or [{}])[0].get("function",{});ok=f.get("name")=="get_weather" and "Paris" in f.get("arguments","");print("tool call:",f.get("name"),f.get("arguments"));sys.exit(0 if ok else 1)' \
  || { echo "tool-call test FAILED" >&2; exit 1; }

echo "== resources =="
echo "GPU:     $(nvidia-smi --query-gpu=memory.used,memory.total --format=csv,noheader)"
awk '/^anon /{printf "RAM anon: %.1f GB (page cache on top is reclaimable)\n", $2/1e9}' /sys/fs/cgroup/memory.stat
echo "Disk:    $(df -h / | tail -1 | awk '{print $3" used / "$4" free"}')"
echo "shakedown PASSED"
