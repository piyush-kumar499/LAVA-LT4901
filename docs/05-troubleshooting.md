# 05 — Troubleshooting

Start with the quick table, then read the detailed section for the failure you
have.

## Quick table

| Symptom | Likely cause | Fix |
|---|---|---|
| Recovery: "Can't load Android system. Your data may be corrupt." | `/metadata` is tmpfs or raw | Re-flash hardened image; or `fastboot format:f2fs metadata` in fastbootd, reboot |
| `/metadata` mount shows `tmpfs` | metadata fix missing / not running | Verify the flashed image; rebuild with the script |
| Boot loop, recovery after second boot | stale unpatched GSI | Flash the hardened image; wipe |
| `ManagedProvisioning` still in `pm list packages` | wrong image / patch not applied | Rebuild; never use `pm disable` as the fix |
| Device owner present | MDM already enrolled in `/data` | Wipe data + flash hardened image |
| Setup wizard enrolls MDM again | unpatched system image | Rebuild with `ManagedProvisioning` removed |
| `adb shell` in recovery crashes | broken recovery adbd | Use fastbootd; do not use recovery |
| `fastboot fetch` fails | bootloader does not implement it | Not needed; use adb/fastboot |
| `*-cow` partitions reappear | virtual-A/B snapshots | Harmless; `fastboot snapshot-update cancel` in fastbootd |
| `adb pull /dev/block/...` denied | no root | Not needed; do not chase it |
| `fastboot -w` says raw metadata | expected | Continue; the fix formats it |
| Flash fails: partition too small | `system_b` smaller than image | `fastboot resize-logical-partition` |
| `verifiedbootstate=orange` | unlocked bootloader | Not fatal; check veritymode/MDM/metadata |
| First boot > 6 min | something wrong | Capture logcat; re-flash |
| PowerShell `>` corrupts a PNG | PS 5.1 writes UTF-16 | Use `adb pull` or `cmd /c` |
| PowerShell `||` error | PS 5.1 has no `||` | Separate commands |
| `$PID` is read-only | automatic variable | Use `$proc.Id` |

## "Can't load Android system. Your data may be corrupt."

This is the original bug. It means `/data` cannot be decrypted because the
metadata-encryption key is missing.

Diagnose:

```powershell
& $ADB shell "mount | grep ' /metadata '"
```

- `tmpfs on /metadata` → the GSI's tmpfs fallback is active. The metadata fix
  is missing or did not run.
- A real `/dev/block/...` + `f2fs` → metadata is fine; the failure is something
  else (see below).

Fix, in order:

1. **Re-flash the hardened image** (recommended). The hardened
   `00-fix-metadata.sh` formats a raw partition and mounts it before `vold`.
2. If you are already on the hardened image and it still fails, boot to
   fastbootd and format metadata manually:
   ```powershell
   & $ADB reboot fastboot
   & $FB format:f2fs metadata
   & $FB reboot
   ```
   Then wipe and re-flash if the data is already unrecoverable:
   ```powershell
   & $FB -w
   ```
3. If it still fails, the system image is wrong. Rebuild from the exact source
   in `resources/gsi-download.md` and repeat `docs/03`/`docs/04`.

Do not keep rebooting: each boot without a key cannot recover the data. If the
data matters, stop and seek professional data recovery; do not format.

## `/metadata` is tmpfs

Check the flashed image:

```sh
debugfs -R 'cat /system/etc/00-fix-metadata.sh' /mnt/c/path/to/crDroid-clean.img | grep make_f2fs
```

- If `make_f2fs` is missing, you flashed the unpatched GSI. Rebuild.
- If it is present but `/metadata` is still tmpfs, first-stage init may have
  mounted something else, or the script did not run. Capture:
  ```powershell
  & $ADB shell "logcat -d -b all | grep -i -e metadata -e make_f2fs -e vold"
  ```
  and check that `make_f2fs` is present at `/system/bin/make_f2fs`.
- The script's last resort is tmpfs, so a persistent tmpfs means the real
  partition could not be mounted even after formatting. That points to a
  damaged `metadata` partition or a wrong block device.

## Recovery adbd crashes

On this device, recovery `adb shell` fails with:

```
shell_service.cpp:380 Could not set SELinux context for subprocess
Fatal signal 6 (SIGABRT)
```

