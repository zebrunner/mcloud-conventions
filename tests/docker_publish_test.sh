#!/bin/bash
# Tests of the scripts of .github/workflows/docker-publish.yml, run with make, git, gh, docker, aws and sleep stubs: the
# tags and the platforms of the image from VERSION and the Makefile (a release of a tag of git), the catalog of the
# gallery from .github/gallery/, the commit of a release on main, the push role of the repository, the push of a
# platform by digest (make push), a release that is published already, the merge of the platforms (retried while ECR
# Public does not serve them yet, the latest tag of a branch is left to a newer commit), the page of the gallery, the
# deletion of the earlier images of the branch.
source "$(dirname "$0")/lib.sh"
cd "$REPO" || exit 1

python3 -c 'import yaml' 2> /dev/null || skip "requires python3 with PyYAML (tests/requirements-lint.txt)"
require_cmd jq

# the scripts of the steps: ${WORK}/<job>-<n>.sh
python3 - "$WORK" << 'EOF_PY'
import sys
import yaml

with open(".github/workflows/docker-publish.yml") as file:
    jobs = yaml.safe_load(file)["jobs"]
for job, name, script in [
    ("prepare", "The tags and the platforms of the image", "tags"),
    ("prepare", "The catalog of the gallery", "catalog"),
    ("prepare", "The commit of the release is on main", "main"),
    ("prepare", "The push role", "role"),
    ("build", "Build and push the image (make push)", "push"),
    ("publish", "The image of the release is new", "new"),
    ("publish", "Merge the platforms into the image", "merge"),
    ("publish", "The page of the gallery", "gallery"),
    ("publish", "Delete the earlier images of the branch", "cleanup"),
]:
    with open(f"{sys.argv[1]}/{script}.sh", "w") as out:
        out.write(next(step["run"] for step in jobs[job]["steps"] if step.get("name") == name))
EOF_PY

mkdir -p "${WORK}/bin"
record_stub sleep
# git ls-remote: the head of the branch is $HEAD_SHA
# shellcheck disable=SC2016
stub git 'printf "%s\trefs/heads/develop\n" "$HEAD_SHA"'
# gh api: the status $STATUS of the compare, fails without it
stub gh "(IFS='|'; echo \"gh|\$*\") >> '${WORK}/calls.log'
[[ -n \"\$STATUS\" ]] || { echo 'HTTP 404: Not Found' >&2; exit 1; }
echo \"\$STATUS\""
# docker: imagetools inspect finds the image with INSPECT=found, does not with INSPECT=missing, fails otherwise;
# imagetools create fails the first $FAILURES times (the count in ${WORK}/copies)
stub docker "(IFS='|'; echo \"docker|\$*\") >> '${WORK}/calls.log'
if [[ \"\$2|\$3\" == imagetools\|inspect ]]; then
  case \"\$INSPECT\" in
  found) echo \"Name: \$4\" ;;
  missing) echo \"ERROR: \$4: not found\" >&2; exit 1 ;;
  *) echo 'ERROR: unexpected status from HEAD request: 429 Too Many Requests' >&2; exit 1 ;;
  esac
  exit 0
fi
copies=\$(( \$(cat '${WORK}/copies' 2> /dev/null || echo 0) + 1 ))
echo \"\$copies\" > '${WORK}/copies'
if (( copies <= FAILURES )); then
  echo 'ERROR: content at https://public.ecr.aws/v2/zebrunner/x/manifests/sha256:0 not found: not found' >&2
  exit 1
fi"

# run <script> <env...>: runs the script of a step with the stubs and the variables of GitHub, its output and status;
# the output variables in ${WORK}/output
run() {
  local script="$1"
  shift
  reset_calls
  rm -f "${WORK}/copies"
  : > "${WORK}/output"
  env PATH="${WORK}/bin:${PATH}" FAILURES=0 HEAD_SHA=abc1234def GITHUB_SHA=abc1234def GITHUB_REF=refs/heads/develop \
    GITHUB_REF_NAME=develop GITHUB_REPOSITORY=zebrunner/x STATUS= INSPECT= GITHUB_OUTPUT="${WORK}/output" RUNNER_TEMP="${WORK}/runner" \
    "$@" bash -e "${WORK}/${script}.sh" 2>&1
}

# output <name>: an output variable of the last step
output() {
  sed -n "s/^$1=//p" "${WORK}/output"
}

# project <platforms> [new|old|none]: ${WORK}/project with VERSION and a Makefile whose make push takes PUSH_OUTPUT (new),
# does not (old, before the push by digest) or has no PLATFORMS (none)
# shellcheck disable=SC2016 # the variables of make
project() {
  rm -rf "${WORK}/project"
  mkdir -p "${WORK}/project"
  echo 3.1 > "${WORK}/project/VERSION"
  local platforms="PLATFORMS ?= $1" flags='--tag $(IMAGE_REPO):$(VERSION) --push'
  case "${2:-new}" in
  new) flags='$(PUSH_CACHE) $(PUSH_OUTPUT)' ;;
  none) platforms="" ;;
  esac
  {
    printf '%s\n' 'SHELL := /bin/bash' '.DEFAULT_GOAL := help' 'IMAGE_REPO ?= public.ecr.aws/zebrunner/x' \
      'VERSION ?= dev' "$platforms" 'PUSH_OUTPUT ?= --tag $(IMAGE_REPO):$(VERSION) --push' 'PUSH_CACHE ?='
    printf 'help:\n\t@echo help\npush:\n\t@[[ "$(VERSION)" != dev ]] || exit 1\n'
    printf '\tdocker buildx build --builder mcloud --platform $(PLATFORMS) --build-arg VERSION=$(VERSION) %s .\n' "$flags"
  } > "${WORK}/project/Makefile"
}

