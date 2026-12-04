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
| Camera | PASS | 2 devices; back has flash; Aperture default app |
| Face unlock (Sense) | PASS (HW) | `co.aospa.sense`, face sensor registered; enroll test pending |
| Fingerprint | LIMIT | no fingerprint hardware |
| Telephony / SIM | LIMIT (untested) | no SIM inserted; IWLAN registration only |
| USB (adb) | PASS | adb works; USB manager healthy |
| USB MTP / OTG | PENDING | needs physical selection test |
| Storage / SD | PASS / LIMIT | 48 GB `/data`; no external SD inserted |
| Power / battery | PASS | 100 %, 26 °C, health good, 2946 mAh |
| Thermal | PASS | AIDL 3 HAL ready, status 0, no throttling |
| DRM (Widevine) | PASS / LIMIT | `drm.drmManager` + widevine/clearkey factories; L1 keybox not provisioned |
| Performance / memory | WARN | heavy app load; 6 % jank; zram in use |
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

## 9. Camera and face unlock — PASS

- `Number of camera devices: 2`.
  - Device 0: back, `GC08A8_MIPI_RAW`, `hasFlashUnit:1`, orientation 90.
  - Device 1: front.
- Default camera app resolves to `org.lineageos.aperture/.CameraActivity`.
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

## 14. Power, battery, thermal — PASS

- Battery: 100 %, 26.0 °C, health 2 (good), 4288–4305 mV, design 2946 mAh,
  USB powered.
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

## 16. Performance and memory — WARN

- Load average ~15–17 at test time, driven by `com.instagram.android`
  (113–219 % CPU, ~600 MB RSS) in the foreground.
- `dumpsys gfxinfo`: 24 326 frames, **6.14 % janky** (legacy 19.31 %);
  90th percentile 36 ms. A third window showed 14.7 % jank under load.
- Memory: total 3.83 GB, free 1.70 GB, used 2.85 GB; zram holds 1.26 GB of
  swap in 402 MB physical (2.1 GB total swap).
- Verdict: expected for a 3.8 GB device running a heavy social app. Not an OS
  defect. Recommendation: restrict Instagram background activity / battery
  optimization. Watch zram if more apps are added.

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

**Fixable in this repo:** verifier logic, docs, diagnostic scripts. Nothing
else was broken.

**Not fixable here (GSI/vendor/hardware):**

- Widevine L1 provisioning (`vendor.trustkernel.*`).
- Camera extension library (`libcsextimpl.so`) missing from `system_ext`.
- One-shot `init` exec abort (vendor rc / cgroup race).
- Thermal HAL reporting no cooling devices.
- No Miracast (`wifi_display`).
- Missing `android.hardware.vibrator` feature XML (cosmetic; direct Vibrator
  calls still work — confirm the motor physically).
- All sensor/NFC/fingerprint/HDR/refresh-rate limits.

**Needs a physical test before a final verdict:** camera photo/video/flash,
face enrollment, mic, speaker/aux, charging rate, hotspot, MTP/OTG, cast,
SIM calls, outdoor GPS, SD slot. See `docs/10-physical-test-checklist.md`.