`adb root` also fails (`adbd cannot run as root in production builds`), and
`/tmp/recovery.log` cannot be pulled.

**Do not use recovery for diagnostics.** Use:

- fastbootd for flashing/formatting;
- a normal boot + `adb logcat` for logs;
- `fastboot getvar` for slot/partition state.

## MDM / Halo comes back

Check:

```powershell
& $ADB shell "pm path com.android.managedprovisioning"
& $ADB shell "dpm list-owners"
& $ADB shell "pm list packages | grep -i -e halo -e managedprovisioning"
```

If any output is non-empty, the flashed system image is not the hardened one.
Rebuild and re-flash. `pm disable-user` is not a fix: a factory reset restores
the app.

Also verify the hosts file:

```powershell
& $ADB shell "cat /system/etc/hosts"
```

It must contain the three `0.0.0.0` zero-touch lines.

## The device is already enrolled as device owner

If `dpm list-owners` shows an owner, the enrollment is in `/data`. A system
image patch alone does not remove an existing enrollment.

Fix: wipe `/data` and flash the hardened image:

```powershell
& $FB -w
```

Then boot and re-check. Do not sign in to a managed account or restore a
managed backup.

## `fastboot -w` says "raw data not supported"

Expected. `fastboot -w` erases `metadata` but does not format it. The hardened
image formats it on first boot. This is precisely the scenario the fix targets.

If you see this and then the second boot fails, you are running an unpatched
image.

## `fastboot fetch` is not supported

This bootloader does not implement `fastboot fetch`, so you cannot dump
`metadata`, `misc` or `vbmeta_b` that way. It is not needed for this procedure.
Do not waste time on it.

## `*-cow` partitions keep coming back

`lpdump` shows `system_b-cow`, `product_b-cow`, etc. These are stale virtual-A/B
snapshots. `fastboot snapshot-update cancel` works in fastbootd and returns OK,
but the COW partitions can reappear after boot. They did not cause the boot
loop and are harmless for this install.

If a flash complains about a snapshot, run in fastbootd:

```powershell
& $FB snapshot-update cancel
```

and retry the flash once.

## Partition too small / resize fails

Check:

```powershell
& $FB getvar partition-size:system_b
```

The tested size is `0xC08AE000` (3,230,326,784). If it is smaller:

```powershell
& $FB resize-logical-partition system_b 3230326784
```

If the resize fails, the `super` partition does not have enough free space for
this GSI. Stop; do not delete other logical partitions blindly.

## `verifiedbootstate=orange`

On many unlocked devices the bootloader reports `orange`. On the tested unit it
reported `green` even with the zeroed AVB tail. `orange` is not, by itself, a
failure of this procedure.

What matters:

- `ro.boot.veritymode` = `enforcing`;
- `/metadata` is a real f2fs block device;
- no MDM/device owner;
- the two reboot tests pass.

## First boot hangs

- Give it at least 6 minutes.
- Check `adb devices`; if `unauthorized`, unlock the screen and accept.
- If `adb` is available, capture:
  ```powershell
  & $ADB logcat -d -b all -v time > boot-log.txt
  ```
- Look for `vold`, `fscrypt`, `metadata`, `fsck.f2fs`, `F2FS-fs` errors.
- If the device is in recovery, re-flash and wipe.

## PowerShell quirks (Windows 5.1)

- `>` writes UTF-16 and corrupts binary output. For screenshots:
  ```powershell
  & $ADB shell screencap -p /sdcard/s.png
  & $ADB pull /sdcard/s.png .\s.png
  ```
  or `cmd /c "adb exec-out screencap -p > s.png"`.
- `||` and `&&` are PowerShell 7+ only. Use separate lines and check
  `$LASTEXITCODE`.
- `$PID` is read-only; use `$proc.Id`.
- Quote remote shell commands as one string:
  ```powershell
  & $ADB shell "su -c 'command with spaces'"
  ```

## Nothing works

Stop. Do not invent new partitions or flash boot/vbmeta. Collect:

- the exact command;
- its full output;
- `adb devices -l` / `fastboot devices`;
- `fastboot getvar current-slot`, `unlocked`, `partition-size:system_b`;
- `adb shell "mount | grep -e ' /metadata ' -e ' /data '"` if Android boots.

Then report. A wrong flash is recoverable with the original GSI or stock
firmware; a relocked bootloader or a flashed preloader is much harder.
