# Worker rules

Hard constraints for a delegated task in this repository. Every rule here causes
a **silent** failure when broken — a script that runs fine on the machine that
wrote it and is broken for everyone else.

This repository is a Claude Code skill: Markdown prose, POSIX shell scripts, and
small flat JSON files. There is no build, no package manager, and no runtime
beyond a shell.

## Scope

- Change **only** the files your spec names. If the task seems to need another
  file, stop and say so in your final message instead of editing it.
- Do not reformat, re-sort, or "tidy" anything you were not asked to change.
- **Add no dependencies.** The scripts may use `git`, `awk`, `sed`, `grep`,
  `date`, `mkdir`, `printf`, and one JSON reader probed in the order
  `python3`, `python`, `node`. Nothing else may be assumed present.

## Shell scripts must run on Linux, macOS, and Git Bash

This is the whole point of the repository, and every rule below has bitten real
projects silently:

- **LF line endings, always.** A script committed with CRLF fails on Linux with
  `bad interpreter: No such file or directory` — the shebang line ends in `\r`.
  The error names the interpreter, not the line endings, so it reads as a
  missing bash.
- **`sed -i` is not portable.** GNU takes `sed -i`, BSD/macOS requires
  `sed -i ''`. Write to a temporary file and move it instead.
- **`date` has no portable sub-second format.** `%N` is GNU-only; on macOS it
  emits the literal `N`, which silently becomes part of a filename. Use `$$`
  or a counter for uniqueness.
- **No `grep -P`.** Absent on macOS. Use `grep -E`.
- **No `readlink -f`.** Absent on macOS. Resolve paths with `cd` and `pwd`.
- **Quote every variable that holds a path.** Paths in this project contain
  spaces on Windows (`C:/Program Files/...`) and an unquoted expansion splits
  them into two broken arguments.

## Commands are argv arrays, never strings

A worker command is a JSON array of arguments, and it is executed as an array.
Never join it into a string and never pass it through `eval` or `sh -c`. The
reason is the whole reason specs are files: a spec path or a prompt carries
backticks, `$`, and quotes, and any string round-trip mangles them. Rendering a
template means substituting whole array elements, not editing text.

## The summary markers are a contract

`=== WORKER SUMMARY ===` and `=== END SUMMARY ===` are matched by a script,
anchored to their own lines. Never rename them, never make them configurable,
and never emit them indented.

## JSON

- Every `.json` file must parse. Check it with the JSON reader, not by eye.
- Flat objects and arrays of strings only. No nesting beyond what the spec shows.
- Trailing commas are invalid JSON; several editors add them silently.

## Failing loudly beats failing quietly

A missing config file, an absent binary, a worker-rules path that does not
exist: each must exit non-zero with a message naming the file. **Never
substitute a default for a missing value** — a run that proceeds with an empty
model argument wastes ten minutes and looks like a configuration that works.

## Do not leave notes

Do not save memories, notes, or files anywhere except the files your spec names.
No memory tools, no scratch files in the repository.

## When you finish

End your final message with this block, exactly these markers and headings. A
reviewer reads it before your diff, and a script extracts it, so do not rename
the markers or put anything after the end marker.

```
=== WORKER SUMMARY ===
## Files changed
- path/to/file — one line on what changed

## What and why
For each change: what you did, and the reason you did it that way. Name the
spec line or the rule from this file that drove the choice.

## Deviations from the spec
Anything you did differently from the spec, and why. "None" if none.

## Not done
Anything the spec asked for that you did not do, and why. "None" if none.

## Checks run
Each command you ran and its result (pass/fail, with the failing lines). Do not
claim a check passed unless you ran it and read its output. "None" if none.

## Open questions
Anything you were unsure about or that the reviewer should look at hardest.
"None" if none.
=== END SUMMARY ===
```

Be honest in it. Weakening a test or a check to make it pass is a deviation and
must be listed — say what it asserted and why you changed it.
