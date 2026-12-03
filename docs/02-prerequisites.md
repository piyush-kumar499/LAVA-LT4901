# 02 — Prerequisites

Do all of this before you touch the tablet's system partition.

## 1. What you need

- A LAVA LT4901 with a **working, unlocked bootloader**.
- A Windows 10/11 PC (tested) or Linux/macOS for the flash step.
- A good USB data cable and a direct USB port (no hub).
- At least **10 GB free disk space**:
  - 1.1 GB compressed GSI;
  - 3.2 GB decompressed GSI;
  - 3.2 GB hardened output;
  - a little slack.
- Android **platform-tools 34+** (tested with 37.0.1).
- WSL2 + Alpine (or any Linux) with `e2fsprogs`/`e2fsprogs-extra` for the
  image build.
- Time: ~6 minutes to copy/build the image, ~2.5 minutes to flash, 2–3 minutes
  for the first boot.

## 2. Install platform-tools

Windows:

1. Download <https://developer.android.com/tools/releases/platform-tools>.
2. Extract to e.g. `C:\platform-tools`.
3. Add it to `PATH`, or use full paths:

```powershell
$ADB = "C:\platform-tools\adb.exe"
$FB  = "C:\platform-tools\fastboot.exe"
& $ADB version
& $FB --version
```

Linux/macOS: unzip and put `adb`/`fastboot` on `PATH`.

## 3. Install WSL Alpine + e2fsprogs

On Windows:

```powershell
wsl --install -d Alpine
```

If Alpine is already installed, add the tools. The explicit `sh -c` form works
even when `/sbin` is not on the `wsl -e` PATH:

```powershell
wsl -d Alpine -e sh -c "apk update && apk add e2fsprogs e2fsprogs-extra coreutils xz"
```

Or, from inside the Alpine shell:

```sh
apk update
apk add e2fsprogs e2fsprogs-extra coreutils xz
```

Verify:

```sh
command -v debugfs e2fsck dumpe2fs xz
debugfs -V
```

`debugfs` may live in `/usr/sbin/debugfs`; run WSL as root or use `sudo`.
On the tested machine the distro is registered as `Alpine`:

```powershell
wsl -d Alpine -e sh -c "debugfs -V"
```

If your distro has a different name, use that name in every command.

## 4. Enable USB debugging

On the tablet:

1. Settings → About tablet → tap **Build number** 7 times.
2. Settings → System → Developer options → enable **USB debugging**.
3. Connect USB; accept the **Allow USB debugging?** prompt.

Verify:

```powershell
& $ADB devices -l
# S91...  device usb:... product:LT4901 model:LAVA_LT4901 ...
& $ADB shell getprop ro.product.device   # LT4901
```

If the device shows `unauthorized`, unlock the screen and accept the prompt. If
it shows nothing:

- try another cable/port;
- install the Google USB driver or the MediaTek/LAVA driver;
- on Windows, check Device Manager for an unknown ADB interface;
- `adb kill-server; adb start-server`.

## 5. Unlock the bootloader

> **Warning:** unlocking wipes all data and voids the warranty. The tested unit
> was already unlocked; the exact unlock command can vary between LAVA
> firmware versions.

Typical flow:

```powershell
& $ADB reboot bootloader
& $FB devices
& $FB flashing unlock
# if the above is unknown:
& $FB oem unlock
```

Confirm on the tablet if it asks. Then:

```powershell
& $FB getvar unlocked
# unlocked: yes
```

If neither command works, the unit needs a vendor-specific unlock method or a
tool that is outside this repo. **Do not continue** with a locked bootloader:
the modified system image will not boot.

Never relock the bootloader while this image is installed.

## 6. Back up the tablet

Everything on `/data` will be erased, including photos, downloads, chats and
app data. Copy anything you need to a PC, SD card or cloud storage **now**.

If the tablet is already in a boot loop or recovery, you may not be able to
recover the data. That is a hardware/OS state issue, not something this
procedure can undo.

## 7. Run the prerequisite checker

From the repo root:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\check-prereqs.ps1
```

It checks:

- `adb`/`fastboot` presence and versions;
- a connected `LT4901`;
- bootloader unlock state (if the device is in fastboot);
- WSL Alpine with `debugfs`/`e2fsck`;
- free disk space;
- the source image hash, if `-Image` is supplied.

Example:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\check-prereqs.ps1 `
  -Image .\os\crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img
```

If your WSL distro is not registered as `Alpine`, pass its name:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\check-prereqs.ps1 -WslDistro Ubuntu
```

Fix every warning before moving to `docs/03-build-hardened-image.md`.

## 8. Common connection problems

| Problem | Fix |
|---|---|
| `adb devices` empty | cable/port/driver; `adb kill-server`; accept RSA prompt |
| `unauthorized` | unlock screen, tap Allow; revoke USB debugging authorizations and reconnect |
| `fastboot devices` empty | bootloader driver missing; try another port; `fastboot -l devices` |
| Device reboots to Android instead of fastbootd | use `adb reboot fastboot`, not `adb reboot bootloader` |
| `fastboot` hangs on a command | unplug/replug, restart the bootloader, retry once |
| Windows PowerShell 5.1 errors on `||` | use separate commands; `||` is PowerShell 7+ only |
| `>` produces a corrupt binary | use `adb pull`, or `cmd /c "adb exec-out ... > file"` |
