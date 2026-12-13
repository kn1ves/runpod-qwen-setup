# context.md — Qwen4-35B-A3B on Basalt (Blackwell pod): plan, state, gotchas

Written 2026-12-13, before the pod existed, by an agent with no access to the hardware. This file is
the single source of truth for any coding agent working on this pod. Read it before doing anything.
Check live state with `make status` instead of assuming.

Every fact and number carries a label. Promote it as you verify it.

- **[measured]** measured on a pod by us.
- **[source]** read from the Basalt v0.7.3 release archive itself: its server code, binaries or docs.
  Read, not run.
- **[doc]** from upstream documentation at tag `v0.7.3`, or another primary page. Not run.
- **[third party]** somebody else's published number. Not checked by us.
- **[user]** the user said so. **[estimate]** a guess.

If you learn something new, append it to §8 and update §2–§5 and §9. The user notices and values
corrections.

---

## 1. Mission

The user rents pods to evaluate Qwen4-35B-A3B before a home PC upgrade:

| | Now (home) | Planned |
|---|---|---|
| CPU | Ryzen 7 5800X (Zen 3, 8 cores, PCIe 4.0, AVX2) | unchanged |
| RAM | 16 GB DDR4 | 64 GB (required regardless of GPU choice) |
| GPU | RTX 3060 Ti 8 GB | RTX 5070 Ti 16 GB (Blackwell, sm_120) |

Three goals: (1) run the model; (2) OpenCode pointed at it; (3) one open-source contribution made
through OpenCode. Goals 1 and 2 are done on Strata (RTX A4000 pod, 2026-12-12; the record is this
file on the `main` branch). This pod repeats them on **Basalt**, the Blackwell-only fork of Strata,
and it is where goal 3 should happen.

**What this pod can and cannot tell you about a 5070 Ti.** The pod's RTX 5090 has 32 GB, so Basalt
keeps all 10,240 experts in VRAM [doc]. A 5070 Ti has 16 GB and leaves the rest in RAM (on a 5060 Ti,
6,833 of 10,240 were on the card at start [third party]). The 5090 also has 1,792 GB/s of memory
bandwidth against 896, and 21,760 CUDA cores against 8,960 [doc: GPU spec pages]. The pod's host is
unknown until `make bench-hardware`; the 5800X offers PCIe 4.0 and DDR4. Therefore:

- A native run measures a 5090. It proves the engine, the OpenCode integration and the engine's
  behavior. It says nothing about 5070 Ti speed.
- `make emu` caps the VRAM budget at 16 GB, so the engine spills experts to RAM and evicts them as
  the context grows, as it will on the 5070 Ti. Its speed is an **upper bound**: every other
  difference favors the pod.
- The best speed evidence for a 5070 Ti is already published: 19 community benchmark rows measured
  on real 5070 Ti cards with this engine and this pack (§5). Nothing measured here will beat that as
  purchase evidence.

Pod results double as purchase evidence; report speeds honestly.

## 2. Pod facts

Stated by the user [user]; everything else measured with `make preflight` on 2026-12-13 [measured].

| Item | Value |
|---|---|
| GPU | RTX 5090, 32,607 MiB, compute cap 12.0 |
| RAM | cgroup limit ≈ 131 GiB — the "60 GB" [user] was an understatement |
| CPU | cgroup quota 27.2 cores — the "15 vCPU" [user] was an understatement |
| CUDA | toolkit 13.3 on the template; cuBLAS 13 on the loader's path |
| OS of the template | Ubuntu 24.04, glibc 2.39, GLIBCXX_3.4.32 present |
| Driver | 595.112.07 — R580+ satisfied; not a 615 build, so the 615.71.09 loop bug (§8b-4) is moot |
| Disk | overlay `/`: 117 GB free before the pack |
| cgroup limits | `memory.max` 140999999488 (~131 GiB); `cpu.max` 2720000 100000 (27.2 cores) |
| Port 8081 | RunPod's nginx, confirmed via `ss -tlnp` (it also holds 3001 and 8001); 8080 free |
| Power limit, PCIe link | 575 W; PCIe 5.0 x16 (current = max). `make bench-hardware` still owes the CPU/RAM figures |

