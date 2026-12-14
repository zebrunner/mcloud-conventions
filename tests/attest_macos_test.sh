#!/bin/bash
# Tests of shared/tests/attest-macos.sh (make attest-macos) with stubs of uname, sw_vers, make and gh: a checkout with a
# local change or a commit that is not pushed is refused, the failed tests set no status, the passed ones set the status
# `tests (macos-local)` of the commit with its tree, the versions and the number of the tests, and no log.
source "$(dirname "$0")/lib.sh"
cd "$REPO" || exit 1

require_cmd git
SCRIPT="${REPO}/shared/tests/attest-macos.sh"

stub uname "echo \"\${UNAME:-Darwin}\""
stub sw_vers 'echo 15.5'
# make: lint and test fail with FAIL=<target>; test writes two cases and a skipped one into JUNIT_DIR
stub make "(IFS='|'; echo \"make|\$*|\${JUNIT_DIR:+junit}\") >> '${WORK}/calls.log'
[[ \"\$FAIL\" != \"\$1\" ]] || exit 2
[[ \"\$1\" != test || -z \"\$JUNIT_DIR\" || -n \"\$NO_JUNIT\" ]] || printf '%s\n' '<testsuite>' '<testcase name=\"a\"/>' \
  '<testcase name=\"b\"><skipped message=\"x\"/></testcase>' '</testsuite>' > \"\$JUNIT_DIR/x.xml\"
[[ -z \"\$TOUCH\" ]] || touch \"\$TOUCH\""
# gh: api prints the login of the creator of the status unless GH=fail
stub gh "(IFS='|'; echo \"gh|\$*\") >> '${WORK}/calls.log'
[[ \"\$GH\" != fail ]] || { echo 'HTTP 403' >&2; exit 1; }
echo maintainer"

# the origin on github.com is the bare repository ${WORK}/origin.git (insteadOf)
git init --quiet --bare "${WORK}/origin.git"
git init --quiet "${WORK}/project"
cd "${WORK}/project" || exit 1
git config user.email test@example.com
git config user.name test
git config "url.${WORK}/origin.git.insteadOf" https://github.com/zebrunner/x.git
git remote add origin https://github.com/zebrunner/x.git
echo a > a
git add a && git commit --quiet -m a && git push --quiet origin HEAD:develop 2> /dev/null
SHA="$(git rev-parse HEAD)"
TREE="$(git rev-parse 'HEAD^{tree}')"

# run <env...>: the script in ${WORK}/project with the stubs, its output and status
run() {
  reset_calls
  env -u JUNIT_DIR PATH="${WORK}/bin:${PATH}" UNAME= FAIL= NO_JUNIT= TOUCH= GH= "$@" bash "$SCRIPT" 2>&1
}

section "the passed tests"
out="$(run)"
check "the script succeeds" "0" "$?"
check "make lint, then make test with JUNIT_DIR" "lint|
test|junit" "$(calls make)"
check_contains "the status of the commit with the tree, the versions and the tests" \
  "api|--method|POST|repos/zebrunner/x/statuses/${SHA}|-f|state=success|-f|context=tests (macos-local)|-f|description=tree ${TREE}, macOS 15.5, bash " \
  "$(calls gh)"
check_contains "the number of the tests and the skipped ones" ", 2 tests (1 skipped)|--jq|.creator.login" "$(calls gh)"
check_not_contains "no log and no URL in the status" "target_url" "$(calls gh)"
check_contains "the result" "'tests (macos-local)' = success by maintainer" "$out"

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
check "a commit that is not pushed: no make, no status" "" "$(calls make)$(calls gh)"
git push --quiet origin HEAD:feature 2> /dev/null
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
check_contains "the ssh remote: the repository" "repos/zebrunner/x/statuses/" "$(calls gh)"

section "no status"
out="$(run FAIL=lint)"
check "make lint fails: the script fails" "1" "$?"
check "make lint fails: no make test" "lint|" "$(calls make)"
check "make lint fails: no status" "" "$(calls gh)"
out="$(run FAIL=test)"
check "make test fails: the script fails" "1" "$?"
check_contains "make test fails: the error" "make test failed: nothing is attested" "$out"
check "make test fails: no status" "" "$(calls gh)"
out="$(run NO_JUNIT=true)"
check "no JUnit XML: the script fails" "1" "$?"
check "no JUnit XML: no status" "" "$(calls gh)"
out="$(run TOUCH="${WORK}/project/new")"
check "the tests change the checkout: the script fails" "1" "$?"
check_contains "the tests change the checkout: the error" "the tests changed the checkout" "$out"
check "the tests change the checkout: no status" "" "$(calls gh)"
rm -f "${WORK}/project/new"
out="$(run GH=fail)"
check "the status is not set: the script fails" "1" "$?"
check_contains "the status is not set: the error" "the commit status was not set" "$out"

finish
