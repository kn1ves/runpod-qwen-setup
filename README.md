# pod-setup — Qwen4-35B-A3B on a Basalt pod (Blackwell)

Reproducible setup for **Basalt** serving Qwen4-35B-A3B (the official NVFP4 pack) on loopback for
**OpenCode** on a Blackwell pod (written for a 1x RTX 5090 on RunPod).

Everything is idempotent: re-run any step safely. All tunables live in `config.env`.
**Agents:** read [`context.md`](./context.md) first. It holds the plan, the pod's state, the gotchas
and the open items.

> **Status (2026-12-13):** first runs on the pod are done through `make shakedown` — all steps passed;
> two script bugs were found and fixed on the way (`preflight.sh` nounits; `basalt doctor` does not
> exist in the v0.7.3 release). The server is up on the native profile and OpenCode is pointed at it.
> What is verified how is listed in [`context.md`](./context.md) §9; still unrun: `stop.sh`,
> `07-bench.sh`, `needle.py`.

## Quickstart on a fresh pod

```bash
# pod template: CUDA 13.2 on Ubuntu 24.04 (Basalt's prebuilt archive needs glibc >= 2.38), >= 80 GB disk
# get this branch onto the pod (git clone -b feature/basalt …, or tar the directory), then:
cd runpod-qwen-setup
make preflight     # [check] stops before downloading anything if the pod cannot run Basalt
make all           # [action] deps → engines → model → config → launch → shakedown
```

Do **not** use `make -j`: the steps must run serially.

## Requirements

- RunPod pod with an NVIDIA Blackwell GPU (sm_120: RTX 50 series), driver R580 or newer
- A **Ubuntu 24.04** CUDA 13.2 template: the release archive refuses glibc < 2.38
- **≥ 50 GB disk free** for a fresh setup (the pack alone is 34.4 GB); 80 GB is comfortable
- RAM: `--ple-io ram` locks 10.73 GiB; a run sized for a 16 GB card keeps the spilled experts in RAM too

## Port map

| Port | Who | Notes |
|---|---|---|
| 8080 | Basalt API + its stats page | loopback only (`host` in `basalt_config.json`), API key required |
| 8081 | RunPod's nginx (on the previous pod) | do not use; `make preflight` checks |

Never set `HOST` to anything but `127.0.0.1`, never publish ports: an open endpoint lets strangers
spend the GPU budget. The API key is the second gate, not the first; `scripts/04-config.sh` refuses
to write a non-loopback host and `make shakedown` verifies the bind.

## Targets

- Full: `make all`
- Steps: `preflight deps engines model config launch shakedown`
- Day to day: `status stop restart logs`
- Profiles: `make launch` (the card as it is) and `make emu` (sized for a 16 GB card: RTX 5070 Ti emulation)
- Measurements (stop the server first; the bench starts its own engine): `bench`, `bench-hardware`,
  `bench-community SUBMITTER=YourName`
- Long context: `source config.env && python3 scripts/needle.py --tokens 131072`

## config.env knobs

| Var | Meaning |
|---|---|
| `PACK_REPO` / `PACK_FILE` / `PACK_BYTES` / `PACK_SHA256` | which pack, gated on size and checksum |
| `ALIAS` | the model id Basalt reports and OpenCode asks for |
| `BASALT_VERSION` / `BASALT_ARCHIVE_SHA256` | the release that is installed, pinned |
| `CONTEXT` / `KV` / `PLE_IO` / `REASONING_EFFORT` | engine settings written into `basalt_config.json` |
| `HOST` / `PORT` / `API_KEY` | serving |
| `EMU_CARD_MIB` / `EMU_RESERVE_MIB` | the 16 GB budget for `make emu` |
| `MIN_FREE_GB` / `MIN_FREE_SETUP_GB` | launch and setup abort below these |

One-off experiments take engine flags without a config change:
`EXTRA_FLAGS='--drafter mtp' make launch`.

## After setup: human test

```bash
mkdir -p ~/repos/scratch && cd ~/repos/scratch && opencode
```

Ask it to create a small file and run a shell command on it. Both tool calls must execute. This is
the one integration API tests cannot fully cover.

## Files

```
config.env                  all knobs
Makefile                    orchestrates everything
scripts/preflight.sh        read-only checks: GPU, driver, glibc, cuBLAS, cgroup limits, disk, port
scripts/01-deps.sh          apt + pip + hf CLI
scripts/02-install-engines.sh  Basalt release archive + .venv + basalt doctor; OpenCode; bashrc entries
scripts/03-download-model.sh   hf download + size and sha256 gates
scripts/04-config.sh        basalt_config.json + key file + opencode.json
scripts/05-launch.sh        tmux launch (native or EMU_16GB=1), flag gate, readiness wait
scripts/06-shakedown.sh     id / auth / loopback bind / decode + prompt speed / tool round trip
scripts/07-bench.sh         basalt-bench: standard | hardware | community
scripts/stop.sh             stop the server and confirm the GPU is released
scripts/status.sh           one-screen report
scripts/needle.py           three codes hidden in a long prompt; decode rate with the window full
```
