# Eval results — Qwen4-35B (Basalt, local) vs GLM-5.3-Flash (z.ai)

Generated 2026-12-13 08:37 UTC. Contestants drive OpenCode itself; identical prompts and sandboxes.

## Tier 1 — bug-fix tasks (graded by pytest; tamper-checked)

| task | qwen | glm | qwen wall | glm wall |
|---|---|---|---|---|
| b01 chunker drops the tail | — | — | —s | —s |
| b02 shared mutable default leaks tags | — | — | —s | —s |
| b03 naive clock breaks expiry check | — | — | —s | —s |
| b04 float truncation loses cents | — | — | —s | —s |
| b05 stale cache after rename | — | — | —s | —s |
| b06 batch silently drops failures | — | — | —s | —s |

**Tier 1: qwen 0/6, glm 0/6**

## Tier 2.1 — planted-bug reviews (graded blind by GLM-5.4)

| task | qwen found | glm found | qwen quality | glm quality | qwen FP | glm FP |
|---|---|---|---|---|---|---|
| r01 user-search API | —/3 | —/3 | — | — | — | — |
| r02 TTL cache | —/3 | —/3 | — | — | — | — |
| r03 CSV sales import | —/3 | —/3 | — | — | — | — |
| r04 API rate limiter | —/3 | —/3 | — | — | — | — |
| r05 payment settlement worker | —/3 | —/3 | — | — | — | — |
| r06 profile update handler | —/3 | —/3 | — | — | — | — |
| r07 orders pagination | —/3 | —/3 | — | — | — | — |
| r08 report export service | 3/3 | 3/3 | 4 | 4 | 5 | 5 |

**Tier 2.1: planted found — qwen 3/24, glm 3/24; mean quality — qwen 4.0, glm 4.0**

