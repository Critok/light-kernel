#!/usr/bin/env bash
# Verify that a set of vendor kernel modules can load on a given kernel build,
# by comparing every imported symbol CRC against the kernel's Module.symvers.
#
# This is the acceptance gate described in AGENTS.md §4.3: a matching vermagic
# or a successful compile does NOT prove a module can load. Only symbol CRCs do.
#
# Usage:
#   ./verify-vendor-abi.sh KERNEL_Module.symvers VENDOR_MODULES_DIR
#
# Example:
#   ./verify-vendor-abi.sh out/Module.symvers ~/extracted/vendor_modules
#
# Exit codes:
#   0  all kernel-listed symbols match
#   1  CRC mismatch found (do NOT flash the resulting image)
#   2  usage or input error

set -euo pipefail

if [[ $# -ne 2 ]]; then
    sed -n '2,20p' "$0"
    exit 2
fi

symvers=$1
modules_dir=$2
script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

[[ -r "$symvers" ]] || { echo "error: cannot read $symvers" >&2; exit 2; }
[[ -d "$modules_dir" ]] || { echo "error: not a directory: $modules_dir" >&2; exit 2; }

shopt -s nullglob
modules=("$modules_dir"/*.ko)
shopt -u nullglob

if (( ${#modules[@]} == 0 )); then
    echo "error: no .ko files in $modules_dir" >&2
    exit 2
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

echo "kernel symvers : $symvers"
echo "vendor modules : $modules_dir (${#modules[@]} files)"
echo

python3 "$script_dir/extract-module-crcs.py" "${modules[@]}" > "$work/imports.tsv"

# The checker is NetHunter's awk script; keep semantics identical so results
# stay comparable with the published baseline (1073 / 994 / 0 / 79).
checker="$script_dir/check-symbol-crcs.sh"
if [[ ! -x "$checker" ]]; then
    echo "error: missing $checker" >&2
    exit 2
fi

set +e
"$checker" "$symvers" "$work/imports.tsv"
status=$?
set -e

echo
if (( status == 0 )); then
    echo "RESULT: PASS - every kernel-listed symbol matches."
    echo "        This is necessary, not sufficient: runtime CFI and userspace"
    echo "        interfaces still require device testing."
else
    echo "RESULT: FAIL - CRC mismatch. Do not flash this kernel." >&2
fi

exit $status
