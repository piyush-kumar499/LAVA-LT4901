# Device profile — LAVA LT4901

All values below were read from a real unit running the hardened crDroid 12.12
GSI. Values marked "may vary" can differ slightly between units, but the
partition layout and the two failure modes are the same.

## Identity

| Property | Value |
|---|---|
| Retail name | LAVA LT4901 (LAVA Tab) |
| `ro.product.device` / `ro.product.name` | `LT4901` |
| `ro.product.model` | `LAVA LT4901` |
| SoC | MediaTek MT8786V/CT |
| `ro.board.platform` | `mt6768` |
| `ro.hardware` / `ro.boot.hardware` | `mt8786` |
| CPU ABI | `arm64-v8a`, `armeabi-v7a`, `armeabi` |
| RAM | 3.8 GB class (4 GB DDR; Android may report slightly less) |
| Display | 800 x 1340 px, 240 dpi |
| Storage | 64 GB class; `/data` ≈ 48 GiB, ~45 GiB free after install |
| Slots | A/B (virtual A/B), active slot `_b` on the tested unit |
| Bootloader | unlocked (`unlocked: yes` in fastboot) |

## Stock firmware (before the GSI)

| Property | Value |
|---|---|
| Android | 15 |
| Fingerprint | `LAVA/LT4901/LT4901:15/AP3A.240905.015.A2/1792774800:user/release-keys` |

The stock firmware is not included in this repo. Keep a copy if you have one;
it is the only reliable rollback.

## GSI build (tested)

| Property | Value |
|---|---|
| Project | `Doze-off/crdroid_gsi_treble` |
| Release | `2026-09-22` |
| File | `crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz` |
| Android | 16 (QPR2) |
| `ro.build.version.sdk` | 36 |
| `ro.build.version.security_patch` | `2026-09-01` |
| `ro.crdroid.version` | `16.0` |
| `ro.crdroid.build.version` | `12.12` |
| `ro.build.display.id` | `BP4A.251205.006 release-keys` |
| `ro.build.type` / `ro.debuggable` | `user` / `0` (no root) |
| `ro.build.fingerprint` | still reports the LAVA Android 15 fingerprint (GSI compatibility shim) |

Do not use `ro.build.fingerprint` to identify the Android version on this
build; use `ro.build.version.release` / `ro.build.version.sdk`.

## Partition layout (tested unit, slot `_b`)

| Partition | Size | Notes |
|---|---|---|
| `super` | 9,663,676,416 bytes (`0x240000000`) | dynamic partition container |
| `system_b` | 3,230,326,784 bytes (`0xC08AE000`) | the GSI; this is what we flash |
| `product_b` | ~2.0 GiB | stock vendor product |
| `vendor_b` | ~406 MiB | stock vendor (erofs) — do not flash |
| `system_ext_b` | ~655 MiB | stock |
| `system_dlkm_b` / `vendor_dlkm_b` / `odm_dlkm_b` | small | stock kernel modules |
| `metadata` | 67,108,864 bytes (`0x4000000`) | **critical** — stores the metadata-encryption key |
| `userdata` | ~48 GiB (`0xBFF4F8000`) | `/data` |

The GSI image is already exactly the size of `system_b`. The upstream image is
3,230,326,784 bytes after decompression, so no resize is normally needed. If a
unit reports a smaller `system_b`, use
`fastboot resize-logical-partition system_b 3230326784` in fastbootd.

See `resources/partition-map.txt` for the full `lpdump`.

## Runtime mounts that matter

| Mount | Expected on a healthy boot |
|---|---|
| `/` | `/dev/block/dm-2` ext4, read-only (the GSI system image) |
| `/vendor` | `/dev/block/dm-5` erofs, read-only (stock vendor) |
| `/metadata` | a real block device, e.g. `/dev/block/mmcblk0p12`, f2fs |
| `/data` | `/dev/block/dm-60` f2fs, read-write (device-mapper default key) |

The **only** acceptable `/metadata` mount is a real block device with `f2fs`.
If it shows `tmpfs`, the boot-loop bug is present and the encryption key will
not survive a reboot.

## Crypto and verified boot

| Property | Value |
|---|---|
| `ro.crypto.state` | `encrypted` |
| `ro.crypto.type` | `file` (FBE + metadata encryption) |
| `ro.boot.verifiedbootstate` | `green` on the tested unit |
| `ro.boot.veritymode` | `enforcing` |
| `ro.boot.flash.locked` | `1` (quirk; the bootloader is actually unlocked) |
| `ro.boot.vbmeta.device_state` | `locked` (quirk) |
| `ro.boot.vbmeta.digest` | all `f`s (quirk of the unlocked/zeroed-AVB setup) |

On another unit `verifiedbootstate` may be `orange` because the bootloader is
unlocked. That is not a failure of this procedure; the hard requirements are
`ro.boot.veritymode=enforcing` and a real `/metadata` mount.

## Why the MDM came back after every wipe

The government/MDM ("Halo") enrollment used Android **zero-touch**. The only
component allowed to become device owner silently is
`com.android.managedprovisioning`:

```
/system/priv-app/ManagedProvisioning/ManagedProvisioning.apk
```

That file lives in the **system image**, not in `/data`. A factory reset or
`fastboot -w` never removes it, so the device could be re-enrolled on the next
boot. Disabling it with `pm disable-user` or changing settings is also wiped by
a factory reset. The only durable fix is to delete the APK (and its RRO
overlay) from the system image and block the zero-touch endpoints.

## Why the second boot failed

`fastboot -w` **erases** the `metadata` partition but does not format it. On the
next boot:

1. First-stage init cannot mount the raw `metadata` partition.
2. The GSI's `/system/etc/00-fix-metadata.sh` mounts a **tmpfs** over
   `/metadata` so that `aconfigd` and friends can start.
3. `vold` creates the metadata-encryption key under
   `/metadata/vold/metadata_encryption` — in RAM.
4. The first boot works.
5. On the second boot the tmpfs is empty, the key is gone, `/data` cannot be
   decrypted, and Android shows "Can't load Android system. Your data may be
   corrupt." and enters recovery.

The fix mounts the real partition and, if it is raw, formats it with
`make_f2fs` before `vold` starts. The TEE/keymaster "boot state" messages seen
in logcat are a red herring.

## Quirks and limitations of this unit

- No root: `ro.debuggable=0`, no `su`, user build.
- Recovery adbd is broken: `adb shell` dies with
  `Could not set SELinux context for subprocess` / `Fatal signal 6`.
  Do not rely on recovery for diagnostics.
- `fastboot fetch` is not implemented by this bootloader.
- `fastboot snapshot-update cancel` only works in fastbootd; the `*-cow`
  partitions reappear after boot but are harmless.
- `adb pull /dev/block/by-name/...` is denied (no root).
- The vendor partition (and therefore the camera/DRM HALs) is the stock Android
  15 vendor. Some GSI features will not work perfectly (see
  `docs/07-known-limits.md`).
