#!/bin/bash
# Tests of the sections of tests/lint.sh that do not need the linters, run on their own: the version, VERSION of a
# repository that is not migrated or the tag of the release without it (CONVENTIONS.md#versions).
source "$(dirname "$0")/lib.sh"
cd "$REPO" || exit 1

# the section "version" of tests/lint.sh, up to the project checks
sed -n '/^section "version"$/,/^project_checks$/p' tests/lint.sh | sed '$d' > "${WORK}/version.sh"
check_contains "the section of the version is found" 'section "version"' "$(cat "${WORK}/version.sh")"
mkdir -p "${WORK}/project"

# version <version_file> [<content of VERSION>]: the section in ${WORK}/project with the helpers of tests/lib.sh, its
# output and status; no content: no VERSION
version() {
  rm -f "${WORK}/project/VERSION"
  [[ $# -lt 2 ]] || printf '%s\n' "$2" > "${WORK}/project/VERSION"
  (cd "${WORK}/project" && env -u JUNIT_DIR bash -c 'source "$1/tests/lib.sh"; version_file="$2"; source "$3"; finish' \
    _ "$REPO" "$1" "${WORK}/version.sh" 2>&1)
}

section "version"
out="$(version VERSION 3.1)"
check "VERSION of a release: passes" "0" "$?"
check_contains "VERSION of a release: the check" "ok   - VERSION is the release in work, e.g. 3.1" "$out"
out="$(version VERSION 3.1.2)"
check "VERSION of a patch: passes" "0" "$?"
out="$(version VERSION 3.1-rc)"
check "VERSION that is not a version: fails" "1" "$?"
check_contains "VERSION that is not a version: the error" "VERSION: '3.1-rc' is not a version (CONVENTIONS.md#versions)" "$out"
out="$(version VERSION "")"
check "an empty VERSION: fails" "1" "$?"
out="$(version VERSION)"
check "no VERSION: passes" "0" "$?"
check_contains "no VERSION: the version is the tag" \
  "ok   - no VERSION: the version is the tag of the release (CONVENTIONS.md#versions)" "$out"
out="$(version "" 3.1-rc)"
check "no version file (mcloud-conventions): passes" "0" "$?"
check_contains "no version file: the tags of the major versions" \
  "ok   - no release in work: the releases are the tags of the major versions" "$out"

finish
