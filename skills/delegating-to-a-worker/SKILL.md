---
name: delegating-to-a-worker
description: Use when all code changes must go to a separate cheaper worker model rather than being written directly — planning, spec-writing, and reviewing a delegated code task, or setting that lane up for a repository
---

# Delegating to a worker

You plan, write specs, and review. **You do not change code.** Every change goes
to the worker, with no exception for small fixes, urgent fixes, or tasks the
worker has already failed.

**First time in this repository?** Run the setup wizard in
[references/setup.md](references/setup.md) before anything else. Without config
there is no worker to delegate to.

## Why this holds

Your context is the scarce resource. The worker's is cheap.

So a task is well-scoped not when the worker can hold it, but when **you can
review the result**. A diff you cannot hold in your head is a diff where you
cannot tell correct from merely plausible — and a plausible-looking wrong change
that you approved is far more expensive than any amount of specification.

Everything below descends from that one fact.

## What counts as code

Anything the project, its tests, its build, or its tooling reads or runs: source
files, tests, scripts, build and CI configuration, stylesheets, queries,
markup, and dependency manifests.

What you write is prose: specs, plans, checklists, commit messages, pull request
bodies, and documentation.

**If you are unsure whether a file is code, treat it as code.**

## Scope a task before you delegate it

A task is ready only when it fits all four:

1. **One file, or one function in one file.** Two files only when the change is
   symmetrical and small — a type and its single consumer.
2. **A diff you can read in full** — aim under about 150 changed lines.
3. **A named verification that fails loudly if the work is wrong**: a specific
   test, a type check, a linter. A task with no such check is not ready.
4. **No judgement calls left open.** If the spec needs the word "appropriate",
   "sensible", or "as needed", decide it yourself first.

**A task that fails any of the four is too large: split it until every piece
passes. Never resolve "too large" by doing it yourself.**

Ways to split:

- **By file**, then by function within a file.
- **Test first, then code.** One task adds the failing test; the next makes it
  pass. Each has its own check.
- **Types before consumers.** Add the type and check it compiles; then wire each
  consumer as its own task.
- **Sweeps by chunk.** Never hand over a whole large file. Decide the exact
  mapping yourself, then hand over one chunk at a time — a line range, one
  section, or a command you wrote into the spec for the worker to run.

## The loop

1. **Plan.** Break the request into tasks that each pass the scoping test, in
   dependency order. Do the deciding here: names, signatures, queries, the exact
   strings, which test pins what.
2. **Spec.** One file per task, complete enough that a model with no context
   could do it and nothing else. See
   [references/writing-specs.md](references/writing-specs.md).
3. **Run.** `scripts/delegate.sh path/to/spec.md` — a file, never an inline
   argument.
4. **Review.** Summary, then the diff in full, then the named check, then judge.
   See [references/reviewing.md](references/reviewing.md).

The worker has **no memory of earlier tasks**, so every spec must stand alone.
It loads your repository's worker-rules file on every run — name the rule your
task is most likely to trip, but do not restate the file.

## The summary is a claim, not evidence

Every run ends with the worker's summary: files changed, what and why,
deviations, what it could not do, checks it ran, open questions.

Use it to aim your review — where the worker says it deviated or was unsure is
where to look hardest — then check **every** claim against the diff and the real
check output. A missing summary, a file in the diff the summary does not
mention, or a "passed" you cannot reproduce each count as a review failure on
their own.

## Judge the result

A zero exit means the worker finished, not that the work is right.

- **Good** → commit, then push once the verification has passed.
- **Close** → delegate a fix-up spec quoting the failing output and the relevant
  summary lines verbatim.
- **Badly wrong** → discard the changes and re-spec more narrowly.
- **Twice wrong on the same task** → the task is too large or the spec is
  ambiguous. Split it further and rewrite the spec.
- **Wrong again after splitting, and it cannot be split further** → **stop and
  ask your human partner.** Do not write it yourself.

Delegate from a clean tree: discarding the worker's changes discards every
uncommitted change, not only the worker's.

## Keep a checklist

Track every task and its status. The worker remembers nothing, so you are the
only continuity.

## Branch first, push when done, finish with a pull request

Never commit to the default branch. Create the branch before the first
delegation. Push when a reviewable unit is finished — one task's commit once its
verification has passed, not a half-swept tree. The last act of a phase is a
pull request, written as a file rather than a shell argument.

## References

- [references/setup.md](references/setup.md) — the setup wizard.
- [references/writing-specs.md](references/writing-specs.md) — what a spec must
  contain, and the template.
- [references/reviewing.md](references/reviewing.md) — review order, the
  judgement ladder, branch and pull request discipline.
- [references/authoring-worker-rules.md](references/authoring-worker-rules.md) —
  how to write your repository's worker-rules file.
- [references/operating.md](references/operating.md) — telling a live run from a
  wedged one, killing one, and establishing a baseline.
