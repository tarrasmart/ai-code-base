#!/bin/sh
# Usage: check.sh <arm64|amd64> <output folder>
# Checks a built base in <output>/<arch>/ (from build.sh) inside the pinned builder image: sizes against, the 16
# KB alignment of every arm64 ELF, and the licence of every Debian package Writes checks.txt, licenses.tsv and
# sources.tsv next to the archive. Exit 1 on a failure.
set -eu
arch=${1:?arch: arm64 or amd64}
out=${2:?output folder}
case "$arch" in arm64|amd64) ;; *) echo "arch must be arm64 or amd64" >&2; exit 2 ;; esac

here=$(cd "$(dirname "$0")" && pwd)
. "$here/snapshot.conf"
if [ ! -d "$out/$arch" ]; then
  echo "no build in $out/$arch: run build.sh $arch $out (or repro-check.sh) first" >&2
  exit 1
fi
out=$(cd "$out/$arch" && pwd)

docker build -q -t tarra-base-builder:"$SNAPSHOT" \
  --build-arg BUILDER_IMAGE="$BUILDER_IMAGE" --build-arg SNAPSHOT="$SNAPSHOT" "$here/builder" > /dev/null

docker run --rm \
  -v "$here":/src:ro -v "$out":/out \
  -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" \
  tarra-base-builder:"$SNAPSHOT" sh /src/check-inner.sh "$arch" /out
