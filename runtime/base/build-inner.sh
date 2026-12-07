#!/bin/sh
# Runs inside the builder container. Usage: build-inner.sh <arch>
# Environment: SNAPSHOT, BASE_REV, HOST_UID, HOST_GID, SRC (this folder), OUT (output folder).
set -eu
arch=$1
export LC_ALL=C
export TZ=UTC

ts=$(printf '%s' "$SNAPSHOT" | sed 's/^\(....\)\(..\)\(..\)T\(..\)\(..\)\(..\)Z$/\1-\2-\3T\4:\5:\6Z/')
SOURCE_DATE_EPOCH=$(date -u -d "$ts" +%s)
export SOURCE_DATE_EPOCH
BASE_VERSION="13.$(printf '%s' "$SNAPSHOT" | cut -c 1-8).$BASE_REV"
export SNAPSHOT BASE_VERSION

work=$(mktemp -d /work.XXXXXX)
trap 'rm -rf "$work"' EXIT
rootfs=$work/rootfs
umask 022

mirror=http://snapshot.debian.org/archive
include=$(paste -sd, "$SRC/packages.txt")

set --
for h in "$SRC"/hooks/[0-9]*.sh; do
  set -- "$@" "--customize-hook=sh $h \"\$1\""
done

mmdebstrap --mode=root --variant=minbase --architectures="$arch" --format=directory \
  --include="$include" \
  --aptopt='APT::Install-Recommends "false"' \
  --aptopt='Acquire::Check-Valid-Until "false"' \
  --aptopt='Acquire::Retries "5"' \
  "$@" \
  trixie "$rootfs" \
  "deb $mirror/debian/$SNAPSHOT/ trixie main" \
  "deb $mirror/debian-security/$SNAPSHOT/ trixie-security main"

find "$rootfs/dev" -mindepth 1 -delete
install -d -m 0700 "$rootfs/run/tarra"

dest=$OUT/$arch
mkdir -p "$dest"
archive=$dest/base-$BASE_VERSION-$arch.tar.gz

tar --sort=name --format=gnu --owner=0 --group=0 --numeric-owner --mtime="@$SOURCE_DATE_EPOCH" \
  --no-xattrs --no-acls --no-selinux -C "$rootfs" -cf - . | gzip -n -9 > "$archive.partial"
mv "$archive.partial" "$archive"

sh "$SRC/manifest.sh" "$rootfs" "$archive" "$arch" "$dest/manifest.json"

(cd "$dest" && sha256sum "$(basename "$archive")" manifest.json > SHA256SUMS)
du -sb "$rootfs" | cut -f 1 > "$dest/rootfs-disk-bytes"
chown -R "$HOST_UID:$HOST_GID" "$dest"
