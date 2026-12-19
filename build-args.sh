#!/bin/sh
# Prints what the workflows need for one image, from upstream.env.
#   ./build-args.sh <runner|dind> args     KEY=VALUE build arguments, one per line (docker/build-push-action build-args)
#   ./build-args.sh <runner|dind> version  the upstream version of the image
#   ./build-args.sh <runner|dind> tag      its release tag: <version>-sec, or <version>-sec-r<n> for REVISION n > 1
set -eu
cd "$(dirname "$0")"
# shellcheck source=upstream.env
. ./upstream.env

image=${1:-}
what=${2:-}
case "$image" in
  runner)
    version=$RUNNER_VERSION revision=$RUNNER_REVISION
    keys='RUNNER_VERSION RUNNER_COMMIT RUNNER_GO_UPDATES'
    ;;
  dind)
    version=$DOCKER_VERSION revision=$DIND_REVISION
    keys='DOCKER_VERSION DOCKER_SHA256_AMD64 DOCKER_SHA256_ARM64 RUNC_VERSION RUNC_COMMIT CONTAINERD_VERSION
      CONTAINERD_COMMIT DIND_GO_UPDATES'
    ;;
  *) echo "usage: $0 <runner|dind> <args|version|tag>" >&2; exit 2 ;;
esac
case "$version" in *[!0-9.]* | '') echo "bad version '$version' of $image" >&2; exit 1 ;; esac
case "$revision" in [1-9] | [1-9][0-9]) ;; *) echo "bad revision '$revision' of $image" >&2; exit 1 ;; esac

case "$what" in
  args)
    nl='
'
    for k in $keys; do
      eval "v=\${$k:-}"
      [ -n "$v" ] || { echo "$k is empty in upstream.env" >&2; exit 1; }
      case "$v" in *"$nl"*) echo "$k has a newline" >&2; exit 1 ;; esac
      printf '%s=%s\n' "$k" "$v"
    done
    ;;
  version) echo "$version" ;;
  tag)
    if [ "$revision" = 1 ]; then echo "$version-sec"; else echo "$version-sec-r$revision"; fi
    ;;
  *) echo "usage: $0 <runner|dind> <args|version|tag>" >&2; exit 2 ;;
esac
