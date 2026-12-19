# Changelog

One entry per image release tag (`## <image> <version>-sec[-r<n>]`, see upstream.env); the newest entry of each image
must match upstream.env (checked by the checks workflow). Git tags: `<image>-<release tag>`.

## runner 13.3.0-sec-r2

2026-12-19

- git added back (Alpine package): the runner clones the actions of `uses:` with it; without it every job with
  `uses:` failed (`exec: "git": executable file not found`). The test runs `git ls-remote` in the image.

## runner 13.3.0-sec

2026-12-19

- First build: Forgejo Runner 13.3.0 (commit 141cae9) with Go 1.27.5 (Alpine 3.25, pinned by digest), static, Go
  modules raised: golang.org/x/net v0.64.0, github.com/klauspost/compress v1.20.2. Upstream image 13.3.0: 21 HIGH by
  trivy on 2026-12-19 (13 in Alpine 3.24 packages, 8 in the binary: Go 1.26.11 standard library, x/net,
  klauspost/compress).
- Alpine 3.25 with CA certificates only (no git, bash, dumb-init), runs as 1000:1000; use an init process
  (compose `init: true`).

## dind 29.10.2-sec

2026-12-19

- First build: Docker 29.10.2 static release (dockerd, docker-proxy, docker-init, docker CLI; SHA-256 checked),
  runc v1.5.3 (static, without libpathrs) and containerd-shim-runc-v2 v2.4.3 rebuilt with Go 1.27.5 and
  golang.org/x/net v0.64.0. Upstream image docker:29.10.2-dind: 37 HIGH by trivy on 2026-12-19 (5 in Alpine packages,
  12 in runc, the containerd shim and ctr (x/net), 20 in buildx and compose).
- No buildx, compose, ctr, openssl, git, openssh-client, uidmap.
- Static QEMU user emulators (Alpine qemu-aarch64, qemu-arm, qemu-x86_64) registered in binfmt_misc with flags FP at
  every start (`binfmt-entrypoint.sh`; `BINFMT=off` skips it).
- `prune-loop.sh`: daily prune of the daemon at `PRUNE_AT`, for a second container of the stack.
