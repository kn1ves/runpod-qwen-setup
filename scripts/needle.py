#!/usr/bin/env python3
"""Long-context check in the style of the video's test: three codes hidden in one long prompt.

    source config.env && python3 scripts/needle.py [--tokens 131072] [--fill 0.9] [--seed N]

Reads HOST, PORT, API_KEY, ALIAS, REASONING_EFFORT and API_TIMEOUT_SECS from the environment, so
source config.env first. Prints the real prompt size, what came back, and the decode rate of a
follow-up turn written while the window is full. Exit status: 0 all three codes found, else 1.
"""
import argparse
import json
import random
import re
import sys
import time
import urllib.error
import urllib.request

THINGS = ["harbor crane", "relay panel", "pump station", "signal mast", "cargo gate", "water tank",
          "turbine hall", "freight depot", "control room", "dry dock", "survey drone", "boiler unit"]
ACTS = ["logged", "cleared", "inspected", "recalibrated", "sealed", "rerouted", "delayed", "verified"]
PLACES = ["north gate", "east pump room", "roof ladder", "west cold store", "archive lift", "radar desk"]


def paragraph(rng):
    return " ".join("Entry %d: the %s near sector %d was %s at %02d:%02d after a %d kg transfer, ref %d-%d." % (
        rng.randint(1000, 999999), rng.choice(THINGS), rng.randint(1, 96), rng.choice(ACTS),
        rng.randint(0, 23), rng.randint(0, 59), rng.randint(20, 9000), rng.randint(10000, 99999),
        rng.randint(1, 999)) for _ in range(14))


def post(base, path, body, key, timeout):
    req = urllib.request.Request(base + path, data=json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json",
                                          "Authorization": "Bearer " + key})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.load(r)


def chat(env, base, messages, max_tokens):
    body = {"model": env["ALIAS"], "reasoning_effort": env.get("REASONING_EFFORT", "high"),
            "max_tokens": max_tokens, "messages": messages}
    t0 = time.time()
    try:
        r = post(base, "/v1/chat/completions", body, env["API_KEY"], float(env.get("API_TIMEOUT_SECS", "900")))
    except urllib.error.HTTPError as e:
        sys.exit("HTTP %s from /v1/chat/completions: %s" % (e.code, e.read().decode(errors="replace")[:400]))
    except urllib.error.URLError as e:
        sys.exit("no answer from %s: %s" % (base, e.reason))
    return r, time.time() - t0


def report(label, r, seconds):
    usage, timings = r.get("usage", {}), r.get("timings") or {}
    print("  %s: prompt_tokens=%s completion_tokens=%s, %.1fs wall" % (
        label, usage.get("prompt_tokens"), usage.get("completion_tokens"), seconds))
    if timings:
        print("  %s server timings: %s" % (label, json.dumps(timings)))
    return usage


def main():
    import os
    env = os.environ
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--tokens", type=int, default=int(env.get("CONTEXT", "131072")), help="window to fill (default: CONTEXT)")
    ap.add_argument("--fill", type=float, default=0.9, help="fraction of the window to fill (default 0.9)")
    ap.add_argument("--seed", type=int, default=None, help="filler and codes seed (default: time-based)")
    args = ap.parse_args()
    base = "http://%s:%s" % (env.get("HOST", "127.0.0.1"), env.get("PORT", "8080"))
    rng = random.Random(args.seed)
    target = int(args.tokens * args.fill)

    # Calibrate characters per token on a sample, through the server's tokenizer when it has one.
    sample = "\n\n".join(paragraph(rng) for _ in range(20))
    try:
        tokens = post(base, "/tokenize", {"content": sample}, env["API_KEY"], 60).get("tokens")
        per_token = len(sample) / len(tokens) if isinstance(tokens, list) and tokens else 3.5
    except Exception:
        per_token = 3.5                       # a rough estimate; the real prompt size is read from the response
    paragraphs, size = [], 0
    while size < target * per_token:
        p = paragraph(rng)
        paragraphs.append(p)
        size += len(p) + 2

    codes = ["%06d" % rng.randint(100000, 999999) for _ in range(3)]
    lines = ["Reminder %s: the access code for the %s is %s. Remember it." % (label, place, code)
             for label, place, code in zip(("A-1", "B-2", "C-3"), rng.sample(PLACES, 3), codes)]
    positions = [int(len(paragraphs) * f) for f in (0.1, 0.5, 0.9)]     # a tenth, a half, nine tenths
    for pos, line in zip(reversed(positions), reversed(lines)):         # from the end, so lower indexes hold
        paragraphs.insert(pos, line)
    filler = "\n\n".join(paragraphs)
    ask = ("Three codes were hidden in the records above, each in a line that starts with \"Reminder\". "
           "Reply with exactly three lines, each as LABEL: CODE (for example A-1: 123456), nothing else.")
    messages = [{"role": "user", "content": filler + "\n\n" + ask}]

    print("needle test: window %d, target %d tokens (about %.1f characters), reasoning_effort %s" % (
        args.tokens, target, len(filler), env.get("REASONING_EFFORT", "high")))
    r1, secs1 = chat(env, base, messages, 6000)
    usage = report("search", r1, secs1)
    answer = (r1["choices"][0]["message"].get("content") or "").strip()
    print("  answer: %s" % answer.replace("\n", " | ")[:300])
    found = sum(1 for code in codes if re.search(r"(?<!\d)%s(?!\d)" % code, answer))
    print("  codes found: %d of 3 %s" % (found, "" if found == 3 else "(expected %s)" % ", ".join(codes)))

    # Same conversation, so the long prompt is already in the cache: this turn decodes with the window full.
    follow = "Now write a story of about 500 words about the sea. Plain prose, no lists, and do not mention any code."
    r2, secs2 = chat(env, base, messages + [r1["choices"][0]["message"], {"role": "user", "content": follow}], 700)
    u2 = report("full window", r2, secs2)
    n = u2.get("completion_tokens", 0)
    if n and secs2:
        print("  decode with %s tokens of context: %.1f tok/s by wall clock" % (
            usage.get("prompt_tokens"), n / secs2))
    sys.exit(0 if found == 3 else 1)


if __name__ == "__main__":
    main()
