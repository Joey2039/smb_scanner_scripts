# SMB Share Secret Scanner — Lab Roadmap, Phases 1-5

Lab setup roadmap for the Wahlpflichtmodul project. Builds a realistic Active Directory environment with file shares on Unraid to develop and test the scanner against.

**Result after Phase 5:**
- Isolated lab network reachable from your laptop via WireGuard
- Active Directory domain `lab.local` with realistic OU structure, service accounts, and groups
- File server with five SMB shares carrying varied permissions
- Seeded test data — fake-but-realistic secrets across the shares
- Snapshots at every major milestone
- A reproducible deployment script for the seed data

---

## Phase 1 — Unraid preparation

Goal: Unraid is ready to host the lab, with the right ISOs, network, and storage.

### Step 1.1 — Verify virtualization is enabled

In the Unraid web UI, go to **Settings → VM Manager**. Check **Enable VMs** is set to **Yes**. If greyed out, enable **VT-x** (Intel) or **AMD-V / SVM** (AMD) in your motherboard BIOS first.

Verify defaults:
- **Default VM storage path:** `/mnt/user/domains/`
- **Default ISO storage path:** `/mnt/user/isos/`
- **Default Network:** `br0` for now

✅ **Checkpoint:** VM Manager shows "Enable VMs: Yes" without errors.

### Step 1.2 — Confirm required shares exist

In Shares tab, confirm `isos` and `domains` exist. If missing, create them. Put `domains` on your fastest storage (SSD/cache pool).

### Step 1.3 — Check resources

You need roughly: 12 GB free RAM for the lab (DC 4 GB + FS01 4 GB + headroom), a few CPU cores, ~150 GB free disk space.

### Step 1.4 — Network for the lab

Two practical options:

**Option B — VLAN (recommended):** Settings → Network Settings → Enable VLANs on eth0 → add VLAN ID 10 → creates `br0.10` bridge. Lab traffic isolated from home LAN.

**Option C — Plain br0 (fallback):** Just put lab VMs on `br0` directly. Works fine for a single-developer lab; less isolated.

> Practical note: VLAN bridge issues on some Unraid setups can eat hours. If `br0.10` doesn't forward traffic between VMs cleanly within 15 minutes of debugging, fall back to `br0`. The project doesn't need true isolation; it needs to work.

### Step 1.5 — Download ISOs

- **Windows Server 2022 Evaluation ISO** from Microsoft Evaluation Center (~5 GB, 180-day eval, rearmable)
- **VirtIO drivers ISO** (`virtio-win.iso`) from `fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/` (~700 MB) — required so Windows setup sees the virtual disk

### Step 1.6 — Upload ISOs to Unraid

Drop both into `/mnt/user/isos/` via SMB (`\\TOWER\isos`) or wget from Unraid's web terminal.

✅ **Checkpoint:** `ls /mnt/user/isos/` shows both ISOs.

### Step 1.7 — IP and naming plan

Document these before installing anything:

| Item | Value |
|---|---|
| Domain | `lab.local` |
| NetBIOS | `LAB` |
| DC01 | `10.10.10.10` |
| FS01 | `10.10.10.20` |
| Subnet | `10.10.10.0/24` |
| Scan account | `LAB\svc_scanner` |
| Test user | `LAB\testuser` |

Pick passwords now and save them somewhere private. Domain controllers must have static IPs — never DHCP.

### End of Phase 1

- ✅ VMs enabled in Unraid
- ✅ Network bridge ready (br0.10 or br0)
- ✅ Both ISOs in `/mnt/user/isos/`
- ✅ IP plan documented

---

## Phase 2 — Creating DC01

Goal: a clean Windows Server 2022 install at `10.10.10.10`, ready to be promoted to a domain controller.

### Step 2.1 — Create the VM in Unraid

VMs tab → Add VM → Windows Server template. Settings:

| Field | Value |
|---|---|
| Name | `DC01` |
| CPU | 2 cores (avoid CPU 0) |
| Initial / Max Memory | `4096 M` (same value both fields) |
| Machine | Q35 (latest) |
| BIOS | OVMF (UEFI) |
| Hyper-V | Yes |
| OS Install ISO | `SERVER_EVAL_x64FRE_en-us.iso`, SATA bus |
| VirtIO Drivers ISO | `virtio-win.iso` |
| Primary vDisk | 60 GB, **VirtIO bus** |
| Graphics | VNC, QXL, keyboard `de` or `en-us` |
| Network Source | `br0.10` (or `br0`) |
| Network Model | virtio |

Click Create — VM is created but not started.

### Step 2.2 — Boot and install Windows

Start the VM, open VNC console. Press a key to boot from CD when prompted.

In setup:
1. Language, time, keyboard (match VM keyboard setting)
2. **Standard Evaluation (Desktop Experience)** — pick Desktop, not Core
3. Custom install
4. **Disk list is empty** → this is the VirtIO moment

### Step 2.3 — Load the VirtIO storage driver

Load driver → Browse → VirtIO CD → `viostor\2k22\amd64` → OK → select **Red Hat VirtIO SCSI controller** → Next.

The 60 GB disk appears. Optionally also load the NetKVM driver (same path, `NetKVM\2k22\amd64`) so networking works on first boot. Install proceeds (10-20 min, multiple auto-reboots).

### Step 2.4 — Set Administrator password

Use the **Domain Admin password** from your IP plan (it becomes the domain admin password during promotion).

### Step 2.5 — Install remaining VirtIO drivers

Log in, open File Explorer → VirtIO CD → run `virtio-win-gt-x64.msi` → installs network and other drivers + QEMU guest agent. Reboot.

### Step 2.6 — Set static IP

Network Connections → Ethernet adapter → Properties → IPv4 → Properties:
- IP: `10.10.10.10`
- Mask: `255.255.255.0`
- Gateway: `10.10.10.1`
- **DNS: `127.0.0.1`** (DC points to itself — will become DNS server after promotion)

### Step 2.7 — Rename to DC01

System → Rename this PC → `DC01` → reboot. Do **not** join a domain yet.

### Step 2.8 — Snapshot

Shut down DC01. In Unraid terminal:
```bash
mkdir -p /mnt/user/vm-snapshots
rsync -aS /mnt/user/domains/DC01/ /mnt/user/vm-snapshots/DC01-clean-install/
```

Start DC01 back up.

### End of Phase 2

- ✅ Windows Server 2022 installed with all VirtIO drivers
- ✅ Static IP, DNS pointing to self
- ✅ Renamed to DC01
- ✅ Clean snapshot

---

## Phase 3 — Promoting DC01 to a Domain Controller

Goal: working Active Directory domain `lab.local` with realistic OU structure, scan account, test user, and groups.

### Step 3.1 — Install AD DS role

Server Manager → Manage → Add Roles and Features → next through to **Server Roles** → check **Active Directory Domain Services** → accept dependencies → install (~2-3 minutes).

### Step 3.2 — Promote to Domain Controller

Click the yellow "Promote this server to a domain controller" link.

Wizard:
- **Add a new forest** → Root domain: `lab.local`
- Functional level: Windows Server 2016 (default)
- Keep DNS Server and Global Catalog ticked
- **DSRM password:** from your IP plan
- DNS Options: ignore the "delegation cannot be created" warning
- NetBIOS: `LAB`
- Paths: defaults
- → Install. Server reboots.

### Step 3.3 — Log in and verify

Log in as `LAB\Administrator`. In PowerShell:
```powershell
echo $env:USERDNSDOMAIN              # → LAB.LOCAL
nslookup dc01.lab.local              # → 10.10.10.10
dcdiag /test:connectivity            # → passes
```

**Common gotcha:** If `nslookup` times out but `nslookup dc01.lab.local 127.0.0.1` works, IPv6 `::1` is being tried first and stalling. Fix: clear IPv6 DNS:
```powershell
Set-DnsClientServerAddress -InterfaceAlias "Ethernet" -ServerAddresses ("127.0.0.1")
```

### Step 3.4 — Create OU structure

