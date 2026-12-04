# 07 — Flashing another LT4901 unit

This kit was tested on one LAVA LT4901. The hardened image is self-contained,
but a few things differ per unit. Read this before flashing a second tablet.

## What is the same on every LT4901

- Board: MediaTek MT8786, Android 13 vendor base, AIDL audio HAL.
- Partition layout: `system` is a logical partition inside `super` with two
  slots (`system_a` / `system_b`); the tested size is 3,230,326,784 bytes.
- Every hardening lives **in the system image** — ManagedProvisioning and its
  overlay removed, zero-touch hosts blocks, the `/metadata` mount fix, the
  audioserver/audio-policy patches, the clean A2DP XML, and the
  `disable-sysbta.rc` late trigger. Nothing depends on the unit's `/data`
  except properties an earlier install may have written there.

## What can differ, and what to do

| Difference | Why it matters | What to do |
|---|---|---|
| Current slot may be `a` | flashing `system_b` blindly writes the wrong slot | `flash-hardened.ps1` reads `current-slot`; never hardcode `system_b` |
| `/data` provenance unknown or from another ROM | old credentials, encryption keys, MDM enrollment | flash with `-Wipe` |
| `/data` from the stock crDroid GSI | `persist.bluetooth.system_audio_hal.enabled=true` (TrebleApp wrote it) | no wipe needed; the rc corrects it on first boot |
| Freshly wiped `/data` | no persisted poison exists | the trigger never fires; build.prop `0000` keeps the stack on `/default` |
| Bootloader locked | a modified image on a locked device bricks it | `fastboot getvar unlocked` must be `yes`; stop otherwise |
| Partition smaller than the image | the flash fails or truncates | the script resizes automatically; if the resize fails, stop (super is too small) |
| Unit already enrolled in MDM | a dirty `/data` keeps the device owner | wipe is mandatory; verify `dpm list-owners` is empty |
| Windows ADB driver / charge-only mode | adb and fastboot cannot see the unit | see "USB device disappears" below and in docs/05 |
| Several devices connected | adb/fastboot commands become ambiguous | pass `-Serial <serial>` to both scripts |

## USB device disappears (seen on the test unit)

During the test session the tablet once enumerated in Windows as a MediaTek
Android composite (`USB\VID_0E8D&PID_201C\<serial>`) with status OK but **no
ADB or MTP interface** — adb showed nothing and `fastboot devices` was empty.
That is a charge-only USB state, not a driver crash. Fix it on the tablet:

1. Unlock the screen.
2. Pull down the notification shade, tap the USB notification, switch to
   **File Transfer** (or "USB debugging" if offered).
3. If USB debugging was toggled off, re-enable it in Developer options and
   accept the RSA prompt.
4. If still invisible, reboot the tablet with the cable attached and unlock it
   once.

`scripts\fix-usb-adb-guid.ps1` (run elevated) registers the ADB interface GUID on the
WinUSB node; it now auto-detects the unit's serial (`-Serial` if several are
connected). It only helps when the device node exists at all.

## First boot on a unit that previously ran the stock GSI

`/data/property` still holds `persist.bluetooth.system_audio_hal.enabled=true`,
so the first boot does:

1. the persist load applies `true`;
2. `disable-sysbta.rc` sets it to `false` (init persists the correction);
3. `phh-prop-handler.sh` runs its true branch and then its false branch —
   two benign audioserver/audio-hal restarts in the first seconds of boot.

On later boots the stored value is `false`, the trigger is dormant, and at
most one benign restart happens. Neither is a failure. See docs/05, "Bluetooth
earbuds connect but audio stays on the speaker" and "Harmless messages that
are NOT the bug".

## Checklist for a new unit

1. `adb devices -l` — accept the RSA prompt. If no device, fix USB mode (see
   above / docs/05).
2. More than one device? Add `-Serial <serial>`.
3. Confirm `ro.product.device=LT4901` and `ro.hardware=mt8786`.
4. Flash: `flash-hardened.ps1 -Image .\os\crDroid-clean.img [-Wipe] [-Serial <serial>]`.
   It checks the model, reads the slot, checks the unlock state, resizes if
   needed, and writes only `system_<current-slot>`.
5. Wipe if the unit's `/data` provenance is unknown or it was ever enrolled.
6. Wait for boot, then `verify-device.ps1` (add `-Serial` if several devices).
7. Normal reboot and cold boot; verify after each.
8. Bluetooth test: pair earbuds, play media — sound must come from the earbuds.
   `logcat -b all` must show `IBluetoothAudioProviderFactory/default` and
   `startSession` in the vendor MTK HAL (`MtkBTAudioProvider*`), never
   `/sysbta`. See docs/05 for the exact expected lines.
9. Wired-aux test: plug headphones while media plays — the speaker must mute.
10. Only then hand off.

## Never

- flash any partition other than `system_<current-slot>`;
- flash on a locked bootloader, or relock it with the modified image;
- "fix" MDM with `pm disable` / `pm uninstall` instead of a wipe;
- judge a rebuilt image by the hash warning — verify the patches instead
  (docs/03, section 3).