`nproc` and `free` report the host inside a container; trust the cgroup files [measured on the
previous pod].

## 3. What is running

Basalt v0.7.3, **native** profile, up as of 2026-12-13 [measured]: `http://127.0.0.1:8080/v1`, model
id `qwen4-35b-a3b-nvfp4`, **ctx 524288** — the setting chosen for the planned RTX 5070 Ti (emu16
sweep, §5); the 32 GB card could carry more but the evals should match the home PC, kv int8,
ple-io ram, api-key on. tmux session `basalt`; server
log `~/basalt.log`; engine log `~/.cache/basalt/2b6e2668d86e1b56/engine.log`. Loaded in ~9 s (cuda0
19.1 GiB, n-gram table 10.7 GiB in RAM); idle VRAM 21.3/32.6 GiB, RAM anon ~33 GB, pool=26 workers.
OpenCode's default model (`~/.config/opencode/opencode.json`) is `basalt/qwen4-35b-a3b-nvfp4`, with
`limit.context` 1048576 to match the engine: a new
`opencode` session runs on Qwen, verified by having it create a file and run `cat` in
`~/repos/scratch` [measured]. Day to day: `make status` / `make restart` / `make logs`.

## 4. Disk map

| Item | Size | Where |
|---|---|---|
| `Qwen4-35B-A3B-NVFP4.basalt` | 34.4 GB (34,384,266,513 B) [source: HF file listing, matches the model card] | `$PACK_PATH` in `config.env` |
| Basalt v0.7.3 archive | 84.6 MB [source: downloaded, checksum matches] | unpacked to `~/basalt-v0.7.3-linux-x64/` |
| of which `bin/basalt` | 220 MB [source] | |
| `.venv` for the server | nine pinned packages, no torch [source]; well under 1 GB [estimate] | beside the binary |
| OpenCode + this repo | < 1 GB [estimate] | |

About 36 GB in all; a fresh setup needs >= 50 GB free (`MIN_FREE_SETUP_GB`; preflight enforces).
Unlike Strata, Basalt writes no prepared copy of the weights.
Downloaded and verified 2026-12-13 (43 s); after the whole setup: 33 GB used, 78 GB free on
`/` [measured].

## 5. Performance

**Others' numbers**, all with this engine and this pack. The community rows share one preset
(`--gpu 0 --max-context 66661 --kv int8`), were taken on Basalt 0.7.1–0.7.2 on short fixtures, and
are self-reported [third party].

| Setup | Prompt read, 16K / 64K tokens | Decode: conversation / structured / prose | Source |
|---|---|---|---|
| RTX 5090, median of 15 community rows | 20,512 / 25,035 tok/s | 481 / 1,126 / 401 tok/s | community table |
| RTX 5070 Ti, median of 19 rows (prose 186–275) | 11,360 / 14,501 | 294 / 697 / 252 | community table |
| RTX 5070 Ti, Ryzen 9 5900X, 64 GB, PCIe 4.0 x16: closest to the home PC | 9,158 / 14,501 | 272 / 699 / 226 | one community row |
| RTX 5090 at 400 W, context 262144, upstream's bench | 32K: 31,173 | 445 / 1,080 / 369 (drafter off: 313 flat) | Basalt docs |
| RTX 5060 Ti 16 GB (the video) | ~5,000 | ~189 short prompt; 175 at a 917,504 window; 73 with 800K tokens loaded | video transcript |
| RTX 5060 Ti 16 GB, PCIe 4.0 x8, Ryzen 7 5700X, 31 GB DDR4 | 8,069–9,503 on 45K–179K-token prompts | 157–165 short prompt; 91–110 with 45K–179K loaded | one GitHub comment |
| RTX A4000 16 GB on Strata (our previous pod) | not measured | ~105 warm | [measured 2026-12-12] |
| **This pod, native** [measured 2026-12-13, shakedown single runs, 575 W, v0.7.3] | 36,387 on one fresh 28.8K-token prompt (16K/64K fixtures pending `make bench`) | 400 (512-tok story, thinking off) / pending / 478 (short tool turn, effort `high`); drafts accepted 56–72% | shakedown, not `basalt-bench` |
| **This pod, emu16** [measured 2026-12-13, needle sweep, 575 W, v0.7.3] | 35.5K / 33.2K / 28.9K at 119K / 236K / 472K loaded; 15.3K at 798K loaded | 341 / 315 / 293 full-window decode at those depths; 261 at 798K (hit 68%); short-context decode 333–354 | emu16 = upper bound for a real 5070 Ti (pod CPU/RAM faster, §8b-16) |

