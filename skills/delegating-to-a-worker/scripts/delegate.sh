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
# Every run writes three files under the configured artifact directory (the
# default .delegate/): <stamp>.spec.md (the spec as given), <stamp>.log (the
# full transcript) and <stamp>.summary.md (the worker's closing summary block,
# empty if it wrote none).
#
# The worker binary, model, command template, worker-rules file and artifact
# directory are not hardcoded here; they are read from the machine and
# repository config by scripts/config.sh (sourced below). Override the binary
# for one call with OC_BIN.
# Everything below runs inside one brace group, and the body is deliberately
# left unindented so that this wrapper stays a small change rather than a
# rewrite of every line.
#
# The braces are not style. bash reads a script lazily, by byte offset, as it
# executes: it parses one command, runs it, then seeks on for the next. A task
# that edits THIS file while this file is the script driving it therefore makes
# the running shell resume at an offset that no longer means anything, and it
# dies with a syntax error pointing at a line that is perfectly valid. Worse
# than the error, it dies without reaping the worker it launched, and those
# orphans hold the worker's single-instance lock -- so the NEXT delegation fails
# with a silent, unrelated-looking symptom (exit 1, an empty log, no summary).
# A brace group is one compound command, so bash must parse all of it before
# running any of it, and the file can be rewritten underneath a live run.
{
set -uo pipefail

# Source the config library from this script's own directory. readlink -f is
# absent on macOS, so resolve with cd and pwd instead.
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/config.sh"

# Load the config before anything else: no artifact directory is created, no
# git is touched, and above all nothing is launched, until the binary, model,
# command and rules are all known to be present. dp_load_config has already
# named any problem on stderr, so print no second message and never substitute
# a default for a missing value.
dp_load_config || exit 1

# OC_BIN, when set and non-empty, overrides the configured binary. The tests
# pin it to the stub worker so that no case can ever reach a real one.
if [[ -n "${OC_BIN:-}" ]]; then
  DP_BINARY="$OC_BIN"
fi

if [[ $# -lt 1 || -z "${1:-}" ]]; then
  echo "usage: scripts/delegate.sh <spec-file|\"inline spec\">" >&2
  exit 64
fi

mkdir -p "$DP_ARTIFACT_DIR"
# The process id keeps the stamp unique: two runs starting in the same second
# would otherwise write the same three paths, and the later would overwrite the
# earlier one's transcript. The sub-second date format is not an option -- it
# is GNU-only and prints a literal letter on macOS.
STAMP="$(date +%Y%m%d-%H%M%S)-$$"
LOG="$DP_ARTIFACT_DIR/$STAMP.log"
SPEC_COPY="$DP_ARTIFACT_DIR/$STAMP.spec.md"
SUMMARY="$DP_ARTIFACT_DIR/$STAMP.summary.md"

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

# The runner delivers the worker rules itself -- it can no longer assume the
# worker's own configuration loads them -- so the rules come FIRST, then the
# separator line, the spec, and the closing summary demand. Built with printf,
# not echo: the format string is fixed and the data only ever fills a %s, so
# nothing inside the spec is interpreted.
RULES="$(cat "$DP_WORKER_RULES")"
INSTRUCTION='When you are done, end your final message with the summary block defined in
WORKER-RULES.md under "When you finish", from the line === WORKER SUMMARY ===
to the line === END SUMMARY ===, with every heading filled in.'
PROMPT="$(printf '%s\n\n---\n%s\n\n%s' "$RULES" "$SPEC" "$INSTRUCTION")"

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

echo "model: $DP_MODEL"
echo "bin:   $DP_BINARY"
echo "log:   $LOG"
echo "summary: $SUMMARY"
echo "--- running ---"

# Render the command template element by element, substituting whole elements.
# The array is invoked as an array and is never collapsed into a single string:
# the prompt carries backticks, $ and quotes that any string round-trip would
# mangle.
CMD=()
PROMPT_FILE=""
for ARG in "${DP_COMMAND[@]}"; do
  case "$ARG" in
    '{binary}')  CMD+=("$DP_BINARY") ;;
    '{model}')   CMD+=("$DP_MODEL") ;;
    '{prompt_text}')
      # In stdin mode the prompt is not an argument at all; drop the element.
      if [[ "$DP_STDIN" != "true" ]]; then
        CMD+=("$PROMPT")
      fi
      ;;
    '{prompt_file}')
      if [[ -z "$PROMPT_FILE" ]]; then
        PROMPT_FILE="$DP_ARTIFACT_DIR/prompt.$$.md"
        printf '%s' "$PROMPT" > "$PROMPT_FILE"
      fi
      CMD+=("$PROMPT_FILE")
      ;;
    *)           CMD+=("$ARG") ;;
  esac
done

if [[ "$DP_STDIN" == "true" ]]; then
  "${CMD[@]}" <<< "$PROMPT" > "$LOG" 2>&1
else
  "${CMD[@]}" > "$LOG" 2>&1
fi
CODE=$?

# Remove the transient prompt file if the template asked for one.
if [[ -n "$PROMPT_FILE" ]]; then
  rm -f "$PROMPT_FILE"
fi

echo "worker exit code: $CODE   (full log: $LOG)"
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

# A worker that exits 0 having printed no summary block is still a failure: the
# review has nothing to read, and `delegate.sh && next-step` must not run the
# next step. Exit 65 whenever the summary is empty, whatever the worker's own
# status was; when a summary was produced, keep exiting with the worker's
# status. Judging the diff is still a human/planner job -- this only makes an
# outright failure detectable.
if [[ ! -s "$SUMMARY" ]]; then
  exit 65
fi
exit "$CODE"
}
