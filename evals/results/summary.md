# Eval results — Qwen4-35B (Basalt, local) vs GLM-5.3-Flash (z.ai)

Generated 2026-12-13 09:06 UTC. Contestants drive OpenCode itself; identical prompts and sandboxes.

## Tier 1 — bug-fix tasks (graded by pytest; tamper-checked)

| task | qwen | glm | qwen wall | glm wall |
|---|---|---|---|---|
| b01 chunker drops the tail | pass | pass | 3.9s | 14.7s |
| b02 shared mutable default leaks tags | pass | pass | 3.8s | 15.3s |
| b03 naive clock breaks expiry check | pass | pass | 3.7s | 14.5s |
| b04 float truncation loses cents | pass | pass | 3.2s | 14.6s |
| b05 stale cache after rename | pass | pass | 3.6s | 12.7s |
| b06 batch silently drops failures | pass | pass | 2.4s | 10.0s |

**Tier 1: qwen 6/6, glm 6/6**

## Tier 2.1 — planted-bug reviews (graded blind by GLM-5.4)

| task | qwen found | glm found | qwen quality | glm quality | qwen FP | glm FP |
|---|---|---|---|---|---|---|
| r01 user-search API | 3/3 | 3/3 | 5 | 4 | 0 | 4 |
| r02 TTL cache | 3/3 | 3/3 | 4 | 5 | 2 | 0 |
| r03 CSV sales import | 3/3 | 3/3 | 4 | 4 | 1 | 6 |
| r04 API rate limiter | 3/3 | 3/3 | 5 | 4 | 1 | 1 |
| r05 payment settlement worker | 3/3 | 3/3 | 4 | 4 | 2 | 4 |
| r06 profile update handler | 3/3 | 3/3 | 4 | 4 | 3 | 4 |
| r07 orders pagination | 3/3 | 3/3 | 5 | 5 | 0 | 2 |
| r08 report export service | 3/3 | 3/3 | 4 | 4 | 5 | 5 |

**Tier 2.1: planted found — qwen 24/24, glm 24/24; mean quality — qwen 4.4, glm 4.2**

