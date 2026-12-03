# build-hardened-image.ps1 - run the Linux image builder from Windows via WSL.
#
# Usage:
#   .\scripts\build-hardened-image.ps1 -Source .\os\crDroid-...img -Output .\os\crDroid-clean.img
#   .\scripts\build-hardened-image.ps1 -Source ... -Output ... -Force
#   .\scripts\build-hardened-image.ps1 -Source ... -Output ... -DryRun
#
# This wrapper only converts paths and calls scripts/build-hardened-image.sh
# inside WSL. The real work (debugfs, e2fsck, AVB tail) is in the shell script.

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Source,

    [Parameter(Mandatory = $true)]
    [string]$Output,

    [string]$WslDistro = "Alpine",

    [switch]$Force,

    # Print the WSL command instead of running it.
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

function Say([string]$text) { Write-Host $text }
function Ok([string]$text) { Write-Host ("  [OK] " + $text) -ForegroundColor Green }
function Warn([string]$text) { Write-Host ("  [WARN] " + $text) -ForegroundColor Yellow }

function To-WslPath([string]$Path) {
    $out = (& wsl -d $WslDistro -e wslpath -a $Path 2>&1) -join ""
    if ($LASTEXITCODE -ne 0 -or -not $out.Trim()) {
        throw "could not convert to a WSL path: $Path"
    }
    return $out.Trim()
}

$repo = Split-Path $PSScriptRoot -Parent
$scriptPath = Join-Path $repo "scripts\build-hardened-image.sh"
if (-not (Test-Path $scriptPath)) { throw "builder not found: $scriptPath" }
if (-not (Test-Path $Source)) { throw "source image not found: $Source" }

$srcFull = (Resolve-Path $Source).Path
if ([IO.Path]::IsPathRooted($Output)) {
    $outFull = [IO.Path]::GetFullPath($Output)
} else {
    $outFull = [IO.Path]::GetFullPath((Join-Path (Get-Location).Path $Output))
}
$outDir = Split-Path $outFull -Parent
if ($outDir) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }

$srcWsl = To-WslPath $srcFull
$outWsl = To-WslPath $outFull
$scriptWsl = To-WslPath $scriptPath

$wslArgs = @("-d", $WslDistro, "-e", "sh", $scriptWsl, $srcWsl, $outWsl)
if ($Force) { $wslArgs += "-f" }

if ($DryRun) {
    Say ("wsl " + ($wslArgs -join " "))
    exit 0
}

Say "=== build hardened image ==="
Say ("  WSL distro: " + $WslDistro)
Say ("  source:     " + $srcFull)
Say ("  output:     " + $outFull)
Say "  this takes about 5-7 minutes on /mnt/c..."

& wsl @wslArgs
if ($LASTEXITCODE -ne 0) { throw "image build failed (exit $LASTEXITCODE)" }
if (-not (Test-Path $outFull)) { throw "build did not produce $outFull" }

$size = (Get-Item $outFull).Length
if ($size -ne 3230326784) {
    Warn "output size is $size bytes, expected 3,230,326,784"
} else {
    Ok "output size is 3,230,326,784 bytes"
}
Ok "hardened image: $outFull"
Say "Next: verify the patches (docs/03, section 3), then flash."
