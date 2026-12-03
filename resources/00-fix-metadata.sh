#!/system/bin/sh
# Keep the real metadata partition mounted so the metadata-encryption key
# survives reboots. First-stage init mounts it when it already holds a
# filesystem; after a raw fastboot -w it does not, so create one here.

mountpoint -q /metadata && exit 0

DEV=/dev/block/by-name/metadata
i=0
while [ ! -e "$DEV" ] && [ $i -lt 50 ]; do
    sleep 0.1
    i=$((i+1))
done

mount -t f2fs -o noatime,nosuid,nodev,discard "$DEV" /metadata 2>/dev/null && exit 0

# Raw or damaged metadata: format once, then mount.
if [ -x /system/bin/make_f2fs ]; then
    /system/bin/make_f2fs -f "$DEV" >/dev/null 2>&1
fi

mount -t f2fs -o noatime,nosuid,nodev,discard "$DEV" /metadata 2>/dev/null && exit 0

# Last resort so the rest of the system can boot.
mount -t tmpfs tmpfs /metadata -o mode=0775,uid=0,gid=1000
