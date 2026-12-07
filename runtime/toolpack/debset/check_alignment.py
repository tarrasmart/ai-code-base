#!/usr/bin/env python3
"""16 KB check of the Play-delivered Debian set for the arm64 lock.

Every ELF file inside every .deb that Packages-arm64 pins passes when each PT_LOAD has p_offset and p_vaddr that are
multiples of 16 KB, or congruent modulo 16 KB with p_align at least 16 KB: the rule of verifyNativeAlignment, which
cannot open .deb files (ar with xz-compressed data) inside the bundle. The .deb files are read from the Gradle payload
cache the staging task fills (<cache>/<sha256>/<file>).

Usage: python3 check_alignment.py <Packages-arm64> <payload cache folder>   (exit 0 clean, 1 on any problem)
"""

from __future__ import annotations

import io
import lzma
import struct
import sys
import tarfile
from pathlib import Path

PAGE = 16 * 1024
PT_LOAD = 1


def stanzas(text: str) -> list[dict[str, str]]:
    result = []
    for block in text.split("\n\n"):
        fields = {}
        for line in block.splitlines():
            if line and not line[0].isspace() and ":" in line:
                key, value = line.split(":", 1)
                fields[key] = value.strip()
        if fields:
            result.append(fields)
    return result


def ar_members(data: bytes) -> dict[str, bytes]:
    if not data.startswith(b"!<arch>\n"):
        raise ValueError("not an ar archive")
    members, at = {}, 8
    while at + 60 <= len(data):
        header = data[at : at + 60]
        name = header[:16].decode().strip().rstrip("/")
        size = int(header[48:58].decode().strip())
        members[name] = data[at + 60 : at + 60 + size]
        at += 60 + size + (size % 2)
    return members


def load_problems(elf: bytes) -> list[str]:
    if elf[4] != 2:
        return ["not a 64-bit ELF"]
    endian = "<" if elf[5] == 1 else ">"
    phoff = struct.unpack_from(endian + "Q", elf, 32)[0]
    phentsize, phnum = struct.unpack_from(endian + "HH", elf, 54)
    problems = []
    for index in range(phnum):
        at = phoff + index * phentsize
        kind = struct.unpack_from(endian + "I", elf, at)[0]
        if kind != PT_LOAD:
            continue
        offset, vaddr = struct.unpack_from(endian + "QQ", elf, at + 8)
        align = struct.unpack_from(endian + "Q", elf, at + 48)[0]
        both = offset % PAGE == 0 and vaddr % PAGE == 0
        congruent = offset % PAGE == vaddr % PAGE and align >= PAGE
        if not (both or congruent):
            problems.append(f"PT_LOAD offset {offset:#x} vaddr {vaddr:#x} align {align:#x}")
    return problems


def main(argv: list[str]) -> int:
    packages, cache = Path(argv[1]), Path(argv[2])
    problems, elves = [], 0
    for stanza in stanzas(packages.read_text()):
        name = stanza["Filename"].rsplit("/", 1)[-1]
        deb = cache / stanza["SHA256"] / name
        members = ar_members(deb.read_bytes())
        data_name = next(n for n in members if n.startswith("data.tar"))
        if not data_name.endswith(".xz"):
            problems.append(f"{name}: {data_name} is not xz")
            continue
        with tarfile.open(fileobj=io.BytesIO(lzma.decompress(members[data_name]))) as tar:
            for member in tar.getmembers():
                if not member.isfile() or member.size < 64:
                    continue
                handle = tar.extractfile(member)
                head = handle.read(64 * 1024) if handle else b""
                if head[:4] != b"\x7fELF":
                    continue
                elves += 1
                problems.extend(f"{name}!{member.name}: {p}" for p in load_problems(head))
    for line in problems:
        print(f"alignment: {line}", file=sys.stderr)
    print(f"{packages.name}: {elves} ELF files, {len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
