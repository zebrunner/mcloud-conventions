#!/bin/bash
# The script of the tested-tree action (action.yml, README.md#the-tested-trees): the key of the code of the checkout,
# the lookup of the records of the jobs that passed on it before, and the record of a job that passed now.
#   tested-tree.sh key                   the key: the files of the checkout but the ones of .github/tested-tree-ignore
#                                        (every file with WHOLE_TREE=true), with SALT when it is set
#   tested-tree.sh check <jobs>          tested=true when every job (one a line) passed on the key before, key=<key>
#   tested-tree.sh record <job> [<key>]  the file of the record in RUNNER_TEMP, name=<artifact> path=<file>
# The outputs go to GITHUB_OUTPUT. A record is the artifact tested-tree-<job>-<key> of a run of this repository (not of
# a fork). A scheduled or a manual run (workflow_dispatch) tests everything; an error of the API is a warning and
# tested=false, never a failure of the job.
set -o pipefail

IGNORE=".github/tested-tree-ignore"

# key: the git hash of the list of the files of the index (mode, blob, path) but the ignored ones (the pathspecs of
# IGNORE, one glob a line, # comments; none with WHOLE_TREE=true): the same code is the same key on any branch, OS and
# checkout depth. A SALT (what the job depends on outside of the files, e.g. the version of its workflow) is hashed
# with it: another salt, another key
key() {
  local top line files specs=(':(top)')
  top="$(git rev-parse --show-toplevel)" || return 1
  if [[ "${WHOLE_TREE:-false}" != true && -f "${top}/${IGNORE}" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      line="${line%%#*}"
      line="${line//[[:space:]]/}"
      [[ -z "$line" ]] || specs+=(":(top,exclude,glob)${line}")
    done < "${top}/${IGNORE}"
  fi
  files="$(git -C "$top" ls-files --stage -z -- "${specs[@]}" | git hash-object --stdin)" || return 1
  if [[ -z "${SALT:-}" ]]; then
    echo "$files"
  else
    printf '%s\nsalt: %s\n' "$files" "$SALT" | git hash-object --stdin
  fi
}

# name <job> <key>: the artifact of the record, the job in lower case letters, digits and dashes
name() {
  local job
  job="$(tr '[:upper:]' '[:lower:]' <<< "$1" | sed -E 's/[^a-z0-9]+/-/g; s/^-//; s/-$//')"
  echo "tested-tree-${job}-${2}"
}

output() {
  echo "$1" >> "${GITHUB_OUTPUT:-/dev/null}"
}

summary() {
  echo "$1" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
}

# untested <message>: the job runs
untested() {
  summary "- $1"
  echo "$1"
  output "tested=false"
}

check() {
  local key job run runs=() names=()
  if ! key="$(key)" || [[ -z "$key" ]]; then
    echo "::warning title=tested-tree::the key of the code is not computed: the job runs"
    output "tested=false"
    return 0
  fi
  output "key=${key}"
  summary "### The tested tree"
  if [[ "${GITHUB_EVENT_NAME:-}" == schedule || "${GITHUB_EVENT_NAME:-}" == workflow_dispatch ]]; then
    untested "a ${GITHUB_EVENT_NAME} run tests everything (key ${key})"
    return 0
  fi
  while IFS= read -r job; do
    job="$(sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' <<< "$job")"
    [[ -z "$job" ]] || names+=("$job")
  done <<< "${1:-}"
  if ((${#names[@]} == 0)); then
    echo "::error title=tested-tree::no job to check (the input jobs)"
    return 1
  fi
  if [[ ! "${REPOSITORY_ID:-}" =~ ^[0-9]+$ ]]; then
    echo "::warning title=tested-tree::the id of the repository is unknown: the job runs"
    output "tested=false"
    return 0
  fi
  for job in "${names[@]}"; do
    # the newest record of a run of this repository (not of a fork) that has not expired
    if ! run="$(gh api "repos/${GITHUB_REPOSITORY}/actions/artifacts?name=$(name "$job" "$key")&per_page=100" --jq "
      [.artifacts[] | select((.expired | not) and .workflow_run.head_repository_id == ${REPOSITORY_ID})]
      | first | .workflow_run.id // empty" 2>&1)"; then
      echo "::warning title=tested-tree::the records of ${job} are not read (${run}): the job runs"
      output "tested=false"
      return 0
    fi
    if [[ -z "$run" ]]; then
      untested "${job}: no run passed on this code (key ${key}), the job runs"
      return 0
    fi
    runs+=("$run")
  done
  for i in "${!names[@]}"; do
    summary "- ${names[i]} passed on this code in ${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY}/actions/runs/${runs[i]}"
  done
  summary "- key ${key}: the steps of the tests are skipped"
  echo "::notice title=tested-tree::the code passed in the run ${runs[0]} before (key ${key}): the tests are skipped"
  output "tested=true"
}

record() {
  local job="${1:-}" key="${2:-}" name file
  if [[ -z "$job" || "$job" == *$'\n'* ]]; then
    echo "::error title=tested-tree::a record is of one job: '${job}'"
    return 1
  fi
  if [[ -z "$key" ]] && ! key="$(key)"; then
    echo "::error title=tested-tree::the key of the code is not computed"
    return 1
  fi
  name="$(name "$job" "$key")"
  file="${RUNNER_TEMP:-/tmp}/tested-tree/${name}.txt"
  mkdir -p "$(dirname "$file")"
  printf 'job: %s\nkey: %s\ncommit: %s\nrun: %s\n' "$job" "$key" "${GITHUB_SHA:-}" "${GITHUB_RUN_ID:-}" > "$file"
  output "name=${name}"
  output "path=${file}"
  echo "${job} passed on the key ${key}: ${name}"
}

case "${1:-}" in
key) key ;;
check) check "${2:-}" ;;
record) record "${2:-}" "${3:-}" ;;
*)
  echo "usage: $0 key | check <jobs> | record <job> [<key>]" >&2
  exit 2
  ;;
esac
