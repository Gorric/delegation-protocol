# Writing a spec

A spec is the whole of what the worker knows. It has no memory of earlier tasks,
no view of your plan, and no way to ask. Everything it needs is in the file, and
everything in the file it will treat as instruction.

## A spec is a file

```sh
scripts/delegate.sh path/to/spec.md
```

**Never an inline shell argument.** Real specs carry backticks, `$`, and quotes
— exactly the characters a single shell argument mangles.

**Write it with a file-writing tool, not a shell heredoc.** Even a quoted
heredoc mangles backslashes, and one apostrophe in the prose aborts the whole
command with "unexpected EOF while looking for matching quote".

Keep specs outside the repository — a scratch directory, not a tracked path.
They are your working notes, and the runner already archives each one beside its
log.

## What every spec states

**Exact file paths**, and the sentence *do not modify any other file*. Name the
file the worker will be tempted to edit instead, and say why it is already
correct.

**What to change, concretely.** Quote the current text if it is short, with line
numbers. The specs that come back right on the first try are the ones carrying
the exact before and after.

**Signatures** for anything new: names, parameters, return types. You decide
these in the plan — the worker types them.

**The one constraint this task is most likely to break.** Your worker-rules file
is loaded on every run; do not restate it. Name the single rule this task puts
most at risk.

**How it will be checked** — the exact command, and whether the worker should
run it too. Give full paths for anything that might not be on the worker's
`PATH`.

## Say what may not be weakened

A worker that cannot make a check pass will sometimes make the check agree with
the code instead. Name the specific temptation this task offers:

- do not loosen an exact comparison to a looser one;
- do not sort, filter, or normalise the value being compared;
- do not delete the awkward case;
- do not mark a test skipped or pending.

A general "do not weaken the tests" does not work. The specific one does.

## Name the failures that are already there

If the project has failures unrelated to this task — a missing optional tool, a
platform quirk — **list them, by name**, and say they are expected to remain.
Otherwise the worker either chases them for an hour or reports a successful run
as broken.

For anything that could break the project at startup, the real check is a clean
run from scratch, not a single test file. Say so explicitly.

## Template

```markdown
# Task: <one line, imperative>

## File

`exact/path/to/file` — do not modify any other file.

(If relevant: `other/path` looks related but is already correct because <why>.
Do not touch it.)

## What to change

<The current text, quoted, with line numbers.>

Replace it with:

<The exact new text, or the exact signature.>

## Constraints

- <The one worker-rules rule this task is most likely to break.>
- Do not <the specific weakening this task invites>.

## How this will be checked

The reviewer will run:

    <exact command, with full paths>

Expected: <the exact output or result that means it passed>

These failures already exist and must remain: <names>. Do not try to fix them.

Run the check yourself before you finish, and report its real output.
```

## Before you send it

Read the spec as though you had never seen the project. If any sentence needs
knowledge that is not in the file, the worker does not have it either.

Then check the tree is clean. Discarding a bad result discards every
uncommitted change, not only the worker's.
