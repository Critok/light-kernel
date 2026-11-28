#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail

if [[ $# -ne 2 ]]; then
    echo "usage: $0 KERNEL_MODULE.SYMVERS MODULE_IMPORTS.TSV" >&2
    echo "imports format: module<TAB>symbol<TAB>0xCRC" >&2
    exit 2
fi

symvers=$1
imports=$2
[[ -r "$symvers" && -r "$imports" ]] || { echo "input not readable" >&2; exit 2; }

awk -F '\t' '
NR == FNR {
    crc[$2] = tolower($1)
    next
}
NF >= 3 {
    total++
    want = tolower($3)
    if (!($2 in crc)) { external++; next }
    if (crc[$2] == want) { matches++; next }
    mismatch++
    printf "MISMATCH\t%s\t%s\tmodule=%s\tkernel=%s\n", $1, $2, want, crc[$2]
}
END {
    printf "TOTAL_IMPORTS=%d\nKERNEL_MATCHES=%d\nKERNEL_MISMATCHES=%d\nEXTERNAL_OR_UNLISTED=%d\n", total, matches, mismatch, external
    if (mismatch) exit 1
}
' "$symvers" "$imports"
