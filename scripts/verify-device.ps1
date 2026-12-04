# verify-device.ps1 - verify a LAVA LT4901 running the hardened crDroid GSI.
#
# Usage:
#   .\scripts\verify-device.ps1
#   .\scripts\verify-device.ps1 -TimeoutSec 0     # do not wait for boot
#   .\scripts\verify-device.ps1 -Serial <serial>  # when several devices are connected
#
# Exit code 0 = all checks pass, 1 = at least one check failed.

[CmdletBinding()]
param(
    [string]$Adb = "",
    [int]$TimeoutSec = 300,
    [string]$Serial = ""
)

$ErrorActionPreference = "Continue"

$script:fail = 0
$script:warn = 0

function Say([string]$text) { Write-Host $text }
function Pass([string]$text) { Write-Host ("  [PASS] " + $text) -ForegroundColor Green }
function Warn([string]$text) { Write-Host ("  [WARN] " + $text) -ForegroundColor Yellow; $script:warn++ }
function Fail([string]$text) { Write-Host ("  [FAIL] " + $text) -ForegroundColor Red; $script:fail++ }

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

function Invoke-Adb {
    param([string[]]$Arguments)
    $output = & $script:adbPath @Arguments 2>&1
    $code = $LASTEXITCODE
    $text = (($output | ForEach-Object { "$_" }) -join "`n") -replace "`r", ""
    return [pscustomobject]@{ Code = $code; Text = $text }
}

function Sh([string]$Command) {
    return (Invoke-Adb -Arguments @("shell", $Command)).Text
}

Say "=== LAVA LT4901 hardened install verification ==="

$script:adbPath = Resolve-Tool $Adb "adb"
if (-not $script:adbPath) {
    Write-Host "  [FAIL] adb not found. Install platform-tools or pass -Adb." -ForegroundColor Red
    exit 1
}
Say ("  adb: " + $script:adbPath)
if ($Serial) { $env:ANDROID_SERIAL = $Serial; Say ("  device: " + $Serial) }

# --- wait for boot -------------------------------------------------------
if ($TimeoutSec -gt 0) {
    Say "  waiting for Android (up to $TimeoutSec s)..."
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    $booted = $false
    while ((Get-Date) -lt $deadline) {
        $devices = (Invoke-Adb -Arguments @("devices")).Text
        if ($devices -match "(?m)^\S+\s+device\s*$") {
            $boot = (Sh "getprop sys.boot_completed").Trim()
            if ($boot -eq "1") { $booted = $true; break }
        }
        Start-Sleep -Seconds 5
    }
    if (-not $booted) {
        Fail "Android did not report sys.boot_completed=1 within $TimeoutSec s"
        Say ""
        Say "RESULT: FAIL ($($script:fail) failure(s), $($script:warn) warning(s))"
        exit 1
    }
}

$devices = (Invoke-Adb -Arguments @("devices")).Text
$readySerials = @()
foreach ($l in ($devices -split "`n")) { if ($l -match '^(\S+)\s+device\s*$') { $readySerials += $Matches[1] } }
if ($readySerials.Count -eq 0) {
    Fail "no adb device (unauthorized or disconnected)"
    Say ""
    Say "RESULT: FAIL ($($script:fail) failure(s), $($script:warn) warning(s))"
    exit 1
}
if (-not $Serial -and $readySerials.Count -gt 1) {
    Fail ("multiple adb devices (" + ($readySerials -join ", ") + "); pass -Serial <serial>")
    Say ""
    Say "RESULT: FAIL ($($script:fail) failure(s), $($script:warn) warning(s))"
    exit 1
}
Pass "adb device connected"

# --- identity ------------------------------------------------------------
$model = (Sh "getprop ro.product.device").Trim()
$hw = (Sh "getprop ro.hardware").Trim()
$sdk = (Sh "getprop ro.build.version.sdk").Trim()
$crdroid = (Sh "getprop ro.crdroid.build.version").Trim()

if ($model -eq "LT4901") { Pass "model is LT4901" } else { Fail "model is '$model', expected LT4901" }
if ($hw -eq "mt8786") { Pass "hardware is mt8786" } else { Warn "hardware is '$hw', expected mt8786" }
if ($sdk -eq "36") { Pass "Android SDK is 36" } else { Warn "Android SDK is '$sdk', expected 36 (crDroid 12.12)" }
if ($crdroid -eq "12.12") { Pass "crDroid build is 12.12" } else { Warn "crDroid build is '$crdroid', expected 12.12" }

# --- boot state ----------------------------------------------------------
$boot = (Sh "getprop sys.boot_completed").Trim()
if ($boot -eq "1") { Pass "sys.boot_completed=1" } else { Fail "sys.boot_completed='$boot'" }

# --- metadata mount (the critical fix) -----------------------------------
$mounts = Sh "mount"
$metaLine = @($mounts -split "`n" | Where-Object { $_ -match "\s+on\s+/metadata\s+type\s+" }) -join "`n"
if (-not $metaLine) {
    Fail "/metadata is not mounted"
} elseif ($metaLine -match "\s+on\s+/metadata\s+type\s+tmpfs") {
    Fail "/metadata is tmpfs - the boot-loop fix is NOT active"
    Say ("         " + $metaLine)
} elseif ($metaLine -match "^\S+\s+on\s+/metadata\s+type\s+f2fs") {
    Pass "/metadata is a real block device with f2fs"
    Say ("         " + $metaLine)
} else {
    Fail "/metadata is mounted but not as expected"
    Say ("         " + $metaLine)
}

