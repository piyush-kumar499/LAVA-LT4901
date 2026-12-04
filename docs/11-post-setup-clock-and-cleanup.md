# 11 - Post-setup clock replacement and safe cleanup

Status: **applied on the tested LT4901 (2026-12-04)**. This phase runs **after**
the install in `docs/01`-`docs/10` and does not touch the system image, the
bootloader, or `/data` layout. Everything here is reversible with `adb` only.

Read this before you "improve" the home screen. Two experiments were tried and
rejected on this unit; do not repeat them.

---

## 11.1 Clock: replace AOSP DeskClock with Google Clock

### Why

The stock app (`com.android.deskclock`, `/system/product/app/DeskClock`) ships
only **two** widgets: Analog and Digital. Google Clock
(`com.google.android.deskclock`) ships **five**:

| Widget | Provider |
|---|---|
| Analog | `AnalogAppWidgetProvider` |
| Digital | `DigitalAppWidgetProvider` |
| Digital (stacked) | `DigitalStackedAppWidgetProvider` |
| World clock (cities) | `DigitalCitiesAppWidgetProvider` |
| Stopwatch | `StopwatchAppWidgetProvider` |

Google Clock is free, has no ads, needs no root, and works on this GSI
(Android 16, arm64). It was installed from Play Store, version **9.3**.

### Apply

```powershell
$ADB = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"

# 0. Safety: no alarms should be pending in the stock clock
& $ADB shell "dumpsys alarm | findstr com.android.deskclock"
#    If alarms exist, ask the user first - disabling hides them.

# 1. Install Google Clock (Play Store, free). Either tap Install on the tablet
#    or open the listing:
& $ADB shell "am start -a android.intent.action.VIEW -d 'market://details?id=com.google.android.deskclock'"

# 2. Confirm it is installed
& $ADB shell "pm list packages com.google.android.deskclock"
& $ADB shell "dumpsys package com.google.android.deskclock | findstr versionName"

# 3. Disable (do NOT uninstall) the stock clock - it lives on /system
& $ADB shell "pm disable-user --user 0 com.android.deskclock"

# 4. Verify: only Google Clock is enabled, stock is in the disabled list
& $ADB shell "pm list packages -e | findstr deskclock"
& $ADB shell "pm list packages -d | findstr deskclock"
& $ADB shell "dumpsys appwidget | findstr com.google.android.deskclock/"
#    expected: at least 5 provider lines
```

### What the user sees

- The stock clock disappears from the app drawer and its home-screen widget is
  removed automatically.
- Add the new widget: long-press an empty home area -> **Widgets** -> **Clock**
  -> drag **Digital** or **Digital (stacked)** into place.
- Alarms are per-app. Disabling the stock clock does **not** delete its data; if
  the user had alarms there, they are hidden while it is disabled.

### Restore the stock clock

```powershell
& $ADB shell "pm enable com.android.deskclock"
& $ADB uninstall com.google.android.deskclock   # optional
```

This is safe across reboots: a disabled package stays disabled, and Google Clock
is a normal user app.

### Do not

- Do not uninstall `com.android.deskclock` with `pm uninstall --user 0`; it is a
  system app and disabling is the supported, reversible route.
- Do not flash, root, or patch SystemUI to "improve" the clock.

---

## 11.2 Widget apps: tried, rejected, removed

The user asked for "premium" home-screen widgets. Result on this unit:

| App | Package | Result |
|---|---|---|
| KWGT Kustom Widget Maker | `org.kustom.widget` | installed, then **removed** by user request |
| Nothing Widgets (official) | `com.nothing.hearthstone` | **blocked by Play**: "Your device isn't compatible with this version" |
| Something OS Widgets | `com.dci.dev.somethingwidgets` | **blocked by Play**, same message |
| n0widgets | `com.n0white.n0widgets` | installed, then **removed** |
| One4KWGT Ultimate | `cs14.pixelperfect.kwgtwidget.one4kwgtultimate` | installed, then **removed** |
| Feast KWGT | `feastkwgt.kustom.pack` | installed, then **removed** |