# tags <env...>: the step of the tags in ${WORK}/project
tags() {
  (cd "${WORK}/project" && run tags IMAGE_REPO= "$@")
}

section "the tags"
project linux/amd64,linux/arm64
out="$(tags)"
check "the step succeeds" "0" "$?"
check "the image is the latest tag" "public.ecr.aws/zebrunner/x:3.1-develop-latest" "$(output image)"
check "the repository of the image" "public.ecr.aws/zebrunner/x" "$(output image-repo)"
check "the tag of the build: the version label of the commit" "3.1-develop-abc1234" "$(output tag)"
check "the latest tag" "3.1-develop-latest" "$(output latest)"
tags IMAGE_REPO=registry.example.com/y > /dev/null
check "the input image-repo" "registry.example.com/y:3.1-develop-latest" "$(output image)"
out="$(tags GITHUB_REF=refs/pull/1/merge GITHUB_REF_NAME=1/merge)"
check "a pull request: the step fails" "1" "$?"
check_contains "a pull request: the error" \
  "::error title=docker-publish::refs/pull/1/merge is neither a tag of git nor a branch whose name can be a part of a docker tag" "$out"
out="$(tags GITHUB_REF=refs/heads/Feat GITHUB_REF_NAME=Feat)"
check "a branch that is not a part of a docker tag: the step fails" "1" "$?"
echo 3.1-rc > "${WORK}/project/VERSION"
out="$(tags)"
check "a VERSION that is not a release: the step fails" "1" "$?"
check_contains "a VERSION that is not a release: the error" "VERSION is the release in work, e.g. 3.1: '3.1-rc'" "$out"

section "the tags of a release"
project linux/amd64,linux/arm64
out="$(tags GITHUB_REF=refs/tags/3.1 GITHUB_REF_NAME=3.1)"
check "the step succeeds" "0" "$?"
check "the image of the version" "public.ecr.aws/zebrunner/x:3.1" "$(output image)"
check "the tag" "3.1" "$(output tag)"
check "no latest tag" "" "$(output latest)"
check_contains "the platforms" "linux/amd64,linux/arm64" "$(output platforms)"
out="$(tags GITHUB_REF=refs/tags/3.0 GITHUB_REF_NAME=3.0)"
check "a tag that is not VERSION: the step fails" "1" "$?"
check_contains "a tag that is not VERSION: the error" \
  "::error file=VERSION,title=docker-publish::the tag 3.0 is not the release in work of VERSION: '3.1'" "$out"
check "a tag that is not VERSION: no outputs" "" "$(cat "${WORK}/output")"
out="$(tags GITHUB_REF=refs/tags/v1 GITHUB_REF_NAME=v1)"
check "a tag that is not a version: the step fails" "1" "$?"
echo 3.1-rc > "${WORK}/project/VERSION"
out="$(tags GITHUB_REF=refs/tags/3.1-rc GITHUB_REF_NAME=3.1-rc)"
check "a tag of a VERSION that is not a release: the step fails" "1" "$?"
check_contains "a tag of a VERSION that is not a release: the error" "VERSION is the release in work, e.g. 3.1: '3.1-rc'" "$out"

# main <status of the compare>: the step of the commit of a release on main
main() {
  run main GITHUB_REF=refs/tags/3.1 GITHUB_REF_NAME=3.1 STATUS="$1"
}

