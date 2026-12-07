#!/bin/sh
set -eu
root=$1

rm -f "$root/var/cache/ldconfig/aux-cache" "$root/etc/hostname" "$root/etc/resolv.conf" "$root/etc/machine-id" \
  "$root/var/lib/dbus/machine-id"
rm -rf "$root/var/log"/* "$root/var/cache/apt"/* "$root/var/lib/apt/lists"/* "$root/tmp"/* "$root/var/tmp"/* \
  "$root/run"/*
rm -f "$root/etc"/*- "$root/var/lib/dpkg"/*-old
find "$root" -name '*.pyc' -delete
