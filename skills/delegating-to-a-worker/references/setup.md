# Setup

Run this once per machine, and once more per repository. You are the wizard:
ask the questions, run the probes, write the files. Nothing here prompts the
user from a script.

## Why you ask, and a script does not

An interactive setup script cannot work inside an agent session. Shell commands
run with standard input connected to the null device, so a script that prompts
with `read` receives end-of-file immediately — it either hangs or writes an
empty config, and **both failures look like success**.

So the work is split where each half cannot fail:

- **You ask.** Questions need judgement, context, and the ability to say what an
  answer changes.
- **`scripts/doctor.sh` detects and verifies.** It prompts for nothing, reads no
  input, and can be run by anything, now or in six months.

Run `doctor` **between** questions, not only at the end. A wrong binary path
should fail at step 3, not at step 8.

## What you are writing

Two files. Repository values override machine values key by key.

**Machine** — `~/.config/delegation-protocol/config.json` (override the
directory with `DP_CONFIG_HOME`):

```json
{
  "worker": "<preset name>",
  "binary": "<absolute path to the worker binary>",
  "model": "<model identifier the worker expects>",
  "host": "<base URL of the model host, or empty>",
  "command": ["{binary}", "run", "-m", "{model}", "{prompt_text}"],
  "stdin": false,
  "timeout_seconds": 3600
}
```

**Repository** — `<repo>/.delegate/config.json`:

```json
{
  "model": null,
  "worker_rules": "WORKER-RULES.md",
  "artifact_dir": ".delegate",
  "verify": ["<exact command, with full paths>"]
}
```

## The steps

### 1. Detect the platform

Find the operating system and shell. You need it to know which path style the
config will hold and whether `python3`, `python`, or `node` is present as the
JSON reader. Report what you found; ask nothing.

### 2. Find the worker

Probe `PATH` for the binaries the presets in `workers/` know about.

- **Exactly one found** → say which, and go on.
- **Several, or none** → ask which worker they want to use, listing what you
  found. This is a real question: a machine with two installs of the same tool
  may have only one that works.

### 3. Confirm the binary, and say whether the preset is trusted

Load `workers/<name>.json`. If its `verified` field is `false`, **say so
plainly** before going further: the preset was written from documentation and
has never been run. Offer to continue anyway — the smoke test at step 8 is what
will actually settle it.

Confirm the absolute path to the binary. A tool installed twice may resolve on
`PATH` to the copy that does not work, so prefer an explicit path over
`command -v` output when both exist.

Run `scripts/doctor.sh` now. It will report missing config, which is expected at
this point; what you are checking is that the binary it finds is the one you
meant.

### 4. Choose the model

If the preset knows how to list models from the host, run that probe and show
what came back. Otherwise ask for the model identifier, in exactly the form the
worker expects — most workers want `provider/model:tag`, and a bare model name
fails with an error that mentions the provider rather than the name.

### 5. Collect the verification commands

Ask which commands may be named as a task's check — the test runner, the type
checker, the linter.

**Warn about `PATH`, every time.** The worker does not necessarily inherit
yours. A command your shell runs happily becomes "command not found" in the
worker's, which **exits zero and verifies nothing** — the single most expensive
failure in the whole protocol, because it looks like a pass. Record absolute
paths.

### 6. Point at the worker rules

Ask whether the repository already has a worker-rules file.

- **It does** → record its path.
- **It does not** → offer to write one from
  [../templates/worker-rules.md](../templates/worker-rules.md), following
  [authoring-worker-rules.md](authoring-worker-rules.md). Do not skip this and
  do not generate one from guesswork: a rules file naming things that do not
  exist is worse than no file, because the worker trusts it more than it trusts
  the code.

### 7. Write the config, and ignore the artifacts

Write both files. Add the artifact directory to the repository's ignore file —
it fills with transcripts, and a reviewer should never see them in a diff.

### 8. Prove it

```sh
scripts/doctor.sh
scripts/doctor.sh --smoke
```

The first must exit 0 with every check reported. The second delegates a trivial,
reversible task and requires a well-formed summary block back.

**Setup is not finished until `--smoke` returns that block.** A configuration
that has never completed a round trip is not a configuration; it is a form that
was filled in. If it fails, [operating.md](operating.md) covers telling a wedged
run from a slow one.

## Then

Read [../SKILL.md](../SKILL.md) and start with a real task: plan it, spec it,
run it, review it.
