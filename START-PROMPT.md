# Start prompt

Give your AI agent the repository link, then paste the prompt below. It is
written so the agent can install, verify, and audit the tablet in one run
without asking for intermediate confirmations.

**Repository:** <https://github.com/piyush-kumar499/LAVA-LT4901.git>

> The same prompt is inlined in [`README.md`](README.md#quick-start-ai--one-prompt)
> so it can be copied straight from the GitHub page. `START-PROMPT.md` is the
> canonical copy; keep the two in sync.

## Recommended prompt (copy everything in this block)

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

## One-line version

```text
Clone https://github.com/piyush-kumar499/LAVA-LT4901.git and install the hardened crDroid 12.12 GSI on my LAVA LT4901 end-to-end. Read README.md, AGENT.md, and docs/01-11. I authorize the download, build, data wipe, fastbootd flash of system_<slot> only, and the three boot verifications. Then run the docs/09 audit, the docs/10 physical checklist, and the docs/11 clock step (install Google Clock, disable the stock clock), fix any fixable defect, and report. Stop only on a failed safety gate. Do not install extra apps, launchers, or widget hosts.
```

## Notes for the human

- **Back up everything.** The procedure wipes `/data` (photos, chats, app data).
- The bootloader must be unlocked first; an agent cannot bypass that.
- If the tablet asks to allow USB debugging or confirm an unlock, tap **Allow**
  / **Unlock** and let the agent continue.
- The first boot takes 2-3 minutes. Do not unplug the tablet during it.
- The install is complete only after the first-boot, normal-reboot, and
  cold-boot checks pass.
- Banking/UPI and some DRM apps may not work on a GSI. That is a documented
  limit (`docs/07-known-limits.md`), not something the agent can patch.
- Physical checks (camera, mic, charging, hotspot, MTP/OTG, SIM, cast) need
  your hands; the agent will ask you to run `docs/10-physical-test-checklist.md`.
