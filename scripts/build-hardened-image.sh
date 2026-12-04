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
#   4. Patches /system/bin/audioserver so the audio policy manager loads its
#      configuration from the XML file instead of the AIDL audio HAL, disables
#      the GSI's sysbta patch (its HAL is HIDL-only and this tablet has an AIDL
#      audio HAL, so injecting it makes audioserver wait forever), and installs
#      a clean XML config that keeps the vendor's AIDL "bluetooth" module but
#      drops the missing "a2dp" and "usb" modules.  Together this makes
#      Bluetooth A2DP work (see docs/05-troubleshooting.md).
#   5. Zeroes the stale AVB hash-tree/footer tail so the modified ext4 image is
#      not rejected by dm-verity on an unlocked bootloader.
#   6. Runs e2fsck and verifies every patch.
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
CLEAN_APM="$ROOT/resources/audio_policy_configuration_a2dp_offload_disabled.xml"
DISABLE_SYSBTA_RC="$ROOT/resources/disable-sysbta.rc"
[ -f "$HOSTS_ADD" ] || { echo "ERROR: missing $HOSTS_ADD" >&2; exit 1; }
[ -f "$META_SCRIPT" ] || { echo "ERROR: missing $META_SCRIPT" >&2; exit 1; }
[ -f "$CLEAN_APM" ] || { echo "ERROR: missing $CLEAN_APM" >&2; exit 1; }
[ -f "$DISABLE_SYSBTA_RC" ] || { echo "ERROR: missing $DISABLE_SYSBTA_RC" >&2; exit 1; }

for t in debugfs e2fsck dumpe2fs dd cp cmp mktemp awk sed grep tr stat wc od; do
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

echo "=== 1/6 copy source image ==="
echo "  $SRC -> $OUT"
cp "$SRC" "$OUT"

echo "=== 2/6 remove ManagedProvisioning ==="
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

echo "=== 3/6 patch /system/etc/hosts ==="
TMP_HOSTS=$(mktemp)
{
    printf '127.0.0.1       localhost\n'
    printf '::1             ip6-localhost\n'
    grep -v '^#' "$HOSTS_ADD" | sed '/^$/d'
} > "$TMP_HOSTS"
replace_inplace "$HOSTS" "$TMP_HOSTS"
rm -f "$TMP_HOSTS"

echo "=== 4/6 patch /system/etc/00-fix-metadata.sh ==="
if ! exists "$META"; then
    echo "ERROR: $META not found - wrong GSI build?" >&2
    exit 1
fi
replace_inplace "$META" "$META_SCRIPT"

echo "=== 5/6 force XML audio policy config (sysbta Bluetooth fix) ==="
# Android 16 audioservers prefer the audio policy configuration provided by the
# AIDL audio HAL.  MTK's HAL returns the vendor config, which contains a
# "bluetooth" module wired to the vendor BT stack.  That module cannot work with
# the GSI's system-side Bluetooth audio HAL (sysbta), which the Bluetooth stack
# and the audio policy manager both use on this GSI, so A2DP never opens and
# media stays on the speaker.
#
# The GSI already carries the PHH PolicySerializer patch that drops the vendor
# bluetooth module and injects the sysbta module - but that patch only runs when
# the policy is parsed from XML.  In createAudioPolicyManager() the compiler
# emitted a `cbz w0, <aidl-branch>` right after the HAL getAudioPolicyConfig()
# call; replacing it with a NOP makes the code always fall through to the XML
# path (AudioPolicyConfig::loadFromApmXmlConfigWithFallback), so the sysbta
# patch runs.
#
# Verified against the pinned crDroid 12.12 GSI: /system/bin/audioserver is
# 3,034,064 bytes and the instruction at file offset 0x1fc9a0 is 0x340005e0.
AUDIOSERVER=/system/bin/audioserver
AS_PATCH_OFF=2083232      # 0x1fc9a0
AS_PATCH_OLD=e0050034     # cbz w0, #0x1fca5c (AIDL config branch)
AS_PATCH_NEW=1f2003d5     # nop
AS_EXPECT_SIZE=3034064

