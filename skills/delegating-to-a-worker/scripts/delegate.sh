#!/usr/bin/env bash
#
# Hand one self-contained task spec to the delegation worker (CLAUDE.md
# "Delegation protocol").
#
# usage:
#   scripts/delegate.sh path/to/spec.md      # preferred
#   scripts/delegate.sh "<inline spec>"      # fine for one-liners
#
# A spec is passed as a FILE by preference because real specs carry backticks,
# $, quotes and newlines -- exactly the characters that a single shell argument
# mangles. Anything that is not an existing file is treated as an inline spec,
# so short calls still work.
#
# Every run writes three files under .delegate/: <stamp>.spec.md (the spec as
# given), <stamp>.log (the full transcript) and <stamp>.summary.md (the
# worker's closing summary block, empty if it wrote none).
#
# The model comes from the opencode settings at ~/.config/opencode/opencode.json,
# which points the `ollama` provider at a remote host and sets no top-level
# default, so `-m` is required. Override for one call with:
#   OC_MODEL=ollama/qwen3.8:27b scripts/delegate.sh spec.md
#
# BINARY: this machine has TWO opencode installs, and only one of them works.
#   - opencode Desktop 2.5.1 (AppData/Roaming/ai.opencode.desktop/cli/<ver>-x64/)
#     owns ~/.local/share/opencode/opencode.db and has migrated it to its schema
#   - opencode-ai 1.19.6 from npm, which is what `opencode` on PATH resolves to
# 1.19.6 cannot read 2.5.1's schema and dies with
# "Database is not empty and has no session table" before contacting any model.
# So prefer the newest Desktop CLI and fall back to PATH. Override with OC_BIN.
set -uo pipefail

MODEL="${OC_MODEL:-ollama/qwen4:latest}"

resolve_bin() {
  if [[ -n "${OC_BIN:-}" ]]; then printf '%s' "$OC_BIN"; return; fi
  # $APPDATA arrives as a Windows path under Git Bash; make it globbable.
  local roaming="${APPDATA:-}"
  if [[ -n "$roaming" ]]; then
    if command -v cygpath >/dev/null 2>&1; then roaming="$(cygpath -u "$roaming")"
    else roaming="$(printf '%s' "$roaming" | sed 's|\\|/|g; s|^\([A-Za-z]\):|/\L\1|')"; fi
    local newest
    newest="$(ls -d "$roaming"/ai.opencode.desktop/cli/*-x64/opencode-cli.exe 2>/dev/null | sort -V | tail -n 1)"
    if [[ -n "$newest" && -x "$newest" ]]; then printf '%s' "$newest"; return; fi
  fi
  command -v opencode || true
}

OC="$(resolve_bin)"
if [[ -z "$OC" ]]; then
  echo "no opencode binary found (set OC_BIN to override)" >&2
  exit 69
fi

if [[ $# -lt 1 || -z "${1:-}" ]]; then
  echo "usage: scripts/delegate.sh <spec-file|\"inline spec\">" >&2
  exit 64
fi

mkdir -p .delegate
STAMP="$(date +%Y%m%d-%H%M%S)"
LOG=".delegate/$STAMP.log"
SPEC_COPY=".delegate/$STAMP.spec.md"
SUMMARY=".delegate/$STAMP.summary.md"

# Keep the spec next to its log. Step 3 of the protocol re-specs a task when the
# result is wrong, which is only possible if the original spec still exists.
if [[ -f "$1" ]]; then
  SPEC="$(cat "$1")"
  echo "spec file: $1"
else
  SPEC="$1"
  echo "spec: inline"
fi
printf '%s\n' "$SPEC" > "$SPEC_COPY"
# The review reads the worker's own account of what it changed and why before
# the diff (CLAUDE.md, "The worker's summary"). WORKER-RULES.md defines the
# block; repeating the demand here keeps it in the last thing the model reads.
PROMPT="$SPEC

---
When you are done, end your final message with the summary block defined in
WORKER-RULES.md under \"When you finish\", from the line === WORKER SUMMARY ===
to the line === END SUMMARY ===, with every heading filled in."

# The protocol recovers from a bad result with `git checkout -- .`, which
# discards EVERY uncommitted change, not just the worker's. Warn when the tree
# is already dirty so that recovery does not take someone else's work with it.
DIRTY="$(git status --porcelain 2>/dev/null)"
if [[ -n "$DIRTY" ]]; then
  echo
  echo "WARNING: the working tree is already dirty before delegating:"
  printf '%s\n' "$DIRTY" | sed 's/^/  /'
  echo "  -> 'git checkout -- .' would discard these too. Commit or stash first,"
  echo "     or delegate from a per-lane worktree (docker/README.md)."
  echo
fi

BEFORE="$(git rev-parse HEAD 2>/dev/null || echo 'no-head')"

echo "model: $MODEL"
echo "bin:   $OC"
echo "log:   $LOG"
echo "summary: $SUMMARY"
echo "--- running ---"
"$OC" run -m "$MODEL" "$PROMPT" > "$LOG" 2>&1
CODE=$?

echo "opencode exit code: $CODE   (full log: $LOG)"
# Take the LAST summary block in the log: the prompt itself never contains the
# markers on lines of their own, but a worker that retries may print more
# than one block, and the final one is its answer.
awk '
  /^=== WORKER SUMMARY ===[[:space:]]*$/ { buf = ""; inblk = 1 }
  inblk { buf = buf $0 "\n" }
  /^=== END SUMMARY ===[[:space:]]*$/ && inblk { last = buf; inblk = 0 }
  END { printf "%s", last }
' "$LOG" > "$SUMMARY"

if [[ -s "$SUMMARY" ]]; then
  echo "--- worker summary ($SUMMARY) ---"
  cat "$SUMMARY"
else
  echo "--- NO WORKER SUMMARY in the log: treat this run as a review failure ---"
  echo "--- last lines ---"; tail -n 20 "$LOG"
fi
echo "--- changes ---"
git status --short
git diff --stat
echo "--- HEAD before: $BEFORE ---"

# Exit with the worker's status. The previous version ended on `git diff --stat`,
# so it always reported success and `delegate.sh ... && next-step` would run the
# next step even after the worker died. Judging the diff is still a human/planner
# job -- this only makes an outright failure detectable.
exit "$CODE"
