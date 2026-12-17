#!/usr/bin/env bash
#
# Check the whole delegation chain and report everything that is wrong.
#
# usage:
#   scripts/doctor.sh            # report only
#   scripts/doctor.sh --smoke    # report, then a real round trip to the worker
#
# This script PROMPTS FOR NOTHING and reads no input, which is the whole point
# of it. An agent harness runs shell with stdin on the null device, so anything
# built on `read` gets EOF at once and either hangs or writes an empty answer
# while looking like it worked. Setup therefore splits in two: Claude asks the
# questions (references/setup.md) and this script verifies the answers. It must
# stay runnable inside an agent session, in CI, and six months from now when a
# run breaks and nobody remembers how it was wired.
#
# It keeps going after a failure. A report that stops at the first problem
# makes you run it once per problem.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(cd "$HERE/.." && pwd)"

CHECKS=0
FAILURES=0

ok ()   { CHECKS=$((CHECKS + 1)); printf 'ok   %s\n' "$1"; }
fail () { CHECKS=$((CHECKS + 1)); FAILURES=$((FAILURES + 1)); printf 'FAIL %s\n' "$1"; }
note () { printf '     %s\n' "$1"; }

# --- 1. a JSON reader that exists AND works -------------------------------
# Presence is not enough. On Windows `python3` is commonly an App Execution
# Alias stub: `command -v` finds it, and it exits 49 without reading anything.
# config.sh probes by asking for --version; match it exactly or the two
# disagree about which interpreter is available.
READER=""
for CANDIDATE in python3 python node; do
  if command -v "$CANDIDATE" > /dev/null 2>&1 && "$CANDIDATE" --version > /dev/null 2>&1; then
    READER="$CANDIDATE"
    break
  fi
done
if [[ -n "$READER" ]]; then
  ok "json reader: $READER"
else
  fail "no working json reader (tried python3, python, node)"
  note "a candidate must both exist and answer --version; install one of them"
fi

# --- 2. the config loads --------------------------------------------------
# dp_load_config must run in THIS shell, not inside $( ), or every variable it
# sets is lost with the subshell. Its message goes to a file instead.
. "$HERE/config.sh"
CONFIG_ERR="$(mktemp)"
CONFIG_OK=0
if dp_load_config 2> "$CONFIG_ERR"; then
  CONFIG_OK=1
  ok "config loads (worker: ${DP_WORKER:-unset}, model: ${DP_MODEL:-unset})"
else
  fail "config does not load"
  while IFS= read -r LINE; do
    [[ -n "$LINE" ]] && note "$LINE"
  done < "$CONFIG_ERR"
fi
rm -f "$CONFIG_ERR"

if [[ "$CONFIG_OK" -eq 0 ]]; then
  note "checks 3-7 (binary, rules, artifact dir, host, verify) skipped: they all read the config"
else
  # --- 3. the worker binary -----------------------------------------------
  if [[ -n "${DP_BINARY:-}" && -x "$DP_BINARY" ]]; then
    ok "worker binary is executable: $DP_BINARY"
  else
    fail "worker binary missing or not executable: ${DP_BINARY:-unset}"
  fi

  # --- 4. the worker rules ------------------------------------------------
  if [[ -n "${DP_WORKER_RULES:-}" && -s "$DP_WORKER_RULES" ]]; then
    ok "worker rules present and non-empty: $DP_WORKER_RULES"
  else
    fail "worker rules missing or empty: ${DP_WORKER_RULES:-unset}"
    note "the runner prepends this file to every prompt; an empty one sends the worker in blind"
  fi

  # --- 5. the artifact directory is ignored -------------------------------
  # Transcripts in a reviewer's diff are noise that hides the actual change.
  if git check-ignore -q "$DP_ARTIFACT_DIR" 2> /dev/null; then
    ok "artifact dir is git-ignored: $DP_ARTIFACT_DIR"
  else
    fail "artifact dir is NOT git-ignored: ${DP_ARTIFACT_DIR:-unset}"
    note "every run writes three files there; add it to .gitignore"
  fi

  # --- 6. the model host answers ------------------------------------------
  if [[ -z "${DP_HOST:-}" ]]; then
    ok "host unset (the worker reaches its model on its own)"
  elif ! command -v curl > /dev/null 2>&1; then
    ok "host check skipped (no curl)"
  elif curl -fsS -m 5 "$DP_HOST" > /dev/null 2>&1; then
    ok "host answers: $DP_HOST"
  else
    fail "host does not answer within 5s: $DP_HOST"
    note "a sleeping host makes the worker exit non-zero with an empty log"
  fi

  # --- 7. every verification command actually runs ------------------------
  # This check exists because a command missing from PATH prints "command not
  # found", verifies nothing, and can still leave a pipeline exiting 0 -- which
  # reads as a pass. Absent is a FAILURE here, never a skip.
  if [[ "${#DP_VERIFY[@]}" -eq 0 ]]; then
    ok "no verify commands configured"
  else
    for CMD in "${DP_VERIFY[@]}"; do
      if bash -c "$CMD" > /dev/null 2>&1; then
        ok "verify runs: $CMD"
      else
        fail "verify failed or not found (exit $?): $CMD"
      fi
    done
  fi
