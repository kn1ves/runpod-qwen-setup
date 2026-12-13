#!/usr/bin/env bash
# Downloads the Basalt pack and gates it on size and SHA-256. Both are the HF repo's own LFS
# metadata, pinned in config.env. A mismatch is never deleted or auto-accepted: a changed file
# means upstream republished the weights, which is a decision, not a retry.
# Needs: hf (make deps).
set -euo pipefail
cd "$(dirname "$0")/.." && source ./config.env
export PATH="$HOME/.local/bin:$PATH"

die() { echo "ERROR: $*" >&2; exit 1; }
command -v hf >/dev/null 2>&1 || die "hf missing — run 'make deps' first"

STAMP="$PACK_PATH.verified"
if [ -f "$PACK_PATH" ] && [ "$(stat -c %s "$PACK_PATH")" = "$PACK_BYTES" ] && [ "$(cat "$STAMP" 2>/dev/null || true)" = "$PACK_SHA256" ]; then
  echo "pack present and verified: $PACK_PATH ($(stat -c %s "$PACK_PATH") bytes)"
  echo "model OK"; exit 0
fi

# The download must fit beside what is already there, with 5 GB to spare.
HAVE_B=$(stat -c %s "$PACK_PATH" 2>/dev/null || echo 0)
FREE_B=$(df --output=avail -B1 "$HOME" | tail -1)
NEED_B=$(( PACK_BYTES - ( HAVE_B < PACK_BYTES ? HAVE_B : PACK_BYTES ) + 5000000000 ))
[ "$FREE_B" -ge "$NEED_B" ] || die "Need $(( NEED_B / 1000000000 )) GB free for the rest of the pack plus headroom; have $(( FREE_B / 1000000000 )) GB."

mkdir -p "$PACK_DIR"
echo "== hf download: $PACK_REPO / $PACK_FILE -> $PACK_DIR =="
hf download "$PACK_REPO" "$PACK_FILE" --local-dir "$PACK_DIR"
[ -f "$PACK_PATH" ] || die "the download did not produce $PACK_PATH"

ACTUAL_BYTES=$(stat -c %s "$PACK_PATH")
[ "$ACTUAL_BYTES" = "$PACK_BYTES" ] || die "size mismatch: expected $PACK_BYTES bytes, got $ACTUAL_BYTES. If the HF repo lists a new size, upstream republished the pack: compare with the repo page, then update PACK_BYTES and PACK_SHA256 in config.env on purpose."
echo "== sha256 (reads all $(( PACK_BYTES / 1000000000 )) GB; give it a few minutes) =="
ACTUAL_SHA=$(sha256sum "$PACK_PATH" | cut -d' ' -f1)
[ "$ACTUAL_SHA" = "$PACK_SHA256" ] || die "sha256 mismatch: expected $PACK_SHA256, got $ACTUAL_SHA. Same rule as a size mismatch: confirm on the repo page, then update config.env on purpose."
echo "$ACTUAL_SHA" > "$STAMP"

ls -lh "$PACK_PATH"
echo "model OK in $PACK_PATH (verified $(date -u +%Y-%m-%dT%H:%M:%SZ))"
