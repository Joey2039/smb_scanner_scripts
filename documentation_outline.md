# Documentation Outline — SMB Share Secret Scanner

Guide for the written submission (5-20 pages per project brief). This is **what to write**, not the actual content. Use it as a chapter checklist and a structural reference.

> Tone for the written work: factual, technical, brief. Reader is your supervising professor. They want to see you understood the problem, made deliberate decisions, and validated your work. They do **not** want a tutorial.

---

## 1. Einleitung (Introduction)

**Goal:** establish the problem in 1-2 pages. Reader should understand *why this matters* by the end.

What to cover:
- **Problem:** secrets (passwords, API keys, private keys) accumulating in file shares over time — handover docs, legacy scripts, old emails, dumps
- **Why it matters:** real attack surface; once a foothold exists, network shares are a common path to credential discovery
- **Concrete example:** one realistic scenario (e.g. "developer leaves company; password in deploy.ps1 on \\fileserver\dev remains for years")
- **Why automation:** manual review doesn't scale across TB of share content
- **Scope of this project:** read-only discovery and detection — not remediation, not active exploitation

What **not** to write: history of file sharing, deep SMB protocol background, philosophy of secrets management. The reader knows.

**Target length:** 1-2 pages.

---

## 2. Anforderungen & Zielsetzung (Requirements & Goals)

**Goal:** show you defined the project before building it.

What to cover:
- **MVP requirements** (table form is fine): AD-based discovery, share enumeration with access tracking, configurable filters, regex rule engine, JSON+HTML report
- **Non-goals:** explicitly out of scope — Office document content extraction (DOCX, XLSX), SharePoint/OneDrive, network packet capture, remediation actions
- **Definition of "internal":** what counts as a target — AD domain members under a configurable base DN
- **Acceptance criteria:** measurable conditions for "tool works" — link to your validation methodology
- **Governance considerations:** scan account least-privilege, logging, redaction in reports

What **not** to write: speculation about features you might add. Stick to what the deliverable does.

**Target length:** 1-2 pages, mostly tables and lists.

---

## 3. Technischer Hintergrund (Technical Background)

**Goal:** demonstrate you understand the relevant standards and concepts.