How to read it: prose is what most of a coding reply feels like; "structured" is JSON and tool
arguments, where the drafter keeps nearly every draft. On a 5070 Ti the slowest prompt reads belong
to the rows with a ~14 GB/s host link (PCIe 3.0 x16 or 4.0 x8). Among PCIe 4.0 x16 rows the two on
Zen 5 CPUs match 5.0 x16 and the Zen 3 one is slower: Basalt gives the CPU a share of the prompt's
experts (60% by default) [doc], so the CPU counts.

**Our numbers**, all [measured 2026-12-13, v0.7.3, native, 575 W]:

- Shakedown single runs: decode ~400 tok/s (512-tok story, thinking off, drafts 56–72% accepted);
  478–480 tok/s on short tool turns at effort `high`; prompt read 36.4K tok/s on a fresh 28.8K prompt.
- **The context sweep** (`needle.py`, three codes, fill 0.9/0.99; `--max-context` raised per rung):

  | window filled to | prompt read | decode, window full | expert hit | VRAM at full pool |
  |---|---|---|---|---|
  | 237K | 33,122 tok/s | 404 tok/s | 100% | — |
  | 473K | 28,937 | 354 | 100% | — |
  | 709K | 25,823 | 336 | 100% | — |
  | 944K | 23,363 | 284 | 99.9% | 31.3 GiB |
  | 1,041K (99% of full) | 21,924 | 266 | 98.8%, pcie 0% | 31.3 GiB, 1.3 GiB free |

  No eviction cliff anywhere: unlike the video's 5060 Ti (experts 6,833 → 667 by 890K), every
  expert stays in VRAM to 99% of the full window. The decay above is attention over the context
  itself. Parking a ~1M-token conversation costs ~18 GB of RAM anon (33 → 51.6 GB across the big
  needles) — fine within the 131 GiB cgroup limit.
- **The emu16 sweep** (16 GiB budget via `--vram-reserve-mib`, the 5070 Ti emulation): the engine
  self-caps max-context at **886,784** on that budget and splits the pack 13.0 GiB experts in VRAM +
  6.6 GiB resident RAM copy. The knee: windows to **524288 keep near-native depth performance**
  (full-window decode 293 tok/s = 86% of short-context, expert hit 96.8%); at the 886,784 cap with
  798K loaded the read halves (hit 39.6%) and decode hits 68% expert hit. `CONTEXT` was set to
  **524288** on this basis (§6) — it is the largest window that stays performant when full on a
  16 GB-class budget.

## 6. Decisions

