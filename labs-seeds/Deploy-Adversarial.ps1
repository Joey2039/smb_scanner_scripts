# Deploys adversarial test cases to lab shares.
# These test scanner robustness (size limits, binary handling, unicode,
# long paths, comment-hidden secrets, false-positive bait) — not just rule coverage.
#
# Run from any Domain Admin context with write access to \\FS01\Shares.

param(
    [string]$Target = "C:\Shares"
)

Write-Host "Deploying adversarial test cases to $Target..." -ForegroundColor Cyan
Write-Host ""

# === CASE 1: Large file ===
# Tests whether scanner respects size limits.
$bigPath = "$Target\Public\large_logfile.log"
$null = fsutil file createnew $bigPath 52428800   # 50 MB
Write-Host "ADV-001  Large file (50MB):  $bigPath" -ForegroundColor Green

# === CASE 2: Binary file with regex-matching bytes ===
# Random bytes will contain strings that match naive regex.
$binPath = "$Target\Public\suspicious.bin"
$random = New-Object byte[] 5000
(New-Object Random).NextBytes($random)
[IO.File]::WriteAllBytes($binPath, $random)
Write-Host "ADV-002  Binary file (5KB):  $binPath" -ForegroundColor Green

# === CASE 3: Unicode filename ===
$unicodePath = "$Target\Public\Mitarbeiter_Bürozeiten_2024_naïve.txt"
Set-Content -Path $unicodePath -Value "No secrets here, just unicode." -Encoding UTF8
Write-Host "ADV-003  Unicode path:       $unicodePath" -ForegroundColor Green

# === CASE 4: Deeply nested path (>260 chars) ===
try {
    $deepRoot = "$Target\Public\deep"
    $depth = "a" * 50
    $nested = "$deepRoot\$depth\$depth\$depth\$depth\$depth"
    
    # Use \\?\ prefix to bypass 260-char check (registry must have LongPathsEnabled=1)
    $nestedLong = "\\?\$nested"
    
    New-Item -Path $nestedLong -ItemType Directory -Force | Out-Null
    [IO.File]::WriteAllText("$nestedLong\hidden.txt", "password=DeepWaters42", [System.Text.Encoding]::UTF8)
    
    Write-Host "ADV-004  Long path:            $($nested.Length) chars" -ForegroundColor Green
} catch {
    Write-Host "ADV-004  FAILED: $($_.Exception.Message)" -ForegroundColor Red
}
# === CASE 5: Secret hidden in code comment ===
$commentPath = "$Target\IT\scripts\old_test.py"
$parent = Split-Path $commentPath -Parent
if (-not (Test-Path $parent)) { New-Item -Path $parent -ItemType Directory -Force | Out-Null }
Set-Content -Path $commentPath -Value @"
#!/usr/bin/env python
# Test script - last touched in 2019
# TODO: remove this old testing credential before commit
# AWS_KEY=AKIA9999OLDTESTKEY99 -- still works as of last check
import sys
"@ -Encoding UTF8
Write-Host "ADV-005  Comment-hidden:     $commentPath" -ForegroundColor Green

# === CASE 6: High-entropy false-positive bait ===
$entropyPath = "$Target\IT\data\hash_table.txt"
$parent = Split-Path $entropyPath -Parent
if (-not (Test-Path $parent)) { New-Item -Path $parent -ItemType Directory -Force | Out-Null }
Set-Content -Path $entropyPath -Value @"
# SHA-256 checksums of recent build artifacts
build-1.0.0.zip  e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
build-1.0.1.zip  6b86b273ff34fce19d6b804eff5a3f5747ada4eaa22f1d49c01e52ddb7875b4b
build-1.0.2.zip  d4735e3a265e16eee03f59718b9b5d03019c07d8b6c51f90da3a666eec13ab35
"@ -Encoding UTF8
Write-Host "ADV-006  Hash FP bait:       $entropyPath" -ForegroundColor Green

Write-Host ""
Write-Host "Adversarial deployment complete (6 cases)." -ForegroundColor Cyan