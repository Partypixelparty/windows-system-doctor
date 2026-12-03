# Windows System Doctor

[![Platform](https://img.shields.io/badge/Platform-Windows%2010%20%2F%2011-0078D6?style=for-the-badge&logo=windows)](https://www.microsoft.com/windows)
[![Shell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?style=for-the-badge&logo=powershell)](https://learn.microsoft.com/powershell/)
[![Agent Skill](https://img.shields.io/badge/Format-SKILL.md-10B981?style=for-the-badge)](./SKILL.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg?style=for-the-badge)](./LICENSE)

**A production-grade AI agent skill and read-only diagnostic toolkit for systematically finding and safely fixing the real causes of slow, stuttering, or buggy Windows 10/11 machines.**

Most "Windows is slow" fixes only look at Task Manager RAM %. In practice, modern laptops with 16–32 GB RAM and NVMe SSDs still lag because of **hidden kernel filter drivers**, **single-channel RAM starving the iGPU**, **Intel PSR2 / Windows MPO micro-stutters**, **2-year-old OEM platform drivers** (IPF/DPTF, VMD, ISH, Serial IO), **audio APO handle leaks**, and **startup/WebView2 sprawl**.

---

## Quick Start for AI Agents

> **Direct Agent Instruction:**  
> If you are an AI coding or system agent (Antigravity, Claude Code, Cursor, OpenAI Codex, Copilot, etc.) tasked with diagnosing or fixing a slow Windows machine, **read [`SKILL.md`](./SKILL.md) completely before running any changes**, then execute [`scripts/diagnose.ps1`](./scripts/diagnose.ps1) first in read-only mode.

### Install as a Reusable Skill

Clone this repository directly into your agent's global skills directory so every future session automatically discovers it:

| Agent / Tool | Global Skills Path | Install Command |
|---|---|---|
| **Antigravity** | `~/.gemini/config/skills/` | `git clone https://github.com/Partypixelparty/windows-system-doctor.git "$env:USERPROFILE\.gemini\config\skills\windows-system-doctor"` |
| **Claude Code** | `~/.claude/skills/` | `git clone https://github.com/Partypixelparty/windows-system-doctor.git "$env:USERPROFILE\.claude\skills\windows-system-doctor"` |
| **Cursor / Codex / Generic** | `~/.agents/skills/` (or project `.agents/skills/`) | `git clone https://github.com/Partypixelparty/windows-system-doctor.git "$env:USERPROFILE\.agents\skills\windows-system-doctor"` |

### Prompt Any AI Agent Directly

Once installed (or by pointing any agent to this repo URL / local folder), tell your agent:

```text
Use the windows-system-doctor skill to run a full read-only diagnosis on this Windows machine.
Identify hardware limits vs. software, driver, and kernel bottlenecks, summarize the root causes,
and wait for my approval before applying any system changes.
```

### Standalone Diagnostic Run (No Agent Required)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\scripts\diagnose.ps1"
```

Include pending Windows Update driver checks (takes slightly longer):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\scripts\diagnose.ps1" -CheckWU
```

---

## How the 4-Phase Workflow Works

```mermaid
flowchart LR
    A["Phase 1: Read-Only Diagnosis<br/>(diagnose.ps1)"] --> B["Phase 2: Root-Cause Report<br/>& User Approval"]
    B --> C["Phase 3: Safe Remediation<br/>(User Scope + Logged Admin Script)"]
    C --> D["Reboot"]
    D --> E["Phase 4: Post-Reboot<br/>Before/After Verification"]
```

### What Phase 1 Checks (8 Diagnostic Layers)

| Layer | What Gets Audited | Typical Hidden Culprit Found |
|---|---|---|
| **1. Hardware, BitLocker & Power** | CPU P/E topology, AC vs. battery throttling, DIMM count, NVMe health, VBS, BitLocker | Single-channel RAM halving iGPU bandwidth; 15W CPU stuck below base clock on battery |
| **2. Live CPU / Kernel / DPC** | `PercentPrivilegedTime` vs. total CPU, `InterruptsPersec`, `DPCsQueuedPersec` | High kernel CPU (`>30–50%`) caused by stacked filter drivers |
| **3. Processes & Handle Leaks** | Grouped RAM/CPU/Handles (`WorkingSet64`), WebView2/Electron sprawl, sync thrashing | `audiodg.exe` leaking thousands of handles; OneDrive + Defender thrashing on Desktop projects |
| **4. Autostart, Tasks & UWP** | `HKCU/HKLM/WOW6432` `Run`, Scheduled Tasks, UWP `AppModel\SystemAppData`, services | Hidden updaters, Edge `--no-startup-window`, duplicate startup entries |
| **5. Kernel Drivers & Filters** | Running 3rd-party `.sys` drivers, minifilter altitudes, `Control\Class` `UpperFilters` | Leftover OEM security/USB filters attached to Disk, USB, Net, Bluetooth, SCSI |
| **6. Drivers & Display Flags** | Platform drivers (IPF/DPTF, RST/VMD, Serial IO, ISH, Audio), PSR2, DPST, CABC, MPO | Intel PSR2 + Windows MPO micro-stutters; 2-year-old power/storage drivers |
| **7. Explorer & Shell Hooks** | Non-MS DLLs inside `explorer.exe`, `ShellIconOverlayIdentifiers` | Cloud/creative suite icon overlays causing Explorer crashes & hangs |
| **8. Stability & Corruption** | Event Logs (`Kernel-PnP 219`, `Win32k 700/701`, `1000/1002`), WER archives, Minidumps, DNS | Silent GPU TDRs (`Kernel_141`), corrupt WinSxS payloads, Wi-Fi LSO resets |

---

## Built-In Safety Guarantees

This skill enforces strict guardrails in [`SKILL.md`](./SKILL.md) so an AI agent never bricks a machine:

1. **Measure First**: Zero changes before collecting baseline metrics, driver versions, and logs.
2. **Mandatory System Restore Point**: Creates a Windows System Restore Point (`Checkpoint-Computer`) before elevated changes.
3. **Fixed Backup Path (`C:\SystemDoctorBackups\`)**: Every `.reg` export and elevated transcript log is saved to a timestamped folder under `C:\SystemDoctorBackups\<yyyyMMdd-HHmmss>\`.
4. **Boot-Safe Filter Removal**: Never disables a kernel filter driver while it is still referenced in `Control\Class` `UpperFilters`/`LowerFilters`. Essential filters (`partmgr`, `WpdUpFltr`, `EhStorClass`) are preserved, a post-scan asserts `0` remaining references, and only then is `Start` changed.
5. **No Automatic BIOS Flashing + BitLocker Check**: AI agents are strictly forbidden from auto-flashing BIOS/UEFI firmware. Before advising any manual firmware update, the skill checks BitLocker status and AC power and warns the user to verify their BitLocker recovery key first.
6. **No GPU Downgrades & Protected School/Work Tools**: Prevents Windows Update from installing older display drivers over newer ones, verifies active DNS before touching DNS proxies, and sets exam/campus-print/VPN services to `Manual` rather than `Disabled`.
7. **Non-Elevated Shell Awareness**: Runs `HKCU` fixes directly and generates a syntax-validated (`Parser::ParseFile`) elevated `.ps1` script for the user when running in a non-admin shell.

---

## Repository Structure

```text
windows-system-doctor/
├── SKILL.md                          # Primary AI agent runbook & safety rules
├── README.md                         # Documentation & universal agent instructions
├── LICENSE                           # MIT License
├── scripts/
│   └── diagnose.ps1                  # Read-only 8-layer Windows diagnostic script
└── references/
    └── remediation-patterns.md       # Verified PowerShell snippets & pitfalls
```

---

## Contributing & License

Issues and pull requests for additional Windows OEM edge cases, safe remediation patterns, or diagnostic checks are welcome. Licensed under the [MIT License](./LICENSE).