section "the commit of a release on main"
out="$(main identical)"
check "the head of main: the step succeeds" "0" "$?"
check "the commit is compared with main" "api|repos/zebrunner/x/compare/main...abc1234def|--jq|.status" "$(calls gh)"
out="$(main behind)"
check "an earlier commit of main: the step succeeds" "0" "$?"
out="$(main ahead)"
check "a commit after main: the step fails" "1" "$?"
check_contains "a commit after main: the error" \
  "::error title=docker-publish::the tag 3.1 is not on a commit of main (ahead): a release is a merge into main" "$out"
out="$(main diverged)"
check "a commit of another branch: the step fails" "1" "$?"
out="$(main "")"
check "the compare fails: the step fails" "1" "$?"
check_contains "the compare fails: the error" \
  "::error title=docker-publish::the commit of 3.1 is not compared with main: HTTP 404: Not Found" "$out"

# role <env...>: the step of the push role, the input role of the default
role() {
  run role ROLE= "$@"
}

section "the push role"
out="$(role GITHUB_REPOSITORY=zebrunner/mcloud-android-connector)"
check "the step succeeds" "0" "$?"
check "the role of the repository" "arn:aws:iam::659932254483:role/github-actions-ecr-push-mcloud-android-connector" \
  "$(output role)"
role ROLE=arn:aws:iam::123456789012:role/other > /dev/null
check "the input role" "arn:aws:iam::123456789012:role/other" "$(output role)"
out="$(role GITHUB_REPOSITORY=zebrunner/a-name-of-a-repository-longer-than-forty-chars)"
check "a role name longer than 64 characters: the step fails" "1" "$?"
check_contains "a role name longer than 64 characters: the error" \
  "::error title=docker-publish::the push role is not the ARN of an IAM role (a name up to 64 characters)" "$out"
check "a role name longer than 64 characters: no outputs" "" "$(cat "${WORK}/output")"
out="$(role ROLE='arn:aws:iam::659932254483:role/x y')"
check "an input role that is not an ARN: the step fails" "1" "$?"

section "the platforms of a Makefile with PUSH_OUTPUT"
project linux/amd64,linux/arm64
out="$(tags)"
check "the platforms" "linux/amd64,linux/arm64" "$(output platforms)"
check "amd64 and arm64 on their runners, no QEMU" \
  '[{"platform":"linux/amd64","name":"linux-amd64","runner":"ubuntu-latest","qemu":false},{"platform":"linux/arm64","name":"linux-arm64","runner":"ubuntu-24.04-arm","qemu":false}]' \
  "$(output matrix)"
check_not_contains "no notice" "::notice" "$out"
project linux/amd64
tags > /dev/null
check "amd64 only" '[{"platform":"linux/amd64","name":"linux-amd64","runner":"ubuntu-latest","qemu":false}]' "$(output matrix)"
project "linux/amd64, linux/arm/v7"
tags > /dev/null
check "another platform: the spaces of the list are dropped" "linux/amd64,linux/arm/v7" "$(output platforms)"
check "another platform: QEMU on amd64" \
  '[{"platform":"linux/amd64","name":"linux-amd64","runner":"ubuntu-latest","qemu":false},{"platform":"linux/arm/v7","name":"linux-arm-v7","runner":"ubuntu-latest","qemu":true}]' \
  "$(output matrix)"
project "" none
out="$(tags)"
check "no PLATFORMS: the step fails" "1" "$?"
check_contains "no PLATFORMS: the error" "::error file=Makefile,title=docker-publish::PLATFORMS of make push" "$out"
check "no PLATFORMS: no outputs" "" "$(cat "${WORK}/output")"

section "a Makefile without PUSH_OUTPUT"
project linux/amd64,linux/arm64 old
out="$(tags)"
check "the step fails" "1" "$?"
check_contains "the error" "::error file=Makefile,title=docker-publish::make push has no PUSH_OUTPUT" "$out"
check "no outputs" "" "$(cat "${WORK}/output")"

