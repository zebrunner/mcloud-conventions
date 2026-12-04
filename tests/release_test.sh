#!/bin/bash
# Tests of the scripts of .github/workflows/release.yml, run with a gh stub: the tag of git is the release in work of
# VERSION (and the image is the one of the release), the commit of the tag is on main, the GitHub release with the image
# before the generated notes, an existing release is not changed.
source "$(dirname "$0")/lib.sh"
cd "$REPO" || exit 1

python3 -c 'import yaml' 2> /dev/null || skip "requires python3 with PyYAML (tests/requirements-lint.txt)"

# the scripts of the steps: ${WORK}/<script>.sh
python3 - "$WORK" << 'EOF_PY'
import sys
import yaml

with open(".github/workflows/release.yml") as file:
    steps = yaml.safe_load(file)["jobs"]["release"]["steps"]
for name, script in [
    ("The tag is the release in work", "tag"),
    ("The commit of the release is on main", "main"),
    ("The GitHub release", "release"),
]:
    with open(f"{sys.argv[1]}/{script}.sh", "w") as out:
        out.write(next(step["run"] for step in steps if step.get("name") == name))
EOF_PY

# gh: api prints the status $STATUS of the compare (fails without it), release view finds the release with
# EXISTS=true, release create succeeds unless CREATE=fail; the notes file of release create is copied to ${WORK}/notes
stub gh "(IFS='|'; echo \"gh|\$*\") >> '${WORK}/calls.log'
case \"\$1 \$2\" in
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

# run <script> <env...>: runs the script of a step in ${WORK}/project (VERSION 3.1) with the stub and the variables of
# GitHub of the tag 3.1, its output and status
run() {
  local script="$1"
  shift
  reset_calls
  rm -rf "${WORK}/runner" "${WORK}/notes"
  mkdir -p "${WORK}/runner"
  : > "${WORK}/summary"
  echo 3.1 > "${WORK}/project/VERSION"
  (cd "${WORK}/project" && env PATH="${WORK}/bin:${PATH}" GITHUB_REF=refs/tags/3.1 GITHUB_REF_NAME=3.1 \
    GITHUB_SHA=abc1234def GITHUB_REPOSITORY=zebrunner/x RUNNER_TEMP="${WORK}/runner" \
    GITHUB_STEP_SUMMARY="${WORK}/summary" IMAGE= STATUS= EXISTS= CREATE= "$@" bash -e "${WORK}/${script}.sh" 2>&1)
}

section "the tag is the release in work"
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
check "the release of the tag with the generated notes" \
  "release|view|3.1|--repo|zebrunner/x|--json|tagName
release|create|3.1|--repo|zebrunner/x|--verify-tag|--title|3.1|--generate-notes|--notes-file|${WORK}/runner/notes.md" \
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
