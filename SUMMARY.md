# Tablet mod — historical change log

> **Historical log, not instructions.** Sections 1–8 describe earlier UI
> experiments (launchers, calendar, icon packs) that were **later reverted**.
> The final decision is the stock crDroid UI with no extra launcher or apps.
> For installation, follow `README.md`, `AGENT.md`, and `docs/01`-`docs/11`.
> Sections 9–11 are the relevant MDM-removal and boot-loop-fix history.

Device: MediaTek tablet, `TrebleDroid vanilla` ROM, Android 15 (SDK 35), arm64-v8a,
800x1340 @ 240 dpi, serial `<redacted>`.
Connection: adb over USB.

Goal: "newly bought tablet" feel — one premium launcher, no Fossify apps, real app
icons (no icon pack), everything Google untouched.

---

## 1. Launcher

| Item | State |
|---|---|
| Default HOME | `app.lawnchair.play` (Lawnchair 15 / Play build) |
| `com.ts.wonderlauncher.milauncher` (MIOS 27 iOS-clone) | **uninstalled** — was ad-monetised |
| `com.oslauncher.focus.widgets.themes` (FocusOS) | **uninstalled** |
| `com.android.launcher3` (AOSP) | kept as hidden system fallback, not a home screen, not in the app drawer |

Lawnchair config: 5x5 workspace, 5-icon dock, dark theme, **no icon pack**
(`pref_iconPackPackage` empty, `themed_icons=false`) so every app shows its own icon.

## 2. Home screen

The layout is user-customized across two pages after the rebuild:

- **Page 1** — At a Glance (date + weather), Google Clock analog widget, Google
  folder (Play Store, Photos, Drive, Maps, Keep, Gmail), Spotify, WhatsApp,
  Google search bar.
- **Page 2** — Breezy weather widget, Weather, **Calendar (Google Calendar)**,
  Contacts, Material Files, Clock, YouTube, Instagram.

Dock: Phone, Messages, Chrome, Camera, Settings.

App-drawer entries are hidden for exactly two items — the duplicate system
**Files** (DocumentsUI, still used as the system file picker) and **Lawnchair**
itself — so the drawer contains only real, distinct apps.

## 3. Removed

**Fossify (all 9)** — `clock, calendar, phone, messages, gallery, math,
musicplayer, camera` (notes removed earlier).

**Other** — `helium314.keyboard` (HeliBoard), `com.donnnno.arcticons`,
`com.donnnno.arcticons.you`, `com.elder.icon_pack_oneui7` (One UI icon pack),
`com.chrome.beta`, `com.aurora.store` (temporary), Google Contacts' duplicate stacks.

**Stock AOSP duplicates (user 0)** — `com.android.deskclock, .calendar, .contacts,
.messaging, .camera2, .gallery3d, .music, .dialer, .quicksearchbox,
.dreams.phototable, org.chromium.webview_shell, com.android.virtualization.terminal`.
Restorable at any time (see §7).

**Removed from the system image (survives reboot)** —
`/system/product/app/GoogleCalendarSyncAdapter` (signature conflict blocking Google
Calendar; the app bundles its own adapters — see §4).

## 4. Installed / in use

| Role | App | Source |
|---|---|---|
| Clock | Google Clock `com.google.android.deskclock` | Play |
| Messages | Google Messages `com.google.android.apps.messaging` | Play |
| Phone | Google Dialer `com.google.android.dialer` | stock (kept) |
| Contacts | Google Contacts `com.google.android.contacts` | Play |
| Calculator | Google Calculator `com.google.android.calculator` | Play |
| Notes | Google Keep `com.google.android.keep` | Play |
| Calendar | **Google Calendar** `com.google.android.calendar` 2026.44.0 | Play (split APK) |
| Music | **Auxio** `org.oxycblt.auxio` 4.1.5 | F-Droid |
| Camera | **Open Camera** `net.sourceforge.opencamera` 1.56.2 | F-Droid |
| Files | Material Files `me.zhanghai.android.files` | kept |
| Weather | Breezy Weather `org.breezyweather` | kept |
| Notes (markdown) | Quillpad `io.github.quillpad` 1.5.16 | kept / reinstalled |
| Photos / Drive / Gmail / Maps / YouTube / Play Store | Google originals | untouched |

### Google Calendar (replaces Etar)