as_stat=$(dbg -R "stat $AUDIOSERVER")
as_size=$(echo "$as_stat" | awk '/Size:/{print $NF; exit}')
[ "$as_size" = "$AS_EXPECT_SIZE" ] || {
    echo "ERROR: $AUDIOSERVER is '$as_size' bytes, expected $AS_EXPECT_SIZE - wrong GSI build?" >&2
    exit 1
}
as_idx=$((AS_PATCH_OFF / 4096))
as_inner=$((AS_PATCH_OFF % 4096))
# debugfs "blocks" omits sparse holes, so use bmap for the real physical block.
as_blk=$(dbg -R "bmap $AUDIOSERVER $as_idx" | tail -n 1 | tr -d ' \r')
case "$as_blk" in
    ''|*[!0-9]*) echo "ERROR: cannot map logical block $as_idx of $AUDIOSERVER (got '$as_blk')" >&2; exit 1 ;;
esac
[ "$as_blk" -gt 0 ] || { echo "ERROR: logical block $as_idx of $AUDIOSERVER is a hole" >&2; exit 1; }
as_img_off=$((as_blk * 4096 + as_inner))
as_old=$(dd if="$IMG" bs=1 skip="$as_img_off" count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')
[ "$as_old" = "$AS_PATCH_OLD" ] || {
    echo "ERROR: unexpected audioserver bytes at +$AS_PATCH_OFF: '$as_old' (expected $AS_PATCH_OLD)" >&2
    exit 1
}
printf '\037\040\003\325' | dd of="$IMG" bs=1 seek="$as_img_off" conv=notrunc status=none
as_new=$(dd if="$IMG" bs=1 skip="$as_img_off" count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')
[ "$as_new" = "$AS_PATCH_NEW" ] || {
    echo "ERROR: audioserver patch did not stick (got '$as_new')" >&2
    exit 1
}
echo "  patched $AUDIOSERVER (+0x1fc9a0, block $as_blk)"

# Force the GSI's sysbta serializer patch off at the binary level.  The property
# can be restored from /data/property after boot, so build.prop and the init rc
# are not enough: patch both `b.eq` branches after property_get_bool() so the
# deserializer always takes the "skip sysbta injection" path.
LIBAPC=/system/lib64/libaudiopolicycomponents.so
LIBAPC_PATCHES="597704:20250054:\\051\\001\\000\\024 610248:c062ff54:\\026\\373\\377\\027"
for p in $LIBAPC_PATCHES; do
    lo=${p%%:*}; rest=${p#*:}; old=${rest%%:*}; new=${rest##*:}
    idx=$((lo / 4096)); inner=$((lo % 4096))
    blk=$(dbg -R "bmap $LIBAPC $idx" | tail -n 1 | tr -d ' \r')
    case "$blk" in ''|*[!0-9]*) echo "ERROR: cannot map $LIBAPC block $idx" >&2; exit 1 ;; esac
    [ "$blk" -gt 0 ] || { echo "ERROR: $LIBAPC block $idx is a hole" >&2; exit 1; }
    img_off=$((blk * 4096 + inner))
    cur=$(dd if="$IMG" bs=1 skip="$img_off" count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')
    [ "$cur" = "$old" ] || { echo "ERROR: unexpected bytes at $LIBAPC+$lo: '$cur' (expected $old)" >&2; exit 1; }
    printf "$new" | dd of="$IMG" bs=1 seek="$img_off" conv=notrunc status=none
    echo "  patched $LIBAPC (+$lo, block $blk)"
done

# The GSI's sysbta serializer patch injects a "sysbta" module from
# /system/etc/sysbta_audio_policy_configuration.xml.  That HAL is HIDL-only
# (IDevicesFactory/sysbta) while this tablet's audio HAL is AIDL; the framework's
# DevicesFactoryHalAidl therefore waits forever for a nonexistent
# android.hardware.audio.core.IModule/sysbta and never finishes booting.
# Disable the patch.  "0000" is the same length as "true" and property_get_bool
# treats it as false, so the existing block can be patched in place.
BUILDPROP=/system/build.prop
PROP_KEY='persist.bluetooth.system_audio_hal.enabled='
bp_dump=$(dbg -R "cat $BUILDPROP")
bp_line=$(echo "$bp_dump" | grep -F "$PROP_KEY" || true)
[ -n "$bp_line" ] || { echo "ERROR: $PROP_KEY missing from $BUILDPROP" >&2; exit 1; }
bp_oldval=${bp_line##*=}
[ "$bp_oldval" = "true" ] || echo "  WARNING: $PROP_KEY is '$bp_oldval' (expected true)"
# Locate the literal in the file via debugfs dump, then map through bmap.
bp_tmp=$(mktemp)
dbg -R "dump $BUILDPROP $bp_tmp"
bp_line_no=$(grep -n -m1 -F "${PROP_KEY}true" "$bp_tmp" | cut -d: -f1)
[ -n "$bp_line_no" ] || { echo "ERROR: cannot locate ${PROP_KEY}true in $BUILDPROP" >&2; exit 1; }
bp_file_off=$(head -n "$((bp_line_no - 1))" "$bp_tmp" | wc -c)
rm -f "$bp_tmp"
bp_idx=$((bp_file_off / 4096))
bp_inner=$((bp_file_off % 4096))
bp_blk=$(dbg -R "bmap $BUILDPROP $bp_idx" | tail -n 1 | tr -d ' \r')
case "$bp_blk" in ''|*[!0-9]*) echo "ERROR: cannot map $BUILDPROP block $bp_idx" >&2; exit 1 ;; esac
[ "$bp_blk" -gt 0 ] || { echo "ERROR: $BUILDPROP block $bp_idx is a hole" >&2; exit 1; }
bp_img_off=$((bp_blk * 4096 + bp_inner + ${#PROP_KEY}))
bp_cur=$(dd if="$IMG" bs=1 skip="$bp_img_off" count=4 2>/dev/null)
[ "$bp_cur" = "true" ] || { echo "ERROR: unexpected property value '$bp_cur' at $BUILDPROP+$bp_img_off" >&2; exit 1; }
printf '0000' | dd of="$IMG" bs=1 seek="$bp_img_off" conv=notrunc status=none
echo "  disabled sysbta serializer patch in $BUILDPROP"

# persist.* values saved under /data/property are re-applied by init AFTER
# boot defaults and after `on init` actions, so an early setprop loses to the
# stored "true" every boot (TrebleApp persisted it during the stock-GSI era).
# Instead, install an rc that fires when the poisoned value appears and forces
# it off; init then persists the correction to /data/property itself.
SYSBTA_RC=/system/etc/init/disable-sysbta.rc
if exists "$SYSBTA_RC"; then dbgw -R "rm $SYSBTA_RC"; fi
dbgw -R "write \"$DISABLE_SYSBTA_RC\" $SYSBTA_RC"
dbgw -R "sif $SYSBTA_RC mode 0100644"
dbgw -R "sif $SYSBTA_RC uid 0"
dbgw -R "sif $SYSBTA_RC gid 0"
RC_LABEL=$(mktemp)
printf 'u:object_r:system_file:s0\000' > "$RC_LABEL"
dbgw -R "ea_set -f $RC_LABEL $SYSBTA_RC security.selinux"
rm -f "$RC_LABEL"
echo "  installed $SYSBTA_RC to override persisted sysbta property"

# The vendor XML config also <xi:include>s the vendor "a2dp" and "usb" modules.
# This device has no AIDL "a2dp" or "usb" audio HAL service, so audioserver
# blocks forever waiting for android.hardware.audio.core.IModule/a2dp (or /usb).
#
# The framework prefers audio_policy_configuration_a2dp_offload_disabled.xml
# when A2DP offload is disabled (MTK HAL log: "a2dp non offload, ums non offload
# audio_policy_configuration_a2dp_offload_disabled.xml").  Install a copy of the
# vendor config with the "a2dp"/"usb" includes removed, the "bluetooth" include
# kept (the vendor provides IModule/bluetooth) and the remaining include paths
# rewritten to absolute /vendor/etc paths (the file lives in /system/etc).
CLEAN_APM_DST=/system/etc/audio_policy_configuration_a2dp_offload_disabled.xml
if exists "$CLEAN_APM_DST"; then
    dbgw -R "rm $CLEAN_APM_DST"
fi
dbgw -R "write \"$CLEAN_APM\" $CLEAN_APM_DST"
dbgw -R "sif $CLEAN_APM_DST mode 0100644"
dbgw -R "sif $CLEAN_APM_DST uid 0"
dbgw -R "sif $CLEAN_APM_DST gid 0"
CLEAN_APM_LABEL=$(mktemp)
printf 'u:object_r:system_file:s0\000' > "$CLEAN_APM_LABEL"
dbgw -R "ea_set -f $CLEAN_APM_LABEL $CLEAN_APM_DST security.selinux"
rm -f "$CLEAN_APM_LABEL"
echo "  installed $CLEAN_APM_DST ($(wc -c < "$CLEAN_APM") bytes)"

echo "=== 6/6 zero stale AVB tail + e2fsck ==="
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
if [ "$(dd if="$IMG" bs=1 skip="$as_img_off" count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')" = "$AS_PATCH_NEW" ]; then echo "  OK: audioserver forces XML policy config"; else echo "FAIL: audioserver patch missing"; fail=1; fi
for p in $LIBAPC_PATCHES; do
    lo=${p%%:*}; rest=${p#*:}; old=${rest%%:*}; new=${rest##*:}
    idx=$((lo / 4096)); inner=$((lo % 4096))
    blk=$(dbg -R "bmap $LIBAPC $idx" | tail -n 1 | tr -d ' \r')
    got=$(dd if="$IMG" bs=1 skip=$((blk * 4096 + inner)) count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')
    want=$(printf "$new" | od -An -tx1 | tr -d ' \n')
    [ "$got" = "$want" ] && echo "  OK: sysbta injection disabled in $LIBAPC (+$lo)" || { echo "FAIL: $LIBAPC patch missing at +$lo"; fail=1; }
done
clean_stat=$(dbg -R "stat $CLEAN_APM_DST")
clean_size=$(echo "$clean_stat" | awk '/Size:/{print $NF; exit}')
if [ "$clean_size" = "$(wc -c < "$CLEAN_APM")" ]; then echo "  OK: clean XML audio policy installed"; else echo "FAIL: clean XML audio policy missing or truncated"; fail=1; fi
if dbg -R "ea_list $CLEAN_APM_DST" | grep -q 'system_file'; then echo "  OK: clean XML keeps system_file label"; else echo "FAIL: clean XML label changed"; fail=1; fi
if dbg -R "cat $CLEAN_APM_DST" | grep -Eq 'module name="(a2dp|usb)"'; then echo "FAIL: clean XML still contains a vendor a2dp/usb module"; fail=1; else echo "  OK: clean XML drops vendor a2dp/usb modules"; fi
if dbg -R "cat $CLEAN_APM_DST" | grep -q 'module name="bluetooth"'; then echo "  OK: clean XML keeps bluetooth module"; else echo "FAIL: clean XML lost bluetooth module"; fail=1; fi
if dbg -R "cat $CLEAN_APM_DST" | grep -q 'format="AUDIO_FORMAT_AAC"'; then echo "  OK: BT device ports declare the AAC codec"; else echo "FAIL: BT device ports have no AAC profile"; fail=1; fi
if dbg -R "cat $BUILDPROP" | grep -F "${PROP_KEY}0000" >/dev/null; then echo "  OK: sysbta serializer patch disabled in build.prop"; else echo "FAIL: sysbta serializer patch still enabled"; fail=1; fi
if dbg -R "cat $SYSBTA_RC" | grep -F "on property:${PROP_KEY}true" >/dev/null && dbg -R "cat $SYSBTA_RC" | grep -F "${PROP_KEY%=*} false" >/dev/null; then echo "  OK: sysbta property override rc installed"; else echo "FAIL: sysbta init rc missing or wrong"; fail=1; fi
if [ "$fail" -ne 0 ]; then
    echo "BUILD FAILED" >&2
    exit 1
fi

echo
echo "DONE: $OUT"
echo "Next: docs/04-flash-and-verify.md"
