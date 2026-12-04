# flash-hardened.ps1 - flash a hardened crDroid 12.12 GSI to a LAVA LT4901.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File .\scripts\flash-hardened.ps1 -Image .\os\crDroid-clean.img -Wipe
#   powershell -ExecutionPolicy Bypass -File .\scripts\flash-hardened.ps1 -Image .\os\crDroid-clean.img -Wipe -Yes
#
# The script only ever writes system_<current-slot>. It never flashes boot,
# vendor, vbmeta, preloader, or any other partition.
#
# Works on any LAVA LT4901: the slot is read from the device. Pass -Serial when
# more than one adb/fastboot device is connected (see docs/08).
#
# WARNING: -Wipe erases all user data on the tablet. Without -Yes you must type
# WIPE to confirm.

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Image,

    [switch]$Wipe,

    # Skip the interactive WIPE confirmation. Use only in automation.
    [switch]$Yes,

    # Optional: a or b. Default: read current-slot from the device.
    [string]$Slot = "",

    # Optional: target a specific device when more than one is connected.
    # Default: auto-select when exactly one adb/fastboot device is visible.
    [string]$Serial = "",

    [string]$Adb = "",
    [string]$Fastboot = ""
)

$ErrorActionPreference = "Continue"

function Say([string]$text) { Write-Host $text }

function Step([string]$text) {
    Write-Host ""
    Write-Host ("=== " + $text + " ===") -ForegroundColor Cyan
}

function Ok([string]$text) { Write-Host ("  [OK] " + $text) -ForegroundColor Green }

function Warn([string]$text) { Write-Host ("  [WARN] " + $text) -ForegroundColor Yellow }

function Die([string]$text) {
    Write-Host ("  [FAIL] " + $text) -ForegroundColor Red
    exit 1
}

function Resolve-Tool([string]$Explicit, [string]$Name) {
    if ($Explicit) {
        if (Test-Path $Explicit) { return (Resolve-Path $Explicit).Path }
        throw "Specified $Name path does not exist: $Explicit"
    }
    $candidates = @()
    if ($env:LOCALAPPDATA) {
        $candidates += (Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\$Name.exe")
    }
    $candidates += "C:\platform-tools\$Name.exe"
    foreach ($c in $candidates) {
        if (Test-Path $c) { return (Resolve-Path $c).Path }
    }
    $cmd = Get-Command $Name -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Invoke-Native {
    param(
        [string]$Exe,
        [string[]]$Arguments,
        [switch]$AllowFail
    )
    $output = & $Exe @Arguments 2>&1
    $code = $LASTEXITCODE
    $text = (($output | ForEach-Object { "$_" }) -join "`n")
    if ($code -ne 0 -and -not $AllowFail) {
        throw ("$Exe " + ($Arguments -join " ") + " failed (exit $code):`n" + $text)
    }
    return [pscustomobject]@{ Code = $code; Text = $text }
}

function Wait-Fastboot([string]$Exe, [int]$Seconds = 90) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $deadline) {
        $r = Invoke-Native -Exe $Exe -Arguments @("devices") -AllowFail
        if ($r.Text -match ("(?m)^" + [regex]::Escape($script:targetSerial) + "\s+fastboot\s*$")) { return $true }
        Start-Sleep -Seconds 2
    }
    return $false
}

function Wait-Android([string]$Exe, [int]$Seconds = 360) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $deadline) {
        $devices = (Invoke-Native -Exe $Exe -Arguments @("devices") -AllowFail).Text
        if ($devices -match ("(?m)^" + [regex]::Escape($script:targetSerial) + "\s+device\s*$")) {
            $boot = ((Invoke-Native -Exe $Exe -Arguments @("shell", "getprop", "sys.boot_completed") -AllowFail).Text).Trim()
            if ($boot -eq "1") { return $true }
        }
        Start-Sleep -Seconds 5
    }
    return $false
}

# --- resolve tools -------------------------------------------------------
$adbPath = Resolve-Tool $Adb "adb"
$fbPath = Resolve-Tool $Fastboot "fastboot"
if (-not $adbPath) { Die "adb not found. Install platform-tools or pass -Adb." }
if (-not $fbPath) { Die "fastboot not found. Install platform-tools or pass -Fastboot." }

if (-not (Test-Path $Image)) { Die "image not found: $Image" }
$imageItem = Get-Item $Image
$imagePath = $imageItem.FullName
$imageSize = $imageItem.Length