Why the "Nothing" route is closed:

- The official Nothing apps are device-targeted on Play; this GSI/tablet is not
  on the allow list, so Play refuses to install them.
- Every "Nothing" **KWGT pack** on Play is paid (about Rs 45-180), and many need
  **KWGT Pro** (about Rs 299) on top.
- No reputable mirror (APKMirror, APKPure, Aptoide) carries
  `com.dci.dev.somethingwidgets`, so there is no safe APK to sideload. Do not
  install APKs from random sites.

Final decision: **no widget-host apps**. The stock Launcher3 and built-in widgets
stay. Do not reinstall any package from the table above unless the user
explicitly asks, and do not add a second launcher.

Verify the device is clean:

```powershell
& $ADB shell "pm list packages | findstr /i \"kustom kwgt n0white feast one4kwgt\""
# expected: no output
```

---

## 11.3 Safe cleanup

Goal: reclaim cache/temp space **without** touching user data or anything the
system needs at boot.

### Device (tablet)

```powershell
# System-managed cache trim: apps rebuild their caches, nothing is lost
& $ADB shell "pm trim-caches 900G"

# Check the result
& $ADB shell "df -h /data"
```

- Measured on the tested unit: about **0.4 GB** reclaimed (15 GB -> 14 GB used).
- This clears **app caches only** (Play Store, Chrome, media apps, etc.). It does
  not touch `/data/data` databases, `/sdcard` files, or settings.

### PC (build host)

Only if the user asks for it. Safe targets, with measured sizes from this session:

| Target | Size |
|---|---|
| `%TEMP%\opencode\*` (agent scratch: APKs, dex dumps, screenshots) | ~1.7 GB |
| `%TEMP%` other entries (installed by any app, safe to delete) | ~1.5 GB |
| `%USERPROFILE%\.gradle\caches` | ~1.5 GB |
| Android Studio `caches`, `index`, `log`, `tmp` | ~0.7 GB |

Delete with PowerShell and ignore locked files:

```powershell
Remove-Item -LiteralPath "$env:TEMP\opencode" -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem $env:TEMP -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath "$env:USERPROFILE\.gradle\caches" -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath "$env:LOCALAPPDATA\Google\AndroidStudio*\caches" -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath "$env:LOCALAPPDATA\Google\AndroidStudio*\index" -Recurse -Force -ErrorAction SilentlyContinue
```

Total measured on this host: **~5.45 GB** reclaimed. The first Android Studio
launch after this re-indexes the SDK (slower once, harmless).

### Never delete

- `/data`, `/metadata`, `/system`, `/vendor`, or any partition.
- `/sdcard` user media (this unit holds a multi-GB personal media folder; leave
  it alone).
- `platform-tools`, the Android SDK platforms, the Gradle **wrapper**
  (`~/.gradle/wrapper`), Android Studio settings, or this repository.
- `/data/anr`, `/data/tombstones`: root-only anyway, and harmless (~30 MB).
- Do not run `fastboot -w`, `fastboot erase`, or `pm clear` on system packages
  for cleanup.

---

## 11.4 Verification checklist

- [ ] `pm list packages -e | findstr deskclock` shows **only** the Google package
- [ ] `pm list packages -d | findstr deskclock` shows `com.android.deskclock`
- [ ] `dumpsys appwidget | findstr com.google.android.deskclock/` lists at least 5 widgets
- [ ] `pm list packages | findstr /i "kustom kwgt n0white"` prints nothing
- [ ] `df -h /data` shows more free space than before, with the same `/data` mount
- [ ] `getprop sys.boot_completed` = `1`
- [ ] Normal reboot still boots to the launcher (the clock change is not boot-critical)

Rollback summary: enable the stock clock, uninstall Google Clock, then add the
stock Digital widget again if desired.
