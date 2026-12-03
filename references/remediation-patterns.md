# Windows System Doctor — Remediation Patterns & Pitfalls

## 0. Mandatory Backup Folder & System Restore Point (Elevated)

Always create a fixed backup directory under `C:\SystemDoctorBackups\<timestamp>\`, start a transcript, create a System Restore Point, and export targeted registry keys before making any system changes:

```powershell
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backupDir = "C:\SystemDoctorBackups\$stamp"
New-Item -Path $backupDir -ItemType Directory -Force | Out-Null
Start-Transcript -Path (Join-Path $backupDir 'remediation.log') -Force | Out-Null

# Ensure System Restore is enabled on SystemDrive, then create a restore point
try {
  Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
  Checkpoint-Computer -Description "WindowsSystemDoctor_$stamp" -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
} catch {
  Write-Warning "System Restore Point note: $($_.Exception.Message)"
}
```

---

## 1. Checking UWP Packaged App StartupTasks (`HKCU`)

UWP/Store apps store startup state under:
`HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData\<PackageFamilyName>\<TaskId>`

- `State = 0` → Disabled by app
- `State = 1` → Disabled by user
- `State = 2` → **Enabled** (runs at login)

```powershell
$base = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'
Get-ChildItem $base -ErrorAction SilentlyContinue | ForEach-Object {
  $pkg = $_.PSChildName
  Get-ChildItem $_.PSPath -ErrorAction SilentlyContinue | ForEach-Object {
    $p = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
    if ($null -ne $p.State) {
      [PSCustomObject]@{ Package=$pkg; Task=$_.PSChildName; State=$p.State }
    }
  }
}
```

Set `State` to `1` (DWord) to disable an enabled (`2`) startup task.

---

## 2. Preventing Microsoft Edge Auto-Launch & Background Mode

Remove any `MicrosoftEdgeAutoLaunch_*` value under `HKCU:\Software\Microsoft\Windows\CurrentVersion\Run`, and set HKLM policies so Edge does not re-create it:

```powershell
$edgePol = 'HKLM:\Software\Policies\Microsoft\Edge'
if (-not (Test-Path $edgePol)) { New-Item -Path $edgePol -Force | Out-Null }
Set-ItemProperty -Path $edgePol -Name 'StartupBoostEnabled' -Value 0 -Type DWord
Set-ItemProperty -Path $edgePol -Name 'BackgroundModeEnabled' -Value 0 -Type DWord
```

---

## 3. Safe Removal of Orphaned Kernel `UpperFilters` (Boot-Critical!)

**Never** disable a kernel driver like `ProShieldPlusUsbFilter` while it is still listed in `UpperFilters` of `DiskDrive`, `SCSIAdapter`, `USB`, etc.—doing so can cause an inaccessible boot device or broken I/O.

Always export to `C:\SystemDoctorBackups\<timestamp>\`, strip only the target filter name (casting to `[string[]]` for `MultiString`), re-scan to assert 0 references remain, and only then change `sc.exe config`:

```powershell
& reg.exe export "HKLM\SYSTEM\CurrentControlSet\Services\<FilterName>" (Join-Path $backupDir "backup_<FilterName>.reg") /y

$classBase = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class'
Get-ChildItem $classBase | ForEach-Object {
  $props = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
  if ($null -ne $props.UpperFilters -and (@($props.UpperFilters) -contains '<FilterName>')) {
    [string[]]$remaining = @($props.UpperFilters | Where-Object { $_ -ine '<FilterName>' })
    if ($remaining.Count -gt 0) {
      Set-ItemProperty -Path $_.PSPath -Name 'UpperFilters' -Value $remaining -Type MultiString
    } else {
      Remove-ItemProperty -Path $_.PSPath -Name 'UpperFilters'
    }
  }
}

# Re-scan and assert 0 references remain before calling:
# sc.exe config <FilterName> start= demand
```

---

## 4. Intel Graphics & DWM Stutter Mitigation

For Intel Core / Core Ultra iGPUs experiencing UI micro-freezes or browser stutter (when the GPU driver itself is already current):

```powershell
$gpuKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0000'
if (Test-Path $gpuKey) {
  Set-ItemProperty -Path $gpuKey -Name 'PSR2Disable' -Value 1 -Type DWord
  Set-ItemProperty -Path $gpuKey -Name 'Psr2DrrsEnable' -Value 0 -Type DWord
  Set-ItemProperty -Path $gpuKey -Name 'Dpst6_3ApplyExtraDimming' -Value 0 -Type DWord
}
Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'CABCOption' -Value 0 -Type DWord
Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' -Name 'OverlayTestMode' -Value 5 -Type DWord
```

Note: `EnableTransparency = 0` under `HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize` may be reset by Windows themes/updates; verify after reboot.

---

## 5. Filtering Windows Update Drivers & BitLocker Firmware Check

- **Never install** older `Display` updates (compare `Win32_PnPSignedDriver` first).
- **Never auto-install/flash** `Firmware` / BIOS updates via the agent. Instead, check BitLocker and AC power, and guide the user to run BIOS updates manually after verifying their BitLocker recovery key:

```powershell
# Elevated BitLocker check before advising a manual BIOS/Firmware update
manage-bde -status $env:SystemDrive
# Also check AC power:
(Get-CimInstance -Namespace root\wmi -ClassName BatteryStatus -ErrorAction SilentlyContinue | Select-Object -First 1).PowerOnline
```

---

## 6. Installing OEM Driver Packages via `InfFiles.txt` + `pnputil`

Many OEM driver archives (Acer, Lenovo, etc.) include `InfFiles.txt` alongside `Setup_Driver.cmd` (which often blocks automation with `PAUSE`). Apply them cleanly and non-interactively with:

```powershell
$lines = Get-Content $infListPath | Where-Object { $_.Trim() -ne '' }
foreach ($relInf in $lines) {
  $fullInf = Join-Path $rootDir $relInf.Trim()
  if (Test-Path $fullInf) {
    & pnputil.exe /add-driver "$fullInf" /install
    # Exit codes 0 (OK), 3010 (reboot required), 259 (already up to date) are normal
  }
}
```

---

## 7. Monitoring Slow `DISM /RestoreHealth` Runs

If `DISM /Online /Cleanup-Image /RestoreHealth` appears stuck around `62–65%`, do not assume it hung—check the tail of `C:\Windows\Logs\CBS\CBS.log`. When DISM finds a `CorruptPayloadFile` with a missing local backup (`Falling back to WU`), it downloads the replacement payload from Microsoft Update (`WULib DownloadProgress`), which takes several minutes depending on connection speed.