Say "=== LAVA LT4901 hardened GSI flash ==="
Say ("  adb:      " + $adbPath)
Say ("  fastboot: " + $fbPath)
Say ("  image:    " + $imagePath)
Say ("  size:     " + $imageSize + " bytes")

if ($imageSize -ne 3230326784) {
    Warn "image is not the tested 3,230,326,784-byte size; make sure it is the right GSI"
} else {
    Ok "image size matches the system partition on the tested unit"
}

$imageHash = (Get-FileHash -Algorithm SHA256 -Path $imagePath).Hash.ToLower()
if ($imageHash -eq "27429d2d6adf3f6a1e9e4d9a9945fa89738f6293adcbd9c91ff23d03353430cf") {
    Ok "image hash matches the boot-tested hardened image"
} else {
    Warn "image hash is not the boot-tested hardened image"
    Warn "this is normal for a rebuild, but verify the patches first (docs/03, section 3)"
    Warn "do NOT flash the pristine upstream GSI: it reintroduces MDM and the boot loop"
}

if ($Wipe -and -not $Yes) {
    Say ""
    Say "This will erase ALL data on the tablet (photos, chats, app data)." -ForegroundColor Yellow
    $answer = Read-Host "Type WIPE to continue"
    if ($answer -ne "WIPE") { Die "aborted by user" }
}

# --- get to fastbootd ----------------------------------------------------
Step "1/6 device and fastbootd"

# --- pick the target device ----------------------------------------------
$adbList = (Invoke-Native -Exe $adbPath -Arguments @("devices") -AllowFail).Text
$fbList = (Invoke-Native -Exe $fbPath -Arguments @("devices") -AllowFail).Text
$adbSerials = @()
foreach ($l in ($adbList -split "`n")) { if ($l -match '^(\S+)\s+device\s*$') { $adbSerials += $Matches[1] } }
$fbSerials = @()
foreach ($l in ($fbList -split "`n")) { if ($l -match '^(\S+)\s+fastboot\s*$') { $fbSerials += $Matches[1] } }
$allSerials = @(@($adbSerials + $fbSerials) | Select-Object -Unique)

if ($Serial) {
    if ($allSerials -notcontains $Serial) {
        Die ("serial '" + $Serial + "' is not connected (adb: " + ($adbSerials -join ", ") + "; fastboot: " + ($fbSerials -join ", ") + ")")
    }
    $script:targetSerial = $Serial
} elseif ($allSerials.Count -eq 1) {
    $script:targetSerial = $allSerials[0]
} elseif ($allSerials.Count -eq 0) {
    Die "no adb or fastboot device. If the tablet is on: unlock it, open the USB notification and switch to File Transfer, re-enable USB debugging, accept the RSA prompt, then retry. If it vanished mid-session, see the 'USB device disappears' section in docs/05-troubleshooting.md."
} else {
    Die ("multiple devices connected (" + ($allSerials -join ", ") + "). Disconnect the others or pass -Serial <serial>.")
}
$env:ANDROID_SERIAL = $script:targetSerial
Ok ("target device: " + $script:targetSerial)

if ($adbSerials -contains $script:targetSerial) {
    $model = ((Invoke-Native -Exe $adbPath -Arguments @("shell", "getprop", "ro.product.device") -AllowFail).Text).Trim()
    if ($model -ne "LT4901") { Die "device model is '$model', expected LT4901. Refusing to flash." }
    Ok "device model is LT4901"

    Say "  rebooting to fastbootd..."
    Invoke-Native -Exe $adbPath -Arguments @("reboot", "fastboot") -AllowFail | Out-Null
    if (-not (Wait-Fastboot $fbPath 90)) {
        Die "fastbootd did not appear. Reconnect USB, run 'adb reboot fastboot', and retry."
    }
    Ok "fastbootd is up"
} elseif ($fbSerials -contains $script:targetSerial) {
    Ok "device already in fastboot/fastbootd"
} else {
    Die "device vanished before flashing. Reconnect it and retry."
}

# If we are in the bootloader rather than fastbootd, switch to fastbootd.
$isUserspace = (Invoke-Native -Exe $fbPath -Arguments @("getvar", "is-userspace") -AllowFail).Text
if ($isUserspace -match "is-userspace:\s*no") {
    Say "  in bootloader; switching to fastbootd..."
    Invoke-Native -Exe $fbPath -Arguments @("reboot", "fastboot") -AllowFail | Out-Null
    if (-not (Wait-Fastboot $fbPath 90)) { Die "could not enter fastbootd from the bootloader" }
    Ok "fastbootd is up"
}

# --- slot / unlock / size ------------------------------------------------
Step "2/6 slot, unlock state, partition size"

