# Deploys lab seed files to FS01 shares.
# Run from a Domain Admin context (your laptop's PowerShell connected via RDP/PSRemoting
# to FS01 works, OR run this directly on FS01).

param(
    [string]$Target = "\\FS01"
)

# Helper: write a file to a UNC path, creating parent dirs as needed
function Write-SeedFile {
    param(
        [string]$UncPath,
        [string]$Content
    )
    $dir = Split-Path $UncPath -Parent
    if (-not (Test-Path $dir)) {
        New-Item -Path $dir -ItemType Directory -Force | Out-Null
    }
    Set-Content -Path $UncPath -Value $Content -Encoding UTF8 -NoNewline
    Write-Host "  WROTE  $UncPath" -ForegroundColor Green
}

Write-Host "Deploying seed files to $Target..." -ForegroundColor Cyan
Write-Host ""

# ---------- PUBLIC ----------
Write-Host "=== Public ===" -ForegroundColor Cyan

Write-SeedFile -UncPath "$Target\Public\readme.md" -Content @"
# Project README
This is a public folder. No secrets here.
Contact: support@lab.local
"@

Write-SeedFile -UncPath "$Target\Public\docs\api-examples.md" -Content @"
# API Integration Examples
Example credentials from AWS documentation:
  aws_access_key_id = AKIAIOSFODNN7EXAMPLE
  aws_secret_access_key = wJalrXUtnnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY
Note: these are AWS's official example values, not real credentials.
"@

# ---------- IT ----------
Write-Host ""
Write-Host "=== IT ===" -ForegroundColor Cyan

Write-SeedFile -UncPath "$Target\IT\handover\notes.txt" -Content @"
Server handover notes - 2024-Q3

Main file server admin: 
  username: admin
  password: CorpLab2024!

Backup server: see other doc
"@

Write-SeedFile -UncPath "$Target\IT\scripts\deploy.ps1" -Content @'
# Legacy deploy script - DO NOT use in production
$cred = "admin:P@ssw0rd!"
$server = "internal-app-01.lab.local"
# TODO: move credentials to Vault
'@

Write-SeedFile -UncPath "$Target\IT\config\db-connection.xml" -Content @"
<?xml version="1.0"?>
<configuration>
  <connectionStrings>
    <add name="Main" connectionString="Server=sql01;User=app;Password=DbP@ss123;" />
  </connectionStrings>
</configuration>
"@

# ---------- DEV (svc_scanner denied) ----------
Write-Host ""
Write-Host "=== Dev (scanner should NOT see these) ===" -ForegroundColor Cyan

Write-SeedFile -UncPath "$Target\Dev\old_project\config.xml" -Content @"
<?xml version="1.0"?>
<config>
  <database>
    <user>app_user</user>
    <password>Welcome123!</password>
  </database>
</config>
"@

Write-SeedFile -UncPath "$Target\Dev\old_project\.env" -Content @"
DB_HOST=localhost
DB_USER=root
DB_PASSWORD=hunter2
API_KEY=sk_test_1234567890abcdef
DEBUG=true
"@

Write-SeedFile -UncPath "$Target\Dev\deploy\keys\server.pem" -Content @"
-----BEGIN RSA PRIVATE KEY-----
MIIEpAIBAAKCAQEA1234567890abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMN
OPQRSTUVWXYZ1234567890abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQ
RSTUVWXYZ0123456789FAKEKEYFORTESTINGONLYNOTAREALKEY0123456789ABCD
EFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789ABCDEF==
-----END RSA PRIVATE KEY-----
"@

# ---------- HR (svc_scanner denied) ----------
Write-Host ""
Write-Host "=== HR (scanner should NOT see these) ===" -ForegroundColor Cyan

Write-SeedFile -UncPath "$Target\HR\archive\old_email_dump.txt" -Content @"
From: it@lab.local
To: hr@lab.local
Subject: AWS access for HR reports

Here are the credentials for the reporting bucket:
  Access Key: AKIAZZZ7FAKEKEY12345
  Secret:     fakeFAKEfakeFAKEfakeFAKEfakeFAKEfakeFA12

Please keep these secure.
"@

# ---------- BACKUP (hidden, admins only) ----------
Write-Host ""
Write-Host "=== Backup`$ (hidden share) ===" -ForegroundColor Cyan

Write-SeedFile -UncPath "$Target\Backup`$\dump.sql" -Content @"
-- MySQL dump 10.13  Distrib 8.0.34
-- Host: prod-db-01.lab.local    Database: app_prod
-- ------------------------------------------------------

-- Connection parameters used:
-- CONNECT TO mysql://backupuser:B@ckup2023!@prod-db-01.lab.local:3306/app_prod

CREATE TABLE users (id INT, email VARCHAR(255));
"@

Write-Host ""
Write-Host "Deployment complete." -ForegroundColor Green