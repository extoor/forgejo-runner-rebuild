#!/bin/sh
# Registers the static QEMU user emulators of this image in binfmt_misc, then starts dockerd through the upstream
# entrypoint (dockerd-entrypoint.sh). Needs a privileged container (it is one anyway, for Docker-in-Docker).
#
# binfmt_misc is one table for the whole kernel: the entries stay after this container stops, until the host reboots,
# and every container on the host can use them. The F flag makes the kernel open the emulator now, so it also works
# inside containers that do not have the file; P keeps argv[0] (QEMU reads it from AT_FLAGS).
# An entry that already exists is left alone: one made by an earlier start of this image, or by the host's own
# packages (qemu-user-static / binfmt-support); without the F flag the latter will not work in containers, which is
# reported. BINFMT=off skips all of this.
#
# Magic and mask: QEMU's scripts/qemu-binfmt-conf.sh.
set -eu

dir=/proc/sys/fs/binfmt_misc

log() { echo "binfmt: $*" >&2; }

register() { # name, magic, mask
  name=$1 magic=$2 mask=$3
  qemu=$(command -v "$name") || { log "$name is missing from the image"; return 1; }
  if [ -e "$dir/$name" ]; then
    if grep -q '^flags:.*F' "$dir/$name"; then
      log "$name already registered ($(grep '^interpreter' "$dir/$name"))"
    else
      log "$name is registered without the F flag (by the host?): containers cannot use it; remove it on the host"
    fi
    return 0
  fi
  log "registering $name ($qemu, flags FP)"
  # one write without a newline: the kernel takes the rule and reports fewer bytes than a trailing "\n" would add,
  # which makes printf fail on the retry of the rest
  if ! printf ':%s:M::%s:%s:%s:FP' "$name" "$magic" "$mask" "$qemu" >"$dir/register"; then
    log "registering $name failed"
    return 1
  fi
  log "$name registered"
}

if [ "${BINFMT:-on}" = off ]; then
  log "BINFMT=off: not registering"
else
  log "start ($(uname -m))"
  if [ ! -e "$dir/register" ]; then
    log "mounting binfmt_misc"
    mount -t binfmt_misc binfmt_misc "$dir"
  fi
  # the native architecture needs no emulator
  case "$(uname -m)" in
    x86_64)
      register qemu-aarch64 '\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\xb7\x00' \
        '\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff'
      register qemu-arm '\x7fELF\x01\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x28\x00' \
        '\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff'
      ;;
    aarch64)
      register qemu-x86_64 '\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x3e\x00' \
        '\xff\xff\xff\xff\xff\xfe\xfe\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff'
      # 32-bit arm is left to the CPU (AArch32): a binfmt entry would take precedence over native execution
      ;;
    *) log "no emulators for $(uname -m)" ;;
  esac
fi

exec dockerd-entrypoint.sh "$@"