| Decision | Choice | Reason |
|---|---|---|
| Engine | Basalt v0.7.3 | Blackwell-only fork of Strata; the engine the 5070 Ti will run |
| Pack | `Qwen4-35B-A3B-NVFP4.basalt` (jesdga) | built from Qwen's BF16 checkpoint; KLD ~0.07, top-1 93.7% on upstream's suite [doc]. The MXFP8 pack is 61.9 GB and for 96 GB cards; STQ packs fit smaller cards at a quality cost |
| Quant | the Strata pod's "UD-IQ4_XS" does not apply | Basalt reads `.basalt` packs, not Unsloth GGUFs, for this model [doc] |
| KV cache | int8 | upstream's recommendation; fp16 is the default, nvfp4 costs quality [doc] |
| n-gram table | `--ple-io ram` | locks 10.73 GiB and reads rows faster [doc]; the pod and the home PC have the RAM |
| Context | 524288 | [measured 2026-12-13] the 5070 Ti knee from the emu16 sweep (§5): the largest window that stays performant at full depth on a 16 GB budget; the engine's hard cap there is 886,784, and the pod could carry 1,048,576 but that headroom does not transfer to the home card. The community bench preset (66661) is unaffected — but `make bench` standard passes `--max-context $CONTEXT`, so its rows will be at 524288, not comparable to community rows; decide before phase 8 |
| Drafter | the default (DFlash 2 on one card) | fastest on structured output, a little slower on prose than MTP [doc] |
| Reasoning effort | `high` | pinned for OpenCode; valid on both engines |
| Sampling | the pack's defaults | temperature 1.0, top-p 0.95, top-k 20 [doc], as before |
| llama.cpp | removed | the user's decision on this branch |
| Second profile | `make emu` | the only way this pod can show 16 GB behavior |
| Contribution | a community benchmark row to jesdga95/basalt | upstream asks for exactly this and it is small. A proposal: the user decides |

## 7. Hard constraints

- Never expose the API: `HOST=127.0.0.1` only, no published ports.
- One engine at a time. `basalt-bench` starts its own engine, so stop the server first.
- The GPU driver belongs to the pod's host and cannot be changed from inside. If it is unsuitable,
  the pod has to be replaced: stop and tell the user.
- Every speed you report names the GPU power limit it was taken at.
- Do not change the power limit, terminate the pod, or download another pack (26–62 GB) without asking.
- `export`s do not survive new sessions; use make targets or `source config.env`.
- Ask before anything destructive.

## 8. Gotchas

**8a. Carried over from the Strata pod** (verified there; independent of the engine):

1. `apt-get update` before installing anything.
2. 8081 was RunPod's nginx; verify on this pod.
3. `nproc` and `free` report the host; use the cgroup files.
4. RAM pressure is `anon` in `memory.stat`, not `memory.current`.
5. Any build uses `-j8`, never `$(nproc)`.

**8b. Basalt v0.7.3** (read from the release archive and the docs at the tag; none of it has been run):

1. It is not Strata. The config is a JSON file (`"version": 2`), the model id is the config's
   `alias`, the API key can only come from the command line (`--api-key` or `--api-key-file`), and
   the server binds `127.0.0.1` by default.
2. **`main` is ahead of the release.** Use the docs at the tag:
   `https://github.com/jesdga95/basalt/blob/v0.7.3/docs/…`. On `main` but not in v0.7.3: `uv sync`
   and `pyproject.toml` (0.7.3 ships `requirements.txt`), `--web-port`, the `dmtp` drafter, and a
   544 MiB default VRAM reserve (0.7.3: 700, lowered to 300 on small cards). `basalt-device` and
   `basalt-plan` are documented at the tag but are not in the release archive's `bin/` [source].
3. The release archive needs glibc >= 2.38 and `GLIBCXX_3.4.32`, so Ubuntu 24.04. It does not start
   on 22.04.
4. Driver R580 or newer; Linux 615 builds before 615.71.09 make replies loop endlessly [doc].
5. `reasoning_effort` for this model is `none`, `low`, `medium`, `high`, `xhigh` or `max`: the live
   `/v1/models` list carries `xhigh` too, which the docs at the tag omitted [measured 2026-12-13].
   The Strata pod's "`medium` gives HTTP 400" was Strata's.
