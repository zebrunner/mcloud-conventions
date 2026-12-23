#!/bin/bash
# Tests of shared/tests/attest-macos.sh (make attest-macos) with stubs of uname, sw_vers, make, python and gh: a checkout
# with a local change or a commit that is not pushed is refused, the failed tests set no status, the passed ones set the
# status `tests (macos-local)` of the commit with its tree, the versions and the number of the tests, and no log; a
# tree attested before is not tested again; PR and REF are tested in a worktree; the runs of CI waiting for the macOS
# runner run their job macos-gate again.
source "$(dirname "$0")/lib.sh"
cd "$REPO" || exit 1

require_cmd git
SCRIPT="${REPO}/shared/tests/attest-macos.sh"

stub uname "echo \"\${UNAME:-Darwin}\""
stub sw_vers 'echo 15.5'
# make: lint and test fail with FAIL=<target>; test writes two cases and a skipped one into JUNIT_DIR; the directory
# where it runs into make.dir
stub make "(IFS='|'; echo \"make|\$*|\${JUNIT_DIR:+junit}\") >> '${WORK}/calls.log'
pwd -P > '${WORK}/make.dir'
[[ \"\$FAIL\" != \"\$1\" ]] || exit 2
[[ \"\$1\" != test || -z \"\$JUNIT_DIR\" || -n \"\$NO_JUNIT\" ]] || printf '%s\n' '<testsuite>' '<testcase name=\"a\"/>' \
  '<testcase name=\"b\"><skipped message=\"x\"/></testcase>' '</testsuite>' > \"\$JUNIT_DIR/x.xml\"
[[ -z \"\$TOUCH\" ]] || touch \"\$TOUCH\""
# the newest python of PATH: makes the venv directory
stub python3.99 "(IFS='|'; echo \"python|\$*\") >> '${WORK}/calls.log'
mkdir -p \"\$3\""
# gh: api user is the login maintainer; a POST fails with GH=fail; another call prints the answer of its endpoint
# (gh_answer), a cancel completes the run; the single quotes keep the variables for the stub
# shellcheck disable=SC2016
stub gh "(IFS='|'; echo \"gh|\$*\") >> '${WORK}/calls.log'
answers='${WORK}/gh'"'
endpoint=""
post=""
for arg in "$@"; do
  case "$arg" in
    user | repos/*) [[ -n "$endpoint" ]] || endpoint="$arg" ;;
    POST) post=true ;;
  esac
done
[[ -z "$post" || "$GH" != fail ]] || { echo "HTTP 403" >&2; exit 1; }
[[ "$endpoint" != user ]] || { echo maintainer; exit 0; }
file="${answers}/$(tr "/?&=" "____" <<< "$endpoint")"
[[ ! -f "$file" ]] || cat "$file"
[[ "$endpoint" != */cancel ]] || echo completed > "${file%_cancel}"'
mkdir -p "${WORK}/gh"

# gh_answer <endpoint> <answer>: what gh api prints for the endpoint (the result of its --jq)
gh_answer() {
  printf '%s\n' "$2" > "${WORK}/gh/$(tr '/?&=' '____' <<< "$1")"
}

# the origin on github.com is the bare repository ${WORK}/origin.git (insteadOf)
git init --quiet --bare "${WORK}/origin.git"
git init --quiet "${WORK}/project"
cd "${WORK}/project" || exit 1
git config user.email test@example.com
git config user.name test
git config "url.${WORK}/origin.git.insteadOf" https://github.com/zebrunner/x.git
git remote add origin https://github.com/zebrunner/x.git
echo .venv > .gitignore
echo a > a
git add a .gitignore && git commit --quiet -m a && git push --quiet origin HEAD:refs/heads/develop 2> /dev/null
SHA="$(git rev-parse HEAD)"
TREE="$(git rev-parse 'HEAD^{tree}')"
STATUSES="repos/zebrunner/x/statuses"

# run <env...>: the script in ${WORK}/project with the stubs, its output and status; a new cache and no runs of CI
run() {
  reset_calls
  rm -rf "${WORK}/cache" .venv
  env -u JUNIT_DIR -u PR -u REF -u ATTEST_RETEST -u ATTEST_RERUN PATH="${WORK}/bin:${PATH}" UNAME= FAIL= NO_JUNIT= \
    TOUCH= GH= ATTEST_CACHE_DIR="${WORK}/cache" ATTEST_POLL_SECONDS=0 "$@" bash "$SCRIPT" 2>&1
}

# attested_on <sha>: the description of the status of the commit by maintainer for the tree TREE
attested_on() {
  gh_answer "repos/zebrunner/x/commits/$1/statuses?per_page=100" "tree ${TREE}, macOS 15.0, bash 3.2.57, 9 tests (0 skipped)"
}

section "the passed tests"
out="$(run)"
check "the script succeeds" "0" "$?"
check "make lint, then make test with JUNIT_DIR" "lint|
test|junit" "$(calls make)"
check "make in the checkout" "$(pwd -P)" "$(cat "${WORK}/make.dir")"
check "the venv of the newest python" "-m|venv|.venv" "$(calls python)"
check_contains "the status of the commit with the tree, the versions and the tests" \
  "api|--method|POST|${STATUSES}/${SHA}|-f|state=success|-f|context=tests (macos-local)|-f|description=tree ${TREE}, macOS 15.5, bash " \
  "$(calls gh)"
check_contains "the number of the tests and the skipped ones" ", 2 tests (1 skipped)" "$(calls gh)"
check_not_contains "no log and no URL in the status" "target_url" "$(calls gh)"
check_contains "the result" "'tests (macos-local)' = success by maintainer" "$out"
check "the cache: the commit of the tree" "$SHA" "$(cat "${WORK}/cache/zebrunner/x/${TREE}")"
mkdir -p .venv
reset_calls
env -u JUNIT_DIR PATH="${WORK}/bin:${PATH}" ATTEST_CACHE_DIR="${WORK}/cache" ATTEST_RETEST=true bash "$SCRIPT" > /dev/null 2>&1
check "a venv of the checkout is kept" "" "$(calls python)"

section "refused"
out="$(run UNAME=Linux)"
check "not macOS: the script fails" "1" "$?"
check_contains "not macOS: the error" "the macOS tests run on macOS, this is Linux" "$out"
check "not macOS: no make, no status" "" "$(calls make)$(calls gh)"
echo b > b
out="$(run)"
check "an untracked file: the script fails" "1" "$?"
check_contains "an untracked file: the error" "the checkout has local changes" "$out"
rm b
echo c >> a
out="$(run)"
check "a change: the script fails" "1" "$?"
git checkout --quiet a
git commit --quiet --allow-empty -m local
out="$(run)"
check "a commit that is not pushed: the script fails" "1" "$?"
check_contains "a commit that is not pushed: the error" "is not on a branch of origin: push it first" "$out"
check "a commit that is not pushed: no make, no status" "" "$(calls make)$(calls python)$(calls gh | grep POST)"
git push --quiet origin HEAD:refs/heads/feature 2> /dev/null
out="$(run)"
check "pushed to another branch: the script succeeds" "0" "$?"
git remote set-url origin https://gitlab.com/zebrunner/x.git
out="$(run)"
check "not a repository of github.com: the script fails" "1" "$?"
check_contains "not a repository of github.com: the error" "origin is not a repository of github.com" "$out"
git remote set-url origin git@github.com:zebrunner/x.git
git config "url.${WORK}/origin.git.insteadOf" git@github.com:zebrunner/x.git
out="$(run)"
check "the ssh remote: the script succeeds" "0" "$?"
check_contains "the ssh remote: the repository" "${STATUSES}/" "$(calls gh)"
out="$(run PR=1 REF=develop)"
check "PR and REF: the script fails" "1" "$?"
check_contains "PR and REF: the error" "PR and REF are both set" "$out"
out="$(run PR=x)"
check "PR not a number: the script fails" "1" "$?"
out="$(run REF=nothing)"
check "REF not a commit: the script fails" "1" "$?"
check_contains "REF not a commit: the error" "REF=nothing is not a commit" "$out"

section "no status"
out="$(run FAIL=lint)"
check "make lint fails: the script fails" "1" "$?"
check "make lint fails: no make test" "lint|" "$(calls make)"
check "make lint fails: no status" "" "$(calls gh | grep POST)"
out="$(run FAIL=test)"
check "make test fails: the script fails" "1" "$?"
check_contains "make test fails: the error" "make test failed: nothing is attested" "$out"
check "make test fails: no status" "" "$(calls gh | grep POST)"
check "make test fails: no cache" "" "$(ls "${WORK}/cache" 2> /dev/null)"
out="$(run NO_JUNIT=true)"
check "no JUnit XML: the script fails" "1" "$?"
check "no JUnit XML: no status" "" "$(calls gh | grep POST)"
out="$(run TOUCH="${WORK}/project/new")"
check "the tests change the checkout: the script fails" "1" "$?"
check_contains "the tests change the checkout: the error" "the tests changed the checkout" "$out"
check "the tests change the checkout: no status" "" "$(calls gh | grep POST)"
rm -f "${WORK}/project/new"
out="$(run GH=fail)"
check "the status is not set: the script fails" "1" "$?"
check_contains "the status is not set: the error" "the commit status was not set" "$out"

section "a tree attested before"
git checkout --quiet --detach "$SHA"
attested_on "$SHA"
out="$(run)"
check "the commit attested: the script succeeds" "0" "$?"
check_contains "the commit attested: says so" "is attested already" "$out"
check "the commit attested: no tests, no new status" "" "$(calls make)$(calls gh | grep POST)"
git commit --quiet --allow-empty -m merge && git push --quiet origin HEAD:refs/heads/merged 2> /dev/null
merge="$(git rev-parse HEAD)"
out="$(run)"
check "a parent of the tree attested: the script succeeds" "0" "$?"
check "a parent of the tree attested: no tests" "" "$(calls make)"
check_contains "a parent of the tree attested: its status on the commit" \
  "api|--method|POST|${STATUSES}/${merge}|-f|state=success|-f|context=tests (macos-local)|-f|description=tree ${TREE}, macOS 15.0, bash 3.2.57, 9 tests (0 skipped)" \
  "$(calls gh)"
check_contains "a parent of the tree attested: says so" "is attested on ${SHA:0:7}: no tests" "$out"
out="$(run ATTEST_RETEST=true)"
check "ATTEST_RETEST: the tests run" "lint|
test|junit" "$(calls make)"
# a revert: the tree of SHA again, two commits later; only the cache of this Mac knows SHA
echo d > d && git add d && git commit --quiet -m d && git rm --quiet d && git commit --quiet -m revert
git push --quiet origin HEAD:refs/heads/reverted 2> /dev/null
revert="$(git rev-parse HEAD)"
out="$(run)"
check "the tree attested earlier, no cache: the tests run" "lint|
test|junit" "$(calls make)"
mkdir -p "${WORK}/cache2/zebrunner/x" && echo "$SHA" > "${WORK}/cache2/zebrunner/x/${TREE}"
reset_calls
out="$(env -u JUNIT_DIR PATH="${WORK}/bin:${PATH}" ATTEST_CACHE_DIR="${WORK}/cache2" bash "$SCRIPT" 2>&1)"
check "the tree in the cache: no tests" "" "$(calls make)"
check_contains "the tree in the cache: its status on the commit" "POST|${STATUSES}/${revert}|" "$(calls gh)"
rm -rf "${WORK}/cache2" "${WORK}/gh/"*

section "a pull request and a ref in a worktree"
git checkout --quiet --detach "$SHA"
echo e > e && git add e && git commit --quiet -m pr
pr="$(git rev-parse HEAD)"
git push --quiet origin HEAD:refs/pull/7/head 2> /dev/null
git checkout --quiet --detach "$SHA"
gh_answer repos/zebrunner/x/pulls/7 develop
out="$(run PR=7)"
check "PR: the script succeeds" "0" "$?"
check "PR: make lint test" "lint|
test|junit" "$(calls make)"
check_not_contains "PR: make in a worktree, not in the checkout" "$(pwd -P)" "$(cat "${WORK}/make.dir")"
check "PR: the venv of the worktree" "-m|venv|.venv" "$(calls python)"
check_contains "PR: the status of its head" "POST|${STATUSES}/${pr}|" "$(calls gh)"
check_contains "PR: the result" "zebrunner/x#7 (${pr:0:7})" "$out"
check "PR: the worktree is removed" "1" "$(git worktree list | wc -l | tr -d ' ')"
check "PR: the checkout stays" "$SHA" "$(git rev-parse HEAD)"
git checkout --quiet --detach "$SHA" && echo f > f && git add f && git commit --quiet -m develop
git push --quiet origin HEAD:refs/heads/develop 2> /dev/null
git checkout --quiet --detach "$SHA"
out="$(run PR=7)"
check "PR behind its base: the script fails" "1" "$?"
check_contains "PR behind its base: the error" "the pull request #7 is behind develop: merge develop into it first" "$out"
check "PR behind its base: no tests" "" "$(calls make)"
out="$(run REF=feature)"
check "REF of a branch of origin: the script succeeds" "0" "$?"
check_contains "REF of a branch of origin: the status of the branch" \
  "POST|${STATUSES}/$(git rev-parse origin/feature)|" "$(calls gh)"
check_not_contains "REF: make in a worktree" "$(pwd -P)" "$(cat "${WORK}/make.dir")"
echo g > g
out="$(run REF=feature)"
check "REF with a local change of the checkout: the script succeeds" "0" "$?"
rm g

section "the runs of CI"
RUNS="repos/zebrunner/x/actions/runs"
JOBS="repos/zebrunner/x/actions/jobs"
attested_on "$SHA"
gh_answer "${RUNS}?head_sha=${SHA}&per_page=100" "$(printf '%s\n' '5 in_progress' '6 completed' '7 completed' \
  '8 in_progress' '9 completed' '10 completed' '11 completed')"
gh_answer "${RUNS}/5" in_progress
gh_answer "${RUNS}/5/jobs?per_page=100" "$(printf '%s\n' 'gate 50' 'macos queued ')"
gh_answer "${RUNS}/6/jobs?per_page=100" "$(printf '%s\n' 'macos completed cancelled' 'gate 60')"
gh_answer "${RUNS}/7/jobs?per_page=100" "$(printf '%s\n' 'gate 70' 'macos completed success')"
gh_answer "${RUNS}/8/jobs?per_page=100" "$(printf '%s\n' 'gate 80' 'macos in_progress ')"
gh_answer "${RUNS}/9/jobs?per_page=100" "$(printf '%s\n' 'gate 90' 'macos completed failure')"
gh_answer "${RUNS}/10/jobs?per_page=100" "gate 100"
gh_answer "${RUNS}/11/jobs?per_page=100" "macos completed cancelled"
out="$(run)"
check "the runs: the script succeeds" "0" "$?"
check "the runs: waiting for the macOS runner cancelled, macos-gate of the cancelled ones runs again (not the run)" \
  "api|--method|POST|${RUNS}/5/cancel
api|--method|POST|${JOBS}/50/rerun
api|--method|POST|${JOBS}/60/rerun" "$(calls gh | grep -- '--method|POST|repos/zebrunner/x/actions')"
check_contains "the runs: says so" "the run 5 of CI runs macos-gate and the jobs after it again" "$out"
check_contains "the runs: a failure on the runner is reported" "the run 9 of CI: the macOS runner failed the tests" "$out"
check_contains "the runs: no job macos-gate, the hint" \
  "the run 11 of CI was not run again: run its job macos-gate again by hand (Re-run job)" "$out"
gh_answer "${RUNS}/5" in_progress
out="$(run ATTEST_RERUN=false)"
check "ATTEST_RERUN=false: no run is read" "" "$(calls gh | grep actions)"
check_contains "ATTEST_RERUN=false: the hint" "take the status after Re-run job of macos-gate" "$out"

finish
