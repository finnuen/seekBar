# =============================================================================
#  seekBar - build
#
#  Produces, in build/:
#    seekBar_v<version>.zip   the extension folder, zipped for Load unpacked
#    seekBar/                 the same files, unpacked, overwritten every build
#                             (point Load unpacked straight at it)
#
#  The zip's root is a folder named seekBar, so unzipping it leaves something
#  to point Load unpacked at instead of loose files. Entry names use forward
#  slashes; CreateFromDirectory would write backslashes on Windows.
#
#  Usage:
#    powershell -ExecutionPolicy Bypass -File tools\build.ps1
#    powershell -ExecutionPolicy Bypass -File tools\build.ps1 -SkipIcons
# =============================================================================

[CmdletBinding()]
param(
    [switch] $SkipIcons
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptDirectory = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot     = Split-Path -Parent $scriptDirectory
$extensionDir    = Join-Path $projectRoot 'extension'
$buildDir        = Join-Path $projectRoot 'build'

function Remove-ToRecycleBin {
    param([string] $Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    Add-Type -AssemblyName Microsoft.VisualBasic
    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
        $Path, 'OnlyErrorDialogs', 'SendToRecycleBin')
}

$manifest = Get-Content (Join-Path $extensionDir 'manifest.json') -Raw | ConvertFrom-Json
$version  = $manifest.version
if (-not $version) { throw 'extension\manifest.json has no version' }

if (-not $SkipIcons) {
    & (Join-Path $scriptDirectory 'make-icon.ps1')
}

New-Item -ItemType Directory -Force -Path $buildDir | Out-Null
$zipPath = Join-Path $buildDir "seekBar_v$version.zip"

# --- the zip -----------------------------------------------------------------
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

Remove-ToRecycleBin $zipPath
$zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    $files = Get-ChildItem -LiteralPath $extensionDir -Recurse -File | Sort-Object FullName
    foreach ($file in $files) {
        $relative = $file.FullName.Substring($extensionDir.Length + 1).Replace('\', '/')
        $entry = $zip.CreateEntry("seekBar/$relative", [System.IO.Compression.CompressionLevel]::Optimal)
        $entry.LastWriteTime = $file.LastWriteTime
        $stream = $entry.Open()
        try {
            $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
            $stream.Write($bytes, 0, $bytes.Length)
        } finally {
            $stream.Dispose()
        }
    }
} finally {
    $zip.Dispose()
}

$zipCheck = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
try {
    $names = $zipCheck.Entries | ForEach-Object { $_.FullName }
} finally {
    $zipCheck.Dispose()
}
if ($names | Where-Object { $_ -match '\\' }) {
    throw 'zip contains backslash entry names'
}
$sourceCount = (Get-ChildItem -LiteralPath $extensionDir -Recurse -File).Count
if ($names.Count -ne $sourceCount) {
    throw "zip holds $($names.Count) files, extension has $sourceCount"
}

# --- the unpacked copy --------------------------------------------------------
# build/seekBar mirrors extension/ so the folder can be pointed at with Load
# unpacked without unzipping anything. It is overwritten on every build, and a
# file that no longer exists in extension/ is dropped - to the Recycle Bin, like
# anything this project deletes.
$unpackedDir = Join-Path $buildDir 'seekBar'
New-Item -ItemType Directory -Force -Path $unpackedDir | Out-Null
Copy-Item (Join-Path $extensionDir '*') $unpackedDir -Recurse -Force
$unpackedRoot = (Resolve-Path -LiteralPath $unpackedDir).Path
foreach ($file in Get-ChildItem -LiteralPath $unpackedDir -Recurse -File) {
    $relative = $file.FullName.Substring($unpackedRoot.Length + 1)
    if (-not (Test-Path -LiteralPath (Join-Path $extensionDir $relative))) {
        Remove-ToRecycleBin -Path $file.FullName
    }
}
$unpackedCount = (Get-ChildItem -LiteralPath $unpackedDir -Recurse -File).Count
if ($unpackedCount -ne $sourceCount) {
    throw "unpacked copy holds $unpackedCount files, extension has $sourceCount"
}

# --- report ------------------------------------------------------------------
$zipSize = (Get-Item -LiteralPath $zipPath).Length
Write-Host ("Zip  {0}  ({1:N0} bytes, {2} files)" -f $zipPath, $zipSize, $names.Count)
Write-Host ("Dir  {0}  ({1} files, overwritten)" -f $unpackedDir, $unpackedCount)
