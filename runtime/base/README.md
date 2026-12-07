# Workspace base build

Extracted from `runtime/base/README.md` of the Tarrasmart AI Code repository.

## Build

```
sh runtime/base/build.sh <arm64|amd64> <output folder>
sh runtime/base/repro-check.sh <arm64|amd64> <output folder>
sh runtime/base/check.sh <arm64|amd64> <output folder>
sh runtime/base/sources.sh <bundle folder> <output folder>/arm64/sources.tsv <output folder>/amd64/sources.tsv
```

Needs Docker (Linux, WSL or macOS) and network access. For `arm64` on an x86_64 host, `build.sh` registers
`qemu-user` through `tonistiigi/binfmt` when it is missing. Never commit the output.

## Inputs

| File | Holds |
|---|---|
| `snapshot.conf` | `SNAPSHOT` (snapshot.debian.org timestamp; also gives `SOURCE_DATE_EPOCH`), `BASE_REV`, the builder image digest, the qemu-user registration image digest |
| `packages.txt` | Package list, no recommends |
| `builder/Dockerfile` | Builder image: pinned Debian image plus `mmdebstrap`, `qemu-user-static` and tools from the same snapshot |
| `hooks/` | Run in order on the new root: prune docs and man pages (copyright files stay), `profile.d/tarra.sh`, `gai.conf`, `/etc/gitconfig` (`core.createObject=rename`), `sudo` script, helper symlinks, `/proc` stand-ins (`hooks/proc/`, a tree mirroring `/proc`), hard links to symlinks, clean-up of non-reproducible files; `build-inner.sh` then creates `/run/tarra` (0700), because `/run` is a mount while the hooks run |
| `build-inner.sh`, `manifest.sh` | Run in the container: bootstrap, pack, manifest |
| `check.sh`, `check-inner.sh` | Checks of a built base, in the container (below) |
| `sources.sh`, `sources-inner.sh` | GPL source bundle |
| `base.lock` | The base this app version pins (below) |

## Output, in `<output folder>/<arch>/`

- `base-13.<YYYYMMDD>.<BASE_REV>-<arch>.tar.gz`: tar sorted by name, owner 0:0, fixed mtime, `gzip -n -9`.
- `manifest.json` (packages, per-file path, type, mode, size, SHA-256, link target), compact JSON with
  sorted keys (RFC 8785 JCS bytes, the form the signature covers).
- `SHA256SUMS`, `rootfs-disk-bytes` (`du -sb` of the extracted root).

## Reproducibility

Same `snapshot.conf` gives the same archive and manifest bytes: pinned mirror, `SOURCE_DATE_EPOCH`, builder tools
from the snapshot, sorted tar, no gzip timestamp. `repro-check.sh` builds twice and compares SHA-256; it exits 1 on
any difference.

## Checks (`check.sh`)

Writes `checks.txt`, `licenses.tsv` and `sources.tsv` next to the archive; exit 1 on any failure.

- Sizes (MB = 10^6 B): archive warn above 150 MB, fail above 400 MB; extracted warn above 550 MB;
  fresh workspace (extracted plus the kept archive) warn above 750 MB, fail above 1.5 GB.
- 16 KB pages: every arm64 ELF needs each `PT_LOAD` with `p_align` of 16 KB or more and offset congruent to
  the address modulo 16 KB; one miss fails. The amd64 debug base is reported only (Debian amd64 is linked for 4 KB).
- Licences: one row per installed package with its source, section and the licences of its
  copyright file. A package outside Debian main or without copyright text fails. Copyleft packages (GPL, LGPL and
  the like) are separate programs and libraries of the base, shipped with their source in the bundle, and are listed,
  not refused. `sources.tsv` names every source package to bundle: each package's source plus its `Built-Using` and
  `Static-Built-Using` sources.

## Source bundle (`sources.sh`)

`base-<version>-sources.tar`: the Debian source packages of `sources.tsv` from the same snapshot (apt checks them
against the signed `Sources` index), proot at the commit of the `runtime/exec` submodule, the pinned talloc tarball
(SHA-256 from `gradle/libs.versions.toml`), these scripts at the build commit, `SOURCES.tsv`, `SHA256SUMS` and a
README. Sorted tar with fixed owners and mtime.
