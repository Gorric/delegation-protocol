# delegation-protocol

A Claude Code skill for a strict division of labour: **the planning agent plans,
writes specs, and reviews — and never changes code.** Every code change goes to
a separate, cheaper worker model, one reviewable task at a time.

## Why

The planning agent's context is the scarce resource. The worker's is cheap.

That single fact reorganises everything. A task is well-scoped not when the
worker can hold it, but when **the planner can review the result** — because a
diff you cannot hold in your head is a diff where you cannot tell correct from
merely plausible. So tasks are small by construction: one file, a diff under
about 150 lines, a named check that fails loudly if the work is wrong, and no
judgement calls left open for the worker to guess at.

The rule that makes it work is the one that is hardest to keep: when a task
turns out to be too large, you **split it** — you never resolve it by writing
the code yourself. A protocol with an "except when it's quicker" clause is a
description of a discipline rather than the discipline itself.

## Install

As a plugin, in one step on Claude Code 2.1.275 or later:

```
/plugin install delegation-protocol --marketplace Gorric/delegation-protocol
```

On earlier versions, add the marketplace first:

```
/plugin marketplace add https://github.com/Gorric/delegation-protocol
/plugin install delegation-protocol
```

Or copy the skill directory in by hand:

```bash
git clone https://github.com/Gorric/delegation-protocol
cp -r delegation-protocol/skills/delegating-to-a-worker ~/.claude/skills/
```

## Setup

Run the skill once in a repository and it walks you through configuration. It
asks for:

- **Which worker** you have, probing your `PATH` for the ones it knows.
- **Where its binary is**, and **which model** to pass it.
- **Your repository's verification commands** — the checks a spec is allowed to
  name. Give full paths: a worker whose `PATH` differs from yours reports
  "command not found", verifies nothing, and still exits 0.
- **Which file holds your repository's worker rules** — the hard constraints
  handed to the worker on every run. The skill will help you write one if you
  do not have it yet.

Answers land in two files: machine-wide settings in
`~/.config/delegation-protocol/config.json`, per-repository settings in
`<repo>/.delegate/config.json`. Repository values override machine values.

Setup finishes by **actually delegating a trivial task** and requiring a
well-formed summary back. A configuration that has never completed a round trip
is not configured.

## Running a task

```bash
scripts/delegate.sh path/to/spec.md
```

A spec is a **file**, never an inline argument — real specs carry backticks,
`$`, and quotes, exactly the characters a single shell argument mangles.

Every run leaves three artifacts: the spec as sent, the full transcript, and the
worker's summary block. The summary is a claim, not evidence; the artifacts are
what you review it against.

## Checking the setup

```bash
scripts/doctor.sh           # is the whole chain sound?
scripts/doctor.sh --smoke   # ...and does a real round trip come back?
```

`doctor` prompts for nothing and reads no input, so it is equally useful during
setup and six months later when a run breaks. Reach for it before diagnosing
anything.

## Workers

The worker is described by a JSON preset holding an argv-array command template,
so any worker reachable from a command line can be driven — no shell re-quoting
at any stage.

**Only the `opencode` preset has ever actually been run.** The others
(`codex`, `claude-cli`, `generic`) are written from each tool's documented
interface and are marked `"verified": false`. Setup tells you when you have
picked an unverified one. If you get one working, a pull request correcting its
preset is the most useful thing you could send.

## License

MIT.
