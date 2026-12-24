# Project checks; `make check` runs the linters and the tests (CONVENTIONS.md)
# >>> mcloud-conventions
# The shared part of the Makefile of every MCloud repository (CONVENTIONS.md#makefile), synced from mcloud-conventions
SHELL := /bin/bash
VENV := .venv
export PATH := $(CURDIR)/$(VENV)/bin:$(PATH)
.DEFAULT_GOAL := help

help: ## this list
	@grep -E '^[a-z0-9-]+:.*## ' $(MAKEFILE_LIST) | sed -E 's/:.*## /\t/'

# The tools of tests/requirements-lint.txt in .venv; the hadolint-py wheel for macOS is broken, brew provides it there
$(VENV)/.installed: tests/requirements-lint.txt
	python3 -m venv $(VENV)
	@if [[ "$$(uname)" == Darwin ]]; then \
	  grep -v '^hadolint-py' tests/requirements-lint.txt > $(VENV)/requirements.txt; \
	else \
	  cp tests/requirements-lint.txt $(VENV)/requirements.txt; \
	fi
	$(VENV)/bin/pip install --quiet --disable-pip-version-check --requirement $(VENV)/requirements.txt
	@command -v hadolint > /dev/null || { echo "hadolint is missing: brew install hadolint"; exit 1; }
	touch $@
# <<< mcloud-conventions

.PHONY: help check lint test sync-preview

# PyYAML of the sync and of its tests in .venv, without the linters of lint (hadolint): make test and sync-preview
$(VENV)/.pyyaml: tests/requirements-lint.txt
	python3 -m venv $(VENV)
	$(VENV)/bin/pip install --quiet --disable-pip-version-check "$$(grep '^PyYAML==' tests/requirements-lint.txt)"
	touch $@

check: ## everything below but sync-preview, as CI runs it; every step runs, the failed ones fail the target
	@status=0; for target in lint test; do $(MAKE) --no-print-directory $$target || status=1; done; exit $$status

lint: $(VENV)/.installed ## the linters and the text file checks (tests/lint.sh), ruff
	tests/lint.sh

test: $(VENV)/.pyyaml ## the tests of the sync, the logger, the debug mode, the terminal output, the completion, the CURVE keys, attest-macos, make release, the version of the lint, the reusable workflows and the tested-tree action (tests/*_test.sh)
	@status=0; for t in $(sort $(wildcard tests/*_test.sh)); do $$t || status=1; done; exit $$status

sync-preview: $(VENV)/.pyyaml ## the changes the sync would make in the repositories, nothing is pushed
	$(VENV)/bin/python3 sync/sync.py
