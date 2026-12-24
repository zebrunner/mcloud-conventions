#!/bin/bash
# Tests of shared/tests/release.sh (make release) with a local origin and a gh stub: the version is X.Y or X.Y.Z and
# greater than the releases of origin, a repository with VERSION and an existing branch are refused; the branch
# release-<version> of develop with main merged into it (the conflicts take the side of develop), the pins of the hook
# committed, pushed with the pull request into main; nothing is pushed when the hook fails or there is nothing to
# release; the checkout is not changed and the worktree is removed.
source "$(dirname "$0")/lib.sh"
cd "$REPO" || exit 1

require_cmd git
SCRIPT="${REPO}/shared/tests/release.sh"

# gh: pr create writes its body into ${WORK}/body and prints the URL of the pull request 7 (fails with CREATE=fail), api
# of the rules of main prints $QUEUE (fails without it)
stub gh "args=()
for arg in \"\$@\"; do
  [[ \"\$arg\" != --body ]] || break
  args+=(\"\$arg\")
done
(IFS='|'; echo \"gh|\${args[*]}\") >> '${WORK}/calls.log'
case \"\$1 \$2\" in
'pr create')
  while [[ \$# -gt 0 ]]; do
    [[ \"\$1\" != --body ]] || printf '%s\n' \"\$2\" > '${WORK}/body'
    shift
  done
  [[ \"\$CREATE\" != fail ]] || { echo 'GraphQL: Resource not accessible' >&2; exit 1; }
  echo https://github.com/zebrunner/x/pull/7
  ;;
'api '*)
  [[ -n \"\$QUEUE\" ]] || { echo 'HTTP 404: Not Found' >&2; exit 1; }
  echo \"\$QUEUE\"
  ;;
esac"

# commit <message> <path>=<content>...: the files written (an empty content deletes the file, a *.sh is executable)
# and committed in the current directory
commit() {
  local message="$1" file
  shift
  for file in "$@"; do
    if [[ -z "${file#*=}" ]]; then
      git rm --quiet -- "${file%%=*}"
    else
      mkdir -p "$(dirname "${file%%=*}")"
      printf '%s\n' "${file#*=}" > "${file%%=*}"
      [[ "${file%%=*}" != *.sh ]] || chmod +x "${file%%=*}"
      git add -- "${file%%=*}"
    fi
  done
  git commit --quiet -m "$message"
}

# setup: ${WORK}/origin.git, the origin on github.com (insteadOf), with main and develop of one commit (pins.txt and
# a.txt), and the checkout ${WORK}/project of develop
setup() {
  rm -rf "${WORK}/origin.git" "${WORK}/project"
  git init --quiet --bare "${WORK}/origin.git"
  git init --quiet "${WORK}/project"
  cd "${WORK}/project" || exit 1
  git config user.email test@example.com
  git config user.name test
  git config "url.${WORK}/origin.git.insteadOf" https://github.com/zebrunner/x.git
  git remote add origin https://github.com/zebrunner/x.git
  commit a "pins.txt=image:develop-latest" "a.txt=a"
  git push --quiet origin HEAD:refs/heads/main HEAD:refs/heads/develop 2> /dev/null
  git checkout --quiet -b develop
}

# on <branch> <message> <path>=<content>...: a commit pushed to the branch of origin, the checkout stays as it is
on() {
  local branch="$1"
  shift
  git fetch --quiet origin
  git worktree add --quiet --detach "${WORK}/on" "origin/${branch}"
  (cd "${WORK}/on" && commit "$@" && git push --quiet origin "HEAD:refs/heads/${branch}" 2> /dev/null)
  git worktree remove --force "${WORK}/on"
}

# hook <script body>: tests/release_pins.sh of develop
hook() {
  on develop "the hook" "tests/release_pins.sh=#!/bin/bash
$1"
}

# run <version> <env...>: the script in ${WORK}/project with the gh stub, its output and status
run() {
  local version="$1"
  shift
  reset_calls
  env PATH="${WORK}/bin:${PATH}" CREATE= QUEUE=0 "$@" bash "$SCRIPT" ${version:+"$version"} 2>&1
}

# remote <ref>: the commit of the ref of origin, empty without it
remote() {
  git --git-dir="${WORK}/origin.git" rev-parse --verify --quiet "$1"
}

# show <ref>:<path>: the file of origin, empty without it
show() {
  git --git-dir="${WORK}/origin.git" show "$1" 2> /dev/null
}

section "the version"
setup
for version in "" 3 3.2.1.1 v3.2 3.2-rc1; do
  out="$(run "$version")"
  check "'${version}': refused" "1" "$?"
done
check_contains "not a version: the error" "release: VERSION=3.2-rc1 is not a release: X.Y or X.Y.Z, e.g. 3.2 or 3.2.1" "$out"
git push --quiet origin HEAD:refs/tags/3.1.4 HEAD:refs/tags/3.1 HEAD:refs/tags/v1 HEAD:refs/tags/3.9-rc1 2> /dev/null
for version in 3.1.4 3.1.3 3.0 3.1.4; do
  out="$(run "$version")"
  check "${version} after the release 3.1.4: refused" "1" "$?"
done
check_contains "not greater: the error" "release: 3.1.4 is not greater than the release 3.1.4: a release is a new version" "$out"
check "not greater: no branch" "" "$(remote refs/heads/release-3.1.4)"
check "not greater: no pull request" "" "$(calls gh)"

section "a repository with VERSION"
on develop "the release in work" "VERSION=3.2"
out="$(run 3.2)"
check "refused" "1" "$?"
check_contains "the error" "release: develop has VERSION: the repository releases its release in work" "$out"

section "a release of develop"
setup
on develop "b" "b.txt=b"
head="$(git rev-parse HEAD)"
out="$(run 3.2)"
check "the script succeeds" "0" "$?"
check "the branch is the head of develop: main has nothing else" "$(remote refs/heads/develop)" "$(remote refs/heads/release-3.2)"
check "the pull request into main" "pr|create|--repo|zebrunner/x|--base|main|--head|release-3.2|--title|release: 3.2" \
  "$(calls gh | grep '^pr')"
check "the body" "The release 3.2: \`develop\` ($(git rev-parse --short=7 origin/develop)) into \`main\`, made by \`make release\` (CONVENTIONS.md#versions).

After the merge the tag of the release on the merge commit: \`git fetch origin && git tag 3.2 origin/main && git push origin 3.2\`; its CI publishes the release." \
  "$(cat "${WORK}/body")"
check_contains "the URL of the pull request" "release: the pull request of the release 3.2: https://github.com/zebrunner/x/pull/7" "$out"
check_contains "main without a merge queue: gh pr merge --merge" "gh pr merge 7 --merge (no --delete-branch)" "$out"
check_contains "the tag after the merge" "2. git fetch origin && git tag 3.2 origin/main && git push origin 3.2" "$out"
check_not_contains "no attestation without attest-macos.sh" "attest-macos" "$out"
check "the checkout is not changed" "${head} develop" "$(git rev-parse HEAD) $(git branch --show-current)"
check "no local branch" "" "$(git branch --list 'release-*')"
check "the worktree is removed" "1" "$(git worktree list | wc -l | tr -d ' ')"
out="$(run 3.2)"
check "the branch exists: refused" "1" "$?"
check_contains "the branch exists: the error" "release: the branch release-3.2 is on origin already" "$out"

section "a merge queue on main and the macOS attestation"
setup
on develop "b" "b.txt=b" "tests/attest-macos.sh=#"
out="$(run 3.2.1 QUEUE=1)"
check "the script succeeds" "0" "$?"
check "the merge queue is looked up" "api|repos/zebrunner/x/rules/branches/main|--jq|[.[] | select(.type == \"merge_queue\")] | length" \
  "$(calls gh | grep '^api')"
check_contains "a merge queue: gh pr merge without --merge" "1. CI of the pull request passes; gh pr merge 7 (no" "$out"
check_contains "the attestation of the tag" "3. make attest-macos REF=3.2.1 when the macOS tests of the tag wait for the runner" "$out"

section "the pins of main and the hook"
setup
on main "the pins of 3.1" "pins.txt=image:3.1" "VERSION=3.1"
on develop "c" "a.txt=c" "pins.txt=image:develop-latest
other:develop-latest"
# shellcheck disable=SC2016 # the hook expands its argument
hook 'printf "image:%s\nother:%s\n" "$1" "$1" > pins.txt'
out="$(run 3.2)"
check "the script succeeds" "0" "$?"
check "the pins of the hook" "image:3.2
other:3.2" "$(show refs/heads/release-3.2:pins.txt)"
check "the files of develop" "c" "$(show refs/heads/release-3.2:a.txt)"
check "the other files of main" "3.1" "$(show refs/heads/release-3.2:VERSION)"
check "the commit of the pins" "chore(release): pin the images of 3.2" \
  "$(git --git-dir="${WORK}/origin.git" log -1 --format=%s refs/heads/release-3.2)"
check "main is merged" "Merge main into release-3.2" \
  "$(git --git-dir="${WORK}/origin.git" log -1 --format=%s refs/heads/release-3.2~1)"
git --git-dir="${WORK}/origin.git" merge-base --is-ancestor refs/heads/main refs/heads/release-3.2
check "the merge has main" "0" "$?"
check_contains "the conflict takes develop" "release: the conflicts with main take the side of develop: pins.txt" "$out"
check_contains "the pins in the body" "with the pins of \`tests/release_pins.sh\`" "$(cat "${WORK}/body")"
check "develop gets no pin" "image:develop-latest
other:develop-latest" "$(show refs/heads/develop:pins.txt)"

section "a file deleted by develop and changed by main"
setup
on develop "VERSION" "VERSION=3.1"
git fetch --quiet origin && git push --quiet origin origin/develop:refs/heads/main 2> /dev/null
on main "the patch" "VERSION=3.1.1"
on develop "the migration" "VERSION="
out="$(run 3.2)"
check "the script succeeds" "0" "$?"
check "deleted as in develop" "" "$(show refs/heads/release-3.2:VERSION)"
check_contains "the conflict" "take the side of develop: VERSION" "$out"

section "the hook fails"
setup
# shellcheck disable=SC2016 # the hook expands its argument
hook 'echo "no image of $1" >&2; exit 3'
out="$(run 3.2)"
check "the script fails" "1" "$?"
check_contains "the error" "release: tests/release_pins.sh failed: nothing is pushed" "$out"
check_contains "the output of the hook" "no image of 3.2" "$out"
check "nothing is pushed" "" "$(remote refs/heads/release-3.2)"
check "the worktree is removed" "1" "$(git worktree list | wc -l | tr -d ' ')"

section "nothing to release"
setup
out="$(run 3.2)"
check "develop is main: refused" "1" "$?"
check_contains "the error" "release: nothing to release: main has every commit of develop" "$out"
check "nothing is pushed" "" "$(remote refs/heads/release-3.2)"

section "the pull request is not opened"
setup
on develop "b" "b.txt=b"
out="$(run 3.2 CREATE=fail)"
check "the script fails" "1" "$?"
check_contains "the error" "release: the pull request is not opened: release-3.2 is pushed, open it by hand" "$out"

finish
