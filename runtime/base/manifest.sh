#!/bin/sh
# Usage: manifest.sh <rootfs> <archive> <arch> <out manifest.json>
# Needs SNAPSHOT, BASE_VERSION and SOURCE_DATE_EPOCH in the environment. Format: written as its JCS bytes
# (sorted keys, compact, no trailing newline), the bytes the signature covers.
set -eu
root=$1 archive=$2 arch=$3 out=$4
export LC_ALL=C
tab=$(printf '\t')
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cd "$root"

if find . -mindepth 1 \( -name "*$tab*" -o -name '*
*' -o -name '*\\*' \) -print -quit | grep -q .; then
  echo "path with tab, newline or backslash" >&2
  exit 1
fi
if find . -mindepth 1 ! -type f ! -type d ! -type l -print -quit | grep -q .; then
  echo "special file in the base" >&2
  exit 1
fi
if find . -type f -links +1 -print -quit | grep -q .; then
  echo "hard link in the base" >&2
  exit 1
fi

find . -mindepth 1 -type f -printf '%P\n' | sort | xargs -d '\n' sha256sum -b |
  sed 's/^\([0-9a-f]\{64\}\) \*\(.*\)$/\2\t\1/' > "$tmp/hashes"
find . -mindepth 1 -printf '%P\t%y\t%m\t%s\t%l\n' | sort > "$tmp/meta"

awk -F "$tab" -v OFS="$tab" '
function b64url(hex,   i, n, v, out, tbl) {
  tbl = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
  out = ""
  for (i = 1; i + 5 <= length(hex); i += 6) {
    v = hv(substr(hex, i, 2)) * 65536 + hv(substr(hex, i + 2, 2)) * 256 + hv(substr(hex, i + 4, 2))
    out = out substr(tbl, int(v / 262144) + 1, 1) substr(tbl, int(v / 4096) % 64 + 1, 1) \
              substr(tbl, int(v / 64) % 64 + 1, 1) substr(tbl, v % 64 + 1, 1)
  }
  n = length(hex) - i + 1
  if (n == 4) {
    v = hv(substr(hex, i, 2)) * 256 + hv(substr(hex, i + 2, 2))
    out = out substr(tbl, int(v / 1024) + 1, 1) substr(tbl, int(v / 16) % 64 + 1, 1) substr(tbl, (v % 16) * 4 + 1, 1)
  } else if (n == 2) {
    v = hv(substr(hex, i, 2))
    out = out substr(tbl, int(v / 4) + 1, 1) substr(tbl, (v % 4) * 16 + 1, 1)
  }
  return out
}
function hv(s,   a, b) {
  a = index("0123456789abcdef", substr(s, 1, 1)) - 1
  b = index("0123456789abcdef", substr(s, 2, 1)) - 1
  return a * 16 + b
}
function oct(s,   i, v) {
  v = 0
  for (i = 1; i <= length(s); i++) v = v * 8 + substr(s, i, 1)
  return v
}
NR == FNR { h[$1] = $2; next }
{
  hash = ($2 == "f") ? b64url(h[$1]) : ""
  print $1, $2, oct($3), $4, hash, $5
}' "$tmp/hashes" "$tmp/meta" > "$tmp/files.tsv"

dpkg-query --admindir="$root/var/lib/dpkg" -W -f '${binary:Package}\t${Version}\n' | sort > "$tmp/packages.tsv"
# Each package's file list as dpkg wrote it (`info/<package>.list`, `/.` left out), so Repair takes what to check from
# the signed manifest, never from the live database.
while IFS="$tab" read -r name _; do
  list="var/lib/dpkg/info/$name.list"
  # For a foreign root `${binary:Package}` qualifies every package (`tar:arm64`), but dpkg names the records of a
  # package that is not `Multi-Arch: same` without the architecture (`tar.list`).
  [ -f "$list" ] || list="var/lib/dpkg/info/${name%%:*}.list"
  [ -f "$list" ] || continue
  grep -v '^/\.$' "$list" | awk -v n="$name" -v OFS="$tab" '{ print n, $0 }'
done < "$tmp/packages.tsv" > "$tmp/owned.tsv"

archive_sha=$(sha256sum "$archive" | cut -d ' ' -f 1 | tr a-f A-F | basenc -d --base16 | basenc --base64url | tr -d '=')
archive_size=$(stat -c %s "$archive")
extracted=$(awk -F "$tab" '$2 == "f" { s += $4 } END { printf "%d", s }' "$tmp/files.tsv")
count=$(wc -l < "$tmp/files.tsv")

jq -S -c -j -n -R \
  --arg version "$BASE_VERSION" --arg snapshot "$SNAPSHOT" --arg arch "$arch" \
  --arg aname "$(basename "$archive")" --argjson asize "$archive_size" --arg asha "$archive_sha" \
  --argjson extracted "$extracted" --argjson count "$count" --argjson created "$((SOURCE_DATE_EPOCH * 1000))" \
  --rawfile files "$tmp/files.tsv" --rawfile pkgs "$tmp/packages.tsv" --rawfile owned "$tmp/owned.tsv" '
  ( reduce ($owned | split("\n")[] | select(length > 0) | split("\t")) as $o
      ({}; .[$o[0]] += [ $o[1:] | join("\t") ]) ) as $lists
  | {
    v: 1,
    baseVersion: $version,
    debian: "13",
    snapshot: $snapshot,
    arch: $arch,
    archive: { name: $aname, size: $asize, sha256: $asha },
    extractedSize: $extracted,
    fileCount: $count,
    createdAt: $created,
    sources: "https://code.tarrasmart.com/source",
    packages: [ $pkgs | split("\n")[] | select(length > 0) | split("\t") | .[0:2] + [ $lists[.[0]] // [] ] ],
    files: [ $files | split("\n")[] | select(length > 0) | split("\t")
      | [ .[0], .[1], (.[2] | tonumber), (.[3] | tonumber),
          (if .[4] == "" then null else .[4] end),
          (if .[1] == "l" then .[5] else null end) ] ]
  }' > "$out"
