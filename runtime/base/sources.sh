#!/bin/sh
# Usage: sources.sh <output folder> <sources.tsv> [<sources.tsv> ...]
# Builds the GPL source bundle of a base: the Debian source packages that check.sh listed (every
# installed package's source plus its Built-Using sources), from the same snapshot; the proot source at the commit the
# app builds (the runtime/exec submodule) and the talloc release tarball (both from gradle/libs.versions.toml); and
# these build scripts. Writes <output>/base-<version>-sources.tar (reproducible: sorted, fixed owners and mtime).
# Needs Docker, git, curl and network access.
# SCRIPTS_REPO=<git checkout> takes the build scripts from that checkout instead (the public ai-code-base clone for a
# bundle that is published: the same code, comments as published); build-scripts.commit then names its origin URL.
set -eu
out=${1:?output folder}
shift
[ "$#" -gt 0 ] || { echo "give at least one sources.tsv from check.sh" >&2; exit 2; }

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
. "$here/snapshot.conf"
mkdir -p "$out"
out=$(cd "$out" && pwd)
version="13.$(printf '%s' "$SNAPSHOT" | cut -c 1-8).$BASE_REV"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/extra"
sort -u "$@" > "$work/extra/sources.tsv"

toml() { sed -n "s/^$1 = \"\\(.*\\)\"/\\1/p" "$repo/gradle/libs.versions.toml"; }
talloc=$(toml talloc)
talloc_sha=$(toml tallocSha256)
proot=$(toml proot)
proot_commit=$(git -C "$repo" ls-tree HEAD runtime/exec/src/main/cpp/proot | awk '$2 == "commit" { print $3 }')
if [ -z "$talloc" ] || [ -z "$talloc_sha" ] || [ -z "$proot" ] || [ -z "$proot_commit" ]; then
  echo "talloc or proot pin not found" >&2
  exit 1
fi

curl -fsSL --retry 5 -o "$work/extra/talloc-$talloc.tar.gz" "https://www.samba.org/ftp/talloc/talloc-$talloc.tar.gz"
printf '%s  %s\n' "$talloc_sha" "$work/extra/talloc-$talloc.tar.gz" | sha256sum -c --quiet

git init -q "$work/proot"
git -C "$work/proot" fetch -q --depth 1 https://github.com/termux/proot "$proot_commit"
[ "$(git -C "$work/proot" rev-parse FETCH_HEAD)" = "$proot_commit" ]
git -C "$work/proot" archive --format=tar --prefix="proot-$proot/" "$proot_commit" |
  gzip -n -9 > "$work/extra/proot-$proot-$(printf '%s' "$proot_commit" | cut -c 1-12).tar.gz"

scripts=${SCRIPTS_REPO:-$repo}
git -C "$scripts" archive --format=tar HEAD runtime/base | gzip -n -9 > "$work/extra/build-scripts.tar.gz"
if [ -n "${SCRIPTS_REPO:-}" ]; then
  printf '%s %s\n' "$(git -C "$scripts" remote get-url origin)" "$(git -C "$scripts" rev-parse HEAD)"
else
  git -C "$scripts" rev-parse HEAD
fi > "$work/extra/build-scripts.commit"

docker build -q -t tarra-base-builder:"$SNAPSHOT" \
  --build-arg BUILDER_IMAGE="$BUILDER_IMAGE" --build-arg SNAPSHOT="$SNAPSHOT" "$here/builder" > /dev/null

docker run --rm \
  -v "$here":/src:ro -v "$work/extra":/extra:ro -v "$out":/out \
  -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" -e SNAPSHOT="$SNAPSHOT" -e BASE_VERSION="$version" \
  tarra-base-builder:"$SNAPSHOT" sh /src/sources-inner.sh
