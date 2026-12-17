# Reviewing the result

A zero exit means the worker finished. It does not mean the work is right.

Every run leaves three artifacts in the configured artifact directory: the spec
as it was sent, the full transcript, and the worker's summary block. The spec
copy is what makes a re-spec possible; keep it.

## The order

Do these in order. The order is the point — the summary tells you where to look
before you look.

1. **Read the summary.** Where the worker says it deviated, or was unsure, is
   where to look hardest.
2. **Read `git diff` in full.** Check the files touched are the files you named,
   and that the diff matches the summary.
3. **Read every changed assertion.** In any diff that touches a test, read each
   changed expectation and ask what it used to pin. A check altered to agree
   with the code is the most expensive thing a worker does, because it looks
   like a pass.
4. **Run the verification the spec promised.** Yourself. Read the output.
5. **Check for stray notes.** Some workers write memories or scratch files
   outside the files you named. Look, and delete what you find.
6. **Judge.**

## The summary is a claim, not evidence

Check every claim against the diff and the real output. Each of these is a
review failure on its own:

- no summary block in the log;
- a file in the diff the summary does not mention;
- a check reported as passed that you cannot reproduce.

## The judgement ladder

- **Good** → commit, then push once the verification has passed. Put the
  summary's reasoning in the commit message where it explains a choice the diff
  does not.
- **Close** → delegate a fix-up spec quoting the failing output and the relevant
  summary lines **verbatim**. Paraphrase loses the detail that matters.
- **Badly wrong** → discard the changes and re-spec more narrowly.
- **Twice wrong on the same task** → the task is too large or the spec is
  ambiguous. Split it further and rewrite the spec. Do not send the same spec a
  third time.
- **Wrong again after splitting, and it cannot be split further** → **stop and
  ask your human partner.** Do not write it yourself. This is the end of the
  ladder, and it is deliberately not "do it yourself".

## "Pre-existing" needs the right baseline

A worker that stashes its change and re-runs to show a failure predates its work
is doing the right thing — but that only proves the failure predates **this
task**, not that it is environmental. A failure introduced three tasks ago by
another delegation looks exactly the same.

**Compare failing-test file sets, never counts.** A project with ambient
failures — a missing optional tool, a platform quirk — has a noise floor, and
counts hide a swap: one new failure and one fixed nets to zero. Get the baseline
by running the same subset against the merge base in a throwaway checkout, and
compare which files failed.

A stale baseline file checked into the repository goes wrong the moment a task
renames or deletes a test. Generate it; do not store it.

## After a rename, grep for other pins

When a task changes a name or a string, search the whole tree for anything else
pinning the old one. A test that was already failing for an unrelated reason
shows no change when you break it — so it hides.

## Branch first, push when done, finish with a pull request

**Never commit to the default branch.** Create the branch before the first
delegation of a phase.

**Push when a reviewable unit is finished** — one task's commit once its
verification has passed, not a half-swept tree. Work that exists only on one
machine is work that is one careless reset from gone.

**The last act of a phase is a pull request.** Not optional, and not something to
wait to be asked for. Write the body as a file, like a spec — it carries
backticks, `$`, and quotes.

What belongs in the body: what shipped, what turned out unnecessary and why, what
was deliberately left, the verification output, and every defect found along the
way. A reviewer reading it should not have to ask what a commit was for.

Confirm the pull request exists by listing it, rather than trusting the output of
the command that created it.
