# Agent instructions

The instructions for the AI coding agents in this repository ([AGENTS.md](https://agents.md)).

[//]: <> (>>> mcloud-conventions)

## MCloud rules

The rules of all the Zebrunner MCloud repositories, synced from [mcloud-conventions](https://github.com/zebrunner/mcloud-conventions); the sections after this one are the project part.

- [CONVENTIONS.md](CONVENTIONS.md) is binding: the layout, the style, the tests, the checks and the Git rules of the repository; read it before a change. README.md documents the project and its `make` targets.
- The shared files listed in `.mcloud-conventions` and the shared blocks between the `>>> mcloud-conventions` and `<<< mcloud-conventions` markers (this one too) are changed in mcloud-conventions only: `make lint` fails when one of them is changed here.
- `make check` runs what CI runs and passes before a push; a change of the behavior comes with its tests and its documentation.
- The files are ASCII only (`-`, `...`, `->`, not the typographic dash, ellipsis or arrow); the comments and the documentation are in English.
- The pull requests go into `develop`; the branches and the commit messages follow [Git](CONVENTIONS.md#git).
- The repository is public: no secrets (tokens, keys, passwords, certificates) and no data of a real farm in the files, the commits, the pull requests and the issues: IP addresses, host and domain names, user names, device names, serials, UDIDs, IMEIs, MAC addresses, Wi-Fi names, logs and outputs of real hosts. The examples use the addresses of RFC 5737 (`192.0.2.10`), the names of RFC 2606 (`mcloud.example.com`) and fake serials.
- A change stays in the scope of its task; security and the function come before the looks: a cosmetic change does not change the behavior or an output.

[//]: <> (<<< mcloud-conventions)

## This repository

mcloud-conventions is the source of the shared files and blocks: `sync/targets.yml` lists which repository gets which ones, README.md describes the sync.

- A shared file or block is changed here; the merge into `main` syncs it into the repositories. `make sync-preview` shows the changes the sync would make in every repository, nothing is pushed.
- A new shared block needs its markers in the file of every target repository first: the sync fails without them.
- `make check` runs the linters, ruff and `tests/*_test.sh`; `tests/sync_test.sh` tests the sync with local target repositories.
- A change of `.github/workflows/lint.yml`, `.github/workflows/private-values.yml`, `.github/workflows/docker-publish.yml`, `.github/workflows/release.yml`, `.github/workflows/macos-gate.yml`, `.github/actions/` or `.github/scripts/` reaches the repositories through the tag `v1`, see README.md.
