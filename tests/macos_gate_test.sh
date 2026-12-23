#!/bin/bash
# Tests of the scripts of .github/workflows/macos-gate.yml with a gh stub on the files of ${WORK}/api: only the latest
# status `tests (macos-local)` of the attester naming the tree of the commit counts, of the commit or of the second parent
# of a merge with the same tree; an error of the API is a warning and `attested=false`, never a failure of the job. A
# merge group: the commits with its files of the macOS tests (.github/macos-paths) and their attestation or record.
source "$(dirname "$0")/lib.sh"
cd "$REPO" || exit 1

python3 -c 'import yaml' 2> /dev/null || skip "requires python3 with PyYAML (tests/requirements-lint.txt)"
require_cmd jq

python3 - "$WORK" << 'EOF_PY'
import sys
import yaml

with open(".github/workflows/macos-gate.yml") as file:
    steps = yaml.safe_load(file)["jobs"]["macos-gate"]["steps"]
for name in ("gate", "candidates"):
    with open(f"{sys.argv[1]}/{name}.sh", "w") as out:
        out.write(next(step["run"] for step in steps if step.get("id") == name))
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
    ATTESTERS="${ATTESTERS-maintainer}" CANDIDATES="${CANDIDATES:-}" RECORDED="${RECORDED:-}" \
    GITHUB_OUTPUT="${WORK}/output" GITHUB_STEP_SUMMARY="${WORK}/summary" bash -e -o pipefail "${WORK}/gate.sh" 2>&1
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

section "a merge group: the record of a commit with its files of the macOS tests"
commit g1 t3
statuses g1
out="$(RECORDED=" h1 " run g1)"
check "a record: the step succeeds" "0" "$?"
check "a record: attested" "attested=true" "$(cat "${WORK}/output")"
check_contains "a record: the notice" "::notice title=macos-gate::the macOS tests passed on h1 (its record)" "$out"
check "a record: no call of the API" "" "$(calls gh)"
out="$(RECORDED="h1" ATTESTERS='' run g1)"
check "a record without an attester: attested" "attested=true" "$(cat "${WORK}/output")"
out="$(RECORDED="  " run g1)"
check "no record: not attested" "attested=false" "$(cat "${WORK}/output")"

section "a merge group: the attestation of a commit with its files of the macOS tests"
statuses b1
statuses h2 "maintainer|tests (macos-local)|success|tree t2, macOS 15.5"
out="$(CANDIDATES="$(printf 'b1 t1\nh2 t2\n')" run g1)"
check "the attestation of its own tree: attested" "attested=true" "$(cat "${WORK}/output")"
check_contains "the attestation of its own tree: the notice" \
  "attested on h2 (make attest-macos), the merge group changes none of the files of the macOS tests" "$out"
statuses h2 "maintainer|tests (macos-local)|success|tree t3, macOS 15.5"
out="$(CANDIDATES="h2 t2" run g1)"
check "the attestation of another tree: not attested" "attested=false" "$(cat "${WORK}/output")"
check_contains "not attested: the commits in the job summary" "on g1 h2: the macOS runner runs the tests" \
  "$(cat "${WORK}/summary")"
commit g2 t3 h3
commit h3 t4
statuses g2
statuses h3 "maintainer|tests (macos-local)|success|tree t4, macOS 15.5"
out="$(run g2)"
check "the second parent of another tree, not a candidate: not attested" "attested=false" "$(cat "${WORK}/output")"
out="$(CANDIDATES="h3 t4" run g2)"
check "the second parent of another tree, a candidate: attested" "attested=true" "$(cat "${WORK}/output")"

section "a merge group: the commits with its files of the macOS tests"
require_cmd git
GROUP="${WORK}/group"
# commit_all <message>: a commit of all the files of the group repository, its sha
commit_all() {
  git -C "$GROUP" add --all
  git -C "$GROUP" -c user.name=test -c user.email=test@example.com commit --quiet -m "$1"
  git -C "$GROUP" rev-parse HEAD
}
mkdir -p "${GROUP}/.github" "${GROUP}/tests"
git -C "$GROUP" init --quiet
printf '# the files of the macOS tests\nzebrunner\\.sh\n  tests/[[:lower:]]  # the tests\n\n' > "${GROUP}/.github/macos-paths"
echo 'zebrunner 1' > "${GROUP}/zebrunner.sh"
echo 'test 1' > "${GROUP}/tests/a_test.sh"
echo 'readme 1' > "${GROUP}/README.md"
base="$(commit_all base)"
git -C "$GROUP" checkout --quiet -b pr
echo 'zebrunner 2' > "${GROUP}/zebrunner.sh"
head="$(commit_all "the pull request")"
git -C "$GROUP" checkout --quiet -b develop "$base"
echo 'readme 2' > "${GROUP}/README.md"
develop="$(commit_all "develop")"
first_develop="$develop"
git -C "$GROUP" -c user.name=test -c user.email=test@example.com merge --quiet --no-ff -m group pr
group="$(git -C "$GROUP" rev-parse HEAD)"
echo "{\"head\": {\"sha\": \"${head}\"}}" > "${WORK}/api/repos_zebrunner_x_pulls_7"

