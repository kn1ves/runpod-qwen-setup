# evals — Qwen4-35B (Basalt, local) vs GLM-5.3-Flash (z.ai) through OpenCode

Both contestants drive OpenCode itself (same build, same prompt, fresh sandbox per task).
Qwen runs against the local Basalt server at its home-PC context window (524288, `reasoning_effort`
high per `opencode.json`); GLM runs via the z.ai coding plan at its defaults. Judge: GLM-5.4,
blind — answers are anonymized as A/B (`results/key.json` holds the mapping), order randomized,
seeded (`random.seed(20261213)`).

## Tiers

| tier | tasks | grading |
|---|---|---|
| `reviews` (Tier 2.1) | 8 snippets, 3 planted issues each (24 total) | blind GLM-5.4 judge: planted-issue detection (`found`/`sound` per issue), review quality 1–5, false positives |
| `bugfix` (Tier 1) | 6 mini-SWE repos: exactly one failing test each | deterministic: full pytest suite must pass; `tests/` tamper-checked |

## Run

```bash
python3 evals/runner.py --models qwen,glm --tiers reviews,bugfix   # everything
python3 evals/runner.py --models glm --tiers reviews --only r01    # one task
python3 evals/runner.py --judge-only                               # (re)judge + aggregate
```

Runs are resumable: completed contestant runs (and judged reviews) are skipped.
Per run: `results/<model>/<task>/{sandbox/, answer.txt, transcript.jsonl, meta.json}`
plus `judge.json` for reviews. Aggregates: `results/summary.md`, `results/judge_scores.json`.

## Authoring new tasks

Add to `registry_reviews.py` (code + planted list with an `expect` line naming the mechanism the
review must mention) or `registry_bugfix.py` (files + reference fix). Every bugfix task must
verify: exactly one failing test before the fix, all passing after (see the check in the repo's
history / re-run the same pytest check).

## Caveats

- GLM-5.4 judging GLM-5.3-Flash carries self-family bias risk; the bugfix tier is immune
  (pure pytest), reviews are judge-only. Never let a contestant judge itself.
- Qwen's `reasoning_effort` is pinned `high`; GLM runs at plan defaults. Disclosed, not equalized.
- The judge scores `found` conservatively (mechanism must be named); quality is holistic.
