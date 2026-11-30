# Deploys filename-keyword seeds (FN-*) and IT-004 to the lab shares.
# Tests rules/filename_keywords.json in smb-scanner: multi-language terms,
# camelCase / multi-word matching, word-boundary false-positive bait, and
# excluded extensions (.xlsx/.docx/.pdf/.png/.zip) that are kept because
# of their name.
#
# Expectations live in smb-scanner/lab-seeds/manifest.yaml (v0.2).
#
# Run directly on FS01 as a Domain Admin. All values are fake.
#
# This file is pure ASCII on purpose: Windows PowerShell 5.1 reads BOM-less
# UTF-8 scripts as ANSI, so non-Latin filenames are built from char codes.

param(
    [string]$Target = "C:\Shares"
)

$ErrorActionPreference = "Stop"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Ensure-Parent([string]$Path) {
    $dir = [IO.Path]::GetDirectoryName($Path)
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -Path $dir -ItemType Directory -Force | Out-Null
    }
}

function Write-TextSeed([string]$Id, [string]$Path, [string]$Content) {
    Ensure-Parent $Path
    [IO.File]::WriteAllText($Path, $Content, $Utf8NoBom)
    Write-Host ("{0,-11} {1}" -f $Id, $Path) -ForegroundColor Green
}

# Office/PDF/image stand-ins: a zip-like header followed by NUL bytes and
# random data. The NUL bytes guarantee the scanner's binary check skips the
# content, so only the filename rule can fire.
function Write-BinarySeed([string]$Id, [string]$Path) {
    Ensure-Parent $Path
    $bytes = New-Object byte[] 4096
    (New-Object Random).NextBytes($bytes)
    $header = [byte[]](0x50, 0x4B, 0x03, 0x04, 0x00, 0x00, 0x00, 0x00)
    [Array]::Copy($header, $bytes, $header.Length)
    [IO.File]::WriteAllBytes($Path, $bytes)
    Write-Host ("{0,-11} {1}" -f $Id, $Path) -ForegroundColor Green
}

function From-Codes([int[]]$Codes) {
    -join ($Codes | ForEach-Object { [char]$_ })
}

Write-Host "Deploying filename seeds to $Target..." -ForegroundColor Cyan
Write-Host ""

# ---------- IT ----------
Write-Host "=== IT ===" -ForegroundColor Cyan

Write-BinarySeed "FN-001"  "$Target\IT\admin\passwords.xlsx"
Write-BinarySeed "FN-002"  "$Target\IT\backup\Kennwort_Backup.docx"

Write-TextSeed "FN-003" "$Target\IT\keys\id_rsa" (@"
-----BEGIN OPENSSH PRIVATE KEY-----
b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW
QyNTUxOQAAACBMQUJURVNUS0VZTk9UUkVBTEZBS0VGT1JTRUVEVEVTVElORwAAAJhMQUJU
RkFLRUtFWUZPUlRFU1RJTkdPTkxZTk9UQVJFQUxLRVlMQUJGQUtFS0VZRk9SVEVTVElORw==
-----END OPENSSH PRIVATE KEY-----
"@)

Write-TextSeed "FN-004" "$Target\IT\admin\dbPasswordList.txt" (@"
Moved to KeePass in 2023. Ask the IT team for vault access.
This file intentionally left empty.
"@)

Write-TextSeed "FN-008" "$Target\IT\db\prod.bak" (@"
-- schema-only backup of app_prod (no data, no credentials)
CREATE TABLE orders (id INT, created_at DATETIME);
CREATE TABLE customers (id INT, name VARCHAR(255));
"@)

Write-TextSeed "IT-004" "$Target\IT\scripts\webhook.js" (@'
// Legacy webhook relay - replace with managed secret
const express = require('express');
const API_KEY = "labwh_4f9c2b7e1a8d3f6c0b5e9a2d7c";
module.exports = { API_KEY };
'@)

# ---------- Public ----------
Write-Host ""
Write-Host "=== Public ===" -ForegroundColor Cyan

Write-BinarySeed "FN-005" "$Target\Public\Zugangsdaten VPN.pdf"

Write-TextSeed "FN-006" "$Target\Public\mot de passe wifi.txt" (@"
Le Wi-Fi invite est affiche a l'accueil.
Demandez au secretariat.
"@)

# FN-007a: "paroli" in Cyrillic (U+043F U+0430 U+0440 U+043E U+043B U+0438)
$ru = From-Codes @(0x043F, 0x0430, 0x0440, 0x043E, 0x043B, 0x0438)
Write-TextSeed "FN-007a" "$Target\Public\$ru.txt" "List moved to KeePass.`r`n"

# FN-007b: "mima" in Chinese (U+5BC6 U+7801)
$cn = From-Codes @(0x5BC6, 0x7801)
Write-TextSeed "FN-007b" "$Target\Public\$cn.txt" "List moved to KeePass.`r`n"

Write-BinarySeed "FN-ADV-001" "$Target\Public\design\login_page_mockup.png"

Write-TextSeed "FN-ADV-002" "$Target\Public\docs\tokenizer_notes.md" (@"
# Tokenizer notes
The tokenizer splits input on whitespace and punctuation.
See lexer.py for details.
"@)

Write-BinarySeed "FN-ADV-003" "$Target\Public\policies\password_policy.docx"

Write-TextSeed "FN-ADV-004" "$Target\Public\music\clavecin_scores.txt" (@"
Bach - Das Wohltemperierte Klavier, BWV 846-893
Couperin - Pieces de clavecin
"@)

# FN-GAP-001: 50 MB, over the scanner's 10 MB default cap.
$gap = "$Target\Public\exports\passwords_export.zip"
Ensure-Parent $gap
if (Test-Path -LiteralPath $gap) { Remove-Item -LiteralPath $gap -Force }
$null = fsutil file createnew $gap 52428800
Write-Host ("{0,-11} {1}" -f "FN-GAP-001", $gap) -ForegroundColor Green

Write-Host ""
Write-Host "Filename seed deployment complete (15 files)." -ForegroundColor Cyan