# candidates <sha> [<pull request>]: the script in the group repository, its output; ${WORK}/output
candidates() {
  reset_calls
  : > "${WORK}/output"
  (cd "$GROUP" && env PATH="${WORK}/bin:${PATH}" GITHUB_REPOSITORY=zebrunner/x SHA="$1" PATHS=.github/macos-paths \
    HEAD_REF="refs/heads/gh-readonly-queue/develop/pr-${2:-7}-${develop}" GITHUB_OUTPUT="${WORK}/output" \
    bash -e -o pipefail "${WORK}/candidates.sh" 2>&1)
}
# output <name>: a value of ${WORK}/output, the lines of a multiline one
output() {
  sed -n "/^$1<<EOF_CANDIDATES\$/,/^EOF_CANDIDATES\$/p; s/^$1=//p" "${WORK}/output" | grep -v EOF_CANDIDATES
}

out="$(candidates "$group")"
check "a merge: the step succeeds" "0" "$?"
check "a merge: the head of the pull request, develop changes no file of the macOS tests" "$head" "$(output first)"
check "a merge: one commit" "" "$(output second)"
check "a merge: the commit and its tree" "${head} $(git -C "$GROUP" rev-parse "${head}^{tree}")" "$(output candidates)"
check_contains "a merge: the base changes a file of the macOS tests" \
  "${develop}: the merge group changes files of the macOS tests" "$out"
check "a merge: the pull request is read" "api|repos/zebrunner/x/pulls/7|--jq|.head.sha" "$(calls gh)"

git -C "$GROUP" checkout --quiet develop
echo 'test 2' > "${GROUP}/tests/a_test.sh"
develop="$(commit_all "develop changes a test")"
git -C "$GROUP" -c user.name=test -c user.email=test@example.com merge --quiet --no-ff -m group pr
out="$(candidates "$(git -C "$GROUP" rev-parse HEAD)")"
check "develop changes a file of the macOS tests: no commit" "" "$(output first)"

git -C "$GROUP" checkout --quiet -b docs "$develop"
echo 'readme 3' > "${GROUP}/README.md"
docs="$(commit_all "the documentation")"
git -C "$GROUP" checkout --quiet develop
git -C "$GROUP" -c user.name=test -c user.email=test@example.com merge --quiet --no-ff -m group docs
echo "{\"head\": {\"sha\": \"${docs}\"}}" > "${WORK}/api/repos_zebrunner_x_pulls_8"
out="$(candidates "$(git -C "$GROUP" rev-parse HEAD)" 8)"
check "a pull request without a file of the macOS tests: the base" "$develop" "$(output first)"
check "a pull request without a file of the macOS tests: its head" "$docs" "$(output second)"

# another merge method: the commit of the group has one parent, the head of the pull request is read
git -C "$GROUP" checkout --quiet -b squash "$first_develop"
echo 'zebrunner 2' > "${GROUP}/zebrunner.sh"
squash="$(commit_all "a squash")"
out="$(candidates "$squash")"
check "a squash: the head of the pull request" "$head" "$(output first)"
check "a squash: the base changes a file of the macOS tests" "" "$(output second)"
out="$(candidates "$squash" 9)"
check "the pull request is not read: the step succeeds" "0" "$?"
check_contains "the pull request is not read: the warning" \
  "::warning title=macos-gate::the pull request 9 is not read (HTTP 404: Not Found): its head is not checked" "$out"
check "the pull request is not read: the parents only" "" "$(output first)"
echo '{"head": {"sha": "0123456789012345678901234567890123456789"}}' > "${WORK}/api/repos_zebrunner_x_pulls_9"
out="$(candidates "$squash" 9)"
check "a commit is not fetched: the step succeeds" "0" "$?"
check_contains "a commit is not fetched: the warning" \
  "::warning title=macos-gate::the commit 0123456789012345678901234567890123456789 is not fetched" "$out"

echo '(' > "${GROUP}/.github/macos-paths"
out="$(candidates "$group")"
check "an invalid regular expression: the step succeeds" "0" "$?"
check_contains "an invalid regular expression: the warning" "::warning title=macos-gate::.github/macos-paths has no valid" "$out"
check "an invalid regular expression: no commit" "" "$(output first)"
rm "${GROUP}/.github/macos-paths"
out="$(candidates "$group")"
check "no .github/macos-paths: the step succeeds" "0" "$?"
check "no .github/macos-paths: no commit" "" "$(output first)"
check "no .github/macos-paths: no call of the API" "" "$(calls gh)"

finish
