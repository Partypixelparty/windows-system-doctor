param(
    [switch]$CheckWU
)

$ErrorActionPreference = 'Continue'

Write-Output '=== 1. SYSTEM, BIOS, BITLOCKER & POWER ==='
$os = Get-CimInstance Win32_OperatingSystem
$cs = Get-CimInstance Win32_ComputerSystem
$bios = Get-CimInstance Win32_BIOS
$uptime = (Get-Date) - $os.LastBootUpTime
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin = ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

Write-Output ("Model: $($cs.Manufacturer) $($cs.Model) | SN: $($bios.SerialNumber)")
Write-Output ("OS: $($os.Caption) | Build: $($os.BuildNumber) | DisplayVersion: $((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').DisplayVersion)")
Write-Output ("BIOS: $($bios.SMBIOSBIOSVersion) ($($bios.ReleaseDate)) | LastBoot: $($os.LastBootUpTime) | Uptime: $([math]::Round($uptime.TotalHours,1))h | IsAdmin: $isAdmin")
Write-Output ((powercfg /getactivescheme | Out-String).Trim())
$bat = Get-CimInstance -Namespace root\wmi -ClassName BatteryStatus -ErrorAction SilentlyContinue | Select-Object -First 1
if ($bat) { Write-Output ("AC PowerOnline: $($bat.PowerOnline) | Charging: $($bat.Charging) | DischargeRate: $($bat.DischargeRate)") }
try {
  $blProp = (New-Object -ComObject Shell.Application).NameSpace("$env:SystemDrive\").Self.ExtendedProperty('System.Volume.BitLockerProtection')
  $blLabel = switch ($blProp) { 1 {'On (Protected)'} 2 {'Off'} 3 {'Encrypting'} 4 {'Decrypting'} 5 {'Suspended'} 6 {'On (Locked/Suspended)'} default {"Code $blProp"} }
  Write-Output ("BitLocker ($env:SystemDrive): $blLabel")
} catch { Write-Output 'BitLocker status unavailable.' }

Write-Output "`n=== 2. CPU, RAM CHANNELS & DISK ==="
Get-CimInstance Win32_Processor | Select-Object Name, NumberOfCores, NumberOfLogicalProcessors, MaxClockSpeed, CurrentClockSpeed | Format-List
$totalRAM = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
$freeRAM = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
$usedRAM = [math]::Round($totalRAM - $freeRAM, 2)
$dimms = @(Get-CimInstance Win32_PhysicalMemory)
Write-Output ("RAM: $usedRAM / $totalRAM GB ($([math]::Round(($usedRAM/$totalRAM)*100,1))% used) | DIMM Count: $($dimms.Count) (1 DIMM = Single-Channel!)")
$dimms | Select-Object DeviceLocator, BankLabel, @{N='GB';E={[math]::Round($_.Capacity/1GB,2)}}, ConfiguredClockSpeed, Manufacturer | Format-Table -AutoSize
Get-PhysicalDisk -ErrorAction SilentlyContinue | Select-Object FriendlyName, MediaType, BusType, HealthStatus, @{N='SizeGB';E={[math]::Round($_.Size/1GB,1)}} | Format-Table -AutoSize
Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | Select-Object DeviceID, VolumeName, @{N='SizeGB';E={[math]::Round($_.Size/1GB,1)}}, @{N='FreeGB';E={[math]::Round($_.FreeSpace/1GB,1)}}, @{N='FreePct';E={[math]::Round(($_.FreeSpace/$_.Size)*100,1)}} | Format-Table -AutoSize
$vbs = Get-CimInstance Win32_DeviceGuard -Namespace root\Microsoft\Windows\DeviceGuard -ErrorAction SilentlyContinue
if ($vbs) { Write-Output ("VBS Status: $($vbs.VirtualizationBasedSecurityStatus) | Running Services: $($vbs.SecurityServicesRunning -join ',')") }

Write-Output "`n=== 3. LIVE CPU / KERNEL / DPC / DISK METRICS ==="
Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation | Where-Object Name -eq '_Total' |
  Select-Object PercentProcessorTime, PercentPrivilegedTime, PercentDPCTime, PercentInterruptTime, PercentProcessorPerformance, ProcessorFrequency, DPCsQueuedPersec, InterruptsPersec | Format-List
Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory | Select-Object AvailableMBytes, PercentCommittedBytesInUse, PagesPersec | Format-List
Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk | Where-Object Name -eq '_Total' | Select-Object PercentDiskTime, CurrentDiskQueueLength | Format-List

Write-Output "`n=== 4. PROCESSES, HANDLE LEAKS & GROUPED USAGE ==="
$all = Get-Process
Write-Output ("Total Processes: $($all.Count) | Threads: $(($all | ForEach-Object {$_.Threads.Count} | Measure-Object -Sum).Sum) | Handles: $(($all | Measure-Object Handles -Sum).Sum)")
$all | Group-Object Name | ForEach-Object {
  [PSCustomObject]@{
    Name = $_.Name
    Count = $_.Count
    RAM_MB = [math]::Round(($_.Group | Measure-Object WorkingSet64 -Sum).Sum / 1MB, 1)
    CPU_s = [math]::Round(($_.Group | Measure-Object CPU -Sum).Sum, 1)
    Handles = ($_.Group | Measure-Object Handles -Sum).Sum
  }
} | Sort-Object RAM_MB -Descending | Select-Object -First 20 | Format-Table -AutoSize

Write-Output '--- Key UI / Audio / Sync Processes ---'
Get-Process -Name explorer,dwm,audiodg,OneDrive,OneDrive.Sync.Service,MsMpEng,SearchHost,ShellExperienceHost,StartMenuExperienceHost -ErrorAction SilentlyContinue |
  Select-Object Name, Id, @{N='RAM_MB';E={[math]::Round($_.WorkingSet64/1MB,1)}}, @{N='CPU_s';E={[math]::Round($_.CPU,1)}}, Handles | Format-Table -AutoSize

Write-Output "`n=== 5. AUTOSTART, SCHEDULED TASKS & NON-MS SERVICES ==="
Write-Output '--- HKCU Run ---'
Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue | Format-List
Write-Output '--- HKLM Run ---'
Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue | Format-List
Write-Output '--- HKLM WOW6432Node Run ---'
Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue | Format-List
Write-Output '--- Startup Folders ---'
Get-ChildItem "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup", "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup" -ErrorAction SilentlyContinue | Select-Object FullName
Write-Output '--- Non-MS Enabled Scheduled Tasks ---'
Get-ScheduledTask | Where-Object { $_.State -ne 'Disabled' -and $_.TaskPath -notmatch '^\\Microsoft\\' } |
  Select-Object TaskPath, TaskName, State | Format-Table -AutoSize
Write-Output '--- Non-System32 Running Services ---'
Get-CimInstance Win32_Service -Filter "State='Running'" | Where-Object { $_.PathName -notmatch 'Windows\\system32|Windows\\System32|svchost' } |
  Select-Object Name, DisplayName, StartMode, PathName | Format-Table -Wrap -AutoSize

Write-Output "`n=== 6. 3RD-PARTY KERNEL DRIVERS & CLASS FILTERS ==="
Get-CimInstance Win32_SystemDriver | Where-Object { $_.State -eq 'Running' -and $_.PathName } | ForEach-Object {
  $p = $_.PathName -replace '^\\\?\?\\','' -replace '^\\SystemRoot\\','C:\Windows\'
  $vi = if (Test-Path $p) { (Get-Item $p -ErrorAction SilentlyContinue).VersionInfo } else { $null }
  $comp = if ($vi) { $vi.CompanyName } else { 'Unknown' }
  if ($comp -notmatch 'Microsoft') {
    [PSCustomObject]@{ Name=$_.Name; Company=$comp; Version=if($vi){$vi.FileVersion}else{'-'}; StartMode=$_.StartMode; Path=$p }
  }
} | Sort-Object Company, Name | Format-Table -Wrap -AutoSize

Write-Output '--- Non-Default Upper/LowerFilters on Key Device Classes ---'
Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Control\Class' -ErrorAction SilentlyContinue | ForEach-Object {
  $p = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
  if ($p.UpperFilters -or $p.LowerFilters) {
    $u = ($p.UpperFilters -join ', ')
    $l = ($p.LowerFilters -join ', ')
    if ($u -notmatch '^(partmgr|kbdclass|mouclass|WpdUpFltr|)$' -or $l -notmatch '^(EhStorClass|)$') {
      [PSCustomObject]@{ Class=$p.Class; Guid=$_.PSChildName; UpperFilters=$u; LowerFilters=$l }
    }
  }
} | Format-Table -Wrap -AutoSize

