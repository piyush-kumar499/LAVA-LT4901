# 09 — Feature test report (crDroid 12.12 GSI on LAVA LT4901)

**Test date:** 2026-12-04
**Device:** LAVA LT4901 (MT8786 / MT6768), 3.8 GB RAM, 800 × 1340, Android 16 / SDK 36
**Image:** crDroid 12.12 (`BP4A.251205.006`), `user` / `release-keys`
**Method:** read-only `adb` diagnostics (51-section collector), targeted
follow-up probes, and the existing `scripts/verify-device.ps1`. No flashing,
wiping, or settings changes were left behind. Physical-only tests are listed
in `docs/10-physical-test-checklist.md`.

Legend:

| Tag | Meaning |
|---|---|
| **PASS** | Verified working by automated evidence |
| **WARN** | Works, but noisy, slow, or has a cosmetic/config gap |
| **FAIL** | Broken and fixable in this project |
| **LIMIT** | Hardware or GSI/vendor limitation — not a defect |
| **INFO** | Observation, no action |

> **Bottom line:** the install is healthy. The automated pass found **no
> system-level FAIL**. All candidates that looked like bugs resolved to either
> a wrong service name, a self-inflicted `adb shell` SELinux denial, or an
> inherent GSI/vendor limit. The only real defect found was in **our own**
> verifier (it tried to read a root-only `build.prop`), which is fixed.
>
> Physical testing on 2026-12-04 added four reports: rear focus, still-capture
> flash, charging/ETA, and UI smoothness. Rear focus and charging are
> vendor/hardware limits; the flash is fixed by using **Open Camera**, and the
> UI jank by disabling window blurs and halving the animation scales. See §22.

---

## 1. Summary

| Area | Result | Notes |
|---|---|---|
| Boot / system integrity | PASS | boots clean; SELinux Enforcing; verified boot green |
| Encryption / `/data` / `/metadata` | PASS | FBE active; both f2fs; 42 GB free |
| Display (panel, rotation, brightness) | PASS | 800×1340 @60 Hz; rotation works; Night Light works |
| Touch / input | PASS | himax 10-slot multitouch; all touch features declared |
| Audio (speaker / headphone / BT) | PASS | 48 kHz / 32-bit; A2DP + headphone routes present |
| Bluetooth | PASS | A2DP, AVRCP, HFP, HID, PAN, PBAP, MAP, OPP, SAP, BLE |
| Wi-Fi | PASS | 5 GHz ch149, −46 dBm, 390 Mbps, WPA3; IPv4 + IPv6 |
| Wi-Fi Direct / hotspot | PASS (HW) | p2p0/p2p1; `WIFI_FEATURE_MOBILE_HOTSPOT`; UI test pending |
| Location / GPS | PASS (partial) | network+fused fix works; GNSS ready; outdoor fix pending |
| Camera | PASS / LIMIT | 2 devices; rear is fixed-focus; still-capture flash works in Open Camera, inert in Aperture |
| Face unlock (Sense) | PASS (HW) | `co.aospa.sense`, face sensor registered; enroll test pending |
| Fingerprint | LIMIT | no fingerprint hardware |
| Telephony / SIM | LIMIT (untested) | no SIM inserted; IWLAN registration only |
| USB (adb) | PASS | adb works; USB manager healthy |
| USB MTP / OTG | PENDING | needs physical selection test |
| Storage / SD | PASS / LIMIT | 48 GB `/data`; no external SD inserted |
| Power / battery | PASS / WARN | charges; vendor HAL reports 0 A max; ETA glitches near full |
| Thermal | PASS | AIDL 3 HAL ready, status 0, no throttling |
| DRM (Widevine) | PASS / LIMIT | `drm.drmManager` + widevine/clearkey factories; L1 keybox not provisioned |
| Performance / memory | WARN (mitigated) | blurs off + 0.5× animations: app-drawer jank 33 % → 14.5 %, shade 46 % → 33 % |
| Cast / print | PASS (print) / LIMIT (Miracast) | BuiltInPrintService present; no `wifi_display` |
| Sensors | LIMIT | accelerometer only |
| Crash / ANR / watchdog | PASS | 0 this boot; old watchdogs from a previous boot |

---

## 2. Boot and system integrity — PASS

