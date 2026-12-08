#!/bin/sh
# Usage: repro-check.sh <arm64|amd64> <output folder>
# Builds the base twice into <output>/run1 and <output>/run2 and compares the archives and manifests byte for byte
# for reproducibility. Exit 0 only when both are identical. Only <output>/run1/<arch> and <output>/run2/<arch> are
# replaced, so the other arch's builds in the same folder stay (the base workflow lost run1/arm64 when the amd64
# check removed the whole run1 folder, and check.sh arm64 failed).
set -eu
arch=${1:?arch: arm64 or amd64}
out=${2:?output folder}
here=$(cd "$(dirname "$0")" && pwd)

for run in run1 run2; do
  rm -rf "${out:?}/$run/$arch"
  sh "$here/build.sh" "$arch" "$out/$run"
done

status=0
for f in $(cd "$out/run1/$arch" && ls base-*.tar.gz manifest.json); do
  a=$(sha256sum < "$out/run1/$arch/$f" | cut -d ' ' -f 1)
  b=$(sha256sum < "$out/run2/$arch/$f" | cut -d ' ' -f 1)
  if [ "$a" = "$b" ]; then
    echo "identical  $f  $a"
  else
    echo "DIFFERENT  $f  run1=$a  run2=$b"
    status=1
  fi
done
exit "$status"
