# Docker-in-Docker for Forgejo Runner, without known HIGH / CRITICAL vulnerabilities, with QEMU user emulation for
# builds of other architectures. Differences from docker:<version>-dind (dind/upstream/Dockerfile.{cli,dind}):
#   - runc and containerd-shim-runc-v2 rebuilt from source (versions of upstream.env) with the current Go and the Go
#     modules of DIND_GO_UPDATES; runc is static, without libpathrs (pure Go path handling);
#   - dockerd, docker-proxy, docker-init and the docker CLI from the same static release as upstream (SHA-256 checked);
#     no buildx, compose, ctr: jobs bring their own tools, this image only runs the daemon (and the prune loop);
#   - Alpine with all packages upgraded at build time; no openssl (no TLS listener: only the unix socket), no git,
#     no openssh-client, no uidmap (no rootless / userns-remap);
#   - static QEMU user emulators (Alpine qemu-aarch64, qemu-arm, qemu-x86_64), registered in binfmt_misc with the F
#     flag at every start (binfmt-entrypoint.sh), so containers of the daemon run images of other architectures and
#     nothing has to be installed on the host;
#   - prune-loop.sh: a daily `docker system prune` / `volume prune` of the daemon, run as a second container of the
#     stack (see README).
# Build arguments come from upstream.env (the workflows pass them); the build context is dind/.

FROM docker.io/library/golang:1.27.5-alpine3.25@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS build
ARG RUNC_VERSION
ARG RUNC_COMMIT
ARG CONTAINERD_VERSION
ARG CONTAINERD_COMMIT
ARG DIND_GO_UPDATES
RUN apk add --no-cache bash gcc git libseccomp-dev libseccomp-static make musl-dev pkgconf
ENV GOTOOLCHAIN=local GOFLAGS=-trimpath
# every tag must still be its pinned commit; DIND_GO_UPDATES is a list of module@version words, split on purpose
WORKDIR /src/runc
RUN test -n "$RUNC_VERSION" && test -n "$RUNC_COMMIT" \
    && git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$RUNC_VERSION" \
        https://github.com/opencontainers/runc.git . \
    && test "$(git rev-parse HEAD)" = "$RUNC_COMMIT" \
    && go get $DIND_GO_UPDATES && go mod vendor && go mod verify \
    && make static RUNC_BUILDTAGS=-libpathrs COMMIT="$RUNC_COMMIT" \
    && ./runc --version | grep -F "${RUNC_VERSION#v}" \
    && mkdir -p /out && mv runc /out/runc
WORKDIR /src/containerd
RUN test -n "$CONTAINERD_VERSION" && test -n "$CONTAINERD_COMMIT" \
    && git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$CONTAINERD_VERSION" \
        https://github.com/containerd/containerd.git . \
    && test "$(git rev-parse HEAD)" = "$CONTAINERD_COMMIT" \
    && go get $DIND_GO_UPDATES && go mod vendor && go mod verify \
    && CGO_ENABLED=0 go build \
        -ldflags "-s -w -X github.com/containerd/containerd/v2/version.Version=$CONTAINERD_VERSION -X github.com/containerd/containerd/v2/version.Revision=$CONTAINERD_COMMIT" \
        -o /out/containerd-shim-runc-v2 ./cmd/containerd-shim-runc-v2 \
    && /out/containerd-shim-runc-v2 -v | grep -F "$CONTAINERD_VERSION"
RUN for b in /out/*; do go version -m "$b" | grep -E ': go|golang.org/x/net[[:space:]]'; done

# The static Docker release for the target architecture, checked against its SHA-256
FROM docker.io/library/alpine:3.25@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e AS docker-static
ARG TARGETARCH
ARG DOCKER_VERSION
ARG DOCKER_SHA256_AMD64
ARG DOCKER_SHA256_ARM64
RUN set -eu; \
    case "$TARGETARCH" in \
      amd64) arch=x86_64; sum="$DOCKER_SHA256_AMD64" ;; \
      arm64) arch=aarch64; sum="$DOCKER_SHA256_ARM64" ;; \
      *) echo "unsupported architecture $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    test -n "$DOCKER_VERSION" && test -n "$sum"; \
    wget -q -O /tmp/docker.tgz "https://download.docker.com/linux/static/stable/$arch/docker-$DOCKER_VERSION.tgz"; \
    echo "$sum  /tmp/docker.tgz" | sha256sum -c -; \
    mkdir -p /out; \
    tar -xzf /tmp/docker.tgz -C /out --strip-components 1 --no-same-owner \
        docker/docker docker/dockerd docker/docker-proxy docker/docker-init

FROM docker.io/library/alpine:3.25@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e
# Runtime dependencies of dockerd (as upstream, minus openssl / shadow-uidmap), and the static QEMU user emulators
RUN apk upgrade --no-cache \
    && apk add --no-cache ca-certificates ip6tables iptables iptables-legacy pigz xz \
        qemu-aarch64 qemu-arm qemu-x86_64 \
    && [ -e /etc/nsswitch.conf ] && grep -q '^hosts: files dns' /etc/nsswitch.conf
# iptables-legacy symlink farm, used when the host has no nf_tables (as upstream, dockerd-entrypoint.sh picks it)
RUN set -eu; mkdir -p /usr/local/sbin/.iptables-legacy; \
    for f in iptables iptables-save iptables-restore ip6tables ip6tables-save ip6tables-restore; do \
      b="$(command -v "$(echo "$f" | sed 's/tables/tables-legacy/')")"; \
      ln -svT "$b" "/usr/local/sbin/.iptables-legacy/$f"; \
    done; \
    PATH="/usr/local/sbin/.iptables-legacy:$PATH" iptables --version | grep -q legacy
COPY --from=docker-static /out/ /usr/local/bin/
COPY --from=build /out/ /usr/local/bin/
COPY upstream/docker-entrypoint.sh upstream/dockerd-entrypoint.sh upstream/dind /usr/local/bin/
COPY upstream/modprobe.sh /usr/local/bin/modprobe
COPY binfmt-entrypoint.sh prune-loop.sh /usr/local/bin/
RUN dockerd --version && docker --version && runc --version && containerd-shim-runc-v2 -v \
    && for q in aarch64 arm x86_64; do "qemu-$q" --version | head -n 1; \
         file="$(readlink -f "$(command -v "qemu-$q")")"; \
         ! grep -q 'ld-musl' "$file" || { echo "qemu-$q is not static" >&2; exit 1; }; done
VOLUME /var/lib/docker
ENTRYPOINT ["binfmt-entrypoint.sh"]
CMD []
