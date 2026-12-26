#!/usr/bin/env bash
# Makes a t3os disk image that starts by itself. No installer, and nothing to erase but the card.
#
#   stick/image.sh pi           a Raspberry Pi 4, 5 or CM4 (write it with stick/flash.sh or
#                               Raspberry Pi Imager)
#   stick/image.sh vm [ARCH]    a virtual machine: arm64 for Apple silicon, amd64 for a PC.
#                               Default: the processor of this computer
#   stick/image.sh seed         only the cloud-init file, for a machine that already runs Ubuntu 26.04
#
# T3OS_PARTS says what to install, with commas. The default is `browser`: Chrome without a
# screen. The other settings are in build.sh, also T3OS_CONFIG.
#
# Output: stick/.cache/t3os-<target>.img. It holds the Wi-Fi password, the Tailscale key and
# the SSH host key until the first start, so keep the file private.
# Needs curl, python3, ssh-keygen and mtools. Works on macOS and Linux.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
cache=$here/.cache
ubuntu=https://cdimage.ubuntu.com/releases/26.04/release
size=16 # GB of a virtual disk. The file takes only what is used
unfinished= # half an image, deleted when something fails
trap '[[ -z $unfinished ]] || rm -f "$unfinished"' EXIT

die() { echo "image: $*" >&2; exit 1; }
usage() { awk 'NR > 1 { if (!sub(/^# ?/, "")) exit; print }' "$0" >&2; exit 2; }

need() {
  local tool missing=
  for tool; do command -v "$tool" >/dev/null || missing+=" $tool"; done
  [[ -z $missing ]] || die "install these first:$missing (mcopy is in the package mtools)"
}

sha256() { # <file>
  if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1
}

# Goes on where a stopped download ended.
fetch() { # <name> <sha256>
  local file=$cache/$1
  [[ ! -s $file ]] || return 0
  echo "image: downloading $1"
  curl -fL -C - --retry 5 -o "$file.part" "$ubuntu/$1"
  if [[ $(sha256 "$file.part") != "$2" ]]; then
    rm -f "$file.part"
    die "$1 has the wrong checksum. Run this again"
  fi
  mv "$file.part" "$file"
}

# macOS has no xz, and Python has it. Empty blocks stay empty, so the file is small.
unpack() { # <file.xz> <image> <size in GB, or 0 to keep it>
  python3 - "$1" "$2" "$3" <<'PY'
import lzma, os, sys
source, image, size = sys.argv[1], sys.argv[2], int(sys.argv[3]) * 10**9
empty = bytes(1 << 20)
with lzma.open(source) as packed, open(image, "wb") as disk:
    while block := packed.read(1 << 20):
        if block == empty[:len(block)]:
            disk.seek(len(block), os.SEEK_CUR)
        else:
            disk.write(block)
    disk.truncate(max(disk.tell(), size))
PY
}

seed() { # <target>
  T3OS_TARGET=$1 "$here/build.sh" seed
}

image() { # <target> <name of the Ubuntu image> <sha256> <start of the cloud-init partition> <GB>
  local target=$1 base=$2 hash=$3 start=$4 gb=$5
  local out=$cache/t3os-$target.img
  need curl python3 ssh-keygen mcopy
  mkdir -p "$cache"
  seed "$target"
  fetch "$base" "$hash"
  echo "image: unpacking"
  umask 077
  rm -f "$out" "$out.part"
  unfinished=$out.part
  unpack "$cache/$base" "$out.part" "$gb"
  printf 'instance-id: t3os-%s\n' "$(<"$cache/stage/t3os/build-id")" >"$cache/stage/meta-data"
  mcopy -o -i "$out.part@@$((start * 512))" "$cache/stage/user-data" "$cache/stage/meta-data" ::/
  mv "$out.part" "$out"
  unfinished=
  echo "image: $out is ready"
}

pi() {
  image pi "ubuntu-26.04.1-preinstalled-server-arm64+raspi.img.xz" \
    d59ef9c6e85b906995501f166d00726ab80b59be7b65cdeac0fa31b996053e13 2048 0
}

vm() {
  case ${1:-$(uname -m)} in
    arm64 | aarch64)
      image vm ubuntu-26.04.1-preinstalled-server-arm64.img.xz \
        189b1aec3eaf9544a51dba4e6ac3f4d5d24fd1031ed0263fa5ea78f1824934c1 206848 "$size" ;;
    amd64 | x86_64)
      image vm ubuntu-26.04.1-preinstalled-server-amd64.img.xz \
        80c3b730202a1b02997950d3b08f519550ae97042be9d318ccb5f01cc56c2137 227328 "$size" ;;
    *) die "no image for the processor '$1'. Use arm64 or amd64" ;;
  esac
}

case ${1:-} in
  pi) pi ;;
  vm) vm "${2:-}" ;;
  seed) seed vm ;;
  *) usage ;;
esac
