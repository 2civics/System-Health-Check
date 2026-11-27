# Security Audit & System Repair Studio

[![PowerShell 5.1 & 7.x](https://img.shields.io/badge/PowerShell-5.1%20%7C%207.x-5391FE?style=flat-square&logo=powershell&logoColor=white)](https://github.com/2civics/Security-Audit-System-Repair-Studio)
[![PowerShell Gallery](https://img.shields.io/powershellgallery/v/Invoke-Win11SecurityAuditAndRepair?style=flat-square&label=PSGallery&color=0078D4)](https://www.powershellgallery.com/packages/Invoke-Win11SecurityAuditAndRepair/)
[![Zero Dependencies](https://img.shields.io/badge/Dependencies-None-10B981?style=flat-square)](#requirements)
[![License: MIT](https://img.shields.io/badge/License-MIT-F59E0B?style=flat-square)](https://opensource.org/licenses/MIT)

A clean, modern Windows health check and PC repair tool with a **Windows Fluent Dark UI** and **zero external dependencies**. On launch, it elevates silently and runs **only non-destructive security, hardware, and stability scans**—nothing is modified until you choose to run all 12 repairs at once or trigger individual modules manually.

- **GitHub Repository:** [2civics/Security-Audit-System-Repair-Studio](https://github.com/2civics/Security-Audit-System-Repair-Studio)
- **PowerShell Gallery:** [Invoke-Win11SecurityAuditAndRepair](https://www.powershellgallery.com/packages/Invoke-Win11SecurityAuditAndRepair/)
- **Recommended Shortcut Tool:** [2civics/PowerShell-Desktop-Shortcut-Creator](https://github.com/2civics/PowerShell-Desktop-Shortcut-Creator)

---

## Table of Contents

- [Key Features](#key-features)
- [Requirements](#requirements)
- [Installation & Usage](#installation--usage)
- [Creating a Desktop Shortcut (Hidden Console)](#creating-a-desktop-shortcut-hidden-console)
- [The 12 Repair Modules](#the-12-repair-modules)
- [Tips & Tricks](#tips--tricks)
- [Troubleshooting](#troubleshooting)
- [Release Notes](#release-notes)
- [License](#license)

---

## Key Features

### Safe, Scan-Only Startup
When launched, the app automatically elevates to Administrator (preserving whichever PowerShell edition you started with) and hides the background console window. It **never** runs repairs automatically on startup. Instead, it performs a read-only Phase 1 audit in a background thread so the UI stays smooth and responsive:

- **Dynamic OS Detection:** Automatically detects and displays your exact Windows edition, release version (`DisplayVersion` / `ReleaseId`), full `Build.UBR`, architecture, and system uptime—no hardcoded OS labels.
- **System Posture Score (0–100):** Calculates an overall health summary based on encryption, Defender status, disk health, service path safety, and recent critical/error events.
- **BitLocker Encryption Check (`C:`):** Audits volume status, protection status, and encryption percentage.
- **Microsoft Defender & Ransomware Protection:** Checks Real-Time Protection, Controlled Folder Access (`Enabled`, `Audit Mode`, or `Disabled`), antivirus signature age, and last quick scan age.
- **Physical Storage Health (SMART):** Evaluates all attached physical drives (`Healthy` vs. non-healthy), model, media type, bus type, and capacity.
- **Unquoted Service Path Audit:** Scans third-party `Win32_Service` entries outside `C:\Windows\` for unquoted paths containing spaces (privilege escalation surface check).
- **24-Hour Event Log Harvest:** Pulls Critical, Error, and Warning events from `System` and `Application` logs with instant filter pills (`All`, `Critical & Errors`, `Warnings`) **before** any maintenance clears logs.
- **Repair Readiness Preview:** Pre-checks whether `C:\Windows.old` exists, which package managers are installed (`winget`, `choco`, `npm`, `pip`, `UniGetUI`), fixed drive letters, and crash dumps.

### Four-Tab Fluent Workspace
1. **Overview & Audit:** Posture score banner, 4 KPI cards, security control status pills, SMART drive cards, unquoted service path findings, and repair readiness summary.
2. **Event Logs (24h):** Filterable, sortable grid of recent Critical, Error, and Warning events.
3. **System Repairs (12):** Run all 12 maintenance routines sequentially with **Run All 12 Repairs**, or click **Run** on any individual card. Caution prompts protect destructive actions.
4. **Execution Console:** Real-time timestamped transcript with **Copy Log** and **Clear** controls.

---

## Requirements

- **OS:** Windows 10, Windows 11, or Windows Server (with Desktop Experience / WPF support)
- **PowerShell:** Windows PowerShell **5.1** (`powershell.exe`) or PowerShell **7.x** (`pwsh.exe`)
- **Privileges:** Administrator rights (automatically requested via UAC on launch)
- **Dependencies:** **None** — built purely on native Windows PowerShell cmdlets and built-in .NET/WPF assemblies.

---

## Installation & Usage

### Option 1: Install from PowerShell Gallery (Recommended)

#### Using PowerShellGet (PowerShell 5.1 & 7.x)
```powershell
Install-Script -Name Invoke-Win11SecurityAuditAndRepair -Scope CurrentUser
```

Run it directly after installing:
```powershell
Invoke-Win11SecurityAuditAndRepair.ps1
```

#### Using PSResourceGet (PowerShell 7.4+)
```powershell
Install-PSResource -Name Invoke-Win11SecurityAuditAndRepair -Scope CurrentUser
```

> **Note:** If PowerShell asks to trust `PSGallery` or install `NuGet`, press **Y** and **Enter** (or see [Troubleshooting](#troubleshooting)).

---

### Option 2: Download or Clone from GitHub

```powershell
git clone https://github.com/2civics/Security-Audit-System-Repair-Studio.git
cd Security-Audit-System-Repair-Studio
```

If you downloaded the `.ps1` file manually in a browser, unblock it first so Windows does not flag it as an internet download:
```powershell
Unblock-File -Path .\Invoke-Win11SecurityAuditAndRepair.ps1
```

Then run it:
```powershell
.\Invoke-Win11SecurityAuditAndRepair.ps1
```

---

## Creating a Desktop Shortcut (Hidden Console)

### Recommended Method: Use `PowerShell-Desktop-Shortcut-Creator`

For the easiest setup—with custom icons, automatic hidden/minimized window options, and zero manual path typing—use:

👉 **[PowerShell-Desktop-Shortcut-Creator](https://github.com/2civics/PowerShell-Desktop-Shortcut-Creator)**

Just point it to your installed script (or local `.ps1` file), choose hidden/elevated launch options, and let it build a clean Desktop shortcut for you.

---

### Manual PowerShell Commands (Starts Hidden)

If you prefer creating the shortcut directly in PowerShell, use one of the commands below. Both set `WindowStyle = 7` on the `.lnk` file **and** pass `-WindowStyle Hidden -STA -HiddenHost` so the script launches cleanly without leaving a console window sitting behind the Fluent UI.

#### A. Shortcut for the PowerShell Gallery Version
Run this in **PowerShell 5.1 or 7.x** (automatically finds the installed PSGallery script path and prefers `pwsh.exe` if installed, falling back to `powershell.exe`):

```powershell
$ScriptPath = $null
if (Get-Command Invoke-Win11SecurityAuditAndRepair.ps1 -ErrorAction SilentlyContinue) {
    $ScriptPath = (Get-Command Invoke-Win11SecurityAuditAndRepair.ps1).Source
} elseif (Get-Command Get-InstalledScript -ErrorAction SilentlyContinue) {
    $inst = Get-InstalledScript -Name Invoke-Win11SecurityAuditAndRepair -ErrorAction SilentlyContinue
    if ($inst) { $ScriptPath = Join-Path $inst.InstalledLocation "$($inst.Name).ps1" }
} elseif (Get-Command Get-InstalledPSResource -ErrorAction SilentlyContinue) {
    $res = Get-InstalledPSResource -Name Invoke-Win11SecurityAuditAndRepair -ErrorAction SilentlyContinue
    if ($res) { $ScriptPath = Join-Path $res.InstalledLocation "$($res.Name).ps1" }
}

if (-not $ScriptPath -or -not (Test-Path -LiteralPath $ScriptPath)) {
    throw "Could not locate Invoke-Win11SecurityAuditAndRepair.ps1. Install it from PSGallery first."
}

$HostExe  = if (Get-Command pwsh.exe -ErrorAction SilentlyContinue) { (Get-Command pwsh.exe).Source } else { "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" }
$Desktop  = [Environment]::GetFolderPath("Desktop")
$LnkPath  = Join-Path $Desktop "Security Audit & Repair Studio.lnk"

$WshShell = New-Object -ComObject WScript.Shell
$Shortcut = $WshShell.CreateShortcut($LnkPath)
$Shortcut.TargetPath       = $HostExe
$Shortcut.Arguments        = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File `"$ScriptPath`" -HiddenHost"
$Shortcut.WorkingDirectory = Split-Path -Path $ScriptPath -Parent
$Shortcut.WindowStyle      = 7  # 7 = Minimized/hidden initial launch window
$Shortcut.IconLocation     = "$HostExe,0"  # Tip: use "$env:SystemRoot\System32\imageres.dll,73" for a shield icon
$Shortcut.Description      = "Windows Security Audit & System Repair Studio"
$Shortcut.Save()

Write-Host "Shortcut created: $LnkPath" -ForegroundColor Green
```

#### B. Shortcut for a Local `.ps1` File (GitHub Clone / Manual Download)
Replace `C:\Tools\Invoke-Win11SecurityAuditAndRepair.ps1` with the actual path to your downloaded script:

```powershell
$ScriptPath = "C:\Tools\Invoke-Win11SecurityAuditAndRepair.ps1"
$HostExe    = if (Get-Command pwsh.exe -ErrorAction SilentlyContinue) { (Get-Command pwsh.exe).Source } else { "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" }
$Desktop    = [Environment]::GetFolderPath("Desktop")
$LnkPath    = Join-Path $Desktop "Security Audit & Repair Studio.lnk"

$WshShell = New-Object -ComObject WScript.Shell
$Shortcut = $WshShell.CreateShortcut($LnkPath)
$Shortcut.TargetPath       = $HostExe
$Shortcut.Arguments        = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File `"$ScriptPath`" -HiddenHost"
$Shortcut.WorkingDirectory = Split-Path -Path $ScriptPath -Parent
$Shortcut.WindowStyle      = 7
$Shortcut.IconLocation     = "$env:SystemRoot\System32\imageres.dll,73"
$Shortcut.Description      = "Windows Security Audit & System Repair Studio"
$Shortcut.Save()

Write-Host "Shortcut created: $LnkPath" -ForegroundColor Green
```

#### C. Force Windows PowerShell 5.1 Specifically
If you have PowerShell 7 installed but want the shortcut to always use built-in Windows PowerShell 5.1, set:
```powershell
$HostExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
```

---

## The 12 Repair Modules

| # | Module | What It Does | Caution Prompt? |
|---:|---|---|---|
| **1** | **Windows Update Cache Reset** | Stops `wuauserv`, `bits`, `cryptsvc`, `appidsvc`; removes old `.bak`/`.old` folders; renames `SoftwareDistribution` & `catroot2` to `.bak`; restarts services. | No |
| **2** | **Temp, Recycle Bin & Network Reset** | Clears User, System, and `LocalAppData\Temp`; empties Recycle Bin; flushes DNS, ARP cache, and NetBIOS name table. | No |
| **3** | **Delivery Optimization Cache** | Stops `dosvc`, purges cached peer/update delivery files, and restarts `dosvc`. | No |
| **4** | **Package Manager Caches** | Cleans detected caches for `UniGetUI`, `winget`, `choco`, `npm`, and `pip`. Skips cleanly if none are found. | No |
| **5** | **Crash Dumps, WER & CBS Logs** | Removes `Minidump`, `MEMORY.DMP`, Windows Error Reporting files, and old `CBS\*.log` files. | No |
| **6** | **Windows Prefetch Cache** | Purges `.pf` files in `C:\Windows\Prefetch` so Windows rebuilds fresh launch profiles. | No |
| **7** | **Font, Icon & Thumbnail Caches** | Stops `FontCache`, deletes `FontCache`, `GDIPFONTCACHEV1.DAT`, `thumbcache_*.db`, and `iconcache_*.db`, then restarts `FontCache`. | No |
| **8** | **Flush Windows Event Viewer Logs** | Clears populated Event Viewer channels via `wevtutil.exe cl`. *(Your current 24h audit snapshot stays visible in the app!)* | **Yes** |
| **9** | **Official `Windows.old` Cleanup** | Invokes Windows' official Disk Cleanup (`cleanmgr.exe /sagerun:777`) via the `Previous Installations` handler (`SetupCln.dll`) and cleans up temporary registry flags afterward. | **Yes** *(when present)* |
| **10** | **Purge Oldest Shadow Copy** | Deletes only the oldest Volume Shadow Copy on `C:` via `vssadmin`. Skips cleanly if none exist. | **Yes** |
| **11** | **Optimize Fixed Drives** | Runs `Optimize-Volume -ReTrim -Defrag` across all fixed drives with drive letters. | No |
| **12** | **Update Defender & Refresh Status** | Runs `Update-MpSignature` and refreshes Real-Time Protection, Controlled Folder Access, signature age, and scan age in the Overview tab. | No |

---

## Tips & Tricks

- **Use It Strictly as a Health Monitor:** Simply launch the app and click **Rescan Audit Only** whenever you want a non-destructive snapshot of your PC's security posture, disk SMART health, and recent errors—no repairs ever run unless you click them.
- **Check Event Logs Before Flushing:** Run the initial scan first, open the **Event Logs (24h)** tab, and review any Critical/Error entries. Even if you later run **Repair #8 (Flush Event Viewer Logs)**, the 24-hour snapshot captured on startup stays visible inside the UI until you close or rescan.
- **Copy Diagnostics Easily:** Switch to **Execution Console** and click **Copy Log** to grab the full timestamped transcript for troubleshooting notes or support tickets.
- **Think Twice Before Removing `Windows.old`:** Repair #9 uses Microsoft's official Disk Cleanup handler, which permanently deletes `C:\Windows.old` and removes the Windows rollback option (normally available for 10 days after a feature upgrade). Only run it once you are certain your current Windows build is stable.
- **Pinning to the Start Menu or Taskbar:**
  1. Create your `.lnk` shortcut using `PowerShell-Desktop-Shortcut-Creator` or the commands above.
  2. Copy that `.lnk` file into `%APPDATA%\Microsoft\Windows\Start Menu\Programs\` to make it searchable from the Start Menu and pinnable to Start or Taskbar.
- **Quick Launch via `Win + R`:** If installed from the PowerShell Gallery, press `Win + R` and run:
  ```text
  powershell -WindowStyle Hidden -STA -ExecutionPolicy Bypass -File "%USERPROFILE%\Documents\WindowsPowerShell\Scripts\Invoke-Win11SecurityAuditAndRepair.ps1" -HiddenHost
  ```
  *(Use `Documents\PowerShell\Scripts\` if installed under PowerShell 7.)*
- **Handling Unquoted Service Paths Safely:** If the audit flags a third-party service path, do **not** blindly modify system services. Always verify the exact executable path in `HKLM:\SYSTEM\CurrentControlSet\Services\<ServiceName>\ImagePath` and test or apply vendor updates before quoting paths manually.

---

## Troubleshooting

### 1. `"running scripts is disabled on this system"` (Execution Policy Error)
Windows blocks local PowerShell scripts by default under the `Restricted` execution policy.
- **Fix for your user account:**
  ```powershell
  Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
  ```
- **Or unblock a downloaded script:**
  ```powershell
  Unblock-File -Path .\Invoke-Win11SecurityAuditAndRepair.ps1
  ```
- **Note:** Using the Desktop shortcut commands above passes `-ExecutionPolicy Bypass` for that launch only, avoiding permanent global changes.

### 2. A Console Window Briefly Flashes on Windows 11
On Windows 11, if **Windows Terminal** is set as your default terminal application (`Settings -> System -> For developers -> Terminal` or Windows Terminal Settings -> *Default terminal application*), Windows Terminal sometimes briefly displays a tab/window even when `-WindowStyle Hidden` is passed to `powershell.exe` or `pwsh.exe`.
- **Fixes:**
  - Launch via the `.lnk` shortcut with `WindowStyle = 7` (Minimized) + `-WindowStyle Hidden` + `-HiddenHost` (the script hides its owned `conhost` window immediately).
  - Or launch directly with `conhost.exe` in your shortcut target for zero Windows Terminal tab flash:
    - Target: `C:\Windows\System32\conhost.exe`
    - Arguments: `--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "C:\Path\To\Invoke-Win11SecurityAuditAndRepair.ps1" -HiddenHost`

### 3. `"Administrator privileges and STA mode are required"` Warning
This appears if you paste the script directly into an unsaved PowerShell ISE/terminal buffer where `$PSCommandPath` is empty, so the script cannot relaunch itself.
- **Fix:** Save the code as a `.ps1` file first, or open PowerShell **as Administrator** before running.

### 4. `Install-Script` Fails or Says `PSGallery` Is Untrusted / Missing `NuGet`
On fresh Windows installations, `PowerShellGet` may need the NuGet provider or repository trust configured:
```powershell
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope CurrentUser
Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
Install-Script -Name Invoke-Win11SecurityAuditAndRepair -Scope CurrentUser
```

### 5. Installed from PSGallery, but `Invoke-Win11SecurityAuditAndRepair.ps1` Is Not Recognized
Your PowerShell Scripts folder is not yet in your `PATH` environment variable.
- **Fix (PowerShell 5.1):**
  ```powershell
  & "$env:USERPROFILE\Documents\WindowsPowerShell\Scripts\Invoke-Win11SecurityAuditAndRepair.ps1"
  ```
- **Fix (PowerShell 7.x):**
  ```powershell
  & "$env:USERPROFILE\Documents\PowerShell\Scripts\Invoke-Win11SecurityAuditAndRepair.ps1"
  ```
- Or use the [Shortcut Command (Option A)](#a-shortcut-for-the-powershell-gallery-version), which locates the script automatically regardless of `PATH`.

### 6. BitLocker Shows `Unavailable` or `Not Managed`
- **Why:** Windows Home editions (using simplified Device Encryption without the full `BitLocker` PowerShell cmdlets), virtual machines without a virtual TPM, or custom OS images missing the BitLocker feature will not return `Get-BitLockerVolume` data.
- **Impact:** Harmless—all other security checks and all 12 repairs continue to work normally.

### 7. Defender or Controlled Folder Access Shows `Unavailable` / `Disabled`
- **Why:** If you use a third-party antivirus suite, Microsoft Defender automatically switches to passive/disabled mode. Controlled Folder Access is also off by default in Windows unless enabled under **Windows Security → Virus & threat protection → Ransomware protection**.

### 8. `Windows.old` Cleanup Reports Residual Files After Running
- **Why:** Microsoft's official `cleanmgr.exe` / `SetupCln.dll` engine occasionally marks locked hardlinks or junctions inside `C:\Windows.old` for deletion on the next restart.
- **Fix:** Reboot Windows once; any remaining locked stubs are cleared automatically during startup.

### 9. Package Manager Caches Report `Skipped`
- **Why:** `choco`, `npm`, and `pip` are only purged if their CLI tools are accessible on `PATH`, and `winget` / `UniGetUI` are only cleaned if their local cache directories exist.

---

## Release Notes

### What's New in v2.2.0
- **Adaptive Auto / Dark / Light Theme Engine:** Added live Windows Light/Dark mode detection (`AppsUseLightTheme`) with real-time `UserPreferenceChanged` synchronization and native DWM dark/light title bar & rounded corner support.
- **Theme Switcher in Header:** Added an **Auto | Dark | Light** segmented pill control in the top header bar, plus an optional `-Theme Auto|Dark|Light` startup parameter preserved across UAC elevation.
- **PowerShell 5.1 BOM-Safe Encoding:** Converted all script strings and UI punctuation to pure 7-bit ASCII so PowerShell 5.1 and PowerShell 7.x parse the `.ps1` file cleanly whether saved with or without a UTF-8 BOM.

### What's New in v2.1.0
- **Dynamic OS Detection:** Removed all hardcoded Windows 11 labels across the window title, navigation brand header, footer, and audit summaries. Now detects and displays your exact Windows edition, release version (`DisplayVersion` / `ReleaseId`), full `Build.UBR`, architecture, and uptime at runtime.
- **Hidden Console Launch & Elevation:** Added `-WindowStyle Hidden` across both UAC elevation and STA relaunch, paired with Win32 `ShowWindow(SW_HIDE)` for owned consoles so the elevated host starts hidden without leaving a console window behind the UI.

### What's New in v2.0.0
- **Windows Fluent Dark UI:** Rebuilt into an interactive, zero-dependency WPF studio featuring four views (`Overview & Audit`, `Event Logs (24h)`, `System Repairs (12)`, and `Execution Console`), DWM dark title bar styling, vector iconography, and a 0–100 System Posture Score.
- **Scan-Only Startup:** Auto-elevates and runs only non-destructive Phase 1 audits on launch—zero system changes are applied until you choose to run repairs.
- **All-at-Once or Individual Repairs:** Run all 12 maintenance modules sequentially via **Run All 12 Repairs**, or run any single module manually with real-time status pills, async background runspaces (no UI freezing), and confirmation modals for destructive actions.
- **Official `Windows.old` Cleanup:** Replaced direct `rd /s /q` deletion with Windows' official Disk Cleanup (`cleanmgr.exe /sagerun:777`) via the `Previous Installations` VolumeCaches handler (`SetupCln.dll`), cleaning up temporary `StateFlags0777` registry entries before and after execution.
- **PowerShell 5.1 & 7.x Compatibility:** Preserves your active `powershell.exe` or `pwsh.exe` host and enforces STA mode automatically on elevation.

### What's New in v1.0.0
- **Initial Release:** Self-elevating Phase 1 security and system health audit (BitLocker, Controlled Folder Access, physical drive SMART health, unquoted service paths, and 24-hour critical events) paired with a 12-step system repair and cache-reset routine.

---

## License

Released under the [MIT License](https://opensource.org/licenses/MIT).