What to cover (briefly — half a page each):
- **SMB/CIFS:** protocol versions in use today (SMB 2/3), share-vs-NTFS permission model, hidden shares
- **Active Directory & LDAP:** what LDAP queries look like, how `objectClass=computer` discovery works, what a "service account" is in this context
- **Secret detection approaches:** regex patterns vs. entropy analysis vs. dedicated parsers (mention but don't implement); strengths and weaknesses of each
- **Redaction:** why secrets must never appear in clear text in reports; common approaches (full hash, partial reveal, sha-prefix)

What **not** to write: tutorials, code, or anything you can find in 5 minutes on Wikipedia. Cite sources for protocols (RFC numbers, Microsoft docs).

**Target length:** 2-3 pages.

---

## 4. Konzept & Architektur (Concept & Architecture)

**Goal:** show the system's structure before any code.

What to cover:
- **One architecture diagram** (Mermaid → PNG, or draw.io). Boxes for: Scanner CLI, Discovery, Reachability, Enumeration, Crawler, Rule Engine, Reporter. Arrows for the pipeline. Side boxes for AD, file servers, rules file.
- **Module responsibilities:** one paragraph per module — what it does, what it returns, where it fails
- **Data model:** `Host`, `Share`, `File`, `Finding`, `ScanRun` — show as a small UML-ish diagram or simple class list
- **Scan pipeline:** discovery → reachability → enumeration → crawl → scan → report — explain why this order
- **Error handling philosophy:** each layer catches and logs; one denied share doesn't abort the run; report contains full status of every step

What **not** to write: implementation details (that's the next chapter). Stay at the design level.

**Target length:** 2-3 pages, dominated by diagrams.

---

## 5. Laboraufbau (Lab Setup)

**Goal:** explain the test environment briefly. The detailed setup belongs in the appendix.

What to cover:
- **Why a lab, not the company domain:** safety, control, reproducibility
- **VM topology:** one small diagram — DC01, FS01, lab subnet, connection from dev box. One paragraph of explanation.
- **AD structure:** the OUs and their purpose (one short table)
- **Share design:** the five shares + their permission philosophy (mix of allowed/denied/hidden — needed for ACL testing)
- **Seed strategy:** what kinds of secrets you planted, where, why. Reference the manifest in the appendix.
- **Snapshots:** mention they exist for reproducibility

What **not** to write: step-by-step setup instructions. That goes in the appendix or as a separate roadmap document (you already have `lab-roadmap-phases-1-to-5.md` for that — reference it).

**Target length:** 2-3 pages.

---

## 6. Implementierung (Implementation)

**Goal:** show how the architecture became code. **Briefly.** Avoid wall-of-code.

What to cover:
- **One paragraph per module** — what it does in practice
- **Key design decisions** — not "I used Python," but the substantive ones:
  - Why ldap3 over pyAD (cross-platform)
  - Why smbprotocol over impacket (better suited for read-only scan, less ceremony)
  - Why threading for reachability but sequential for scanning (network bound vs. CPU bound considerations)
  - Why YAML rules vs. hardcoded vs. SARIF (configurability, readability)
- **Code samples:** ≤ 20 lines each, only for the most interesting pieces — the rule engine's match function, the redaction function, the manifest-vs-output validator
- **Error handling:** show one or two examples of how the scanner survives access denied / timeout / malformed files

What **not** to write: full source files (link to repo instead), boilerplate (imports, simple data classes), or anything the reader can guess.

**Target length:** 3-5 pages.

---

## 7. Tests & Validierung (Tests & Validation)

**Goal:** numerical proof your tool works. This is the chapter most likely to convince the professor.

What to cover:
- **Methodology:** seed manifest approach — planted secrets with documented expected detections
- **Test setup:** brief mention of how validation script compares actual to expected
- **Numerical results** (table):

| Metric | Value |
|---|---|
| Seeds planted (accessible shares) | N |
| True positives | N |
| False negatives | N |
| False positives | N |
| Precision | XX% |
| Recall | XX% |
| ACL leaks (findings from denied shares) | 0 |

- **Per-rule results:** which rules fire as expected, which miss, which over-fire
- **Edge case behavior** (small table of adversarial cases and outcomes)
- **Performance baselines:** time to scan 10 / 100 / 1000 files; behavior on the 50 MB file
- **Limitations:** what doesn't work — Office documents, archives, encrypted content. Be honest. "Known limitations" is a legitimate section.

What **not** to write: handwaving like "the tool works well." Numbers only.

**Target length:** 2-3 pages — heavy on tables.

---

## 8. Ergebnis & Ausblick (Result & Future Work)

**Goal:** wrap up and gesture at what could come next.

What to cover:
- **Summary** of what was achieved (3-5 bullets): MVP feature list checked off, validation passed, lab reproducible
- **Honest limitations:** what would block this in production — single-threaded scan, no Office doc support, simplistic confidence scoring, no remediation suggestions
- **Future work** (be specific — vague "AI/ML enhancement" is not impressive):
  - **gMSA** (Group Managed Service Accounts) instead of password
  - **YARA rule support** for binary content
  - **Office document extraction** via python-docx, openpyxl, etc.
  - **SharePoint and OneDrive support**
  - **Distributed scanning** for very large environments
  - **SARIF output** for integration with security platforms (DefectDojo etc.)
  - **Incremental scans** with state tracking

What **not** to write: empty self-congratulation or hyped future plans you have no intent to do.

**Target length:** 1 page.

---

## 9. Anhang (Appendix)

**Goal:** dump the supporting material so the main chapters stay clean.

Things that belong here:
- **A. IP and naming plan** (the lab_ip_plan.txt content)
- **B. Full seed manifest** (manifest.yaml)
- **C. Full default ruleset** (rules/default.yaml)
- **D. Example JSON report** (anonymized — replace fake secrets with `XXX`)
- **E. Example HTML report** screenshot
- **F. Lab setup details** — either the full Phases 1-5 roadmap or a link to it in the project repo
- **G. CLI reference** — output of `scanner --help`
- **H. Architecture diagram** — full-size version

What **not** to put here: incomplete drafts, lengthy code dumps, screenshots that aren't referenced from the main text.

**Target length:** as needed, doesn't count toward page limits.

---

## Presentation deck (10-20 min)

Separate deliverable, ~12-15 slides. Suggested flow:

| Slide | Topic | Time |
|---|---|---|
| 1 | Title + problem statement | 1 min |
| 2 | Concrete examples of secrets in shares | 1 min |
| 3 | Project scope: pipeline overview | 1 min |
| 4 | Lab architecture diagram | 1 min |
| 5 | Tool architecture diagram | 1 min |
| 6 | Scan pipeline walkthrough | 2 min |
| 7-9 | Live demo: run scanner, show report | 6-8 min |
| 10 | Validation: numerical results | 1 min |
| 11 | Edge cases handled | 1 min |
| 12 | Limitations + future work | 1 min |
| 13 | Q&A | — |

Demo tips:
- Pre-load WireGuard tunnel, both VMs running, fresh snapshot
- Have report.html open in browser tab, refresh button ready
- Practice end-to-end with a stopwatch twice before the real demo
- Record a backup video — network blips happen

---

## Writing style guidelines

- **German for the main text**, English for code, technical identifiers, and direct quotes from documentation. Mixed is fine and normal.
- **Past tense** for what you did, **present tense** for how the tool behaves
- **First person plural** ("wir haben implementiert...") is more academic; first person singular is also fine
- **Concrete numbers** beat adjectives ("83 seconds to scan 8 files" beats "scans quickly")
- **Show, don't tell** — a finding in a screenshot is worth more than a paragraph describing what findings look like
- **Cite sources:** Microsoft Learn for AD/SMB, IETF/RFC for protocols, official lib docs for Python packages

---

## Submission checklist

- [ ] PDF of written work (5-20 pages, follow professor's exact format)
- [ ] Slide deck (PDF + source format, e.g. .pptx or .pdf)
- [ ] Project source code (repo link or zip)
- [ ] Example reports (JSON + HTML), anonymized
- [ ] Lab roadmap document (optional but useful)
- [ ] Seed manifest + deployment scripts in repo
- [ ] README in repo explaining how to run

---

*Use this as a checklist while writing — tick off chapters as the main points are covered. Don't try to write linearly; do the validation chapter first (you have the data), then the implementation, then the easier framing chapters last.*
