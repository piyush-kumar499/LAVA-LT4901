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
| `adb devices` empty but Windows shows the "Android" composite | charge-only USB mode or USB debugging off | Fix on the tablet: unlock, USB notification → File Transfer, re-enable USB debugging, accept RSA; reboot with cable attached (see "USB device disappears" below) |
| Flash script dies "multiple devices connected" | another adb/fastboot device is attached | pass `-Serial <serial>` |
| First boot: audio service restarts or "Could not register sysbta" | expected sysbta property correction / unqueried HAL service | No action; only `initSessionType ... is not ready` from the MTK HAL is the bug |
| Setup wizard enrolls MDM again | unpatched system image | Rebuild with `ManagedProvisioning` removed |
| `adb shell` in recovery crashes | broken recovery adbd | Use fastbootd; do not use recovery |
| `fastboot fetch` fails | bootloader does not implement it | Not needed; use adb/fastboot |
| `*-cow` partitions reappear | virtual-A/B snapshots | Harmless; `fastboot snapshot-update cancel` in fastbootd |
| `adb pull /dev/block/...` denied | no root | Not needed; do not chase it |
| `fastboot -w` says raw metadata | expected | Continue; the fix formats it |
| Bluetooth earbuds connect but sound stays on the speaker | BT stack queries the sysbta provider factory (`persist.bluetooth.system_audio_hal.enabled` persisted as `"true"` in `/data/property`), so A2DP sessions start in the PHH HAL process instead of the vendor MTK HAL | Flash the hardened image (late-trigger rc forces the property off after the persist load); verify logcat shows the stack querying `.../default` |
| Wired headphones still play on the speaker | DevInputJack overlay is disabled | Enable `me.phh.treble.overlay.devinputjack` (TrebleApp or `cmd overlay enable`) |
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

## USB device disappears (charge-only)

Symptom: `adb devices` and `fastboot devices` show nothing, while Windows shows
a MediaTek "Android" composite (`USB\VID_0E8D&PID_201C\<serial>`) with status OK
but no ADB/MTP child interfaces. This happened on the test unit mid-session.

Cause: the tablet is in charge-only USB mode (or USB debugging was switched
off), not a driver failure.

Fix, on the tablet:

1. Unlock the screen.
2. Pull down the notification shade, tap the USB notification, switch to
   **File Transfer** (or "USB debugging" if offered).
3. If USB debugging was toggled off, re-enable it in Developer options and
   accept the RSA prompt.
4. If it is still invisible, reboot the tablet with the cable attached, then
   unlock once.

On Windows, run `scripts\fix-usb-adb-guid.ps1` elevated to register the ADB interface
GUID on the WinUSB node (it auto-detects the unit's serial; add `-Serial` if
several are connected). It only helps when the device node exists at all.

## First boot hangs

- Give it at least 6 minutes.
- Check `adb devices`; if `unauthorized`, unlock the screen and accept.
- If `adb` is available, capture:
  ```powershell
  & $ADB logcat -d -b all -v time > boot-log.txt
  ```
- Look for `vold`, `fscrypt`, `metadata`, `fsck.f2fs`, `F2FS-fs` errors.
- If the device is in recovery, re-flash and wipe.

## Bluetooth earbuds connect but audio stays on the speaker

The earbuds pair and connect (A2DP reaches `STATE_CONNECTED`), but media keeps
playing through the speaker. There are two independent sysbta problems on this
tablet; the hardened image fixes both.

### Problem A — audioserver boot hang (sysbta policy module)

The GSI's `libaudiopolicycomponents.so` (PHH serializer patch) injects a
`sysbta` module into the XML audio policy when the property is enabled. `sysbta`
is a **HIDL 2.0** audio HAL (`IDevicesFactory/sysbta` in the GSI's
`bluetooth_audio_system.xml`), while this tablet's primary audio HAL is
**AIDL**. `DevicesFactoryHalAidl` opens every module as
`android.hardware.audio.core.IModule/<name>`, and there is no `IModule/sysbta`
service — `audioserver` blocks forever in `getServiceInstance()`.

Fixed by:

1. One NOP in `/system/bin/audioserver` (`+0x1fc9a0`, `1f 20 03 d5`) so the
   XML policy path is always taken.
2. Both `b.eq` branches in `libaudiopolicycomponents.so` that follow
   `property_get_bool("persist.bluetooth.system_audio_hal.enabled")` turned
   unconditional (`+597704`: `29 01 00 14`, `+610248`: `16 fb ff 17`), so the
   serializer can never inject the unloadable module.
3. A clean copy of the vendor configuration at
   `/system/etc/audio_policy_configuration_a2dp_offload_disabled.xml` — keeps
   the vendor `bluetooth` include (the vendor does provide `IModule/bluetooth`)
   but drops the `a2dp` and `usb` includes, which have no AIDL service here.

### Problem B — A2DP session starts in the wrong process (the speaker-only bug)

The BT stack itself (in the BT apex's `libbluetooth_jni.so`, PHH miku patch
`0002-audio_hal_interface-Optionally-use-sysbta-HAL.patch`) picks the audio
provider factory from the same property:

```cpp
osi_property_get_bool("persist.bluetooth.system_audio_hal.enabled", false)
  ? "android.hardware.bluetooth.audio.IBluetoothAudioProviderFactory/sysbta"
  : "android.hardware.bluetooth.audio.IBluetoothAudioProviderFactory/default"
```

