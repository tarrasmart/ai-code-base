#!/bin/sh
# Runs inside the builder container. Usage: check-inner.sh <arch> <folder with base-*.tar.gz>
# Environment: HOST_UID, HOST_GID. Writes checks.txt, licenses.tsv and sources.tsv into the folder.
set -eu
arch=$1 dir=$2
export LC_ALL=C
tab=$(printf '\t')

set -- "$dir"/base-*-"$arch".tar.gz
[ -f "$1" ] || { echo "no base archive in $dir" >&2; exit 1; }
archive=$1

work=$(mktemp -d /check.XXXXXX)
trap 'rm -rf "$work"' EXIT
root=$work/root
mkdir "$root"
tar -xzf "$archive" -C "$root"

report=$dir/checks.txt
: > "$report"
status=0
say() { printf '%s\n' "$*" | tee -a "$report"; }
fail() { say "FAIL  $*"; status=1; }

# Sizes (MB = 10^6 bytes). The fresh workspace is the extracted base plus the kept archive; the home
# skeleton the app writes is a few KB.
packed=$(stat -c %s "$archive")
extracted=$(du -sb "$root" | cut -f 1)
fresh=$((extracted + packed))
size() { # name bytes target limit (0: none)
  if [ "$4" -gt 0 ] && [ "$2" -gt "$4" ]; then
    fail "size  $1 $2 B above the limit $4 B"
  elif [ "$2" -gt "$3" ]; then
    say "WARN  size  $1 $2 B above the target $3 B"
  elif [ "$4" -gt 0 ]; then
    say "OK    size  $1 $2 B (target $3 B, limit $4 B)"
  else
    say "OK    size  $1 $2 B (target $3 B)"
  fi
}
size "archive" "$packed" 150000000 400000000
size "extracted" "$extracted" 550000000 0
size "fresh workspace" "$fresh" 750000000 1500000000

# 16 KB alignment of every ELF: each PT_LOAD has p_align >= 16 KB and offset congruent to vaddr mod 16 KB.
find "$root" -type f -size +51c -exec sh -c '
  for f; do
    [ "$(head -c 4 "$f" | od -An -tx1 | tr -d " \n")" = 7f454c46 ] && printf "%s\n" "$f"
  done' sh {} + | sort > "$work/elves"
elves=$(wc -l < "$work/elves")
: > "$work/misaligned"
while IFS= read -r f; do
  readelf -lW "$f" 2>/dev/null | gawk -v f="${f#"$root"/}" '
    $1 == "LOAD" {
      off = strtonum($2); vaddr = strtonum($3); align = strtonum($NF)
      if (align < 16384 || (vaddr - off) % 16384 != 0) printf "%s %s %s %s\n", f, $2, $3, $NF
    }' >> "$work/misaligned"
done < "$work/elves"
misaligned=$(cut -d ' ' -f 1 "$work/misaligned" | sort -u | wc -l)
if [ "$arch" = arm64 ]; then
  if [ "$misaligned" -gt 0 ]; then
    fail "elf   $misaligned of $elves arm64 ELF files miss 16 KB PT_LOAD alignment:"
    sed 's/^/      /' "$work/misaligned" | tee -a "$report"
  else
    say "OK    elf   all $elves arm64 ELF files have 16 KB PT_LOAD alignment"
  fi
else
  say "INFO  elf   $misaligned of $elves amd64 ELF files below 16 KB alignment (debug base, 4 KB pages; the rule is for arm64)"
fi

