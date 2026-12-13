#!/usr/bin/env bash
# Shakedown against the running Basalt API. Every check runs; the exit status is non-zero if any failed.
#   1. /v1/models   — ids, context, reasoning efforts
#   2. auth         — a wrong key and no key must both be refused
#   3. bind         — the port must listen on loopback only
#   4. decode speed — thinking off, 512 generated tokens, after a warm-up
#   5. prompt speed — a fresh ~16K-token prompt
#   6. tool calls   — a call must come back well formed, and its result must be used in the next turn
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env

export BASE="http://${HOST}:${PORT}"
LOG="$TMUX_LOG_DIR/basalt.log"
FAILURES=0
BODY=$(mktemp); trap 'rm -f "$BODY"' EXIT
pass()  { echo "  PASS: $*"; }
flunk() { echo "  FAIL: $*" >&2; FAILURES=$((FAILURES + 1)); }

# api METHOD PATH [KEY] [DATA | @FILE] — status on stdout, body in $BODY. An empty KEY sends no header.
api() {
  local args=(-s -m "$API_TIMEOUT_SECS" -o "$BODY" -w '%{http_code}' -X "$1" -H 'Content-Type: application/json') code=""
  [ -n "${3:-}" ] && args+=(-H "Authorization: Bearer $3")
  [ -n "${4:-}" ] && args+=(--data-binary "$4")
  code=$(curl "${args[@]}" "$BASE$2" 2>/dev/null) || code=000
  printf '%s' "$code"
}
# chat LABEL REQ — POST a chat completion and print its usage and the start of its reply.
chat() {
  local code; code=$(api POST /v1/chat/completions "$API_KEY" "$2")
  [ "$code" = 200 ] || { flunk "$1 answered HTTP $code: $(head -c 300 "$BODY")"; return 1; }
  python3 - "$BODY" "$1" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))
u, c = r.get("usage", {}), r["choices"][0]
text = (c["message"].get("content") or "").strip()
print("  %s prompt_tokens=%s completion_tokens=%s finish_reason=%s" % (
    sys.argv[2], u.get("prompt_tokens"), u.get("completion_tokens"), c.get("finish_reason")))
if text:
    print("  %s reply starts: %s" % (sys.argv[2], text[:100].replace("\n", " ")))
sys.exit(0 if u.get("completion_tokens", 0) > 0 else 1)
PY
}
# timed_chat LABEL REQ — chat, plus the decode rate by wall clock and by the server's own clock
timed_chat() {
  local t0 t1; t0=$(date +%s.%N)
  chat "$1" "$2" || return 1
  t1=$(date +%s.%N)
  python3 - "$BODY" "$t0" "$t1" "$1" <<'PY'
import json, sys
r, t0, t1 = json.load(open(sys.argv[1])), float(sys.argv[2]), float(sys.argv[3])
n, t = r["usage"]["completion_tokens"], r.get("timings") or {}
line = "  %s decode: %.1f tok/s by wall clock (%d tokens in %.1fs)" % (sys.argv[4], n / (t1 - t0), n, t1 - t0)
if t.get("predicted_per_second"):
    line += ", %.1f tok/s by the server's clock%s" % (
        t["predicted_per_second"], " (drafts accepted %d%%)" % round(100 * t["draft_n_accepted"] / t["draft_n"]) if t.get("draft_n") else "")
print(line)
PY
}

echo "== 1. /v1/models =="
CODE=$(api GET /v1/models "$API_KEY")
if [ "$CODE" != 200 ]; then
  flunk "GET /v1/models with the configured key answered HTTP $CODE"
elif python3 - "$BODY" "$ALIAS" "$CONTEXT" <<'PY'
import json, sys
rows = json.load(open(sys.argv[1])).get("data", [])
for r in rows:
    print("  model id: %s (expected %s) | context_length: %s (config %s) | status: %s | reasoning efforts: %s" % (
        r.get("id"), sys.argv[2], r.get("context_length"), sys.argv[3], r.get("status"),
        (r.get("reasoning") or {}).get("supported_efforts")))
