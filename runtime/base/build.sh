#!/bin/sh
# Usage: build.sh <arm64|amd64> <output folder>
# Builds the Debian 13 base in a pinned Docker builder. Output: <output>/<arch>/
set -eu
arch=${1:?arch: arm64 or amd64}
out=${2:?output folder}
case "$arch" in arm64|amd64) ;; *) echo "arch must be arm64 or amd64" >&2; exit 2 ;; esac

here=$(cd "$(dirname "$0")" && pwd)
. "$here/snapshot.conf"
mkdir -p "$out"
out=$(cd "$out" && pwd)

docker build -q -t tarra-base-builder:"$SNAPSHOT" \
  --build-arg BUILDER_IMAGE="$BUILDER_IMAGE" --build-arg SNAPSHOT="$SNAPSHOT" "$here/builder" > /dev/null

case "$(uname -m)" in x86_64) host=amd64 ;; aarch64) host=arm64 ;; *) host=unknown ;; esac
if [ "$arch" != "$host" ] && [ ! -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ]; then
  docker run --privileged --rm "$BINFMT_IMAGE" --install arm64 > /dev/null
fi

docker run --rm --privileged \
  -v "$here":/src:ro -v "$out":/out \
  -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" -e SNAPSHOT="$SNAPSHOT" -e BASE_REV="$BASE_REV" -e SRC=/src -e OUT=/out \
  tarra-base-builder:"$SNAPSHOT" sh /src/build-inner.sh "$arch"
