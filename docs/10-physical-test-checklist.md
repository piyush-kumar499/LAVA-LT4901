# 10 — Physical test checklist (LT4901 + crDroid 12.12)

The automated pass in `docs/09-feature-test-report.md` covers everything that
can be read over `adb`. The items below need a human hand on the tablet.
**Nothing here flashes, wipes, or changes the install.** Every step is
reversible.

Record each row as **PASS / WARN / FAIL** and add a one-line note. If a test
fails, capture the matching `adb` command from the "Evidence" column before
rebooting.

## Before you start

- Battery above 30 % (or plugged in).
- Wi-Fi connected; note the SSID.
- Have ready: wired headphones, a Bluetooth earbud/speaker, a USB-C OTG
  adapter + USB flash drive, a microSD card (if the tablet has a slot), and a
  second phone/PC for hotspot and cast tests.
- Optional but useful: a USB power meter for the charging test.
- Keep `adb` connected for evidence capture:
  `adb shell` commands below assume the device is authorised.

---

## 1. Camera

| # | Test | How | Evidence |
|---|---|---|---|
| 1.1 | Rear photo | Open Camera → rear → shutter (also try a close-up at 15–20 cm) | `adb shell dumpsys media.camera \| grep -i 'CONNECT device 0'`; note sharpness |
| 1.2 | Rear flash | Quick Settings → Flashlight on/off, **then** Open Camera → rear → flash **On** (or **Torch**) → dim room → shoot | torch LED lights; with Open Camera the LED also fires for the photo (docs/09 §9.3). Aperture's flash button is expected **not** to work |
| 1.3 | Rear video | Record 15 s with sound → play back | `adb shell ls -l /sdcard/DCIM/OpenCamera` |
| 1.4 | Front photo | Switch to front → photo | `adb shell dumpsys media.camera \| grep -i 'CONNECT device 1'` |
| 1.5 | Front video | Record 10 s → play back | file present, audio present |
| 1.6 | Switch camera | Toggle front/rear 5× quickly | no crash / black frame |
| 1.7 | Gallery | Open the shot from the camera preview | image opens, no corruption |
| 1.8 | Zoom / focus | Pinch-zoom and tap-focus | smooth; **tap-focus has no effect** (rear is fixed-focus, docs/09 §9.2) |

Known limits (verified, see docs/09 §9.2–9.3): the rear module is
fixed-focus, so close-up shots are soft and tap-to-focus does nothing; the LED
works from the Flashlight tile **and** as a still-capture flash in **Open
Camera** (use flash On/Torch). Aperture's flash button does not fire — the
vendor HAL does not expose the AE flash modes CameraX expects. Mark that as an
app limitation, not FAIL. The `libcsextimpl.so not found` log is the
optional camera-extension library and does **not** stop normal photos or
video. Mark WARN only if a *mode* you need (e.g. CameraX HDR) is missing.

## 2. Face unlock (AOSPA Sense)

| # | Test | How | Evidence |
|---|---|---|---|
| 2.1 | Enroll | Settings → Security → Face unlock → enroll | `adb shell dumpsys biometric \| grep -A3 Sensors` |
| 2.2 | Unlock | Lock, wake, look at the front camera | unlocks; note speed |
| 2.3 | Bright room | Repeat 2.2 in good light | |
| 2.4 | Dim room | Repeat 2.2 in low light | note failure rate |
| 2.5 | Not a secure face | Try a photo of yourself / a video | it should **not** unlock (if it does, note WARN) |

Face unlock here is camera-based (class 2, not a secure biometric). That is
expected; see docs/09 §9.

## 3. Display and touch

