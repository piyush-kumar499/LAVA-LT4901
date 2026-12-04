# LAVA LT4901 — crDroid 12.12 GSI install & hardening kit

A reproducible, AI-readable procedure to install **crDroid 12.12 (Android 16
QPR2, arm64-ab, GAPPS)** on a **LAVA LT4901**, permanently remove the
government/MDM ("Halo") zero-touch provisioning, and fix the second-boot
**"Can't load Android system. Your data may be corrupt."** loop.

> **AI agents: read [`AGENT.md`](AGENT.md) before touching the tablet.**
> It contains the hard safety rules, gates and stop conditions. Do not
> improvise or skip verification.
>
> **Installing from a pasted prompt?** The copy-paste prompt (with the repo
> URL) is in [`START-PROMPT.md`](START-PROMPT.md) and inlined in
> [Quick start (AI)](#quick-start-ai--one-prompt) below.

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
| Clock | Google Clock 9.3 installed; stock DeskClock disabled (`docs/11`) |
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
| `docs/11-post-setup-clock-and-cleanup.md` | Google Clock replacement, rejected widget apps, safe cache/temp cleanup |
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

Copy the repository URL and the block below into your AI agent. It authorizes
the download, build, data wipe, fastbootd flash, three boot verifications, and
the feature audit in one run, while keeping the safety gates in `AGENT.md`.
The canonical copy is [`START-PROMPT.md`](START-PROMPT.md); keep them in sync.

**Repository:** <https://github.com/piyush-kumar499/LAVA-LT4901.git>

```text
You are installing a hardened crDroid 12.12 GSI on a LAVA LT4901 (MT8786 /
mt6768) from this repository:

https://github.com/piyush-kumar499/LAVA-LT4901.git

Work end-to-end in one run. Clone the repo, work from its root, and follow the
files exactly. Do not improvise.

AUTHORIZATION
I authorize: downloading the exact GSI in resources/gsi-download.md, building
the hardened image, wiping all user data, flashing ONLY system_<current-slot>
in fastbootd, and rebooting/cold-booting for verification. This is my explicit
consent to erase data.

READ FIRST
Read README.md, AGENT.md, docs/01 through docs/11, and resources/*. AGENT.md is
the contract; its safety gates override this prompt if they conflict.

DEVICE
Detect the connected LT4901 automatically. Confirm ro.product.device=LT4901 and
ro.hardware=mt8786 before touching anything. Determine the current slot with
`fastboot getvar current-slot` and use system_<slot>. Never hardcode a serial
or slot. If more than one device is connected, pass -Serial <serial> (or set
ANDROID_SERIAL) and target the LT4901.

PREREQUISITES
Run scripts/check-prereqs.ps1. If WSL Alpine is missing e2fsprogs-extra or xz,
install them with apk and continue. Need about 10 GB free. The bootloader must
already be unlocked; if it is not, stop and tell me to unlock it.

BUILD (apply every fix in this repo)
1. scripts/download-gsi.ps1 - download the exact GSI and verify its SHA-256
   against resources/gsi-download.md. Stop on any mismatch.
2. scripts/build-hardened-image.ps1 - build the hardened image. It must:
   - remove ManagedProvisioning and its RRO overlay;
   - add the zero-touch/MDM hosts blocks;
   - install resources/00-fix-metadata.sh (real f2fs metadata, not tmpfs);
   - install the audio policy and disable-sysbta.rc fixes.
3. Validate the built image with debugfs before flashing. Stop if any patch is
   missing.

FLASH
Run scripts/flash-hardened.ps1 -Image <OUT> -Wipe -Yes. Flash only
system_<slot> in fastbootd. NEVER flash boot, vendor_boot, init_boot, vbmeta,
vbmeta_system, preloader, or vendor. NEVER relock the bootloader. If the
partition is too small, resize it in fastbootd and retry once.

VERIFY
Wait up to 6 minutes for sys.boot_completed=1. Run
scripts/verify-device.ps1 and require PASS. Then do a normal reboot and verify
again, then a cold boot through the bootloader and verify again. All three must
pass. Stop if /metadata is tmpfs, MDM/device-owner is present, a reboot lands
in recovery, or the verifier fails.

FEATURE AUDIT AND FIXES
After the three boot tests pass:
- Run the read-only audit described in docs/09-feature-test-report.md (adb
  diagnostics; do not leave settings changed).
- For physical-only items in docs/10-physical-test-checklist.md, ask me to
  perform them and wait for my results. Do not guess.
- Fix every defect that is fixable in this repo's scripts/docs. Do NOT try to
  fix GSI/vendor/hardware limits listed in docs/07 and docs/09 section 21, and
  never flash vendor/system_ext/preloader to work around one.
- Leave the tablet at the setup wizard. Choose "Don't copy" if asked about a
  backup.

POST-SETUP CLOCK (docs/11 - apply automatically, no flash)
- Install Google Clock (com.google.android.deskclock, free, Play Store).
- Disable the stock clock: pm disable-user --user 0 com.android.deskclock
  (never uninstall it; check dumpsys alarm for pending alarms first and ask me
  if there are any).
- Verify only Google Clock is enabled and its 5 widgets are listed.
- Do NOT install widget-host apps (KWGT/KLWP and packs, n0widgets, Nothing
  widgets): tried and removed, and Play blocks the Nothing/Something OS apps on
  this device.

STOP ONLY IF
- the model is not LT4901, or the bootloader is locked;
- a hash/verification gate fails;
- a command fails twice;
- flashing would require a forbidden partition.
Otherwise do not stop for intermediate confirmations.

DO NOT
- install extra apps, launchers, icon packs, widget hosts, or root;
- relock the bootloader;
- accept an OTA;
- claim more than you verified.

REPORT
Use the template in AGENT.md section 12, and add the feature-audit summary:
PASS/WARN/FAIL per area, remaining physical tests, and any fix you applied.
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
- Possible camera/DRM quirks from the stock Android 15 vendor. The rear
  camera is fixed-focus, and its flash only fires in **Open Camera** — the
  CameraX-based Aperture cannot drive the vendor LED.
- The launcher runs with *Background blur depth* set to 0 and system window
  blurs disabled, with 0.5× animation scales — the blur/transition cost was
  the main source of UI jank on this GPU (app drawer 33 % → 14.5 %).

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
