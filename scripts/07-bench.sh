#!/usr/bin/env bash
# Basalt's own benchmark harness (bin/basalt-bench). It starts its own engine, so the server must be
# stopped first: one engine per GPU.
#   bash scripts/07-bench.sh                 decode fixtures (conversation, structured output, prose) + a prompt read
#   bash scripts/07-bench.sh hardware        CPU, RAM and PCIe link figures only
#   SUBMITTER=Name bash scripts/07-bench.sh community
#                                             upstream's community preset: the row it accepts as a pull request
# Knobs for the first form: PREFILL_DEPTH (32k), REPS (2).
# Every number the bench prints belongs with the GPU's power limit, which the last line shows.
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env

MODE="${1:-standard}"
BENCH="$BASALT_DIR/bin/basalt-bench"
die() { echo "ERROR: $*" >&2; exit 1; }
[ -x "$BENCH" ] || die "basalt-bench missing — run 'make engines'"
[ -f "$PACK_PATH" ] || die "pack missing — run 'make model'"
GPU_USED=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | head -1)
[ "${GPU_USED:-0}" -le 2000 ] || die "GPU holds ${GPU_USED} MiB — stop the server first ('make stop'); the bench starts its own engine."
cd "$BASALT_DIR"     # the bench reads its fixtures from data/bench beside it

case "$MODE" in
  standard)
    # --print-command shows the engine command line: confirm the three --set values are in it.
    # (If the bench rejects --set, try the flag names without their dashes.)
    "$BENCH" --model "$PACK_PATH" -t conv,struct,prose -p "${PREFILL_DEPTH:-32k}" -r "${REPS:-2}" \
      -o md --print-command --logs "$HOME/basalt-bench/$(date +%Y%m%d-%H%M%S)" \
      --set "--kv $KV" --set "--ple-io $PLE_IO" --set "--max-context $CONTEXT"
    ;;
  hardware)
    "$BENCH" --hardware
    ;;
  community)
    [ -n "${SUBMITTER:-}" ] || die "SUBMITTER=YourName is required: one name, no spaces, at most 40 characters. It is shown on the public table."
    COMMUNITY_DIR="$REPOS_DIR/basalt/docs/community"
    [ -d "$COMMUNITY_DIR/runs" ] || die "no Basalt checkout at $REPOS_DIR/basalt — clone one first (your fork, if the row is going to be a pull request)."
    CUDA_VISIBLE_DEVICES="${CUDA_VISIBLE_DEVICES:-0}" \
      "$BENCH" --community --model "$PACK_PATH" --submitter "$SUBMITTER" --community-dir "$COMMUNITY_DIR"
    ROW=$(find "$COMMUNITY_DIR/runs" -name '*.json' -mmin -60 2>/dev/null | head -1)
    echo
    echo "row written: ${ROW:-none found under $COMMUNITY_DIR/runs}"
    echo "next (by hand, in the checkout): read the file, commit it, push a branch to your fork,"
    echo "open the pull request with .github/PULL_REQUEST_TEMPLATE.md filled in full."
    ;;
  *)
    die "unknown mode '$MODE' (standard | hardware | community)"
    ;;
esac
echo "GPU power limit for the record: $(nvidia-smi --query-gpu=power.limit --format=csv,noheader)"
