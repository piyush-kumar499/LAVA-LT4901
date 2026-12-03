# check-prereqs.ps1 - verify the PC and tablet before building/flashing.
#
# Usage:
#   .\scripts\check-prereqs.ps1
#   .\scripts\check-prereqs.ps1 -Image .\crDroid-...img
#
# Exit code 0 = all required checks pass, 1 = something must be fixed.

[CmdletBinding()]
param(
    [string]$Image = "",
    [string]$Adb = "",
    [string]$Fastboot = "",
    [string]$WslDistro = "Alpine"
)

$ErrorActionPreference = "Stop"
$script:fail = 0
$script:warn = 0

function Say([string]$text) { Write-Host $text }

function Pass([string]$text) { Write-Host ("  [PASS] " + $text) -ForegroundColor Green }

function Warn([string]$text) {
    Write-Host ("  [WARN] " + $text) -ForegroundColor Yellow
    $script:warn++
}

function Fail([string]$text) {
    Write-Host ("  [FAIL] " + $text) -ForegroundColor Red
    $script:fail++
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

Say "=== LAVA LT4901 install prerequisites ==="

# --- tools ---------------------------------------------------------------
$adbPath = Resolve-Tool $Adb "adb"
$fbPath = Resolve-Tool $Fastboot "fastboot"

if ($adbPath) {
    Pass "adb found: $adbPath"
    $adbVersion = (& $adbPath version 2>&1) -join " "
    Say ("         " + $adbVersion.Trim())
} else {
    Fail "adb not found (install platform-tools or pass -Adb)"
}

if ($fbPath) {
    Pass "fastboot found: $fbPath"
    $fbVersion = (& $fbPath --version 2>&1) -join " "
    Say ("         " + $fbVersion.Trim())
} else {
    Fail "fastboot not found (install platform-tools or pass -Fastboot)"
}

# --- device --------------------------------------------------------------
if ($adbPath) {
    $devices = (& $adbPath devices 2>&1) -join "`n"
    $online = @($devices -split "`n" | Where-Object { $_ -match "\s+device\s*$" })
    if ($online.Count -ge 1) {
        Pass "adb device connected"
        $model = ((& $adbPath shell getprop ro.product.device 2>&1) -join "").Trim()
        $hw = ((& $adbPath shell getprop ro.hardware 2>&1) -join "").Trim()
        if ($model -eq "LT4901") { Pass "model is LT4901" } else { Fail "model is '$model', expected LT4901" }
        if ($hw -eq "mt8786") { Pass "hardware is mt8786" } else { Warn "hardware is '$hw', expected mt8786" }
        $unlockedProp = ((& $adbPath shell getprop ro.boot.flash.locked 2>&1) -join "").Trim()
        Say "         ro.boot.flash.locked=$unlockedProp (1 is normal on this unit even when unlocked)"
    } elseif ($devices -match "unauthorized") {
        Fail "device is unauthorized - unlock the screen and accept the USB debugging prompt"
    } else {
        Fail "no adb device - connect the tablet, enable USB debugging, accept the prompt"
    }
}

# --- WSL / e2fsprogs -----------------------------------------------------
$wslOk = $false
try {
    $wslOut = (& wsl -d $WslDistro -e sh -c "command -v debugfs; command -v e2fsck; command -v dumpe2fs" 2>&1) -join "`n"
    if ($wslOut -match "debugfs" -and $wslOut -match "e2fsck" -and $wslOut -match "dumpe2fs") {
        $wslOk = $true
        Pass "WSL $WslDistro has debugfs/e2fsck/dumpe2fs"
    } else {
        Fail "WSL $WslDistro is missing e2fsprogs (run: wsl -d $WslDistro -e sh -c `"apk add e2fsprogs e2fsprogs-extra`")"
    }
    $xzOut = (& wsl -d $WslDistro -e sh -c "command -v xz" 2>&1) -join "`n"
    if ($xzOut -match "xz") {
        Pass "WSL $WslDistro has xz"
    } else {
        Fail "WSL $WslDistro is missing xz (run: wsl -d $WslDistro -e sh -c `"apk add xz`")"
    }
} catch {
    Fail "WSL $WslDistro not available (install WSL2 + Alpine, or build on a Linux host; use -WslDistro to pick a distro)"
}
if (-not $wslOk) {
    Say "         You can still flash a pre-built image from Linux/macOS; the builder needs a Linux filesystem."
}

# --- disk space ----------------------------------------------------------
$driveLetter = "C"
if ($Image -and $Image -match "^([A-Za-z]):") { $driveLetter = $Matches[1].ToUpper() }
try {
    $free = (Get-PSDrive -Name $driveLetter).Free
    $freeGb = [math]::Round($free / 1GB, 1)
    if ($freeGb -ge 10) { Pass "free space on ${driveLetter}: $freeGb GB" }
    else { Fail "only $freeGb GB free on ${driveLetter}: need at least 10 GB" }
} catch {
    Warn "could not read free space for ${driveLetter}:"
}

# --- image hash ----------------------------------------------------------
if ($Image) {
    if (-not (Test-Path $Image)) {
        Fail "image not found: $Image"
    } else {
        $item = Get-Item $Image
        $hash = (Get-FileHash -Algorithm SHA256 -Path $item.FullName).Hash.ToLower()
        Say ("         " + $item.Name + " = " + $item.Length + " bytes")
        Say ("         sha256 = " + $hash)
        if ($item.Name -like "*.img.xz") {
            if ($hash -eq "a47b6e8396967513cec2618336fa865912319e4d9dac22ca647ee6431661e20d") {
                Pass "xz hash matches the tested source"
            } else {
                Fail "xz hash does not match resources/gsi-download.md"
            }
        } elseif ($item.Name -like "*.img") {
            if ($hash -eq "f38445897df359fb8be9695057451d72f3c2f827731bbc01b1b29a6390835a26") {
                Pass "img hash matches the tested source"
            } elseif ($item.Length -eq 3230326784) {
                Warn "img size is right but the hash is not the tested source (fine for a rebuilt hardened image)"
            } else {
                Warn "image hash/size is not the tested source; make sure this is the right GSI"
            }
        }
    }
}

# --- summary -------------------------------------------------------------
Say ""
if ($script:fail -gt 0) {
    Say "RESULT: $($script:fail) failure(s), $($script:warn) warning(s). Fix the failures first."
    exit 1
}
Say "RESULT: prerequisites OK ($($script:warn) warning(s))."
Say "Next: docs/03-build-hardened-image.md"
exit 0
