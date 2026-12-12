# context.md — Qwen4-35B-A3B trial pod: what was done and why

Written 2026-12-12, after setup completed and passed all tests. This file is the
single source of truth for any coding agent working on this pod. Read it before doing
anything. Check live state with `make status` (in this directory) instead of assuming.

If you learn something new, append it to §8 (gotchas) and update §2–§5 numbers. Label
every number **[measured]** or **[estimate]** — this user notices and values corrections.

---

## 1. Mission

The user rented this pod for ~1 week to evaluate Qwen4-35B-A3B before a home PC upgrade:

| | Now (home) | Planned |
|---|---|---|
| CPU | Ryzen 7 5800X | unchanged |
| RAM | 16 GB | 64 GB (required regardless of GPU choice) |
| GPU | RTX 3060 Ti 8 GB | RTX 5070 Ti 16 GB (Blackwell, sm_120) |

Three goals: (1) run the model — **done**; (2) OpenCode pointed at it — **done, tool
calling verified end to end**; (3) one open-source contribution via OpenCode — **pending,
repo not chosen yet**. Pod results double as purchase evidence; report speeds honestly.

## 2. Pod facts [measured]

| Item | Value |
|---|---|
| GPU | RTX A4000, 15352 MiB usable (ECC reservation; budget 15.0 GiB) |
| RAM limit | cgroup `memory.max` = 38999998464 B ≈ 36.3 GiB (advertised 31 GB) |
| CPU quota | 8.5 cores; `nproc` lies (reports host's 80) |
| Disk | overlay 100 GB; 54 GB used / 47 GB free after full setup |
| Swap | none; container is killed on RAM overrun |
| Nginx | base image runs nginx on **0.0.0.0:8081** — port taken, do not use |
| Network | nothing exposed; engine binds 127.0.0.1 only (`ss`-verified) |

## 3. What is running [measured]

- **Strata 0.2.29** serving `http://127.0.0.1:8080/v1`, API key `sk-pod-local`,
  `--access local`. Model id: **`qwen4-35b-a3b-ud-iq4_xs`**, context 131072,
  `--kv int8 --mtp on --drafting mtp --vision off --parallel 1`.
- The launcher daemonizes: the `strata` tmux session exits after "Strata is serving"
  while the engine keeps running (`python3 -m serve.server` + `strata --serve` processes).
  Stop: `make stop`. Relaunch: `make launch`. Engine log:
  `~/.local/state/strata/launch/ud-iq4_xs-128k.engine.log` (also `make logs`).
- **OpenCode** installed; `~/.config/opencode/opencode.json` has `strata` (8080) and
  `llamacpp` (8082) providers, `reasoning_effort: high` pinned in both.
- **TUI tool-call test PASSED** (2026-12-12) — the last unverified integration point.
- **llama.cpp** built (`~/llama.cpp/llama-server`), not running. A/B: `make ab`
  (port 8082, requires stopping Strata first; launch flags unverified — see §10).

## 4. Disk map [measured]

| Item | Size | Where |
|---|---|---|
| GGUF shards (weights + engram) | 31 GB | `~/models/Qwen4-35B-A3B-GGUF/UD-IQ4_XS/` |
| mmproj-BF16.gguf (required even with `--vision off`) | 0.9 GB | same folder |
| Strata prepared trunk + expert profile | ~20 GB | `~/models/qwen4-35b-a3b/prepared/` |
| Strata pack + engine components | ~2 GB | `~/packs/`, `~/.local/share/strata/` |
| llama.cpp repo + build + binaries | ~3 GB | `~/llama.cpp/` |
| OpenCode + configs + pod-setup | < 1 GB | `~/`, `~/.opencode/` |

First launch on a fresh pod writes ~21 GB (the trunk) — this killed the previous 60 GB
pod. `MIN_FREE_GB=8` in `config.env` is the abort line; preflight demands ≥55 GB for a
*fresh* setup and will FAIL by design on an already-set-up pod like this one.

## 5. Performance on this pod [measured]

- Decode: 68 tok/s cold first call → **~105 tok/s warm** (MTP drafting active).
- Prompt-processing tok/s: not yet measured.
- Steady state: GPU 14.4/15.35 GiB, RAM ~22 GB anon (judge by `memory.stat` anon, not
  `memory.current` — the rest is reclaimable page cache).
- For comparison [from a 5060 Ti video transcript, same 448 GB/s]: llama.cpp tuned ~82,
  Strata MTP ~139 tok/s. This pod is slower, as predicted (weaker compute). DFlash2
  numbers are irrelevant here — DFlash2 doesn't exist for Qwen4 (Qwen3.8-Flash-Next only).

## 6. Decisions — do not re-litigate without new evidence

| Decision | Choice | Reason |
|---|---|---|
| Quant | UD-IQ4_XS (unsloth) | 95.2% of BF16 on Unsloth's suite; tool calling statistically tied with Q8 |
| Primary engine | Strata | Ampere-capable, loads Unsloth GGUFs directly, OpenCode supported, RAM-streamed KV |
| Reference engine | llama.cpp | quality numbers were measured on it; A/B fallback |
| Basalt | not on this pod | Blackwell-only (sm_120); revisit on the home 5070 Ti |
| Context | 131072 | matches OpenCode compaction; 1.000 RULER-style at 128K; 262144 fits RAM if asked |
| Sampling | temp 1.0, top_p 0.95, top_k 20, min_p 0.0 | Unsloth coding/agentic recommendation |
| Reasoning effort | pinned `high` | template has off/low/high/xhigh; `medium` → HTTP 400 |

## 7. Hard constraints

- Never expose the API: no `--access lan`, no 0.0.0.0 binds, no published ports.
- One engine at a time; 15 GiB VRAM cannot hold two (`make ab` refuses if Strata serves).
- Keep both GGUF shards AND mmproj — Strata refuses incomplete sets.
- Builds with `-j8` only (`nproc` reports 80; 80 compilers exhaust container RAM).
- `export`s don't survive new sessions; `source ~/.bashrc` first (or use make targets).
- No swap: watch `df` during any first launch; abort below `MIN_FREE_GB`.

## 8. Gotchas (all verified this session, Strata 0.2.29)

1. `apt-get update` before installing anything — fresh containers have empty lists.
2. `mmproj-BF16.gguf` required by Strata's completeness check even with `--vision off`.
3. Strata writes ~21 GB of prepared files at first launch (trunk + pack) — not GGUF copies.
4. `--listen 127.0.0.1` is rejected ("no longer an address of this computer"); use
   `--access local`, which still binds loopback only.
5. `--family qwen` prefix-matches the wrong family (Qwen3.8-Flash-Next). Exact family:
   `qwen4-35b-a3b`; exact ids via `strata scan --output json`.
6. Strata's `/v1/models` id = `<family>-<size>` lowercased; it matched opencode.json on
   first try, but always reconcile (§3 script warns).
7. `reasoning_effort: medium` → HTTP 400; `high` verified working.
8. 8081 is occupied by RunPod's nginx → llama.cpp lives on 8082.
9. RAM pressure signal = `anon` in `memory.stat`, not `memory.current`.
10. RunPod disk grew 60→100 GB specifically because of gotcha 3; disk is still finite.

## 9. The toolkit (this directory)

`make all` = preflight → deps → engines → llamacpp → model → config → launch → shakedown,
unattended, idempotent, ~55 min on a fresh pod. Steps are individually runnable.
`status stop restart logs ab` are day-to-day. Knobs in `config.env`. Redeploy by tarring
this directory to a new pod and running `make all`. Do not `make -j`.

## 10. Open items / unverified

- **Next step:** contribution repo — ask the user, clone under `/root/repos/`, run
  `opencode` there, `/init` first, scope small (docs / good first issue / tests).
- llama.cpp A/B launch flags (`--moe-cache-mib`, `--spec-type draft-mtp`,
  `--spec-draft-n-max`) unverified against the built revision; fallback documented in
  `scripts/08-llamacpp-ab.sh` (drop `--moe-cache-mib`, use `-ngl 28`).
- Prompt-processing tok/s unmeasured on this pod.
- `scp` through RunPod's SSH gateway unverified.
- Strata's numerical fidelity vs llama.cpp on identical weights: no published KLD; if
  output looks off, A/B against llama.cpp on the same prompt.
- Home-build questions (Basalt `--expert-profile --max-running 1 --ple-io ram`, NVFP4
  quant, used-3090 alternative) are deferred until pod results are collected.

## 11. Working with the user

Technical; wants exact, copy-pasteable commands in order, with short explanations, and
says explicitly whether a step is a check or an action. Follows instructions literally.
Ask before anything destructive, before changing network exposure, and before large
downloads. Label measured vs estimated numbers — earlier estimates revised by evidence
were noticed and appreciated.

## 12. Sources

Unsloth's Qwen4 guide and the GGUF repo README; llama.cpp PR #33626; Strata README,
install script, 0.2.x release notes and `--help` output; OpenCode provider docs; the
5060 Ti transcript (on the user's local machine, `/home/kn1ves/rtx-5060-ti-transcript.md`);
Terminal-Bench 4.1 / DeepSWE v1.1 leaderboards.
