SHELL := /usr/bin/bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help

.PHONY: help all preflight deps engines model config launch shakedown stop status restart logs bench bench-hardware bench-community emu

help:
	@echo "pod-setup — reproducible Qwen4-35B-A3B pod setup (Basalt on Blackwell)"
	@echo
	@echo "Full setup (unattended):   make all     # needs >= 50 GB disk; downloads a 34.4 GB pack"
	@echo
	@echo "Step by step:"
	@echo "  make preflight   check GPU / driver / glibc / RAM / CPU / disk / port before anything"
	@echo "  make deps        apt packages + hf CLI"
	@echo "  make engines     unpack Basalt + its Python environment, run basalt doctor, install OpenCode"
	@echo "  make model       download the NVFP4 pack, then size and sha256 gates"
	@echo "  make config      write basalt_config.json + opencode.json"
	@echo "  make launch      start Basalt in tmux (on a 32 GB card: every expert in VRAM), wait until loaded"
	@echo "  make shakedown   verify: model id, auth, loopback bind, decode + prompt speed, tool calls"
	@echo
	@echo "Day to day:"
	@echo "  make status      is it up? which profile? GPU/RAM/disk one-liner"
	@echo "  make logs        tail the server log"
	@echo "  make stop        stop the server and confirm the GPU is released"
	@echo "  make restart     stop + launch"
	@echo "  make emu         launch sized for a 16 GB card (RTX 5070 Ti emulation; experts spill to RAM)"
	@echo
	@echo "Measurements — stop the server first, the bench starts its own engine:"
	@echo "  make bench            decode fixtures + prompt read (PREFILL_DEPTH=32k REPS=2)"
	@echo "  make bench-hardware   CPU, RAM and PCIe link figures"
	@echo "  make bench-community  SUBMITTER=YourName — upstream's community row (the PR candidate)"
	@echo
	@echo "Long context:  source config.env && python3 scripts/needle.py --tokens 131072"

# Run steps serially — do NOT use make -j.
all:
	@$(MAKE) --no-print-directory preflight
	@$(MAKE) --no-print-directory deps engines model config launch shakedown

preflight:
	bash scripts/preflight.sh

deps:
	bash scripts/01-deps.sh

engines:
	bash scripts/02-install-engines.sh

model:
	bash scripts/03-download-model.sh

config:
	bash scripts/04-config.sh

launch:
	bash scripts/05-launch.sh

shakedown:
	bash scripts/06-shakedown.sh

stop:
	bash scripts/stop.sh

status:
	bash scripts/status.sh

restart:
	@$(MAKE) --no-print-directory stop
	@$(MAKE) --no-print-directory launch

logs:
	@tail -n 40 "$${HOME}/basalt.log"

emu:
	EMU_16GB=1 bash scripts/05-launch.sh

bench:
	bash scripts/07-bench.sh standard

bench-hardware:
	bash scripts/07-bench.sh hardware

bench-community:
	bash scripts/07-bench.sh community
