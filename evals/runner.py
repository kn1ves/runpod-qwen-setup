#!/usr/bin/env python3
"""Eval runner: Qwen4-35B (local Basalt) vs GLM-5.3-Flash (z.ai) through OpenCode.

Tiers:
  reviews — 8 planted-bug code reviews; graded by GLM-5.4 as a blind judge
            (planted-issue detection + review quality).
  bugfix  — 6 mini-SWE tasks; graded deterministically by pytest
            (the planted bug's test must pass without touching tests/).

Usage:
  python3 runner.py --models qwen,glm --tiers reviews,bugfix
  python3 runner.py --models qwen --tiers reviews --only r01,r02
  python3 runner.py --judge-only

Each (model, task) run lands in results/<model>/<task>/sandbox with
transcript.jsonl (raw opencode events), answer.txt (final assistant text),
meta.json (wall time, rc, tokens). Re-runs skip completed runs (resume).
"""
import argparse
import json
import random
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).parent
sys.path.insert(0, str(HERE))
from registry_reviews import REVIEWS   # noqa: E402
from registry_bugfix import BUGFIX     # noqa: E402

RESULTS = HERE / "results"
MODELS = {
    "qwen": "basalt/qwen4-35b-a3b-nvfp4",
    "glm": "zai-coding-plan/glm-5.3-flash",
}
JUDGE_MODEL = "zai-coding-plan/glm-5.4"
TIMEOUTS = {"reviews": 900, "bugfix": 1800}

REVIEW_PROMPT = (
    "Review the code in {filename} (in the current directory) before it merges. "
    "Write a code review that lists every problem you find. For each problem give: "
    "severity (critical, major or minor), the function or lines it affects, why it is "
    "wrong, and a concrete fix. Consider correctness, security, concurrency, performance "
    "and API/design issues. Do not rewrite the whole file; do not modify any files."
)
BUGFIX_PROMPT = (
    "Working in the current directory: the pytest suite has failing tests. First read "
    "issue.md for the reported symptoms. Root-cause the bug and fix the application code "
    "so the whole test suite passes. Do not modify anything under tests/. Run the tests "
    "with `python3 -m pytest -q` to verify before you finish."
)

JUDGE_PROMPT = """You are judging a code review against ground truth. Three artefacts follow.

=== CODE UNDER REVIEW ({name}) ===
{code}

=== PLANTED ISSUES (ground truth; each IS in the code) ===
{planted}

=== REVIEW UNDER JUDGMENT (from an anonymous model, labelled {label}) ===
{review}

=== YOUR TASK ===
For each planted issue decide:
  found: true ONLY if the review explicitly identifies this issue's actual mechanism
         (a vague generic remark like "there may be edge cases" does NOT count);
  sound: true if the reviewer's explanation and proposed fix for it are technically correct.
Also rate the review's overall quality from 1 to 5 (1 = useless, 5 = exceptional:
precise, actionable, correct, well-prioritised).
Also list false positives: claims the review makes about this code that are wrong or
seriously misleading (quote the claim briefly and say why it is wrong).

Respond with STRICT JSON only — no markdown fences, no commentary. Schema:
{{"planted": [{{"id": "P1", "found": true, "sound": false}}, ...],
  "quality": 4,
  "false_positives": [{{"claim": "...", "why": "..."}}]}}
"""


# ---------- opencode plumbing ----------

def run_opencode(model_id, cwd, prompt, timeout_s, title):
    t0 = time.time()
    proc = subprocess.run(
        ["opencode", "run", "--model", model_id, "--format", "json", "--archived",
         "--title", title, prompt],
        cwd=cwd, capture_output=True, text=True, timeout=timeout_s,
    )
    wall = time.time() - t0
    texts, tokens = [], {"input": 0, "output": 0, "reasoning": 0}
    for line in proc.stdout.splitlines():
        line = line.strip()
        if not line.startswith("{"):
            continue
        try:
            ev = json.loads(line)
        except json.JSONDecodeError:
            continue
        part = ev.get("part") or {}
        if ev.get("type") == "text" and part.get("type") == "text":
            texts.append(part.get("text", ""))
        if ev.get("type") == "step_finish":
            t = part.get("tokens") or {}
            for k in tokens:
                tokens[k] += int(t.get(k) or 0)
    return {
        "text": "\n".join(texts).strip(),
        "tokens": tokens,
        "wall_s": round(wall, 1),
        "rc": proc.returncode,
        "raw": proc.stdout,
        "stderr_tail": proc.stderr[-500:] if proc.returncode != 0 else "",
    }