Evidence:

- `sys.boot_completed=1`; `ro.build.type=user`; `ro.build.tags=release-keys`.
- `getenforce` → `Enforcing`.
- `ro.boot.verifiedbootstate=green`; `ro.boot.veritymode=enforcing`;
  `ro.boot.flash.locked=1`.
- `ro.crypto.state=encrypted`; `ro.crypto.type=file`.
- `/metadata` = `/dev/block/mmcblk0p12` on f2fs; `/data` = `/dev/block/dm-60`
  on f2fs.
- `scripts/verify-device.ps1` → **RESULT: PASS (0 warnings)**.
- This boot: `am_crash=0`, `am_anr=0`, `watchdog=0`. SELinux is Enforcing.
  The `avc: denied` lines in the buffer are boot-time `init`/`vendor_init`
  probes and `u:r:shell:s0` denials caused by the `adb shell` diagnostics
  themselves — there is no app or system-service denial loop.

### 2.1 One-shot `init` abort at boot — WARN (benign)

`/data/tombstones/tombstone_15` records `/system/bin/init second_stage`
(pid 1660, **not** pid 1) aborting with SIGABRT in
`Service::RunService`. The AOSP source shows the fatal is:

```
Service::RunService(): if (*byte != kCgroupsActivated)
    LOG(FATAL) << "Service '" << name_ << "' failed to start due to a fatal error";
```

This is a forked child created by an `exec` builtin in a boot action whose
cgroup activation did not complete. The parent init (pid 1) continues, all
`init.svc.*` services are `running`/`stopped` normally, and the system boots
to completion. **No user-visible impact.** It comes from the GSI/vendor rc
mismatch and is not worth patching the system image for.

## 3. Display — PASS

- 800 × 1340, density 240, 60 Hz only (`supportedRefreshRates [60.0]`).
- `wm size` 800×1340; `wm density` 240.
- Rotation: with the foreground app allowing it, `wm user-rotation lock 1`
  plus `wm fixed-to-user-rotation enabled` produces `cur=1340x800` and
  restores to `cur=800x1340`. The earlier "rotation did nothing" was
  Instagram locking portrait in the foreground — correct behavior.
- Brightness: `screen_brightness` changes take effect
  (`mBrightnessState` changed), then restored to 46 / auto.
- Night Light: `dumpsys color_display` shows `Activated: true` when set and
  `false` when cleared; color temp 2650 K.
- Screenshot (`screencap`) and 5 s screen recording (`screenrecord`) both
  produced valid files.
- HDR: none (`mSupportedHdrTypes=[]`, `has_HDR_display=false`). LIMIT.

## 4. Touch and input — PASS

- `himax-touchscreen` (Device 4), sources `KEYBOARD | TOUCHSCREEN`,
  X 0–799, Y 0–1339, pressure and size axes.
- 10-slot multitouch (`ABS_MT_SLOT`, tracking IDs) as seen in the input dump.
- Feature XMLs present: `android.hardware.touchscreen`,
  `.multitouch`, `.multitouch.distinct`, `.multitouch.jazzhand`, plus
  `faketouch`. All real touch features are declared.
- Volume keys, power key, and headset hook are present in the input map.

## 5. Audio — PASS

- Speaker output thread: 48 000 Hz, `AUDIO_FORMAT_PCM_32_BIT`,
  `AUDIO_DEVICE_OUT_SPEAKER`.
- Volume streams exist for `speaker`, `headphone`, `bt_a2dp` — so the 3.5 mm
  jack route is wired.
- Audio policy loads
  `/system/etc/audio_policy_configuration_a2dp_offload_disabled.xml` and
  exposes the BT A2DP ports (verified by the verifier).
- BT audio provider factory is the vendor `/default`, not PHH `/sysbta`
  (the earlier A2DP bug stays fixed).
- `HAL does not support Bluetooth latency modes` is informational; A2DP works.

## 6. Bluetooth — PASS

- Adapter `State: ON`; connected to a real A2DP device (realme Buds T110).
- Profiles registered: GATT, A2DP, AVRCP Target, Battery, Headset (HFP),
  Hearing Aid, HID Device, HID Host, MAP, OPP, PAN, PBAP, SAP.
- A2DP AAC playback verified in the earlier cold-boot test.

