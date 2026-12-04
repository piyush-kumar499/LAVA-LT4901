# Source GSI — exact build used

This repo is validated against **one specific upstream build**. Do not swap in
a different GSI without re-testing every step (especially the metadata fix).

## Download

- Project: `Doze-off/crdroid_gsi_treble`
- Release page: <https://github.com/Doze-off/crdroid_gsi_treble/releases/tag/2026-09-22>
- Asset:
  <https://github.com/Doze-off/crdroid_gsi_treble/releases/download/2026-09-22/crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz>
- Filename: `crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz`

Use the **GAPPS** variant if you want Google apps. `VANILLA` and `MICROG` exist
in the same release but were not tested here.

## Checksums

```
a47b6e8396967513cec2618336fa865912319e4d9dac22ca647ee6431661e20d  crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz
f38445897df359fb8be9695057451d72f3c2f827731bbc01b1b29a6390835a26  crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img
```

Sizes:

```
1,166,993,320 bytes  .img.xz
3,230,326,784 bytes  .img   (exactly the system_b partition size)
```

## Decompress and verify

Linux / WSL:

```sh
sha256sum crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz
xz -dk crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz
sha256sum crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img
```

Windows PowerShell:

```powershell
# One step: download, verify both SHA-256 hashes, and decompress.
powershell -ExecutionPolicy Bypass -File .\scripts\download-gsi.ps1

# Manual equivalent:
Get-FileHash -Algorithm SHA256 .\crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz
# xz is available in WSL/Git Bash; or use 7-Zip:
# 7z x .\crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz
```

Both hashes must match exactly. If they do not, stop: do not flash.

## Tested hardened output

The image produced by `scripts/build-hardened-image.sh` from the file above and
the scripts in this repo was flashed and boot-tested. Its SHA-256 was:

```
27429d2d6adf3f6a1e9e4d9a9945fa89738f6293adcbd9c91ff23d03353430cf  crDroid-clean.img
```

A rebuild may not be byte-identical because `e2fsck` can update ext4
timestamps and free-block counters. Verify the **patches** instead of the whole
image hash:

```sh
debugfs -R 'cat /system/etc/00-fix-metadata.sh' out.img | grep make_f2fs
debugfs -R 'cat /system/etc/hosts' out.img | grep zero-touch
debugfs -R 'stat /system/priv-app/ManagedProvisioning/ManagedProvisioning.apk' out.img
# last command must print "File not found"
debugfs -R 'cat /system/etc/init/disable-sysbta.rc' out.img | grep -F 'on property:'
# expected: on property:persist.bluetooth.system_audio_hal.enabled=true
#           (the late trigger that corrects the persisted property; see docs/05)
```

The metadata script content hash in the tested image was:

```
216dc4cd82def2c16459475a6b5a21c9ae6032d12670d6cf43dd1fb4c50828aa
```