sys.exit(0 if any(r.get("id") == sys.argv[2] for r in rows) else 1)
PY
then pass "the model list names $ALIAS"
else flunk "the model list does not name '$ALIAS' (opencode.json asks for it)"; fi

echo "== 2. auth =="
for key in wrong-key ""; do
  CODE=$(api GET /v1/models "$key")
  case "$CODE" in
    401|403) pass "$([ -n "$key" ] && echo 'a wrong key' || echo 'no key') refused (HTTP $CODE)" ;;
    *)       flunk "$([ -n "$key" ] && echo 'a wrong key' || echo 'no key') was NOT refused (HTTP $CODE) — check the API key gate" ;;
  esac
done

echo "== 3. bind =="
LISTEN=$(ss -tlnH 2>/dev/null | awk -v p=":${PORT}" 'index($4, p) {print $4}')
OPEN=$(printf '%s\n' "$LISTEN" | grep -vE "^(127\.0\.0\.1|\[::1\]):${PORT}$" || true)
if [ -z "$LISTEN" ]; then flunk "nothing is listening on port ${PORT} (or ss is missing)"
elif [ -n "$OPEN" ]; then flunk "port ${PORT} also listens on $(echo $OPEN) — stop the server ('make stop'); it must not be reachable from the network"
else pass "port ${PORT} listens on loopback only ($(echo $LISTEN))"; fi

echo "== 4. decode speed (thinking off; the first request is the warm-up) =="
for run in warm-up 1 2; do
  [ "$run" = warm-up ] && N=32 || N=512
  REQ=$(printf '{"model":"%s","reasoning_effort":"none","max_tokens":%d,"messages":[{"role":"user","content":"Write a vivid story of about 900 words about a lighthouse keeper who finds a sealed crate washed ashore. Plain prose, no lists."}]}' "$ALIAS" "$N")
  timed_chat "run $run" "$REQ" || flunk "decode $run"
done
grep -E '\[server\] .*done .*tg=' "$LOG" 2>/dev/null | tail -3 | sed 's/^/  log: /' || true

echo "== 5. prompt speed (a fresh ~16K-token prompt) =="
FILLER=$(python3 - <<'PY'
import random
rng = random.Random()                      # a new filler every time, so no cache can serve it
things = ["harbor crane", "relay panel", "pump station", "signal mast", "cargo gate", "water tank",
          "turbine hall", "freight depot", "control room", "dry dock", "survey drone", "boiler unit"]
acts = ["logged", "cleared", "inspected", "recalibrated", "sealed", "rerouted", "delayed", "verified"]
out, approx = [], 0
while approx < 16000:
    para = " ".join("Entry %d: the %s near sector %d was %s at %02d:%02d after a %d kg transfer, ref %d-%d." % (
        rng.randint(1000, 999999), rng.choice(things), rng.randint(1, 96), rng.choice(acts),
        rng.randint(0, 23), rng.randint(0, 59), rng.randint(20, 9000), rng.randint(10000, 99999), rng.randint(1, 999))
        for _ in range(14))
    out.append(para)
    approx += len(para) // 4
print("\n\n".join(out))
PY
)
REQ_PROMPT=$(python3 -c 'import json, sys; print(json.dumps({"model": sys.argv[1], "reasoning_effort": "none", "max_tokens": 16, "messages": [{"role": "user", "content": sys.argv[2] + "\n\nIn one short sentence: what kind of records are listed above?"}]}))' "$ALIAS" "$FILLER")
T0=$(date +%s.%N)
if chat "prompt" "$REQ_PROMPT"; then T1=$(date +%s.%N); python3 - "$BODY" "$T0" "$T1" <<'PY' || flunk "could not read usage.prompt_tokens"
import json, sys
r, t0, t1 = json.load(open(sys.argv[1])), float(sys.argv[2]), float(sys.argv[3])
n, t = r["usage"]["prompt_tokens"], r.get("timings") or {}
line = "  prompt: %s prompt_tokens (%s newly read, %s from cache), %.1f tok/s by wall clock over the newly read ones" % (
    n, t.get("prompt_n", n), t.get("cache_n", 0), (t.get("prompt_n") or n) / (t1 - t0))