fi

# --- 8. line endings ------------------------------------------------------
# A CRLF shebang fails on Linux with "bad interpreter", naming the interpreter
# rather than the line ending, which sends you looking in the wrong place.
# Detected by comparing the byte count with the carriage-return-stripped byte
# count, NOT with grep: Git Bash's grep strips CR before matching, so a grep
# for a carriage return never fires on Windows -- which is precisely where this
# check gets run most and where CRLF gets introduced. Written with grep first,
# it passed against a file that od -c proved was full of them.
CRLF_FILES=""
while IFS= read -r F; do
  RAW="$(wc -c < "$F" 2> /dev/null)"
  STRIPPED="$(tr -d '\r' < "$F" 2> /dev/null | wc -c)"
  if [[ "$RAW" != "$STRIPPED" ]]; then
    CRLF_FILES="$CRLF_FILES $F"
  fi
done < <(find "$SKILL_DIR" -name '*.sh' -type f)
if [[ -z "$CRLF_FILES" ]]; then
  ok "line endings: no carriage returns in any *.sh under the skill"
else
  fail "line endings: carriage returns found"
  for F in $CRLF_FILES; do note "$F"; done
fi

# --- the smoke test: a real round trip ------------------------------------
if [[ "${1:-}" == "--smoke" ]]; then
  if [[ "$FAILURES" -gt 0 ]]; then
    note "smoke skipped: fix the failures above first"
  else
    BEFORE="$(git status --porcelain 2>/dev/null)"
    SMOKE_SPEC="$(mktemp)"
    cat > "$SMOKE_SPEC" <<'SPEC'
# Task: connectivity check

This is a connectivity check, not a code change.

**Create no file. Modify no file. Run no command.** There is nothing to build
here; the only thing being tested is that this prompt reached you and that your
reply gets back.

Reply with the summary block alone. Under "Files changed" write: none.
SPEC
    SMOKE_OUT="$(bash "$HERE/delegate.sh" "$SMOKE_SPEC" 2>&1)"
    SMOKE_CODE=$?
    rm -f "$SMOKE_SPEC"

    SMOKE_SUMMARY="$(printf '%s\n' "$SMOKE_OUT" | sed -n 's/^summary: //p' | tail -1)"
    AFTER="$(git status --porcelain 2>/dev/null)"

    if [[ -n "$SMOKE_SUMMARY" && -s "$SMOKE_SUMMARY" ]]; then
      ok "smoke: worker returned a summary block ($SMOKE_SUMMARY)"
    else
      fail "smoke: no summary block (runner exit $SMOKE_CODE)"
      note "summary artifact: ${SMOKE_SUMMARY:-none recorded}"
      note "a worker that exits 0 having printed no summary leaves the review nothing to read"
    fi

    if [[ "$BEFORE" == "$AFTER" ]]; then
      ok "smoke: the worker changed no tracked file"
    else
      fail "smoke: the worker modified the tree during a connectivity check"
      note "before: $BEFORE"
      note "after:  $AFTER"
    fi
  fi
fi

printf 'checks: %s  failures: %s\n' "$CHECKS" "$FAILURES"
[[ "$FAILURES" -eq 0 ]]
