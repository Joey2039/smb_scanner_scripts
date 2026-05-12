# SMB Share Secret Scanner — Lab Roadmap, Phases 6-9

Continuation of the lab setup roadmap for the Wahlpflichtmodul project.

**Prerequisites — Phases 1-5 complete:**
- Unraid prepped, ISOs ready, lab IP/naming plan documented
- DC01 (`10.10.10.10`) running, promoted to DC of `lab.local`
- AD populated with OUs, `svc_scanner` service account, `testuser`, share permission groups
- FS01 (`10.10.10.20`) domain-joined, in `OU=FileServers,OU=Servers`
- Five SMB shares (`Public`, `HR`, `IT`, `Dev`, `Backup$`) with realistic varied permissions
- Seed manifest + deployment scripts (`Deploy-Seeds.ps1`, `Deploy-Adversarial.ps1`) committed
- Seeded files deployed: ~16 files mixing positive secrets, adversarial cases, negative controls
- WireGuard routing from laptop into lab subnet works
- Snapshots taken at key stages

---

## Phase 6 — Scanner development environment

Goal: a dev box (your laptop or a dedicated dev VM) that can talk to AD and SMB on the lab, plus a clean Python project layout to start building the scanner.

### Step 6.1 — Pick where the scanner runs

Three reasonable options:

| Option | Pros | Cons |
|---|---|---|
| **Laptop directly** | Fast iteration, your normal tools | Needs WireGuard up to reach lab; mixes lab + personal env |
| **Dedicated dev VM on Unraid (DEVBOX)** | Clean isolation, "production-like" | Extra VM to maintain |
| **Inside FS01** | Zero networking issues | Pollutes the target server (don't do this) |

> 📍 **Recommendation:** Start on your **laptop**. You already have RDP, PSRemoting, and ping into the lab. If later you want a "demo dev VM" for reproducibility, spin up Debian 12 on Unraid as `DEVBOX` at `10.10.10.100`.

### Step 6.2 — Project layout

> 📍 **Where:** Your laptop, in your project folder

Create this structure:

```
smb-scanner/
├── README.md
├── pyproject.toml
├── requirements.txt
├── .gitignore
├── scanner/
│   ├── __init__.py
│   ├── cli.py
│   ├── config.py
│   ├── discovery.py      # AD host discovery
│   ├── reachability.py   # SMB port/DNS checks
│   ├── enumeration.py    # share listing per host
│   ├── crawler.py        # file walk + filters
│   ├── rules.py          # regex/entropy rule engine
│   ├── model.py          # data classes: Host, Share, File, Finding
│   ├── report.py         # JSON/HTML output
│   └── util/
│       ├── logging.py
│       └── redaction.py
├── rules/
│   └── default.yaml      # ruleset (regex + severity)
├── tests/
│   ├── test_rules.py
│   ├── test_crawler.py
│   └── fixtures/
├── lab-seeds/            # already exists from Phase 5
│   ├── manifest.yaml
│   ├── Deploy-Seeds.ps1
│   └── Deploy-Adversarial.ps1
└── docs/
    ├── architecture.md
    ├── ruleset.md
    └── lab-setup.md      # the project doc - reference back to this roadmap
```

### Step 6.3 — Python environment

```bash
# In project root
python -m venv .venv

# Activate (Windows)
.\.venv\Scripts\Activate.ps1
# or (Mac/Linux)
source .venv/bin/activate

# Install core dependencies
pip install ldap3 smbprotocol pyyaml jinja2 rich typer
pip freeze > requirements.txt
```

**Why each library:**
- `ldap3` — pure-Python LDAP client, talks to DC01:389
- `smbprotocol` — SMB2/3 client, talks to FS01:445 (works cross-platform, no Windows host needed)
- `pyyaml` — read your `rules/default.yaml`
- `jinja2` — HTML report templating
- `rich` — pretty CLI output (progress bars, tables) — quality-of-life
- `typer` — CLI argument parsing built on Click — clean for `scanner --target ... --rules ...` patterns

### Step 6.4 — Smoke test: AD connection

Create `scripts/smoke_ldap.py`:

```python
"""Verify scanner can talk to AD. Lists computer objects in scope."""
from ldap3 import Server, Connection, ALL

server = Server("10.10.10.10", get_info=ALL)
conn = Connection(
    server,
    user="LAB\\svc_scanner",
    password="YOUR_PASSWORD_HERE",  # use env var or config in real code
    auto_bind=True,
)

conn.search(
    search_base="OU=FileServers,OU=Servers,DC=lab,DC=local",
    search_filter="(objectClass=computer)",
    attributes=["name", "dNSHostName", "operatingSystem"],
)

for entry in conn.entries:
    print(f"{entry.name}  {entry.dNSHostName}  {entry.operatingSystem}")

conn.unbind()
```

Run it. Expected output:
```
FS01  fs01.lab.local  Windows Server 2022 Standard Evaluation
```

> If it fails with "invalid credentials", double-check the svc_scanner password and the userPrincipalName format. Try `svc_scanner@lab.local` instead of `LAB\svc_scanner`.

> If it fails with "can't contact LDAP server", check WireGuard is up and `ping 10.10.10.10` from your laptop works.

### Step 6.5 — Smoke test: SMB share enumeration

Create `scripts/smoke_smb.py`:

```python
"""Verify scanner can list shares on FS01 as svc_scanner."""
from smbclient import register_session, listdir, ClientConfig

ClientConfig(username="svc_scanner@lab.local", password="YOUR_PASSWORD_HERE")
register_session("fs01.lab.local")

# Try to list each known share
shares = ["Public", "HR", "IT", "Dev", "Backup$"]
for s in shares:
    path = f"\\\\fs01.lab.local\\{s}"
    try:
        contents = listdir(path)
        print(f"[OK]    {path}  ({len(contents)} entries)")
    except Exception as e:
        print(f"[DENY]  {path}  ({type(e).__name__}: {e})")
```

Expected results match Phase 4 Step 4.11:
- Public → OK
- HR → DENY
- IT → OK
- Dev → DENY
- Backup$ → DENY

> If everything is DENY: usually a credential or Kerberos/NTLM issue. Try `smbclient` with `connection_timeout` arg and check the error type.

> If everything is OK: the wrong account is being used (probably your laptop's account leaking through). Make sure ClientConfig is taking effect.

### Step 6.6 — Snapshot point

You don't need to snapshot the lab again — Phase 5's snapshot is still valid. But **commit your project to git now** before writing real code. This is your "scaffolding works" baseline.

```bash
cd smb-scanner/
git init
git add .
git commit -m "Phase 6 scaffolding: project layout, smoke tests against lab"
```

### End of Phase 6

You have:
- ✅ Project skeleton
- ✅ Python venv with all dependencies
- ✅ Smoke test proves AD discovery works as `svc_scanner`
- ✅ Smoke test proves SMB enumeration works with expected access pattern
- ✅ Git initialized

---

## Phase 7 — Core scanner implementation

Goal: implement the four real modules — discovery, enumeration, crawler, secret scan engine — to produce a JSON report. This is the bulk of milestones 3-7 from your project roadmap.

I'll outline the structure for each module rather than write 500 lines of Python here. Use the smoke tests as templates and grow them into proper modules.

### Step 7.1 — Data model (`scanner/model.py`)

```python
from dataclasses import dataclass, field
from datetime import datetime
from typing import Optional

@dataclass
class Host:
    name: str
    dns_hostname: str
    reachable: bool = False
    error: Optional[str] = None

@dataclass
class Share:
    host: str
    name: str
    accessible: bool = False
    error: Optional[str] = None

@dataclass
class Finding:
    host: str
    share: str
    file_path: str
    rule_id: str
    severity: str           # critical, high, medium, low
    confidence: float       # 0.0 - 1.0
    line_number: Optional[int]
    snippet_redacted: str   # e.g. "password=Cor***24!"
    secret_hash: str        # SHA-256 of the actual secret, for dedup
    timestamp: datetime = field(default_factory=datetime.utcnow)

@dataclass
class ScanRun:
    started_at: datetime
    finished_at: Optional[datetime] = None
    targets: list = field(default_factory=list)
    hosts: list = field(default_factory=list)
    shares: list = field(default_factory=list)
    findings: list = field(default_factory=list)
    stats: dict = field(default_factory=dict)
```

### Step 7.2 — Discovery module (`scanner/discovery.py`)

Wraps Step 6.4's smoke test logic:
- Takes config: LDAP server, search base, filter, credentials
- Returns `list[Host]` (just `name` + `dns_hostname`, reachability added later)
- Handles: LDAP timeouts, bind failures, empty results
- Logs: query string, count of objects returned

**Acceptance:** running `python -m scanner.discovery --base "OU=FileServers,OU=Servers,DC=lab,DC=local"` prints FS01 plus stats.

### Step 7.3 — Reachability module (`scanner/reachability.py`)

For each host: check DNS resolves, port 445 is open. Parallelize with `concurrent.futures.ThreadPoolExecutor`.

```python
import socket
from concurrent.futures import ThreadPoolExecutor, as_completed

def check_one(host: Host, timeout: float = 2.0) -> Host:
    try:
        socket.gethostbyname(host.dns_hostname)
    except socket.gaierror as e:
        host.error = f"DNS: {e}"
        return host
    try:
        with socket.create_connection((host.dns_hostname, 445), timeout=timeout):
            host.reachable = True
    except (socket.timeout, ConnectionRefusedError, OSError) as e:
        host.error = f"SMB445: {type(e).__name__}: {e}"
    return host

def check_all(hosts, workers=10, timeout=2.0):
    with ThreadPoolExecutor(max_workers=workers) as ex:
        futures = {ex.submit(check_one, h, timeout): h for h in hosts}
        for fut in as_completed(futures):
            yield fut.result()
```

**Acceptance:** with FS01 powered on, returns reachable=True. With FS01 shut down, returns reachable=False with timeout error.

### Step 7.4 — Share enumeration (`scanner/enumeration.py`)

For each reachable host: list shares, try a `listdir` on each to test access. Returns `list[Share]`.

Use `smbprotocol`'s `smbclient` API (as in 6.5). Catch exceptions per share — one denied share must not abort the rest. Default skiplist: `ADMIN$`, `IPC$`, `C$`, `SYSVOL`, `NETLOGON` (admin/system shares — but make this **configurable**, because for the demo you want to scan everything).

**Acceptance:** for FS01 returns 5 shares with the expected access pattern (2 OK, 3 DENY).

### Step 7.5 — Crawler (`scanner/crawler.py`)

For each accessible share: recursive walk via `smbclient.walk` (yes, smbprotocol's smbclient mirrors os.walk). Per file:
- Filter by extension (skip `.exe`, `.dll`, `.zip`, `.iso` by default — configurable)
- Filter by size (default cap: 10 MB)
- Filter by depth (optional cap)
- Stream content (don't `read()` the whole file if large — use chunked reads)

Critical robustness:
- Handle `PermissionError` per file (log + continue, don't crash)
- Handle `OSError` for weird filenames or symlink loops
- Long-path support: use `\\?\` prefix or check that smbprotocol's UNC handling works

**Acceptance:** crawling `\\FS01\IT` yields ~3 files (handover/notes.txt, scripts/deploy.ps1, config/db-connection.xml — plus the adversarial old_test.py, hash_table.txt). Stats show files scanned vs skipped reasons.

### Step 7.6 — Rule engine (`scanner/rules.py`)

Load `rules/default.yaml`:

```yaml
rules:
  - id: AWS_ACCESS_KEY
    description: AWS Access Key ID
    pattern: '\b(AKIA|ASIA)[0-9A-Z]{16}\b'
    severity: high
    confidence_base: 0.9

  - id: PASSWORD_ASSIGNMENT
    description: Password in key=value form
    pattern: '(?i)(password|passwd|pwd)\s*[:=]\s*[\'"]?([^\s\'"`]{6,})'
    severity: high
    confidence_base: 0.7

  - id: PRIVATE_KEY_BLOCK
    description: PEM-encoded private key block
    pattern: '-----BEGIN (RSA |EC |OPENSSH |DSA |)PRIVATE KEY-----'
    severity: critical
    confidence_base: 1.0

  - id: CONNECTION_STRING
    description: DB connection string with password
    pattern: '(?i)(Server|Data Source)=[^;]+;.*Password=[^;]+;'
    severity: high
    confidence_base: 0.85

  - id: GENERIC_API_KEY
    description: 'API key/token assignment'
    pattern: '(?i)(api[_-]?key|token|secret)\s*[:=]\s*[\'"]?([A-Za-z0-9\-_+=/]{20,})'
    severity: medium
    confidence_base: 0.6
```

Engine:
- Load rules at startup, compile regex once
- For each text file, scan content line-by-line (so you get line numbers)
- Create `Finding` with redacted snippet (e.g. show only first 3 + last 2 chars of secret)
- Hash the actual secret for dedup across files
- Adjust confidence: lower if value looks like a hash (entropy + length pattern), example key, or known placeholder

Critical: **never put the raw secret in the Finding object**. Redact at extraction time.

**Acceptance:** scanning `\\FS01\IT` yields findings matching IT-001 through IT-003 and ADV-005. Hash dedup means the same secret in two files appears once with two locations (your call — either is defensible if documented).

### Step 7.7 — Reporter (`scanner/report.py`)

JSON report shape (matches your milestone 7 deliverables):

```json
{
  "scan": {
    "version": "0.1.0",
    "started_at": "2026-05-15T14:00:00Z",
    "finished_at": "2026-05-15T14:01:23Z",
    "duration_seconds": 83,
    "scan_account": "svc_scanner@lab.local"
  },
  "summary": {
    "hosts_discovered": 1,
    "hosts_reachable": 1,
    "shares_enumerated": 5,
    "shares_accessible": 2,
    "files_scanned": 8,
    "files_skipped": {
      "too_large": 1,
      "binary": 1,
      "denied": 0
    },
    "findings_total": 7,
    "findings_by_severity": {
      "critical": 0,
      "high": 5,
      "medium": 1,
      "low": 1
    }
  },
  "hosts": [...],
  "findings": [
    {
      "host": "FS01",
      "share": "IT",
      "file_path": "handover/notes.txt",
      "rule_id": "PASSWORD_ASSIGNMENT",
      "severity": "high",
      "confidence": 0.85,
      "line_number": 5,
      "snippet_redacted": "  password: Cor*****24!",
      "secret_sha256_prefix": "a3f5c1...",
      "found_at": "2026-05-15T14:00:45Z"
    }
  ]
}
```

HTML report: jinja2 template, summary at top, table of findings grouped by severity, expandable file details. Don't over-design — a clean single-page HTML is fine.

**Acceptance:** scan produces both `report.json` and `report.html`. Counts in summary match what's in findings (sanity check).

### Step 7.8 — CLI glue (`scanner/cli.py`)

Typer-based CLI:

```bash
scanner scan \
  --domain lab.local \
  --dc 10.10.10.10 \
  --base "OU=FileServers,OU=Servers,DC=lab,DC=local" \
  --user svc_scanner@lab.local \
  --rules rules/default.yaml \
  --max-file-size 10MB \
  --workers 4 \
  --output report.json \
  --html report.html
```

Add `--verbose` and `--dry-run`. Add a `--password-env SCAN_PASSWORD` option so the password isn't on the command line.

### Step 7.9 — End-to-end test against the lab

```bash
SCAN_PASSWORD=<svc_scanner password> \
python -m scanner.cli scan \
  --domain lab.local --dc 10.10.10.10 \
  --base "OU=FileServers,OU=Servers,DC=lab,DC=local" \
  --user svc_scanner@lab.local \
  --rules rules/default.yaml \
  --output out/report.json --html out/report.html \
  --password-env SCAN_PASSWORD
```

Expected outcome:
- 1 host (FS01) discovered, reachable
- 5 shares enumerated, 2 accessible (Public, IT)
- ~6-8 files scanned (Public's negative + IT's positives + adversarial)
- ~5-6 findings from IT (positive seeds) + maybe 1-2 from Public (AWS example keys)
- **Zero findings from HR, Dev, Backup$** — because they're inaccessible
- Stats show 3 shares denied with reason

### End of Phase 7

You have:
- ✅ Working end-to-end scanner producing JSON + HTML reports
- ✅ All 9 project milestones from your roadmap covered structurally
- ✅ Reproducible runs against the lab

---

## Phase 8 — Validation, tests, refinement

Goal: prove the scanner works correctly by comparing actual output against the seed manifest. This *is* the validation chapter of your written work.

### Step 8.1 — Build the truth table

Take `lab-seeds/manifest.yaml` and produce two derived lists:
- **Expected findings:** seeds where the scanner SHOULD find them (positive seeds in accessible shares — Public + IT)
- **Anti-findings:** seeds where the scanner should NOT find them (seeds in inaccessible shares — HR + Dev + Backup$)

For each expected finding, capture: file path, rule_id, severity. That's your truth set.

### Step 8.2 — Validation script

```python
# tests/validate_against_manifest.py
import json, yaml

with open("lab-seeds/manifest.yaml") as f:
    manifest = yaml.safe_load(f)
with open("out/report.json") as f:
    report = json.load(f)

# Build expected set: only seeds in accessible shares
accessible_shares = {"Public", "IT"}
expected = [
    s for s in manifest["seeds"]
    if s["share"] in accessible_shares and s["expected_rule"] != "NONE"
]

# Match actual findings to expected
actual_by_path = {(f["share"], f["file_path"]): f for f in report["findings"]}

tp, fn, fp = [], [], []

for seed in expected:
    key = (seed["share"], seed["path"])
    match = actual_by_path.get(key)
    if match and match["rule_id"] == seed["expected_rule"]:
        tp.append((seed["id"], match))
    else:
        fn.append(seed)

# Findings NOT matching any seed in accessible shares -> false positives
expected_paths = {(s["share"], s["path"]) for s in manifest["seeds"]}
for f in report["findings"]:
    if (f["share"], f["file_path"]) not in expected_paths:
        fp.append(f)

# Findings in inaccessible shares = bug (should never happen if ACLs respected)
leak = [f for f in report["findings"] if f["share"] in {"HR", "Dev", "Backup$"}]

precision = len(tp) / (len(tp) + len(fp)) if tp or fp else 0
recall = len(tp) / (len(tp) + len(fn)) if tp or fn else 0

print(f"True positives:  {len(tp)}")
print(f"False negatives: {len(fn)}  (missed seeds: {[s['id'] for s in fn]})")
print(f"False positives: {len(fp)}")
print(f"ACL leaks:       {len(leak)}  (CRITICAL if > 0)")
print(f"Precision:       {precision:.2%}")
print(f"Recall:          {recall:.2%}")
```

**Acceptance target:** precision ≥ 90%, recall ≥ 80%, ACL leaks = 0. Iterate rules until you hit it.

### Step 8.3 — Performance baselines

Measure on three scenarios:
1. Single share, 10 files, ~50 KB total → should be < 5 seconds
2. All accessible shares, all seeded files → should be < 30 seconds
3. With the 50 MB large file ADV-001 included → should not crash, should skip

Document the numbers in your written work — your professor likes concrete figures.

### Step 8.4 — Unit tests

Minimum coverage:
- `test_rules.py`: each rule with positive + negative samples (e.g. `AWS_ACCESS_KEY` matches `AKIAIOSFODNN7EXAMPLE` but not `AKIAINVALID`)
- `test_redaction.py`: secrets never appear in Finding.snippet_redacted
- `test_crawler.py`: respects size limit, depth limit, excludes
- `test_discovery.py`: handles LDAP timeout, empty result, bad credentials

Use pytest. Mock the LDAP and SMB layers — don't hit the lab in unit tests.

### Step 8.5 — Edge case verification

For each adversarial seed, verify the expected behavior:

| Seed | Expected behavior |
|---|---|
| ADV-001 large | Skipped with reason "too_large" in stats |
| ADV-002 binary | Skipped with reason "binary" |
| ADV-003 unicode | Scanned successfully (or skipped cleanly — both OK) |
| ADV-004 long path | Scanned and finding produced |
| ADV-005 comment-hidden | Finding produced |
| ADV-006 hash bait | NO finding (or finding with low confidence) |

Document any that don't pass. "Known limitations" is a legitimate section in your written work.

### Step 8.6 — Lab reset / replay script

Bundle this for your demo: a single command that restores the lab to a known state.

```bash
# scripts/reset-lab.sh (from your laptop)
# Stop both VMs, restore from snapshot, restart
ssh root@unraid '
  virsh destroy FS01 2>/dev/null
  virsh destroy DC01 2>/dev/null
  rm -rf /mnt/user/domains/FS01
  cp -a /mnt/user/vm-snapshots/FS01-with-seeds /mnt/user/domains/FS01
  virsh start DC01
  sleep 30
  virsh start FS01
'
```

Practice this before the demo. You'll thank yourself.

### End of Phase 8

You have:
- ✅ Numerical validation against the seed manifest
- ✅ Unit test coverage
- ✅ Documented edge-case behavior
- ✅ Demo reset script

---

## Phase 9 — Documentation & presentation

Goal: the deliverables that get you graded.

### Step 9.1 — Written documentation structure

Your project brief specifies 5-20 pages. Use this structure (each section becomes a chapter):

1. **Einleitung** — problem (secret sprawl in file shares), motivation (real corp risk), scope
2. **Anforderungen & Zielsetzung** — MVP feature list, scope boundaries, non-goals
3. **Technischer Hintergrund** — SMB/CIFS, LDAP/AD discovery, secret detection (regex vs entropy), redaction concepts
4. **Konzept & Architektur** — module diagram, data model, scan pipeline (discovery → reachability → enumeration → crawl → scan → report)
5. **Laboraufbau** — this roadmap, condensed: VM topology, AD structure, share design, seed strategy. Reference appendix for IP plan.
6. **Implementierung** — per-module: what it does, key design decisions, error handling, sample code (small snippets, not entire files)
7. **Tests & Validierung** — seed manifest approach, precision/recall numbers, edge case results, performance baselines
8. **Ergebnis & Ausblick** — what works, known limitations, future work (gMSA, YARA rules, Office doc extraction, SharePoint, OneDrive)
9. **Anhang** — example JSON/HTML report, full rule set, IP/naming plan, screenshots

### Step 9.2 — Architecture diagram

One page. Boxes for: Scanner (with its modules) → AD/DNS → File Servers → Report. Arrows showing the scan pipeline. Use draw.io / Excalidraw / Mermaid — anything that produces a clean PNG.

Mermaid example (for your `docs/architecture.md`):

````markdown
```mermaid
flowchart LR
    A[Scanner CLI] --> B[Discovery<br/>LDAP query]
    B --> C[Reachability<br/>port 445 check]
    C --> D[Enumeration<br/>list shares]
    D --> E[Crawler<br/>file walk]
    E --> F[Rule Engine<br/>regex scan]
    F --> G[Reporter<br/>JSON + HTML]
    
    H[(Active Directory<br/>DC01)] -.-> B
    I[(File Servers<br/>FS01)] -.-> D
    I -.-> E
    J[Rules<br/>default.yaml] --> F
    K[Config<br/>filters, creds] --> A
```
````

### Step 9.3 — Slide deck (10-20 min presentation)

Suggested flow:

| Slide | Topic | Time |
|---|---|---|
| 1 | Title + problem statement | 1 min |
| 2 | What "secret in file share" looks like in practice — concrete examples | 1 min |
| 3 | Project scope: discovery → scan → report | 1 min |
| 4 | Lab architecture diagram | 1 min |
| 5 | Tool architecture diagram | 1 min |
| 6 | Scan pipeline walkthrough | 2 min |
| 7-9 | Live demo: run scanner, show report | 6-8 min |
| 10 | Validation: numerical results | 1 min |
| 11 | Tricky cases: what worked, what didn't | 1 min |
| 12 | Limitations + future work | 1 min |
| 13 | Q&A | — |

### Step 9.4 — Demo script

Write down the exact commands and the exact order. Practice the demo at least twice end-to-end. Have a fallback:

```
1. Open terminal split: left = command, right = report.html in browser (refresh button ready)
2. (Pre-checked) WireGuard up, lab VMs running, fresh snapshot loaded
3. Show seed manifest briefly: "this is what's planted"
4. Run scanner: scanner scan --config demo.yaml --output report.json --html report.html
5. While it runs, narrate: discovery → reachability → enumeration → crawling → scanning
6. Open report.html, walk through summary then findings
7. Compare to manifest: "we expected N, got N"
8. Show what was NOT found (HR, Dev) and why (ACL enforcement)
9. Show one adversarial case (long path or comment-hidden) being handled
```

**Fallback if live demo fails:** have screen recordings of a successful run ready. Don't lose 10 minutes of presentation to a network blip.

### Step 9.5 — Final repository checklist

Before submission:
- [ ] `README.md` with: project description, lab requirements, install, run, example output
- [ ] All code committed, no secrets in git history
- [ ] `requirements.txt` pinned versions
- [ ] License (MIT or similar) if relevant
- [ ] `docs/` folder with all chapters as separate markdown files
- [ ] `lab-seeds/` with manifest + deploy scripts
- [ ] Example output: `examples/report.json`, `examples/report.html`
- [ ] Architecture diagram exported as PNG (don't depend on Mermaid rendering)
- [ ] `.gitignore` excludes `.venv`, `__pycache__`, real credentials, `out/`

### End of Phase 9

You have:
- ✅ Written documentation
- ✅ Slide deck
- ✅ Rehearsed demo with fallback
- ✅ Clean repository

---

## Overall time budget reminder (from your roadmap)

| Phase | Topic | Hours |
|---|---|---|
| 1 | Anforderungen & Scan-Scope | 12 |
| 2 | Architektur & Design | 10 |
| 3 | AD Host Discovery | 18 |
| 4 | SMB Share Enumeration | 18 |
| 5 | Crawler & Datei-Filter | 18 |
| 6 | Secret-Scan Engine | 22 |
| 7 | Reporting & Export | 7 |
| 8 | Tests & Validierung | 8 |
| 9 | Dokumentation & Präsentation | 17 |
| **Total** | | **110** |

Lab setup (this roadmap, Phases 1-5) doesn't appear in that budget directly — it sits inside Phases 1-2 as part of "Anforderungen" and "Architektur". So your lab work counts.

The scanner-development phases here (6-7) map to project Phases 3-7 in the original brief.

---

## Where to ask for help

If you get stuck on any phase:
- **Lab issues** (VMs, AD, networking, shares): the lab setup is built; revisit the corresponding original phase
- **Python/scanner issues**: pasted error + minimal code is enough to diagnose
- **Validation results unexpected**: dump the relevant Finding object + the file content + the manifest entry, three pieces give the full picture
- **Demo strategy**: rehearse with a stopwatch; cut content rather than rush

---

*End of roadmap, Phases 6-9. Built incrementally Phase 1 through Phase 5 in chat; this document covers the remainder for you to work through at your own pace.*