| # | Test | How | Evidence |
|---|---|---|---|
| 3.1 | Auto-rotate | Enable rotation, tilt to all four orientations | `adb shell dumpsys window displays \| grep -m1 'cur='` |
| 3.2 | Rotation lock | Lock portrait, rotate device | stays portrait |
| 3.3 | Brightness | Drag the slider full range | no flicker; min is dim |
| 3.4 | Night Light | Settings → Display → Night Light → On/Off | screen turns warm/cool |
| 3.5 | Dark theme | Toggle dark theme | all system apps follow |
| 3.6 | Multitouch | Open Maps/Photos and pinch-zoom with 3–5 fingers | tracks all fingers |
| 3.7 | Drag / long-press | Drag an icon, long-press for menu | no stuck touch |
| 3.8 | Edges | Swipe from all four edges (back/home/recents) | gestures register |
| 3.9 | Screenshot | Power+Volume Down | file in Pictures/Screenshots |
| 3.10 | Screen record | Quick Settings → Screen record, 10 s | playable file |
| 3.11 | Haptics | Type on the keyboard, long-press an icon | note whether it physically vibrates |
| 3.12 | UI smoothness (stock) | Scroll home/app drawer for 10 s, open/close 3 apps | note stutter |
| 3.13 | UI smoothness (blur off) | Launcher settings → Background blur depth → 0; `adb shell settings put global disable_window_blurs 1`; repeat 3.12 | noticeably smoother is expected (drawer 33 % → 14.5 %, shade 46 % → 33 %, docs/09 §16). This unit already runs both |
| 3.14 | Animation scales | Developer options → Window/Transition/Animator duration scale → 0.5× | transitions feel quicker; this unit is already 0.5× |

If 3.11 produces no physical vibration, that is a hardware limit; the
`android.hardware.vibrator` feature is also undeclared (docs/09 §16).

## 4. Audio

| # | Test | How | Evidence |
|---|---|---|---|
| 4.1 | Speaker | Play a YouTube video at 50 % | clear, both channels |
| 4.2 | Wired headphones | Plug 3.5 mm → play | routes to headphones, speaker mutes |
| 4.3 | Headphone mic | Record with the headset mic (if present) | recorded audio present |
| 4.4 | Bluetooth pair | Pair earbuds/speaker | connects |
| 4.5 | Bluetooth media | Play music over A2DP | plays; skip/pause works (AVRCP) |
| 4.6 | Bluetooth call audio | If the earbuds have a mic, take a test call | HFP audio in both directions |
| 4.7 | Microphone | Record with the built-in mic (Recorder/Voice) | playback has your voice |
| 4.8 | Volume keys | Raise/lower during playback | volume changes, no lag |
| 4.9 | Aux cable | Connect to a car/amp via 3.5 mm | audio plays |

## 5. Connectivity

| # | Test | How | Evidence |
|---|---|---|---|
| 5.1 | Wi-Fi off/on | Toggle in Quick Settings | reconnects |
| 5.2 | 5 GHz | Connect to a 5 GHz SSID | `adb shell dumpsys wifi \| grep -m1 'f='` |
| 5.3 | Hotspot | Settings → Hotspot → On; join from a phone | internet works on the phone |
| 5.4 | Wi-Fi Direct | Share a file via Wi-Fi Direct / Nearby | transfer completes |
| 5.5 | Bluetooth transfer | Send a small file PC↔tablet (OPP) | file arrives |
| 5.6 | USB tethering | Settings → Hotspot → USB tethering | PC gets an IP |
| 5.7 | Airplane mode | Toggle on/off | radios drop and return |
| 5.8 | IPv6 | Open `test-ipv6.com` in Chrome | IPv6 score > 0 |

## 6. USB

| # | Test | How | Evidence |
|---|---|---|---|
| 6.1 | File Transfer | Connect to PC → USB notification → File Transfer | PC shows the tablet |
| 6.2 | Copy to PC | Copy a photo tablet→PC | file opens on PC |
| 6.3 | Copy to tablet | Copy a file PC→tablet | appears in Files |
| 6.4 | OTG flash drive | USB-C OTG + FAT32/exFAT drive | Files shows the drive; read/write |
| 6.5 | USB keyboard | Plug a USB keyboard (via OTG) | typing works |
| 6.6 | USB mouse | Plug a USB mouse | pointer works |
| 6.7 | Charging (wall) | Plug the **original wall charger**; watch % for 10 min | `adb shell dumpsys battery \| grep -E 'AC powered\|level'`; AC powered is usually true here |
| 6.8 | Charging (PC port) | Compare with the PC USB data port | expect ~180 mA / slow (SDP); this is normal |
| 6.9 | Charge-only recovery | Unplug/replug 3× | adb/charging recovers each time |

If 6.1 fails, the GSI default is adb-only; selecting File Transfer from the
USB notification should switch it. Note the exact behaviour.

## 7. Location

