#!/bin/bash
# Tests of the scripts of .github/workflows/release.yml, run with a gh stub: the tag of git is a version X.Y or X.Y.Z
# greater than the latest release (the GitHub release marked Latest), or the release in work of VERSION in a repository
# that still has it (and the image is the one of the release), the commit of the tag is on main, the GitHub release with
# the image before the generated notes becomes the latest one, an existing release is not changed.
source "$(dirname "$0")/lib.sh"
cd "$REPO" || exit 1

python3 -c 'import yaml' 2> /dev/null || skip "requires python3 with PyYAML (tests/requirements-lint.txt)"
require_cmd jq

# the scripts of the steps: ${WORK}/<script>.sh
python3 - "$WORK" << 'EOF_PY'
import sys
import yaml

with open(".github/workflows/release.yml") as file:
    steps = yaml.safe_load(file)["jobs"]["release"]["steps"]
for name, script in [
    ("The tag is the version of the release", "tag"),
    ("The release is newer than the releases before", "newer"),
    ("The commit of the release is on main", "main"),
    ("The GitHub release", "release"),
]:
    with open(f"{sys.argv[1]}/{script}.sh", "w") as out:
        out.write(next(step["run"] for step in steps if step.get("name") == name))
EOF_PY

# gh: api graphql prints the latest release $LATEST through the filter of --jq (none without it, fails with
# LATEST=fail), api prints the status $STATUS of the compare (fails without it), release view finds the release with
# EXISTS=true, release create succeeds unless CREATE=fail; the notes file of release create is copied to ${WORK}/notes
stub gh "(IFS='|'; echo \"gh|\$*\") >> '${WORK}/calls.log'
case \"\$1 \$2\" in
'api graphql')
  [[ \"\$LATEST\" != fail ]] || { echo 'HTTP 502: Bad Gateway' >&2; exit 1; }
  while [[ \$# -gt 0 && \"\$1\" != --jq ]]; do shift; done
  jq -n --arg tag \"\$LATEST\" '{data: {repository: {latestRelease: (if \$tag == \"\" then null else {tagName: \$tag} end)}}}' |
    jq -r \"\$2\"
  ;;
'api '*)
  [[ -n \"\$STATUS\" ]] || { echo 'HTTP 404: Not Found' >&2; exit 1; }
  echo \"\$STATUS\"
  ;;
'release view')
  [[ \"\$EXISTS\" == true ]] || { echo 'release not found' >&2; exit 1; }
  echo '{\"tagName\": \"3.1\"}'
  ;;
'release create')
  while [[ \$# -gt 0 ]]; do
    [[ \"\$1\" != --notes-file ]] || cp \"\$2\" '${WORK}/notes'
    shift
  done
  [[ \"\$CREATE\" != fail ]] || { echo 'HTTP 422: Validation Failed' >&2; exit 1; }
  ;;
esac"
mkdir -p "${WORK}/project"

# run <script> <env...>: runs the script of a step in ${WORK}/project with the stubs and the variables of GitHub of the
# tag 3.1, its output and status; the project has VERSION 3.1 with OLD=true (a repository that is not migrated), none
# otherwise
run() {
  local script="$1"
  shift
  reset_calls
  rm -rf "${WORK}/runner" "${WORK}/notes" "${WORK}/project/VERSION"
  mkdir -p "${WORK}/runner"
  : > "${WORK}/summary"
  [[ "$OLD" != true ]] || echo 3.1 > "${WORK}/project/VERSION"
  (cd "${WORK}/project" && env PATH="${WORK}/bin:${PATH}" GITHUB_REF=refs/tags/3.1 GITHUB_REF_NAME=3.1 \
    GITHUB_SHA=abc1234def GITHUB_REPOSITORY=zebrunner/x RUNNER_TEMP="${WORK}/runner" \
    GITHUB_STEP_SUMMARY="${WORK}/summary" IMAGE= STATUS= EXISTS= CREATE= LATEST= "$@" bash -e "${WORK}/${script}.sh" 2>&1)
}

section "the tag is the version of the release"
out="$(run tag)"
check "a version X.Y: the step succeeds" "0" "$?"
out="$(run tag GITHUB_REF=refs/tags/3.1.2 GITHUB_REF_NAME=3.1.2 IMAGE=public.ecr.aws/zebrunner/x:3.1.2)"
check "a version X.Y.Z and its image: the step succeeds" "0" "$?"
for tag in 3 3.1.2.1 v3.1 3.1-rc1 3.1.; do
  out="$(run tag GITHUB_REF="refs/tags/${tag}" GITHUB_REF_NAME="$tag")"
  check "the tag ${tag}: the step fails" "1" "$?"
done
check_contains "a tag that is not a version: the error" \
  "::error title=release::the tag 3.1. is not a release: X.Y or X.Y.Z, e.g. 3.2 or 3.2.1" "$out"
out="$(run tag IMAGE=public.ecr.aws/zebrunner/x:3.1-develop-abc1234)"
check "no VERSION, an image of another tag: the step fails" "1" "$?"
check_contains "no VERSION, an image of another tag: the error" \
  "::error title=release::the image public.ecr.aws/zebrunner/x:3.1-develop-abc1234 is not the one of the release 3.1" "$out"

section "the tag is the release in work of VERSION"
OLD=true
out="$(run tag)"
check "the tag of VERSION: the step succeeds" "0" "$?"
out="$(run tag IMAGE=public.ecr.aws/zebrunner/x:3.1)"
check "the image of the release: the step succeeds" "0" "$?"
out="$(run tag GITHUB_REF=refs/heads/develop GITHUB_REF_NAME=develop)"
check "a branch: the step fails" "1" "$?"
check_contains "a branch: the error" "::error title=release::refs/heads/develop is not a tag of git" "$out"
out="$(run tag GITHUB_REF=refs/tags/3.0 GITHUB_REF_NAME=3.0)"
check "a tag that is not VERSION: the step fails" "1" "$?"
check_contains "a tag that is not VERSION: the error" \
  "::error file=VERSION,title=release::the tag 3.0 is not the release in work of VERSION: '3.1'" "$out"
out="$(run tag IMAGE=public.ecr.aws/zebrunner/x:3.1-develop-abc1234)"
check "an image of another tag: the step fails" "1" "$?"
check_contains "an image of another tag: the error" \
  "::error title=release::the image public.ecr.aws/zebrunner/x:3.1-develop-abc1234 is not the one of the release 3.1" "$out"
out="$(cd "${WORK}/project" && printf '3.1\n3.2\n' > VERSION && env GITHUB_REF=refs/tags/3.1 GITHUB_REF_NAME=3.1 \
  IMAGE= bash -e "${WORK}/tag.sh" 2>&1)"
check "a VERSION of two lines: the step fails" "1" "$?"
check_contains "a VERSION of two lines: the error" \
  "::error file=VERSION,title=release::the tag 3.1 is not the release in work of VERSION: '3.13.2'" "$out"
out="$(run newer LATEST=3.2)"
check "VERSION: the latest release is not read" "0|" "$?|$(calls gh)"
OLD=""

# newer <tag> <latest release>: the step of the release newer than the releases before for the tag
newer() {
  run newer GITHUB_REF="refs/tags/$1" GITHUB_REF_NAME="$1" LATEST="$2"
}

section "the release is newer than the releases before"
out="$(newer 3.1 "")"
check "the first release: the step succeeds" "0" "$?"
check "the latest release of the repository" \
  "api|graphql|-f|owner=zebrunner|-f|name=x|-f|query=query(\$owner: String!, \$name: String!) { repository(owner: \$owner, name: \$name) { latestRelease { tagName } } }|--jq|.data.repository.latestRelease.tagName // \"\"" \
  "$(calls gh)"
out="$(newer 3.2 3.1.4)"
check "a minor after the latest release: the step succeeds" "0" "$?"
out="$(newer 3.1.5 3.1.4)"
check "a patch: the step succeeds" "0" "$?"
out="$(newer 3.10 3.9.9)"
check "the numbers are compared, not the text: the step succeeds" "0" "$?"
out="$(newer 4.0 2.99)"
check "a major: the step succeeds" "0" "$?"
out="$(newer 3.1 3.1)"
check "the release of the tag itself (run again): the step succeeds" "0" "$?"
out="$(newer 3.1.3 3.1.4)"
check "a version before the latest release: the step fails" "1" "$?"
check_contains "a version before the latest release: the error" \
  "::error title=release::the tag 3.1.3 is not greater than the latest release 3.1.4: a release is a new version" "$out"
out="$(newer 3.2.0 3.2)"
check "the version of the latest release, 3.2.0 is 3.2: the step fails" "1" "$?"
check_contains "the version of the latest release: the error" "the tag 3.2.0 is not greater than the latest release 3.2" "$out"
out="$(newer 3.9 3.10)"
check "3.9 is before 3.10: the step fails" "1" "$?"
out="$(newer 3.2 v3.1)"
check "a latest release that is not a version: the step fails" "1" "$?"
check_contains "a latest release that is not a version: the error" \
  "::error title=release::the latest release v3.1 is not a version X.Y or X.Y.Z: set the release of the newest version as the latest one" "$out"
out="$(newer 3.2 fail)"
check "the latest release is not read: the step fails" "1" "$?"
check_contains "the latest release is not read: the error" \
  "::error title=release::the latest release of the repository is not read: HTTP 502: Bad Gateway" "$out"

section "the commit of the release is on main"
out="$(run main STATUS=identical)"
check "the head of main: the step succeeds" "0" "$?"
check "the commit is compared with main" "api|repos/zebrunner/x/compare/main...abc1234def|--jq|.status" "$(calls gh)"
out="$(run main STATUS=behind)"
check "an earlier commit of main: the step succeeds" "0" "$?"
out="$(run main STATUS=ahead)"
check "a commit after main: the step fails" "1" "$?"
check_contains "a commit after main: the error" \
  "::error title=release::the tag 3.1 is not on a commit of main (ahead): a release is a merge into main" "$out"
out="$(run main STATUS=diverged)"
check "a commit of another branch: the step fails" "1" "$?"
out="$(run main)"
check "the compare fails: the step fails" "1" "$?"
check_contains "the compare fails: the error" \
  "::error title=release::the commit of 3.1 is not compared with main: HTTP 404: Not Found" "$out"

section "the GitHub release"
out="$(run release IMAGE=public.ecr.aws/zebrunner/x:3.1)"
check "the step succeeds" "0" "$?"
check "the latest release of the tag with the generated notes" \
  "release|view|3.1|--repo|zebrunner/x|--json|tagName
release|create|3.1|--repo|zebrunner/x|--verify-tag|--title|3.1|--latest|--generate-notes|--notes-file|${WORK}/runner/notes.md" \
  "$(calls gh)"
check "the image before the generated notes" "The image: \`public.ecr.aws/zebrunner/x:3.1\`" "$(cat "${WORK}/notes" 2> /dev/null)"
check_contains "the release in the job summary" "https://github.com/zebrunner/x/releases/tag/3.1" "$(cat "${WORK}/summary")"
check_contains "the image in the job summary" "\`public.ecr.aws/zebrunner/x:3.1\`" "$(cat "${WORK}/summary")"
out="$(run release)"
check "no image: the step succeeds" "0" "$?"
check "no image: the generated notes only" "" "$(cat "${WORK}/notes" 2> /dev/null)"
check_not_contains "no image: no image in the job summary" "public.ecr.aws" "$(cat "${WORK}/summary")"
out="$(run release EXISTS=true)"
check "an existing release: the step fails" "1" "$?"
check_contains "an existing release: the error" \
  "::error title=release::the release 3.1 exists already: a release is never changed, a fix is a new version" "$out"
check "an existing release: not changed" "release|view|3.1|--repo|zebrunner/x|--json|tagName" "$(calls gh)"
out="$(run release CREATE=fail)"
check "a failed create: the step fails" "1" "$?"
check "a failed create: no job summary" "" "$(cat "${WORK}/summary")"

finish
