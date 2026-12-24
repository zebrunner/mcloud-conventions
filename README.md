# MCloud conventions

The shared conventions, files and checks of the Zebrunner MCloud repositories: [appium](https://github.com/zebrunner/appium), [mcloud-android-connector](https://github.com/zebrunner/mcloud-android-connector), [mcloud-ios-connector](https://github.com/zebrunner/mcloud-ios-connector), [mcloud-device](https://github.com/zebrunner/mcloud-device), [mcloud-grid](https://github.com/zebrunner/mcloud-grid), [mcloud-agent](https://github.com/zebrunner/mcloud-agent), [mcloud](https://github.com/zebrunner/mcloud), [mcloud-dummy](https://github.com/zebrunner/mcloud-dummy) and [mcloud-mdm](https://github.com/zebrunner/mcloud-mdm). The rules themselves are in [CONVENTIONS.md](CONVENTIONS.md).

## How it works

| Piece | What it does |
| --- | --- |
| the shared files | `CONVENTIONS.md`, `LICENSE`, `.shellcheckrc`, `.pymarkdown`, `tests/lib.sh`, `tests/lint.sh`, the debug mode and the logger of `shared/util/` with their tests; `shared/patch/curve_keygen.py` (the CURVE keys of STF), the terminal output `shared/patch/ui.sh` and the completion `shared/patch/completion.sh` of mcloud and mcloud-agent; `shared/tests/attest-macos.sh` of `make attest-macos` of the repositories with the macOS tests (mcloud, mcloud-agent); `shared/tests/release.sh`, `tests/release.sh` of `make release` of every repository ([The releases](#the-releases)); this repository uses them too |
| the shared blocks | the lines between `# >>> mcloud-conventions` and `# <<< mcloud-conventions` of `.editorconfig`, `.gitignore`, `tests/requirements-lint.txt` and `Makefile`, and between `[//]: <> (>>> mcloud-conventions)` and `[//]: <> (<<< mcloud-conventions)` of `AGENTS.md` (a `#` line is a heading in Markdown); the other lines are the project part of every repository |
| `sync/targets.yml` | which repository gets which files, and the paths of a repository (e.g. `files/util/` of appium) |
| `sync/sync.py` | applies the files and blocks to a repository, writes `.mcloud-conventions` (their checksums) and opens or updates the pull request `mcloud-conventions-sync` into its `develop`; a file removed from `sync/targets.yml` is removed from the repository while it is the synced one (a changed one and a block stay, the project's now), the pull request of a repository that is up to date is closed, the same files are not pushed again |
| `.github/workflows/sync.yml` | runs the sync as the GitHub App `mcloud-conventions-sync` on every merge into `main` (and by hand: Actions, Sync, Run workflow) |
| `.mcloud-conventions` | in every repository: the checksums of its shared files and blocks; `make lint` fails when one of them is changed there |
| `.github/workflows/lint.yml` | the reusable `lint` job of the repositories: `uses: zebrunner/mcloud-conventions/.github/workflows/lint.yml@v1`; it skips its steps on the code that passed it before, see [The tested trees](#the-tested-trees) |
| `.github/workflows/private-values.yml` | the reusable `private-values` job of the repositories: no private value of the farms (an address, a host, a serial of a device, ...) in the files, the commits and the pull request, `uses: zebrunner/mcloud-conventions/.github/workflows/private-values.yml@v1`, see [The private values](#the-private-values) |
| `.github/actions/ecr-public-login` | the login of the jobs that pull from public.ecr.aws: `uses: zebrunner/mcloud-conventions/.github/actions/ecr-public-login@v1`, see [The login to public.ecr.aws](#the-login-to-publicecraws) |
| `.github/actions/tested-tree` | the jobs of the tests skip their steps on the code that passed them before (a merge of an up to date pull request, a release, a change of the documentation only): `uses: zebrunner/mcloud-conventions/.github/actions/tested-tree@v1`, see [The tested trees](#the-tested-trees) |
| `.github/workflows/docker-publish.yml` | the reusable `publish` job of the images: the image of a merge into `develop` that changes what goes into it (see [The skipped builds](#the-skipped-builds), with `.github/scripts/docker_context.py`) and of every release to public.ecr.aws, `uses: zebrunner/mcloud-conventions/.github/workflows/docker-publish.yml@v1`, with the push role of the repository, see [The push to public.ecr.aws](#the-push-to-publicecraws); it sets the page of the image in the ECR Public Gallery too, see [The gallery](#the-gallery) |
| `.github/workflows/release.yml` | the reusable `release` job of the repositories: the GitHub release of a tag of git, `uses: zebrunner/mcloud-conventions/.github/workflows/release.yml@v1`, see [The releases](#the-releases) |
| `.github/workflows/macos-gate.yml` | the reusable `macos-gate` job of the repositories with the macOS tests: are they attested on the Mac of a maintainer (`make attest-macos`), or covered in a merge group, so that the macOS runner is skipped, `uses: zebrunner/mcloud-conventions/.github/workflows/macos-gate.yml@v1`, see [The macOS tests](#the-macos-tests) |

## Change a convention or a shared file

1. Open a pull request here: CI runs the checks of this repository and `sync-preview` shows the changes the sync would make in every repository.
2. Merge it: the sync opens (or updates) a pull request in every repository it changes, their CI checks the change there.
3. Review and merge those pull requests.

A change of `.github/workflows/lint.yml`, `.github/workflows/private-values.yml`, `.github/workflows/docker-publish.yml`, `.github/workflows/release.yml`, `.github/workflows/macos-gate.yml` or of `.github/actions/` reaches the repositories through the tag `v1`: move it to the new commit after the merge (`git tag -f v1 && git push -f origin v1`) when the change is compatible, an incompatible change gets `v2` and the repositories switch to it.

## The login to public.ecr.aws

The anonymous pulls of public.ecr.aws are limited to 1 per second per IP, and the runners of GitHub share their IPs with other users: the docker jobs failed with `429 Too Many Requests`. The authenticated pulls are counted per AWS account, 10 per second. The action `ecr-public-login` logs docker in with an IAM role of the AWS account `659932254483` through GitHub OIDC, no key is kept in GitHub; a job without an OIDC token (a pull request from a fork or of Dependabot) or with a failed login goes on with anonymous pulls. The `ecr-public-login` job of CI checks the action.

The AWS side, IAM in the console:

1. Identity providers, Add provider: OpenID Connect, URL `https://token.actions.githubusercontent.com`, audience `sts.amazonaws.com`.
2. Policies, Create policy `ecr-public-pull`: `ecr-public:GetAuthorizationToken` and `sts:GetServiceBearerToken` on `*`, nothing else, so the role can only pull the public images.
3. Roles, Create role `github-actions-ecr-public-pull`: Web identity, the provider above, audience `sts.amazonaws.com`, GitHub organization `zebrunner`, the policy `ecr-public-pull`.
4. The role, Trust relationships, Edit trust policy: `token.actions.githubusercontent.com:sub` allows both `repo:zebrunner/*` and `repo:zebrunner@59013197/*`. GitHub gives some repositories (mcloud-conventions, mcloud-ios-connector, mcloud-dummy, mcloud-mdm) the immutable subject with the ids of the organization and the repository, `repo:zebrunner@59013197/mcloud-conventions@1419980015:...`; `gh api repos/zebrunner/<repository>/actions/oidc/customization/sub` shows the prefix of a repository.

Its ARN is the default `role` of the action; another role is given with `with: role: <ARN>`.

## The push to public.ecr.aws

The `publish` job of the images (`.github/workflows/docker-publish.yml`) runs after all the other jobs of CI of a merge into `develop`: each platform of `PLATFORMS` of the `Makefile` of the repository is built by `make push` on a runner of its own (`linux/amd64` on `ubuntu-latest`, `linux/arm64` on `ubuntu-24.04-arm`, free for the public repositories, another platform with QEMU) and pushed by digest, with the cache of GitHub Actions per platform (`PUSH_OUTPUT` and `PUSH_CACHE` of CONVENTIONS.md#makefile; a `Makefile` without `PUSH_OUTPUT` fails the job). The platforms are merged into the only image of `develop`, `public.ecr.aws/zebrunner/<repository>:develop-latest` (`<version>-develop-latest` in a repository that still has the file `VERSION`, `<version>` its content, CONVENTIONS.md#versions), only while the commit is the head of `develop`: the merges of a repository run one at a time, a slower run of an older commit does not take the tag back (retried for up to 150 s: ECR Public serves a manifest just pushed seconds later). The commit is in the image: `make push` builds it with `VERSION=develop-<sha>` (`<version>-develop-<sha>` with `VERSION`; `<sha>` the first 7 characters of the commit), its label `org.opencontainers.image.version`; a merge that does not change what goes into the image keeps the image of before ([The skipped builds](#the-skipped-builds)). Then the job deletes the earlier images of `develop` from the repository: its other tags (`develop-<sha>` and `<version>-develop-<sha>` of before; with `VERSION` also `<version>-develop-latest` of another version, without it the `<version>-develop-latest` tags of before the migration stay, see [Migrate a repository](#migrate-a-repository)), the untagged indexes (a moved tag leaves its index) and the untagged manifests pushed a day ago that no tagged index references (the platforms of a build that runs now are not merged yet). The releases and the other tags are never deleted (the old ones of before are deleted by hand), a failed deletion is a warning of the job. The pull requests do not push anything. A tag of git is a release ([The releases](#the-releases)): the image is `public.ecr.aws/zebrunner/<repository>:<version>`, the tag must be a version greater than the releases before (`VERSION` with `VERSION`) on a commit of `main`, no latest tag is moved, nothing is deleted and an image of the version that is published already fails the job (never overwritten).

Every repository of an image pushes with a role of its own, `github-actions-ecr-push-<repository>`: its trust policy takes only the jobs of this workflow at `v1` run for the `develop` branch or a tag of that repository (only the maintainers create the tags, [The releases](#the-releases)), and its policy allows the push to the repository of its image and the deletion of its images only (the workflow deletes only the earlier images of `develop`; IAM cannot limit the deletion to some tags, the trust of the workflow at `v1` does). A job of another workflow (a copy of this one included), of another branch or of another repository is refused, and a repository cannot push the image of another one. The workflow derives the ARN from the name of the repository (`with: role: <ARN>` gives another one).

The AWS side (the account `659932254483`), with the provider of [The login to public.ecr.aws](#the-login-to-publicecraws); the claims of GitHub other than `sub` are condition keys of AWS STS for the trust policies (`job_workflow_ref`, `repository_id`, `repository_owner_id`, `ref`):

1. ECR Public (us-east-1), Repositories: every image has its repository, named as the GitHub repository (e.g. `mcloud-dummy`, without `zebrunner/`: it is the alias of the registry, `public.ecr.aws/zebrunner/<repository>`); a push to a missing one fails, create it first.
2. IAM, Roles, Create role `github-actions-ecr-push-<repository>` (Custom trust policy) with the trust policy below: `<id>` is the id of the GitHub repository (`gh api repos/zebrunner/<repository> --jq .id`), `59013197` the id of the organization. Both forms of the subject are allowed: GitHub gives some repositories the immutable one with the ids (see the pull role). `job_workflow_ref` is this workflow at the tag `v1`; `v2` is another trust policy (the change of the trust comes first). The branch and the tags are `StringLike` (`*` of a tag), the rest `StringEquals`.

   ```json
   {
     "Version": "2012-10-17",
     "Statement": [
       {
         "Effect": "Allow",
         "Principal": {"Federated": "arn:aws:iam::659932254483:oidc-provider/token.actions.githubusercontent.com"},
         "Action": "sts:AssumeRoleWithWebIdentity",
         "Condition": {
           "StringEquals": {
             "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
             "token.actions.githubusercontent.com:repository_id": "<id>",
             "token.actions.githubusercontent.com:repository_owner_id": "59013197",
             "token.actions.githubusercontent.com:job_workflow_ref": "zebrunner/mcloud-conventions/.github/workflows/docker-publish.yml@refs/tags/v1"
           },
           "StringLike": {
             "token.actions.githubusercontent.com:sub": [
               "repo:zebrunner/<repository>:ref:refs/heads/develop",
               "repo:zebrunner@59013197/<repository>@<id>:ref:refs/heads/develop",
               "repo:zebrunner/<repository>:ref:refs/tags/*",
               "repo:zebrunner@59013197/<repository>@<id>:ref:refs/tags/*"
             ],
             "token.actions.githubusercontent.com:ref": ["refs/heads/develop", "refs/tags/*"]
           }
         }
       }
     ]
   }
   ```

3. The role, Permissions, Create inline policy `ecr-push-<repository>`, JSON: the token of ECR Public, the push to the repository of the image, the deletion of its earlier images and its page in the gallery ([The gallery](#the-gallery)), nothing else.

   ```json
   {
     "Version": "2012-10-17",
     "Statement": [
       {
         "Effect": "Allow",
         "Action": ["ecr-public:GetAuthorizationToken", "sts:GetServiceBearerToken"],
         "Resource": "*"
       },
       {
         "Effect": "Allow",
         "Action": [
           "ecr-public:BatchCheckLayerAvailability",
           "ecr-public:InitiateLayerUpload",
           "ecr-public:UploadLayerPart",
           "ecr-public:CompleteLayerUpload",
           "ecr-public:PutImage",
           "ecr-public:DescribeImages",
           "ecr-public:BatchDeleteImage",
           "ecr-public:PutRepositoryCatalogData"
         ],
         "Resource": "arn:aws:ecr-public::659932254483:repository/<repository>"
       }
     ]
   }
   ```

4. Here, Settings, Rules, Rulesets, New tag ruleset: the tags `v*`, Restrict updates and Restrict deletions, the maintainers in the bypass list. The tag `v1` decides what the roles trust, so only the maintainers move it.

The shared role `github-actions-ecr-public-push` of before (one trust policy and one policy `ecr-public-push` for all the repositories) is removed: every repository pushes with its own role only, there is no fallback.

## The skipped builds

The `publish` job of a merge into `develop` builds the image only when what goes into it changed since the image of `develop-latest` (`<version>-develop-latest` with `VERSION`): a merge of the documentation, of the tests, of the workflows or of a shared file that the image does not take, or a merge that brings an earlier tree back, keeps the image and its digest, and the hosts on `develop-latest` pull nothing new.

1. The `prepare` job computes the key of the inputs of the image, the git hash of: the tracked files of the build context (mode, blob, path): the files that `Dockerfile.dockerignore` or else `.dockerignore` does not exclude, matched as BuildKit matches them (`.github/scripts/docker_context.py`: `*`, `?`, `[...]`, `**`, the exceptions `!`), and the `Dockerfile`; the commands of `make push` of all the platforms of `PLATFORMS` (`make -n push` with the version label of no commit: the build arguments, the target, the platforms, `VERSION`); the blobs of `docker-publish.yml` and of the script at the commit of the workflow (`job.workflow_sha`: a move of `v1` that changes them builds every image again, a move that does not keeps them).
2. The `publish` job merges the platforms of a branch into an index (of one platform too) with the annotations `com.zebrunner.mcloud.inputs`, the key, and `org.opencontainers.image.revision`, the commit.
3. When the index of `develop-latest` has the key of the commit (`docker buildx imagetools inspect --raw`, no login), the build, the merge and the deletion of the earlier images are skipped: a notice and the job summary name the commit of the image. The page of the gallery is set as after a build, while the commit is the head of the branch. The outputs of the workflow: `image` is the latest tag, `latest` is `true` and `skipped` is `true`.
4. The latest tag stays the image of the commit that changed the inputs last: its version label `org.opencontainers.image.version` is `develop-<sha>` (`<version>-develop-<sha>`) of that commit, the annotation `org.opencontainers.image.revision` of the index names it.

A release (a tag of git) is always built. The image is built as before when the key is not known (e.g. a `.dockerignore` that BuildKit refuses: a warning), when the latest tag is missing (the first run after the migration of a repository, a new `VERSION`), not read (an error of the registry) or has no key (an image of before), in a manual or a scheduled run of the caller (when its `publish` job runs on them) and in a re-run: Re-run all jobs of the run of the head of `develop` builds the same inputs again (e.g. for a new base image). The `publish` jobs of a branch run one at a time: when the latest tag moved to other inputs after the check of a run that skipped the build (a slower run of an older commit), that run fails, and Re-run all jobs builds its image.

The key does not cover what the build downloads (the base images by tag, the packages without a lock): they come with the next change of the inputs or with a re-run. Every file of the build context is in the key, also the ones that the `Dockerfile` does not copy: a shared file in the context (e.g. `.mcloud-conventions`, which every sync changes, `.editorconfig`, `Makefile`) builds the image again; `.dockerignore` excludes them (CONVENTIONS.md#dockerfile).

## The gallery

The page of an image in the ECR Public Gallery (`https://gallery.ecr.aws/zebrunner/<repository>`) is kept in its repository, in `.github/gallery/`:

| File | The field of the page | Limit |
| --- | --- | --- |
| `description.txt` | the short description, also in the search of the gallery; required | 1024 characters |
| `about.md` | About, Markdown | 25600 characters |
| `usage.md` | Usage, Markdown | 25600 characters |

The architectures and the operating systems of the page are the badges of `PLATFORMS` of the `Makefile` (`linux/amd64` is `x86-64` and `Linux`, `linux/arm64` is `ARM 64`, `linux/arm/*` is `ARM`, `linux/386` is `x86`; the others have no badge), so they are always those of the image. The `publish` job of a merge into `develop` checks the files before the push and sets the page (`ecr-public:PutRepositoryCatalogData` of the push role) together with `develop-latest`, only from the head of `develop`; a release does not change it. A missing or an empty field clears it on the page; a repository without `.github/gallery/` keeps its page as it is. The image is published before the page, so a failed update is a warning of the job, not a failure. `make lint` checks the files too (the shared `tests/lint.sh`), and they are public: no private values in them (CONVENTIONS.md#private-values). The logo of a page is shown for the verified accounts only, the account is not verified: there is no logo.

## The releases

A release (CONVENTIONS.md#versions) is a tag of git `<version>` on a commit of `main`, `X.Y` or `X.Y.Z` (e.g. `3.2`, `3.2.1`): the version is the tag, no file keeps it. CI of the tag runs all the checks, then the `publish` job pushes the image `<version>` ([The push to public.ecr.aws](#the-push-to-publicecraws)) and the `release` job (`.github/workflows/release.yml`) creates the GitHub release: the title is the tag, the notes are the image and the notes of the pull requests merged since the release before (generated by GitHub), and it becomes the latest release (`--latest`). Both jobs check the tag: `X.Y` or `X.Y.Z`; greater than the latest release of the repository (the numbers are compared, `3.10` is after `3.9`, `3.2.0` is `3.2`; the release of the tag itself is left out), so a typo or a way back fails; its commit on `main` (`identical` or `behind` of the compare with `main`). They change nothing that exists: a published image of the version or its release fails them, a fix is a new version. A failed `release` job after a published image is run again alone (Re-run failed jobs): a new run of the whole workflow fails on the published image.

A release of a repository is a GitHub release of a tag `X.Y` or `X.Y.Z`, and its latest release is the one GitHub marks Latest (not a draft, not a prerelease; `latestRelease` of the GraphQL API, `releases/latest` of the REST API): the workflows, `make release` and the hooks of the pins (`tests/release_pins.sh`) take it, and the `release` job marks every new release Latest. A tag without a GitHub release is not a release, nor an older release of higher numbers of an earlier numbering that is not the latest one (e.g. `3.5.1` of 2019 in mcloud-grid, before its `2.0`): they are not compared and not pinned, their tags stay as they are, only a new release cannot take their version (`make release` refuses a version that is a tag of `origin`). The prereleases are not used. When the latest release is wrong (e.g. after a release by hand), a maintainer sets the right one: the release, Edit, Set as the latest release.

A repository that still has the file `VERSION` (not migrated yet) releases the model of before: the tag must be the content of `VERSION`, the tags before it are not compared, the image of `develop` is `<version>-develop-latest`.

`make release VERSION=<version>` (`tests/release.sh`, synced from `shared/tests/release.sh` into every repository; the target `release` of the project part of the `Makefile`, CONVENTIONS.md#makefile) prepares the pull request of a release; it merges and tags nothing:

1. It checks the version: `X.Y` or `X.Y.Z`, greater than the latest release of the repository (the comparison of the workflows) and not a tag of `origin` yet; `develop` has no `VERSION`; `origin` has no branch `release-<version>` yet.
2. It makes the branch `release-<version>` of `origin/develop` in a temporary worktree (the checkout is not changed) and merges `origin/main` into it: `main` has the pins of the releases before, which `develop` never gets. The conflicts take the side of `develop` (they are listed; `develop` and the pins are all that `main` gets), the hook pins the files again.
3. It runs the hook of the project, `tests/release_pins.sh <version>`, when the repository has it (an executable, run at the top of the worktree): mcloud, mcloud-agent and mcloud-device pin the images they take to their released versions there (and fail when one is not published). The hook commits its changes, or the script commits what it leaves (`chore(release): pin the images of <version>`); a failed hook pushes nothing.
4. It pushes the branch and opens the pull request `release: <version>` into `main`; a branch without a commit that `main` does not have is refused (nothing to release: tag `main` itself when it is not released).
5. It prints the next steps: when CI of the pull request passed, `gh pr merge <number> --merge` (`gh pr merge <number>` when `main` has a merge queue: [The merge queue](#the-merge-queue)), then the tag on the merge commit, `git fetch origin && git tag <version> origin/main && git push origin <version>`; in mcloud and mcloud-agent `make attest-macos REF=<version>` when the macOS tests of the tag wait for the runner ([The macOS tests](#the-macos-tests)).

A repository without pins releases the tree of `develop` (the merge commit has it when `main` has nothing else), so the records of the tested trees of `develop` cover the pull request and the tag; the pins make a new tree, tested in the pull request.

In every repository, Settings, Rules, Rulesets, New tag ruleset `Protect release tags`: all the tags (`~ALL`), Restrict creations, Restrict updates and Restrict deletions, the maintainers in the bypass list. The push roles trust the tags of the repository, so only the maintainers create them.

### Migrate a repository

A repository moves to the model without `VERSION` on its own, the others keep theirs (the workflows at `v1` take both):

1. One pull request into `develop`:
   - delete `VERSION` (`tests/lint_project.sh` stays: without the file the `version` section of `make lint` passes);
   - `develop-latest` instead of `<version>-develop-latest` wherever the repository takes its own image of `develop` or the one of a migrated repository (the pins, the Dockerfiles, the compose files, the workflows, the README and `.github/gallery/`); the images of the repositories not migrated yet keep their `<version>-develop-latest`;
   - the README and the examples take `<version>` instead of the number of a release;
   - the instructions of the release in work and of the change of `VERSION` after a release are removed, a release is `make release`;
   - the target `release` in the project part of the `Makefile`: `release: ## the pull request of a release into main: make release VERSION=<X.Y or X.Y.Z>` with the recipe `tests/release.sh "$(VERSION)"` (`tests/release.sh` comes with the sync);
   - mcloud, mcloud-agent, mcloud-device: the hook `tests/release_pins.sh`, the pull requests into `develop` that set and take back the pins are gone.
2. Its merge builds `develop-latest` (the first run finds no image of that name) and leaves `<version>-develop-latest` as it is: the hosts and the repositories that take it keep working, and move to `develop-latest` in their own time.
3. When nothing takes `<version>-develop-latest` anymore, a maintainer deletes it by hand (the push role of the workflow cannot be assumed outside of it): in the console of ECR Public (us-east-1), the repository, the tag, Delete; or `aws ecr-public batch-delete-image --region us-east-1 --repository-name <repository> --image-ids imageTag=<version>-develop-latest` with the credentials of an administrator. The next `publish` of `develop` deletes the platforms that no tagged image references any more.
4. The next release is `make release VERSION=<version>`, greater than the last release of `VERSION`.

## The tested trees

A merge commit of a pull request that is up to date with its base has the code the pull request tested, and a release (`develop` merged into `main`, then the tag) has the code of `develop`; a change of the documentation only does not change the code either. The jobs of the tests do not run their tests again on such code (CONVENTIONS.md#yaml-and-github-actions):

1. The key of the code is the git hash of the list of the files of the checkout (mode, blob, path), without the files of the patterns of `.github/tested-tree-ignore` of the repository: the documentation, only `**/*.md`, `docs/**`, `LICENSE` and `.github/gallery/**`, and no file of `tests/` (`make lint` checks both). Without the file every file is a part of the key. The workflows are a part of it too, the reusable ones of mcloud-conventions (`@v1`) are not.
2. A job of the tests that passed records the key: the step `uses: zebrunner/mcloud-conventions/.github/actions/tested-tree@v1` with `mode: record` uploads the artifact `tested-tree-<job>-<key>` (`<job>` in lower case letters, digits and dashes, e.g. `tests-macos-latest`; a few bytes: the job, the key, the commit and the run; kept as long as the artifacts of the repository, 90 days by default).
3. The first step of the job after the checkout (`mode: check`, the default) looks for the artifacts of the key of all the jobs of its input `jobs` (`gh api repos/<owner>/<repo>/actions/artifacts?name=...`, `permissions: actions: read`): only the ones of the runs of this repository count (the head repository of the run, not a fork), the expired ones do not. When every job has one, the output is `tested=true` with a notice and the run in the job summary, and the steps of the tests and of their reports are skipped: the job passes in seconds and stays a required check.
4. A run of a merge group (`merge_group`, [The merge queue](#the-merge-queue)) checks and records like the one of a pull request: the push of the merge is the commit of the group, so its jobs find the records of the group. A scheduled run and a manual one (Actions, Run workflow) test everything; an error of the API is a warning, and the tests run. A Re-run of a run that skipped the tests skips them again: run the workflow by hand to test the same code again. Re-run all jobs deletes the artifacts of the run, its own records too, so its jobs that passed test again; Re-run job (`gh run rerun <run> --job <job id>`, the job and the jobs after it) keeps the artifacts of the earlier attempts, and those jobs find their records and skip.

The `lint` job takes the records too (the record `lint`): its key is every file of the checkout (`whole-tree: true`, the documentation too: the lint checks it) with the salt of what the lint takes from outside of the checkout: the blob of `lint.yml` at the commit of the workflow (`job.workflow_sha`; the tested-tree action comes from that commit too), the image of the runner (`ImageOS`, e.g. `ubuntu24`) and the input `java-version`. A change of `lint.yml` that reaches a repository (the tag `v1` moved) lints its code again, a move of `v1` that does not change `lint.yml` does not; the linters are pinned in `tests/requirements-lint.txt`, a part of the key. The weekly updates of the image (the same OS, e.g. its Maven) and the unpinned dependencies of the linters are not in the salt: a scheduled or a manual run lints everything.

`private-values`, `publish` (it skips the build of an image of the same inputs itself, see [The skipped builds](#the-skipped-builds)) and `release` always run. What the key does not cover is the same for every run of the code: the pinned images and packages of the repository are in it; the images of the other repositories that the end to end tests of mcloud take (`develop-latest`) are not, their scheduled run tests them every night. The macOS tests of mcloud and mcloud-agent take the records too: their `changes` job leaves `macos-latest` out of the matrix when the record of `tests (macos-latest)` is found, like an attestation (see [The macOS tests](#the-macos-tests)).

## The macOS tests

`zebrunner.sh` of mcloud and mcloud-agent runs on macOS hosts too, so their CI runs the tests on `macos-latest` besides Linux. GitHub often gives no macOS runner in time: the job is cancelled after 15 minutes (`The job was not acquired by Runner`), and a tag gets no release. The Mac of a maintainer replaces the runner:

1. `make attest-macos` runs `make lint test` of a pushed commit on the Mac; when both pass it sets the commit status `tests (macos-local)` = `success` of the commit (`gh api repos/<owner>/<repo>/statuses/<sha>`, `gh` logged in as the attester). The description of the status is `tree <tree of the commit>, macOS <version>, bash <version>, <n> tests (<m> skipped)`; the logs stay on the Mac (the logs of a public repository are public). The commit:
   - `make attest-macos`: HEAD of the checkout, on a branch of `origin` and without a local change (no untracked file either), else it stops;
   - `make attest-macos PR=<number>`: the head of the pull request, in a temporary worktree (the checkout may have changes); it stops when the pull request is behind its base (merge the base into it first: the run of a pull request tests its merge commit, the gate takes it only with the tree of the head);
   - `make attest-macos REF=<ref>`: a branch of `origin`, a tag or a commit on one of them, in a temporary worktree.

   A missing `.venv` is made with the newest `python3.<minor>` of `PATH` (the linters of mcloud-agent need a newer one than the `python3` of macOS). A tree attested before by the same login is not tested again: its status (the same description) is set on the commit, when it is on a parent of the commit (a merge of a pull request, a release) or on the commit that this Mac attested for the tree (`~/.cache/mcloud-attest/<owner>/<repo>/<tree>`, `ATTEST_CACHE_DIR`; e.g. a revert of a release in work); `ATTEST_RETEST=true` tests it again. Then the runs of CI of the commit whose `tests (macos-latest)` waits for the runner or was cancelled are cancelled, and their job `macos-gate` runs again with the jobs after it (`POST repos/<owner>/<repo>/actions/jobs/<job id>/rerun`, Re-run job), so that it takes the status (`ATTEST_RERUN=false` leaves them as they are): the Linux tests of the run find their records of the attempt before and skip, which Re-run all jobs would delete ([The tested trees](#the-tested-trees)); a macOS runner that already runs the tests is left alone, a failure of the tests on the runner is only reported.
2. The `macos-gate` job (`.github/workflows/macos-gate.yml`, on Linux) counts the latest status `tests (macos-local)` of an attester when it names the tree of the commit; a status of another login is ignored. The attesters are the GitHub logins of the secret `MCLOUD_MACOS_ATTESTERS` of the repository (separated by spaces, commas or new lines), kept out of the files and the logs like the private values: `gh secret set MCLOUD_MACOS_ATTESTERS -R zebrunner/<repository> --body "<login>"`; the Dependabot secret of the same name for the pull requests of Dependabot (`gh secret set MCLOUD_MACOS_ATTESTERS -R zebrunner/<repository> --app dependabot --body "<login>"`); without it (a pull request of a fork gets no secret) nothing is attested. It checks the commit of the run and, for a merge, its second parent when the trees are the same: the head of a pull request up to date with its base (the run of a pull request is its merge commit), or `develop` merged into `main` and tagged as a release. Its output is `attested=true` or `false`; an error of the API is a warning and `false`.
3. With `attested=true`, or with the record of `tests (macos-latest)` of the code ([The tested trees](#the-tested-trees)), the `changes` job leaves `macos-latest` out of the matrix of `tests`: `tests (macos-latest)` does not run. Otherwise the runner runs the tests as before (a pull request without a file of the macOS tests runs none).
4. The `macos` job is the verdict: it passes when the tests are attested, passed on this code before (the record), not needed, or passed on the runner. The `release` job needs it and `tests` (the Linux tests stay required).
5. A merge group ([The merge queue](#the-merge-queue)) is covered without the runner by a commit with the same files of the macOS tests. `.github/macos-paths` of the repository lists them: extended regular expressions matched from the start of a path, one a line, `#` comments; the `changes` job of a pull request reads it too. `macos-gate` takes the parents of the commit of the group (its base: the head of the branch or of the group before it in the queue; with a merge commit, the head of the pull request too) and the head of the pull request (`pulls/<number>` of the ref `gh-readonly-queue/<base>/pr-<number>-<sha>`), keeps the ones whose diff with the group changes no file of the list, and gives `attested=true` when one of them is attested (`tests (macos-local)` naming its own tree) or has the record of `tests (macos-latest)`. The diff is the one of the trees, so a group of several pull requests and any merge method are covered the same way. Then `macos-gate` records `tests (macos-latest)` for the code of the group: the record means that the macOS tests passed on this code or on a code with the same files of the macOS tests; the push of the merge (the same commit) and the next groups (their base) find it. Otherwise the macOS runner runs the tests of the group, and its record covers the push. An error is a warning and the runner runs; without `.github/macos-paths` only the attestation of the commit of the group (or of its second parent with the same tree) counts.

A pull request that changes a file of the macOS tests: `make attest-macos PR=<number>` before `gh pr merge`, so that its group is covered when the base changes none of them. The first group after the adoption of the queue takes the head of its base: it is covered by its record (the push ran the macOS runner) or by `make attest-macos REF=develop`.

A release: attest the head of `develop` before the merge into `main` (the merge commit has its tree when `main` has nothing else; with the pins of `tests/release_pins.sh` the pull request has a tree of its own: `make attest-macos PR=<number>`), then push the tag (`make attest-macos REF=<version>` copies the status of the tree to the tag); in a repository that still has `VERSION`, after the merge of the release in work (its tree attested in its pull request) `make attest-macos` sets the status of the head of `develop` without the tests. A run that started before the attestation (e.g. its `tests (macos-latest)` was cancelled) takes it after Re-run job of `macos-gate`, which `make attest-macos` does: Re-run failed jobs does not run the passed `macos-gate` again, so its `attested=false` stays and the macOS runner is asked for again, and Re-run all jobs runs the Linux tests again.

The attestation is `make lint test` of the Mac: what the macOS runner does besides them (e.g. the test of the user of the simulators and the build of `usbmuxd_watch` of mcloud-agent) is not run.

## The merge queue

A pull request merged while behind its base makes a new tree: its push tests everything again and, in mcloud and mcloud-agent, asks for the macOS runner, which GitHub often does not give. The merge queue of the base (`develop`, `main` for a release) tests the merge with the latest base (and the pull requests before it in the queue) once, before the merge; the push of the base is the same commit, so its jobs find the records of the group ([The tested trees](#the-tested-trees)) and skip their tests.

1. Every workflow with a required check runs on `merge_group` too, and every required check runs there (a check that does not report keeps the group waiting until the timeout of the queue, then it fails); a job of the pull requests only (`if: github.event_name == 'pull_request'`, e.g. `sync-preview`) is not a required check:

   ```yaml
   on:
     push:
       branches: [develop, main]
       tags: ["[0-9]*"]
     pull_request:
       branches: [develop, main]
     merge_group:
       types: [checks_requested]
       branches: [develop, main]
     workflow_dispatch:
   ```

   The `concurrency` stays: a group has its own ref, `gh-readonly-queue/<base>/pr-<number>-<sha>`. The reusable workflows and actions of `@v1` take `merge_group` as they are: `private-values` checks the files (the commits, the branch and the description were checked in the pull request), the tested-tree action checks and records, `publish` and `release` run on a push only.
2. mcloud and mcloud-agent: the regular expressions of the files of the macOS tests move from the `changes` job to `.github/macos-paths` ([The macOS tests](#the-macos-tests)), the step `The OS of the tests` reads it:

   ```bash
   # the files of the macOS tests (.github/macos-paths, README.md#the-macos-tests of mcloud-conventions)
   paths="$(sed -E 's/#.*//; s/[[:space:]]+//g; /^$/d' .github/macos-paths | paste -sd '|' -)"
   if [[ -n "$paths" ]] && ! grep -qE "^(${paths})" <<< "$files"; then
   ```

   The rest of `changes`, `macos-gate` (no new permission: the records are public artifacts), `tests` and the verdict `macos` stay as they are: `attested=true` of a covered group leaves `macos-latest` out and passes `macos`; a group is never "not needed", it is covered or tested.
3. Then the rulesets of `develop` and `main`: Require merge queue, the merge method Merge commit (the merges and the releases are merge commits), Only merge non-failing pull requests; the required checks stay the same.

A pull request is merged with `gh pr merge <number>`, without `--merge` (the queue has its method) and without `--delete-branch` (gh refuses it with a queue; the setting Automatically delete head branches deletes the branch after the merge): when the required checks of the pull request passed, it enters the queue, otherwise auto-merge is enabled and it enters when they pass. A failed group removes the pull request from the queue, and so does a push to it: `gh pr merge <number>` again. `--admin` merges without the queue, and the push tests the new tree again.

A release: the pull request of `make release` into `main` ([The releases](#the-releases)), `gh pr merge <number>` (`--merge` when `main` has no queue); the group of `main` has the tree of the pull request when `main` has nothing else, so its records (and the attestation of the head of `develop` when there are no pins) cover it. After the merge, the tag on the merge commit: `git fetch origin && git tag <version> origin/main && git push origin <version>` (`tag="$(git show origin/main:VERSION)"` in a repository that still has `VERSION`); its run finds the records of the group.

## The private values

The repositories are public: the addresses, the host names, the serials and udids of the devices, the locations and the other values of the real farms stay out of their files, commits and pull requests; the tests and the examples take placeholders (CONVENTIONS.md#private-values). The `private-values` job checks it on every pull request and push:

- the list of the private values is the secret `MCLOUD_PRIVATE_PATTERNS` of the repository: an extended regular expression of `grep -E` per line, the empty lines and the lines of `#` are skipped; it is kept out of every repository, its owners set it with `gh secret set MCLOUD_PRIVATE_PATTERNS -R zebrunner/<repository> < <the list>` (an organization secret, by an owner of the organization, replaces them);
- it checks the files of the commit (`git grep`), and in a pull request the messages of its commits, its branch, its title and its description;
- it names the place only (the file and the line, the commit, the title, ...) and masks every line of the list, never the value: the logs of the public repositories are public too;
- without the list (a pull request of a fork or of Dependabot gets no secret) it only gives a notice.

A merged commit keeps its message: amend it (`git commit --amend`, `git rebase -i`) before the merge.

## The access of the sync

The sync pushes to the other repositories, so it acts as a GitHub App: the workflow gets a token of the App installation for an hour, the App is not bound to a person, and its pull requests run the CI of the repositories.

1. Create the App: the organization Settings, Developer settings, GitHub Apps, New GitHub App:
   - name: `mcloud-conventions-sync`, homepage: `https://github.com/zebrunner/mcloud-conventions`;
   - Webhook: off (clear Active);
   - Repository permissions: Contents: Read and write, Pull requests: Read and write (Metadata: Read-only comes with them);
   - Where can this GitHub App be installed: Only on this account.
2. Generate a private key of the App (the `.pem` file is downloaded) and copy its App ID (the About of the App).
3. Install the App (Install App, zebrunner): Only select repositories, the repositories of `sync/targets.yml`.
4. Here, Settings, Secrets and variables, Actions: the variable `CONVENTIONS_SYNC_APP_ID` with the App ID and the secret `CONVENTIONS_SYNC_APP_PRIVATE_KEY` with the content of the `.pem` file:

   ```bash
   gh variable set CONVENTIONS_SYNC_APP_ID -R zebrunner/mcloud-conventions --body "<App ID>"
   gh secret set CONVENTIONS_SYNC_APP_PRIVATE_KEY -R zebrunner/mcloud-conventions < mcloud-conventions-sync.private-key.pem
   ```

5. Run the Sync workflow (Actions, Sync, Run workflow): every repository is `up to date`.

A new repository of `sync/targets.yml` is added to the installation of the App (the organization Settings, GitHub Apps, mcloud-conventions-sync, Configure).

Without the App the sync takes the secret `CONVENTIONS_SYNC_TOKEN`: a fine-grained personal access token with the access to the repositories and the permissions Contents and Pull requests: Read and write. Without both the Sync workflow fails with a message, the rest works.

## Add a repository

1. In the repository: `.editorconfig`, `.gitignore`, `tests/requirements-lint.txt` and `Makefile` with the markers of the shared block, `tests/lint_project.sh`, the `lint` and `private-values` jobs of the reusable workflows, the secret `MCLOUD_PRIVATE_PATTERNS` ([The private values](#the-private-values)).
2. Here: the repository in `sync/targets.yml`; the App installed on it (Configure of the App in the organization Settings).
3. Run the Sync workflow: the pull request brings the shared files and `.mcloud-conventions`.

## Development

| Target | What it checks | Needs |
| --- | --- | --- |
| `make lint` | the shared `tests/lint.sh` with `tests/lint_project.sh` of this repository, ruff of the sync | Python 3; on macOS `brew install hadolint` |
| `make test` | `tests/sync_test.sh` (the sync with local repositories), the logger, the debug mode, the terminal output, the completion, the CURVE keys, `make attest-macos`, `make release`, the `version` section of `tests/lint.sh`, the scripts of the reusable workflows and of the tested-tree action | bash, Python 3 (PyYAML is installed into `.venv`, not the linters) |
| `make sync-preview` | the changes the sync would make in the repositories, nothing is pushed | Python 3 (PyYAML is installed into `.venv`), git |

`python3 sync/sync.py --repo zebrunner/appium --local zebrunner/appium=../appium` applies the shared files to a local checkout.

## License

[Apache License 2.0](LICENSE)