| # | Test | How | Evidence |
|---|---|---|---|
| 7.1 | Network fix | Indoors, open Maps | blue dot appears |
| 7.2 | Outdoor GPS | Go outside, wait up to 60 s | dot moves accurately |
| 7.3 | GPS only | Airplane mode + Location on | fix still acquired |
| 7.4 | Accuracy | Walk 20 m | dot follows within a few metres |

## 8. Telephony (only if you insert a SIM)

| # | Test | How | Evidence |
|---|---|---|---|
| 8.1 | SIM detect | Insert SIM → Settings → About → SIM status | number/operator shown |
| 8.2 | Mobile data | Disable Wi-Fi, browse | data works |
| 8.3 | Outgoing call | Call a second phone | audio both ways |
| 8.4 | Incoming call | Call the tablet | rings; answer works |
| 8.5 | SMS | Send/receive a text | delivered |
| 8.6 | VoLTE | Settings → Network → VoLTE (if offered) | stays on during a call |
| 8.7 | Speakerphone | During a call, enable speaker | loud and clear |

Do **not** place a real emergency call to test 8.x.

## 9. Cast and print

| # | Test | How | Evidence |
|---|---|---|---|
| 9.1 | Chromecast | Cast a YouTube video to a Chromecast | plays on TV |
| 9.2 | Miracast | Try Settings → Cast to a Miracast sink | **expected to be unavailable** (no `wifi_display`); note it |
| 9.3 | Print | Print a web page → BuiltInPrintService / Mopria | printer discovered |

## 10. SD card (only if the tablet has a slot)

| # | Test | How | Evidence |
|---|---|---|---|
| 10.1 | Detect | Insert a microSD → Settings → Storage | card listed |
| 10.2 | Read/write | Copy a file to the card and back | both succeed |
| 10.3 | Eject | Settings → Storage → Eject | no corruption warning |

## 11. Stability soak (30 minutes)

| # | Test | How | Evidence |
|---|---|---|---|
| 11.1 | Mixed load | 10 min YouTube + 10 min Chrome (many tabs) + 10 min hotspot with a client | no reboot, no freeze |
| 11.2 | App switching | Rapidly switch 5 apps | no ANR dialog |
| 11.3 | Sleep/wake | Lock/unlock 10× | wakes every time |
| 11.4 | Capture logs | After the soak, run the evidence commands | see below |

Evidence after the soak:

```bash
adb shell "logcat -b events -d | grep -cE 'am_crash|am_anr'"
adb shell "logcat -b crash -d | grep -c 'Fatal signal'"
adb shell "dumpsys dropbox --print | grep -E 'watchdog|system_server_crash' | tail -5"
adb shell "dumpsys meminfo | grep -E 'Total RAM|Free RAM|ZRAM'"
adb shell "dumpsys thermalservice | grep -E 'Thermal Status|mValue'"
```

## 12. Results sheet

Copy this into your notes:

```
Camera      1.1 __ 1.2 __ 1.3 __ 1.4 __ 1.5 __ 1.6 __ 1.7 __ 1.8 __
Face        2.1 __ 2.2 __ 2.3 __ 2.4 __ 2.5 __
Display     3.1 __ 3.2 __ 3.3 __ 3.4 __ 3.5 __ 3.6 __ 3.7 __ 3.8 __ 3.9 __ 3.10 __ 3.11 __ 3.12 __ 3.13 __ 3.14 __
Audio       4.1 __ 4.2 __ 4.3 __ 4.4 __ 4.5 __ 4.6 __ 4.7 __ 4.8 __ 4.9 __
Connect     5.1 __ 5.2 __ 5.3 __ 5.4 __ 5.5 __ 5.6 __ 5.7 __ 5.8 __
USB         6.1 __ 6.2 __ 6.3 __ 6.4 __ 6.5 __ 6.6 __ 6.7 __ 6.8 __ 6.9 __
Location    7.1 __ 7.2 __ 7.3 __ 7.4 __
Telephony   8.1 __ 8.2 __ 8.3 __ 8.4 __ 8.5 __ 8.6 __ 8.7 __
Cast/Print  9.1 __ 9.2 __ 9.3 __
SD          10.1 __ 10.2 __ 10.3 __
Soak        11.1 __ 11.2 __ 11.3 __
```

Send the filled sheet back (or just the FAIL/WARN rows with the evidence
output). Anything that fails and is **not** in the LIMIT list of docs/09 will
be treated as a real defect and fixed if it can be fixed without touching
`boot`/`vendor`/`vbmeta`.
