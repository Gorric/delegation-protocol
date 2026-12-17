#!/usr/bin/env bash
#
# Offline test suite for scripts/delegate.sh.
#
# These tests describe the configured runner: a machine config at
# $DP_CONFIG_HOME/config.json (default $HOME/.config/delegation-protocol) and
# a repository config at ./.delegate/config.json, repository keys overriding
# machine keys. The stub worker (tests/fake-worker.sh) stands in for the real worker
# via the config's `binary`, so nothing here touches a model host.
#
# They are expected to FAIL against the current runner, which reads no config
# at all; a later task generalises the runner until they pass. Every case is
# attempted -- there is deliberately no `set -e`, so a failing assertion is
# recorded by `no` instead of aborting the run.
set -uo pipefail

# Resolve directories without readlink -f (absent on macOS).
TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(cd "$TESTS_DIR/.." && pwd)"

PASS=0
FAIL=0

ok() {
  PASS=$((PASS + 1))
  printf 'ok   %s\n' "$1"
}

no() {
  FAIL=$((FAIL + 1))
  printf 'FAIL %s\n' "$1"
  printf '%s\n' "$2" | sed 's/^/  /'
}

# new_workspace: print the path of a fresh temporary working tree containing a
# git repo with an initial commit, a copy of the runner and the stub, and a
# WORKER-RULES.md holding the rules sentinel. mktemp -d supplies uniqueness;
# never date(1), which is not unique within a second.
new_workspace() {
  local ws
  ws="$(mktemp -d)" || return 1
  if [[ -z "$ws" ]]; then
    echo "new_workspace: mktemp -d produced no path" >&2
    return 1
  fi
  (
    cd "$ws" || exit 1
    git init -q || exit 1
    git -c user.email=t@t -c user.name=t commit -q --allow-empty -m init || exit 1
    mkdir -p "scripts" "tests" || exit 1
    # The runner sources scripts/config.sh from its own directory, so the
    # workspace needs the library too. Copying only the runner produced a
    # suite that failed every case because nothing could launch.
    cp "$SKILL_DIR/scripts/delegate.sh" "scripts/delegate.sh" || exit 1
    chmod +x "scripts/delegate.sh" || exit 1
    cp "$SKILL_DIR/scripts/config.sh" "scripts/config.sh" || exit 1
    chmod +x "scripts/config.sh" || exit 1
    cp "$SKILL_DIR/tests/fake-worker.sh" "tests/fake-worker.sh" || exit 1
    chmod +x "tests/fake-worker.sh" || exit 1
    printf '%s\n' 'RULES-SENTINEL-LINE' > "WORKER-RULES.md" || exit 1
  ) || return 1
  printf '%s' "$ws"
}

# write_config <workspace> <stdin-flag>: write the machine config under
# <workspace>/cfghome and the repository config under <workspace>/.delegate.
# The machine binary points at the stub inside the workspace. Backslashes in
# the path are escaped so the JSON stays parseable on any platform.
write_config() {
  local ws="$1" stdin_flag="$2"
  local bin bin_json
  bin="$ws/tests/fake-worker.sh"
  bin_json="$(printf '%s' "$bin" | sed 's|\\|\\\\|g')"
  mkdir -p "$ws/cfghome" "$ws/.delegate" || return 1
  cat > "$ws/cfghome/config.json" <<EOF || return 1
{
  "worker": "fake",
  "binary": "$bin_json",
  "model": "test/model:1",
  "host": "",
  "command": ["{binary}", "run", "-m", "{model}", "{prompt_text}"],
  "stdin": $stdin_flag,
  "timeout_seconds": 60
}
EOF
  cat > "$ws/.delegate/config.json" <<EOF || return 1
{
  "model": null,
  "worker_rules": "WORKER-RULES.md",
  "artifact_dir": ".delegate",
  "verify": []
}
EOF
}

# 1. A first run before setup must fail with guidance, not launch a worker
# with an empty model.
case_no_config() {
  local ws out rc guidance
  ws="$(new_workspace)" || { no "case_no_config: missing config fails with setup guidance" "could not create a workspace"; return; }
  # No config files at all: neither cfghome/config.json nor .delegate/config.json.
  out="$ws/out.txt"
  printf 'A spec that must not be delegated: this workspace has no configuration.\n' > "$ws/spec.md" || {
    no "case_no_config: missing config fails with setup guidance" "could not write the spec file"; return; }
  (
    cd "$ws" || exit 1
    # Pin the worker binary to the stub in every case. A test must never be
    # able to launch a real worker: an earlier run of this suite spawned real
    # worker processes that had to be killed by process id.
    export DP_CONFIG_HOME="$ws/cfghome"
    export OC_BIN="$ws/tests/fake-worker.sh"
    "$ws/scripts/delegate.sh" "$ws/spec.md"
  ) >"$out" 2>&1
  rc=$?
  if grep -qi 'setup' "$out"; then guidance=yes; else guidance=no; fi
  if [[ $rc -ne 0 && "$guidance" = yes ]]; then
    ok "case_no_config: missing config fails with setup guidance"
  else
    no "case_no_config: missing config fails with setup guidance" \
      "runner exit=$rc (expected non-zero); output mentions 'setup': $guidance (expected yes)"
  fi
}

