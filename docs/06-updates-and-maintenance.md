# 06 — Updates and maintenance

## There is no automatic OTA

This setup does **not** receive automatic updates:

- It is a **GSI**, not the vendor's stock firmware.
- The installed crDroid GSI ships **no updater app**. `phh-ota` exists as a
  command-line binary but does not run an automatic update service.
- The system image is modified (MDM removed, hosts patched, AVB tail zeroed).
  A stock OTA would either fail verification or overwrite the hardening.

If Android shows a "system update" prompt, **do not accept it**. There is no
supported OTA channel for this configuration, and an update can bring back the
MDM path or the boot loop.

## How to update manually

Every update is a full re-flash and must be re-hardened:

1. **Back up** `/data`. The update may require a wipe, especially if the new
   GSI has different signing keys.
2. Download the new GSI and verify its SHA-256.
3. Rebuild it with this repo's builder:
   ```sh
   sh scripts/build-hardened-image.sh NEW.img NEW-hardened.img
   ```
   This re-applies:
   - `ManagedProvisioning` removal;
   - zero-touch hosts blocks;
   - the metadata mount/format fix;
   - AVB tail handling.
4. Validate the output (`docs/03`, section 3).
5. Flash `system_<slot>` in fastbootd.
6. Wipe if the new build requires it (recommended for a major version change).
7. Run the full verification (`docs/04`, sections 7–9): first boot, normal
   reboot, cold boot.

Do not flash a new GSI without rebuilding it. A stock GSI will reintroduce both
problems.

## Security patches

Security patches arrive only with a new GSI build. There is no monthly OTA.
Check the upstream release page from `resources/gsi-download.md` for newer
builds, then follow the manual update procedure.

The tested build has security patch **2026-09-01**.

## Factory reset behavior

A factory reset from Settings:

- erases `/data` (all user data);
- formats `metadata` through recovery, or leaves it in a state the hardened
  script can handle;
- **keeps** the system image, so `ManagedProvisioning` stays deleted and the
  hosts blocks stay in place.

After a factory reset, the tablet should boot to the setup wizard with no MDM.
Verify with:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\verify-device.ps1
```

If the reset leaves `metadata` raw, the hardened script formats it on first
boot. That is the intended behavior.

## `fastboot -w` behavior

`fastboot -w`:

- erases `userdata`;
- erases `metadata` but does **not** format it;
- leaves `system` untouched.

With the hardened image, the first boot formats `metadata` and the second boot
works. With an unpatched image, the second boot fails. This is the core reason
for the metadata patch.

## Do not erase `metadata`

The metadata partition holds the key that decrypts `/data`. Erasing or
formatting it makes existing `/data` unreadable. Only do it when you intend a
full wipe.

If `metadata` becomes corrupted, the hardened script will format it to keep the
tablet bootable — but the old data is unrecoverable. That is a deliberate
trade-off: boot rather than loop forever.

## Backup strategy

Because there is no OTA and a wipe is always possible:

- Copy photos/videos/documents to a PC or SD card regularly.
- If you sign in to Google, enable backup; otherwise there is no cloud copy.
- Keep the original GSI and, if possible, the stock LAVA firmware, so you can
  always re-flash.
- Keep a copy of this repo and the exact source image hash you used.

## Upgrading to a different Android version

A newer GSI (for example crDroid 13 / Android 17) is **not tested** by this
repo. The procedure may still work, but:

- the file layout inside `system` can change;
- the metadata script or hosts path can change;
- the vendor compatibility can regress.

If you try it, rebuild with the script and re-run every verification gate. If
the build script refuses to patch a file, do not force it; investigate first.

## What to keep on the PC

- `crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz` (and its hash);
- your hardened `crDroid-clean.img`;
- this repo;
- a copy of the stock firmware, if you have one;
- `adb`/`fastboot` platform-tools.

That set is enough to rebuild or roll back.
