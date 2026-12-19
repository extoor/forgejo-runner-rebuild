#!/bin/sh
# Removes what jobs left in the Docker daemon of DOCKER_HOST, once a day at PRUNE_AT (HH:MM in the container's time
# zone, TZ; default 04:30): images, stopped containers, networks and build cache older than PRUNE_UNTIL (default
# 72h), then unused volumes. What a running job uses stays. Meant as its own container next to dind, as a non-root
# user in the group of the dind socket; the docker CLI keeps its config in DOCKER_CONFIG (default /tmp/.docker).
# PRUNE_ON_START=yes also prunes once right after the start (tests). The loop sleeps until the next run (no
# polling); a failed prune is logged and retried the next day.
set -eu

at=${PRUNE_AT:-04:30}
until=${PRUNE_UNTIL:-72h}
export DOCKER_CONFIG="${DOCKER_CONFIG:-/tmp/.docker}"

case "$at" in
  [0-2][0-9]:[0-5][0-9]) ;;
  *) echo "prune: bad PRUNE_AT '$at' (HH:MM)" >&2; exit 2 ;;
esac
case "$until" in
  *[!0-9hms]* | '') echo "prune: bad PRUNE_UNTIL '$until' (e.g. 72h)" >&2; exit 2 ;;
esac
: "${DOCKER_HOST:?prune: DOCKER_HOST is not set}"

log() { echo "$(date '+%Y-%m-%dT%H:%M:%S%z') prune: $*"; }

seconds_until() { # seconds from now to the next HH:MM
  now=$(date +%s)
  next=$(date -d "$(date +%Y-%m-%d) $1:00" +%s)
  [ "$next" -gt "$now" ] || next=$((next + 86400))
  echo $((next - now))
}

prune() {
  log "start"
  if docker system prune --all --force --filter "until=$until" && docker volume prune --all --force; then
    log "done"
  else
    log "failed (exit $?), next try at the next run"
  fi
}

log "daily at $at ($(date +%Z)), older than $until, daemon $DOCKER_HOST"
trap 'log "stopping"; exit 0' TERM INT
[ "${PRUNE_ON_START:-no}" != yes ] || prune
while :; do
  wait_s=$(seconds_until "$at")
  log "next run in ${wait_s}s"
  # sleep in the background so TERM is handled at once
  sleep "$wait_s" &
  wait $!
  prune
done
