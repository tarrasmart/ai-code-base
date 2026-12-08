#!/bin/sh
# Runs inside the builder container. Usage: sources-inner.sh
# Environment: SNAPSHOT, BASE_VERSION, HOST_UID, HOST_GID. Reads /extra (sources.tsv, proot and talloc tarballs,
# build-scripts.tar.gz and .commit, from sources.sh) and writes /out/base-<version>-sources.tar.
set -eu
export LC_ALL=C
export TZ=UTC
tab=$(printf '\t')

ts=$(printf '%s' "$SNAPSHOT" | sed 's/^\(....\)\(..\)\(..\)T\(..\)\(..\)\(..\)Z$/\1-\2-\3T\4:\5:\6Z/')
epoch=$(date -u -d "$ts" +%s)
name=base-$BASE_VERSION-sources
work=$(mktemp -d /sources.XXXXXX)
trap 'rm -rf "$work"' EXIT
stage=$work/$name
mkdir -p "$stage/debian" "$stage/proot" "$stage/talloc" "$stage/build-scripts"

mirror=http://snapshot.debian.org/archive
printf 'deb-src %s/debian/%s/ trixie main\ndeb-src %s/debian-security/%s/ trixie-security main\n' \
  "$mirror" "$SNAPSHOT" "$mirror" "$SNAPSHOT" > /etc/apt/sources.list
apt-get update -qq

# apt checks each file against the signed Sources index of the snapshot. It downloads as root into the stage folder.
printf 'source\tversion\tfiles\n' > "$stage/SOURCES.tsv"
while IFS="$tab" read -r src ver; do
  (cd "$stage/debian" &&
    apt-get source -qq -o APT::Sandbox::User=root --download-only --only-source "$src=$ver" < /dev/null > /dev/null)
  files=$(apt-get source -qq --print-uris --only-source "$src=$ver" < /dev/null | awk '{ print $2 }' | sort |
    paste -sd ' ' -)
  [ -n "$files" ] || { echo "no files for $src $ver" >&2; exit 1; }
  for f in $files; do
    [ -f "$stage/debian/$f" ] || { echo "missing $f of $src $ver" >&2; exit 1; }
  done
  printf '%s\t%s\t%s\n' "$src" "$ver" "$files" >> "$stage/SOURCES.tsv"
done < /extra/sources.tsv

cp /extra/proot-*.tar.gz "$stage/proot/"
cp /extra/talloc-*.tar.gz "$stage/talloc/"
cp /extra/build-scripts.tar.gz /extra/build-scripts.commit "$stage/build-scripts/"

cat > "$stage/README.txt" <<EOF
Corresponding source of the Tarrasmart AI Code workspace base $BASE_VERSION (Debian 13, snapshot $SNAPSHOT).

debian/         Debian source packages (.dsc and the files it names) of every package installed in the base and of
                the sources those packages were built with (Built-Using), from snapshot.debian.org at $SNAPSHOT.
                SOURCES.tsv lists them. Unpack one with: dpkg-source -x <name>_<version>.dsc
proot/          PRoot (GPL-2.0), Termux fork, at the commit the app's libproot.so is built from.
talloc/         talloc (LGPL-3.0-or-later) release tarball, unmodified, used by proot.
build-scripts/  runtime/base at the commit in build-scripts.commit (with the repository URL when it names one): the
                scripts that build the base from these packages.
SHA256SUMS      SHA-256 of every file in this bundle.

Offer and every shipped base version: https://code.tarrasmart.com/source
EOF

(cd "$stage" && find . -type f -printf '%P\n' | sort | xargs -d '\n' sha256sum > "$work/SHA256SUMS")
mv "$work/SHA256SUMS" "$stage/SHA256SUMS"
find "$stage" -exec touch -h -d "@$epoch" {} +
tar --sort=name --format=gnu --owner=0 --group=0 --numeric-owner --mtime="@$epoch" --mode='u+rw,go+r,go-w' \
  -C "$work" -cf "/out/$name.tar.partial" "$name"
mv "/out/$name.tar.partial" "/out/$name.tar"
chown "$HOST_UID:$HOST_GID" "/out/$name.tar"
echo "$name.tar: $(wc -l < /extra/sources.tsv) Debian source packages, proot, talloc, build scripts"