```powershell
$Domain = "DC=lab,DC=local"

New-ADOrganizationalUnit -Name "Servers"          -Path $Domain -ProtectedFromAccidentalDeletion $true
New-ADOrganizationalUnit -Name "Workstations"     -Path $Domain -ProtectedFromAccidentalDeletion $true
New-ADOrganizationalUnit -Name "ServiceAccounts"  -Path $Domain -ProtectedFromAccidentalDeletion $true
New-ADOrganizationalUnit -Name "LabUsers"         -Path $Domain -ProtectedFromAccidentalDeletion $true
New-ADOrganizationalUnit -Name "Groups"           -Path $Domain -ProtectedFromAccidentalDeletion $true

New-ADOrganizationalUnit -Name "FileServers" -Path "OU=Servers,$Domain" -ProtectedFromAccidentalDeletion $true
New-ADOrganizationalUnit -Name "AppServers"  -Path "OU=Servers,$Domain" -ProtectedFromAccidentalDeletion $true
```

> Note: use `LabUsers` (not `Users`) at the root — there's a built-in `CN=Users` container that conflicts.

### Step 3.5 — Create scan service account

```powershell
$ScanPassword = Read-Host "Enter password for svc_scanner" -AsSecureString
New-ADUser -Name "svc_scanner" -SamAccountName "svc_scanner" `
  -UserPrincipalName "svc_scanner@lab.local" `
  -Path "OU=ServiceAccounts,DC=lab,DC=local" `
  -AccountPassword $ScanPassword -Enabled $true `
  -PasswordNeverExpires $true -CannotChangePassword $true
```

### Step 3.6 — Create test user

```powershell
$TestPassword = Read-Host "Enter password for testuser" -AsSecureString
New-ADUser -Name "testuser" -SamAccountName "testuser" `
  -UserPrincipalName "testuser@lab.local" `
  -Path "OU=LabUsers,DC=lab,DC=local" `
  -AccountPassword $TestPassword -Enabled $true
```

### Step 3.7 — Create groups

```powershell
$GroupsOU = "OU=Groups,DC=lab,DC=local"
New-ADGroup -Name "HR_Read"    -GroupScope Global -GroupCategory Security -Path $GroupsOU
New-ADGroup -Name "IT_Read"    -GroupScope Global -GroupCategory Security -Path $GroupsOU
New-ADGroup -Name "Dev_Read"   -GroupScope Global -GroupCategory Security -Path $GroupsOU
New-ADGroup -Name "Dev_Write"  -GroupScope Global -GroupCategory Security -Path $GroupsOU

