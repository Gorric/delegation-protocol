# Operating the worker

Everything here was learned by delegating. None of it is about scoping a task,
which is why none of it is in the protocol.

## One run at a time

Concurrent runs contend over the worker's own session state and over the single
model host. The later arrival wins and the earlier one starves indefinitely —
not slowly, but forever.

Other sessions in sibling checkouts delegate through the same config, so "mine
is the only one" is an assumption worth checking rather than believing.

## Launch it in the background

Use your harness's own backgrounding, not a trailing `&`. A `&` inside a shell
call does not survive the call returning: the log file is created and then stays
at zero bytes forever, which looks exactly like a worker thinking hard.

## Telling a live run from a wedged one

**Wall-clock time tells you nothing.** A healthy task takes anywhere from two to
fifteen minutes and often writes nothing for the first minute or two. A run that
has been alive for an hour may have done nothing at all.

**The cheapest real check is the log's modification time.** Compare it with the
current time:

- **Written within the last minute** → working, whatever else you observe.
- **Empty, and no worker process alive** → wedged.

If you reach for CPU, read it on the process that actually runs the worker, not
on a terminal wrapper. Inference happens on the model host, so during a model
call *no local process is busy* — an idle wrapper with a couple of CPU-seconds
after twenty minutes is a perfectly healthy run, and it looks identical to a
hang. The wrapper's **absence** is the signal, not its CPU.

Before blaming the model host, ask it. A healthy host answers a direct request in
a few seconds and loads a model on demand. If the host answers while the worker
has burnt no CPU and never loaded the model, the worker never issued the
request: the problem is local.

## Killing a run

Stopping the runner kills **only the wrapper script**. The worker's own
processes keep running and the next launch starves behind them. Kill them by
process id.

Then disarm any watcher you armed for that run. A loop waiting for the log to
become non-empty waits on a condition a killed run can never satisfy, and will
wait for hours.

Expect one wasted relaunch after a hard kill: killing mid-inference tends to
leave the next launch wedged.

## Distrust the diagnosis, keep the response

When a run wedges, a confident explanation of *why* is usually wrong. Several
plausible causes will suggest themselves; a plugin, a chained launch, a
contended lock. Treat each with suspicion unless removing it actually fixes the
problem — and check that it did, because the fix that "obviously" worked often
had nothing to do with it.

What stays reliable is the response, not the theory: kill every process
belonging to the worker and launch again. Record what you observed rather than
what you concluded.

## Paths and `PATH`

The worker does not necessarily inherit your `PATH`. A check that your shell
runs happily becomes "command not found" in the worker's, which **exits zero**
and verifies nothing.

Every command a spec names should be an absolute path, or come from the verified
list your setup recorded. `doctor` checks exactly this, which is why it runs
each configured verification command rather than merely reading it.