# 2. A worker_rules file that does not exist must stop the run before the
# worker is launched, rather than send a prompt whose rules are silently gone.
case_missing_rules() {
  local ws rc argv_created
  ws="$(new_workspace)" || { no "case_missing_rules: a missing rules file aborts before the worker launches" "could not create a workspace"; return; }
  write_config "$ws" false || { no "case_missing_rules: a missing rules file aborts before the worker launches" "could not write the config"; return; }
  rm "$ws/WORKER-RULES.md" || { no "case_missing_rules: a missing rules file aborts before the worker launches" "could not delete WORKER-RULES.md"; return; }
  printf 'A valid spec for the missing-rules case.\n' > "$ws/spec.md" || {
    no "case_missing_rules: a missing rules file aborts before the worker launches" "could not write the spec file"; return; }
  (
    cd "$ws" || exit 1
    export DP_CONFIG_HOME="$ws/cfghome"
    export OC_BIN="$ws/tests/fake-worker.sh"
    export FAKE_WORKER_ARGV_FILE="$ws/argv.txt"
    "$ws/scripts/delegate.sh" "$ws/spec.md"
  ) >"$ws/out.txt" 2>&1
  rc=$?
  if [[ -e "$ws/argv.txt" ]]; then argv_created=yes; else argv_created=no; fi
  if [[ $rc -ne 0 && "$argv_created" = no ]]; then
    ok "case_missing_rules: a missing rules file aborts before the worker launches"
  else
    no "case_missing_rules: a missing rules file aborts before the worker launches" \
      "runner exit=$rc (expected non-zero); worker argv file created: $argv_created (expected no)"
  fi
}

# 3. The prompt the worker receives is the rules file, then the spec, then the
# summary instruction: rules above spec, delivered by the runner.
case_rules_prepended() {
  local ws rc rules_line spec_line
  ws="$(new_workspace)" || { no "case_rules_prepended: the worker prompt carries the rules above the spec" "could not create a workspace"; return; }
  write_config "$ws" false || { no "case_rules_prepended: the worker prompt carries the rules above the spec" "could not write the config"; return; }
  printf 'SPEC-SENTINEL-LINE\n' > "$ws/spec.md" || {
    no "case_rules_prepended: the worker prompt carries the rules above the spec" "could not write the spec file"; return; }
  (
    cd "$ws" || exit 1
    export DP_CONFIG_HOME="$ws/cfghome"
    export OC_BIN="$ws/tests/fake-worker.sh"
    export FAKE_WORKER_ARGV_FILE="$ws/argv.txt"
    "$ws/scripts/delegate.sh" "$ws/spec.md"
  ) >"$ws/out.txt" 2>&1
  rc=$?
  rules_line=""
  spec_line=""
  if [[ -f "$ws/argv.txt" ]]; then
    rules_line="$(grep -n 'RULES-SENTINEL-LINE' "$ws/argv.txt" | awk -F: 'NR==1{print $1}')"
    spec_line="$(grep -n 'SPEC-SENTINEL-LINE' "$ws/argv.txt" | awk -F: 'NR==1{print $1}')"
  fi
  if [[ -z "$rules_line" || -z "$spec_line" ]]; then
    no "case_rules_prepended: the worker prompt carries the rules above the spec" \
      "worker argv file created: $([[ -f "$ws/argv.txt" ]] && echo yes || echo no); RULES-SENTINEL-LINE found: $([[ -n "$rules_line" ]] && echo yes || echo no); SPEC-SENTINEL-LINE found: $([[ -n "$spec_line" ]] && echo yes || echo no)"
    return
  fi
  if [[ "$rules_line" -lt "$spec_line" ]]; then
    ok "case_rules_prepended: the worker prompt carries the rules above the spec"
  else
    no "case_rules_prepended: the worker prompt carries the rules above the spec" \
      "rules sentinel at line $rules_line, spec sentinel at line $spec_line (rules must be at a lower line number)"
  fi
}

