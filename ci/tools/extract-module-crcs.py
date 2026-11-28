#!/usr/bin/env python3
"""Extract imported symbol CRCs from Linux 4.19 kernel modules (.ko).

Linux 4.19 __versions section layout (include/linux/module.h:38):

    struct modversion_info {
        unsigned long crc;            /* 8 bytes on 64-bit */
        char name[MODULE_NAME_LEN];   /* 56 bytes */
    };                                /* 64 bytes total */

Each entry is 64 bytes on aarch64, NOT an offset table.

Usage:
    ./extract-module-crcs.py module1.ko [module2.ko ...] > imports.tsv

Output format (TAB separated), suitable for check-symbol-crcs.sh:
    module<TAB>symbol<TAB>0xCRC

Note: a symbol imported by several modules appears once per module.
The ABI checker aggregates them; duplicate rows are harmless.
"""

import glob
import struct
import sys


def sections(data):
    """Parse ELF64 section headers."""
    if data[:4] != b"\x7fELF" or data[4] != 2:
        raise ValueError("not an ELF64 file")

    shoff, = struct.unpack_from("<Q", data, 0x28)
    shentsize, shnum, shstrndx = struct.unpack_from("<HHH", data, 0x3A)

    secs = []
    for i in range(shnum):
        off = shoff + i * shentsize
        name_off, sh_type, _flags, _addr, sh_offset, sh_size, _link, _info, _align, _ent = (
            struct.unpack_from("<IIQQQQIIQQ", data, off)
        )
        secs.append({"name_off": name_off, "off": sh_offset, "size": sh_size})

    shstr = secs[shstrndx]
    strtab = data[shstr["off"]:shstr["off"] + shstr["size"]]
    for s in secs:
        n = s["name_off"]
        end = strtab.find(b"\0", n)
        s["name"] = strtab[n:end].decode(errors="replace")

    return secs


def imports(path):
    """Return [(symbol, crc), ...] for one module."""
    with open(path, "rb") as fh:
        data = fh.read()

    by_name = {s["name"]: s for s in sections(data)}
    versions = by_name.get("__versions")
    if not versions:
        return []

    entry_size = 64
    count = versions["size"] // entry_size
    out = []
    for i in range(count):
        off = versions["off"] + i * entry_size
        crc, = struct.unpack_from("<Q", data, off)
        name = data[off + 8:off + 64].split(b"\0")[0].decode(errors="replace")
        if name:
            out.append((name, crc))
    return out


def main(argv):
    if len(argv) < 2:
        print(__doc__, file=sys.stderr)
        return 2

    paths = []
    for arg in argv[1:]:
        paths.extend(glob.glob(arg) if any(c in arg for c in "*?[") else [arg])

    total = 0
    for path in sorted(paths):
        try:
            syms = imports(path)
        except Exception as exc:  # noqa: BLE001 - report and continue
            print(f"warning: {path}: {exc}", file=sys.stderr)
            continue
        total += len(syms)
        base = path.rsplit("/", 1)[-1]
        for name, crc in syms:
            print(f"{base}\t{name}\t0x{crc:08x}")

    print(f"extracted {total} imports from {len(paths)} modules", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
