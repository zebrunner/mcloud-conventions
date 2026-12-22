#!/bin/bash
# shellcheck disable=SC2034
# The settings and the checks of the project for tests/lint.sh (CONVENTIONS.md): mcloud-conventions.

scripts=(tests/*.sh shared/util/*.sh shared/patch/*.sh shared/tests/*.sh .github/actions/*/*.sh)
dockerfiles=()
tools=(ruff)
# this repository is the source of the shared files
manifest=""
# the releases of this repository are the tags v1, v2 of the reusable workflows
version_file=""

# project_checks: the sync in Python
project_checks() {
  section "python"
  run_check "ruff check" ruff check --no-cache .
  run_check "ruff format" ruff format --check --no-cache .
}
