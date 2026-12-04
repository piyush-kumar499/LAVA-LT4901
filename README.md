# LAVA LT4901 — crDroid 12.12 GSI install & hardening kit

A reproducible, AI-readable procedure to install **crDroid 12.12 (Android 16
QPR2, arm64-ab, GAPPS)** on a **LAVA LT4901**, permanently remove the
government/MDM ("Halo") zero-touch provisioning, and fix the second-boot
**"Can't load Android system. Your data may be corrupt."** loop.

> **AI agents: read [`AGENT.md`](AGENT.md) before touching the tablet.**
> It contains the hard safety rules, gates and stop conditions. Do not
> improvise or skip verification.

> **Humans:** read `docs/01` → `docs/04` in order. The short version is below,
> but the docs contain the reasons and the failure modes.

## Status

| Item | Result |
|---|---|
| Device | LAVA LT4901, MT8786 / mt6768, 3.8 GB RAM, 800×1340 |
| OS | crDroid 12.12 GSI, Android 16, arm64-ab, GAPPS, 2026-09-22 |
| MDM / zero-touch | Permanently removed from the system image; blocked in `hosts` |
| Boot loop | Fixed; verified through wipe → boot → reboot → cold boot |
| Verified boot | `verifiedbootstate=green`, `veritymode=enforcing` |
| Root | Not available (user build, `ro.debuggable=0`) |
| Updates | Manual only; no OTA (see `docs/06-updates-and-maintenance.md`) |

## The two problems this repo solves

### 1. MDM came back after every wipe

The zero-touch enrollment used
`/system/priv-app/ManagedProvisioning/ManagedProvisioning.apk`, the only
component allowed to silently become device owner. It lives in the **system
image**, so a factory reset never removed it. `pm disable-user` and settings
changes are wiped by a factory reset.

**Fix:** delete the APK and its RRO overlay from the system image, and block
`zero-touch.googleapis.com`, `deviceprovisioning.googleapis.com` and
`androidmanagement.googleapis.com` in `/system/etc/hosts`.

### 2. Second boot fell into recovery ("data may be corrupt")

`fastboot -w` erases the `metadata` partition but leaves it **raw**. First-stage
init then cannot mount it, and the GSI mounts a **tmpfs** over `/metadata`. The
`/data` metadata-encryption key is created in that tmpfs, so it disappears on
the next boot and `/data` can no longer be decrypted.

**Fix:** replace `/system/etc/00-fix-metadata.sh` with a version that mounts the
real f2fs `metadata` partition, formats it with `make_f2fs` if it is raw, and
only falls back to tmpfs as a last resort. It runs at `on early-init`, before
`vold` (`on early-fs`).

Both fixes are applied **inside the system image**, so they survive a factory
reset and `fastboot -w`.

## Repository map

| Path | Purpose |
|---|---|
| `START-PROMPT.md` | **Copy-paste prompt for one-run AI installation** |
| `AGENT.md` | **AI playbook** — rules, gates, exact commands, stop conditions |
| `docs/01-device-profile.md` | Hardware, partitions, why the bugs happen |
| `docs/02-prerequisites.md` | PC tools, WSL, USB debugging, bootloader unlock |
| `docs/03-build-hardened-image.md` | Download GSI, patch it, validate the output |
| `docs/04-flash-and-verify.md` | fastbootd flash, wipe, boot, verification |
| `docs/05-troubleshooting.md` | Symptom → cause → fix, exact error strings |
| `docs/06-updates-and-maintenance.md` | Manual updates, backups, factory reset |
| `docs/07-known-limits.md` | GSI limitations (banking, DRM, Play Integrity, …) |
| `docs/08-flashing-another-unit.md` | Flashing a second LT4901: slot, `/data` history, USB, MDM, first-boot noise |
| `docs/09-feature-test-report.md` | Feature audit: PASS/WARN/FAIL, evidence, fixable vs GSI/vendor limit |
| `docs/10-physical-test-checklist.md` | Hands-on checklist for camera, touch, mic, charging, SIM, USB, cast |
| `resources/device-facts.md` | Full device/property/partition reference |
| `resources/gsi-download.md` | Exact upstream release, URLs, SHA-256 |
| `resources/00-fix-metadata.sh` | The boot-loop fix that gets written into the image |
| `resources/hosts-additions.txt` | Zero-touch hosts entries |
| `resources/partition-map.txt` | `lpdump` of `super` (slot `_b`) |
| `resources/fstab-mt8786.txt` | Stock vendor fstab (metadata/userdata lines) |
| `scripts/download-gsi.ps1` | Download, verify, and decompress the exact GSI |
| `scripts/build-hardened-image.sh` | Reproducible image builder (WSL/Linux) |
| `scripts/build-hardened-image.ps1` | Windows/WSL wrapper for the builder |
| `scripts/flash-hardened.ps1` | Guided Windows flash (fastbootd, resize, wipe) |
| `scripts/verify-device.ps1` | Automated post-boot verification |
| `scripts/check-prereqs.ps1` | Tool/device/space checks |
| `CHECKSUMS.txt` | Source-image, resource, and tested-output hashes |
| `SUMMARY.md` | Sanitized historical session log (sections 9–11 are relevant) |
| `LICENSE` | MIT license for this documentation/scripts |