# 4. With stdin true, the rendered prompt goes to the worker's standard
# input, not onto the command line.
case_stdin_mode() {
  local ws rc stdin_has argv_has
  ws="$(new_workspace)" || { no "case_stdin_mode: with stdin true the prompt goes to stdin, not argv" "could not create a workspace"; return; }
  write_config "$ws" true || { no "case_stdin_mode: with stdin true the prompt goes to stdin, not argv" "could not write the config"; return; }
  printf 'SPEC-SENTINEL-LINE\n' > "$ws/spec.md" || {
    no "case_stdin_mode: with stdin true the prompt goes to stdin, not argv" "could not write the spec file"; return; }
  (
    cd "$ws" || exit 1
    export DP_CONFIG_HOME="$ws/cfghome"
    export OC_BIN="$ws/tests/fake-worker.sh"
    export FAKE_WORKER_ARGV_FILE="$ws/argv.txt"
    export FAKE_WORKER_STDIN_FILE="$ws/stdin.txt"
    "$ws/scripts/delegate.sh" "$ws/spec.md"
  ) >"$ws/out.txt" 2>&1
  rc=$?
  stdin_has=no
  argv_has=no
  if [[ -f "$ws/stdin.txt" ]] && grep -q 'SPEC-SENTINEL-LINE' "$ws/stdin.txt"; then stdin_has=yes; fi
  if [[ -f "$ws/argv.txt" ]] && grep -q 'SPEC-SENTINEL-LINE' "$ws/argv.txt"; then argv_has=yes; fi
  if [[ "$stdin_has" = yes && "$argv_has" = no ]]; then
    ok "case_stdin_mode: with stdin true the prompt goes to stdin, not argv"
  else
    no "case_stdin_mode: with stdin true the prompt goes to stdin, not argv" \
      "stdin file has SPEC-SENTINEL-LINE: $stdin_has (expected yes); argv file has it: $argv_has (expected no)"
  fi
}

# 5. A spec path containing a space must survive every stage of the runner.
case_spec_path_with_space() {
  local ws rc has
  ws="$(new_workspace)" || { no "case_spec_path_with_space: a spec path with spaces survives every stage" "could not create a workspace"; return; }
  write_config "$ws" false || { no "case_spec_path_with_space: a spec path with spaces survives every stage" "could not write the config"; return; }
  printf 'SPEC-SENTINEL-LINE\n' > "$ws/my spec file.md" || {
    no "case_spec_path_with_space: a spec path with spaces survives every stage" "could not write the spec file"; return; }
  (
    cd "$ws" || exit 1
    export DP_CONFIG_HOME="$ws/cfghome"
    export OC_BIN="$ws/tests/fake-worker.sh"
    export FAKE_WORKER_ARGV_FILE="$ws/argv.txt"
    "$ws/scripts/delegate.sh" "$ws/my spec file.md"
  ) >"$ws/out.txt" 2>&1
  rc=$?
  has=no
  if [[ -f "$ws/argv.txt" ]] && grep -q 'SPEC-SENTINEL-LINE' "$ws/argv.txt"; then has=yes; fi
  if [[ "$has" = yes ]]; then
    ok "case_spec_path_with_space: a spec path with spaces survives every stage"
  else
    no "case_spec_path_with_space: a spec path with spaces survives every stage" \
      "recorded prompt has SPEC-SENTINEL-LINE: $has (expected yes); argv file created: $([[ -f "$ws/argv.txt" ]] && echo yes || echo no)"
  fi
}

# 6. The most important case: a worker that exits 0 having printed no summary
# block is reported as a failure, never as a success.
case_silent_worker() {
  local ws rc names_missing
  ws="$(new_workspace)" || { no "case_silent_worker: a silent worker that exits 0 is a failure" "could not create a workspace"; return; }
  write_config "$ws" false || { no "case_silent_worker: a silent worker that exits 0 is a failure" "could not write the config"; return; }
  printf 'A normal spec for the silent-worker case.\n' > "$ws/spec.md" || {
    no "case_silent_worker: a silent worker that exits 0 is a failure" "could not write the spec file"; return; }
  (
    cd "$ws" || exit 1
    export DP_CONFIG_HOME="$ws/cfghome"
    export OC_BIN="$ws/tests/fake-worker.sh"
    export FAKE_WORKER_SILENT=1
    "$ws/scripts/delegate.sh" "$ws/spec.md"
  ) >"$ws/out.txt" 2>&1
  rc=$?
  if grep -Eiq '(no|missing)[[:space:]].*summary|summary[[:space:]].*(missing|absent|not[[:space:]]+found)' "$ws/out.txt"; then
    names_missing=yes
  else
    names_missing=no
  fi
  if [[ $rc -ne 0 && "$names_missing" = yes ]]; then
    ok "case_silent_worker: a silent worker that exits 0 is a failure"
  else
    no "case_silent_worker: a silent worker that exits 0 is a failure" \
      "runner exit=$rc (expected non-zero); output names the missing summary: $names_missing (expected yes)"
  fi
}

