# Authoring your repository's worker rules

The protocol travels. Your repository's hard constraints do not — they are the
one part no skill can ship for you, and they are what turns a worker that writes
plausible code into one that writes correct code.

Start from [templates/worker-rules.md](../templates/worker-rules.md).

## The test for what belongs

**A rule belongs in the file only if breaking it fails silently.**

Silent means: the code compiles, the tests pass, review at a glance finds
nothing, and it is wrong. Perhaps it is wrong only on another machine, only on
an existing database, only in a month.

Anything that fails loudly does not need a rule. Your checks already catch it,
and the worker will fix it before you ever see it. Every loud rule you add
crowds out a silent one, because the file is read on every single run and a long
file is a skimmed file.

## Where to find them

Four places, in rough order of yield:

**The checks your CI runs that are not tests.** A grep over source text, a
format assertion, a token or dependency rule. These fail with messages that
describe the check, never the change that broke it — exactly the signature of a
rule worth writing down.

**Tests that assert on source text rather than behaviour.** Search your test
suite for anything that stringifies a function, reads a file as text, or greps
the tree. A behaviourally identical refactor fails these, and the failure never
explains why. Say plainly in the rules: when such a test fails, satisfy it as
written.

**Invariants enforced below your code** — database triggers, generated files,
constraints, anything applied once and then skipped by name. The worker cannot
see these from the source it is editing.

**Your own incident history.** The bug that took an afternoon, twice. Search
commit messages for reverts and for fixes to things that "looked right". Each
one is a rule, and each one should carry the mechanism, not the scolding: *this
fails because the runner skips names it has already applied*, not *be careful
with migrations*.

## Verify every name against the source

Write nothing from memory or from your project's prose documentation. Open the
file and read the actual identifier.

Documentation drifts: it names tokens that were renamed, functions that moved,
and flags that were removed. A worker handed a stale name invents something
plausible around it — and the result compiles. If your rules file mentions a
name that no longer exists, **it is worse than silence**, because the worker
trusts it more than it trusts the code.

When you finish, grep the repository for each name you wrote. Anything with zero
hits was wrong.

## Say what the mechanism is

Compare:

> Never edit a migration that has already run.

with:

> Never edit a migration that has already run. The runner applies migrations by
> name and skips any name already recorded, so editing one that has run silently
> never re-runs on an existing database. Always add a new one.

The first is a rule to be obeyed or forgotten. The second lets the worker
recognise the same trap in a form you did not anticipate. Mechanism generalises;
prohibition does not.

## Keep it short

Everything in this file is paid for on every run. Aim for one screen per area and
delete every section you have nothing for — an empty heading invites the worker
to invent content for it.

Revisit it when a review failure teaches you something new. The file should grow
by findings, not by caution.
