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

Specific to the LT4901 rear camera (verified on this unit):

- The rear module is **fixed-focus**. Camera2 reports AF mode names but
  `LENS_INFO_MINIMUM_FOCUS_DISTANCE=0.0`, so tap-to-focus has no effect and
  close-up shots are soft.
- The LED works as a **torch** (Quick Settings) and as a **still-capture
  flash in Open Camera**, which sets `FLASH_MODE` explicitly; the stock vendor
  HAL fires it (verified: `FlashMode:2`, `setFlashOn(): duty(1)`,
  `StrobeDrvFlashlight: setOnOff(): enable(1)`, then `setFlashOff()` 273 ms
  later with the photo saved in that window).
- Aperture **cannot** fire it: the HAL exposes only `AE_MODE_OFF/ON`, with no
  `ON_AUTO_FLASH` / `ON_ALWAYS_FLASH`, so CameraX's flash button is a no-op.
  The stock LAVA app used MediaTek vendor extensions that the GSI does not
  ship. Use Open Camera for flash photos.

Test the features you depend on before relying on the tablet.

## Confirmed hardware profile (LT4901)

Verified by a read-only audit on a retail LT4901 running this GSI. Treat this
as the model's expected hardware, not a guarantee for every unit.

**Present and working:** accelerometer, 10-slot multitouch panel
(himax), 3.5 mm headphone jack, speaker, microphone, 2 cameras (rear with
flash/torch LED — still-capture flash works in Open Camera; the rear camera is
fixed-focus), GNSS
(GPS/GLONASS/Galileo/BeiDou/NavIC), Wi-Fi 5 GHz +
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

The biggest *avoidable* stutter source on this tablet is **window background
blur**. With blur on, the launcher measured ~36 % janky frames; with
`disable_window_blurs=1` it dropped to ~14 %. The launcher's own **Background
blur depth** (`pref_blur_depth`) is the other half: at its stock 30 the app
drawer measured 33 % jank, at 0 it measured 14.5 %. The shade also benefits
from blurs off (46 % → 33 % jank, 48 → 29 ms median). This unit now runs the
full speed profile: launcher depth 0, `disable_window_blurs=1`, and all
animation scales at **0.5**. That removes the frosted glass from the shade,
QS and dialogs and shortens transitions; Settings scrolling itself is smooth
(2.7 % jank). Everything is reversible in Developer options (*Disable window
blurs*, animation scales) or Launcher settings (*Background blur depth*). If
you restore the blur and 1.0× animations, expect the stutter back; that is the
trade-off on this GPU.

## Charging estimate

The vendor fuel gauge does not publish a reliable maximum charge current
(`Max charging current: 0` in `dumpsys battery`), and its instantaneous
current is noisy near full charge. Android's "time to full" can therefore
show a nonsense value (for example "3 days") right after plugging in or at
100 %. It settles within a few minutes; trust the battery percentage, not the
ETA. Charging speed itself depends on the source: a PC USB data port (SDP)
gives roughly 180 mA net on this tablet, while a proper wall charger is much
faster. Use the charger that shipped with the tablet.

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
