#!/bin/sh
set -eu
root=$1

if [ -d "$root/usr/share/doc" ]; then
  find "$root/usr/share/doc" -mindepth 1 ! -type d ! -name copyright -delete
  find "$root/usr/share/doc" -mindepth 1 -depth -type d -empty -delete
fi
rm -rf "$root/usr/share/man" "$root/usr/share/info" "$root/usr/share/groff" "$root/usr/share/lintian" \
  "$root/usr/share/bug"
