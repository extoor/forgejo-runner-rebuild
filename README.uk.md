[English](README.md) | **Українська** | [Русский](README.ru.md)

# forgejo-runner-rebuild

[![image](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/image.yml/badge.svg)](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/image.yml)
[![image scan](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/scan.yml/badge.svg)](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/scan.yml)
[![checks](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/checks.yml/badge.svg)](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/checks.yml)
[![upstream](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/upstream.yml/badge.svg)](https://github.com/extoor/forgejo-runner-rebuild/actions/workflows/upstream.yml)
[![license](https://img.shields.io/github/license/extoor/forgejo-runner-rebuild)](LICENSE)

Два образи для [Forgejo Runner](https://code.forgejo.org/forgejo/runner) з власним демоном Docker, зібрані з випусків
upstream без відомих вразливостей HIGH / CRITICAL, для linux/amd64 і linux/arm64:

| Образ | Що це |
|---|---|
| `ghcr.io/extoor/forgejo-runner-rebuild/runner` | Forgejo Runner з вихідних кодів, свіжий Go й оновлені Go-модулі; Alpine лише із сертифікатами CA, працює як 1000:1000 |
| `ghcr.io/extoor/forgejo-runner-rebuild/dind` | Docker-in-Docker: dockerd і docker CLI зі статичного випуску, runc і shim containerd перезібрані; статичні емулятори QEMU реєструються в binfmt_misc під час старту; щоденне очищення |

На хості потрібен лише Docker: емуляція для збирань під інші архітектури йде з образу dind, розклад очищення — з
контейнера стеку.

## Теги

- `<version>-sec` — випуск (`13.3.0-sec`, `29.10.2-sec`); `-r<n>` додається під час перезбирання тієї ж версії
  upstream з нашими змінами (див. [CHANGELOG](CHANGELOG.md)). Git-тег — `<image>-<tag>`.
- `latest`, `sha-<commit>` — кожне збирання main; `weekly-<date>` — щотижневе перезбирання (свіжі базові образи й
  пакети Alpine).

У розгортаннях закріплюйте дайджест (`…:29.10.2-sec@sha256:…`).

## Використання

Стек compose:

```yaml
services:
  dind:
    image: ghcr.io/extoor/forgejo-runner-rebuild/dind:29.10.2-sec@sha256:<digest>
    privileged: true            # Docker-in-Docker; заодно реєструє binfmt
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
    user: "1000:1000"           # у групі сокета dind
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

### Налаштування dind

| Змінна | Типово | Значення |
|---|---|---|
| `BINFMT` | `on` | `off`: не реєструвати емулятори QEMU |
| `PRUNE_AT` | `04:30` | prune-loop.sh: час щоденного запуску, ГГ:ХХ у часовому поясі контейнера (`TZ`) |
| `PRUNE_UNTIL` | `72h` | prune-loop.sh: видаляти образи, зупинені контейнери, мережі, кеш збирання, старші за це; потім невикористані томи |
| `PRUNE_ON_START` | `no` | prune-loop.sh: `yes` — ще й очищення одразу після старту |

binfmt_misc — одна таблиця на все ядро: записи (прапорці `FP`) живуть до перезавантаження хоста, і будь-який контейнер
на хості може запускати образи емульованих архітектур. На amd64 образ реєструє `qemu-aarch64` і `qemu-arm`, на arm64 —
`qemu-x86_64`. Наявний запис не чіпається; запис без прапорця `F` (від пакетів хоста) у контейнерах не працює, про це
пишеться в лог.

## Відмінності від upstream

- **runner** (upstream: `runner/upstream.Dockerfile`): зібраний свіжим Go, статично, з Go-модулями з
  `RUNNER_GO_UPDATES`; є git (ним ранер клонує actions з `uses:`), немає bash, dumb-init (ранер для завдань у контейнерах;
  використовуйте `init: true`).
- **dind** (upstream: `dind/upstream/Dockerfile.{cli,dind}`): runc (статичний, без libpathrs) і
  containerd-shim-runc-v2 перезібрані свіжим Go з `DIND_GO_UPDATES`; немає buildx, compose, ctr, openssl, git,
  openssh-client, uidmap (немає TLS-порту, немає rootless); додано емулятори QEMU і два скрипти. Entrypoint-скрипти в
  `dind/upstream/` — з docker-library, без змін.

## Супровід

- `upstream.env` закріплює всі версії й коміти upstream; `./build-args.sh <image> args|version|tag` перетворює його на
  аргументи збирання й тег випуску.
- `./check-upstream.sh` (щодня у workflow upstream) повідомляє про нові випуски Runner / Docker, про версії runc /
  containerd, закріплені в moby, і про зміни вендорених файлів docker-library. Оновлення робляться вручну: виставити
  названі ним версії, коміти й контрольні суми, скинути `*_REVISION` образу в 1, додати запис у CHANGELOG.
- Dependabot оновлює базові образи Go / Alpine та actions; його pull request-и зливаються автоматично після тесту (крім
  мажорних). Щотижневе збирання підхоплює виправлення пакетів Alpine; щоденне сканування падає на будь-якій новій
  знахідці HIGH / CRITICAL у `latest`.

## Ліцензія

Файли цього репозиторію: [MIT](LICENSE). Образи містять Forgejo Runner (GPL-3.0-or-later), Docker / moby, runc,
containerd (Apache-2.0), QEMU (GPL-2.0) і пакети Alpine під їхніми власними ліцензіями.
