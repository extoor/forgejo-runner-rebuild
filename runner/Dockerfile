# Forgejo Runner built from the upstream release of upstream.env, so the image has no known HIGH / CRITICAL
# vulnerability. Differences from upstream (runner/upstream.Dockerfile):
#   - built with the current Go (pinned by digest, Dependabot proposes updates), static (CGO off, netgo, osusergo),
#     trimmed paths, with the Go modules of RUNNER_GO_UPDATES raised above upstream's go.mod;
#   - Alpine with only CA certificates and git added (all packages upgraded at build time): no bash, no dumb-init.
#     git is needed: the runner clones the actions of `uses:` with it (exec git, ls-remote / clone);
#     The runner is meant for container jobs (docker:// labels); run it with an init process (compose `init: true`)
#     instead of dumb-init. A shell stays (busybox) for one-off commands such as the registration;
#   - runs as 1000:1000 like upstream, HOME and work dir /data, no VOLUME (mount one there).
# Build arguments come from upstream.env (the workflows pass them); the build context is runner/.

FROM docker.io/library/golang:1.27.5-alpine3.25@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS build
ARG RUNNER_VERSION
ARG RUNNER_COMMIT
ARG RUNNER_GO_UPDATES
RUN apk add --no-cache git
WORKDIR /src
# the tag must still be the pinned commit
RUN test -n "$RUNNER_VERSION" && test -n "$RUNNER_COMMIT" \
    && git -c advice.detachedHead=false clone --quiet --depth 1 --branch "v$RUNNER_VERSION" \
        https://code.forgejo.org/forgejo/runner.git . \
    && test "$(git rev-parse HEAD)" = "$RUNNER_COMMIT"
ENV CGO_ENABLED=0 GOTOOLCHAIN=local GOFLAGS=-trimpath
# RUNNER_GO_UPDATES is a list of module@version words, split on purpose
RUN go get $RUNNER_GO_UPDATES && go mod verify
RUN go build -tags 'netgo osusergo' \
        -ldflags "-s -w -X code.forgejo.org/forgejo/runner/v13/internal/pkg/ver.version=v$RUNNER_VERSION" \
        -o /out/forgejo-runner . \
    && /out/forgejo-runner --version | grep -F "v$RUNNER_VERSION" \
    && go version -m /out/forgejo-runner | grep -E ': go|golang.org/x/net|github.com/klauspost/compress'

FROM docker.io/library/alpine:3.25@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e
RUN apk upgrade --no-cache && apk add --no-cache ca-certificates git
COPY --from=build /out/forgejo-runner /bin/forgejo-runner
ENV HOME=/data
WORKDIR /data
USER 1000:1000
CMD ["forgejo-runner"]