Write-Output "`n=== 7. KEY HARDWARE DRIVERS, GRAPHICS FLAGS & EXPLORER EXTENSIONS ==="
Get-CimInstance Win32_PnPSignedDriver | Where-Object {
  $_.DeviceClass -in @('DISPLAY','NET','MEDIA','SCSIAdapter','System','Bluetooth','Biometric','Sensor') -and
  $_.Manufacturer -notmatch '^\(Standard|^Microsoft$'
} | Select-Object DeviceClass, DeviceName, DriverVersion, @{N='Date';E={if($_.DriverDate){$_.DriverDate.ToString('yyyy-MM-dd')}else{'-'}}}, Manufacturer |
  Sort-Object DeviceClass, DeviceName -Unique | Format-Table -Wrap -AutoSize

Write-Output '--- GPU / DWM Stutter Settings ---'
Write-Output ("EnableTransparency: " + (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction SilentlyContinue).EnableTransparency)
Write-Output ("DWM OverlayTestMode: " + (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' -ErrorAction SilentlyContinue).OverlayTestMode)
Write-Output ("GraphicsDrivers CABCOption: " + (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -ErrorAction SilentlyContinue).CABCOption)
Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0000' -Name PSR2Disable, Psr2DrrsEnable, Dpst6_3ApplyExtraDimming -ErrorAction SilentlyContinue | Format-List

Write-Output '--- ShellIconOverlayIdentifiers ---'
Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\ShellIconOverlayIdentifiers' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty PSChildName

Write-Output "`n=== 8. EVENT LOG ERRORS, CRASHES & DNS CHECK ==="
$since7 = (Get-Date).AddDays(-7)
Get-WinEvent -FilterHashtable @{LogName='System'; Level=1,2,3; StartTime=$since7} -MaxEvents 400 -ErrorAction SilentlyContinue |
  Group-Object ProviderName, Id, LevelDisplayName | Sort-Object Count -Descending | Select-Object -First 20 Count, Name | Format-Table -AutoSize

$since30 = (Get-Date).AddDays(-30)
Write-Output '--- App Crashes/Hangs (30d, Event 1000/1002) ---'
Get-WinEvent -FilterHashtable @{LogName='Application'; Id=1000,1002; StartTime=$since30} -MaxEvents 150 -ErrorAction SilentlyContinue |
  Select-Object -First 15 TimeCreated, Id, @{N='Msg';E={($_.Message -replace '\s+',' ').Substring(0,[math]::Min(160,($_.Message -replace '\s+',' ').Length))}} | Format-Table -Wrap -AutoSize

Write-Output ("Kernel-Power 41 (30d): " + @(Get-WinEvent -FilterHashtable @{LogName='System'; Id=41; StartTime=$since30} -ErrorAction SilentlyContinue).Count)
Write-Output ("Display 4101 TDR (30d): " + @(Get-WinEvent -FilterHashtable @{LogName='System'; Id=4101; StartTime=$since30} -ErrorAction SilentlyContinue).Count)
Write-Output ("Minidumps: " + @(Get-ChildItem 'C:\Windows\Minidump' -File -ErrorAction SilentlyContinue).Count)
Get-DnsClientServerAddress | Where-Object { $_.ServerAddresses.Count -gt 0 } | Select-Object InterfaceAlias, AddressFamily, ServerAddresses | Format-Table -AutoSize

if ($CheckWU) {
  Write-Output "`n=== 9. PENDING WINDOWS UPDATE DRIVERS ==="
  try {
    $au = New-Object -ComObject Microsoft.Update.Session
    $res = $au.CreateUpdateSearcher().Search("IsInstalled=0 and Type='Driver'")
    Write-Output ("Available driver updates: $($res.Updates.Count)")
    foreach ($u in $res.Updates) { Write-Output (" - $($u.Title)") }
  } catch { Write-Output ("WU error: $($_.Exception.Message)") }
}
