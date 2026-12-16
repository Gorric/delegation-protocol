#!/usr/bin/env bash
#
# Config reader for the delegation protocol. This file is a library: SOURCE
# IT, DO NOT EXECUTE IT.
#
#   . skills/delegating-to-a-worker/scripts/config.sh
#   dp_load_config || exit 1
#
# It reads the machine config at "$DP_CONFIG_HOME/config.json" (default
# "$HOME/.config/delegation-protocol") and the repository config at
# ./.delegate/config.json, merges them -- a repository key that is absent
# or JSON null falls back to the machine value -- and leaves the result in
# the shell variables documented above dp_load_config. Silence is the
# success signal: dp_load_config prints nothing when it returns 0.
#
# There is deliberately no `set -e` and no `exit` in this file: it is
# sourced, and `exit` would kill the caller. Every failure path uses
# `return`.

# The interpreter chosen by dp_json_get, cached so the probe runs once per
# shell rather than once per key.
DP_JSON_READER="${DP_JSON_READER:-}"

# dp_json_get <file> <key>
#
# Print the value of a top-level JSON key. A scalar prints as a single
# line; a list -- the `command` and `verify` keys -- prints one element
# per line, so an element containing spaces stays whole when the caller
# reads the output line by line. Prints nothing and returns 0 when the
# key is absent or JSON null.
#
# The interpreter is probed once, in the order python3, python, node, and
# cached in DP_JSON_READER. Each candidate must also answer --version: on
# Windows, `python3` is often an App Execution Alias stub that command -v
# finds but that exits non-zero without reading anything, so probing by
# existence alone would pick it and then fail every read. If no candidate
# works, print the message below to stderr and return 1.
#
# On any failure a message naming the problem goes to stderr and the
# return status is 1.
dp_json_get() {
  local file="${1:-}"
  local key="${2:-}"
  if [[ -z "$file" || -z "$key" ]]; then
    printf 'usage: dp_json_get <file> <key>\n' >&2
    return 1
  fi

  local reader="${DP_JSON_READER:-}"
  if [[ -z "$reader" ]]; then
    local candidate
    for candidate in python3 python node; do
      if command -v "$candidate" >/dev/null 2>&1 \
        && "$candidate" --version >/dev/null 2>&1; then
        reader="$candidate"
        break
      fi
    done
    if [[ -z "$reader" ]]; then
      printf 'delegation-protocol: need python3, python, or node to read config\n' >&2
      return 1
    fi
    DP_JSON_READER="$reader"
  fi

  # The snippets are single-quoted arguments so the shell never expands
  # anything inside them; they must not contain a single quote themselves.
  if [[ "$reader" == "python3" || "$reader" == "python" ]]; then
    "$reader" -c '
import json, sys
sys.stdout.reconfigure(newline="\n")
def render(item):
    if isinstance(item, bool):
        return "true" if item else "false"
    if isinstance(item, str):
        return item
    return json.dumps(item)
try:
    with open(sys.argv[1], encoding="utf-8") as fh:
        data = json.load(fh)
except Exception as exc:
    print("delegation-protocol: cannot parse " + sys.argv[1] + ": " + str(exc), file=sys.stderr)
    sys.exit(1)
if not isinstance(data, dict):
    print("delegation-protocol: " + sys.argv[1] + ": top-level JSON value must be an object", file=sys.stderr)
    sys.exit(1)
value = data.get(sys.argv[2])
if value is None:
    sys.exit(0)
items = value if isinstance(value, list) else [value]
for item in items:
    print(render(item))
' "$file" "$key"
  else
    "$reader" -e '
const fs = require("fs");
function render(item) {
  if (typeof item === "boolean") return item ? "true" : "false";
  if (typeof item === "string") return item;
  return JSON.stringify(item);
}
let data;
try {
  data = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
} catch (exc) {
  process.stderr.write("delegation-protocol: cannot parse " + process.argv[1] + ": " + exc.message + "\n");
  process.exit(1);
}
if (data === null || typeof data !== "object" || Array.isArray(data)) {
  process.stderr.write("delegation-protocol: " + process.argv[1] + ": top-level JSON value must be an object\n");
  process.exit(1);
}
const value = data[process.argv[2]];
if (value === undefined || value === null) process.exit(0);
const items = Array.isArray(value) ? value : [value];
for (const item of items) process.stdout.write(render(item) + "\n");
' "$file" "$key"
  fi
}

