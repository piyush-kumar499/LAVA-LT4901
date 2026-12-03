# download-gsi.ps1 - download and verify the exact upstream crDroid GSI.
#
# Usage:
#   .\scripts\download-gsi.ps1
#   .\scripts\download-gsi.ps1 -Destination D:\gsi -Force
#
# Downloads the .img.xz from the tested GitHub release, verifies its SHA-256,
# decompresses it with xz inside WSL, and verifies the .img SHA-256.
# Safe to re-run: already-verified files are skipped.

[CmdletBinding()]
param(
    [string]$Destination = "",
    [string]$WslDistro = "Alpine",
    [switch]$Force
)

$ErrorActionPreference = "Stop"

function Say([string]$text) { Write-Host $text }
function Ok([string]$text) { Write-Host ("  [OK] " + $text) -ForegroundColor Green }
function Warn([string]$text) { Write-Host ("  [WARN] " + $text) -ForegroundColor Yellow }

function Get-Sha256([string]$Path) {
    return (Get-FileHash -Algorithm SHA256 -Path $Path).Hash.ToLower()
}

$repo = Split-Path $PSScriptRoot -Parent
if (-not $Destination) { $Destination = Join-Path $repo "os" }
$Destination = [IO.Path]::GetFullPath($Destination)
New-Item -ItemType Directory -Force -Path $Destination | Out-Null

$xzName = "crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img.xz"
$imgName = "crDroid-12.12-GSI_treble_arm64-ab-GAPPS-20260922.img"
$url = "https://github.com/Doze-off/crdroid_gsi_treble/releases/download/2026-09-22/$xzName"
$xzHash = "a47b6e8396967513cec2618336fa865912319e4d9dac22ca647ee6431661e20d"
$imgHash = "f38445897df359fb8be9695057451d72f3c2f827731bbc01b1b29a6390835a26"

$xzPath = Join-Path $Destination $xzName
$imgPath = Join-Path $Destination $imgName

Say "=== crDroid 12.12 GSI download ==="
Say ("  destination: " + $Destination)

$needDownload = $true
if ((Test-Path $xzPath) -and -not $Force) {
    $existing = Get-Sha256 $xzPath
    if ($existing -eq $xzHash) {
        Ok "existing .xz is present and verified"
        $needDownload = $false
    } else {
        Warn "existing .xz hash mismatch; downloading again"
    }
}

if ($needDownload) {
    $curl = (Get-Command curl.exe -ErrorAction SilentlyContinue).Source
    if (-not $curl) {
        throw "curl.exe not found. Windows 10+ includes it. Download manually:`n$url"
    }
    Say "  downloading 1.1 GB (this can take a while)..."
    & $curl -L --fail --retry 3 --output $xzPath $url
    if ($LASTEXITCODE -ne 0) { throw "download failed (curl exit $LASTEXITCODE)" }
}

$xzActual = Get-Sha256 $xzPath
if ($xzActual -ne $xzHash) {
    throw ("xz SHA-256 mismatch.`n  expected: $xzHash`n  actual:   $xzActual")
}
Ok "xz SHA-256 verified"

if ((Test-Path $imgPath) -and -not $Force) {
    $existing = Get-Sha256 $imgPath
    if ($existing -eq $imgHash) {
        Ok "existing .img is present and verified"
        Say ""
        Write-Output $imgPath
        exit 0
    }
    Warn "existing .img hash mismatch; decompressing again"
}

$xzCheck = (& wsl -d $WslDistro -e sh -c "command -v xz" 2>&1) -join "`n"
if ($LASTEXITCODE -ne 0 -or $xzCheck -notmatch "xz") {
    throw "xz not found in WSL distro '$WslDistro'. Run: wsl -d $WslDistro -e apk add xz"
}

$xzWsl = ((& wsl -d $WslDistro -e wslpath -a $xzPath 2>&1) -join "").Trim()
if ($LASTEXITCODE -ne 0 -or -not $xzWsl) { throw "could not convert path to WSL form: $xzPath" }

Say "  decompressing..."
& wsl -d $WslDistro -e sh -c "xz -dkf '$xzWsl'"
if ($LASTEXITCODE -ne 0) { throw "xz decompression failed" }
if (-not (Test-Path $imgPath)) { throw "xz did not produce $imgPath" }

$imgActual = Get-Sha256 $imgPath
if ($imgActual -ne $imgHash) {
    throw ("img SHA-256 mismatch.`n  expected: $imgHash`n  actual:   $imgActual")
}
Ok "img SHA-256 verified"

Say ""
Write-Output $imgPath