## 7. Wi-Fi and network — PASS

- Connected to a 5 GHz AP: channel 149, 5745 MHz, RSSI −46 dBm,
  link 390 Mbps, score 95, WPA3.
- `wlan0` has IPv4 `10.194.223.110/24` and a global IPv6 address.
- HAL features include WPA3-SAE, OWE, DPP, Passpoint, TDLS, Wi-Fi Aware,
  AP+STA concurrency, and Wi-Fi Display R2 (`WIFI_FEATURE_WFD_R2`).
- `p2p0` / `p2p1` exist for Wi-Fi Direct.

## 8. Location / GPS — PASS (partial)

- `network` and `fused` providers give a fix at 26.9414, 80.9266
  (hAcc 16–30 m) — network location works.
- `gps` provider is enabled; GNSS capabilities list GPS, GLONASS, Galileo,
  BeiDou, NavIC, dual-frequency signals, measurements, and navigation
  messages.
- `gps last location=null` only because the test was indoors with no GNSS
  request active. **Outdoor fix is a physical test** (see docs/10).

## 9. Camera and face unlock — PASS / LIMIT

- `Number of camera devices: 2`.
  - Device 0: back, `GC08A8_MIPI_RAW`, `hasFlashUnit:1`, orientation 90.
  - Device 1: front.
- Camera handler: `net.sourceforge.opencamera/.MainActivity` (Open Camera).
  Aperture is installed but disabled for user 0 — it cannot fire this unit's
  flash (§9.3); re-enable with `pm enable --user 0 org.lineageos.aperture`.
- `co.aospa.sense` (AOSPA Sense, `versionName 16`) repeatedly opens device 1
  (front camera) — that is the face-unlock service, and it is alive.
- `ro.face.sense_service=true`; `android.hardware.biometrics.face` declared;
  `dumpsys biometric` shows one sensor, `modality 8` (FACE), strength 255.
- So face unlock is **camera-based Sense**, not a secure face HAL. That is
  expected for this GSI and is not a bug. Enrollment is a physical test.

### 9.1 Camera extension library missing — WARN (cosmetic)

Every camera session logs:

```
E/cameraserver: CameraServiceExtFactory: dlopen failed:
  library "system_ext/lib64/libcsextimpl.so" not found
```

This is the optional **camera extensions** library (HDR / night / bokeh
extensions used by CameraX). The camera itself works. The GSI does not ship
the vendor's `libcsextimpl.so`, and we must not flash `vendor`/`system_ext`.
**LIMIT**, no fix without the vendor library.

### 9.2 Rear camera is fixed-focus — LIMIT

The rear module (`GC08A8_MIPI_RAW`) advertises `afAvailableModes =
[OFF, AUTO, MACRO, CONTINUOUS_VIDEO, CONTINUOUS_PICTURE]`, but its
`LENS_INFO_MINIMUM_FOCUS_DISTANCE` and `LENS_INFO_HYPERFOCAL_DISTANCE` are
both **0.0**, which Camera2 defines as a fixed-focus lens. The front module
(`GC05A2F_MIPI_RAW`, focal 2.33 mm) reports `afAvailableModes=[OFF]` and is
fixed-focus as designed.

Consequence: tap-to-focus runs but nothing moves; close-up/macro shots are
soft. This is a vendor camera-HAL / module limit, not a GSI defect — the
characteristics come from `/vendor`, which we do not modify.

### 9.3 Flash — PASS with Open Camera, inert in Aperture (app choice)

The LED itself is healthy. Toggling the Quick Settings **Flashlight** tile
was verified live:

```
CameraService: Torch for camera id 0 turned on for client PID 2387
StrobeDrvFlashlight: setOnOff(): on time(...)
FL_MAIN: FLASH_IOC_SET_ONOFF: channel = 0; state = 1
FlashlightController: dispatchModeChanged(true)
```

**Still-capture flash now works** with **Open Camera**
(`net.sourceforge.opencamera` 1.56.2 — the camera app this project already
documents; it was restored on 2026-12-04). With a rear-camera session open and
flash set to **On**, pressing the shutter produced a real single flash burst,
logged by the stock vendor HAL:

```
I FlashHal: [CAT][flash] setOnOff(): type:1 enable:1 scenario:4
I FlashHal: setFlashOn(): duty(1), timeout(0), lt duty(-1), lt timeout(0).
I StrobeDrvFlashlight: setOnOff(): enable(1).
I FlashMgrM: [CAT][Event] FlashMode:2          <- flash ON for the capture
...
I FlashHal: setFlashOff().
I StrobeDrvFlashlight: setOnOff(): enable(0).  <- off 273 ms later
```

The still (`IMG_20261204_115736.jpg`) was saved during that window. **Torch**
mode works too (`FlashMode:4` + `FlashHal: setTorchLevel(): level(1)`). Both
sets of lines come from `camerahalserver` — the stock vendor camera HAL — while
Open Camera held camera 0. The owner confirmed the flash fires on the shutter,
as it did in the stock LAVA app before the GSI.

Open Camera is now the **only camera handler** (Aperture is disabled for user
0, reversibly: `pm enable --user 0 org.lineageos.aperture`), so the camera
shortcut and lock-screen camera open it directly instead of showing a chooser.

Why Aperture's flash button does nothing: the rear camera advertises only
`CONTROL_AE_AVAILABLE_MODES = [OFF, ON]` — no `ON_AUTO_FLASH` or
`ON_ALWAYS_FLASH`. Aperture's CameraX still-capture path expects those AE flash
modes; on this HAL the request never lights the LED. Open Camera uses the
older, explicit path instead — `CONTROL_AE_MODE=ON` plus `FLASH_MODE=SINGLE` for a normal
flash (and `FLASH_MODE=TORCH` for continuous light) — and the vendor HAL
honours it. Flash **Auto** asks for `ON_AUTO_FLASH`, which this HAL does not
list, so prefer **On** or **Torch** if Auto does not fire.

This is not a GSI defect and needs no vendor-partition change. Keep Open
Camera for flash photos; Aperture remains fine for flashless shots and video.

Verdict: **PASS** with Open Camera; **LIMIT** in Aperture (app/HAL mismatch).

## 10. Biometrics and security — PASS

- Services present: `auth`, `biometric`, `face`, `drm.drmManager`.
- Keystore / KeyMint / Gatekeeper / SecureClock / SharedSecret services are
  registered (the `adb shell` denials to them are expected — shell is not
  allowed to call vendor HAL binders).
- Lockscreen trust agents bound: Google Trust Agent, LineageOS Profiles,
  Personal Safety.
- No fingerprint hardware (only face). LIMIT.

## 11. Telephony / SIM — LIMIT (untested)

- `gsm.sim.state=ABSENT,ABSENT` — no SIM inserted.
- Voice/data `OUT_OF_SERVICE`; an IWLAN (Wi-Fi calling) registration exists
  despite no SIM, which is benign.
- Cellular hardware and RIL are present (MTK RIL, IMS, carrier config).
  Calls/SMS/VoLTE need a physical SIM test (docs/10).

## 12. USB — PASS (adb) / PENDING (MTP, OTG)

- `persist.sys.usb.config=adb`, `sys.usb.state=adb`; USB manager
  `configured=true`, `usb_charging=true`, `sink_power=true`.
- The USB event log shows the earlier disconnect/reconnect cycles were
  recoverable (the known charge-only drop-out).
- MTP/File Transfer and OTG host are **physical tests** (docs/10). The GSI
  defaults to adb-only; switching to File Transfer is done from the USB
  notification.

## 13. Storage — PASS / LIMIT

- `/data`: 48 GB, 5.8 GB used, **42 GB free** (13 %).
- Volumes: `private` and `emulated;0` only; **no external SD inserted**
  (no `mmcblk1`). Whether the LT4901 has a microSD slot is a physical check.

## 14. Power, battery, thermal — PASS / WARN

- Battery: 100 %, 26.0 °C, health 2 (good), 4288–4305 mV, design 2946 mAh,
  USB powered.
- Charging rig: during the audit the tablet was on a **PC USB data port**
  (SDP, 500 mA class), not a wall charger. Net charge current was ~180 mA:
  `charge_counter` went 2 857 620 → 2 887 080 µAh (97 → 98 %) in ~10 min.
  `dumpsys battery` showed `USB powered: true`, `AC powered: false`, and the
  charger node reported `USB_TYPE ... [SDP] ...`.