$slotOut = (Invoke-Native -Exe $fbPath -Arguments @("getvar", "current-slot") -AllowFail).Text
if ($slotOut -match "current-slot:\s*([ab])") {
    $currentSlot = $Matches[1]
} else {
    Die "could not read current-slot:`n$slotOut"
}
if ($Slot) {
    $Slot = $Slot.Trim().ToLower()
    if ($Slot -match "^system_([ab])$") { $Slot = $Matches[1] }
    if ($Slot -notin @("a", "b")) { Die "invalid -Slot '$Slot' (use a or b)" }
    if ($Slot -ne $currentSlot) { Warn "requested slot $Slot differs from current-slot $currentSlot" }
    $currentSlot = $Slot
}
Ok "current slot: $currentSlot"

$unlockOut = (Invoke-Native -Exe $fbPath -Arguments @("getvar", "unlocked") -AllowFail).Text
if ($unlockOut -match "unlocked:\s*yes") {
    Ok "bootloader is unlocked"
} elseif ($unlockOut -match "unlocked:\s*no") {
    Die "bootloader is locked. Unlock it first; do not flash this image on a locked device."
} else {
    Warn "could not confirm unlock state:`n$unlockOut"
}

$partName = "system_$currentSlot"
$sizeOut = (Invoke-Native -Exe $fbPath -Arguments @("getvar", "partition-size:$partName") -AllowFail).Text
$partSize = 0
if ($sizeOut -match "partition-size:$partName`:\s*(0x[0-9a-fA-F]+|\d+)") {
    $rawSize = $Matches[1]
    if ($rawSize -match "^0x") {
        $partSize = [Convert]::ToInt64($rawSize.Substring(2), 16)
    } else {
        $partSize = [Convert]::ToInt64($rawSize)
    }
}
if ($partSize -le 0) {
    Warn "could not read partition size; will try the flash anyway"
} else {
    Say ("  $partName size: " + $partSize + " bytes")
    if ($partSize -lt $imageSize) {
        Warn "partition is smaller than the image; resizing to $imageSize"
        $resize = Invoke-Native -Exe $fbPath -Arguments @("resize-logical-partition", $partName, "$imageSize") -AllowFail
        if ($resize.Code -ne 0) {
            Die ("resize failed; the super partition may not have enough free space.`n" + $resize.Text)
        }
        Ok "resized $partName"
    } else {
        Ok "partition is large enough"
    }
}

# --- flash ---------------------------------------------------------------
Step "3/6 flash $partName"
Say "  this takes about 2-3 minutes for a 3.2 GB image..."
$flash = Invoke-Native -Exe $fbPath -Arguments @("flash", $partName, $imagePath) -AllowFail
if ($flash.Code -ne 0) {
    Write-Host $flash.Text
    Die "flash failed. Do not flash boot/vbmeta/vendor. Re-check the image and partition size, then retry once."
}
Ok "flashed $partName"

# --- wipe ----------------------------------------------------------------
Step "4/6 wipe data"
if ($Wipe) {
    Say "  erasing userdata and metadata..."
    $wipe = Invoke-Native -Exe $fbPath -Arguments @("-w") -AllowFail
    Write-Host $wipe.Text
    if ($wipe.Code -ne 0) {
        Die "fastboot -w failed. The device may still have old data; do not boot it as-is."
    }
    if ($wipe.Text -match "raw not supported") {
        Ok "metadata was erased raw (expected); the hardened image formats it on first boot"
    } else {
        Ok "wipe completed"
    }
} else {
    Warn "no -Wipe: old /data may be incompatible. A clean install is strongly recommended."
}

# --- reboot and wait -----------------------------------------------------
Step "5/6 reboot"
$reboot = Invoke-Native -Exe $fbPath -Arguments @("reboot") -AllowFail
if ($reboot.Code -ne 0) { Die ("reboot failed:`n" + $reboot.Text) }
Ok "reboot sent"

Step "6/6 wait for Android"
Say "  first boot can take 2-3 minutes; do not power off..."
if (-not (Wait-Android $adbPath 420)) {
    Die "Android did not report sys.boot_completed=1 within 7 minutes. Capture 'adb devices' and 'adb logcat' if available, then see docs/05-troubleshooting.md."
}
Ok "Android booted"

Say ""
Say "Next: powershell -ExecutionPolicy Bypass -File .\scripts\verify-device.ps1"
Say "Then run the normal-reboot and cold-boot checks in docs/04-flash-and-verify.md."
exit 0
