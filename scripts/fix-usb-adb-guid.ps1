<#
  Elevated fix: register the Android ADB interface GUID on the tablet's WinUSB node.
  Must run as Administrator (launched via Start-Process -Verb RunAs).
  Reversible: the added GUID can be removed from DeviceInterfaceGUIDs at any time.

  Works on any LAVA LT4901. The device serial is auto-detected; pass -Serial when
  more than one MediaTek Android composite (VID_0E8D&PID_201C) is connected.
#>

param(
    [string]$Serial = ""
)

$ErrorActionPreference = 'Continue'
$log = Join-Path $PSScriptRoot 'usb-fix.log'
if (Test-Path $log) { Remove-Item $log -Force }

function Log($m) {
    $line = "{0}  {1}" -f (Get-Date -Format 'HH:mm:ss'), $m
    Write-Host $line
    Add-Content -Path $log -Value $line
}

$adbGuid = '{F72FE0D4-CBCB-407D-8814-9ED673D0DD6B}'

# --- find the MediaTek Android composite ---------------------------------
$candidates = @(Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object {
    $_.InstanceId -match '^USB\\VID_0E8D&PID_201C\\[^\\]+$'
})
$serials = @($candidates | ForEach-Object {
    if ($_.InstanceId -match '^USB\\VID_0E8D&PID_201C\\([^\\]+)$') { $Matches[1] }
} | Sort-Object -Unique)

if ($Serial) {
    if ($serials -notcontains $Serial) {
        Write-Host ("Device with serial '" + $Serial + "' not found. Detected: " + $(if ($serials.Count) { $serials -join ", " } else { "none" }) + ".") -ForegroundColor Red
        exit 1
    }
    $target = $Serial
} elseif ($serials.Count -eq 1) {
    $target = $serials[0]
} elseif ($serials.Count -eq 0) {
    Write-Host "No MediaTek Android composite (VID_0E8D&PID_201C) found." -ForegroundColor Red
    Write-Host "Connect the tablet, unlock it, and set the USB mode to File Transfer, then retry." -ForegroundColor Red
    exit 1
} else {
    Write-Host ("Multiple devices found: " + ($serials -join ", ") + ". Re-run with -Serial <serial>.") -ForegroundColor Red
    exit 1
}

$devId = "USB\VID_0E8D&PID_201C\$target"
$key   = "HKLM:\SYSTEM\CurrentControlSet\Enum\USB\VID_0E8D&PID_201C\$target\Device Parameters"

$adb = $null
if ($env:LOCALAPPDATA) {
    $p = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
    if (Test-Path $p) { $adb = $p }
}
if (-not $adb) {
    $c = Get-Command adb -ErrorAction SilentlyContinue
    if ($c) { $adb = $c.Source }
}

Log "=== USB ADB GUID fix started ==="
Log ("target serial: " + $target)
Log ("Admin: " + ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))

# 1. register the adb interface GUID alongside the existing one
try {
    $cur = (Get-ItemProperty -Path $key -Name DeviceInterfaceGUIDs -ErrorAction Stop).DeviceInterfaceGUIDs
    Log ("Existing GUIDs: " + ($cur -join ', '))
    if ($cur -notcontains $adbGuid) {
        $new = @($cur) + $adbGuid
        Set-ItemProperty -Path $key -Name DeviceInterfaceGUIDs -Value $new -Type MultiString -ErrorAction Stop
        Log "Added adb GUID: $adbGuid"
    } else {
        Log "adb GUID already present - nothing to add"
    }
    $check = (Get-ItemProperty -Path $key -Name DeviceInterfaceGUIDs).DeviceInterfaceGUIDs
    Log ("Now: " + ($check -join ', '))
} catch {
    Log "FATAL on registry write: $_"
}

# 2. cycle the device so WinUSB re-registers its interfaces
try {
    Log "Restarting device node..."
    Disable-PnpDevice -InstanceId $devId -Confirm:$false -ErrorAction Stop
    Start-Sleep -Seconds 3
    Enable-PnpDevice  -InstanceId $devId -Confirm:$false -ErrorAction Stop
    Log "Device cycled OK"
} catch {
    Log "Device cycle failed (replug the cable instead): $_"
}

# 3. verify
Start-Sleep -Seconds 4
if ($adb) {
    Log "--- adb restart ---"
    & $adb kill-server  *> $null
    & $adb start-server *> $null
    $out = & $adb devices -l 2>&1
    Log "--- adb devices ---"
    $out | ForEach-Object { Log ("  " + $_) }

    $has = ($out -join "`n") -match '\sdevice$'
    Log ("RESULT: " + $(if ($has) { 'CONNECTED' } else { 'NOT CONNECTED' }))
} else {
    Log "adb not found on PATH or in %LOCALAPPDATA%; skipped the adb restart/verify step"
}
Log "=== done ==="