6. DFlash 2 **does** exist for Qwen4 here and is the default drafter. The Strata pod's note said
   otherwise about Strata 0.2.29.
7. On a 32 GB card every expert is in VRAM, so a native run never exercises the RAM expert path.
8. `/health` answers 200 with `"loaded": false` and a `"percent"` while loading, and `"loaded": true`
   after [source]. The server exits with status 2 on a startup error (a refused setting, a bad
   config, a Python older than 3.12) [source].
9. Each request ends with a console line `[server] s1 done  pp=… tg=… acc=… hit=… pcie=…`, and the
   chat response carries the same figures under `timings` (`prompt_per_second`,
   `predicted_per_second`, `draft_n_accepted`) [source].
10. The engine's own log is `~/.cache/basalt/<id>/engine.log` [doc].
11. The community bench writes into a **git checkout** (`--community-dir`); the release archive has
    no `docs/community` [source].
12. The release binary has **no `doctor` subcommand** — its usage lists only `serve`, `--version`
    and `generate` (main-lead, like §8b-2). `02-install-engines.sh` was written expecting one and
    died on it; replaced with `--version` + `--list-flags` [measured]. `bin/` holds `basalt`,
    `basalt-bench`, `basalt-probe`, `basalt-vision` — no `basalt-device`/`basalt-plan`, as §8b-2
    said.
13. `--list-flags` prints one flag per line, already lowercase with leading dashes, so the launch
    gate's loose match works [measured] — this closes 8c-a.
