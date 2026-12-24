#Requires -Version 5.1
<#
.SYNOPSIS
    Installs andon for this user (%LOCALAPPDATA%\Programs\andon). Running it again with a new version updates andon.

.DESCRIPTION
    Installs the andon.ps1 that is in the same folder as this script. Downloads nothing.
    Needs no administrator rights. Does not change the execution policy of the user or the PC (the shortcuts start only andon's process with Bypass).
    Double-clicking install.cmd in the same folder also runs this script.

    1. Tells a running andon to exit (with the named event Local\andon-exit) and waits until the mutex Local\andon is gone
    2. Copies the files (Get-AndonPayload) and removes the mark of downloaded files (Mark of the Web)
    3. Creates a shortcut to andon in the Start menu. For a new installation, it does not create the shortcut in the Startup folder (start at sign-in);
       "Start at sign-in" in andon's tray menu does that. For an update, it rewrites that shortcut if it exists
    4. Registers andon in the "Installed apps" of Windows (Uninstall\tbshiki.andon in HKCU)
    5. Starts andon

.PARAMETER Uninstall
    Closes andon, and deletes the shortcuts, the registry keys that andon and Windows created, and the installed files.

.PARAMETER NoStartup
    Deletes the shortcut that starts andon at sign-in, if there is one.
    Without it, a new installation does not create that shortcut, and an update keeps things as they were (with or without the shortcut).

.PARAMETER PauseOnError
    After a failure, waits for the Enter key before closing, so that the reason can be read.
    Used when uninstalling from "Installed apps" (in the registered uninstall command).

.EXAMPLE
    Example: powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1

.EXAMPLE
    Example: powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\Programs\andon\install.ps1" -Uninstall
#>
[CmdletBinding()]
param(
    [switch]$Uninstall,
    [switch]$NoStartup,
    [switch]$PauseOnError
)

# The messages, in Japanese and English (andon-text.ps1). The installer follows the display language of Windows.
# Without the file, uninstalling still works and shows the keys of the messages
$script:InstallTextLoaded = $false
$script:InstallTextError = ''
try {
    . (Join-Path $PSScriptRoot 'andon-text.ps1')
    $script:InstallTextLoaded = $true
}
catch {
    $script:InstallTextError = $_.Exception.Message
    if (-not (Get-Command Get-AndonText -CommandType Function -ErrorAction SilentlyContinue)) {
        function Get-AndonText { param([string]$Key, [object[]]$Values = @()) return (@($Key) + @($Values)) -join ' ' }
    }
}

# ---------------------------------------------------------------------------
# The part that does not depend on the real locations (can be dot-sourced and tested alone)
# ---------------------------------------------------------------------------

function Get-AndonPayload {
    <# The files to distribute, which go into the zip of a release. For installing, andon.ps1 is required, and the others are copied if they are there.
       The names may have only letters, digits, and . _ - (before extracting the zip of an update, an older andon accepts only names of this form)
       - install.cmd: runs install.ps1 with a double-click
       - README.txt: how to install, for people who open the zip
       - andon.png: the icon shown as the sender of notifications (andon.ico is for the window and the shortcuts)
       - andon-codex-hook.ps1: called from Codex's hooks, writes the state of Codex sessions. Do not rename it
         (the user's ~/.codex/hooks.json contains the path of the installed file, and Codex trusts that command)
       - andon-device-bridge.ps1: the bridge to external devices. andon runs it while the option in the tray menu is on
       - andon-text.ps1: the text that andon and the installer show, in Japanese and English
       - andon-claude-hook.ps1: called from Claude Code's hooks, writes the times before and after a compaction. Do not rename it
         (the user's settings.json of Claude Code contains the path of the installed file) #>
    return @('andon.ps1', 'install.ps1', 'install.cmd', 'README.txt', 'andon.ico', 'andon.png', 'LICENSE', 'andon-codex-hook.ps1', 'andon-device-bridge.ps1', 'andon-claude-hook.ps1', 'andon-text.ps1')
}

function New-AndonPackage {
    <# Packs the files into a zip (andon-<version>.zip) and returns its path. Used by the release workflow.
       Unlike installing, this throws if any of the files is missing (so that an incomplete zip is not released) #>
    param([string]$SourceDir, [string]$OutDir, [string]$Version)
    if ($Version -notmatch '^\d+\.\d+\.\d+\z') { throw (Get-AndonText 'install.badVersion' $Version) }
    $files = foreach ($name in Get-AndonPayload) {
        $path = Join-Path $SourceDir $name
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw (Get-AndonText 'install.payloadMissing' $name) }
        $path
    }
    if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
    $zip = Join-Path $OutDir "andon-$Version.zip"
    if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
    # The files are at the top level of the zip. "Extract All" in File Explorer creates a folder with the name of the zip and extracts into it
    Compress-Archive -LiteralPath $files -DestinationPath $zip
    return $zip
}

function Remove-AndonClaudeData {
    <# For uninstalling: removes andon's hooks from Claude Code's settings.json (not a single character of the other settings changes).
       The functions for settings.json are in andon-claude-hook.ps1 ($HookScript). Without $SettingsPath, uses settings.json in
       the folder of Claude Code's settings. Returns the messages to show. The records that the hook wrote are deleted by
       Remove-AndonCodexData, together with the folder #>
    param([string]$HookScript, [string]$SettingsPath = '')
    $lines = @()
    if (-not (Test-Path -LiteralPath $HookScript -PathType Leaf)) { return $lines }
    $shown = $SettingsPath
    if (-not $shown) { $shown = '~\.claude\settings.json' }
    try {
        . $HookScript
        if (-not $SettingsPath) { $SettingsPath = Join-Path (Get-AndonClaudeHome) 'settings.json' }
        $shown = $SettingsPath
        $current = Read-AndonClaudeSettingsFile -Path $SettingsPath
        # If the name is nowhere, there is nothing to do, even if the text is not valid JSON
        if ($current.IndexOf('andon-claude-hook.ps1', [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            Set-AndonClaudeHooks -Enabled $false -Path $SettingsPath
            if ((Read-AndonClaudeSettingsFile -Path $SettingsPath) -cne $current) { $lines += Get-AndonText 'install.hookRemoved' $SettingsPath }
        }
    }
    catch {
        $lines += Get-AndonText 'install.claudeHookFailed' $shown, $_.Exception.Message
    }
    return $lines
}

function Remove-AndonCodexData {
    <# For uninstalling: removes andon's hooks from Codex's hooks.json (other hooks stay), and deletes the folder of the records that
       andon's hooks wrote ($DataDir). The functions for hooks.json are in andon-codex-hook.ps1 ($HookScript).
       Without $HooksPath, uses hooks.json in the folder of Codex's settings. Returns the messages to show #>
    param([string]$HookScript, [string]$DataDir, [string]$HooksPath = '')
    $lines = @()
    if (Test-Path -LiteralPath $HookScript -PathType Leaf) {
        $shown = $HooksPath
        if (-not $shown) { $shown = '~\.codex\hooks.json' }
        try {
            . $HookScript
            if (-not $HooksPath) { $HooksPath = Join-Path (Get-AndonCodexHome) 'hooks.json' }
            $shown = $HooksPath
            $current = Read-AndonCodexHooksFile -Path $HooksPath
            if (Test-AndonCodexHooks $current) {
                # Other hooks after andon's hook move forward, and Codex asks to trust them again (D-116). There is no way to check that here, so tell the user
                $shifted = @(Get-AndonCodexHooksShifted $current)
                Set-AndonCodexHooks -Enabled $false -Path $HooksPath -Command ''
                $lines += Get-AndonText 'install.hookRemoved' $HooksPath
                if ($shifted.Count -gt 0) {
                    $lines += Get-AndonText 'install.codexTrust' ($shifted -join (Get-AndonText 'list.separator'))
                }
            }
        }
        catch {
            $lines += Get-AndonText 'install.codexHookFailed' $shown, $_.Exception.Message
        }
    }
    if ($DataDir -and (Test-Path -LiteralPath $DataDir)) {
        try {
            Remove-Item -LiteralPath $DataDir -Recurse -Force
            $lines += Get-AndonText 'install.removed' $DataDir
        }
        catch { $lines += Get-AndonText 'install.folderLeft' $DataDir }
    }
    return $lines   # not ", $lines": the caller puts this in @( ), and would get one line that is an array
}

function Get-AndonLayout {
    <# Where to install, where the shortcuts go, and the key for "Installed apps" #>
    return [pscustomobject]@{
        InstallDir   = Join-Path $env:LOCALAPPDATA 'Programs\andon'
        StartMenu    = Join-Path ([Environment]::GetFolderPath('Programs')) 'andon.lnk'
        Startup      = Join-Path ([Environment]::GetFolderPath('Startup')) 'andon.lnk'
        UninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\tbshiki.andon'
    }
}

function Get-AndonVersion {
    <# The version written in andon.ps1 ($script:AndonVersion), or $null if it cannot be read #>
    param([string]$Path)
    $text = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    if (-not $text) { return $null }
    $m = [regex]::Match($text, '(?m)^\$script:AndonVersion\s*=\s*''(\d+\.\d+\.\d+)''')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

function Test-ExecutionPolicyAllowed {
    <# Whether andon, which is not signed, can start under an execution policy set by Group Policy.
       Without Group Policy, -ExecutionPolicy Bypass in the shortcuts works. Group Policy is stronger than that.
       RemoteSigned runs files whose mark of the web was removed. AllSigned and Restricted need a signature.
       The policy of the computer (MachinePolicy) comes before the policy of the user (UserPolicy) #>
    param([string]$MachinePolicy, [string]$UserPolicy)
    $effective = $MachinePolicy
    if (-not $effective -or $effective -eq 'Undefined') { $effective = $UserPolicy }
    return -not ($effective -eq 'AllSigned' -or $effective -eq 'Restricted')
}

function Get-ExtraArguments {
    <# The arguments after andon.ps1 in a shortcut (such as -ScanMs 500). An update keeps them #>
    param([string]$Arguments)
    if (-not $Arguments) { return '' }
    $m = [regex]::Match($Arguments, '(?i)[\\/]andon\.ps1"?\s+(\S.*)$')
    if ($m.Success) { return $m.Groups[1].Value.Trim() }
    return ''
}

function Get-InheritedExtraArguments {
    <# The arguments after andon.ps1 to keep in a shortcut that is written again. The shortcuts in the Start menu and the Startup folder each keep
       their own arguments (so that the settings of someone who added -NoUpdateCheck only to the one that runs at sign-in are not lost).
       If a shortcut does not exist yet, it gets the arguments of the other one.
       $Own and $Other are the arguments of the shortcuts (Get-ShortcutArguments. $null if there is no shortcut) #>
    param([string]$Own, [string]$Other)
    if ($Own) { return Get-ExtraArguments -Arguments $Own }
    return Get-ExtraArguments -Arguments $Other
}

function Get-AndonLaunch {
    <# The command that starts andon. Used for the shortcuts and for starting andon after the installation.
       - Always Windows PowerShell 5.1: every Windows has it, and Windows remembers whether to show a tray icon for each executable,
         so switching between 5.1 and 7 would mean showing the icon again
       - conhost.exe --headless runs the PowerShell console without a window
       - andon.ps1 is passed with -File. andon sees that the process is only for itself, and sets the app ID (Test-DedicatedProcess) #>
    param([string]$InstallDir, [string]$ExtraArguments, [string]$SystemRoot = $env:SystemRoot)
    $ps = Join-Path $SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arguments = '--headless "{0}" -NoProfile -STA -ExecutionPolicy Bypass -File "{1}"' -f $ps, (Join-Path $InstallDir 'andon.ps1')
    if ($ExtraArguments) { $arguments += ' ' + $ExtraArguments }
    return [pscustomobject]@{
        FilePath         = Join-Path $SystemRoot 'System32\conhost.exe'
        Arguments        = $arguments
        WorkingDirectory = $InstallDir
        PowerShell       = $ps
    }
}

function Test-AndonCommandLine {
    <# Whether the command line of a process runs andon.ps1 with -File. Used to choose what to stop when an old andon does not understand
       the signal to exit. Commands that only have andon.ps1 as an argument, or only read it, do not count #>
    param([string]$CommandLine)
    if (-not $CommandLine) { return $false }
    return [regex]::IsMatch($CommandLine, '(?i)(?:^|\s)-f(?:ile)?\s+(?:"(?:[^"]*[\\/])?andon\.ps1"|(?:[^\s"]*[\\/])?andon\.ps1)(?=\s|$)')
}

function Test-AndonRunning {
    <# Whether andon is running (the mutex that prevents a second andon exists). Closes the mutex right away:
       if it stayed open, the mutex would remain, and the next andon would think that another one is running and exit #>
    param([string]$MutexName = 'Local\andon')
    $m = $null
    try { return [System.Threading.Mutex]::TryOpenExisting($MutexName, [ref]$m) }
    catch [System.UnauthorizedAccessException] { return $true }   # It exists, but cannot be opened
    finally { if ($m) { $m.Dispose() } }
}

function Send-AndonExit {
    <# Tells a running andon to exit. $false if there is no andon that receives the signal #>
    param([string]$EventName = 'Local\andon-exit')
    $e = $null
    try {
        if (-not [System.Threading.EventWaitHandle]::TryOpenExisting($EventName, [ref]$e)) { return $false }
        return $e.Set()
    }
    catch { return $false }
    finally { if ($e) { $e.Dispose() } }
}

function Wait-AndonExit {
    <# Waits until andon has exited (the mutex is gone). $true if it exited in time #>
    param([string]$MutexName = 'Local\andon', [int]$TimeoutSec = 10)
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while (Test-AndonRunning -MutexName $MutexName) {
        if ((Get-Date) -ge $deadline) { return $false }
        Start-Sleep -Milliseconds 200
    }
    return $true
}

function Get-StartupAction {
    <# What to do with the shortcut in the Startup folder: create (write it again), remove, or none.
       A new installation does not create it ("Start at sign-in" in andon's tray menu does).
       An update keeps things as they were: an existing shortcut is written again with the new command, and a deleted one is not created again #>
    param([bool]$NoStartup, [bool]$IsUpdate, [bool]$Exists)
    if ($NoStartup) {
        if ($Exists) { return 'remove' }
        return 'none'
    }
    if ($IsUpdate -and $Exists) { return 'create' }
    return 'none'
}

function Copy-AndonFiles {
    <# Copies the files from $SourceDir to $InstallDir and removes the mark of the web. Returns the paths of the copied files.
       If both are the same folder (install.ps1 was run from where andon is installed), only removes the mark #>
    param([string]$SourceDir, [string]$InstallDir)
    $src = [IO.Path]::GetFullPath($SourceDir).TrimEnd('\')
    $dst = [IO.Path]::GetFullPath($InstallDir).TrimEnd('\')
    if (-not (Test-Path -LiteralPath (Join-Path $src 'andon.ps1') -PathType Leaf)) {
        throw (Get-AndonText 'install.sourceMissing' $src)
    }
    if (-not (Test-Path -LiteralPath $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
    $placed = @()
    foreach ($name in Get-AndonPayload) {
        $from = Join-Path $src $name
        if (-not (Test-Path -LiteralPath $from -PathType Leaf)) { continue }
        $to = Join-Path $dst $name
        if ($src -ine $dst) {
            # Copy to another name first and then replace, so that a failure does not break the installed files
            $tmp = $to + '.new'
            Copy-Item -LiteralPath $from -Destination $tmp -Force
            Move-Item -LiteralPath $tmp -Destination $to -Force
        }
        Unblock-File -LiteralPath $to
        $placed += $to
    }
    return $placed
}

function New-AndonShortcut {
    <# Creates a shortcut (.lnk) that starts andon, or writes it again #>
    param([string]$Path, $Launch)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $shell = New-Object -ComObject WScript.Shell
    try {
        $lnk = $shell.CreateShortcut($Path)
        $lnk.TargetPath = $Launch.FilePath
        $lnk.Arguments = $Launch.Arguments
        $lnk.WorkingDirectory = $Launch.WorkingDirectory
        $iconPath = Join-Path $Launch.WorkingDirectory 'andon.ico'
        if (Test-Path -LiteralPath $iconPath -PathType Leaf) { $lnk.IconLocation = $iconPath + ',0' }
        else { $lnk.IconLocation = $Launch.PowerShell + ',0' }
        $lnk.Description = Get-AndonText 'install.shortcut'
        $lnk.Save()
    }
    finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell) }
}

function Get-ShortcutArguments {
    <# The arguments of a shortcut, or $null if there is no shortcut #>
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $shell = New-Object -ComObject WScript.Shell
    try { return [string]$shell.CreateShortcut($Path).Arguments }
    finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell) }
}

function Test-AndonShortcut {
    <# Whether a shortcut starts andon.ps1 #>
    param([string]$Path)
    $arguments = Get-ShortcutArguments -Path $Path
    return [bool]($arguments -and $arguments -match '(?i)[\\/"\s]andon\.ps1')
}

function Remove-AndonShortcut {
    <# Deletes a shortcut if it starts andon.ps1, and returns $true if it did. A shortcut with the same name that starts something else stays #>
    param([string]$Path)
    if (-not (Test-AndonShortcut -Path $Path)) { return $false }
    Remove-Item -LiteralPath $Path -Force
    return $true
}

function Test-StartupDisabled {
    <# Whether andon's shortcut (andon.lnk) is disabled under "Startup apps" in Task Manager.
       Windows records this in StartupApproved\StartupFolder under the name of the shortcut. In the values seen so far, the first byte is
       02 for enabled and 03 for disabled. Other values are also told apart by the lowest bit of the first byte #>
    param([string]$StartupApprovedKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder')
    if (-not (Test-Path -LiteralPath $StartupApprovedKey)) { return $false }
    $value = (Get-Item -LiteralPath $StartupApprovedKey).GetValue('andon.lnk')
    return [bool]($value -is [byte[]] -and $value.Length -gt 0 -and ($value[0] -band 1))
}

function Get-AndonUninstallEntry {
    <# The values for "Installed apps" (pairs of name and value; [int] is a DWORD, the others are strings).
       The uninstall command starts Windows PowerShell 5.1 directly with an absolute path, without cmd.exe:
       - cmd.exe expands %VAR% in paths
       - uninstalling through install.cmd would delete install.cmd while it runs
       Paths are in quotes. After a failure, -PauseOnError waits for the Enter key, so that the reason can be read #>
    param([string]$InstallDir, [string]$Version, [string]$PowerShell, [long]$SizeBytes = 0, [datetime]$Date = (Get-Date))
    $values = [ordered]@{
        DisplayName     = 'andon'
        Publisher       = 'tbshiki'
        InstallLocation = $InstallDir
        DisplayIcon     = Join-Path $InstallDir 'andon.ico'
        UninstallString = '"{0}" -NoProfile -ExecutionPolicy Bypass -File "{1}" -Uninstall -PauseOnError' -f $PowerShell, (Join-Path $InstallDir 'install.ps1')
        URLInfoAbout    = 'https://github.com/tbshiki/andon'
        InstallDate     = $Date.ToString('yyyyMMdd')
        EstimatedSize   = [int][Math]::Ceiling($SizeBytes / 1024)   # KB
        NoModify        = [int]1
        NoRepair        = [int]1
    }
    if ($Version) { $values['DisplayVersion'] = $Version }
    return $values
}

function Set-AndonUninstallEntry {
    <# Registers andon in "Installed apps", or writes the entry again (at every installation, so that the version matches) #>
    param([string]$Key, [System.Collections.IDictionary]$Values)
    if (-not (Test-Path -LiteralPath $Key)) { New-Item -Path $Key -Force | Out-Null }
    foreach ($name in $Values.Keys) {
        $value = $Values[$name]
        $type = 'String'
        if ($value -is [int]) { $type = 'DWord' }
        New-ItemProperty -LiteralPath $Key -Name $name -PropertyType $type -Value $value -Force | Out-Null
    }
}

function Remove-AndonRegistry {
    <# Deletes the registry keys and values that andon and Windows created. Returns what was deleted.
       - The display name of the app ID (andon writes it at every start) and the notification settings (Windows creates them at the first notification).
         Also the notification settings of the ID that andon uses when it could not register the display name (andon)
       - The entry in "Installed apps" (install.ps1 writes it at every installation)
       - Whether the shortcut in the Startup folder is enabled (Windows records it under the name andon.lnk; it is what
         "Startup apps" in Task Manager switches). If it stayed, a new installation would inherit the old state
       - andon's settings ($SettingsRoot\andon, written by andon: the position and size of the window, "On top", and so on).
         $SettingsRoot (tbshiki) is deleted if nothing else is in it #>
    param(
        [string]$ClassesRoot = 'HKCU:\Software\Classes\AppUserModelId',
        [string]$NotificationsRoot = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings',
        [string]$UninstallRoot = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
        [string]$StartupApprovedKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder',
        [string]$SettingsRoot = 'HKCU:\Software\tbshiki'
    )
    $removed = @()
    foreach ($key in @((Join-Path $ClassesRoot 'tbshiki.andon'), (Join-Path $NotificationsRoot 'tbshiki.andon'), (Join-Path $NotificationsRoot 'andon'), (Join-Path $UninstallRoot 'tbshiki.andon'), (Join-Path $SettingsRoot 'andon'))) {
        if (Test-Path -LiteralPath $key) {
            Remove-Item -LiteralPath $key -Recurse -Force
            $removed += $key
        }
    }
    if (Test-Path -LiteralPath $SettingsRoot) {
        $root = Get-Item -LiteralPath $SettingsRoot
        if ($root.SubKeyCount -eq 0 -and $root.ValueCount -eq 0) {
            Remove-Item -LiteralPath $SettingsRoot -Force
            $removed += $SettingsRoot
        }
    }
    if ((Test-Path -LiteralPath $StartupApprovedKey) -and ((Get-Item -LiteralPath $StartupApprovedKey).GetValueNames() -contains 'andon.lnk')) {
        Remove-ItemProperty -LiteralPath $StartupApprovedKey -Name 'andon.lnk'
        $removed += (Join-Path $StartupApprovedKey 'andon.lnk')
    }
    return $removed
}

# When this file is dot-sourced, stop after defining the functions
if ($MyInvocation.InvocationName -eq '.') { return }

# ---------------------------------------------------------------------------
# Run
# ---------------------------------------------------------------------------

function Exit-Install {
    <# Exits with the exit code. With -PauseOnError, waits for the Enter key after a failure, so that the reason can be read #>
    param([int]$Code)
    if ($Code -ne 0 -and $PauseOnError) { [void](Read-Host (Get-AndonText 'install.pressEnter')) }
    exit $Code
}

# On a PC where unsigned scripts run in Constrained Language Mode (App Control and the like), andon cannot use Add-Type and
# Windows Forms, so it does not work. There is no point in installing it, so stop here
if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
    Write-Host (Get-AndonText 'install.languageMode') -ForegroundColor Red
    Exit-Install 1
}

$ErrorActionPreference = 'Stop'

function Stop-AndonProcess {
    <# Stops an old andon that does not understand the signal to exit. Chooses only a PowerShell that runs andon.ps1 with -File.
       An andon that was run directly in an interactive shell cannot be told apart by its command line, so it is not stopped #>
    $stopped = 0
    foreach ($p in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction SilentlyContinue)) {
        if ($p.ProcessId -eq $PID) { continue }
        if (-not (Test-AndonCommandLine -CommandLine $p.CommandLine)) { continue }
        try { Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop; $stopped++ } catch { }
    }
    return $stopped
}

function Stop-RunningAndon {
    <# Closes a running andon. $false if that is not possible #>
    if (-not (Test-AndonRunning)) { return $true }
    Write-Host (Get-AndonText 'install.stopping')
    if ((Send-AndonExit) -and (Wait-AndonExit -TimeoutSec 10)) { return $true }
    # An old version does not understand the signal, so stop its process. Its tray icon stays until the mouse moves over it
    if ((Stop-AndonProcess) -gt 0) { [void](Wait-AndonExit -TimeoutSec 10) }
    return -not (Test-AndonRunning)
}

function Start-Andon {
    <# Starts andon. When this runs in PowerShell 7, the module path of 7 is not passed on to andon in Windows PowerShell 5.1
       (5.1 can fail when it tries to load the modules of 7). Without PSModulePath, 5.1 uses its default path #>
    param($Launch)
    $saved = $env:PSModulePath
    try {
        $env:PSModulePath = $null
        Start-Process -FilePath $Launch.FilePath -ArgumentList $Launch.Arguments -WorkingDirectory $Launch.WorkingDirectory
    }
    finally { $env:PSModulePath = $saved }
}

try {
    $layout = Get-AndonLayout
    $notStopped = Get-AndonText 'install.notStopped'
    $note = Get-AndonText 'install.note'   # the beginning of the messages to show in yellow

    if ($Uninstall) {
        if (-not (Stop-RunningAndon)) { Write-Host $notStopped -ForegroundColor Red; Exit-Install 1 }
        # The bridge to external devices exits on its own after andon. If the log folder were deleted below before that, it would be created again, so wait
        [void](Wait-AndonExit -MutexName 'Local\andon-bridge' -TimeoutSec 5)
        foreach ($lnk in @($layout.StartMenu, $layout.Startup)) {
            if (Remove-AndonShortcut -Path $lnk) { Write-Host (Get-AndonText 'install.removed' $lnk) }
        }
        foreach ($key in @(Remove-AndonRegistry)) { Write-Host (Get-AndonText 'install.removed' $key) }
        # Remove andon's hooks from Claude Code's settings.json and Codex's hooks.json, and delete the records of the hooks. Before deleting the installed files
        foreach ($line in @(Remove-AndonClaudeData -HookScript (Join-Path $PSScriptRoot 'andon-claude-hook.ps1'))) {
            if ($line.StartsWith($note)) { Write-Host $line -ForegroundColor Yellow } else { Write-Host $line }
        }
        foreach ($line in @(Remove-AndonCodexData -HookScript (Join-Path $PSScriptRoot 'andon-codex-hook.ps1') -DataDir (Join-Path $env:LOCALAPPDATA 'andon'))) {
            if ($line.StartsWith($note)) { Write-Host $line -ForegroundColor Yellow } else { Write-Host $line }
        }
        if (Test-Path -LiteralPath $layout.InstallDir) {
            # A folder cannot be deleted while it is the working folder
            Set-Location -LiteralPath $env:USERPROFILE
            [Environment]::CurrentDirectory = $env:USERPROFILE
            try {
                Remove-Item -LiteralPath $layout.InstallDir -Recurse -Force
                Write-Host (Get-AndonText 'install.removed' $layout.InstallDir)
            }
            catch {
                # If another process, such as the shell that started this one, has it as its working folder, the folder stays even though it is empty
                Write-Host (Get-AndonText 'install.folderInUse' $layout.InstallDir) -ForegroundColor Yellow
            }
        }
        Write-Host (Get-AndonText 'install.uninstalled')
        Exit-Install 0
    }

    # andon would show the keys instead of its texts. Usually only part of the zip was extracted. The reasons below need the texts too, so this comes first
    if (-not $script:InstallTextLoaded) {
        Write-Host 'andon-text.ps1 was not found next to install.ps1. Extract all the files in the zip, then try again.' -ForegroundColor Red
        Write-Host 'andon-text.ps1 が見つかりません。zip を「すべて展開」してから、もう一度実行してください。' -ForegroundColor Red
        # The file is there, but it could not be read (for example, the execution policy blocks it)
        if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'andon-text.ps1')) { Write-Host $script:InstallTextError -ForegroundColor Red }
        Exit-Install 1
    }

    # In 32-bit PowerShell on 64-bit Windows, System32 is redirected to SysWOW64, and conhost.exe, which starts andon, cannot be found
    # (for example, when opened from a 32-bit program). install.cmd uses the 64-bit PowerShell
    if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
        Write-Host (Get-AndonText 'install.need64Bit' $PSHOME, (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe')) -ForegroundColor Red
        Exit-Install 1
    }

    $source = $PSScriptRoot
    if (-not $source -or -not (Test-Path -LiteralPath (Join-Path $source 'andon.ps1') -PathType Leaf)) {
        Write-Host (Get-AndonText 'install.runAsFile') -ForegroundColor Red
        Exit-Install 1
    }
    $version = Get-AndonVersion -Path (Join-Path $source 'andon.ps1')

    # An execution policy from Group Policy is stronger than -ExecutionPolicy Bypass in the shortcuts
    $machinePolicy = ''
    $userPolicy = ''
    try {
        $machinePolicy = [string](Get-ExecutionPolicy -Scope MachinePolicy)
        $userPolicy = [string](Get-ExecutionPolicy -Scope UserPolicy)
    }
    catch { }   # If this cannot be checked, assume that andon can start
    if (-not (Test-ExecutionPolicyAllowed -MachinePolicy $machinePolicy -UserPolicy $userPolicy)) {
        Write-Host (Get-AndonText 'install.policy' $machinePolicy, $userPolicy) -ForegroundColor Red
        Exit-Install 1
    }

    # Check what is needed for starting before creating the shortcuts
    $launch = Get-AndonLaunch -InstallDir $layout.InstallDir
    foreach ($required in @($launch.FilePath, $launch.PowerShell)) {
        if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { Write-Host (Get-AndonText 'install.notFound' $required) -ForegroundColor Red; Exit-Install 1 }
    }
    # andon can be installed without it. If andon does not find it at start, it does not watch Claude Code (after installing Claude Code, restart andon)
    if (-not (Get-Command claude -CommandType Application -ErrorAction SilentlyContinue)) {
        Write-Host (Get-AndonText 'install.noClaude') -ForegroundColor Yellow
    }
    # andon also works without VS Code. Only a click cannot open VS Code then (terminal windows outside VS Code still come to the front)
    $codeCmd = @((Join-Path $env:LOCALAPPDATA 'Programs\Microsoft VS Code\bin\code.cmd'), (Join-Path $env:ProgramFiles 'Microsoft VS Code\bin\code.cmd')) |
        Where-Object { Test-Path -LiteralPath $_ }
    if (-not (Get-Command code.cmd -CommandType Application -ErrorAction SilentlyContinue) -and -not $codeCmd) {
        Write-Host (Get-AndonText 'install.noVSCode') -ForegroundColor Yellow
    }

    # Arguments after andon.ps1 (such as -ScanMs) are taken over from the previous shortcut, for each shortcut separately.
    # Starting andon after the installation uses those of the Start menu
    $isUpdate = Test-Path -LiteralPath (Join-Path $layout.InstallDir 'andon.ps1') -PathType Leaf
    $menuArguments = Get-ShortcutArguments -Path $layout.StartMenu
    $startupArguments = Get-ShortcutArguments -Path $layout.Startup
    $launch = Get-AndonLaunch -InstallDir $layout.InstallDir -ExtraArguments (Get-InheritedExtraArguments -Own $menuArguments -Other $startupArguments)
    $startupLaunch = Get-AndonLaunch -InstallDir $layout.InstallDir -ExtraArguments (Get-InheritedExtraArguments -Own $startupArguments -Other $menuArguments)
    $startupAction = Get-StartupAction -NoStartup $NoStartup.IsPresent -IsUpdate $isUpdate -Exists (Test-AndonShortcut -Path $layout.Startup)

    if (-not (Stop-RunningAndon)) { Write-Host $notStopped -ForegroundColor Red; Exit-Install 1 }
    $placed = @(Copy-AndonFiles -SourceDir $source -InstallDir $layout.InstallDir)
    New-AndonShortcut -Path $layout.StartMenu -Launch $launch
    switch ($startupAction) {
        'create' { New-AndonShortcut -Path $layout.Startup -Launch $startupLaunch }
        'remove' { [void](Remove-AndonShortcut -Path $layout.Startup) }
    }

    # Register in "Installed apps". andon works without it, so a failure is reported but does not stop the installation
    try {
        $size = 0
        foreach ($file in $placed) { $size += (Get-Item -LiteralPath $file).Length }
        $entry = Get-AndonUninstallEntry -InstallDir $layout.InstallDir -Version $version -PowerShell $launch.PowerShell -SizeBytes $size
        Set-AndonUninstallEntry -Key $layout.UninstallKey -Values $entry
    }
    catch {
        Write-Host (Get-AndonText 'install.registerFailed' $_.Exception.Message) -ForegroundColor Yellow
    }

    # If another shortcut that someone created by hand remains (such as one that starts a clone), it is not clear which one starts
    $startupDir = Split-Path -Parent $layout.Startup
    foreach ($other in @(Get-ChildItem -LiteralPath $startupDir -Filter '*.lnk' -File -ErrorAction SilentlyContinue)) {
        if ($other.FullName -ieq $layout.Startup) { continue }
        if (Test-AndonShortcut -Path $other.FullName) {
            Write-Host (Get-AndonText 'install.otherShortcut' $other.FullName) -ForegroundColor Yellow
        }
    }

    Start-Andon -Launch $launch

    $name = 'andon'
    if ($version) { $name = "andon $version" }
    Write-Host (Get-AndonText 'install.done' $name, $layout.InstallDir)
    Write-Host (Get-AndonText 'install.startAgain')
    if (Test-AndonShortcut -Path $layout.Startup) {
        if (Test-StartupDisabled) { Write-Host (Get-AndonText 'install.logonDisabled') }
        else { Write-Host (Get-AndonText 'install.logonOn') }
    }
    else { Write-Host (Get-AndonText 'install.logonOff') }
    Write-Host (Get-AndonText 'install.howToRemove')
    Write-Host (Get-AndonText 'install.removeCommand' (Join-Path $layout.InstallDir 'install.ps1'))
    Exit-Install 0
}
catch {
    Write-Host (Get-AndonText 'install.failed' $_.Exception.Message) -ForegroundColor Red
    Exit-Install 1
}