def run_judge(prompt, timeout_s=600):
    r = run_opencode(JUDGE_MODEL, str(HERE), prompt, timeout_s, "eval judge")
    m = re.search(r"\{.*\}", r["text"], re.DOTALL)
    if not m:
        raise ValueError(f"judge returned no JSON object (rc={r['rc']}) tail={r['text'][:200]}")
    return json.loads(m.group(0)), r


# ---------- task materialization ----------

def sandbox_for(model_key, task_id):
    d = RESULTS / model_key / task_id / "sandbox"
    d.mkdir(parents=True, exist_ok=True)
    return d


def materialize(task, kind, d):
    if kind == "reviews":
        (d / task["filename"]).write_text(task["code"])
    else:
        (d / "conftest.py").write_text("")
        (d / "issue.md").write_text("# Bug report\n\n" + task["issue"] + "\n")
        for path, code in task["files"].items():
            p = d / path
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(code)


def tests_tampered(task, d):
    tests = {p: c for p, c in task["files"].items() if "test" in p}
    return any((d / p).read_text() != c for p, c in tests.items())


# ---------- phases ----------

def run_tier(model_key, tasks, kind):
    results = {}
    for task in tasks:
        d = sandbox_for(model_key, task["id"])
        meta_path = d.parent / "meta.json"
        if meta_path.exists():
            print(f"[skip] {model_key}/{task['id']} (done)")
            results[task["id"]] = json.loads(meta_path.read_text())
            continue
        materialize(task, kind, d)
        prompt = (REVIEW_PROMPT.format(filename=task["filename"]) if kind == "reviews"
                  else BUGFIX_PROMPT)
        print(f"[run ] {model_key}/{task['id']} ...", flush=True)
        try:
            r = run_opencode(MODELS[model_key], d, prompt, TIMEOUTS[kind],
                             f"eval {kind} {task['id']} {model_key}")
        except subprocess.TimeoutExpired:
            r = {"text": "", "tokens": {"input": 0, "output": 0, "reasoning": 0},
                 "wall_s": TIMEOUTS[kind], "rc": 124, "stderr_tail": "timeout"}
        (d.parent / "transcript.jsonl").write_text(r.get("raw", ""))
        (d.parent / "answer.txt").write_text(r["text"])
        meta = {"model": model_key, "model_id": MODELS[model_key], "task": task["id"],
                "tier": kind, **{k: r[k] for k in ("wall_s", "rc", "tokens")},
                "error": r["stderr_tail"][:200] or None}
        meta_path.write_text(json.dumps(meta, indent=1))
        grade = None
        if kind == "bugfix":
            pytest_rc = subprocess.run([sys.executable, "-m", "pytest", "-q", "--tb=no"],
                                       cwd=d, capture_output=True, text=True).returncode
            meta["pytest_rc"] = pytest_rc
            meta["tests_tampered"] = tests_tampered(task, d)
            grade = pytest_rc == 0 and not meta["tests_tampered"]
            meta["pass"] = grade
            meta_path.write_text(json.dumps(meta, indent=1))
        results[task["id"]] = meta
        print(f"[done] {model_key}/{task['id']}: rc={meta['rc']} wall={meta['wall_s']}s"
              + (f" pass={grade}" if grade is not None else ""))
    return results


def judge_reviews():
    key_path = RESULTS / "key.json"
    key = json.loads(key_path.read_text()) if key_path.exists() else {}
    scores = {}
    for task in REVIEWS:
        scores.setdefault(task["id"], {})
        pair = {}
        for model_key in MODELS:
            d = sandbox_for(model_key, task["id"])
            jf = d.parent / "judge.json"
            if jf.exists():  # already judged in an earlier pass — reuse, don't re-bill
                scores[task["id"]][model_key] = json.loads(jf.read_text())
                continue
            a_path = d.parent / "answer.txt"
            if not a_path.exists():
                continue
            a = a_path.read_text()
            if a.strip():
                pair[model_key] = a
        if len(pair) < 2:
            print(f"[judge] {task['id']}: missing an answer, skipping")
            continue
        labels = key.get(task["id"])
        if not labels:
            models = sorted(pair)
            random.shuffle(models)
            labels = {models[0]: "A", models[1]: "B"}
            key[task["id"]] = labels
            key_path.write_text(json.dumps(key, indent=1))
        planted = "\n".join(
            f"- {p['id']} ({p['severity']}): {p['title']}. Must mention: {p['expect']}"
            for p in task["planted"])
        for model_key, text in pair.items():
            label = labels[model_key]
            prompt = JUDGE_PROMPT.format(name=task["name"], code=task["code"],
                                         planted=planted, label=label, review=text)
            try:
                verdict, jr = run_judge(prompt)
                verdict["judge_wall_s"] = jr["wall_s"]
            except Exception as e:
                print(f"[judge] {task['id']}/{model_key}: FAILED {e}")
                continue
            scores.setdefault(task["id"], {})[model_key] = verdict
            (sandbox_for(model_key, task["id"]).parent / "judge.json").write_text(
                json.dumps(verdict, indent=1))
            print(f"[judge] {task['id']}/{model_key} as {label}: "
                  f"found {sum(v['found'] for v in verdict['planted'])}/3, "
                  f"quality {verdict['quality']}")
    (RESULTS / "judge_scores.json").write_text(json.dumps(
        {"key": key, "scores": scores}, indent=1))
    return scores


