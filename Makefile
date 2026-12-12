SHELL := /usr/bin/bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help

.PHONY: help all preflight deps engines llamacpp model config launch shakedown stop status restart logs ab

help:
	@echo "pod-setup — reproducible Qwen4-35B-A3B pod setup (Strata primary, llama.cpp fallback)"
	@echo
	@echo "Full setup (unattended):   make all     # needs >= 55 GB disk; downloads ~31 GB"
	@echo
	@echo "Step by step:"
	@echo "  make preflight   check GPU / RAM / CPU / disk before anything"
	@echo "  make deps        apt packages + hf CLI"
	@echo "  make engines     install Strata + OpenCode (+ bashrc entries)"
	@echo "  make llamacpp    build llama.cpp CUDA (20-40 min, -j8 not nproc)"
	@echo "  make model       download quant shards + whatever Strata still needs (mmproj)"
	@echo "  make config      write ~/.config/opencode/opencode.json"
	@echo "  make launch      start Strata in tmux, wait until the API answers"
	@echo "  make shakedown   verify: model id, auth, chat speed, tool calls"
	@echo
	@echo "Day to day:"
	@echo "  make status      is it up? GPU/RAM/disk one-liner"
	@echo "  make logs        tail the launch log"
	@echo "  make stop        stop the Strata server"
	@echo "  make restart     stop + launch"
	@echo "  make ab          llama.cpp A/B on port 8082 (refuses if Strata still serves)"

# Run steps serially — do NOT use make -j, the scripts themselves parallelize correctly.
all:
	@$(MAKE) --no-print-directory preflight
	@$(MAKE) --no-print-directory deps engines llamacpp model config launch shakedown

preflight:
	bash scripts/preflight.sh

deps:
	bash scripts/01-deps.sh

engines:
	bash scripts/02-install-engines.sh

llamacpp:
	bash scripts/03-build-llamacpp.sh

model:
	bash scripts/04-download-model.sh

config:
	bash scripts/05-config.sh

launch:
	bash scripts/06-launch.sh

shakedown:
	bash scripts/07-shakedown.sh

stop:
	@export PATH="$${HOME}/.local/bin:$$PATH"; \
	  strata launch --stop 2>/dev/null || pkill -f "serve.server --engine strata" 2>/dev/null || true
	@echo "stop issued (verify: make status)"

status:
	bash scripts/status.sh

restart:
	@$(MAKE) --no-print-directory stop
	@$(MAKE) --no-print-directory launch

logs:
	@tail -n 40 "$${HOME}/strata.log"

ab:
	bash scripts/08-llamacpp-ab.sh