The stock ROM ships `/system/product/app/GoogleCalendarSyncAdapter` inside shared UID
`com.google.android.calendar.uid.shared` (`versionName 2024.14.0`), signed with the
AOSP Google key. The Play-signed Calendar APK uses a different certificate, so any
install failed with `INSTALL_FAILED_SHARED_USER_INCOMPATIBLE` — the same reason the
Play Store showed "Can't install Google Calendar".

That sync adapter is redundant: the Calendar APK bundles its own adapters
(`CalendarSyncAdapterService`, `...v2a...PlatformSyncShell$SyncAdapterService`, both
declared with `android.content.SyncAdapter` metadata — see `tools/cal-manifest.txt`).
It was removed permanently with this procedure:

1. `adb root`, then create a writable dm-linear mapping over the `system_b` extents
   in super (`mmcblk0p47`):
   `dmctl create sys_rw linear 0 1734128 259:39 3962880 linear 1734128 72 259:39 2736 linear 1734200 4000200 259:39 8400272`
2. The ext4 superblock has `shared_blocks` + `ro_compat` bit `0x4000`, which blocks
   rw mounts. Clear it in the superblock copy of the mapping:
   `echo 7b000000 | xxd -r -p | dd of=/dev/block/mapper/sys_rw bs=1 seek=1124 conv=notrunc`
3. `mount -t ext4 -o rw /dev/block/mapper/sys_rw /mnt/sysedit`, then delete the real
   path (note `/mnt/sysedit/product` is a symlink to `/system/product`):
   `rm -rf /mnt/sysedit/system/product/app/GoogleCalendarSyncAdapter`
4. `sync`, `umount`, restore the `0x4000` bit, `dmctl delete sys_rw`, reboot.

After reboot `pm path com.google.android.syncadapters.calendar` is empty and Calendar
installs normally. Installed 2026.44.0 from Play splits
(`apk/cal/base.apk` + `config.arm64_v8a` + `config.en` + `config.hdpi`, `install-multiple`).
Verified account sync: `dumpsys content` shows `com.android.calendar` USER sync
`SUCCESS` for `<redacted>` plus a daily periodic job owned by
`com.google.android.calendar`.

Etar (`ws.xsoh.etar`) was uninstalled and its home tile replaced by the Google
Calendar intent (`com.android.calendar.AllInOneActivity`).

## 5. Default handlers

| Role | App |
|---|---|
| HOME | app.lawnchair.play |
| DIALER | com.google.android.dialer |
| SMS | com.google.android.apps.messaging |
| BROWSER | com.android.chrome |

## 6. Look & feel

- **Wallpaper**: generated 1600x2680 dark-teal aurora (`wallpaper-premium.png`),
  downscaled to 800x1340 and written at system level to
  `/data/system/users/0/wallpaper` and `wallpaper_lock`; `wallpaper_info.xml`
  regenerated on SystemUI restart. Old wallpaper backed up at
  `/data/local/tmp/wallpaper.bak` (+ `wallpaper_info.bak`).
- **App drawer**: wallpaper shows through at 40% background opacity
  (`pref_drawerOpacity=0.4`), separated search-bar background disabled, 6 columns,
  label text stays readable over the aurora.
- Dark theme (`cmd uimode night yes`).
- `stay_on_while_plugged_in=3` while docked to USB.
- Home screen is a 5x5 grid across two pages (user-customized after the rebuild),
  no duplicated apps, no monochrome icon pack.

Verified with a full reboot (Dec 2, 08:00): the Google Calendar install, removed
sync adapter, 5x5 layout, dock, drawer opacity and wallpaper (`md5 17e4bceb…`)
all persisted.

## 7. Restore

```powershell
# all removed stock apps back
powershell -ExecutionPolicy Bypass -File .\restore-stock-apps.ps1

# one app back
adb shell cmd package install-existing com.android.deskclock

# Open Camera (needed for the rear flash) - local APK, no Play account
adb install -r .\apk\net.sourceforge.opencamera.apk

# optional: bring back the stock Aperture camera (no flash on this unit)
adb shell pm enable --user 0 org.lineageos.aperture
```

Google Calendar: `adb shell cmd package install-existing com.google.android.calendar`
if it ever gets disabled; update from Play Store. The removed system sync adapter
must **not** be restored — if `com.google.android.syncadapters.calendar` comes back
(e.g. via a factory reset or system update) the Play-signed Calendar will start
failing with `INSTALL_FAILED_SHARED_USER_INCOMPATIBLE` again.

