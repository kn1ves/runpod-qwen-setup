# pod-setup — Qwen4-35B-A3B on a Strata pod

Reproducible setup for what is currently running on the RunPod A4000 pod:
**Strata** serving `unsloth/Qwen4-35B-A3B-GGUF` **UD-IQ4_XS** on loopback for **OpenCode**,
with a **llama.cpp** CUDA build as reference/fallback engine.

Everything is idempotent — re-run any step safely. All tunables live in `config.env`.
**Agents:** read [`context.md`](./context.md) first — it records what was done, what is
running, verified gotchas, and open items.

## Quickstart on a fresh pod

```bash
# copy this directory over (tar or scp), then:
cd pod-setup
make all          # unattended: preflight → deps → engines → llamacpp → model → config → launch → shakedown
```

Do **not** use `make -j` — the steps must run serially (the scripts parallelize internally
where safe: model download + build were deliberately run in parallel by hand once; the
Makefile keeps it simple and sequential instead).

## Requirements

- Debian/Ubuntu CUDA container image (RunPod default is fine), root
- NVIDIA GPU, Ampere (sm_80) or newer for Strata
- **≥ 55 GB disk free** (preflight enforces): ~30 GB GGUFs + ~21 GB Strata prepared trunk
  + ~2 GB engine + ~3 GB llama.cpp build
- RAM: this model wants ~22 GB anon; containers limited below ~30 GiB may need
  `CONTEXT` lowered

## Port map (important)

| Port | Who | Notes |
|---|---|---|
| 8080 | Strata API | loopback only (`--access local`), API key required |
| 8081 | **RunPod's nginx** | pre-installed on the pod image — do not use |
| 8082 | llama.cpp A/B | only while running; stop Strata first |

Never pass `--access lan`, never bind 0.0.0.0, never publish ports: an open endpoint
lets strangers spend the GPU budget. The API key is the second gate, not the first.

## Targets

- Full: `make all`
- Steps: `preflight deps engines llamacpp model config launch shakedown`
- Day-to-day: `status stop restart logs` and `ab` (llama.cpp A/B on 8082)

## config.env knobs

| Var | Meaning |
|---|---|
| `MODEL_REPO` / `QUANT` / `FAMILY` / `MODEL_SIZE` | which model; ids come from `strata scan --output json` |
| `CONTEXT` | 131072 default; 262144 fits in 36 GiB RAM if ever needed |
| `PORT` / `LLAMACPP_PORT` / `API_KEY` | serving |
| `BUILD_JOBS` | keep at 8 — `nproc` lies on RunPod (reports host's 80 cores) |
| `MIN_FREE_GB` | launch aborts below this (first launch writes ~21 GB) |

## Gotchas learned the hard way (2026-12-12, verified on Strata 0.2.29)

1. **`apt-get update` first** — fresh RunPod containers have empty package lists.
2. **`mmproj-BF16.gguf` is required even with `--vision off`** — Strata's completeness
   check refuses the folder without it. `make model` fetches it via `strata downloads add`.
3. **Strata creates ~21 GB at launch** (prepared trunk `trunk40-*.gguf` + pack) — this is
   what filled the old 60 GB pod. Not a copy of your GGUFs; your files stay where they are.
4. **`--listen 127.0.0.1` is rejected** ("no longer an address of this computer").
   Use `--access local` — Strata then binds loopback only (verified via `ss`).
5. **`--family qwen` prefix-matches the wrong family** (Qwen3.8-Flash-Next). Use the exact
   `qwen4-35b-a3b`; get exact ids from `strata scan --output json`.
6. **DFlash2 does not exist for Qwen4** — MTP is the only drafter. `--drafting mtp`.
7. **`reasoning_effort` must never be `medium`** — Qwen4's template rejects it (HTTP 400).
   `high` / `low` / `xhigh` / `off` all fine.
8. **`memory.current` includes page cache** — judge RAM pressure by `anon` in
   `memory.stat`, not `memory.current`.
9. **`free`/`nproc` report the host** — use cgroup files (preflight prints them).
10. llama.cpp A/B flags (`--moe-cache-mib` etc.) are **unverified** on this build —
    see the caveat in `scripts/08-llamacpp-ab.sh`.

## Measured reference (RTX A4000, 15352 MiB VRAM, 8.5 cores, 2026-12-12)

- Decode: 68 tok/s cold first call → **~105 tok/s warm** (MTP drafting)
- Steady state: GPU 14.4/15.35 GiB, RAM ~22 GB anon, disk 54/100 GB
- Shakedown includes a live speed measurement on every run

## After setup: human test

```bash
mkdir -p ~/repos/scratch && cd ~/repos/scratch && opencode
```

Ask it to create a small file and run a shell command on it. Both tool calls must execute.
This is the one integration API tests cannot fully cover.

## Files

```
config.env                  all knobs
Makefile                    orchestrates everything
scripts/preflight.sh        read-only hardware/disk checks
scripts/01-deps.sh          apt + pip + hf CLI
scripts/02-install-engines.sh  Strata + OpenCode + bashrc entries
scripts/03-build-llamacpp.sh   CUDA build (-j8, four targets)
scripts/04-download-model.sh   hf download + strata scan + missing-file fetch
scripts/05-config.sh        opencode.json + bashrc
scripts/06-launch.sh        tmux launch + readiness wait + disk guard
scripts/07-shakedown.sh     id / auth / speed / tool-call verification
scripts/08-llamacpp-ab.sh   optional A/B engine (unverified flags, guarded)
scripts/status.sh           one-screen report
```