- The vendor health HAL does not populate the charge limits:
  `Max charging current: 0`, `Max charging voltage: 0`,
  `input_current_limit=-1`, `constant_charge_current_max=-1`. Cosmetic only;
  charging itself works.
- The charge-time estimate is derived from the noisy fuel gauge. At 97 % the
  kernel reported `POWER_SUPPLY_TIME_TO_FULL_NOW=4299`; the framework value
  (`settings get global time_to_full_millis`) later settled at
  **2 271 000 ms (~38 min)**, which is sensible for the SDP rate. The
  user-reported "3 days to full" is the estimator reacting to a near-zero
  or sign-flipped `current_now` / `charge_counter` delta near full charge; it
  is transient, not a charging fault. Re-test with the wall charger.
- Doze: light + deep enabled; state ACTIVE while charging.
- Thermal: `ThermalHAL AIDL 3 connected: yes`, `HAL Ready: true`,
  `Thermal Status: 0` (NONE). CPU/GPU/SOC 43–48 °C, battery 26 °C,
  skin 33–34 °C, well below the 85 °C throttle point.
- The `Couldn't getCurrentCoolingDevices due to invalid status` line is
  because the vendor HAL reports **no cooling devices**; it is harmless.

## 15. DRM — PASS / LIMIT

- `service list` shows:
  - `drm.drmManager`
  - `android.hardware.drm.IDrmFactory/clearkey`
  - `android.hardware.drm.IDrmFactory/widevine`
- The earlier `dumpsys media.drm` → "Can't find service" was a **wrong service
  name**, not a missing DRM stack. The correct dump target is
  `drm.drmManager` (which has no dump output on this build).
- `vendor.trustkernel.widevine_keybox.deployed=false` and
  `vendor.trustkernel.widevine_rkp.uploaded=false` → Widevine **L1 is not
  provisioned**; expect L3/SD playback for Netflix-class apps. Vendor/DRM
  limit, already covered by `docs/07`.

## 16. Performance and memory — WARN (mitigated: blurs off, 0.5× animations)

Reported symptom: the UI feels laggy even though apps open and run quickly.
The controlled test confirms it and isolates the cause.

- **Load average is misleading here.** `/proc/loadavg` sat at 15–17, but
  most of that is permanent MTK kernel threads parked in `D` state
  (`hang_detect`, `wdtk-0..7`, `cmdq_buffer_usage`, `disp_echk`,
  `qos_ipi_recv`, `ccci_poll`, `ipi_cpu_dvfs_rtask`). Real CPU use was only
  ~14–18 % of the 8 cores (`top`: 81 % user + 61 % sys of 800 %). Do not
  treat loadavg as a CPU problem on this SoC.
- **Background blur is the real cost.**
  `ro.surface_flinger.supports_background_blur=1` and
  `disable_window_blurs=0`. A/B test on the launcher, same swipe sequence
  (4× app-drawer open/close, stats reset each run):

  | Window blurs | Frames | Janky | 50th | 90th | 99th | Missed vsync |
  |---|---|---|---|---|---|---|
  | Enabled (`0`) | 309 | **35.9 %** | 40 ms | 77 ms | 133 ms | 20 |
  | Disabled (`1`) | 348 | **13.8 %** | 23 ms | 40 ms | 53 ms | 2 |

  Disabling blurs cuts jank by ~2.6× and halves the median frame time. The
  setting is reversible and is exposed in Developer options as **Disable
  window blurs**; the equivalent command is
  `adb shell settings put global disable_window_blurs 1`.
- **Targeted fix (2026-12-04): the launcher's own blur depth.** The launcher
  setting *Background blur depth* (`pref_blur_depth`, default 30) blurs only
  the app drawer and recents backdrop. Setting it to `0` removes the per-frame
  blur there. Same 4× app-drawer open/close test, stats reset each run:

  | Launcher blur depth | HWUI renderer | Frames | Janky | 50th | 90th | 99th | Missed vsync |
  |---|---|---|---|---|---|---|---|
  | 30 (stock) | Vulkan | 258 | **33.3 %** | 38 ms | 73 ms | 200 ms | 8 |
  | 0 | Vulkan | 350 | **14.9 %** | 24 ms | 42 ms | 101 ms | 0 |
  | 0 | OpenGL | 354 | **15.0 %** | 20 ms | 38 ms | 81 ms | 2 |
  | 0 | Vulkan (final) | 365 | **14.5 %** | 21 ms | 38 ms | 105 ms | 0 |

  The setting was applied through the launcher's own settings screen and
  verified to persist: `pref_blur_depth=0`. OpenGL was *not* faster than
  Vulkan (15.0 % vs 14.9 % jank, within noise), so `debug.hwui.renderer` was
  left at stock — the launcher pipeline is `Skia (Vulkan)`. A re-check after
  the camera work, without a reboot, gave 342 frames / 14.0 % jank / 21 ms
  median / 0 missed vsync.
