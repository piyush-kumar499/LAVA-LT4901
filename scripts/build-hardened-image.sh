#!/bin/sh
# Build a hardened crDroid 12.12 GSI image for the LAVA LT4901.
#
# Usage:
#   build-hardened-image.sh <input-gsi.img> <output-hardened.img> [-f]
#
# What it does:
#   1. Deletes ManagedProvisioning (the only component that can silently become
#      device owner) and its RRO overlay.
#   2. Blocks the zero-touch / Android Management endpoints in /system/etc/hosts.
#   3. Replaces /system/etc/00-fix-metadata.sh with the boot-loop fix that mounts
#      (and if necessary formats) the real metadata partition.
#   4. Zeroes the stale AVB hash-tree/footer tail so the modified ext4 image is
#      not rejected by dm-verity on an unlocked bootloader.
#   5. Runs e2fsck and verifies every patch.
#
# Requirements: WSL Alpine (or any Linux) with e2fsprogs (debugfs, e2fsck,
# dumpe2fs). The input image must be the exact crDroid 12.12 GSI build listed
# in resources/gsi-download.md. Do not run this on a stock vendor image.

set -eu

usage() {
    echo "usage: $0 <input-gsi.img> <output-hardened.img> [-f]" >&2
    exit 2
}

[ $# -ge 2 ] || usage
SRC=$1
OUT=$2
FORCE=0
[ "${3:-}" = "-f" ] && FORCE=1

[ -f "$SRC" ] || { echo "ERROR: input not found: $SRC" >&2; exit 1; }
[ "$SRC" != "$OUT" ] || { echo "ERROR: input and output must differ" >&2; exit 1; }
if [ -e "$OUT" ] && [ "$FORCE" -ne 1 ]; then
    echo "ERROR: output exists: $OUT (use -f to overwrite)" >&2
    exit 1
fi

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(dirname "$SCRIPT_DIR")
HOSTS_ADD="$ROOT/resources/hosts-additions.txt"
META_SCRIPT="$ROOT/resources/00-fix-metadata.sh"
[ -f "$HOSTS_ADD" ] || { echo "ERROR: missing $HOSTS_ADD" >&2; exit 1; }
[ -f "$META_SCRIPT" ] || { echo "ERROR: missing $META_SCRIPT" >&2; exit 1; }

for t in debugfs e2fsck dumpe2fs dd cp mktemp awk sed grep tr stat wc; do
    command -v "$t" >/dev/null 2>&1 || { echo "ERROR: missing tool: $t" >&2; exit 1; }
done

MP_DIR=/system/priv-app/ManagedProvisioning
MP_APK=$MP_DIR/ManagedProvisioning.apk
MP_OVERLAY=/system/product/overlay/ManagedProvisioning__crdroid_gsi__auto_generated_rro_product.apk
HOSTS=/system/etc/hosts
META=/system/etc/00-fix-metadata.sh

IMG=$OUT

dbg() { debugfs "$@" "$IMG" 2>/dev/null; }
dbgw() { debugfs -w "$@" "$IMG" >/dev/null 2>&1; }

exists() {
    dbg -R "stat $1" | grep -q '^Inode:'
}

# Replace a file in place, preserving its inode and SELinux xattr.
# The new content must fit in the blocks already allocated to the file and
# those blocks must be contiguous (true for these two single-block files).
replace_inplace() {
    path=$1
    newfile=$2
    size=$(wc -c < "$newfile")
    stat_out=$(dbg -R "stat $path")
    blockcount=$(echo "$stat_out" | awk '/Blockcount:/{print $NF}')
    [ -n "$blockcount" ] || { echo "ERROR: cannot stat $path" >&2; exit 1; }
    capacity=$((blockcount * 512))
    if [ "$size" -gt "$capacity" ]; then
        echo "ERROR: $path needs $size bytes but only $capacity are allocated." >&2
        echo "       Do not enlarge this file for this GSI build." >&2
        exit 1
    fi
    need=$(( (size + 4095) / 4096 ))
    blocks=$(dbg -R "blocks $path" | tr -s ' \n' '\n' | sed '/^$/d')
    first=$(echo "$blocks" | sed -n '1p')
    [ -n "$first" ] || { echo "ERROR: no block for $path" >&2; exit 1; }
    i=1
    while [ "$i" -lt "$need" ]; do
        b=$(echo "$blocks" | sed -n "$((i+1))p")
        if [ "$b" != "$((first + i))" ]; then
            echo "ERROR: $path is fragmented; refusing to write in place." >&2
            exit 1
        fi
        i=$((i+1))
    done
    dd if="$newfile" of="$IMG" bs=4096 seek="$first" count="$need" conv=notrunc status=none
    dbgw -R "set_inode_field $path size $size"
    echo "  patched $path ($size bytes, block $first)"
}

echo "=== 1/5 copy source image ==="
echo "  $SRC -> $OUT"
cp "$SRC" "$OUT"

echo "=== 2/5 remove ManagedProvisioning ==="
if exists "$MP_APK"; then
    dbgw -R "rm $MP_APK"
    echo "  removed $MP_APK"
else
    echo "  WARNING: $MP_APK not present (already hardened?)"
fi
if exists "$MP_DIR"; then
    dbgw -R "rmdir $MP_DIR" || true
fi
if exists "$MP_OVERLAY"; then
    dbgw -R "rm $MP_OVERLAY"
    echo "  removed $MP_OVERLAY"
else
    echo "  WARNING: $MP_OVERLAY not present (already hardened?)"
fi
# debugfs rm does not always update the block bitmap; repair before writing more.
e2fsck -fy "$IMG" >/dev/null 2>&1 || true

echo "=== 3/5 patch /system/etc/hosts ==="
TMP_HOSTS=$(mktemp)
{
    printf '127.0.0.1       localhost\n'
    printf '::1             ip6-localhost\n'
    grep -v '^#' "$HOSTS_ADD" | sed '/^$/d'
} > "$TMP_HOSTS"
replace_inplace "$HOSTS" "$TMP_HOSTS"
rm -f "$TMP_HOSTS"

echo "=== 4/5 patch /system/etc/00-fix-metadata.sh ==="
if ! exists "$META"; then
    echo "ERROR: $META not found - wrong GSI build?" >&2
    exit 1
fi
replace_inplace "$META" "$META_SCRIPT"

echo "=== 5/5 zero stale AVB tail + e2fsck ==="
block_count=$(dumpe2fs -h "$IMG" 2>/dev/null | awk -F: '/^Block count:/{gsub(/[ \t]/,"",$2); print $2}')
block_size=$(dumpe2fs -h "$IMG" 2>/dev/null | awk -F: '/^Block size:/{gsub(/[ \t]/,"",$2); print $2}')
[ -n "$block_count" ] && [ -n "$block_size" ] || { echo "ERROR: cannot read ext4 geometry" >&2; exit 1; }
ext4_end=$((block_count * block_size))
file_size=$(stat -c %s "$IMG")
if [ "$ext4_end" -lt "$file_size" ]; then
    tail_bytes=$((file_size - ext4_end))
    dd if=/dev/zero of="$IMG" bs=4096 seek=$((ext4_end / 4096)) count=$((tail_bytes / 4096)) conv=notrunc status=none
    rem=$((tail_bytes % 4096))
    if [ "$rem" -ne 0 ]; then
        dd if=/dev/zero of="$IMG" bs=1 seek=$((file_size - rem)) count="$rem" conv=notrunc status=none
    fi
    echo "  zeroed $tail_bytes bytes of stale AVB tail"
else
    echo "  no AVB tail to zero (image ends at ext4 end)"
fi

e2fsck -fy "$IMG" >/dev/null 2>&1 || true
e2fsck -fn "$IMG" >/dev/null 2>&1 || { echo "ERROR: e2fsck reports errors" >&2; exit 1; }

echo "=== verification ==="
fail=0
if exists "$MP_APK"; then echo "FAIL: ManagedProvisioning still present"; fail=1; else echo "  OK: ManagedProvisioning removed"; fi
if exists "$MP_OVERLAY"; then echo "FAIL: overlay still present"; fail=1; else echo "  OK: overlay removed"; fi
if dbg -R "cat $HOSTS" | grep -q 'zero-touch.googleapis.com'; then echo "  OK: hosts blocks present"; else echo "FAIL: hosts blocks missing"; fail=1; fi
if dbg -R "cat $META" | grep -q 'make_f2fs'; then echo "  OK: metadata fix present"; else echo "FAIL: metadata fix missing"; fail=1; fi
if dbg -R "ea_list $META" | grep -q 'phhsu_exec'; then echo "  OK: metadata script keeps phhsu_exec label"; else echo "FAIL: metadata script label changed"; fail=1; fi
if dbg -R "ea_list $HOSTS" | grep -q 'system_file'; then echo "  OK: hosts keeps system_file label"; else echo "FAIL: hosts label changed"; fail=1; fi
if [ "$fail" -ne 0 ]; then
    echo "BUILD FAILED" >&2
    exit 1
fi

echo
echo "DONE: $OUT"
echo "Next: docs/04-flash-and-verify.md"