if t.get("prompt_per_second"):
    line += ", %.0f tok/s by the server's prompt_ms" % t["prompt_per_second"]
print(line)
PY
else flunk "prompt run"; fi
grep -E '\[server\] .*done .*pp=' "$LOG" 2>/dev/null | tail -1 | sed 's/^/  log: /' || true

echo "== 6. tool calls (reasoning_effort $REASONING_EFFORT, as OpenCode sends it) =="
TOOL_RC=0
python3 - <<'PY' || TOOL_RC=$?
import json, os, sys, urllib.request
def chat(messages, tools):
    body = {"model": os.environ["ALIAS"], "reasoning_effort": os.environ["REASONING_EFFORT"],
            "max_tokens": 2000, "messages": messages, "tools": tools}
    req = urllib.request.Request(os.environ["BASE"] + "/v1/chat/completions", data=json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json",
                                          "Authorization": "Bearer " + os.environ["API_KEY"]})
    with urllib.request.urlopen(req, timeout=float(os.environ["API_TIMEOUT_SECS"])) as r:
        return json.load(r)
tools = [{"type": "function", "function": {"name": "get_weather", "description": "Get current weather for a city",
          "parameters": {"type": "object", "properties": {"city": {"type": "string"}}, "required": ["city"]}}}]
turn = [{"role": "user", "content": "What is the weather in Paris right now? Use the provided tool."}]
r1 = chat(turn, tools)
msg = r1["choices"][0]["message"]
calls = msg.get("tool_calls") or []
f = (calls[0].get("function") or {}) if calls else {}
print("  tool call:", f.get("name"), f.get("arguments"))
if not (f.get("name") == "get_weather" and "Paris" in (f.get("arguments") or "")):
    sys.exit("no well-formed get_weather call for Paris (finish_reason %s)" % r1["choices"][0].get("finish_reason"))
results = [{"role": "tool", "tool_call_id": c.get("id", ""),
            "content": json.dumps({"temp_c": 21, "sky": "light rain"})} for c in calls]
r2 = chat(turn + [msg] + results, tools)
final = r2["choices"][0]["message"].get("content") or ""
t2 = r2.get("timings") or {}
print("  final answer:", final.strip().replace("\n", " ")[:200])
if t2.get("predicted_per_second"):
    print("  decode at reasoning_effort %s: %.1f tok/s by the server's clock, %s tokens" % (
        os.environ["REASONING_EFFORT"], t2["predicted_per_second"], r2["usage"].get("completion_tokens")))
if not ("21" in final or "rain" in final.lower()):
    sys.exit("the tool result was not used in the answer (finish_reason %s)" % r2["choices"][0].get("finish_reason"))
PY
if [ "$TOOL_RC" = 0 ]; then pass "the call is well formed and the tool result is used in the next turn"
else flunk "tool calls: see the line above"; fi

echo "== resources =="
echo "GPU:     $(nvidia-smi --query-gpu=memory.used,memory.total,power.limit --format=csv,noheader)"
awk '/^anon /{printf "RAM anon: %.1f GB (page cache on top is reclaimable)\n", $2/1e9}' /sys/fs/cgroup/memory.stat
echo "Disk:    $(df -h "$HOME" | tail -1 | awk '{print $3" used / "$4" free"}')"
# The server's command lines: the launcher's and the Python server it starts, both carrying the config path.
server_cmd() { { pgrep -af -- "$BASALT_DIR/bin/basalt serve"; pgrep -af -- "$CONFIG_DIR/basalt_config.json"; } 2>/dev/null | sort -u; }
if server_cmd | grep -q -- '--vram-reserve-mib'; then
  echo "Profile: emu16 (sized for a 16 GB card)"
elif [ -n "$(server_cmd)" ]; then
  echo "Profile: native"
fi
if [ "$FAILURES" -eq 0 ]; then echo "shakedown PASSED"; else echo "shakedown FAILED ($FAILURES check(s))" >&2; exit 1; fi
