#!/bin/sh
set -eu
root=$1

find "$root" -xdev -type f -links +1 -printf '%i\t%P\n' | LC_ALL=C sort -t "$(printf '\t')" -k1,1n -k2,2 |
  while IFS="$(printf '\t')" read -r inode path; do
    if [ "${prev_inode:-}" = "$inode" ]; then
      rel=$(realpath -m --relative-to="$(dirname "$root/$path")" "$root/$keeper")
      rm -f "$root/$path"
      ln -s "$rel" "$root/$path"
    else
      prev_inode=$inode
      keeper=$path
    fi
  done

if [ -n "$(find "$root" -xdev -type f -links +1 -print -quit)" ]; then
  echo "hard links remain after 30-hardlinks.sh" >&2
  exit 1
fi
