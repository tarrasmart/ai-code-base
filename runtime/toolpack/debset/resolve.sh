#!/bin/sh
# Usage: resolve.sh <arm64|amd64>
# Writes Packages-<arch>: the Debian packages that packages.txt needs on top of the workspace base, from the base's
# pinned snapshot (runtime/base/snapshot.conf). The stanzas are the snapshot's own (Filename, Size, SHA256), so the
# file is both the apt index the toolpack ships and the lock the Gradle staging task downloads and checks against.
set -eu
arch=${1:?arch: arm64 or amd64}
case "$arch" in arm64|amd64) ;; *) echo "arch must be arm64 or amd64" >&2; exit 2 ;; esac

here=$(cd "$(dirname "$0")" && pwd)
base=$(cd "$here/../../base" && pwd)
. "$base/snapshot.conf"

case "$(uname -m)" in x86_64) host=amd64 ;; aarch64) host=arm64 ;; *) host=unknown ;; esac
if [ "$arch" != "$host" ] && [ ! -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ]; then
  docker run --privileged --rm tonistiigi/binfmt --install arm64 > /dev/null
fi

# The platform's own manifest of the pinned index: a second platform of an index already pulled is refused by some
# Docker image stores ("cannot overwrite digest").
image="${BUILDER_IMAGE%@*}@$(docker buildx imagetools inspect "$BUILDER_IMAGE" --format \
  "{{range .Manifest.Manifests}}{{if and (eq .Platform.OS \"linux\") (eq .Platform.Architecture \"$arch\")}}{{.Digest}}{{end}}{{end}}")"

docker run --rm --platform "linux/$arch" \
  -v "$here":/debset -v "$base/packages.txt":/base-packages.txt:ro -e SNAPSHOT="$SNAPSHOT" -e ARCH="$arch" \
  -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" \
  "$image" sh -eu -c '
    printf "Acquire::Check-Valid-Until \"false\";\nAcquire::Retries \"5\";\n" > /etc/apt/apt.conf.d/99snapshot
    rm -f /etc/apt/sources.list.d/debian.sources
    printf "deb http://snapshot.debian.org/archive/debian/%s/ trixie main\n" "$SNAPSHOT" > /etc/apt/sources.list
    apt-get update -qq
    # The workspace base is installed first, so the set holds only what the base lacks.
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends $(cat /base-packages.txt) > /dev/null
    apt-get install -qq --print-uris --no-install-recommends $(cat /debset/packages.txt) \
      | sed -n "s/^.* \([^ ]*\)_\([^_ ]*\)_[^_ ]*\.deb .*$/\1=\2/p" | sed "s/%3a/:/g" | sort > /tmp/selected
    test -s /tmp/selected
    : > /tmp/Packages
    while read -r pv; do
      apt-cache show "$pv" | awk "BEGIN{RS=\"\"; ORS=\"\n\n\"} NR==1" >> /tmp/Packages
    done < /tmp/selected
    cp /tmp/Packages "/debset/Packages-$ARCH"
    chown "$HOST_UID:$HOST_GID" "/debset/Packages-$ARCH"
  '
echo "Packages-$arch: $(grep -c "^Package:" "$here/Packages-$arch") packages"