14. The API refuses `prompt_tokens + max_tokens > context` with a clean HTTP 400 ("requests are never
    truncated"); `--fit-max-tokens` (or config `"fit-max-tokens": true`) is the opt-in shorten-it
    flag [measured — a needle at fill 1.0 overshoots the window and 400s; use fill <= 0.99 there].
15. `make stop` ran clean on the first try (server gone, "GPU holds 2 MiB"); `status.sh` and
    `needle.py` also passed their first runs [measured].
16. On a 16 GiB budget (`make emu`) the engine itself caps max-context at **886,784** (native: the
    full 1,048,576) and starts with the experts split 13.0 GiB VRAM + 6.6 GiB resident RAM copy
    [measured]. Pod emu16 numbers are an **upper bound** for a real 5070 Ti: the resident-expert
    tier runs on the pod's 27-core host and fast RAM; the home 5800X/DDR4 will degrade harder at
    depth (video: 73 tok/s decode at 800K loaded vs our emu's 261).
17. Home-PC display note: the 5800X has no iGPU, so the user's 34" ultrawide hangs off the card.
    A desktop idles at ~300–800 MiB of VRAM [third party, typical]; it comes out of the expert
    cache's budget and the engine adapts — expected dip ≈ 1–2 points of hit rate. Nothing structural.

**8c. Unverified points in the scripts.** Each is the first thing to check in the step that uses it:

- a. ~~The output format of `bin/basalt --list-flags`~~ RESOLVED [measured]: one flag per line,
  lowercase, leading dashes (§8b-13).
- b. Whether the Python server's command line carries the config path. `stop.sh` and `status.sh`
  look for it, or for `bin/basalt serve`.
- c. Whether interrupting the tmux pane (`C-c`) stops the server cleanly.
- d. Whether `--vram-reserve-mib` shrinks the expert cache the way `make emu` assumes.
- e. The spelling `--set "--kv int8"` for `basalt-bench` (names without dashes are the alternative).
- f. The `/tokenize` response shape that `needle.py` uses (it falls back to an estimate).
- g. RESOLVED [measured]: the automatic count respected the quota — `pool=26` on the pod's 27.2-core
  cgroup quota (workers plus the host thread fit it), shown by the start-up line
  `auto ram-experts=10.4GB pool-affinity=auto pool=26`.

## 9. The toolkit (this directory)

`make all` = preflight → deps → engines → model → config → launch → shakedown, unattended and
idempotent. Every step runs on its own. Day to day: `status stop restart logs`. Knobs are in
`config.env`. Redeploy by cloning this branch on a new pod and running `make all`. Do not `make -j`.

What has been checked, per file. First runs happened on the pod 2026-12-13 (preflight, deps,
engines, model — two script bugs found and fixed, see the table and §8b-12); the config/launch/
shakedown/stop/status scripts were still awaiting their first run as of this line.

| File | Basis |
|---|---|
| `preflight.sh` | ran on the pod 2026-12-13; one bug found (nvidia-smi queried without `nounits`) and fixed [measured] |
| `01-deps.sh` | ran clean on the pod [measured] |
| `02-install-engines.sh` | ran on the pod; the `basalt doctor` step does not exist in the release (§8b-12) and was replaced with `--version` + `--list-flags` [measured] |
| `03-download-model.sh` | ran on the pod: 34.4 GB in 43 s, size and sha256 gates passed [measured] |
| `04-config.sh` | config keys from the v0.7.3 README and examples [doc] |
| `05-launch.sh` | ran clean on the pod: the flag gate passed against `list-flags.txt`, loaded in 7.4 s, READY after 20 s [measured] |
| `06-shakedown.sh` | ran clean end to end: 6/6 PASS on the first try [measured] |
| `07-bench.sh` | flags from the v0.7.3 diagnostics table [doc]; not run |
| `stop.sh` | ran clean on the pod: server gone, "GPU holds 2 MiB" [measured] (as were `status.sh` and `needle.py`, six sizes) |
| `needle.py` | written blind; not run |

When a script breaks on the pod, fix the script and commit the fix, so that `make all` stays a true
description of the setup.

## 10. The plan

In order. `[check]` only reads; `[action]` changes something. Record results in §2–§5 and promote
labels as you go. If time runs short, the earlier phases matter more.

> **Progress 2026-12-13:** phases 1–5 and 7's file+shell test done [measured] (§2–§5); **phase 9
> done**: the native sweep to the full 1,048,576 window passed with no expert eviction, and the emu16
> sweep found the 5070 Ti knee — `CONTEXT` is now **524288** (§5, §6, §8b-16). **Evals run**
> (`evals/`, this branch): Qwen4-35B vs GLM-5.3-Flash through OpenCode — Tier 1 bug-fix 6/6 both
> (pytest-graded), Tier 2.1 planted-bug reviews 24/24 detection both, blind-judge quality 4.4 vs 4.2,
> qwen ~4–10× faster per task (`evals/results/summary.md`). Open: phase 6 (idempotency), 7's "one
> small real task", phase 8 (benches — stop the server first), phases 10–12.

**0. Before the session** (the user, at pod creation) — [action] a template on Ubuntu 24.04 with
CUDA 13.2; disk >= 80 GB; no public ports, SSH only; this branch on the pod.

**1. Facts** — [check] `make preflight`, then fill §2. If it FAILs, stop and tell the user: that
means the pod (template or host) is wrong, not the scripts.

**2. Install** — [action] `make deps engines`. Read what `basalt doctor` prints. [check]
`~/basalt-v0.7.3-linux-x64/bin/basalt --version`, and the output of `--list-flags` (8c-a).

**3. Pack** — [action] `make model`: a 34.4 GB download, then size and sha256 gates (the hash alone
reads all 34 GB). Time the download.

**4. Config** — [action] `make config`. [check] Read both JSON files it wrote.

**5. First launch, native** — [action] `make launch`. It prints the first 40 start-up lines: the
load time, the expert cache, the KV line, the automatic `pool-workers` count (8c-g). Right after,
record VRAM and RAM in use. [action] `make shakedown`: it must end with `shakedown PASSED`.

**6. Idempotency** — [action] `make stop`, then `make all`. It must run end to end without help, the
pack step taking seconds. This is what "reproducible" means here.

**7. OpenCode on the native profile** — [action] goal 2. In `~/repos/scratch`, have `opencode`
create a file and run a shell command; both tool calls must execute. Then one small real task with
several steps.

**8. Native numbers** — [action] `make stop`, `make bench`, `make bench-hardware`. Compare with the
5090 row in §5: a result far below the community median points at the pod (power limit, an x8 slot,
a shared host), not at the engine. Record the power limit, the PCIe link and the RAM speed beside
the numbers.

**9. The 16 GB profile** — [action] `make emu`. [check] From its start-up lines and `nvidia-smi`:
VRAM in use near 16 GB, and only part of the experts in VRAM (8c-d). If all 10,240 are in VRAM the
reserve did not bite: write down what the log says, then try `EXTRA_FLAGS='--expert-cache N'` with
N taken from the log's own figure. [action] `make shakedown`. [action]
`python3 scripts/needle.py --tokens 131072`. [action] a context sweep, one relaunch each:
`EXTRA_FLAGS='--max-context 262144' make emu`, then 524288, with the needle at each size and the
expert count recorded as the window fills. This is the video's "where it runs out of room", on
this card.

**10. OpenCode on the 16 GB profile** — [action] the same tasks as phase 7. This is the closest this
pod gets to the home PC; say so when reporting it.

**11. Contribution (goal 3), through OpenCode** — [action] the user forks jesdga95/basalt on GitHub
and signs in `gh`; never store a token in this repo. [action]
`git clone --branch v0.7.3 https://github.com/<fork>/basalt ~/repos/basalt`. [action] `make stop`,
then `make bench-community SUBMITTER=<name>`. [check] read the new file under
`docs/community/runs/qwen4-35b-a3b/` and run `python3 tools/check_benchmarks.py --fix docs/community`
in the checkout. [action] from OpenCode, on a branch: commit that one file, push, open the pull
request. It fills `.github/PULL_REQUEST_TEMPLATE.md` in full ("n/a" and the reason where a section
does not apply), states the power limit, and names no person and no serving configuration. Search
open pull requests for the same row first. Ask the user before pushing.

**12. Write-up** — [action] fill the two empty rows of §5 and §2–§4 with [measured] values; report
with the caveats from §1.

## 11. Working with the user

Technical; wants exact, copy-pasteable commands in order, with short explanations, and says
explicitly whether a step is a check or an action. Follows instructions literally. Ask before
anything destructive, before changing network exposure, and before large downloads. Label measured
vs estimated numbers: earlier estimates revised by evidence were noticed and appreciated.

## 12. Sources

- Basalt at tag `v0.7.3` (released 2026-12-11): README; `docs/platforms.md`;
  `docs/configuration/{index,diagnostics,sampling,gpus,adaptive}.md`; `docs/running.md`;
  `docs/models/{index,qwen4-35b-a3b}.md`; `docs/precision/qwen4-35b-a3b.md`; `docs/community.md`;
  `CONTRIBUTING.md`; the release archive itself (checksum, layout, `serve/*.py`, flag strings in
  `bin/basalt`); `include/basalt/models/vram_reserve.hpp`.
- Hugging Face `jesdga/Qwen4-35B-A3B-Basalt`: the model card and the file listing (size, LFS sha256).
- The community benchmark table: `docs/community/runs/qwen4-35b-a3b/*.json` at v0.7.3 (109 rows; 19
  on a single RTX 5070 Ti with the NVFP4 pack, 15 on a single RTX 5090).
- RunPod's `runpod/containers` README (its CUDA 13.2 images are built on Ubuntu 24.04).
- GitHub issue jesdga95/basalt#1548, comment of 2026-12-12 (one RTX 5060 Ti on PCIe 4.0 x8).
- The 5060 Ti video transcript (on the user's machine as `/home/kn1ves/rtx-5060-ti-transcript.md`).
- GPU specification pages for the two cards' memory bandwidth and CUDA core counts.
- The previous pod's record: `context.md` on the `main` branch.
