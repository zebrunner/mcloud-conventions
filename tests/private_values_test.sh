#!/bin/bash
# Tests of the script of .github/workflows/private-values.yml in a git repository of its own: the places of the private
# values in the files, the messages of the commits, the branch, the title and the description of a pull request; no
# value in the output; no list, no check.
source "$(dirname "$0")/lib.sh"
cd "$REPO" || exit 1

python3 -c 'import yaml' 2> /dev/null || skip "requires python3 with PyYAML (tests/requirements-lint.txt)"
require_cmd git

python3 - "${WORK}/check.sh" << 'EOF_PY'
import sys
import yaml

with open(".github/workflows/private-values.yml") as file:
    steps = yaml.safe_load(file)["jobs"]["private-values"]["steps"]
with open(sys.argv[1], "w") as out:
    out.write(next(step["run"] for step in steps if step.get("name", "").startswith("No private value")))
EOF_PY

# a repository with a clean commit, the patterns: a comment, an empty line and two values
PATTERNS='# the hosts
10\.9\.8\.[0-9]

SECRET-HOST-[0-9]'
git_repo() {
  git -C "${WORK}/repo" -c user.name=t -c user.email=t@example.com "$@"
}
mkdir -p "${WORK}/repo/docs" "${WORK}/runner"
git_repo init --quiet
echo "the address of the server: 192.0.2.1" > "${WORK}/repo/docs/clean.md"
git_repo add -A
git_repo commit --quiet -m "docs: the address of the server"
BASE="$(git_repo rev-parse HEAD)"

# run <env...>: the script with the variables of GitHub, as GitHub runs it (bash -e -o pipefail), its output and status
run() {
  (cd "${WORK}/repo" && env RUNNER_TEMP="${WORK}/runner" PATTERNS="$PATTERNS" HEAD_REF=feature HEAD_SHA="" COMMITS=0 \
    TITLE="a title" BODY="a body" "$@" bash -e -o pipefail "${WORK}/check.sh" 2>&1)
}

section "no list of the private values"
out="$(run PATTERNS="")"
check "not checked: exit 0" "0" "$?"
check_contains "a notice" "::notice title=private values::no list of the private values" "$out"

section "a clean repository"
out="$(run)"
check "exit 0" "0" "$?"
check_contains "no private value" "no private value" "$out"
check_contains "every value is masked" "::add-mask::10\.9\.8\.[0-9]
::add-mask::SECRET-HOST-[0-9]" "$out"
check_not_contains "the comment is not a value" "::add-mask::# the hosts" "$out"

section "a private value in the files"
printf 'line one\nthe node: 10.9.8.7\n' > "${WORK}/repo/docs/node.md"
git_repo add -A
out="$(run)"
check "exit 1" "1" "$?"
check_contains "the file and the line" "::error file=docs/node.md,line=2,title=private values::docs/node.md:2 has a private value" "$out"
check_not_contains "not the value" "10.9.8.7" "$out"
check_not_contains "not the clean file" "clean.md" "$out"
git_repo rm --quiet --cached docs/node.md
rm "${WORK}/repo/docs/node.md"

section "a pull request"
echo "more" >> "${WORK}/repo/docs/clean.md"
git_repo commit --quiet -am "fix: found on SECRET-HOST-1"
BAD="$(git_repo rev-parse HEAD)"
echo "more" >> "${WORK}/repo/docs/clean.md"
git_repo commit --quiet -am "fix: a clean message"
HEAD="$(git_repo rev-parse HEAD)"
out="$(run HEAD_SHA="$HEAD" COMMITS=2 HEAD_REF=fix/SECRET-HOST-2 TITLE="fix: SECRET-HOST-3" BODY="seen on 10.9.8.1")"
check "exit 1" "1" "$?"
check_contains "the commit" "::error title=private values::the message of the commit ${BAD} has a private value" "$out"
check_not_contains "not the clean commit" "commit ${HEAD}" "$out"
check_not_contains "not a commit before the pull request" "commit ${BASE}" "$out"
check_contains "the branch" "the name of the branch has a private value" "$out"
check_contains "the title" "the title of the pull request has a private value" "$out"
check_contains "the description" "the description of the pull request has a private value" "$out"
for value in SECRET-HOST-1 SECRET-HOST-2 SECRET-HOST-3 10.9.8.1; do
  check_not_contains "not the value ${value}" "$value" "$out"
done
out="$(run HEAD_SHA="$HEAD" COMMITS=1)"
check "a clean pull request: exit 0" "0" "$?"
check_contains "a clean pull request: no private value" "no private value" "$out"

section "an invalid list"
out="$(run PATTERNS='a(b')"
check_not_contains "the job fails" "no private value" "$out"
run PATTERNS='a(b' > /dev/null
check "a status other than 0" "1" "$([[ $? -ne 0 ]] && echo 1 || echo 0)"
out="$(run PATTERNS='a(b' HEAD_SHA="$HEAD" COMMITS=1)"
check_not_contains "the job fails on the commits too" "no private value" "$out"

finish
