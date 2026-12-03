# 01 — Device profile and why the fixes are needed

## The device

The LAVA LT4901 is a MediaTek MT8786 tablet (board `mt6768`, hardware
`mt8786`) with 3.8 GB RAM and an 800×1340 display. It shipped with Android 15
and an A/B (virtual A/B) partition layout.

The unit used for this work had:

- an unlocked bootloader;
- a government/MDM ("Halo") enrollment that returned after every data wipe;
- a GSI installed on `system_b`;
- a reproducible second-boot failure.

Full property and partition tables: `resources/device-facts.md`.

## Why a GSI

The stock firmware is old and the vendor partition is the only part of the
device that talks to the camera, modem, DRM and sensors. A GSI replaces only
`system` (here `system_b`) and keeps the stock `vendor`, `boot` and firmware.
That is why:

- the install is possible at all on an unsupported device;
- some hardware features are imperfect (see `docs/07-known-limits.md`);
- you must **never** flash `vendor`, `boot`, `vendor_boot`, `init_boot` or
  `vbmeta` as part of this procedure.

The tested GSI is crDroid 12.12, Android 16 QPR2, arm64-ab, GAPPS, built
2026-09-22 by `Doze-off/crdroid_gsi_treble`.

## Partition layout in one picture

```
super (9.0 GiB)
├── system_b        3,230,326,784 B   <- the GSI; the only partition we flash
├── product_b       ~2.0 GiB          stock
├── vendor_b        ~406 MiB          stock (erofs); do not flash
├── system_ext_b    ~655 MiB          stock
├── system_dlkm_b   small             stock
├── vendor_dlkm_b   small             stock
└── odm_dlkm_b      small             stock

physical
├── metadata        64 MiB            <- encryption key store; critical
├── userdata        ~48 GiB           <- /data; erased by wipe
├── boot / vendor_boot / init_boot    <- do not flash
└── vbmeta / vbmeta_system           <- do not flash
```

The GSI image is exactly 3,230,326,784 bytes, which is exactly the tested
`system_b` size. No resize is normally required. See
`resources/partition-map.txt` for the raw `lpdump`.

## Boot chain (simplified)

1. Bootloader verifies/loads `boot` and `vendor_boot` (stock).
2. First-stage init reads the vendor fstab (`/vendor/etc/fstab.mt8786`).
3. It mounts `system`, `vendor`, `product`, … and tries to mount `metadata`
   (`first_stage_mount`).
4. `vold` starts at `on early-fs`, reads the metadata-encryption key from
   `/metadata/vold/metadata_encryption`, and sets up `/data` (dm-default-key +
   f2fs + FBE).
5. Second-stage init runs `/system/etc/init/*.rc`; the GSI's
   `00-fix-metadata.rc` runs `00-fix-metadata.sh` at `on early-init`.

The order matters: the GSI script runs **before** `vold`, so it can mount or
format `metadata` in time.

## Bug 1 — MDM returns after every wipe

Zero-touch provisioning works like this:

1. The device boots and contacts `zero-touch.googleapis.com`.
2. Google tells it to enroll.
3. `ManagedProvisioning` silently becomes **device owner**.
4. The MDM ("Halo") pushes its apps, accounts and policies.

`ManagedProvisioning` is at:

```
/system/priv-app/ManagedProvisioning/ManagedProvisioning.apk
```

It is part of the **system image**. `fastboot -w` and a factory reset only erase
`/data` and `/metadata`; they do not touch `system`. So the next boot can
re-enroll.

`pm disable-user` / `pm uninstall --user 0` only change `/data` state and are
also wiped. Settings flags such as `device_provisioned` are wiped too.

The durable fix is to remove the APK (and its RRO overlay) from the system
image and block the endpoints in `/system/etc/hosts`. This repo does both.

## Bug 2 — second boot says "data may be corrupt"

`fastboot -w` erases `metadata` but does **not** format it. The partition is
raw.

- First-stage init tries to mount it, fails, and continues.
- The GSI's original `00-fix-metadata.sh` checks `mountpoint -q /metadata`;
  since nothing is mounted, it mounts a **tmpfs** there.
- `vold` creates the metadata-encryption key in that tmpfs.
- First boot succeeds.
- On the second boot the tmpfs is empty. The key is gone. `/data` cannot be
  decrypted. Android falls into recovery with "Can't load Android system. Your
  data may be corrupt."

The fix:

```sh
mountpoint -q /metadata && exit 0
mount -t f2fs ... /dev/block/by-name/metadata /metadata && exit 0
/system/bin/make_f2fs -f /dev/block/by-name/metadata   # only if raw
mount -t f2fs ... /dev/block/by-name/metadata /metadata
# tmpfs only as a last resort
```

The `phhsu_daemon` domain used by the GSI is `typepermissive`, so the mount and
format calls are allowed.

## What "hardened" means in this repo

A hardened image has exactly these differences from the upstream GSI:

1. `ManagedProvisioning.apk` deleted.
2. Its RRO overlay deleted.
3. Zero-touch hosts entries added.
4. `00-fix-metadata.sh` replaced with the mount/format version.
5. The stale AVB hash-tree/footer tail zeroed (because the ext4 image was
   modified; the bootloader is unlocked).
6. `e2fsck` clean.

Nothing else is changed. No root, no extra apps, no launcher.

## How to recognize a unit that needs this

- `adb shell getprop ro.product.device` = `LT4901`.
- `adb shell getprop ro.hardware` = `mt8786`.
- `fastboot getvar current-slot` = `a` or `b`.
- After a wipe, the second boot lands in recovery with the "data may be
  corrupt" message.
- The setup wizard may re-enroll the device into an MDM shortly after Wi-Fi is
  connected.

If the model or hardware differs, **stop**: this procedure is specific to the
LT4901.