- **Global blurs and animations (2026-12-04).** After the launcher fix the
  remaining hot spot was the notification shade. A/B, 3× pull-down with the
  same 500 ms swipe:

  | Window blurs | Frames | Janky | 50th | 90th | 99th | Missed vsync |
  |---|---|---|---|---|---|---|
  | On (`0`) | 91 | **46.2 %** | 48 ms | 85 ms | 93 ms | 17 |
  | Off (`1`) | 101 | **32.7 %** | 29 ms | 65 ms | 97 ms | 15 |

  `disable_window_blurs=1` is now set: it removes the frosted glass from the
  shade/QS/dialogs only (the launcher already had depth 0). Revert with
  `settings put global disable_window_blurs 0`. All three animation scales
  (`window`, `transition`, `animator`) are set to **0.5** — shorter, not
  disabled. Exact commands:
  `settings put global window_animation_scale 0.5`,
  `... transition_animation_scale 0.5`, `... animator_duration_scale 0.5`.
- Final profile (blurs off, animations 0.5): app drawer 284 frames / 14.1 %
  jank / 22 ms median; recents 377 / 11.4 % / 20 ms; Settings list 146 / 2.7 %
  / 22 ms; shade 97 / 33 % / 32 ms. Settings scrolling is already smooth —
  the residual jank is GPU/SystemUI-bound, not another setting.
- Instagram was the earlier CPU hog (113–219 %); once backgrounded it dropped
  to 0.1 %, so it is a user-app load issue, not an OS defect.
- Memory: total 3.83 GB; `Free RAM` 1.88 GB, `Used RAM` 2.59 GB; ZRAM holds
  1.17 GB of swap in 364 MB physical. Launcher SwapPss is small — swap is not
  causing the jank. `MemAvailable` was 1.4 GB, so there is no real pressure.

**Action:** the full speed profile is applied: launcher *Background blur
depth* 0, `disable_window_blurs=1`, animation scales 0.5. This cuts the
app-drawer jank 33.3 % → 14.5 % and the shade 46 % → 33 %, and makes
transitions visibly quicker. The notification shade loses its frosted-glass
look; if you want it back, run
`adb shell settings put global disable_window_blurs 0`. Raising the animation
scales is equally reversible in Developer options.

## 17. Sensors — LIMIT

- Exactly **one** hardware sensor: `ACCELEROMETER` (MTK).
- No gyroscope, magnetometer/compass, barometer, proximity, or ambient-light
  sensor. Consequences:
  - no auto-brightness (`mAutoBrightnessAvailable=false`);
  - no compass / AR / level apps;
  - no screen-blanking proximity during calls (tablet uses the speaker).
- These are hardware limits, not GSI bugs.

## 18. Cast and printing — PASS / LIMIT

- Printing: `com.android.bips` `BuiltInPrintService` is installed and bound
  on demand — PASS.
- Cast: MediaRouter is present (`default_audio_route`), but
  `wifi_display` service is **absent** → no Miracast/Wi-Fi Display.
  Chromecast via Google Home/GMS may still work (physical test). LIMIT.

## 19. Logs, crashes, ANRs — PASS

- This boot: 1 fatal signal, and it is the benign one-shot `init` exec child
  from §2.1. `am_crash=0`, `am_anr=0`, `watchdog=0`.
- Dropbox contains `system_server_pre_watchdog` / `system_server_watchdog`
  entries from **2026-12-03 21:19–21:26**, i.e. a *previous* boot during the
  heavy-load period. Nothing similar this boot. Monitor only.
