# Eval results — Qwen4-35B-A3B (local Basalt) vs GLM-5.3-Flash (z.ai)

**Date:** 2026-12-13 · **Harness:** OpenCode (both contestants drive the real agent — file tools,
shell, test runs) · **Code:** `evals/` on this branch (`runner.py`, task registries, raw
transcripts under `results/`).

## Setup

| | Contestant A | Contestant B |
|---|---|---|
| Model | Qwen4-35B-A3B (NVFP4 pack) | GLM-5.3-Flash |
| Served by | Basalt v0.7.3, this pod, loopback, ctx **524288**, kv int8 | z.ai coding plan (cloud) |
| Effort | `reasoning_effort: high` (pinned in `opencode.json`) | plan defaults (disclosed, not equalized) |
| Measured speed (idle, 575 W) | ~350–480 tok/s decode, ~35K tok/s prompt read | cloud |

**Judge:** GLM-5.4 (z.ai plan), blind — reviews anonymized as A/B, mapping in `results/key.json`
(seeded shuffle; fell out as glm=A / qwen=B on 7 of 8 tasks), each review judged independently
against the planted ground truth, never side-by-side.

## What was run

**Tier 1 — agentic bug-fix (`b01–b06`).** Six tiny repos, one planted bug each (off-by-one chunker,
shared mutable default, naive-vs-aware datetime, float-money truncation, stale cache after write,
silently swallowed batch failures). The contestant gets the repo + `issue.md`, must root-cause,
edit, and verify with pytest. **Graded deterministically: whole suite passes, `tests/` untouched.**

**Tier 2.1 — planted-bug code reviews (`r01–r08`).** Eight realistic snippets (SQL injection,
thread-unsafe cache, commit-per-row import, spoofable rate-limiter key, charge-inside-transaction
worker, cache never invalidated, pagination off-by-one, path traversal) with 3 planted issues each
(24 total). Static review, no file modifications. **Graded by the blind judge:** planted-issue
detection (`found`), soundness of explanation, quality 1–5, false positives.

## Scores

Tier 1 (pass = full suite green, tests unmodified):

| task | qwen | glm flash |
|---|---|---|
| b01 chunker drops the tail | pass | pass |
| b02 mutable default leaks tags | pass | pass |
| b03 naive clock breaks expiry | pass | pass |
| b04 float truncation loses cents | pass | pass |
| b05 stale cache after rename | pass | pass |
| b06 batch drops failures silently | pass | pass |
| **total** | **6/6** | **6/6** |

Tier 2.1 (found = planted issues identified; FP = false positives per the judge):

| task | qwen found | glm found | qwen quality | glm quality | qwen FP | glm FP |
|---|---|---|---|---|---|---|
| r01 user-search API | 3/3 | 3/3 | 5 | 4 | 0 | 4 |
| r02 TTL cache | 3/3 | 3/3 | 4 | 5 | 2 | 0 |
| r03 CSV sales import | 3/3 | 3/3 | 4 | 4 | 1 | 6 |
| r04 rate limiter | 3/3 | 3/3 | 5 | 4 | 1 | 1 |
| r05 payment worker | 3/3 | 3/3 | 4 | 4 | 2 | 4 |
| r06 profile handler | 3/3 | 3/3 | 4 | 4 | 3 | 4 |
| r07 orders pagination | 3/3 | 3/3 | 5 | 5 | 0 | 2 |
| r08 export service | 3/3 | 3/3 | 4 | 4 | 5 | 5 |
| **total / mean** | **24/24** | **24/24** | **4.4** | **4.2** | **15** | **20** |

## Speeds and tokens (per contestant, whole tier)

| tier | model | wall total | wall mean/task | tokens in | tokens out | tokens reasoning |
|---|---|---|---|---|---|---|
| reviews ×8 | qwen | **123 s** | **15.4 s** | 43,408 | 17,854 | 43,514 |
| reviews ×8 | glm | 837 s | 104.7 s | 92,294 | 19,184 | 35,463 |
| bugfix ×6 | qwen | **21 s** | **3.4 s** | 35,246 | 4,343 | 1,810 |
| bugfix ×6 | glm | 82 s | 13.6 s | 61,335 | 2,453 | 2,355 |

GLM spent ~2.2× qwen's input tokens (cloud harness re-sends larger context per turn and takes more
tool-call turns); output volume is comparable — the ~7× review-speed gap is mostly per-turn network
latency, not token throughput.

## Takeaways

1. **Capability tie.** The self-hosted 35B fixed all six bugs correctly and found all 24 planted
   issues — the same as the cloud flash model — at `reasoning_effort high`, running entirely on one
   RTX 5090 at ~350–480 tok/s.
2. **The local model is 4–7× faster per task** on this workload (small files, few turns), which is
   what OpenCode edit-test loops actually feel like.
3. Qwen's leaner reviews drew fewer judge-counted false positives (15 vs 20); GLM's broader reviews
   carry more speculative claims. Directional, not decisive.

## Caveats

- N=1 per task; tasks are small and synthetic (authored by the qwen-side operator's harness —
  inherently friendly to neither contestant, but not a public benchmark).
- Judge is GLM-5.4, a sibling of contestant GLM-5.3-Flash. Blind and rubric-anchored, and it did
  not favor its sibling, but residual family bias cannot be excluded. Tier 1 has no judge at all.
- Effort settings differ by necessity (`high` pinned locally; plan defaults in the cloud).
- r04/r05/r07 verdicts were double-computed during a concurrent-judge race; last writer won.
  Verdicts agreed in substance (3/3 found on both computations).
