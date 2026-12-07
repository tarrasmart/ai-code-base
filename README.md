# ai-code-base

Scripts that build the Linux workspace base of Tarrasmart AI Code: Debian 13 (trixie) for `arm64` (release) and
`amd64` (debug), built with `mmdebstrap` from a pinned `snapshot.debian.org` timestamp so that anyone can rebuild it and
compare hashes. The toolpack package set (`runtime/toolpack/debset/`) is resolved from the same snapshot.

| Path | Holds |
|---|---|
| `runtime/base/` | Build, check, reproducibility and source-bundle scripts; package list; snapshot pin; hooks; `base.lock` (the base the current app pins). Its `README.md` explains each step |
| `runtime/toolpack/debset/` | The toolpack's Debian package list and the resolved package stanzas per architecture |
| `runtime/toolpack/toolpack.lock` | The toolpack the current app pins |

Build (needs Docker and network access; `out/arm64/` then holds the archive, its manifest and `SHA256SUMS`, to compare
with the hashes in `runtime/base/base.lock`):

```
sh runtime/base/build.sh arm64 out
sh runtime/base/repro-check.sh arm64 out
sh runtime/base/check.sh arm64 out
```

## GPL source offer

The base and the toolpack contain GPL software. The complete corresponding source (every Debian source package of the
base and the toolpack, PRoot and talloc as built into the app, and these scripts) is offered at
`https://code.tarrasmart.com/source`, for every released version. `runtime/base/sources.sh` assembles it; it runs in the
source repository, where the PRoot submodule lives.

## Licence

Apache License 2.0, full text in `LICENSE`. Copyright 2026 PT Tarrasmart Teknologi Indonesia. The names "Tarrasmart"
and "Tarrasmart AI Code", the Tarra character and the logos are not licensed by these files.

## How this repository is kept

This is a read-only mirror of folders of the private AI Code repository, exported from its `main` branch by a script
that copies only the listed folders and refuses secrets, private paths and large files. Each mirror commit is one
release, named by its date. Pull requests and issues are read; an accepted change is applied in the source repository
and arrives here with the next mirror commit. Contributions are accepted under this repository's licence and must be
your own work or yours to license.

Security problems: write to `code@tarrasmart.com` with the subject "[security]" (disclosure policy at
`https://code.tarrasmart.com/security`). The other public parts of AI Code and their licences: `https://code.tarrasmart.com/open-source`.