## 8. Notes / gotchas found on this ROM

- `su -c` is `phh-su`: it rejects unquoted `-r`, so quote the whole command.
- `cmd wallpaper` on this build only supports dim amount — no "set" subcommand.
- The AOSP wallpaper picker (`com.android.wallpaper`) ships **no** bundled
  wallpapers and its activity gets killed by the app-freezer, so wallpapers are
  written directly to `/data/system/users/0/`.
- The lock screen is a secure surface: `screencap` returns a black frame while it
  is up, and the keyguard must be dismissed with BACK + swipe (or the PIN) after a
  SystemUI restart.
- Camera flash: only **Open Camera** fires the rear LED for a still. Aperture
  (the GSI default) cannot — the vendor HAL exposes no
  `ON_AUTO_FLASH`/`ON_ALWAYS_FLASH` AE modes, while Open Camera sets
  `FLASH_MODE` explicitly and the stock vendor HAL honours it. Use flash
  **On** or **Torch** in Open Camera. Open Camera 1.56.2 was restored on
  2026-12-04 and is now the only camera handler (Aperture disabled for user 0;
  re-enable with `adb shell pm enable --user 0 org.lineageos.aperture`).
- UI smoothness: launcher *Background blur depth* 0, `disable_window_blurs=1`,
  and animation scales 0.5. App-drawer jank dropped 33 % → 14.5 % and the
  shade 46 % → 33 %; Settings scrolling is smooth. The HWUI renderer stays
  stock. Reversible in Developer options (blurs/animations) and Launcher
  settings (blur depth).
- MediaStore was empty until the first reboot after boot; use
  `content query --uri content://media/external/images/media` to get content URIs
  for wallpaper/crop intents.

## 9. OS switch + permanent removal of MDM / zero-touch (2026-12-02)

- Installed **crDroid 12.12 GSI, Android 16 QPR2, arm64-A/B, GAPPS**
  (`crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz`, sha256
  `a47b6e83...`). `system_b` was resized to `3,230,326,784` bytes before flashing.
- The government/MDM enrollment returned after every wipe because the GSI's
  **`ManagedProvisioning`** app (`/system/priv-app/ManagedProvisioning`) is the only
  component granted `MANAGE_PROFILE_AND_DEVICE_OWNERS`; zero-touch uses it to make
  the DPC device owner silently. It lives in the system image, not `/data`, so a
  data wipe never removed it.
- Permanent fix (survives factory reset): edited the system image with `debugfs`
  (WSL Alpine + `e2fsprogs-extra`) and deleted
  `/system/priv-app/ManagedProvisioning/ManagedProvisioning.apk` plus its RRO overlay
  `/system/product/overlay/ManagedProvisioning__crdroid_gsi__auto_generated_rro_product.apk`.
  Also added zero-touch blocks to `/system/etc/hosts` (edited in place, SELinux label
  kept): `zero-touch.googleapis.com`, `deviceprovisioning.googleapis.com`,
  `androidmanagement.googleapis.com`.
- Repacked image: ext4 ends at `3,179,266,048`; the stale AVB hash-tree/footer
  (last `51,060,736` bytes) was zeroed and the file padded to the partition size.
  `e2fsck -fy` clean.
- Flashed `tablet-mod\os\crDroid-clean.img` to `system_b`, then `fastboot -w`.
  Verified after boot: `pm path com.android.managedprovisioning` empty,
  `dpm list-owners` empty, `Device Owner Type: -1`, no Halo/MDM packages.
  The normal Google setup wizard still runs.
- **Do not re-add `ManagedProvisioning`.** If a new GSI is ever flashed, repeat
  the image edit; otherwise zero-touch/MDM can return after a wipe.
- Tooling: `tools\edit-image.sh`, `tools\edit-hosts.py`, `tools\set-hosts-size.sh`,
  `tools\fix-image.sh`. Original image kept at
  `os\crDroid-12.12-GAPPS-arm64-ab.img`; hardened image at `os\crDroid-clean.img`.

## 10. Boot-loop fix: real `/metadata` partition (2026-12-02)

- Symptom: first boot after `fastboot -w` worked, the next reboot always fell into
  recovery with "Can't load Android system. Your data may be corrupt."