Local-only files (`os/`, `apk/`, `screenshots/`, `etar_src/`, `tools/`,
`bootcap/`, `prefs/`) are excluded by `.gitignore`. They are session artifacts,
not part of the install kit.

## Quick start (human)

1. **Back up everything.** This procedure wipes `/data`.
2. Unlock the bootloader (it wipes data) and enable USB debugging.
3. Install Android platform-tools and WSL Alpine with `e2fsprogs-extra` and
   `xz` (see `docs/02-prerequisites.md` for the exact command).
4. Download and verify the exact GSI:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\download-gsi.ps1
   ```
5. Build the hardened image:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\build-hardened-image.ps1 `
     -Source .\os\crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img `
     -Output .\os\crDroid-clean.img -Force
   ```
6. Flash it (this wipes data):
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\flash-hardened.ps1 `
     -Image .\os\crDroid-clean.img -Wipe -Yes
   ```
7. Wait 2–3 minutes for the first boot, then run:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\verify-device.ps1
   ```
8. Reboot once and verify again; then cold-boot via the bootloader and verify.
9. Finish the Google setup wizard. Choose **"Don't copy"** if asked about a
   backup.

## Quick start (AI) — one prompt

Give the agent the repository link and paste the prompt from
[`START-PROMPT.md`](START-PROMPT.md). It authorizes the download, build, data
wipe, fastbootd flash, and verification in one run, while keeping the safety
gates in `AGENT.md`.

Short version:

```text
Read README.md and AGENT.md in this repo and install the hardened crDroid 12.12 GSI on my LAVA LT4901 end-to-end. I authorize the download, build, data wipe, and fastbootd flash. Stop only on a failed safety gate. Do not install extra apps or launchers.
```

## Requirements

- Windows 10/11 with PowerShell 5.1+ (tested), or Linux/macOS with `adb` and
  `fastboot` for the flash step.
- Android platform-tools 34+ (tested with 37.0.1).
- WSL2 + Alpine (or any Linux) with `debugfs`, `e2fsck`, `dumpe2fs`, and `xz`
  (for building and decompressing the image). `make_f2fs` is already inside the
  GSI.
- 10 GB free disk space (source image 1.1 GB compressed / 3.2 GB raw, plus the
  hardened copy).
- A LAVA LT4901 with an **unlocked bootloader**.
- Patience: image copy ~6 minutes on WSL/DrvFs, flash ~2.5 minutes, first boot
  ~2–3 minutes.

## Verification checklist (must all pass)

- [ ] `getprop sys.boot_completed` = `1`
- [ ] `mount | grep ' /metadata '` shows a **real block device** + `f2fs`
      (not `tmpfs`)
- [ ] `mount | grep ' /data '` shows `dm-…` + `f2fs`
- [ ] `pm path com.android.managedprovisioning` prints nothing
- [ ] `dpm list-owners` prints nothing
- [ ] `pm list packages` has no Halo/MDM/ManagedProvisioning entry
- [ ] `getprop ro.boot.veritymode` = `enforcing`
- [ ] Normal `adb reboot` boots again
- [ ] Cold boot through the bootloader boots again

`scripts/verify-device.ps1` checks all of the above automatically.

## What is **not** in this repo

- The 3.2 GB GSI image (download it from the URL in
  `resources/gsi-download.md`).
- The stock LAVA firmware (keep your own copy; it is the only rollback).
- TWRP or root.
- Any launcher/icon pack/app set. The tested unit keeps the stock crDroid UI.

## Known limits (read before daily use)

This is a **GSI on an unsupported device**. Expect:

- Banking/UPI apps and some DRM/streaming apps to fail Play Integrity checks.
- No OTA updates; every update is a manual re-flash and must be re-hardened.
- No root.
- Possible camera/DRM quirks from the stock Android 15 vendor.

Details: `docs/07-known-limits.md`.

## Safety

- Unlocking the bootloader and flashing voids the warranty.
- `fastboot -w`, `fastboot erase metadata`, and a factory reset erase data by
  design.
- Never relock the bootloader while a modified system image is installed.
- If the tablet does not boot, re-flash the original GSI (or stock firmware)
  and start again; do not keep rebooting a half-flashed device.

## License

MIT — see `LICENSE`. The GSI itself is the work of the
`Doze-off/crdroid_gsi_treble` project and its upstreams; this repo only
documents and scripts the device-specific hardening.
