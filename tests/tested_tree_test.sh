#!/bin/bash
# Tests of the script of the tested-tree action (.github/actions/tested-tree/tested-tree.sh) with a gh stub on the files
# of ${WORK}/api: the key of the code (the documentation of .github/tested-tree-ignore left out, or the whole tree; the
# salt), the records of the runs of this repository only, a scheduled or manual run and an error of the API test
# everything, the record file.
source "$(dirname "$0")/lib.sh"
cd "$REPO" || exit 1

require_cmd git
require_cmd jq

SCRIPT="${REPO}/.github/actions/tested-tree/tested-tree.sh"

# gh api <path> --jq <filter>: the filter of jq on ${WORK}/api/<path, / ? & = as _>, HTTP 404 without the file
stub gh "(IFS='|'; echo \"gh|\$*\") >> '${WORK}/calls.log'
file='${WORK}/api/'\"\$(tr '/?&=' '____' <<< \"\$2\")\"
[[ -f \"\$file\" ]] || { echo 'HTTP 500: Server Error' >&2; exit 1; }
jq -r \"\$4\" \"\$file\""
mkdir -p "${WORK}/api"

# a repository with code and documentation
CODE="${WORK}/code"
mkdir -p "${CODE}/docs" "${CODE}/tests" "${CODE}/.github"
git -C "$CODE" init --quiet
echo 'echo run' > "${CODE}/run.sh"
echo '# Title' > "${CODE}/README.md"
echo 'guide' > "${CODE}/docs/guide.txt"
echo '# fixture' > "${CODE}/tests/fixture.md"
git -C "$CODE" add --all

# key: the key of the code in the checkout
key() {
  (cd "$CODE" && bash "$SCRIPT" key)
}

section "the key"
first="$(key)"
check "the key is a git hash" "1" "$(grep -cE '^[0-9a-f]{40}$' <<< "$first")"
check "the same code: the same key" "$first" "$(key)"
check "the same key from a directory of the checkout" "$first" "$(cd "${CODE}/docs" && bash "$SCRIPT" key)"
echo '# Title, changed' > "${CODE}/README.md"
git -C "$CODE" add README.md
check "without the ignore file: the documentation is a part of the key" "1" "$([[ "$(key)" != "$first" ]] && echo 1)"

printf '# the documentation\n**/*.md\ndocs/**\n\n' > "${CODE}/.github/tested-tree-ignore"
git -C "$CODE" add --all
docs="$(key)"
echo '# Title, changed again' > "${CODE}/README.md"
echo '# fixture, changed' > "${CODE}/tests/fixture.md"
echo 'guide, changed' > "${CODE}/docs/guide.txt"
git -C "$CODE" add --all
check "a change of the ignored documentation only: the same key" "$docs" "$(key)"
echo 'echo run, changed' > "${CODE}/run.sh"
git -C "$CODE" add run.sh
code="$(key)"
check "a change of the code: another key" "1" "$([[ "$code" != "$docs" ]] && echo 1)"
echo 'echo run' > "${CODE}/run.sh"
git -C "$CODE" add run.sh
check "the code back: the key back" "$docs" "$(key)"
echo 'changed, not added' > "${CODE}/run.sh"
check "a change of the working tree only (e.g. by the tests): the same key" "$docs" "$(key)"
git -C "$CODE" checkout --quiet -- run.sh
echo '**/*.md' > "${CODE}/.github/tested-tree-ignore"
git -C "$CODE" add --all
check "a change of the ignore file: another key" "1" "$([[ "$(key)" != "$docs" ]] && echo 1)"
KEY="$(key)"

section "the whole tree and the salt"
check "WHOLE_TREE=false: the default key" "$KEY" "$(cd "$CODE" && WHOLE_TREE=false bash "$SCRIPT" key)"
whole="$(cd "$CODE" && WHOLE_TREE=true bash "$SCRIPT" key)"
check "WHOLE_TREE=true: another key" "1" "$([[ "$whole" =~ ^[0-9a-f]{40}$ && "$whole" != "$KEY" ]] && echo 1)"
echo '# Title, changed for the whole tree' > "${CODE}/README.md"
git -C "$CODE" add README.md
check "WHOLE_TREE=true: a change of the ignored documentation is another key" "1" \
  "$([[ "$(cd "$CODE" && WHOLE_TREE=true bash "$SCRIPT" key)" != "$whole" ]] && echo 1)"
check "WHOLE_TREE=true: the ignored documentation stays out of the default key" "$KEY" "$(key)"
check "an empty salt: the default key" "$KEY" "$(cd "$CODE" && SALT="" bash "$SCRIPT" key)"
salted="$(cd "$CODE" && SALT="lint.yml 1" bash "$SCRIPT" key)"
check "a salt: another key" "1" "$([[ "$salted" =~ ^[0-9a-f]{40}$ && "$salted" != "$KEY" ]] && echo 1)"
check "the same salt: the same key" "$salted" "$(cd "$CODE" && SALT="lint.yml 1" bash "$SCRIPT" key)"
check "another salt: another key" "1" \
  "$([[ "$(cd "$CODE" && SALT="lint.yml 2" bash "$SCRIPT" key)" != "$salted" ]] && echo 1)"
: > "${WORK}/output"
(cd "$CODE" && GITHUB_OUTPUT="${WORK}/output" RUNNER_TEMP="$WORK" WHOLE_TREE=true SALT="lint.yml 1" \
  bash "$SCRIPT" record lint > /dev/null 2>&1)
check "a record without a key: the key of the whole tree and the salt" \
  "name=tested-tree-lint-$(cd "$CODE" && WHOLE_TREE=true SALT="lint.yml 1" bash "$SCRIPT" key)" \
  "$(grep '^name=' "${WORK}/output")"

section "the names"
: > "${WORK}/output"
out="$(cd "$CODE" && GITHUB_OUTPUT="${WORK}/output" RUNNER_TEMP="$WORK" bash "$SCRIPT" record "tests (ubuntu-latest)" k1 2>&1)"
check "a record: the step succeeds" "0" "$?"
check "the job in the name: lower case letters, digits and dashes" \
  "name=tested-tree-tests-ubuntu-latest-k1" "$(grep '^name=' "${WORK}/output")"
check "the file of the record" "path=${WORK}/tested-tree/tested-tree-tests-ubuntu-latest-k1.txt" \
  "$(grep '^path=' "${WORK}/output")"
check_contains "the record names the job and the key" "job: tests (ubuntu-latest)
key: k1" "$(cat "${WORK}/tested-tree/tested-tree-tests-ubuntu-latest-k1.txt")"
: > "${WORK}/output"
(cd "$CODE" && GITHUB_OUTPUT="${WORK}/output" RUNNER_TEMP="$WORK" bash "$SCRIPT" record docker > /dev/null 2>&1)
check "a record without a key: the key of the code" "name=tested-tree-docker-${KEY}" "$(grep '^name=' "${WORK}/output")"
out="$(cd "$CODE" && GITHUB_OUTPUT="${WORK}/output" RUNNER_TEMP="$WORK" bash "$SCRIPT" record "$(printf 'a\nb')" 2>&1)"
check "a record of two jobs fails" "1" "$?"
check_contains "a record of two jobs: the error" "::error title=tested-tree::a record is of one job" "$out"

# artifacts <job> <json items>: the records of the job for the key of the code
artifacts() {
  echo "{\"artifacts\": [$2]}" \
    > "${WORK}/api/repos_zebrunner_x_actions_artifacts_name_tested-tree-${1}-${KEY}_per_page_100"
}
# item <run> <head repository id> [<expired>]
item() {
  echo "{\"expired\": ${3:-false}, \"workflow_run\": {\"id\": $1, \"head_repository_id\": $2}}"
}

# run <jobs>: the check of the code, its output and status; ${WORK}/output and ${WORK}/summary
run() {
  reset_calls
  : > "${WORK}/output"
  : > "${WORK}/summary"
  (cd "$CODE" && env PATH="${WORK}/bin:${PATH}" GITHUB_REPOSITORY=zebrunner/x REPOSITORY_ID="${REPOSITORY_ID-7}" \
    GITHUB_EVENT_NAME="${EVENT:-push}" GITHUB_OUTPUT="${WORK}/output" GITHUB_STEP_SUMMARY="${WORK}/summary" \
    bash "$SCRIPT" check "$1" 2>&1)
}

section "the check"
artifacts tests "$(item 41 7)"
out="$(run tests)"
check "tested: the step succeeds" "0" "$?"
check "tested: the outputs" "key=${KEY}
tested=true" "$(cat "${WORK}/output")"
check_contains "tested: the notice names the run" "::notice title=tested-tree::the code passed in the run 41 before" "$out"
check_contains "tested: the job summary links the run" "tests passed on this code in https://github.com/zebrunner/x/actions/runs/41" \
  "$(cat "${WORK}/summary")"
check "tested: the API is asked for the record" \
  "api|repos/zebrunner/x/actions/artifacts?name=tested-tree-tests-${KEY}&per_page=100" "$(calls gh | cut -d '|' -f 1-2)"

artifacts tests "$(item 42 99)"
out="$(run tests)"
check "a record of a run of a fork only: not tested" "tested=false" "$(grep '^tested=' "${WORK}/output")"
artifacts tests "$(item 42 99), $(item 43 7)"
out="$(run tests)"
check "a record of this repository after one of a fork: tested" "tested=true" "$(grep '^tested=' "${WORK}/output")"
check_contains "the run of this repository is named" "in the run 43 before" "$out"
artifacts tests "$(item 44 7 true)"
out="$(run tests)"
check "an expired record: not tested" "tested=false" "$(grep '^tested=' "${WORK}/output")"
artifacts tests ""
out="$(run tests)"
check "no record: the step succeeds" "0" "$?"
check "no record: not tested" "tested=false" "$(grep '^tested=' "${WORK}/output")"
check_contains "no record: the job runs" "tests: no run passed on this code (key ${KEY}), the job runs" "$out"

artifacts tests "$(item 41 7)"
artifacts docker-image "$(item 45 7)"
out="$(run "$(printf 'tests\n  docker (image)\n\n')")"
check "every job of the list passed: tested" "tested=true" "$(grep '^tested=' "${WORK}/output")"
check "every job of the list is asked for" "2" "$(calls gh | wc -l | tr -d ' ')"
rm "${WORK}/api/repos_zebrunner_x_actions_artifacts_name_tested-tree-docker-image-${KEY}_per_page_100"
out="$(run "$(printf 'tests\ndocker (image)')")"
check "a job of the list without a record: the step succeeds" "0" "$?"
check "a job of the list without a record: not tested" "tested=false" "$(grep '^tested=' "${WORK}/output")"
check_contains "a job of the list without a record: the warning of the API" \
  "::warning title=tested-tree::the records of docker (image) are not read" "$out"

out="$(EVENT=schedule run tests)"
check "a scheduled run: not tested" "tested=false" "$(grep '^tested=' "${WORK}/output")"
check "a scheduled run: the API is not asked" "" "$(calls gh)"
check_contains "a scheduled run: the reason" "a schedule run tests everything" "$out"
out="$(EVENT=workflow_dispatch run tests)"
check "a manual run: not tested" "tested=false" "$(grep '^tested=' "${WORK}/output")"
out="$(REPOSITORY_ID="" run tests)"
check "no id of the repository: the step succeeds" "0" "$?"
check "no id of the repository: not tested" "tested=false" "$(grep '^tested=' "${WORK}/output")"
out="$(run " ")"
check "no job: the step fails" "1" "$?"
check_contains "no job: the error" "::error title=tested-tree::no job to check" "$out"

out="$(cd "$WORK" && env -u GIT_DIR GITHUB_OUTPUT="${WORK}/output" bash "$SCRIPT" check tests 2>&1)"
check "outside of a checkout: the step succeeds" "0" "$?"
check_contains "outside of a checkout: the warning" "::warning title=tested-tree::the key of the code is not computed" "$out"

finish
