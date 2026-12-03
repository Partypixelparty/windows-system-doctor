---
name: windows-system-doctor
description: >-
  Comprehensive Windows 10/11 performance, UI lag, stability, driver, and kernel-bloat
  diagnostics and safe remediation workflow. Use when the user reports a slow Windows PC
  or laptop, UI bugs/stuttering/freezes, high CPU/RAM/kernel overhead, driver issues,
  startup/background bloat, or asks for a full system health audit and cleanup.
---

# Windows System Doctor

Systematic procedure for any AI agent to diagnose why a Windows 10/11 machine is slow, laggy, or buggy, identify hidden hardware/driver/kernel bottlenecks, and safely fix them without breaking boot, networking, or required apps.

## Core Safety Rules

1. **Measure before changing**: Never guess the bottleneck. Always collect live metrics, driver versions, kernel drivers, and event logs first.
2. **Mandatory System Restore Point**: Before applying any elevated system, registry, service, or driver changes, create a System Restore Point (`Checkpoint-Computer -Description "WindowsSystemDoctor Backup" -RestorePointType MODIFY_SETTINGS`). If System Restore is disabled on the system drive, enable it for that drive first or warn the user explicitly before proceeding.
3. **Fixed Backup Directory (`C:\SystemDoctorBackups\`)**: Store all registry exports (`reg.exe export ... /y`), filter-driver state snapshots, and remediation transcript logs inside a timestamped folder under **`C:\SystemDoctorBackups\<yyyyMMdd-HHmmss>\`**—never rely solely on ephemeral temp directories.
4. **Never break boot or storage (`UpperFilters` / `LowerFilters`)**:
   - Export targeted registry keys to `C:\SystemDoctorBackups\` before modifying services, `Control\Class` filters, or shell extensions.
   - Before disabling a filter driver (e.g., OEM USB/Disk `UpperFilters`), strip only the target filter from all `HKLM:\SYSTEM\CurrentControlSet\Control\Class\*` `UpperFilters`/`LowerFilters` arrays **while preserving essential filters like `partmgr` and `WpdUpFltr`**, re-scan to confirm `0` remaining references, and only then change its service `Start` mode.
5. **No Automatic BIOS / Firmware Flashing + Mandatory BitLocker Check**:
   - **Never** flash or stage BIOS/UEFI firmware updates automatically as an agent.
   - Before recommending any manual BIOS/firmware update, perform a **BitLocker status check** (`manage-bde -status` when elevated, or `Shell.Application` `System.Volume.BitLockerProtection` when non-elevated) and verify AC power status. If BitLocker is active, explicitly instruct the user to back up their BitLocker recovery key (or suspend BitLocker) and connect AC power before updating firmware manually.
6. **Protect GPU and DNS/VPN/School Tools**:
   - **GPU Drivers**: Never let Windows Update install an older display driver over a newer one (compare `DriverVersion` and `DriverDate` first).
   - **DNS/VPN**: Before stopping or removing a DNS proxy (e.g., NextDNS, AdGuard), verify interface DNS servers (`Get-DnsClientServerAddress`) are not pinned to `127.0.0.1`, and re-test `Resolve-DnsName` immediately after stopping.
   - **Required Apps**: Set school, exam, or enterprise tools (e.g., Safe Exam Browser, campus print clients, VPNs) to `Manual` (`demand`), never `Disabled`, unless the user explicitly asks to uninstall them.
7. **Respect elevation boundaries**:
   - Run user-scope (`HKCU`, `%TEMP%`, user scheduled tasks) fixes directly.
   - If the agent shell is non-elevated (`IsAdmin -eq $false`), write a single self-logging, syntax-checked (`Parser::ParseFile`) `.ps1` script for the user to run in an elevated Terminal (`Win + X -> Terminal (Administrator)`).

---

## Workflow

### Phase 1: Deep System Diagnosis

Run the bundled read-only diagnostic script first:
- [diagnose.ps1](./scripts/diagnose.ps1) (pass `-CheckWU` if you also want pending Windows Update driver listings; skip `-CheckWU` for a fast ~10s baseline).

Check all six layers—most "Windows is slow" issues hide in layers 3–6, not just RAM %:

1. **Hardware, BitLocker & Power Bottlenecks**:
   - CPU model, core topology (e.g., low-wattage U-series with only 2 P-cores), and live `PercentProcessorPerformance` / `ProcessorFrequency` (check for battery power/thermal throttling).
   - RAM layout: check `Win32_PhysicalMemory` count & channels (**single-channel RAM** halves iGPU bandwidth and causes Windows 11 UI lag even with 32 GB).
   - Disk type, health, free space (`<15%` hurts NVMe), **BitLocker protection status**, and `VBS`/`HVCI` status.
2. **Process, Handle & I/O Contention**:
   - Group processes by name (`WorkingSet64`, `CPU`, `Handles`, `Count`). Watch for Chromium/Electron/WebView2 sprawl (`msedgewebview2`, browsers, Discord, Teams).
   - Watch for handle leaks (e.g., `audiodg.exe` > 1,000 handles from faulty Audio APOs; `explorer.exe` high CPU/handles).
   - Check if `Desktop`/`Documents` live inside `OneDrive` while running heavy dev/build workloads (triggers simultaneous `OneDrive` + `MsMpEng` + `Search` thrashing).
3. **Autostart, Tasks & Services**:
   - Inspect `HKCU`/`HKLM`/`WOW6432Node` `Run`, Startup folders, Scheduled Tasks (non-Microsoft), and UWP `AppModel\SystemAppData` `StartupTasks` (`State`: `2` = Enabled, `1` = DisabledByUser, `0` = DisabledByApp).
4. **Hidden Kernel Overhead (Crucial!)**:
   - Check `PercentPrivilegedTime` vs `PercentProcessorTime`, `InterruptsPersec`, and `DPCsQueuedPersec`. High kernel CPU (`>30–50%` of total CPU) points to filter drivers.
   - List running 3rd-party kernel drivers (`Win32_SystemDriver` where file `CompanyName` does not match `Microsoft`), file-system minifilter altitudes, and `Control\Class` `UpperFilters`/`LowerFilters` (e.g., leftover OEM security/USB filters, VPN/DNS drivers).
5. **Driver, Firmware & Graphics Audit**:
   - Compare installed driver dates/versions (`Win32_PnPSignedDriver`) and BIOS (`Win32_BIOS`) against platform age—flag >1.5-year-old Storage (`iaStorVD`), Power/Thermal (`IPF`/`DPTF`), Serial IO (`iaLPSS2`), Sensor Hub (`ISH`), and Audio (`Realtek`) drivers.
   - Inspect Intel/AMD/NVIDIA display keys for UI-stutter features: Intel **PSR2** (`PSR2Disable`, `Psr2DrrsEnable`), **DPST/CABC** (`Dpst6_3ApplyExtraDimming`, `CABCOption`), and Windows **MPO** (`HKLM:\SOFTWARE\Microsoft\Windows\Dwm\OverlayTestMode`).
6. **Stability, Crashes & Shell Extensions**:
   - Check System/Application Event Logs (last 14–30 days) for `Kernel-Power 41`, `Display 4101` (TDR), `Kernel-PnP 219`, `Win32k 700/701`, Wi-Fi driver resets (`Netwtw*`), `Application Error 1000`, `Application Hang 1002`.
   - Check `C:\ProgramData\Microsoft\Windows\WER\ReportArchive` and `C:\Windows\Minidump` for silent `Kernel_141`/`1a8`/`1b8` GPU dumps and `AppCrash_Explorer.EXE`.
   - Check Explorer loaded non-MS DLLs and `ShellIconOverlayIdentifiers` (e.g., cloud-sync / Adobe `AccExtIco*` conflicts).

---

### Phase 2: Root-Cause Report & Scoping

Summarize findings clearly for the user before making system changes:
- Separate **hardware limits** (e.g., 15W CPU, single-channel RAM) from **fixable software/driver/kernel issues**.
- Propose concrete fixes ordered by impact, and respect explicit user constraints ("fix X and Y only" vs. "fix everything").

---

### Phase 3: Safe Remediation

Consult [remediation-patterns.md](./references/remediation-patterns.md) for verified PowerShell templates and edge-case handling.

Apply only the agreed fixes in this order:
1. **User-Scope Fixes (`HKCU`, no admin needed)**:
   - Remove unwanted `HKCU\...\Run` entries, disable UWP `StartupTasks` (`State = 1`) and user Scheduled Tasks.
   - Optionally disable `EnableTransparency = 0` to relieve iGPU bandwidth, clean `%TEMP%`, and stop unwanted user-space overlay apps.
2. **System-Scope Fixes (Elevated Admin script)**:
   - Create `C:\SystemDoctorBackups\<timestamp>\` for transcript logs and `.reg` exports.
   - Create a **System Restore Point** (`Checkpoint-Computer`) before editing HKLM/services/drivers.
   - Export targeted registry keys to `C:\SystemDoctorBackups\<timestamp>\`.
   - Remove unwanted `HKLM`/`WOW6432Node` `Run` entries; set Edge `StartupBoostEnabled = 0` and `BackgroundModeEnabled = 0` policies if Edge auto-launches unwantedly.
   - Set unwanted services to `Manual` (`sc.exe config "<name>" start= demand`) and stop them; catch `Error 5` gracefully on Windows-protected MSIX/PPL services (e.g., `GamingServices`).
   - Safely unhook orphaned OEM kernel `UpperFilters` (verify 0 references remain before changing `Start` mode) and disable standalone unused filter drivers.
   - **Audio & Sensor cleanup**: Stop buggy APO services (e.g., `DtsApo4Service`), restart `Audiosrv` to clear `audiodg.exe` handle leaks, cycle errored PnP sensor devices (`Disable-PnpDevice` -> `Enable-PnpDevice`) + `pnputil /scan-devices`.
   - **UI/GPU stutter fixes**: Disable MPO (`OverlayTestMode = 5`), Intel PSR2 (`PSR2Disable = 1`, `Psr2DrrsEnable = 0`), and adaptive dimming (`CABCOption = 0`, `Dpst6_3ApplyExtraDimming = 0`).
   - **Explorer & WER cleanup**: Remove problematic 3rd-party `ShellIconOverlayIdentifiers`, clean `C:\Windows\Temp` and WER archives older than 7 days.
   - **System integrity repair**: Run `DISM /Online /Cleanup-Image /RestoreHealth` and `sfc /scannow`.
     - *Note*: `DISM` and Windows Update COM searches can appear paused for several minutes while downloading replacement payloads—monitor `C:\Windows\Logs\CBS\CBS.log` instead of prematurely killing the terminal.
3. **OEM Driver Updates & Manual BIOS Guidance (when outdated)**:
   - If the OEM portal fails to auto-detect in the user's browser, use browser automation with the exact `Win32_BIOS.SerialNumber` and `Win32_ComputerSystem.Model` to fetch strictly newer official driver packages.
   - Inspect extracted archives before running anything; install INF-based OEM drivers using their manifest (`InfFiles.txt` + `pnputil /add-driver "<inf>" /install`).
   - **Never auto-flash BIOS/Firmware**: If a newer BIOS/Firmware update is available, report the BitLocker status check + recovery key warning + AC power requirement and let the user install the BIOS update manually via Windows Update or the OEM utility.

---

### Phase 4: Post-Reboot Verification

After the user reboots, run [diagnose.ps1](./scripts/diagnose.ps1) (or targeted checks) and verify:
- **Processes / Threads / Handles** and **`PercentPrivilegedTime` / `InterruptsPersec`** dropped.
- Target kernel filters show `Stopped` or `NOT LOADED`, and `UpperFilters` no longer contain removed filters.
- New **driver versions** are active.
- **`audiodg.exe`** handle count is normal (< ~500) and **`Kernel-PnP 219`** warnings stopped or dropped.
- **DNS resolution** (`Resolve-DnsName`) works cleanly.
- Report exact before/after metrics and any setting Windows reset on reboot (e.g., `EnableTransparency`) so the user has full transparency.