The getter is opt-in: it returns true **only** for the exact string `"true"`.
With `"true"`, the stack queries `/sysbta` — the PHH system-side HAL (its own
process) — and `startSession`/`OnSessionStarted` land there. The vendor MTK
audio HAL, which owns this tablet's A2DP routing, never sees the session start,
so `initSessionType: A2DP_SOFTWARE_ENCODING_DATAPATH is not ready` repeats,
`createProxy`/`populateConnectedDevicePort`/`connectExternalDevice` fail, and
no Bluetooth output port ever exists. With any other value the stack queries
`/default`, which the vendor MTK HAL implements (AIDL v4) — the normal phone
path.

**Why a simple property override did not work:** the property is `persist.*`.
While the stock GSI was installed, TrebleApp's `Audio.startup()` synced the
property into its preferences and the preference-change listener wrote
`"true"` back through the property service — persisting it into
`/data/property`. At every boot, init re-applies `/data/property` **after** the
build.prop defaults and after `on init` rc actions, so the stored `"true"`
clobbered our early `setprop`. Proof in the boot log: PHH's
`phh-prop-handler.sh` (triggered by `vndk.rc` on every value change) runs
`restartAudio` for `"true"`/`"false"` — the vendor audio HAL process visibly
restarts a few seconds into boot (new pid, e.g. 1345 → 1967), which only happens
if the effective value was `"true"`.

The fix is a **late trigger** instead of an early setprop
(`/system/etc/init/disable-sysbta.rc`):

```rc
on property:persist.bluetooth.system_audio_hal.enabled=true
    setprop persist.bluetooth.system_audio_hal.enabled false
```

It fires the moment the poisoned value appears (persist load or trigger replay)
— within the first second of boot, long before the BT stack starts — and init
persists the correction back into `/data/property`, so after one boot the
stored value is `"false"` and the trigger stops firing. `build.prop` keeps a
harmless `0000` boot default (not `"true"`, so the getter returns false).

Verify (connect the earbuds, then):

```powershell
& $ADB logcat -d -b all | Select-String "IBluetoothAudioProviderFactory"
```

Expected after the fix — the stack must query the **vendor** factory:

```
I servicemanager: Caller(pid=...,sid=u:r:bluetooth:s0) Found
  android.hardware.bluetooth.audio.IBluetoothAudioProviderFactory/default
  in device VINTF manifest.
```

and the session must start in the **vendor audio HAL process** (the one logging
`MTKAdapterLayer` / `AudioALSAHardware`), not in the PHH `BTAudioProviderFactoryAIDL`
process. If the log still shows `.../sysbta in framework VINTF manifest`, the
rc did not land: check

```sh
debugfs -R 'cat /system/etc/init/disable-sysbta.rc' <image>
```

for the `on property:...=true` trigger, and reboot once more (the correction is
persisted by init on the first boot that runs it).

If `Config source` in `dumpsys media.audio_policy` still says `AIDL HAL`, the
audioserver patch is missing: you are running an unpatched image. Rebuild with
`scripts/build-hardened-image.ps1` and flash only `system_<slot>`.

If the boot hangs on `IModule/sysbta` / `IModule/a2dp` / `IModule/usb`, the
`libaudiopolicycomponents.so` NOPs or the clean XML are missing: check
`+597704` is `29 01 00 14` and `+610248` is `16 fb ff 17`, and that
`/system/etc/audio_policy_configuration_a2dp_offload_disabled.xml` has no
`xi:include` for `a2dp_in_...` or `usb_...` but still includes the vendor
`bluetooth_audio_policy_configuration.xml`.

### Harmless messages that are NOT the bug

Two boot-time messages look alarming but are expected on a healthy boot:

- `BtAudioAIDLServiceSystem: Could not register sysbta for
  android.hardware.audio@2.0-impl-system.so` — the PHH system-side sysbta HAL
  service still starts at boot and tries to register its HIDL
  `IDevicesFactory/sysbta` interface. On this AIDL-only device there is no
  hwservicemanager/VINTF entry, so registration fails — and the service is
  then never queried, because the BT stack opens `/default`. Harmless.
- `BTAudioClientAIDL: SetAllowedLatencyModes: BluetoothAudioHal is not ready`
  — a benign race in the AOSP stack while the session is being set up; it
  saves the latency modes and applies them once the session exists. Only
  `initSessionType: A2DP_SOFTWARE_ENCODING_DATAPATH is not ready` repeated
  from the **MTK HAL** process is the failure signature of the old bug, and it
  must not appear.

## Wired headphones still play on the speaker

The jack is detected through an input device, not through the codec's jack
report. The GSI ships a static RRO for this:
`me.phh.treble.overlay.devinputjack`. It must be enabled, and
`persist.sys.overlay.devinputjack` must be `true`.

Check:

```powershell
& $ADB shell "cmd overlay list | grep devinputjack"
& $ADB shell "getprop persist.sys.overlay.devinputjack"
```

Expected:

```
[x] me.phh.treble.overlay.devinputjack
true
```

If the overlay is `[ ]`, enable it:

```powershell
& $ADB shell "cmd overlay enable me.phh.treble.overlay.devinputjack"
& $ADB shell "setprop persist.sys.overlay.devinputjack true"
& $ADB reboot
```

The TrebleApp switch **"Use alternative way to detect headsets"** does the same
thing. After rebooting, plugging the jack must silence the speaker; check
`dumpsys media.audio_flinger` for an output track on `0x8`
(`AUDIO_DEVICE_OUT_WIRED_HEADPHONE`).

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
