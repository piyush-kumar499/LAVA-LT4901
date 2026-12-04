# AGENT.md — AI installation playbook

You are installing a hardened crDroid 12.12 GSI on a **LAVA LT4901**. This file
is the contract. Follow it literally. If a gate fails, **stop and report**; do
not improvise, do not try random fixes, and do not skip verification.

---

## 1. Mission

Produce a LAVA LT4901 that:

1. Boots crDroid 12.12 (Android 16, arm64-ab, GAPPS) reliably across reboots
   and cold boots.
2. Has **no** government/MDM/"Halo"/zero-touch enrollment path.
3. Keeps the real `/metadata` partition mounted so `/data` stays decryptable.
4. Is left at the Google setup wizard (or the user's chosen state), with no
   extra launcher/apps installed unless the user explicitly asks.

---

## 2. Non-negotiable rules

### Never

- Never flash `boot`, `vendor_boot`, `init_boot`, `vbmeta`, `vbmeta_system`,
  `preloader`, `vendor`, or any partition other than `system_<slot>`.
- Never relock the bootloader while the modified image is installed.
- Never "fix" MDM with `pm disable-user`, `pm uninstall --user 0`, or settings
  flags. They are wiped by a factory reset. The APK must be removed from the
  system image.
- Never rely on recovery adbd. On this device it crashes with
  `Could not set SELinux context for subprocess` / `Fatal signal 6`.
- Never use a GSI from a different release, a different variant, or a different
  hash than `resources/gsi-download.md` without re-validating the whole
  procedure.
- Never skip the metadata patch. A stock GSI + `fastboot -w` reproduces the
  second-boot recovery loop.
- Never run `fastboot -w`, `fastboot erase userdata`, or
  `fastboot erase metadata` without explicit user consent: data is erased.
- Never install Lawnchair, icon packs, or extra apps unless the user asks.
- Never install widget-host apps (KWGT/KLWP and packs, n0widgets, Feast KWGT) on
  this unit without a fresh, explicit request from the user, and never add a
  second launcher. They were tried and removed; the official Nothing apps are
  blocked by Play's device targeting. See `docs/11`.
- Never "clean up" by deleting `/data`, `/metadata`, `/sdcard` user media, system
  packages, or running `fastboot -w` / `pm clear` on system apps. Cache trim and
  temp files only (`docs/11`).
- Never accept an OTA/"system update" on this setup. There is no supported OTA
  channel, and an update can reintroduce MDM.
- Never claim "it will never fail". Report exactly what was verified.

### Always

- Verify the device model before flashing.
- Verify the source image SHA-256 before building.
- Build the hardened image with `scripts/build-hardened-image.sh`.
- Verify the built image's patches with `debugfs` before flashing.
- Flash only `system_<current-slot>` in **fastbootd**.
- Wipe data for a clean install (recommended and tested).
- Verify after the first boot, after a normal reboot, and after a cold boot.
- Apply the post-setup phase in `docs/11`: install Google Clock and disable the
  stock `com.android.deskclock` (5 widgets instead of 2). Reversible.
- Record every command and its output in the final report.

---

## 3. Placeholders

Set these once and use them consistently:

| Name | Meaning |
|---|---|
| `REPO` | root of this repository |
| `SRC` | original GSI `.img` (decompressed) |
| `OUT` | hardened image produced by the build script |
| `SLOT` | `a` or `b`, from `fastboot getvar current-slot` |
| `ADB` | path to `adb` |
| `FB` | path to `fastboot` |

Windows defaults:

```powershell
$ADB = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$FB  = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\fastboot.exe"
```

Linux/macOS: `adb` and `fastboot` from `platform-tools` on `PATH`.

---

## 4. Phase 0 — pre-flight and consent

1. Read `README.md`, `START-PROMPT.md`, `docs/01`-`docs/11`, and the resources.
   Do not proceed on a summary alone. If the user pasted `START-PROMPT.md`, it
   is explicit consent to download, build, wipe, flash, and verify in one run;
   do not ask for the same confirmation again.
2. Tell the user, in plain language:
   - the bootloader must be unlocked;
   - **all data will be erased** (including photos, chats, app data);
   - banking/UPI and some DRM apps may not work on a GSI;
   - there is no OTA; updates are manual re-flashes;
   - the warranty is void.
3. Ask for explicit confirmation to wipe, unless the user already pasted the
   `START-PROMPT.md` prompt (that is the confirmation). If the user says no,
   stop.
4. Connect the tablet, enable USB debugging, and accept the RSA prompt.
5. Confirm the PC has `adb`, `fastboot`, WSL Alpine with
   `debugfs`/`e2fsck`/`xz`, and at least 10 GB free.
6. Run:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\check-prereqs.ps1
   ```
   Fix every reported problem before continuing.

**Gate 0:** user consent recorded; prerequisites pass.

---

## 5. Phase 1 — device identity

Connect the tablet, enable USB debugging, accept the RSA prompt.

> **Flashing a different LT4901 unit?** Read `docs/08-flashing-another-unit.md`
> first. The image is identical, but the slot, `/data` history, MDM enrollment
> and USB state can differ per unit.

> If more than one adb/fastboot device is connected, every command must target
> the right one. Pass `-Serial <serial>` to the scripts, or export
> `ANDROID_SERIAL=<serial>` for manual commands.

```powershell
& $ADB devices -l
& $ADB shell getprop ro.product.device      # must be LT4901
& $ADB shell getprop ro.product.model       # must contain LAVA LT4901
& $ADB shell getprop ro.hardware            # must be mt8786
```

Enter fastbootd:

```powershell
& $ADB reboot fastboot
Start-Sleep -Seconds 15
& $FB devices
$slotLine = (& $FB getvar current-slot 2>&1) -join "`n"
if ($slotLine -notmatch "current-slot:\s*([ab])") { throw "could not read current-slot: $slotLine" }
$SLOT = $Matches[1]
& $FB getvar unlocked
& $FB getvar "partition-size:system_$SLOT"
```

Expected:

- `current-slot: a` or `b` (tested: `b`);
- `unlocked: yes`;
- `partition-size:system_<SLOT>: 0xC08AE000` (3,230,326,784) on the tested
  unit. A smaller value is acceptable only if the image fits or the partition
  can be resized (Phase 4).

**Stop immediately if:**

- the model is not `LT4901`;
- `unlocked` is not `yes`;
- the device is not visible in fastbootd;
- the slot is neither `a` nor `b`.

**Gate 1:** model, slot, unlock state confirmed.

---

## 6. Phase 2 — source image integrity

Follow `resources/gsi-download.md` exactly. On Windows, the downloader does
the download, both SHA-256 checks, and the xz decompression in one step:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\download-gsi.ps1
```

Manual/Linux equivalent:

```sh
sha256sum crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz
# a47b6e8396967513cec2618336fa865912319e4d9dac22ca647ee6431661e20d
xz -dk crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz
sha256sum crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img
# f38445897df359fb8be9695057451d72f3c2f827731bbc01b1b29a6390835a26
```

**Stop if either hash differs.** Do not flash a partially downloaded or
different build.

**Gate 2:** both hashes match.

---

## 7. Phase 3 — build the hardened image

From Windows, use the path-converting wrapper (recommended):

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\build-hardened-image.ps1 `
  -Source .\os\crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img `
  -Output .\os\crDroid-clean.img -Force
```

From a Linux/WSL shell, run the builder directly:

```sh
sh scripts/build-hardened-image.sh \
  /mnt/c/path/to/crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img \
  /mnt/c/path/to/crDroid-clean.img
```

Expected output (abridged):

```
=== 1/6 copy source image ===
=== 2/6 remove ManagedProvisioning ===
  removed /system/priv-app/ManagedProvisioning/ManagedProvisioning.apk
  removed /system/product/overlay/ManagedProvisioning__crdroid_gsi__auto_generated_rro_product.apk
=== 3/6 patch /system/etc/hosts ===
  patched /system/etc/hosts (... bytes, block ...)
=== 4/6 patch /system/etc/00-fix-metadata.sh ===
  patched /system/etc/00-fix-metadata.sh (810 bytes, block ...)
=== 5/6 force XML audio policy config (sysbta Bluetooth fix) ===
  patched /system/bin/audioserver (+0x1fc9a0, block ...)
  patched /system/lib64/libaudiopolicycomponents.so (+597704, block ...)
  patched /system/lib64/libaudiopolicycomponents.so (+610248, block ...)
  disabled sysbta serializer patch in /system/build.prop
  installed /system/etc/init/disable-sysbta.rc to override persisted sysbta property
  installed /system/etc/audio_policy_configuration_a2dp_offload_disabled.xml (22161 bytes)
=== 6/6 zero stale AVB tail + e2fsck ===
  zeroed 51060736 bytes of stale AVB tail
=== verification ===
  OK: ManagedProvisioning removed
  OK: overlay removed
  OK: hosts blocks present
  OK: metadata fix present
  OK: metadata script keeps phhsu_exec label
  OK: hosts keeps system_file label
  OK: audioserver forces XML policy config
  OK: clean XML audio policy installed
  OK: clean XML keeps system_file label
  OK: clean XML drops vendor a2dp/usb modules
DONE: ...
```

Then independently verify:

```sh
IMG=/mnt/c/path/to/crDroid-clean.img
debugfs -R 'stat /system/priv-app/ManagedProvisioning/ManagedProvisioning.apk' "$IMG"
# must print: File not found by ext2_lookup
debugfs -R 'cat /system/etc/hosts' "$IMG" | grep zero-touch
debugfs -R 'cat /system/etc/00-fix-metadata.sh' "$IMG" | grep make_f2fs
# the 4 bytes at 0x1fc9a0 of /system/bin/audioserver must be 1f 20 03 d5 (NOP)
debugfs -R 'dump /system/bin/audioserver /tmp/audioserver' "$IMG"
dd if=/tmp/audioserver bs=1 skip=$((0x1fc9a0)) count=4 2>/dev/null | od -An -tx1
# clean XML config present, labelled, and free of vendor a2dp/usb modules
debugfs -R 'stat /system/etc/audio_policy_configuration_a2dp_offload_disabled.xml' "$IMG"
debugfs -R 'ea_list /system/etc/audio_policy_configuration_a2dp_offload_disabled.xml' "$IMG"
debugfs -R 'cat /system/etc/audio_policy_configuration_a2dp_offload_disabled.xml' "$IMG" | grep -Ec 'module name="(a2dp|usb)"'
# also verify sysbta is disabled:
debugfs -R 'cat /system/build.prop' "$IMG" | grep 'persist.bluetooth.system_audio_hal.enabled'
# must read: persist.bluetooth.system_audio_hal.enabled=0000  (harmless boot default)
debugfs -R 'cat /system/etc/init/disable-sysbta.rc' "$IMG"
# must contain the LATE trigger (an `on init` setprop loses to /data/property every boot):
#   on property:persist.bluetooth.system_audio_hal.enabled=true
#       setprop persist.bluetooth.system_audio_hal.enabled false
# and both property branches in libaudiopolicycomponents.so must be unconditional:
# file offset 597704: 29010014, file offset 610248: 16fbff17
e2fsck -fn "$IMG"
```

**Stop if any check fails.** Do not hand-edit the image with random `debugfs`
commands; re-run the build script or report the failure.

**Gate 3:** all build verifications pass and `e2fsck -fn` is clean.

---

## 8. Phase 4 — flash

The tested path is `scripts/flash-hardened.ps1`, which performs the checks and
uses fastbootd.

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\flash-hardened.ps1 `
  -Image .\os\crDroid-clean.img -Wipe -Yes
```

On another unit the script auto-detects the serial and `current-slot` when
exactly one device is connected; with several devices add `-Serial <serial>`.
The per-unit differences are in `docs/08-flashing-another-unit.md`.

If it reports **no adb or fastboot device** while the tablet is on, it is
usually charge-only USB mode: unlock it, switch the USB notification to File
Transfer, re-enable USB debugging, accept the RSA prompt, then retry
(docs/05, "USB device disappears").

`-Yes` skips the interactive `WIPE` prompt. Use it only after the user has
consented (the `START-PROMPT.md` prompt counts as consent). Without `-Yes`, an
agent can hang waiting for keyboard input.

What it does:

1. Selects the target device (only one connected, or `-Serial <serial>`).
2. Verifies the device is `LT4901`.
3. Reboots to fastbootd.
4. Checks `unlocked: yes`.
5. Reads `current-slot` and `partition-size:system_<slot>`.
6. Resizes `system_<slot>` only if the image is larger than the partition.
7. Flashes `system_<slot>`.
8. Runs `fastboot -w` (with `-Wipe`).
9. Reboots and waits for `sys.boot_completed=1`.

Manual equivalent:

```powershell
& $ADB reboot fastboot
Start-Sleep -Seconds 15
& $FB devices
& $FB getvar current-slot
& $FB getvar unlocked
& $FB getvar partition-size:system_$SLOT
# only if needed:
& $FB resize-logical-partition "system_$SLOT" 3230326784
& $FB flash "system_$SLOT" .\os\crDroid-clean.img
& $FB -w
& $FB reboot
```

Notes:

- `fastboot -w` prints `File system type raw not supported` for `metadata`.
  **This is expected.** The hardened image formats it on first boot.
- Do not cancel the first boot because it looks slow. It takes 2–3 minutes.
- If the flash fails, stop. Do not try to flash `boot` or `vbmeta`.

**Gate 4:** flash reports OK and the device reboots.

### Flashing a second LT4901 unit

The hardened image is unit-independent; only `/data` history and the physical
device state differ. On every new unit, in order:

1. **Serial / multiple devices.** The scripts auto-select when one device is
   connected; pass `-Serial <serial>` otherwise.
2. **Slot.** Read `current-slot`; never assume `b` (the script does this).
3. **Unlock.** `unlocked: yes` is mandatory; never flash or relock otherwise.
4. **`/data` history.**
   - from another ROM or unknown → flash with `-Wipe`;
   - from the stock crDroid GSI → the persisted poison
     (`persist.bluetooth.system_audio_hal.enabled=true`) is corrected by
     `disable-sysbta.rc` on first boot; no wipe needed for this fix;
   - freshly wiped → nothing to correct.
5. **MDM enrollment.** If the unit was ever enrolled, a dirty `/data` keeps the
   device owner — wipe and confirm `dpm list-owners` is empty.
6. **USB state.** If adb/fastboot cannot see a powered-on unit, it is usually
   charge-only: unlock, USB notification → File Transfer, re-enable debugging,
   accept RSA, reboot with the cable attached (docs/05).
7. **Partition size.** The script resizes `system_<slot>` if needed; if the
   resize fails, stop (super has no free space).
8. **Expected first-boot noise** on a stock-GSI `/data`: two benign
   audioserver/audio-hal restarts and `BtAudioAIDLServiceSystem: Could not
   register sysbta` — normal, the service is never queried (docs/05).
9. **Verify the Bluetooth path every time**, not only MDM/metadata: pair the
   earbuds, play media, confirm `IBluetoothAudioProviderFactory/default` and
   `startSession` in the vendor MTK HAL, then the wired-aux check.

Full guide: `docs/08-flashing-another-unit.md`.

---

## 9. Phase 5 — boot and verify

Wait for the first boot:

```powershell
# poll up to 6 minutes
& $ADB shell getprop sys.boot_completed   # must become 1
```

Run the verifier:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\verify-device.ps1
```

It must report PASS for:

- `sys.boot_completed=1`
- `/metadata` mounted from a real block device, `f2fs` (not `tmpfs`)
- `/data` mounted from `dm-…`, `f2fs`
- `pm path com.android.managedprovisioning` empty
- `dpm list-owners` empty
- no Halo/MDM/ManagedProvisioning packages
- `ro.boot.veritymode=enforcing`
- `dumpsys media.audio_policy` loads the XML config (the audioserver/sysbta policy fix is active)
- `/system/etc/init/disable-sysbta.rc` contains the late
  `on property:persist.bluetooth.system_audio_hal.enabled=true` trigger
- the vendor BT audio provider factory (`IBluetoothAudioProviderFactory/default`)
  is registered (`service list`; `/system/build.prop` is root-only on this image
  and is not read)
- after connecting Bluetooth earbuds: `logcat -b all` shows the stack querying
  `IBluetoothAudioProviderFactory/default` (in the **device** VINTF manifest) and
  `startSession` landing in the **vendor audio HAL** process — not `/sysbta` /
  `BTAudioProviderFactoryAIDL` (the PHH HAL process). See docs/05 for the full
  A2DP speaker-only root cause and the persist-property clobber mechanism.

Manual checks:

```powershell
& $ADB shell "mount | grep ' /metadata '"
& $ADB shell "mount | grep ' /data '"
& $ADB shell "pm path com.android.managedprovisioning"
& $ADB shell "dpm list-owners"
& $ADB shell "getprop ro.boot.veritymode"
& $ADB shell "dumpsys media.audio_policy | grep 'Config source'"
# expected: Config source: /system/etc/audio_policy_configuration_a2dp_offload_disabled.xml
& $ADB shell "cat /system/etc/init/disable-sysbta.rc"
# expected: on property:persist.bluetooth.system_audio_hal.enabled=true
& $ADB shell "service list" | Select-String "IBluetoothAudioProviderFactory/default"
# expected: ...IBluetoothAudioProviderFactory/default...
& $ADB logcat -d -b all | Select-String "IBluetoothAudioProviderFactory"
# expected (after connecting the earbuds):
#   I servicemanager: Caller(pid=...) Found android.hardware.bluetooth.audio.IBluetoothAudioProviderFactory/default in device VINTF manifest.
# NOT: .../sysbta in framework VINTF manifest  (= the persist property clobber fix did not land)
```

Then the two boot tests:

1. Normal reboot:
   ```powershell
   & $ADB reboot
   # wait for sys.boot_completed=1
   powershell -ExecutionPolicy Bypass -File .\scripts\verify-device.ps1
   ```
2. Cold boot through the bootloader:
   ```powershell
   & $ADB reboot bootloader
   Start-Sleep -Seconds 15
   & $FB reboot
   # wait for sys.boot_completed=1
   powershell -ExecutionPolicy Bypass -File .\scripts\verify-device.ps1
   ```

**Stop if:**

- `/metadata` shows `tmpfs`;
- `ManagedProvisioning` or a device owner is present;
- either reboot lands in recovery;
- the verifier reports FAIL.

**Gate 5:** first boot + normal reboot + cold boot all pass verification.

---

## 10. Phase 6 — handoff

1. Leave the tablet at the Google setup wizard unless the user asks otherwise.
2. If the user wants Google apps, they must sign in; choose **"Don't copy"** if
   asked about restoring a backup.
3. Do not install Lawnchair/icon packs/extra apps unless asked. The tested unit
   keeps the stock crDroid UI.
4. Tell the user:
   - updates are manual (no OTA);
   - a factory reset keeps MDM removed but erases data;
   - do not erase `metadata` or run `fastboot -w` casually;
   - banking/UPI/DRM may not work (GSI limit);
   - keep a backup.
5. Feature audit (`docs/09` and `docs/10`):
   - Run the read-only diagnostics in `docs/09-feature-test-report.md`; restore
     any rotation/brightness/Night Light setting you changed.
   - Ask the user to run `docs/10-physical-test-checklist.md` for camera, face
     unlock, mic, charging, hotspot, MTP/OTG, SIM, cast, and the soak test;
     wait for their PASS/WARN/FAIL rows.
   - Fix defects that are fixable in this repo's scripts/docs. Do not try to
     patch GSI/vendor/hardware limits (`docs/07`, `docs/09` section 21), and
     never flash `vendor`/`system_ext`/`preloader` to work around one.
   - If a physical test reveals a real defect that needs a new image, report it
     and stop before flashing anything.
6. Post-setup clock (`docs/11`) — apply automatically, it does not need a flash:
   - Confirm no pending alarms in `com.android.deskclock`
     (`dumpsys alarm | findstr com.android.deskclock`). If any exist, ask first.
   - Install **Google Clock** (`com.google.android.deskclock`, free, Play Store).
   - Disable the stock clock: `pm disable-user --user 0 com.android.deskclock`.
   - Verify: only Google Clock is enabled, and
     `dumpsys appwidget | findstr com.google.android.deskclock/` lists at least
     5 widgets.
   - The stock home-screen clock widget is removed by the disable; the user adds
     the Google Clock widget from the picker. Do not install widget-host apps.
   - Optional cleanup only if the user asks: `pm trim-caches 900G` on the tablet
     and temp/build caches on the PC, following the safe/never lists in
     `docs/11`. Never delete user media or system data.

**Gate 6:** user informed; tablet usable; clock replaced; feature audit reported.

---

## 11. Failure handling

| Symptom | Meaning | Action |
|---|---|---|
| Recovery: "Can't load Android system. Your data may be corrupt." | `/metadata` is tmpfs or raw | Re-flash the **hardened** image; if already flashed, `fastboot format:f2fs metadata` in fastbootd, reboot, then re-verify |
| `/metadata` mounts as `tmpfs` | Metadata fix missing or first-stage mount failed | Check `debugfs -R 'cat /system/etc/00-fix-metadata.sh'` in the flashed image; rebuild |
| `ManagedProvisioning` still listed | Wrong image or patch not applied | Rebuild with the script; do not use `pm disable` |
| Device owner still present | MDM already enrolled in `/data` | Wipe data + flash the hardened image |
| `fastboot fetch` fails | Unsupported by bootloader | Do not chase it; not needed |
| `adb shell` dies in recovery | Broken recovery adbd | Use fastbootd, not recovery |
| `fastboot -w` says raw not supported | Expected for metadata | Continue; the fix handles it |
| Flash fails with "partition size" | Image larger than `system_<slot>` | Resize in fastbootd, then retry once |
| Boot hangs > 6 minutes | Something is wrong | Capture `adb logcat` if available; otherwise re-flash and verify |
| Earbuds connect but media stays on speaker | stack still queries `/sysbta` (persist property clobbered) | Confirm `/system/etc/init/disable-sysbta.rc` on the image has the `on property:...=true` late trigger; reboot once (init persists the correction); see docs/05 |
| `adb devices` empty, but Windows shows the "Android" composite | charge-only USB mode (no ADB/MTP interface) or USB debugging off | Fix on the tablet: unlock, USB notification → File Transfer, re-enable USB debugging, accept RSA; reboot with cable attached (docs/05) |
| Flash script dies "multiple devices connected" | another adb/fastboot device is attached | pass `-Serial <serial>` or disconnect the others |
| First boot: audio service restarts, `Could not register sysbta` | expected sysbta property correction / unqueried HAL service | No action; only repeated `initSessionType ... is not ready` from the MTK HAL is the failure signature (docs/05) |
| `verifiedbootstate=orange` | Unlocked bootloader | Not fatal; check `veritymode` and MDM/metadata instead |

If a gate fails twice, **stop** and report the exact command, output, and
device state. Do not invent a new procedure.

---

## 12. Reporting template

```text
Device: LAVA LT4901 (serial not recorded), slot <a|b>
Source: crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz
SHA256 xz: <hash> (match/mismatch)
SHA256 img: <hash> (match/mismatch)
Build: scripts/build-hardened-image.sh -> <out> (PASS/FAIL)
  ManagedProvisioning removed: yes/no
  overlay removed: yes/no
  hosts blocks: yes/no
  metadata fix: yes/no
  e2fsck: clean/errors
Flash: system_<slot> (OK/FAIL), wipe: yes/no
Boot 1: sys.boot_completed=<0|1>
  /metadata: <mount line>
  /data: <mount line>
  MDM path: <empty|...>
  device owner: <empty|...>
  veritymode: <...>
Reboot: PASS/FAIL
Cold boot: PASS/FAIL
Clock: Google Clock <version>; stock disabled: yes/no; widgets: <n>
Cleanup: <MB/GB> reclaimed (device / PC), or "skipped"
Handoff: setup wizard / user state
Feature audit (docs/09): PASS/WARN/FAIL/LIMIT per area
  <area>: <result> - <note>
Physical tests (docs/10): <rows or "pending user">
Fixes applied: <files/commits or "none">
Notes: ...
```

---

## 13. Quick command reference

```powershell
# tools
$ADB = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$FB  = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\fastboot.exe"

# device
& $ADB devices -l
& $ADB shell getprop ro.product.device
& $ADB shell getprop sys.boot_completed

# fastbootd
& $ADB reboot fastboot
& $FB devices
& $FB getvar current-slot
& $FB getvar unlocked
& $FB getvar partition-size:system_b

# flash (slot b example)
& $FB flash system_b .\os\crDroid-clean.img
& $FB -w
& $FB reboot

# emergency metadata format (fastbootd)
& $FB format:f2fs metadata
& $FB reboot
```

```sh
# image build / inspection (WSL Alpine)
sh scripts/build-hardened-image.sh SRC.img OUT.img
debugfs -R 'stat /system/priv-app/ManagedProvisioning/ManagedProvisioning.apk' OUT.img
debugfs -R 'cat /system/etc/hosts' OUT.img | grep zero-touch
debugfs -R 'cat /system/etc/00-fix-metadata.sh' OUT.img | grep make_f2fs
e2fsck -fn OUT.img
```
