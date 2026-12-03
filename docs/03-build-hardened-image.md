# 03 — Build the hardened image

The build is **offline**: you patch a copy of the GSI on the PC, then flash the
patched copy. You never edit the tablet's system partition in place.

## 1. Download the exact GSI

Use the URL and hashes in `resources/gsi-download.md`.

On Windows, the downloader does the download, both SHA-256 checks, and the xz
decompression:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\download-gsi.ps1
```

Manual/Linux equivalent:

```sh
curl -L -o crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz \
  https://github.com/Doze-off/crdroid_gsi_treble/releases/download/2026-09-22/crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz

sha256sum crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz
# must be a47b6e8396967513cec2618336fa865912319e4d9dac22ca647ee6431661e20d

xz -dk crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz

sha256sum crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img
# must be f38445897df359fb8be9695057451d72f3c2f827731bbc01b1b29a6390835a26
```

If either hash differs, stop. Do not build from a different release.

## 2. Run the builder

From Windows, use the path-converting wrapper:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\build-hardened-image.ps1 `
  -Source .\os\crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img `
  -Output .\os\crDroid-clean.img -Force
```

From the repo root in WSL Alpine:

```sh
sh scripts/build-hardened-image.sh \
  /mnt/c/path/to/crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img \
  /mnt/c/path/to/crDroid-clean.img
```

The script refuses to overwrite an existing output unless you pass `-f`:

```sh
sh scripts/build-hardened-image.sh SRC.img OUT.img -f
```

It prints five stages and a verification block. Every line must be `OK`.

### What the script does

| Step | Path | Action | Why |
|---|---|---|---|
| 2 | `/system/priv-app/ManagedProvisioning/ManagedProvisioning.apk` | delete | removes the only component that can silently become device owner |
| 2 | `/system/product/overlay/ManagedProvisioning__crdroid_gsi__auto_generated_rro_product.apk` | delete | removes the resource overlay for the same app |
| 3 | `/system/etc/hosts` | rewrite with localhost + zero-touch blocks | stops enrollment even if a provisioning client remains |
| 4 | `/system/etc/00-fix-metadata.sh` | replace with the mount/format version | keeps the encryption key on the real `metadata` partition |
| 5 | end of the image | zero the stale AVB hash-tree/footer | the ext4 image was modified; the old hash tree is invalid |

The in-place writes preserve each file's inode and SELinux label
(`phhsu_exec` for the script, `system_file` for hosts). The script checks that
the new content fits in the blocks already allocated and that those blocks are
contiguous; if a future GSI changes the layout, it fails loudly instead of
corrupting another file.

### Why zero the AVB tail?

The upstream image ends with an Android Verified Boot hash tree/footer. Editing
the ext4 filesystem invalidates it. On this unlocked device, leaving the stale
footer can make the bootloader/verity reject the system. Zeroing the tail is
what the original fix did, and the device still reports
`verifiedbootstate=green` / `veritymode=enforcing`.

**Only do this on an unlocked bootloader.** On a locked device, zeroing AVB
will brick the boot. If you are not sure, stop.

## 3. Validate the output

Do not rely only on the script's own report:

```sh
IMG=/mnt/c/path/to/crDroid-clean.img

# 1. ManagedProvisioning must be gone
debugfs -R 'stat /system/priv-app/ManagedProvisioning/ManagedProvisioning.apk' "$IMG"
# expected: ... File not found by ext2_lookup

# 2. Overlay must be gone
debugfs -R 'stat /system/product/overlay/ManagedProvisioning__crdroid_gsi__auto_generated_rro_product.apk' "$IMG"
# expected: File not found

# 3. Hosts blocks present
debugfs -R 'cat /system/etc/hosts' "$IMG" | grep zero-touch
# expected: 0.0.0.0 zero-touch.googleapis.com

# 4. Metadata fix present and labelled
debugfs -R 'cat /system/etc/00-fix-metadata.sh' "$IMG" | grep make_f2fs
debugfs -R 'ea_list /system/etc/00-fix-metadata.sh' "$IMG"
# expected: security.selinux ... phhsu_exec

# 5. Filesystem clean
e2fsck -fn "$IMG"
# expected: no errors, exit code 0
```

The metadata script in the tested image hashes to:

```
216dc4cd82def2c16459475a6b5a21c9ae6032d12670d6cf43dd1fb4c50828aa
```

## 4. Expected output size

The output must be **3,230,326,784 bytes**, exactly the `system_b` size:

```sh
stat -c %s /mnt/c/path/to/crDroid-clean.img
# 3230326784
```

If it is larger, do not flash it. If it is smaller, the source was wrong or the
copy was truncated.

## 5. Build troubleshooting

| Error | Cause | Fix |
|---|---|---|
| `input not found` | wrong path in WSL | use `/mnt/c/...`, not `C:\...` |
| `output exists` | stale build | pass `-f` or delete the output |
| `missing tool: debugfs` | Alpine package missing | `apk add e2fsprogs e2fsprogs-extra` |
| `cannot stat /system/etc/hosts` | wrong image (not the crDroid GSI) | use the exact build from `resources/gsi-download.md` |
| `needs N bytes but only M allocated` | a future GSI changed the file layout | do not force it; report the error |
| `is fragmented; refusing to write` | the target file uses multiple extents | do not force it; use the tested GSI build |
| `e2fsck reports errors` | interrupted copy/build | rebuild from a fresh source copy |
| Build takes ~6 minutes | WSL reading/writing `/mnt/c` is slow | normal; a native Linux filesystem is faster |

## 6. Is the build reproducible?

Functionally, yes: the same source and scripts produce the same patches. Byte
for byte, no: `e2fsck` can update ext4 timestamps and counters. Compare the
**patches** (the validation commands above), not the whole-image hash. The
tested image's hash is recorded in `resources/gsi-download.md` for reference.

Next: `docs/04-flash-and-verify.md`.
