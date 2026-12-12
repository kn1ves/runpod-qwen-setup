#!/usr/bin/env bash
# Downloads the chosen quant (all GGUF shards) plus whatever Strata still considers
# missing — notably mmproj-BF16.gguf, which Strata requires even with --vision off.
# Needs: hf (make deps) and strata (make engines) installed first.
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env
export PATH="$HOME/.local/bin:$PATH"

command -v hf >/dev/null 2>&1 || { echo "hf missing — run 'make deps' first" >&2; exit 1; }
command -v strata >/dev/null 2>&1 || { echo "strata missing — run 'make engines' first" >&2; exit 1; }

mkdir -p "$MODEL_DIR"

echo "== hf download: $MODEL_REPO ($QUANT) -> $MODEL_DIR =="
hf download "$MODEL_REPO" --include "$QUANT/*" --local-dir "$MODEL_DIR"

echo "== Strata's view of the folder =="
strata scan "$QUANT_DIR"

echo "== fetching anything the scan calls missing (no-op if complete) =="
strata downloads add "$QUANT_DIR" || true
sleep 15
strata downloads list || true

echo "== completeness gate =="
strata scan "$QUANT_DIR" | grep -q "can start" \
  || { echo "Strata does not consider $QUANT_DIR complete — see scan output above" >&2; exit 1; }
ls -lh "$QUANT_DIR"
echo "model OK in $QUANT_DIR"
