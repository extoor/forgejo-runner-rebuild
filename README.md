**English** | [Українська](README.uk.md) | [Русский](README.ru.md)

# forgejo-runner-rebuild

[![image](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/image.yml/badge.svg)](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/image.yml)
[![image scan](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/scan.yml/badge.svg)](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/scan.yml)
[![checks](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/checks.yml/badge.svg)](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/checks.yml)
[![upstream](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/upstream.yml/badge.svg)](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/upstream.yml)
[![license](https://img.shields.io/github/license/extoor/forgejo-runner-rebuild)](LICENSE)

Two images for a [Forgejo Runner](https://code.forgejo.org/forgejo/runner) with its own Docker daemon, built from the
upstream releases without known HIGH / CRITICAL vulnerabilities, for linux/amd64 and linux/arm64:

| Image | What it is |
|---|---|
| `ghcr.io/extoor/forgejo-runner-rebuild/runner` | Forgejo Runner built from source with the current Go and patched Go modules; Alpine with CA certificates only, runs as 1000:1000 |
| `ghcr.io/extoor/forgejo-runner-rebuild/dind` | Docker-in-Docker: dockerd and the docker CLI of the static release, runc and the containerd shim rebuilt; static QEMU user emulators registered in binfmt_misc at start; a daily prune loop |

The host needs nothing but Docker: emulation for builds of other architectures comes from the dind image, the prune
schedule from a container of the stack.

## Tags

- `<version>-sec` — a release (`13.3.0-sec`, `29.10.2-sec`); `-r<n>` is added for a rebuild of the same upstream version
  with changes of ours (see [CHANGELOG](CHANGELOG.md)). The git tag is `<image>-<tag>`.
- `latest`, `sha-<commit>` — every build of main; `weekly-<date>` — the weekly rebuild (current base images and Alpine
  packages).

Pin a digest (`…:29.10.2-sec@sha256:…`) in deployments.

## Use

A compose stack:

```yaml
services:
  dind:
    image: ghcr.io/extoor/forgejo-runner-rebuild/dind:29.10.2-sec@sha256:<digest>
    privileged: true            # Docker-in-Docker; also registers binfmt
    command: [dockerd, --host=unix:///run/dind/docker.sock, --group=1000]
    environment: {DOCKER_TLS_CERTDIR: ""}
    volumes: [dind-sock:/run/dind, dind-data:/var/lib/docker]

  runner:
    image: ghcr.io/extoor/forgejo-runner-rebuild/runner:13.3.0-sec@sha256:<digest>
    init: true
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    command: [forgejo-runner, daemon, --config, /data/config.yml]
    environment: {DOCKER_HOST: unix:///run/dind/docker.sock}
    volumes: [./data:/data, dind-sock:/run/dind]

  prune:
    image: ghcr.io/extoor/forgejo-runner-rebuild/dind:29.10.2-sec@sha256:<digest>
    entrypoint: [prune-loop.sh]
    init: true
    user: "1000:1000"           # in the group of the dind socket
    read_only: true
    tmpfs: ["/tmp:size=16m"]
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    environment: {DOCKER_HOST: unix:///run/dind/docker.sock, PRUNE_AT: "04:30", PRUNE_UNTIL: 72h}
    volumes: [dind-sock:/run/dind]

volumes:
  dind-sock:
  dind-data:
```

### dind settings

| Variable | Default | Meaning |
|---|---|---|
| `BINFMT` | `on` | `off`: do not register the QEMU emulators |
| `PRUNE_AT` | `04:30` | prune-loop.sh: daily run time, HH:MM in the container's time zone (`TZ`) |
| `PRUNE_UNTIL` | `72h` | prune-loop.sh: remove images, stopped containers, networks, build cache older than this; then unused volumes |
| `PRUNE_ON_START` | `no` | prune-loop.sh: `yes` also prunes right after the start |

binfmt_misc is one table for the whole kernel: the entries (flags `FP`) stay until the host reboots, and every
container on the host can run images of the emulated architectures. On amd64 the image registers `qemu-aarch64` and
`qemu-arm`, on arm64 `qemu-x86_64`. An entry that already exists is kept; one without the `F` flag (installed by the
host's packages) does not work in containers and is reported in the log.

## Differences from upstream

- **runner** (upstream: `runner/upstream.Dockerfile`): built with the current Go, static, with the Go modules of
  `RUNNER_GO_UPDATES`; git (the runner clones the actions of `uses:` with it), no bash, dumb-init (the runner is
  meant for container jobs; use `init: true`).
- **dind** (upstream: `dind/upstream/Dockerfile.{cli,dind}`): runc (static, without libpathrs) and
  containerd-shim-runc-v2 rebuilt with the current Go and `DIND_GO_UPDATES`; no buildx, compose, ctr, openssl, git,
  openssh-client, uidmap (no TLS listener, no rootless); QEMU emulators and the two scripts added. The entrypoints in
  `dind/upstream/` are docker-library's, unchanged.

## Maintenance

- `upstream.env` pins every upstream version and commit; `./build-args.sh <image> args|version|tag` turns it into
  build arguments and the release tag.
- `./check-upstream.sh` (daily in the upstream workflow) reports new Runner / Docker releases, the runc / containerd
  versions moby pins, and changes of the vendored docker-library files. Bumps are done by hand: set the versions,
  commits and checksums it names, reset the image's `*_REVISION` to 1, add a CHANGELOG entry.
- Dependabot updates the Go / Alpine base images and the actions; its pull requests are merged automatically after the
  test (not major updates). The weekly build picks up Alpine package fixes; the daily scan fails on any new HIGH /
  CRITICAL finding in `latest`.

## License

The files of this repository: [MIT](LICENSE). The images contain Forgejo Runner (GPL-3.0-or-later), Docker / moby,
runc, containerd (Apache-2.0), QEMU (GPL-2.0) and Alpine packages under their own licenses.
