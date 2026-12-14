#!/bin/bash
# Tests of the script of .github/workflows/macos-gate.yml with a gh stub on the files of ${WORK}/api: only the latest
# status `tests (macos-local)` of the attester naming the tree of the commit counts, of the commit or of the second parent
# of a merge with the same tree; an error of the API is a warning and `attested=false`, never a failure of the job.
source "$(dirname "$0")/lib.sh"
cd "$REPO" || exit 1

python3 -c 'import yaml' 2> /dev/null || skip "requires python3 with PyYAML (tests/requirements-lint.txt)"
require_cmd jq

python3 - "$WORK" << 'EOF_PY'
import sys
import yaml

with open(".github/workflows/macos-gate.yml") as file:
    steps = yaml.safe_load(file)["jobs"]["macos-gate"]["steps"]
with open(f"{sys.argv[1]}/gate.sh", "w") as out:
    out.write(next(step["run"] for step in steps if step.get("id") == "gate"))
EOF_PY

# gh api <path> --jq <filter>: the filter of jq on ${WORK}/api/<path, / and ? as _>, HTTP 404 without the file
stub gh "(IFS='|'; echo \"gh|\$*\") >> '${WORK}/calls.log'
file='${WORK}/api/'\"\$(tr '/?' '__' <<< \"\$2\")\"
[[ -f \"\$file\" ]] || { echo 'HTTP 404: Not Found' >&2; exit 1; }
jq -r \"\$4\" \"\$file\""
mkdir -p "${WORK}/api"

# commit <sha> <tree> [<second parent>]: the commit of the API
commit() {
  local parents='[{"sha": "p1"}]'
  [[ -z "${3:-}" ]] || parents="[{\"sha\": \"p1\"}, {\"sha\": \"$3\"}]"
  echo "{\"sha\": \"$1\", \"commit\": {\"tree\": {\"sha\": \"$2\"}}, \"parents\": ${parents}}" \
    > "${WORK}/api/repos_zebrunner_x_commits_$1"
}

# statuses <sha> <json...>: the statuses of the commit, the newest first, each one `<login>|<context>|<state>|<desc>`
statuses() {
  local sha="$1" items="" login context state description
  shift
  for item in "$@"; do
    IFS='|' read -r login context state description <<< "$item"
    items="${items:+${items}, }{\"context\": \"${context}\", \"state\": \"${state}\", \"description\": \"${description}\", \"creator\": {\"login\": \"${login}\"}}"
  done
  echo "[${items}]" > "${WORK}/api/repos_zebrunner_x_commits_${sha}_statuses_per_page=100"
}

OK="tree t1, macOS 15.5, bash 3.2.57, 10 tests (0 skipped)"

# run <sha>: the script with the stub for the commit, its output and status; ${WORK}/output and ${WORK}/summary
run() {
  reset_calls
  : > "${WORK}/output"
  : > "${WORK}/summary"
  env PATH="${WORK}/bin:${PATH}" GITHUB_REPOSITORY=zebrunner/x SHA="$1" CONTEXT="tests (macos-local)" \
    ATTESTERS="${ATTESTERS-maintainer}" GITHUB_OUTPUT="${WORK}/output" GITHUB_STEP_SUMMARY="${WORK}/summary" \
    bash -e -o pipefail "${WORK}/gate.sh" 2>&1
}

section "the commit"
commit c1 t1
statuses c1 "maintainer|tests (macos-local)|success|${OK}"
out="$(run c1)"
check "attested: the step succeeds" "0" "$?"
check "attested: the output" "attested=true" "$(cat "${WORK}/output")"
check_contains "attested: the notice" "::notice title=macos-gate::attested on c1" "$out"
check_contains "attested: the job summary" "attested on c1 (make attest-macos)" "$(cat "${WORK}/summary")"
check_contains "attested: the login is masked" "::add-mask::maintainer" "$out"
check_not_contains "attested: no login of an attester in the job summary" "maintainer" "$(cat "${WORK}/summary")"
statuses c1 "maintainer|tests (macos-local)|failure|${OK}" "maintainer|tests (macos-local)|success|${OK}"
out="$(run c1)"
check "a newer failure of the attester: not attested" "attested=false" "$(cat "${WORK}/output")"
statuses c1 "someone|tests (macos-local)|success|${OK}"
out="$(run c1)"
check "a status of another login: not attested" "attested=false" "$(cat "${WORK}/output")"
statuses c1 "someone|tests (macos-local)|failure|x" "maintainer|tests (macos-local)|success|${OK}"
out="$(run c1)"
check "a newer status of another login: attested" "attested=true" "$(cat "${WORK}/output")"
statuses c1 "maintainer|tests (macos-latest)|success|${OK}"
out="$(run c1)"
check "another context: not attested" "attested=false" "$(cat "${WORK}/output")"
statuses c1 "maintainer|tests (macos-local)|success|tree t2, macOS 15.5, bash 3.2.57, 10 tests (0 skipped)"
out="$(run c1)"
check "another tree: not attested" "attested=false" "$(cat "${WORK}/output")"
statuses c1 "maintainer|tests (macos-local)|success|tree t1x, macOS 15.5"
out="$(run c1)"
check "a tree that starts with the tree: not attested" "attested=false" "$(cat "${WORK}/output")"
statuses c1
out="$(run c1)"
check "no status: the step succeeds" "0" "$?"
check "no status: not attested" "attested=false" "$(cat "${WORK}/output")"
check_contains "no status: the job summary" "no 'tests (macos-local)' of an attester on c1: the macOS runner runs the tests" \
  "$(cat "${WORK}/summary")"

section "the attesters"
statuses c1 "someone|tests (macos-local)|failure|x" "other|tests (macos-local)|success|${OK}"
out="$(ATTESTERS="maintainer, other" run c1)"
check "a status of the second attester of a list: attested" "attested=true" "$(cat "${WORK}/output")"
out="$(ATTESTERS="$(printf 'maintainer\nother')" run c1)"
check "a list of lines: attested" "attested=true" "$(cat "${WORK}/output")"
out="$(ATTESTERS='' run c1)"
check "no attester: the step succeeds" "0" "$?"
check "no attester: not attested" "attested=false" "$(cat "${WORK}/output")"
check "no attester: no call of the API" "" "$(calls gh)"
out="$(ATTESTERS='x") or true or ("y' run c1)"
check "not a login: not attested" "attested=false" "$(cat "${WORK}/output")"
check_contains "not a login: the warning" "::warning title=macos-gate::an attester of the secret is not a GitHub login" "$out"

section "a merge"
commit m1 t1 h1
commit h1 t1
statuses m1
statuses h1 "maintainer|tests (macos-local)|success|${OK}"
out="$(run m1)"
check "the second parent of the same tree attested: attested" "attested=true" "$(cat "${WORK}/output")"
check_contains "the second parent: the notice" "attested on h1" "$out"
commit h1 t2
statuses h1 "maintainer|tests (macos-local)|success|tree t2, macOS 15.5"
out="$(run m1)"
check "the second parent of another tree: not attested" "attested=false" "$(cat "${WORK}/output")"
check_not_contains "the second parent of another tree: its statuses are not read" "h1/statuses" "$(calls gh)"
statuses m1 "maintainer|tests (macos-local)|success|${OK}"
out="$(run m1)"
check "the merge itself attested: attested" "attested=true" "$(cat "${WORK}/output")"
rm "${WORK}/api/repos_zebrunner_x_commits_h1"
statuses m1
out="$(run m1)"
check "the second parent is not read: the step succeeds" "0" "$?"
check "the second parent is not read: not attested" "attested=false" "$(cat "${WORK}/output")"

section "the errors of the API"
out="$(run c404)"
check "the commit is not read: the step succeeds" "0" "$?"
check "the commit is not read: not attested" "attested=false" "$(cat "${WORK}/output")"
check_contains "the commit is not read: the warning" "::warning title=macos-gate::the commit c404 is not read (HTTP 404: Not Found)" "$out"
commit c2 t1
out="$(run c2)"
check "the statuses are not read: the step succeeds" "0" "$?"
check "the statuses are not read: not attested" "attested=false" "$(cat "${WORK}/output")"
check_contains "the statuses are not read: the warning" "::warning title=macos-gate::the statuses of c2 are not read" "$out"

finish
