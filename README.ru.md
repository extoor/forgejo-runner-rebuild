[English](README.md) | [Українська](README.uk.md) | **Русский**

# forgejo-runner-rebuild

[![image](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/image.yml/badge.svg)](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/image.yml)
[![image scan](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/scan.yml/badge.svg)](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/scan.yml)
[![checks](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/checks.yml/badge.svg)](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/checks.yml)
[![upstream](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/upstream.yml/badge.svg)](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/upstream.yml)
[![license](https://img.shields.io/github/license/extoor/forgejo-runner-rebuild)](LICENSE)

Два образа для [Forgejo Runner](https://code.forgejo.org/forgejo/runner) со своим демоном Docker, собранные из
выпусков upstream без известных уязвимостей HIGH / CRITICAL, для linux/amd64 и linux/arm64:

| Образ | Что это |
|---|---|
| `ghcr.io/extoor/forgejo-runner-rebuild/runner` | Forgejo Runner из исходников, свежий Go и обновлённые Go-модули; Alpine только с сертификатами CA, работает как 1000:1000 |
| `ghcr.io/extoor/forgejo-runner-rebuild/dind` | Docker-in-Docker: dockerd и docker CLI из статического выпуска, runc и shim containerd пересобраны; статические эмуляторы QEMU регистрируются в binfmt_misc при старте; ежедневная очистка |

На хосте нужен только Docker: эмуляция для сборок под другие архитектуры идёт из образа dind, расписание очистки —
из контейнера стека.

## Теги

- `<version>-sec` — выпуск (`13.3.0-sec`, `29.10.2-sec`); `-r<n>` добавляется при пересборке той же версии upstream
  с нашими изменениями (см. [CHANGELOG](CHANGELOG.md)). Git-тег — `<image>-<tag>`.
- `latest`, `sha-<commit>` — каждая сборка main; `weekly-<date>` — еженедельная пересборка (свежие базовые образы и
  пакеты Alpine).

В развёртываниях закрепляйте дайджест (`…:29.10.2-sec@sha256:…`).

## Использование

Стек compose:

```yaml
services:
  dind:
    image: ghcr.io/extoor/forgejo-runner-rebuild/dind:29.10.2-sec@sha256:<digest>
    privileged: true            # Docker-in-Docker; заодно регистрирует binfmt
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
    user: "1000:1000"           # в группе сокета dind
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

### Настройки dind

| Переменная | По умолчанию | Значение |
|---|---|---|
| `BINFMT` | `on` | `off`: не регистрировать эмуляторы QEMU |
| `PRUNE_AT` | `04:30` | prune-loop.sh: время ежедневного запуска, ЧЧ:ММ в часовом поясе контейнера (`TZ`) |
| `PRUNE_UNTIL` | `72h` | prune-loop.sh: удалять образы, остановленные контейнеры, сети, кэш сборки старше этого; затем неиспользуемые тома |
| `PRUNE_ON_START` | `no` | prune-loop.sh: `yes` — ещё и очистка сразу после старта |

binfmt_misc — одна таблица на всё ядро: записи (флаги `FP`) живут до перезагрузки хоста, и любой контейнер на хосте
может запускать образы эмулируемых архитектур. На amd64 образ регистрирует `qemu-aarch64` и `qemu-arm`, на arm64 —
`qemu-x86_64`. Уже существующая запись не трогается; запись без флага `F` (от пакетов хоста) в контейнерах не работает,
об этом пишется в лог.

## Отличия от upstream

- **runner** (upstream: `runner/upstream.Dockerfile`): собран свежим Go, статически, с Go-модулями из
  `RUNNER_GO_UPDATES`; есть git (им раннер клонирует actions из `uses:`), нет bash, dumb-init (раннер для заданий в контейнерах;
  используйте `init: true`).
- **dind** (upstream: `dind/upstream/Dockerfile.{cli,dind}`): runc (статический, без libpathrs) и
  containerd-shim-runc-v2 пересобраны свежим Go с `DIND_GO_UPDATES`; нет buildx, compose, ctr, openssl, git,
  openssh-client, uidmap (нет TLS-порта, нет rootless); добавлены эмуляторы QEMU и два скрипта. Entrypoint-скрипты в
  `dind/upstream/` — из docker-library, без изменений.

## Сопровождение

- `upstream.env` закрепляет все версии и коммиты upstream; `./build-args.sh <image> args|version|tag` превращает его в
  аргументы сборки и тег выпуска.
- `./check-upstream.sh` (ежедневно в workflow upstream) сообщает о новых выпусках Runner / Docker, о версиях runc /
  containerd, закреплённых в moby, и об изменениях вендоренных файлов docker-library. Обновления делаются вручную:
  выставить названные им версии, коммиты и контрольные суммы, сбросить `*_REVISION` образа в 1, добавить запись в
  CHANGELOG.
- Dependabot обновляет базовые образы Go / Alpine и actions; его pull request-ы сливаются автоматически после теста
  (кроме мажорных). Еженедельная сборка подхватывает исправления пакетов Alpine; ежедневное сканирование падает на
  любой новой находке HIGH / CRITICAL в `latest`.

## Лицензия

Файлы этого репозитория: [MIT](LICENSE). Образы содержат Forgejo Runner (GPL-3.0-or-later), Docker / moby, runc,
containerd (Apache-2.0), QEMU (GPL-2.0) и пакеты Alpine под их собственными лицензиями.