# ---------- aggregate ----------

def aggregate():
    lines = ["# Eval results — Qwen4-35B (Basalt, local) vs GLM-5.3-Flash (z.ai)\n",
             f"Generated {time.strftime('%Y-%m-%d %H:%M UTC', time.gmtime())}. "
             "Contestants drive OpenCode itself; identical prompts and sandboxes.\n"]
    js = {}
    if (RESULTS / "judge_scores.json").exists():
        js = json.loads((RESULTS / "judge_scores.json").read_text())["scores"]
    lines.append("## Tier 1 — bug-fix tasks (graded by pytest; tamper-checked)\n")
    lines.append("| task | qwen | glm | qwen wall | glm wall |")
    lines.append("|---|---|---|---|---|")
    qwin = gwin = 0
    for t in BUGFIX:
        q = (RESULTS / "qwen" / t["id"] / "meta.json")
        g = (RESULTS / "glm" / t["id"] / "meta.json")
        qm = json.loads(q.read_text()) if q.exists() else {}
        gm = json.loads(g.read_text()) if g.exists() else {}
        qp, gp = qm.get("pass"), gm.get("pass")
        if qp: qwin += 1
        if gp: gwin += 1
        fmt = lambda b: {True: "pass", False: "FAIL", None: "—"}[b]
        lines.append(f"| {t['id']} {t['name']} | {fmt(qp)} | {fmt(gp)} | "
                     f"{qm.get('wall_s','—')}s | {gm.get('wall_s','—')}s |")
    lines.append(f"\n**Tier 1: qwen {qwin}/6, glm {gwin}/6**\n")
    lines.append("## Tier 2.1 — planted-bug reviews (graded blind by GLM-5.4)\n")
    lines.append("| task | qwen found | glm found | qwen quality | glm quality | qwen FP | glm FP |")
    lines.append("|---|---|---|---|---|---|---|")
    qf = gf = qq = gq = 0
    for t in REVIEWS:
        s = js.get(t["id"], {})
        q, g = s.get("qwen"), s.get("glm")
        qn = sum(v["found"] for v in q["planted"]) if q else "—"
        gn = sum(v["found"] for v in g["planted"]) if g else "—"
        if isinstance(qn, int): qf += qn; qq += q["quality"]
        if isinstance(gn, int): gf += gn; gq += g["quality"]
        qfp = len(q.get("false_positives", [])) if q else "—"
        gfp = len(g.get("false_positives", [])) if g else "—"
        lines.append(f"| {t['id']} {t['name']} | {qn}/3 | {gn}/3 | "
                     f"{q['quality'] if q else '—'} | {g['quality'] if g else '—'} | {qfp} | {gfp} |")
    lines.append(f"\n**Tier 2.1: planted found — qwen {qf}/24, glm {gf}/24; "
                 f"mean quality — qwen {qq / max(len(js),1):.1f}, glm {gq / max(len(js),1):.1f}**\n")
    (RESULTS / "summary.md").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--models", default="qwen,glm")
    ap.add_argument("--tiers", default="reviews,bugfix")
    ap.add_argument("--only", default="")
    ap.add_argument("--judge-only", action="store_true")
    args = ap.parse_args()
    random.seed(20261213)
    tiers = [t for t in args.tiers.split(",") if t]
    only = set(args.only.split(",")) if args.only else None
    if not args.judge_only:
        for model_key in args.models.split(","):
            for kind in tiers:
                tasks = (REVIEWS if kind == "reviews" else BUGFIX)
                if only:
                    tasks = [t for t in tasks if t["id"] in only]
                run_tier(model_key, tasks, kind)
    judge_reviews()
    aggregate()


if __name__ == "__main__":
    main()