# Licences. Every package comes from Debian main (DFSG-free); its copyright file is in the base
# (hooks/10-prune.sh keeps them; a package whose doc folder was a symlink uses the copyright of a package built from
# the same source). Copyleft packages are separate programs and libraries of the base, shipped with their sources in
# the source bundle (sources.sh); they are recorded, not refused. A package outside main or without copyright text
# fails. sources.tsv lists every source package to bundle: each package's source and its Built-Using and
# Static-Built-Using sources (Debian Policy).
gawk -v FS="\n" -v RS="" -v OFS="$tab" '
  function field(name,   i, v, n) {
    v = ""
    for (i = 1; i <= NF; i++) {
      if (index($i, name ": ") == 1) {
        v = substr($i, length(name) + 3)
        for (n = i + 1; n <= NF && substr($n, 1, 1) == " "; n++) v = v " " substr($n, 2)
        return v
      }
    }
    return v
  }
  {
    if (field("Status") != "install ok installed") next
    pkg = field("Package"); ver = field("Version"); src = field("Source")
    srcver = ver
    if (src == "") src = pkg
    if (match(src, / \((.*)\)$/, m)) { srcver = m[1]; src = substr(src, 1, RSTART - 1) }
    print pkg, ver, field("Architecture"), src, srcver, field("Section"), \
      field("Built-Using") ", " field("Static-Built-Using")
  }' "$root/var/lib/dpkg/status" | sort > "$work/packages"

{
  cut -f 4,5 "$work/packages"
  cut -f 7 "$work/packages" | tr ',' '\n' | sed -n 's/^ *\([^ ]*\) (= \([^)]*\)).*$/\1\t\2/p'
} | sort -u > "$dir/sources.tsv"

printf 'package\tversion\tarch\tsource\tsource_version\tsection\tterms\tlicences\n' > "$dir/licenses.tsv"
while IFS="$tab" read -r pkg ver parch src srcver section _; do
  name=${pkg%%:*}
  copyright=$root/usr/share/doc/$name/copyright
  if [ ! -f "$copyright" ]; then
    copyright=
    for other in $(awk -F "$tab" -v s="$src" '$4 == s { print $1 }' "$work/packages"); do
      if [ -f "$root/usr/share/doc/${other%%:*}/copyright" ]; then
        copyright=$root/usr/share/doc/${other%%:*}/copyright
        break
      fi
    done
  fi
  case "$section" in
    contrib/*|non-free/*|non-free-firmware/*) fail "licence  $pkg is from $section, not Debian main" ;;
  esac
  if [ -z "$copyright" ]; then
    fail "licence  $pkg has no copyright file in the base"
    continue
  fi
  if grep -q '^Format:' "$copyright"; then
    licences=$(sed -n 's/^License: *\(.*[^ ]\) *$/\1/p' "$copyright" | sort -u | paste -sd ';' -)
  else
    licences=$(gawk '
      /GNU (Library|Lesser) General Public License/ { l["LGPL"] = 1; next }
      /GNU General Public License|GNU GPL/ { l["GPL"] = 1 }
      /Permission is hereby granted, free of charge/ { l["MIT"] = 1 }
      /Redistribution and use in source and binary forms/ { l["BSD"] = 1 }
      /Info-ZIP/ { l["Info-ZIP"] = 1 }
      /[Pp]ublic [Dd]omain/ { l["public-domain"] = 1 }
      END {
        n = 0; for (k in l) out[++n] = k; asort(out)
        s = ""; for (i = 1; i <= n; i++) s = s (i > 1 ? ";" : "") out[i]
        print s
      }
    ' "$copyright")
    [ -n "$licences" ] || licences="see /usr/share/doc/$name/copyright"
  fi
  if printf '%s' "$licences" | grep -Eq 'GPL|Artistic|GFDL|MPL|EPL|CDDL'; then
    terms="copyleft: separate program or library of the base, source bundled"
  else
    terms=permissive
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$pkg" "$ver" "$parch" "$src" "$srcver" "$section" "$terms" "$licences" \
    >> "$dir/licenses.tsv"
done < "$work/packages"

packages=$(($(wc -l < "$dir/licenses.tsv") - 1))
copyleft=$(grep -c "${tab}copyleft:" "$dir/licenses.tsv" || true)
sources=$(wc -l < "$dir/sources.tsv")
say "OK    licence  $packages packages listed ($copyleft copyleft, sources bundled), $sources source packages to bundle"
if [ "$status" -eq 0 ]; then say "PASS  $arch"; else say "FAILED  $arch"; fi
chown "$HOST_UID:$HOST_GID" "$report" "$dir/licenses.tsv" "$dir/sources.tsv"
exit "$status"