# make: records its arguments, writes the digest $DIGEST into the --metadata-file of PUSH_OUTPUT
stub make "(IFS='|'; echo \"make|\$*\") >> '${WORK}/calls.log'
for arg in \"\$@\"; do
  if [[ \"\$arg\" =~ ^PUSH_OUTPUT=.*--metadata-file\ ([^ ]+) && -n \"\$DIGEST\" ]]; then
    printf '{\"containerimage.digest\": \"%s\"}\n' \"\$DIGEST\" > \"\${BASH_REMATCH[1]}\"
  fi
done"
digest_a="sha256:$(printf 'a%.0s' {1..64})"
digest_b="sha256:$(printf 'b%.0s' {1..64})"

# push <env...>: the step of make push of linux/arm64
push() {
  rm -rf "${WORK}/runner"
  mkdir -p "${WORK}/runner"
  run push IMAGE_REPO=public.ecr.aws/zebrunner/x TAG=3.1-develop-abc1234 PLATFORM=linux/arm64 NAME=linux-arm64 "$@"
}

section "make push of a platform"
out="$(push DIGEST="$digest_a")"
check "the step succeeds" "0" "$?"
check "make push of the platform, by digest, with its cache" \
  "push|VERSION=3.1-develop-abc1234|IMAGE_REPO=public.ecr.aws/zebrunner/x|PLATFORMS=linux/arm64|PUSH_OUTPUT=--output type=image,name=public.ecr.aws/zebrunner/x,push-by-digest=true,name-canonical=true,push=true --metadata-file ${WORK}/runner/metadata.json|PUSH_CACHE=--cache-from type=gha,scope=docker-publish-linux-arm64 --cache-to type=gha,mode=max,scope=docker-publish-linux-arm64,ignore-error=true" \
  "$(calls make)"
check "the digest for the publish job" "$digest_a" "$(cat "${WORK}/runner/digests/linux-arm64" 2> /dev/null)"
check_contains "the digest in a notice" "::notice title=docker-publish::linux/arm64: public.ecr.aws/zebrunner/x@${digest_a}" "$out"
out="$(push DIGEST=)"
check "no digest: the step fails" "1" "$?"
check_contains "no digest: the error" "::error title=docker-publish::make push of linux/arm64 wrote no digest of the image" "$out"
check "no digest: no file" "" "$(ls "${WORK}/runner/digests" 2> /dev/null)"

# new <inspect>: the step of the image of a release that is published already
new() {
  run new GITHUB_REF=refs/tags/3.1 GITHUB_REF_NAME=3.1 IMAGE=public.ecr.aws/zebrunner/x:3.1 INSPECT="$1"
}

section "the image of a release is never overwritten"
out="$(new missing)"
check "a new version: the step succeeds" "0" "$?"
check "the image is looked up" "buildx|imagetools|inspect|public.ecr.aws/zebrunner/x:3.1" "$(calls docker)"
out="$(new found)"
check "a published version: the step fails" "1" "$?"
check_contains "a published version: the error" \
  "::error title=docker-publish::public.ecr.aws/zebrunner/x:3.1 is published already: a release is never overwritten, a fix is a new version" "$out"
out="$(new error)"
check "the lookup fails: the step fails" "1" "$?"
check_contains "the lookup fails: the error" \
  "::error title=docker-publish::public.ecr.aws/zebrunner/x:3.1 is not checked, a release is never overwritten: ERROR: unexpected status from HEAD request: 429 Too Many Requests" "$out"

# merge <failures> <platforms> <digests...>: the step of the merge of a branch with the digests of the platforms
# (linux-amd64, linux-arm64 in this order); IMAGE, LATEST and HEAD_SHA of the environment of the caller
merge() {
  rm -rf "${WORK}/runner"
  mkdir -p "${WORK}/runner/digests"
  local names=(linux-amd64 linux-arm64) i=0
  for digest in "${@:3}"; do
    echo "$digest" > "${WORK}/runner/digests/${names[i]}"
    i=$((i + 1))
  done
  run merge FAILURES="$1" PLATFORMS="$2" IMAGE_REPO=public.ecr.aws/zebrunner/x \
    IMAGE="${IMAGE:-public.ecr.aws/zebrunner/x:3.1-develop-latest}" LATEST="${LATEST-3.1-develop-latest}" \
    HEAD_SHA="${HEAD_SHA:-abc1234def}" ${REF:+GITHUB_REF="$REF" GITHUB_REF_NAME="${REF#refs/tags/}"}
}

section "the merge of the platforms of a branch"
out="$(merge 0 linux/amd64,linux/arm64 "$digest_a" "$digest_b")"
check "the step succeeds" "0" "$?"
check "one index of the platforms in their order, the latest tag only" \
  "buildx|imagetools|create|--tag|public.ecr.aws/zebrunner/x:3.1-develop-latest|public.ecr.aws/zebrunner/x@${digest_a}|public.ecr.aws/zebrunner/x@${digest_b}" \
  "$(calls docker)"
check "moved=true" "moved=true" "$(cat "${WORK}/output")"
check "no wait" "" "$(calls sleep)"
merge 0 linux/amd64 "$digest_a" > /dev/null
check "one platform: its manifest is tagged" \
  "buildx|imagetools|create|--tag|public.ecr.aws/zebrunner/x:3.1-develop-latest|--prefer-index=false|public.ecr.aws/zebrunner/x@${digest_a}" \
  "$(calls docker)"
out="$(merge 0 linux/amd64,linux/arm64 "$digest_a")"
check "a platform without its digest: the step fails" "1" "$?"
check_contains "a platform without its digest: the error" "::error title=docker-publish::no digest of linux/arm64 from its build: ''" "$out"
check "a platform without its digest: no merge" "" "$(calls docker)"

section "a newer commit of the branch"
out="$(HEAD_SHA=def5678 merge 0 linux/amd64,linux/arm64 "$digest_a" "$digest_b")"
check "the step succeeds" "0" "$?"
check "no merge" "" "$(calls docker)"
check "moved=false" "moved=false" "$(cat "${WORK}/output")"
check_contains "a notice" \
  "::notice title=docker-publish::develop is at def5678 now, public.ecr.aws/zebrunner/x:3.1-develop-latest is left to its run" "$out"

section "the merge of a release"
out="$(IMAGE=public.ecr.aws/zebrunner/x:3.1 LATEST='' REF=refs/tags/3.1 HEAD_SHA=def5678 merge 0 linux/amd64,linux/arm64 "$digest_a" "$digest_b")"
check "the step succeeds" "0" "$?"
check "the image of the version, whatever the head of develop" \
  "buildx|imagetools|create|--tag|public.ecr.aws/zebrunner/x:3.1|public.ecr.aws/zebrunner/x@${digest_a}|public.ecr.aws/zebrunner/x@${digest_b}" \
  "$(calls docker)"
check "no moved" "" "$(cat "${WORK}/output")"

section "ECR Public does not serve the platforms yet"
out="$(merge 2 linux/amd64,linux/arm64 "$digest_a" "$digest_b")"
check "merged on the third attempt" "0" "$?"
check "three merges" "3" "$(calls docker | wc -l | tr -d ' ')"
check "the waits grow" "10
20" "$(calls sleep)"
check_contains "a failed attempt is a warning" "::warning title=docker-publish::the merge into public.ecr.aws/zebrunner/x:3.1-develop-latest failed (attempt 1), retried in 10 s" "$out"
check "moved=true after the retries" "moved=true" "$(cat "${WORK}/output")"
out="$(merge 100 linux/amd64,linux/arm64 "$digest_a" "$digest_b")"
check "the platforms are never served: the step fails" "1" "$?"
check "six merges" "6" "$(calls docker | wc -l | tr -d ' ')"
check "150 s of waits" "150" "$(calls sleep | awk '{ sum += $1 } END { print sum }')"
check_contains "the platforms are never served: the error" "::error title=docker-publish::linux/amd64,linux/arm64 are not merged into public.ecr.aws/zebrunner/x:3.1-develop-latest after 6 attempts" "$out"
check "no moved=true" "" "$(cat "${WORK}/output")"

# catalog <platforms> [<file> <content>]...: the step of the catalog of the gallery in ${WORK}/project with the files
# of .github/gallery/; no files: no directory
catalog() {
  local platforms="$1"
  shift
  rm -rf "${WORK}/project"
  mkdir -p "${WORK}/project"
  while (($# > 1)); do
    mkdir -p "${WORK}/project/.github/gallery"
    printf '%s' "$2" > "${WORK}/project/.github/gallery/$1"
    shift 2
  done
  (cd "${WORK}/project" && run catalog PLATFORMS="$platforms")
}

section "the catalog of the gallery"
out="$(catalog linux/amd64,linux/arm64)"
check "no .github/gallery: the step succeeds" "0" "$?"
check_contains "no .github/gallery: a notice" \
  "::notice title=docker-publish::no .github/gallery/, the page of the image in the gallery is left as it is" "$out"
check "no .github/gallery: no catalog" "" "$(output catalog)"
out="$(catalog linux/amd64,linux/arm64 description.txt $'An image.\n')"
check "the description only: the step succeeds" "0" "$?"
check "the description only: the catalog, no about and usage" \
  '{"description":"An image.","aboutText":"","usageText":"","architectures":["ARM 64","x86-64"],"operatingSystems":["Linux"]}' \
  "$(output catalog)"
catalog linux/amd64 description.txt 'An image.' about.md $'# About\n\nThe `x` image.\n' usage.md $'```bash\ndocker run x\n```\n' > /dev/null
check "about.md and usage.md, their lines" "# About

The \`x\` image.
\`\`\`bash
docker run x
\`\`\`" "$(output catalog | jq -r '.aboutText, .usageText')"
check "amd64 only" '["x86-64"]' "$(output catalog | jq -c .architectures)"
catalog linux/amd64,linux/arm/v7,linux/386,linux/s390x,linux/arm64/v8 description.txt 'An image.' > /dev/null
check "the architectures of the gallery, the others are left out" '["ARM","ARM 64","x86","x86-64"]' \
  "$(output catalog | jq -c .architectures)"
out="$(catalog linux/amd64 description.txt 'An image.' logo.png 'x')"
check "another file: the step fails" "1" "$?"
check_contains "another file: the error" \
  "::error title=docker-publish::.github/gallery/ has description.txt, about.md and usage.md only: .github/gallery/logo.png" "$out"
check "another file: no catalog" "" "$(output catalog)"
out="$(catalog linux/amd64 about.md 'About.')"
check "no description: the step fails" "1" "$?"
check_contains "no description: the error" \
  "::error file=.github/gallery/description.txt,title=docker-publish::the short description of the image is empty" "$out"
out="$(catalog linux/amd64 description.txt $' \n')"
check "an empty description: the step fails" "1" "$?"
out="$(catalog linux/amd64 description.txt "$(printf 'a%.0s' {1..1024})")"
check "a description of 1024 characters: the step succeeds" "0" "$?"
out="$(catalog linux/amd64 description.txt "$(printf 'a%.0s' {1..1025})")"
check "a description of 1025 characters: the step fails" "1" "$?"
check_contains "a description of 1025 characters: the error" \
  "::error file=.github/gallery/description.txt,title=docker-publish::description.txt has 1025 characters, ECR Public takes 1024" "$out"
out="$(catalog linux/amd64 description.txt 'An image.' usage.md "$(printf 'a%.0s' {1..25601})")"
check "a usage of 25601 characters: the step fails" "1" "$?"

# aws: records its arguments and the catalog data of --catalog-data, fails with AWS_FAILS
stub aws "(IFS='|'; echo \"aws|\$*\") >> '${WORK}/calls.log'
for arg in \"\$@\"; do
  [[ \"\$arg\" != file://* ]] || cp \"\${arg#file://}\" '${WORK}/catalog.json'
done
if [[ -n \"\$AWS_FAILS\" ]]; then
  echo 'An error occurred (AccessDeniedException) when calling the PutRepositoryCatalogData operation' >&2
  exit 254
fi
echo '{\"catalogData\": {}}'"

# gallery <env...>: the step of the page of the gallery
gallery() {
  rm -rf "${WORK}/runner" "${WORK}/catalog.json"
  mkdir -p "${WORK}/runner"
  run gallery IMAGE_REPO=public.ecr.aws/zebrunner/x CATALOG='{"description":"An image."}' AWS_FAILS= "$@"
}

section "the page of the gallery"
out="$(gallery)"
check "the step succeeds" "0" "$?"
check "the catalog data of the repository" \
  "ecr-public|put-repository-catalog-data|--repository-name|x|--catalog-data|file://${WORK}/runner/catalog.json" \
  "$(calls aws)"
check "the catalog of the prepare job" '{"description":"An image."}' "$(cat "${WORK}/catalog.json" 2> /dev/null)"
check "updated=true" "updated=true" "$(cat "${WORK}/output")"
check "no output of aws" "" "$out"
out="$(gallery AWS_FAILS=1)"
check "the push role may not set it: the step succeeds" "0" "$?"
check_contains "the push role may not set it: a warning" \
  "::warning title=docker-publish::the page of x in the gallery is not updated (ecr-public:PutRepositoryCatalogData of the push role, README.md#the-push-to-publicecraws): An error occurred (AccessDeniedException)" \
  "$out"
check "the push role may not set it: updated=false" "updated=false" "$(cat "${WORK}/output")"
out="$(gallery IMAGE_REPO=registry.example.com/y)"
check "another registry: the step succeeds" "0" "$?"
check "another registry: no aws" "" "$(calls aws)"
check_contains "another registry: a notice" \
  "::notice title=docker-publish::registry.example.com/y is not in ECR Public, it has no page in the gallery" "$out"

# the images of the cleanup: ${WORK}/describe-1.json before the deletion of the tags, ${WORK}/describe-2.json after it;
# old: pushed two days ago, new: now (an offset of the time zone, seconds or UTC)
old_plus="$(jq -rn 'now - 172800 + 3600 | strftime("%Y-%m-%dT%H:%M:%S.123000+01:00")')"
old_utc="$(jq -rn 'now - 172800 | todate')"
old_seconds="$(jq -n 'now - 172800 | floor')"
new_minus="$(jq -rn 'now - 18000 | strftime("%Y-%m-%dT%H:%M:%S.5-05:00")')"
new_plus="$(jq -rn 'now + 3600 | strftime("%Y-%m-%dT%H:%M:%S+01:00")')"
index_type=application/vnd.oci.image.index.v1+json
list_type=application/vnd.docker.distribution.manifest.list.v2+json
manifest_type=application/vnd.oci.image.manifest.v1+json
# image <digest> <type> <pushed> [<tags...>]: an image of describe-images
image() {
  jq -cn --arg digest "$1" --arg type "$2" --argjson pushed "$(jq -n --arg p "$3" '$p | tonumber? // $p')" \
    '{imageDigest: $digest, imageManifestMediaType: $type, imagePushedAt: $pushed}
      + (if $ARGS.positional == [] then {} else {imageTags: $ARGS.positional} end)' --args "${@:4}"
}
# the images that stay after the deletion of the tags
kept() {
  image sha256:latest "$index_type" "$new_plus" 3.1-develop-latest
  image sha256:release "$list_type" "$old_utc" 3.0
  image sha256:mixed "$index_type" "$old_utc" 3.0.1
  image sha256:beta "$manifest_type" "$old_utc" 2.0-beta2-1f7b0fd 3.1-feature-latest 3.1-develop
  image sha256:moved "$index_type" "$old_plus"
  image sha256:p-latest "$manifest_type" "$new_plus"
  image sha256:p-release "$manifest_type" "$old_seconds"
  image sha256:p-mixed "$manifest_type" "$old_utc"
  image sha256:p-moved "$manifest_type" "$old_plus"
  image sha256:p-sha "$manifest_type" "$old_utc"
  image sha256:p-build "$manifest_type" "$new_minus"
  image sha256:p-orphan "$manifest_type" "$old_seconds"
}
{
  kept
  image sha256:sha "$index_type" "$old_utc" 3.1-develop-1111111
  image sha256:other "$index_type" "$old_utc" 3.0-develop-latest
} | jq -s '{imageDetails: .}' > "${WORK}/describe-1.json"
kept | jq -s '{imageDetails: .}' > "${WORK}/describe-2.json"
mkdir -p "${WORK}/manifests"
# manifest <digest> <platforms...>: the index of a tagged image for docker buildx imagetools inspect --raw
manifest() {
  jq -n '{manifests: [$ARGS.positional[] | {digest: .}]}' --args "${@:2}" > "${WORK}/manifests/$1"
}
manifest sha256:latest sha256:p-latest
manifest sha256:release sha256:p-release
manifest sha256:mixed sha256:p-mixed

# aws: describe-images prints ${WORK}/describe-<n>.json of the n-th call (the last one after), fails with DESCRIBE_FAILS;
# batch-delete-image records its image ids, deletes them but those of DELETE_FAILS, fails with DELETE_ERROR
stub aws "(IFS='|'; echo \"aws|\$*\") >> '${WORK}/calls.log'
case \"\$2\" in
describe-images)
  [[ -z \"\$DESCRIBE_FAILS\" ]] || { echo 'An error occurred (AccessDeniedException) when calling the DescribeImages operation' >&2; exit 254; }
  n=\$(( \$(cat '${WORK}/describes' 2> /dev/null || echo 0) + 1 ))
  echo \"\$n\" > '${WORK}/describes'
  cat '${WORK}/describe-'\"\$(( n > 2 ? 2 : n ))\".json
  ;;
batch-delete-image)
  [[ -z \"\$DELETE_ERROR\" ]] || { echo 'An error occurred (AccessDeniedException) when calling the BatchDeleteImage operation' >&2; exit 254; }
  for arg in \"\$@\"; do
    [[ \"\$arg\" != file://* ]] || ids=\"\${arg#file://}\"
  done
  echo \"ids|\$(jq -c '[.[] | .imageTag // .imageDigest]' \"\$ids\")\" >> '${WORK}/calls.log'
  jq --arg failing \"\$DELETE_FAILS\" '{imageIds: [.[] | select((.imageTag // .imageDigest) != \$failing)],
    failures: [.[] | select((.imageTag // .imageDigest) == \$failing) | {imageId: ., failureCode: \"ImageReferencedByManifestList\"}]}' \"\$ids\"
  ;;
esac"
# docker: imagetools inspect --raw prints ${WORK}/manifests/<digest>, fails on another one
stub docker "(IFS='|'; echo \"docker|\$*\") >> '${WORK}/calls.log'
digest=\"\${5##*@}\"
[[ -f '${WORK}/manifests/'\"\$digest\" ]] || { echo \"ERROR: \$5: not found\" >&2; exit 1; }
cat '${WORK}/manifests/'\"\$digest\""

# earlier <env...>: the step of the deletion of the earlier images of develop
earlier() {
  rm -rf "${WORK}/runner" "${WORK}/describes"
  mkdir -p "${WORK}/runner"
  run cleanup IMAGE_REPO=public.ecr.aws/zebrunner/x LATEST=3.1-develop-latest DESCRIBE_FAILS= DELETE_FAILS= DELETE_ERROR= "$@"
}

section "the deletion of the earlier images of the branch"
out="$(earlier)"
check "the step succeeds" "0" "$?"
check "no warning" "" "$out"
check "the images of the repository, again after the deletion of the tags" \
  "ecr-public|describe-images|--repository-name|x|--output|json" "$(calls aws | grep describe-images | sort -u)"
check "two lookups" "2" "$(calls aws | grep -c describe-images)"
check "the deleted: the other tags of develop, the untagged index, the old untagged manifests that no tagged index references" \
  '["3.1-develop-1111111","3.0-develop-latest"]
["sha256:moved"]
["sha256:p-moved","sha256:p-sha","sha256:p-orphan"]' "$(calls ids)"
check "the indexes of the tagged images are read" \
  "buildx|imagetools|inspect|--raw|public.ecr.aws/zebrunner/x@sha256:latest
buildx|imagetools|inspect|--raw|public.ecr.aws/zebrunner/x@sha256:release
buildx|imagetools|inspect|--raw|public.ecr.aws/zebrunner/x@sha256:mixed" "$(calls docker)"
check "deleted=6" "deleted=6" "$(cat "${WORK}/output")"

section "the deletion: nothing of develop to delete"
cp "${WORK}/describe-2.json" "${WORK}/describe-1.json"
earlier > /dev/null
check "one lookup" "1" "$(calls aws | grep -c describe-images)"
check "no tag deleted" '["sha256:moved"]
["sha256:p-moved","sha256:p-sha","sha256:p-orphan"]' "$(calls ids)"

section "the deletion: the latest tag of another version"
earlier LATEST=3.2-develop-latest > /dev/null
check "the latest tag of 3.1 is deleted" '["3.1-develop-latest"]' "$(calls ids | head -1)"

section "the deletion: another branch"
earlier GITHUB_REF_NAME=feature LATEST=3.2-feature-latest > /dev/null
check "its latest tag of another version only" '["3.1-feature-latest"]' "$(calls ids | head -1)"

section "the deletion fails"
out="$(earlier DESCRIBE_FAILS=1)"
check "no lookup: the step succeeds" "0" "$?"
check_contains "no lookup: a warning" \
  "::warning title=docker-publish::the earlier images of develop in x are not deleted: An error occurred (AccessDeniedException) when calling the DescribeImages operation (ecr-public:DescribeImages and ecr-public:BatchDeleteImage of the push role, README.md#the-push-to-publicecraws)" \
  "$out"
check "no lookup: nothing deleted" "" "$(calls ids)"
check "no lookup: deleted=0" "deleted=0" "$(cat "${WORK}/output")"
out="$(earlier DELETE_ERROR=1)"
check "no deletion: the step succeeds" "0" "$?"
check_contains "no deletion: a warning" "when calling the BatchDeleteImage operation" "$out"
check "no deletion: nothing more after the failure" "1" "$(calls aws | grep -c batch-delete-image)"
out="$(earlier DELETE_FAILS=sha256:p-sha)"
check "a manifest is not deleted: the step succeeds" "0" "$?"
check_contains "a manifest is not deleted: a warning" \
  "::warning title=docker-publish::not deleted from x: sha256:p-sha: ImageReferencedByManifestList" "$out"
check "a manifest is not deleted: deleted=3" "deleted=3" "$(cat "${WORK}/output")"
rm "${WORK}/manifests/sha256:mixed"
out="$(earlier)"
check "an index is not read: the step succeeds" "0" "$?"
check_contains "an index is not read: a warning" "public.ecr.aws/zebrunner/x@sha256:mixed: not found" "$out"
check "an index is not read: no untagged image is deleted" "" "$(calls ids)"
out="$(earlier IMAGE_REPO=registry.example.com/y)"
check "another registry: the step succeeds" "0" "$?"
check "another registry: no aws" "" "$(calls aws)"
check_contains "another registry: a notice" \
  "::notice title=docker-publish::registry.example.com/y is not in ECR Public, its earlier images are left as they are" "$out"

finish