- Root cause: `fastboot -w` **erases** the `metadata` partition but does not format
  it (raw). First-stage init therefore cannot mount `/metadata`. The GSI's
  `/system/etc/00-fix-metadata.sh` then mounts a **tmpfs** over `/metadata`, so the
  metadata-encryption key (stored under `/metadata/vold/metadata_encryption`) lives
  only in RAM. On the next boot the key is gone, `/data` cannot be decrypted, and
  Android falls into recovery. The TEE/keymaster "boot state" lines were a red herring.
- Fix: rewrote `/system/etc/00-fix-metadata.sh` (inode 601, block 102725) to
  - exit immediately if `/metadata` is already mounted (normal case),
  - otherwise mount `/dev/block/by-name/metadata` (f2fs) with the fstab options,
  - if the mount fails (raw partition after `fastboot -w`), run
    `/system/bin/make_f2fs -f` once and mount again,
  - fall back to tmpfs only as a last resort.
  `phhsu_daemon` is `typepermissive`, so the format/mount calls are allowed. The
  script runs at `on early-init`, before vold (`on early-fs`), so the key store is
  ready when vold sets up metadata encryption.
- Verification: flashed `crDroid-clean.img` to `system_b`, ran `fastboot -w` (leaving
  metadata raw), then: first boot formatted and mounted `/dev/block/mmcblk0p12` on
  `/metadata`; a normal `adb reboot` succeeded; a cold boot via the bootloader also
  succeeded. `ro.boot.verifiedbootstate=green`, `ro.boot.veritymode=enforcing`,
  `/data` mounted from `dm-60`. No corruption/fsck errors.
- Manual workaround if ever needed: in fastbootd run
  `fastboot format:f2fs metadata`, then reboot.
- Tooling: `tools\00-fix-metadata.sh` (new script),
  `tools\write-metadata-script.sh` (writes it into the image at block 102725 and
  updates the inode size), then `tools\fix-image.sh` (`e2fsck -fy`).

## 11. Final configuration decision (2026-12-02)

- Per the user's choice, the tablet keeps the **stock crDroid UI and default
  launcher**. No Lawnchair, no custom icon pack, no extra app set, no custom
  wallpaper were installed. The Google setup wizard is left for the user to
  finish (Wi-Fi / optional Google account; choose "Don't copy" if prompted).
- The device is otherwise final: hardened GSI with `ManagedProvisioning` removed
  and zero-touch hosts blocked, and the `/metadata` boot fix in place.

## 12. Clock replacement, widget cleanup, storage cleanup (2026-12-04)

- **Clock.** The stock AOSP clock (`com.android.deskclock`, `/system/product/app/DeskClock`)
  has only 2 widgets. Installed **Google Clock 9.3** (`com.google.android.deskclock`,
  free, Play Store), which has 5: Analog, Digital, Digital (stacked), World clock,
  Stopwatch. The stock clock was **disabled, not uninstalled**:
  `pm disable-user --user 0 com.android.deskclock`. No alarms were pending.
  Its home-screen widget is removed by the disable; the Google Clock widget is
  added from the launcher picker. Full procedure and rollback: `docs/11`.
- **Widget apps: rejected.** Installed while testing, then removed at the user's
  request: `org.kustom.widget` (KWGT), `com.n0white.n0widgets`, One4KWGT Ultimate,
  Feast KWGT. The official Nothing apps (`com.nothing.hearthstone`,
  `com.nothing.weather`, `com.nothing.communitywidgets`) and Something OS Widgets
  (`com.dci.dev.somethingwidgets`) are **blocked by Play's device targeting**
  ("Your device isn't compatible with this version"); no reputable mirror carries
  the last one, so no sideload. Every "Nothing" KWGT pack is paid and many need
  KWGT Pro. Final decision: no widget hosts, stock Launcher3 stays.
- **Cleanup (safe).** Tablet: `pm trim-caches 900G` -> about 0.4 GB freed
  (15 GB -> 14 GB used) with `/data` unchanged. PC: agent scratch in
  `%TEMP%\opencode`, other `%TEMP%` entries, `~\.gradle\caches`, and Android
  Studio `caches`/`index`/`log` -> about **5.45 GB** freed (30.74 -> 36.19 GB on
  C:). Never deleted: `/data`, `/metadata`, personal media, platform-tools, the
  Gradle wrapper, Android Studio settings, or this repository.
- Verification: `pm list packages -e | findstr deskclock` shows only the Google
  package; the stock package is in `pm list packages -d`; Google Clock exposes
  5 widget providers; no KWGT/widget packages remain; system stays bootable
  (the change is not boot-critical).
