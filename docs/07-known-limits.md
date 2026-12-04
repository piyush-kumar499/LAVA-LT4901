# 07 — Known limits of this setup

This is a **Generic System Image (GSI)** running on a tablet whose vendor
partition is stock Android 15. That combination is useful, but it is not the
same as a device-specific ROM. Set expectations accordingly.

## Play Integrity / banking / UPI

The bootloader is unlocked and the system image is modified. Google Play
Integrity will likely report the device as not certified for sensitive
features.

What this means in practice:

- **Banking and UPI apps** may refuse to run, or may block payments.
- Some games and anti-cheat apps may refuse to start.
- Some government/identity apps may refuse to run.
- Play Store itself usually works for normal apps, but "device is certified"
  may be false.

There is no supported fix in this repo. Locking the bootloader or re-signing
AVB would be a different project and is not tested.

## DRM / streaming

Widevine L1 is normally tied to a locked, verified boot chain. On this setup:

- Netflix and similar services may play only in SD, or refuse HD.
- Some streaming/download apps may fail.
- Downloads for offline playback may be blocked.

This is a DRM policy limit, not a bug in the install.

## Camera, sensors, modem

The vendor partition and kernel are stock. The GSI uses the vendor HALs, so:

- The camera usually works, but some modes/features may be missing or slow.
- Fingerprint (if present) may behave differently.
- Bluetooth, Wi-Fi and mobile data generally work, but carrier-specific
  features (VoLTE/VoWiFi) may not.
- GPS and sensors may have quirks.

Test the features you depend on before relying on the tablet.

## Confirmed hardware profile (LT4901)

Verified by a read-only audit on a retail LT4901 running this GSI. Treat this
as the model's expected hardware, not a guarantee for every unit.

**Present and working:** accelerometer, 10-slot multitouch panel
(himax), 3.5 mm headphone jack, speaker, microphone, 2 cameras (rear with
flash + front), GNSS (GPS/GLONASS/Galileo/BeiDou/NavIC), Wi-Fi 5 GHz +
Wi-Fi Direct + hotspot, Bluetooth (A2DP/AVRCP/HFP/HID/PAN/PBAP/MAP/OPP/SAP),
USB OTG host, haptic actuator, camera-based face unlock (AOSPA Sense).

**Absent (hardware):**

- ambient-light sensor → no automatic brightness;
- proximity sensor → the screen does not blank against your face in a call;
- gyroscope, magnetometer/compass, barometer;
- NFC;
- fingerprint sensor (face only);
- FM radio, IR blaster;
- HDR display and wide colour (sRGB panel, 60 Hz only);
- Miracast / Wi-Fi Display (`wifi_display` service is not in the GSI;
  Chromecast through Google Home may still work).

**Absent (GSI/vendor, not hardware):**

- Widevine L1 provisioning (`vendor.trustkernel.widevine_keybox.deployed`
  is `false`) — expect L3/SD playback in Netflix-class apps;
- the optional camera-extension library (`system_ext/lib64/libcsextimpl.so`),
  so CameraX HDR/night extensions are unavailable while normal camera use
  works;
- `android.hardware.vibrator` feature declaration, even though the vibrator
  service works (Play Store may hide a few vibration-dependent apps).

`docs/09-feature-test-report.md` has the evidence and
`docs/10-physical-test-checklist.md` lists the tests that still need hands on
the device.

## No root

The GSI is a `user` build with `ro.debuggable=0`, no `su`, and no root
management app. Do not expect:

- `adb root`;
- `/system` remount;
- Magisk/KernelSU;
- reading `/dev/block/by-name/*` over adb.

Recovery adbd is also broken on this device. Use fastbootd for system-level
operations.

## No OTA updates

There is no automatic update channel. Every update is a manual re-flash and
must be re-hardened. See `docs/06-updates-and-maintenance.md`.

## Performance

The tablet has 3.8 GB RAM and a mid-range MT8786. Android 16 is heavier than
the stock Android 15 build. Expect:

- slower first boot and app installs;
- more aggressive background-app killing;
- occasional jank in heavy apps.

This is normal for a GSI on this hardware, not a sign of a broken install.

## Encryption and data

`/data` uses file-based encryption with a metadata key stored on the
`metadata` partition. Consequences:

- If `metadata` is erased/formatted, old `/data` is unrecoverable.
- A factory reset or `fastboot -w` erases data by design.
- The hardened script prefers booting over preserving data if `metadata` is
  corrupted; it will format it and the old data is lost.

Keep backups.

## App crashes

Individual apps can crash on a GSI even when the system is stable. Common
causes:

- Play Integrity / SafetyNet checks;
- missing vendor features;
- 64-bit-only assumptions;
- DRM.

A single app crashing is not evidence that the OS install failed. Check whether
the system boots and passes `scripts/verify-device.ps1`; if it does, the issue
is app-specific.

## Warranty and support

Unlocking the bootloader and flashing a GSI voids the warranty. LAVA/crDroid
support will not help with this configuration. This repo documents a tested
procedure, not an official product.

## What is actually guaranteed

Only this:

- The exact source image and scripts in this repo were used on a LAVA LT4901.
- The resulting device booted through a wipe, a normal reboot, and a cold boot.
- `ManagedProvisioning` was absent and `/metadata` was a real f2fs partition.
- `verifiedbootstate=green` and `veritymode=enforcing` on the tested unit.

Everything else — long-term stability, every app, every future update — depends
on the GSI, the vendor, and the app. Test before relying on it.