Add-ADGroupMember -Identity "Dev_Read" -Members "testuser"
Add-ADGroupMember -Identity "IT_Read"  -Members "testuser"
```

### Step 3.8 — Snapshot

Shut down DC01. In Unraid terminal:
```bash
rsync -aS /mnt/user/domains/DC01/ /mnt/user/vm-snapshots/DC01-domain-created/
```

### End of Phase 3

- ✅ AD DS + DNS running, forest `lab.local`
- ✅ OU structure: Servers/FileServers, Servers/AppServers, Workstations, ServiceAccounts, LabUsers, Groups
- ✅ Scan service account `svc_scanner`
- ✅ Test user `testuser` in HR_Read and IT_Read groups
- ✅ Snapshot of clean domain

---

## Phase 4 — Creating FS01 and configuring shares

Goal: domain-joined file server with five shares carrying realistic varied permissions.

### Step 4.1 — Create FS01 VM

Same procedure as DC01 in Phase 2.1, with:
- Name: `FS01`
- IP (to be set): `10.10.10.20`
- DNS (to be set): `10.10.10.10` ← **DC01**, not 127.0.0.1
- Everything else identical

### Step 4.2 — Install Windows

Same flow as Phase 2.2-2.5: load VirtIO storage driver, install Server 2022 Standard with Desktop Experience, install rest of VirtIO drivers, set local Administrator password.

### Step 4.3 — Static IP

In Network Connections:
- IP: `10.10.10.20`
- Mask: `255.255.255.0`
- Gateway: `10.10.10.1`
- **DNS: `10.10.10.10`** (FS01 asks DC01 for DNS)

Verify:
```cmd
ping 10.10.10.10
nslookup dc01.lab.local
```

**Common gotchas:**
- If ping returns "Destination host unreachable" from your own IP, FS01 has no route — check Network Source matches DC01's in Unraid VM settings.
- If you see ghost adapters (`Ethernet 2`, etc.) because you changed Network Source after install: open Device Manager → View → Show hidden devices → uninstall grayed-out adapters → reset IP cleanly.

### Step 4.4 — Rename to FS01

System → Rename this PC → `FS01` → reboot (don't join domain yet).

### Step 4.5 — Join the domain

System → Rename this PC → Change → **Domain:** `lab.local` → credentials: `LAB\Administrator` + password → reboot.

### Step 4.6 — Move FS01 into the right OU

**On DC01:**
```powershell
Get-ADComputer FS01 | Move-ADObject -TargetPath "OU=FileServers,OU=Servers,DC=lab,DC=local"
```

### Step 4.7 — Create share folders

**On FS01** (PowerShell as Admin):
```powershell
$ShareFolders = @("Public", "HR", "IT", "Dev", "Backup")
foreach ($f in $ShareFolders) {
    New-Item -Path "C:\Shares\$f" -ItemType Directory -Force | Out-Null
}
```

### Step 4.8 — Create SMB shares

```powershell
New-SmbShare -Name "Public" -Path "C:\Shares\Public" -ChangeAccess "Authenticated Users"
New-SmbShare -Name "HR"     -Path "C:\Shares\HR"     -ChangeAccess "LAB\HR_Read"
New-SmbShare -Name "IT"     -Path "C:\Shares\IT"     -ChangeAccess "LAB\IT_Read","LAB\svc_scanner"
New-SmbShare -Name "Dev"    -Path "C:\Shares\Dev"    -ChangeAccess "LAB\Dev_Read","LAB\Dev_Write"
New-SmbShare -Name "Backup$" -Path "C:\Shares\Backup" -FullAccess "LAB\Domain Admins"
```

The `$` suffix on `Backup$` makes it a hidden share — invisible to casual browsing but enumerable via SMB APIs (good edge case for the scanner).

### Step 4.9 — Set NTFS permissions

Use the `Set-NtfsAcl` helper function (full version in earlier chat / lab repo) to:
- Public → ReadAndExecute for Authenticated Users
- HR → ReadAndExecute for `LAB\HR_Read`
- IT → ReadAndExecute for `LAB\IT_Read` AND `LAB\svc_scanner`
- Dev → ReadAndExecute for Dev_Read, Modify for Dev_Write
- Backup → only Domain Admins

Critically: `svc_scanner` does **NOT** get access to HR, Dev, or Backup. That's the negative case for ACL testing.

> **UAC token filtering gotcha:** when self-testing as Administrator over SMB, the network token loses `BUILTIN\Administrators`. Add `LAB\Domain Admins` explicitly to share + NTFS permissions to avoid "Access Denied" on your own shares.

### Step 4.10 — Verify access patterns

Test as `svc_scanner` against all five shares — expected pattern:
- Public → OK
- HR → DENY
- IT → OK
- Dev → DENY
- Backup$ → DENY

### Step 4.11 — Snapshot

Shut down both VMs:
```bash
rsync -aS /mnt/user/domains/DC01/ /mnt/user/vm-snapshots/DC01-with-fs01-joined/
rsync -aS /mnt/user/domains/FS01/ /mnt/user/vm-snapshots/FS01-shares-created/
```

### End of Phase 4

- ✅ FS01 domain-joined, in correct OU
- ✅ Five shares with realistic varied permissions
- ✅ Verified scanner access pattern (2 OK, 3 DENY)
- ✅ Snapshot of both VMs

---

## Phase 4.5 — Laptop access via WireGuard (FRITZ!Box)

Inserted between Phase 4 and 5 once you need to develop from your laptop. Skip if working only inside the lab.

Setup:
1. Give Unraid an IP on the lab bridge: `10.10.10.1/24` on `br0.10` (persisted via `/boot/config/go`)
2. Enable IP forwarding on Unraid: `sysctl -w net.ipv4.ip_forward=1` (also persist in `go` file)
3. FRITZ!Box → Heimnetz → Static routing: add `10.10.10.0/24 → <Unraid home LAN IP>`
4. Edit WireGuard peer config on laptop: `AllowedIPs = 192.168.1.0/24, 10.10.10.0/24`
5. Default gateway on lab VMs: `10.10.10.1`
6. Enable RDP on FS01 and DC01; add `10.10.10.10 dc01.lab.local dc01` and `10.10.10.20 fs01.lab.local fs01` to laptop hosts file

Result: RDP and PSRemoting from laptop directly into lab.

---

## Phase 5 — Seed test data

Goal: deploy fake-but-realistic secret files to the shares, documented in a manifest.

### Step 5.1 — Build seed manifest

> 📍 **Where:** Your laptop, save as `lab-seeds/manifest.yaml`

Each entry documents one planted file: id, share, path, expected rule, severity, value, notes. Cover several detection categories (passwords in configs, API keys, private keys, connection strings) and place files across both accessible (Public, IT) and inaccessible (HR, Dev, Backup$) shares.

A negative control (no secrets) belongs in the manifest too — your scanner should produce zero findings on it.

### Step 5.2 — Deploy seeds script

> 📍 **Where:** Save as `lab-seeds/Deploy-Seeds.ps1`

PowerShell script that writes each seeded file to `\\FS01\<share>\<path>`, creating parent dirs as needed. Idempotent — safe to re-run after lab resets.

### Step 5.3 — Run the deployment

Run **on FS01** (RDP), or remotely from laptop via `Invoke-Command`. Verify:
```powershell
Get-ChildItem C:\Shares -Recurse -File | Measure-Object
```

### Step 5.4 — Adversarial test cases

> 📍 **Where:** Save as `lab-seeds/Deploy-Adversarial.ps1`, run on FS01

Six robustness tests:
- **ADV-001:** 50 MB empty file → tests size-limit handling
- **ADV-002:** 5 KB random bytes → tests binary detection
- **ADV-003:** Unicode filename → tests path handling (`Mitarbeiter_Bürozeiten_2024_naïve.txt`)
- **ADV-004:** >260 char path → tests long-path handling (needs `LongPathsEnabled` registry + `\\?\` prefix)
- **ADV-005:** Secret inside a code comment → tests context handling
- **ADV-006:** SHA-256 hashes that look like API keys → false-positive bait

> Long path setup on FS01:
> ```powershell
> Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' `
>   -Name LongPathsEnabled -Value 1 -Type DWord
> ```
> Then use `\\?\` prefix in path operations: `New-Item -Path "\\?\C:\Shares\..."`.

### Step 5.5 — Snapshot

```bash
rsync -aS /mnt/user/domains/FS01/ /mnt/user/vm-snapshots/FS01-with-seeds/
```

### End of Phase 5

- ✅ Seed manifest documenting every planted secret
- ✅ Deployment scripts in project repo (reproducible)
- ✅ 10-11 positive seeds, 6 adversarial cases
- ✅ Negative controls (no-secret files in Public)
- ✅ Snapshot of seeded state

---

## Summary of snapshots

After all five phases you should have:

```
/mnt/user/vm-snapshots/
├── DC01-clean-install/         # Phase 2 — bare Windows
├── DC01-domain-created/        # Phase 3 — domain set up, no members
├── DC01-with-fs01-joined/      # Phase 4 — full AD
├── FS01-shares-created/        # Phase 4 — shares + ACLs, empty
└── FS01-with-seeds/            # Phase 5 — fully seeded
```

This is your "rebuild the lab in 60 seconds" toolkit. Critical for demo day.

---

## Common reset workflow

When the lab gets into a weird state during dev:

```bash
# On Unraid
virsh destroy FS01
rm -rf /mnt/user/domains/FS01
cp -a /mnt/user/vm-snapshots/FS01-with-seeds /mnt/user/domains/FS01
virsh start FS01
```

Same pattern for DC01. The Phase 5 snapshot (`FS01-with-seeds`) is your demo state. The Phase 4 snapshot is good when you want to re-test seeding scripts.

---

## Next: Phases 6-9

See `lab-roadmap-phases-6-to-9.md` for scanner development, validation, and submission deliverables.

---

*End of roadmap, Phases 1-5. Built incrementally in chat with debugging at each stage; this document is a condensed reference for re-runs or for your written submission's lab chapter.*
