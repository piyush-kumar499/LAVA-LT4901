# 04 — Flash and verify

This is the destructive part. `/data` will be erased. Confirm you have a
backup before starting.

## 1. Preconditions

- Hardened image built and validated (`docs/03-build-hardened-image.md`).
- `adb` and `fastboot` working.
- Bootloader unlocked.
- Tablet charged (at least 50%).
- USB cable connected directly to the PC.

> Flashing a **different** LT4901 unit? Read `docs/08-flashing-another-unit.md`
> first: the slot, `/data` history, MDM state and USB mode can differ per unit.
> When several devices are connected, pass `-Serial <serial>` to the scripts.

## 2. Enter fastbootd

From Android:

```powershell
& $ADB reboot fastboot
Start-Sleep -Seconds 15
& $FB devices
```

Expected: one line ending in `fastboot` (fastbootd), e.g.
`S91...  fastboot`.

If `fastboot devices` is empty, wait a few more seconds and retry once. If it
still fails, the fastboot driver is missing; see `docs/02-prerequisites.md`.

> Use **fastbootd**, not the bootloader, for `system_b`. `system_b` is a
> logical partition inside `super`; the bootloader's fastboot cannot flash it.

## 3. Check slot, unlock and partition size

```powershell
& $FB getvar current-slot
& $FB getvar unlocked
& $FB getvar partition-size:system_b   # replace b with the current slot
```

Expected:

```
current-slot: b
unlocked: yes
partition-size:system_b: 0xC08AE000
```

`0xC08AE000` = 3,230,326,784 bytes. If the value is decimal, compare the
number directly.

If the reported size is **smaller** than the image:

```powershell
& $FB resize-logical-partition system_b 3230326784
```

Then re-check the size. If the resize fails, stop: the super partition does not
have enough free space for this GSI.

## 4. Flash

```powershell
& $FB flash system_b .\os\crDroid-clean.img
```

The image is 3.2 GB; fastboot splits it into sparse chunks. Expect ~2–3
minutes and output like:

```
Sending sparse 'system_b' 1/12 ...
Writing 'system_b' ...
...
Finished. Total time: 140.136s
```

If the flash fails:

- do not flash anything else;
- re-check the partition size and the image path;
- retry the same command once;
- if it fails again, stop and report.

## 5. Wipe data

```powershell
& $FB -w
```

This erases `userdata` and `metadata`. For `metadata`, fastboot prints:

```
Erasing 'metadata' ... OKAY
Erase successful, but not automatically formatting.
File system type raw not supported.
```

**That is expected.** The hardened image formats `metadata` on first boot. This
is exactly the scenario that used to cause the second-boot loop.

If you do not wipe, you are not following the tested path. A dirty `/data` from
another OS can cause a boot loop or an encryption failure.

## 6. First boot

```powershell
& $FB reboot
```

The first boot takes **2–3 minutes** (sometimes a little more). Do not panic and
do not power off. Poll:

```powershell
for ($i=0; $i -lt 60; $i++) {
  $b = (& $ADB shell getprop sys.boot_completed 2>&1).Trim()
  if ($b -eq '1') { "booted"; break }
  Start-Sleep -Seconds 5
}
```

If `adb` is not authorized yet, unlock the screen and accept the prompt.

Expected result: the Google setup wizard (language / SIM / Wi-Fi).

## 7. Verify

Run:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\verify-device.ps1
```

Expected: `PASS` for every check. Manual equivalent:

```powershell
& $ADB shell "getprop sys.boot_completed"          # 1
& $ADB shell "mount | grep ' /metadata '"           # /dev/block/... f2fs
& $ADB shell "mount | grep ' /data '"               # /dev/block/dm-... f2fs
& $ADB shell "pm path com.android.managedprovisioning"  # empty
& $ADB shell "dpm list-owners"                      # empty
& $ADB shell "getprop ro.boot.veritymode"           # enforcing
```

The `/metadata` line must **not** contain `tmpfs`. If it does, the metadata fix
is not active; do not continue using the tablet. Re-flash the hardened image.

## 8. Reboot test (the critical one)

The original bug appeared on the **second** boot, so this step is mandatory:

```powershell
& $ADB reboot
# wait for sys.boot_completed=1
powershell -ExecutionPolicy Bypass -File .\scripts\verify-device.ps1
```

The tablet must return to the lock screen/setup wizard, not recovery. If it
lands in recovery with "Can't load Android system. Your data may be corrupt.",
the metadata fix did not take effect. See `docs/05-troubleshooting.md`.

## 9. Cold-boot test

This is the closest equivalent to a power-off/on without physically pressing
the power button:

```powershell
& $ADB reboot bootloader
Start-Sleep -Seconds 15
& $FB reboot
# wait for sys.boot_completed=1
powershell -ExecutionPolicy Bypass -File .\scripts\verify-device.ps1
```

All three boots (first, normal reboot, cold boot) must pass. Only then is the
install considered complete.

## 10. Finish setup

At the Google setup wizard:

1. Choose language.
2. SIM screen: **Skip** if there is no SIM.
3. Wi-Fi: connect or skip.
4. If asked to copy apps/data from another device: choose **Don't copy**.
5. Sign in to Google only if you want Play Store/Google apps. If you skip, the
   tablet still works, but Google apps stay signed out.
6. Set a PIN/pattern if you want one.

The MDM/zero-touch path is gone, so the wizard will not silently enroll the
device.

## 11. Rollback

If you must go back:

- **Original GSI**: flash
  `crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img` to `system_b` and wipe.
  This restores the stock GSI behavior — including the MDM path and the
  metadata boot loop. Do not leave it like that.
- **Stock LAVA firmware**: use the vendor's flash tool and the stock package.
  This is the only complete rollback; keep a copy.

Never relock the bootloader while a modified image is installed.

## 12. Timings (tested)

| Step | Time |
|---|---|
| Copy + patch image (WSL/DrvFs) | ~6 min |
| Flash `system_b` | ~2.5 min |
| First boot after wipe | ~2–3 min |
| Normal reboot | ~1 min |
| Cold boot | ~1 min |

If a boot exceeds ~6 minutes, treat it as a failure and capture logs.
