#!/bin/sh
# Compares upstream.env with upstream: the latest Forgejo Runner and Docker releases, the runc / containerd versions
# moby pins for DOCKER_VERSION, and the vendored dind/upstream/ files with docker-library/docker master and the moby
# hack/dind script. Prints what to update and exits 1 when anything differs; reads public sources only.
# Usage: ./check-upstream.sh   (GH_TOKEN, if set, raises the GitHub API rate limit)
set -eu
cd "$(dirname "$0")"
# shellcheck source=upstream.env
. ./upstream.env

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
rc=0
note() { echo "UPDATE: $*"; rc=1; }
get() { curl -fsSL --max-time 30 --retry 2 ${GH_TOKEN:+-H "Authorization: Bearer $GH_TOKEN"} "$@"; }

newer() { # is $2 a newer version than $1
  [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1)" = "$2" ]
}

# Forgejo Runner: the highest version among the recent releases that are not pre-releases (the list is by date, and
# the older LTS line gets patch releases too)
runner=$(get 'https://code.forgejo.org/api/v1/repos/forgejo/runner/releases?limit=20' |
  tr '{' '\n' | grep -F '"prerelease":false' | grep -oE '"tag_name":"v[0-9.]+"' | grep -oE '[0-9.]+' |
  sort -V | tail -n 1)
echo "runner: built $RUNNER_VERSION, upstream $runner"
if newer "$RUNNER_VERSION" "$runner"; then
  note "Forgejo Runner $runner is out: read its notes, set RUNNER_VERSION, RUNNER_COMMIT (git ls-remote https://code.forgejo.org/forgejo/runner.git refs/tags/v$runner), RUNNER_REVISION=1, compare runner/upstream.Dockerfile with its Dockerfile"
fi

# Docker Engine: the newest docker-v* release of moby
docker=$(get 'https://api.github.com/repos/moby/moby/releases/latest' | grep -oE '"tag_name": *"docker-v[0-9.]+"' |
  grep -oE '[0-9]+\.[0-9]+\.[0-9]+')
echo "docker: built $DOCKER_VERSION, upstream $docker"
if newer "$DOCKER_VERSION" "$docker"; then
  note "Docker $docker is out: set DOCKER_VERSION and both DOCKER_SHA256_* (sha256 of download.docker.com/linux/static/stable/{x86_64,aarch64}/docker-$docker.tgz), RUNC_* / CONTAINERD_* (this script shows moby's), DIND_REVISION=1"
fi

# runc / containerd that moby pins for the Docker version we build
get "https://raw.githubusercontent.com/moby/moby/docker-v$DOCKER_VERSION/Dockerfile" >"$tmp/moby.Dockerfile"
for k in RUNC_VERSION CONTAINERD_VERSION; do
  want=$(grep -m1 -E "^ARG $k=" "$tmp/moby.Dockerfile" | cut -d= -f2)
  have=''
  eval "have=\$$k"
  echo "$k: built $have, moby docker-v$DOCKER_VERSION pins $want"
  [ "$have" = "$want" ] || note "$k: moby docker-v$DOCKER_VERSION pins $want (upstream.env: $have)"
done

# vendored files
dl=https://raw.githubusercontent.com/docker-library/docker/master
for pair in "29/dind/dockerd-entrypoint.sh dockerd-entrypoint.sh" "29/cli/docker-entrypoint.sh docker-entrypoint.sh" \
  "29/cli/modprobe.sh modprobe.sh" "29/dind/Dockerfile Dockerfile.dind" "29/cli/Dockerfile Dockerfile.cli"; do
  # shellcheck disable=SC2086 # two words on purpose
  set -- $pair
  get "$dl/$1" >"$tmp/$2"
  if ! cmp -s "$tmp/$2" "dind/upstream/$2"; then
    note "docker-library $1 changed: compare (diff below), port what matters into dind/, then copy it to dind/upstream/$2 and set DOCKER_LIBRARY_COMMIT"
    diff -u "dind/upstream/$2" "$tmp/$2" | head -n 60 || true
  fi
done
get "https://raw.githubusercontent.com/moby/moby/docker-v$DOCKER_VERSION/hack/dind" >"$tmp/dind"
if ! cmp -s "$tmp/dind" dind/upstream/dind; then
  note "moby hack/dind of docker-v$DOCKER_VERSION differs from dind/upstream/dind: copy it, set DIND_SCRIPT_COMMIT"
fi

[ "$rc" = 0 ] && echo "up to date"
exit "$rc"
