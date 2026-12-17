# Worker rules

<!--
This file is handed to the worker on every single run. Keep it short enough to
stay read: hard constraints only, no tutorials, no history.

The test for inclusion: a rule belongs here only if breaking it fails SILENTLY —
code that compiles, looks right, passes review at a glance, and is wrong.
Anything that fails loudly is already caught by your checks and does not need a
rule.

Delete every section you have nothing for. An empty heading invites the worker
to invent content for it.
-->

Hard constraints for a delegated task in this repository. Every rule here causes
a silent failure when broken.

## Scope

- Change **only** the files your spec names. If the task seems to need another
  file, stop and say so in your final message instead of editing it.
- Do not reformat, re-sort imports, or "tidy" code you were not asked to change.
- Do not add dependencies.
- Match the surrounding style.

<!-- One line on what this codebase's comments are for, if it has a convention. -->

## <Area: data, schema, migrations>

<!--
Irreversible or boot-breaking invariants. Typical silent killers:
- a migration or schema step that is applied once by name and silently skipped
  if edited afterwards
- append-only tables, enforced by triggers rather than by code
- numbers or identifiers reserved for work that ships out of order
- anything whose breakage appears first on someone else's machine
-->

## <Area: handlers, services, entry points>

<!--
Invariants enforced by a check that reads SOURCE TEXT rather than behaviour.
These are the cruellest: a behaviourally identical refactor still fails, and the
failure message never mentions the rule. Name the exact literal required and say
that moving it into a helper does not satisfy the check.
-->

## <Area: styling and markup>

<!--
Rules whose breach produces something that renders rather than something that
errors: colour tokens vs raw values, which scale applies where, properties that
must never be transitioned or overridden, layout values that silently break
scrolling or stickiness.
-->

## <Area: framework traps>

<!--
The two or three mistakes this framework invites that type-check cleanly and
fail at runtime, in the specific form this codebase has hit them.
-->

## Tests

<!--
How tests are built and run here, and in particular:
- any test that asserts on source text rather than behaviour
- the harness or fixture that must be used instead of the obvious one
- what must never be booted, started, or listened on inside a test
Say plainly: when such a test fails, satisfy it as written.
-->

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
