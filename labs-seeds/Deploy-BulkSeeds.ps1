# Deploys the bulk seed set (~700 seed files hidden among ~50,000 filler files)
# to the IT and Public shares, under a bulk\ folder in each.
#
# The zip is built on a dev machine with smb-scanner's generator:
#     python lab-seeds/bulk/generate_bulk.py
# which writes out\bulk\bulk_seeds.zip and lab-seeds\bulk_manifest.yaml.
# Copy the zip to FS01, then run this script there as a Domain Admin:
#     .\Deploy-BulkSeeds.ps1 -ZipPath C:\Temp\bulk_seeds.zip
# Remove the bulk set again (leaves all other seeds alone):
#     .\Deploy-BulkSeeds.ps1 -Remove
#
# All secret values in the set are random and fake.

param(
    [string]$ZipPath,
    [string]$Target = "C:\Shares",
    [switch]$Remove
)

$ErrorActionPreference = "Stop"
$bulkDirs = @("$Target\IT\bulk", "$Target\Public\bulk")

# Re-deploys must not mix old and new files, so the bulk folders are always
# cleared first. Nothing outside them is touched.
foreach ($dir in $bulkDirs) {
    if (Test-Path -LiteralPath $dir) {
        Write-Host "Removing $dir ..." -ForegroundColor Yellow
        Remove-Item -LiteralPath $dir -Recurse -Force
    }
}

if ($Remove) {
    Write-Host "Bulk seed set removed." -ForegroundColor Cyan
    return
}

if (-not $ZipPath) {
    throw "Pass -ZipPath <path to bulk_seeds.zip>, or -Remove to delete the bulk set."
}
if (-not (Test-Path -LiteralPath $ZipPath)) {
    throw "Zip not found: $ZipPath"
}
foreach ($share in "IT", "Public") {
    if (-not (Test-Path -LiteralPath "$Target\$share")) {
        throw "Share folder missing: $Target\$share (run Deploy-Seeds.ps1 first?)"
    }
}

Write-Host "Extracting $ZipPath to $Target ..." -ForegroundColor Cyan
Add-Type -AssemblyName System.IO.Compression.FileSystem
$sw = [Diagnostics.Stopwatch]::StartNew()
# The zip root holds IT\ and Public\, so it extracts straight into the share
# folders. File timestamps (spread over 2006-2025) come from the zip.
[IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path -LiteralPath $ZipPath).Path, $Target)
$sw.Stop()

foreach ($dir in $bulkDirs) {
    $n = (Get-ChildItem -LiteralPath $dir -Recurse -File | Measure-Object).Count
    Write-Host ("  {0,-30} {1,6} files" -f $dir, $n) -ForegroundColor Green
}
Write-Host ("Bulk seed deployment complete in {0:N0}s." -f $sw.Elapsed.TotalSeconds) -ForegroundColor Cyan
Write-Host "Validate with: python tests/validate_against_manifest.py --manifest lab-seeds/manifest.yaml --manifest lab-seeds/bulk_manifest.yaml --failures-only"