# 7. Two runs starting in the same second must not overwrite each other's
# transcript: the artifact directory ends up with two distinct *.log files.
case_stamp_collision() {
  local ws b_ws f a_base a_ok pids i pid b_count detail
  # The old body ran the runner twice in sequence and counted two logs. The
  # stub returns in milliseconds, so whether the two runs shared a clock
  # second was chance: the case passed on a fast machine without ever testing
  # a collision. Two assertions replace it, both of which must hold.

  # A -- the stamp carries a uniqueness component. Deterministic: it asks what
  # the name is, not whether two runs happened to collide.
  ws="$(new_workspace)" || { no "case_stamp_collision: two runs in the same second keep two distinct logs" "could not create a workspace"; return; }
  write_config "$ws" false || { no "case_stamp_collision: two runs in the same second keep two distinct logs" "could not write the config"; return; }
  printf 'SPEC-SENTINEL-LINE\n' > "$ws/spec.md" || {
    no "case_stamp_collision: two runs in the same second keep two distinct logs" "could not write the spec file"; return; }
  (
    cd "$ws" || exit 1
    export DP_CONFIG_HOME="$ws/cfghome"
    export OC_BIN="$ws/tests/fake-worker.sh"
    "$ws/scripts/delegate.sh" "$ws/spec.md"
  ) >"$ws/outA.txt" 2>&1
  a_base=""
  for f in "$ws"/.delegate/*.log; do
    [[ -e "$f" ]] || continue
    a_base="${f##*/}"
    break
  done
  a_ok=no
  if [[ -n "$a_base" ]] && printf '%s' "$a_base" | grep -Eq '^[0-9]{8}-[0-9]{6}-[0-9]+\.log$'; then
    a_ok=yes
  fi
  if [[ "$a_ok" = yes ]]; then
    detail="A ok: log basename '$a_base' carries the uniqueness component"
  else
    detail="A FAIL: log basename '${a_base:-<none>}' does not match ^[0-9]{8}-[0-9]{6}-[0-9]+[.]log\$"
  fi

  # B -- concurrent runs do not collide. Five runs started at once must leave
  # five logs; waited on by process id so the case cannot return early.
  b_ws="$(new_workspace)" || {
    no "case_stamp_collision: two runs in the same second keep two distinct logs" \
      "$detail; could not create the second workspace"; return; }
  write_config "$b_ws" false || {
    no "case_stamp_collision: two runs in the same second keep two distinct logs" \
      "$detail; could not write the second config"; return; }
  printf 'SPEC-SENTINEL-LINE\n' > "$b_ws/spec.md" || {
    no "case_stamp_collision: two runs in the same second keep two distinct logs" \
      "$detail; could not write the second spec file"; return; }
  pids=()
  for i in 1 2 3 4 5; do
    (
      cd "$b_ws" || exit 1
      export DP_CONFIG_HOME="$b_ws/cfghome"
      export OC_BIN="$b_ws/tests/fake-worker.sh"
      "$b_ws/scripts/delegate.sh" "$b_ws/spec.md"
    ) >"$b_ws/out$i.txt" 2>&1 &
    pids+=("$!")
  done
  for pid in "${pids[@]}"; do
    wait "$pid"
  done
  b_count=0
  for f in "$b_ws"/.delegate/*.log; do
    [[ -e "$f" ]] || continue
    b_count=$((b_count + 1))
  done
  if [[ "$b_count" -eq 5 ]]; then
    detail="$detail; B ok: five concurrent runs left $b_count logs"
  else
    detail="$detail; B FAIL: five concurrent runs left $b_count logs under $b_ws/.delegate, expected 5"
  fi

  if [[ "$a_ok" = yes && "$b_count" -eq 5 ]]; then
    ok "case_stamp_collision: two runs in the same second keep two distinct logs"
  else
    no "case_stamp_collision: two runs in the same second keep two distinct logs" "$detail"
  fi
}

case_no_config
case_missing_rules
case_rules_prepended
case_stdin_mode
case_spec_path_with_space
case_silent_worker
case_stamp_collision

printf 'passed: %s  failed: %s\n' "$PASS" "$FAIL"
if [[ "$FAIL" -gt 0 ]]; then
  exit 1
fi
exit 0