# dp_load_config
#
# Load and merge both config files. Takes no arguments. On success sets:
#
#   DP_WORKER        machine worker
#   DP_BINARY        machine binary
#   DP_MODEL         repository model, falling back to machine model
#   DP_HOST          machine host (may be empty)
#   DP_STDIN         machine stdin, normalised to exactly true or false
#   DP_TIMEOUT       machine timeout_seconds, defaulting to 3600 if absent
#   DP_WORKER_RULES  repository worker_rules
#   DP_ARTIFACT_DIR  repository artifact_dir, defaulting to .delegate if absent
#   DP_COMMAND       machine command, as a bash array
#   DP_VERIFY        repository verify, as a bash array (may be empty)
#
# Every failure prints a message to stderr naming the offending file and
# returns 1. A missing required value is never defaulted: an empty model
# would waste ten minutes and look like a configuration that works.
dp_load_config() {
  local cfg_home="${DP_CONFIG_HOME:-}"
  if [[ -z "$cfg_home" ]]; then
    cfg_home="${HOME:-}/.config/delegation-protocol"
  fi
  local machine_file="$cfg_home/config.json"
  local repo_file="./.delegate/config.json"

  if [[ ! -f "$machine_file" ]]; then
    printf 'delegation-protocol: machine config not found: %s\n' "$machine_file" >&2
    printf 'delegation-protocol: run the setup wizard to create it (keys: worker, binary, model, host, command, stdin, timeout_seconds)\n' >&2
    return 1
  fi
  if [[ ! -f "$repo_file" ]]; then
    printf 'delegation-protocol: repository config not found: %s\n' "$repo_file" >&2
    printf 'delegation-protocol: run the setup wizard to create it (keys: model, worker_rules, artifact_dir, verify)\n' >&2
    return 1
  fi

  local out
  local machine_model repo_model line

  # Read every scalar before the two arrays below. The array reads use
  # process substitution, whose exit status is not observable, so a file
  # that does not parse must be caught by an earlier read first.
  out="$(dp_json_get "$machine_file" worker)" || return 1
  # Strip a trailing carriage return from every value. Python's text-mode
  # stdout translates \n to \r\n on Windows, so a value arrives as "x\r" and
  # an array element of "{binary}\r" silently matches no placeholder and is
  # executed as a command. Invisible in terminal output; exits 127.
  out="${out%$'\r'}"
  DP_WORKER="$out"
  out="$(dp_json_get "$machine_file" binary)" || return 1
  out="${out%$'\r'}"
  DP_BINARY="$out"
  out="$(dp_json_get "$machine_file" model)" || return 1
  out="${out%$'\r'}"
  machine_model="$out"
  out="$(dp_json_get "$machine_file" host)" || return 1
  out="${out%$'\r'}"
  DP_HOST="$out"

  out="$(dp_json_get "$machine_file" stdin)" || return 1
  out="${out%$'\r'}"
  if [[ "$out" == "true" ]]; then
    DP_STDIN="true"
  else
    DP_STDIN="false"
  fi

  out="$(dp_json_get "$machine_file" timeout_seconds)" || return 1
  out="${out%$'\r'}"
  if [[ -z "$out" ]]; then
    DP_TIMEOUT="3600"
  else
    DP_TIMEOUT="$out"
  fi

  DP_COMMAND=()
  while IFS= read -r line; do
    line="${line%$'\r'}"
    DP_COMMAND+=("$line")
  done < <(dp_json_get "$machine_file" command)

  out="$(dp_json_get "$repo_file" model)" || return 1
  out="${out%$'\r'}"
  repo_model="$out"
  out="$(dp_json_get "$repo_file" worker_rules)" || return 1
  out="${out%$'\r'}"
  DP_WORKER_RULES="$out"
  out="$(dp_json_get "$repo_file" artifact_dir)" || return 1
  out="${out%$'\r'}"
  if [[ -z "$out" ]]; then
    DP_ARTIFACT_DIR=".delegate"
  else
    DP_ARTIFACT_DIR="$out"
  fi

  DP_VERIFY=()
  while IFS= read -r line; do
    line="${line%$'\r'}"
    DP_VERIFY+=("$line")
  done < <(dp_json_get "$repo_file" verify)

  # Merge: a repository key that is absent or JSON null printed nothing
  # and falls back to the machine value. Only model appears in both.
  if [[ -n "$repo_model" ]]; then
    DP_MODEL="$repo_model"
  else
    DP_MODEL="$machine_model"
  fi

  if [[ -z "$DP_BINARY" ]]; then
    printf 'delegation-protocol: required key "binary" is missing or empty; it must be set in %s\n' "$machine_file" >&2
    return 1
  fi
  if [[ -z "$DP_MODEL" ]]; then
    printf 'delegation-protocol: required key "model" is missing or empty; set it in %s (machine) or %s (repository)\n' "$machine_file" "$repo_file" >&2
    return 1
  fi
  if [[ ${#DP_COMMAND[@]} -eq 0 ]]; then
    printf 'delegation-protocol: required key "command" is missing or empty; it must be set in %s\n' "$machine_file" >&2
    return 1
  fi
  if [[ -z "$DP_WORKER_RULES" ]]; then
    printf 'delegation-protocol: required key "worker_rules" is missing or empty; it must be set in %s\n' "$repo_file" >&2
    return 1
  fi

  # The rules file is resolved relative to the current directory. Checking
  # it here means no caller can launch a worker with silently absent rules.
  if [[ ! -f "$DP_WORKER_RULES" ]]; then
    printf 'delegation-protocol: worker rules file not found: %s\n' "$DP_WORKER_RULES" >&2
    printf 'delegation-protocol: "worker_rules" in %s is resolved relative to the current directory; create the file or fix the key\n' "$repo_file" >&2
    return 1
  fi

  return 0
}
