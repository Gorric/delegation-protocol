#!/usr/bin/env bash
set -uo pipefail

# Record argv: one argument per line, in order. Guard the no-arguments case
# so the file is created empty rather than containing one blank line.
if [ -n "${FAKE_WORKER_ARGV_FILE:-}" ]; then
  if [ "$#" -gt 0 ]; then
    printf '%s\n' "$@" > "$FAKE_WORKER_ARGV_FILE"
  else
    : > "$FAKE_WORKER_ARGV_FILE"
  fi
fi

# Record stdin only when asked for. If not asked, never read stdin.
if [ -n "${FAKE_WORKER_STDIN_FILE:-}" ]; then
  cat > "$FAKE_WORKER_STDIN_FILE"
fi

# Silent mode: a worker that succeeds without producing a summary.
if [ "${FAKE_WORKER_SILENT:-}" = "1" ]; then
  exit 0
fi

# Normal mode: the canned summary block. Quoted heredoc so nothing expands.
cat <<'EOF'
=== WORKER SUMMARY ===
## Files changed
- fake/path.txt — nothing; this is a stub worker

## What and why
Nothing was changed. This stub exists so the runner can be tested without a
model host.

## Deviations from the spec
None.

## Not done
None.

## Checks run
None.

## Open questions
None.
=== END SUMMARY ===
EOF

# Exit code override: propagate a chosen status after printing.
if [ -n "${FAKE_WORKER_EXIT:-}" ]; then
  exit "$FAKE_WORKER_EXIT"
fi

exit 0