- The `Binder transaction failure ... Operation not permitted` lines are
  caused by the diagnostic itself (`adb shell service list` → `u:r:shell:s0`
  denied calling vendor HAL binders). They are not device faults.

## 20. Defects found in this project (fixed)

| Item | Problem | Fix |
|---|---|---|
| `scripts/verify-device.ps1` | Static check ran `cat /system/build.prop`, but the file is `0600 root` on this image, so the check could never pass as `shell` | Replaced with a check that the vendor BT audio provider factory `/default` is registered; verifier now reports 0 warnings / 0 failures |
| QA collector (local) | Probed `dumpsys media.drm` (wrong name) and `dumpsys fingerprint` (no such service) | Now probes `service list \| grep drm` + `drm.drmManager`, and `service list \| grep face/finger/biometric` + `dumpsys biometric` |

## 21. Fixable vs. not fixable

**Fixable on the device (reversible setting):**

- UI jank — full speed profile applied on 2026-12-04 (see §16): launcher
  *Background blur depth* `0`, `disable_window_blurs=1`, and animation scales
  `0.5`. App-drawer jank 33.3 % → 14.5 %, shade 46 % → 33 %; Settings
  scrolling is smooth. Reversible at any time.
- Rear still-capture flash — **use Open Camera** (installed; see §9.3). It
  drives `FLASH_MODE` explicitly and the vendor HAL fires the LED. No system
  change needed.

**Fixable in this repo:** verifier logic, docs, diagnostic scripts.

**Not fixable here (GSI/vendor/hardware):**

- Widevine L1 provisioning (`vendor.trustkernel.*`).
- Rear camera fixed focus (`LENS_INFO_MINIMUM_FOCUS_DISTANCE=0`).
- Aperture's flash button: CameraX relies on `ON_AUTO_FLASH` /
  `ON_ALWAYS_FLASH`, which this vendor HAL does not advertise. Use Open
  Camera instead (verified working).
- Camera extension library (`libcsextimpl.so`) missing from `system_ext`.
- One-shot `init` exec abort (vendor rc / cgroup race).
- Thermal HAL reporting no cooling devices.
- No Miracast (`wifi_display`).
- Missing `android.hardware.vibrator` feature XML (cosmetic; direct Vibrator
  calls still work — confirm the motor physically).
- All sensor/NFC/fingerprint/HDR/refresh-rate limits.

**Needs a physical test before a final verdict:** rear close-up photo, face
enrollment, mic, speaker/aux, charging rate with the wall charger, hotspot,
MTP/OTG, cast, SIM calls, outdoor GPS, SD slot.
See `docs/10-physical-test-checklist.md`.

## 22. Reported physical issues — triage (2026-12-04)

| Report | Evidence | Verdict | Action |
|---|---|---|---|
| Rear camera will not focus | `afAvailableModes=[0..4]` but `minimumFocusDistance=0.0`; front Camera1 shim says `focus-mode: fixed` | LIMIT | Fixed-focus module / vendor HAL; no GSI fix |
| Flash does not fire in photos | `flash.info.available=TRUE`; `aeAvailableModes=[OFF,ON]` (no AE flash modes), so Aperture/CameraX cannot fire it. Open Camera sets `FLASH_MODE` explicitly: the vendor HAL logged `FlashMode:2`, `setFlashOn(): duty(1)`, `StrobeDrvFlashlight: setOnOff(): enable(1)`, then `setFlashOff()` 273 ms later, with the still saved in that window | FIXED (app choice) | Open Camera is the only camera handler; use its **On** or **Torch** flash |
| Slow charging / "3 days to full" | Owner confirmed a PC/laptop USB port (SDP), ~180 mA; `time_to_full_millis` settled at 2 271 000 ms (38 min); `Max charging current: 0` | WARN | Re-test on the wall charger; ignore the transient ETA |
| UI lag although apps open fast | blur on 35.9 % jank vs blur off 13.8 %; launcher blur depth 30 → 33.3 % vs 0 → 14.5 %; shade 46 % → 33 % with blurs off; `Settings` scroll 2.7 %; loadavg inflated by `D`-state kernel threads | FIXED (targeted) | Applied 2026-12-04: launcher depth 0, `disable_window_blurs=1`, animation scales 0.5. Reversible |