# --- /data mount ---------------------------------------------------------
$dataLine = @($mounts -split "`n" | Where-Object { $_ -match "\s+on\s+/data\s+type\s+" }) -join "`n"
if ($dataLine -match "^\S+\s+on\s+/data\s+type\s+f2fs") {
    Pass "/data is mounted with f2fs"
    Say ("         " + $dataLine)
} else {
    Fail "/data is not mounted as f2fs"
    if ($dataLine) { Say ("         " + $dataLine) }
}

# --- encryption ----------------------------------------------------------
$cryptoState = (Sh "getprop ro.crypto.state").Trim()
$cryptoType = (Sh "getprop ro.crypto.type").Trim()
if ($cryptoState -eq "encrypted") { Pass "ro.crypto.state=encrypted" } else { Warn "ro.crypto.state='$cryptoState'" }
if ($cryptoType -match "file") { Pass "ro.crypto.type=$cryptoType" } else { Warn "ro.crypto.type='$cryptoType'" }

# --- MDM / device owner --------------------------------------------------
$mpPath = (Sh "pm path com.android.managedprovisioning").Trim()
if (-not $mpPath) { Pass "ManagedProvisioning package is absent" } else { Fail "ManagedProvisioning is still installed: $mpPath" }

$ownersRaw = Sh "dpm list-owners"
$owners = @($ownersRaw -split "`n" | Where-Object {
    $_.Trim() -ne "" -and
    $_ -notmatch "^No device owner" -and
    $_ -notmatch "^No owners"
})
if ($owners.Count -eq 0) { Pass "no device owner" } else { Fail ("device owner present: " + ($owners -join "; ")) }

$pkgOut = Sh "pm list packages"
$badPkgs = @($pkgOut -split "`n" | Where-Object {
    $_ -match "(?i)halo|managedprovisioning|androidmanagement"
})
if ($badPkgs.Count -eq 0) { Pass "no MDM/Halo/ManagedProvisioning packages" } else { Fail ("MDM-like packages: " + ($badPkgs -join "; ")) }

# --- hosts blocks --------------------------------------------------------
$hosts = Sh "cat /system/etc/hosts"
$hostsOk = $true
foreach ($hostName in @("zero-touch.googleapis.com", "deviceprovisioning.googleapis.com", "androidmanagement.googleapis.com")) {
    if ($hosts -notmatch [regex]::Escape($hostName)) {
        $hostsOk = $false
        Fail "hosts is missing $hostName"
    }
}
if ($hostsOk) { Pass "zero-touch hosts blocks present" }

# --- verified boot -------------------------------------------------------
$verity = (Sh "getprop ro.boot.veritymode").Trim()
$vbState = (Sh "getprop ro.boot.verifiedbootstate").Trim()
if ($verity -eq "enforcing") { Pass "ro.boot.veritymode=enforcing" } else { Fail "ro.boot.veritymode='$verity', expected enforcing" }
if ($vbState -eq "green") {
    Pass "ro.boot.verifiedbootstate=green"
} elseif ($vbState -eq "orange") {
    Warn "ro.boot.verifiedbootstate=orange (normal on an unlocked bootloader; not fatal)"
} else {
    Warn "ro.boot.verifiedbootstate='$vbState'"
}

# --- Bluetooth audio policy (sysbta) -------------------------------------
$apmDump = Sh "dumpsys media.audio_policy"
if ($apmDump -match "Config source:\s*(?<src>[^\r\n]*audio_policy_configuration[^\s]*\.xml)") {
    Pass ("audio policy loaded from XML: " + $Matches['src'])
} elseif ($apmDump -match "Config source:\s*AIDL HAL") {
    Fail "audio policy still comes from the AIDL HAL - the audioserver patch is missing (Bluetooth audio will play on the speaker)"
} elseif ($apmDump -match "Config source:\s*(?<src>[^\r\n]+)") {
    Warn ("audio policy config source is '" + $Matches['src'].Trim() + "', expected the XML config")
} else {
    Warn "could not read the audio policy config source from dumpsys"
}
if ($apmDump -match "BT A2DP Out") {
    Pass "audio policy exposes the BT A2DP ports"
} else {
    Fail "audio policy has no BT A2DP ports"
}

# The persisted sysbta property is corrected by a late trigger; verify it is
# present on the flashed system (a dirty /data from a stock boot re-poisons it).
$rc = Sh "cat /system/etc/init/disable-sysbta.rc"
if ($rc -match "on property:persist\.bluetooth\.system_audio_hal\.enabled=true" -and
    $rc -match "setprop persist\.bluetooth\.system_audio_hal\.enabled false") {
    Pass "disable-sysbta.rc has the late property trigger"
} else {
    Fail "disable-sysbta.rc is missing the late trigger - a persisted sysbta=true would win every boot"
}
# /system/build.prop is mode 0600 root on this image, so the adb shell user
# cannot read it; the build.prop default is only belt-and-braces anyway (an
# unset or non-"true" value already selects the vendor provider). Check that
# the vendor factory is actually registered instead.
$providers = Sh "service list | grep -i 'IBluetoothAudioProviderFactory/default'"
if ($providers -match "IBluetoothAudioProviderFactory/default") {
    Pass "vendor BT audio provider factory (/default) is registered"
} else {
    Fail "vendor BT audio provider factory (/default) is NOT registered"
}

# --- summary -------------------------------------------------------------
Say ""
if ($script:fail -gt 0) {
    Say "RESULT: FAIL ($($script:fail) failure(s), $($script:warn) warning(s))"
    Say "See docs/05-troubleshooting.md. Do not ignore a /metadata tmpfs failure."
    exit 1
}
Say "RESULT: PASS ($($script:warn) warning(s))"
Say "Next: normal reboot test, then cold boot test (docs/04-flash-and-verify.md)."
exit 0
