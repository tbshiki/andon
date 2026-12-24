#Requires -Version 5.1
<#
.SYNOPSIS
    A small window that lists Claude Code's interactive sessions and highlights the ones that need permission, need an answer, or have finished.

.DESCRIPTION
    The source of truth for the state is the official `claude agents --json` (status: busy / waiting / idle).
    Claude Code rewrites `<settings folder>/sessions/<pid>.json` whenever a state changes, so andon watches only
    the names and modification times of those files, and calls `claude agents --json` when something changed.
    From their contents, it reads only the status of sessions that `claude agents --json` reports as busy. When a turn has ended and only
    a background shell (such as a dev server) is running, Claude Code writes shell there, but `claude agents --json` returns busy
    (seen in Claude Code 2.1.332; not documented). andon uses it only when it is exactly shell. If it cannot be read, the session stays busy.
    andon does not use any other value, and does not touch the key files in the same place.

    Sessions of Codex (OpenAI's Codex CLI) are listed too. Their state comes from Codex's hooks. With "Don't count Claude's compaction as
    finished" in the tray menu, andon adds its hooks (andon-claude-hook.ps1) to Claude Code's settings.json, or removes them
    (no other setting changes). The hook writes the times before and after a compaction to %LOCALAPPDATA%\andon\claude, and when an idle
    session was running only for a compaction, andon does not announce it as finished.
    With "Show Codex sessions", andon adds its hooks (andon-codex-hook.ps1) to ~/.codex/hooks.json, or removes them
    (other hooks do not change). The hook writes the state of each session to %LOCALAPPDATA%\andon\codex. andon watches the names and
    modification times of the files there and reads them when they change. With only this option, andon connects neither to the Codex processes nor to the Codex server (daemon).
    Clicking a Codex session opens its working folder in VS Code. But if its Codex process is a codex.exe in a terminal
    (not the shared daemon or the VS Code extension), andon finds that window and brings it to the front, as for Claude sessions.
    Sessions of the VS Code extension are not listed while they are idle.

    - Waiting sessions (for permission or an answer) and Codex errors are red, and unread sessions that went from busy to idle or shell (finished)
      are yellow. Both are at the top. busy (running) rows are light green. After a shell session is seen, it is shown as "Shell running" in a paler green
      than running (sorted like running).
    - If a shell session has a process that listens on TCP (a dev server) under every background shell, it is shown as "Idle (server)" after it is seen,
      like an idle session. "Treat dev servers as idle" in the tray menu turns this on and off (on by default, remembered in HKCU), and "Treat as idle"
      in the menu of a row reverses it for that session (until the session ends or andon exits. Without a dev server, it is shown as "Idle (shell)").
      The list of processes and the owners of listening ports are read with the Windows API, only while there is a shell session.
    - Sessions that run from an SDK, such as a panel of the VS Code extension, are not listed while they are idle (and read).
      The extension does not end claude when a panel is closed, and leaves it idle.
    - andon does not appear on the taskbar. The color of its icon in the notification area (system tray) shows the state:
      red if a session is waiting or has an error, yellow if one has finished, green if all are running, and gray otherwise (some running and some idle, no sessions, and so on).
      Closing the window with X hides it in the tray. To exit, right-click the tray icon.
    - "Start at sign-in" in the tray menu creates and deletes a shortcut in the Startup folder.
      It is shown only in an installed andon. It is checked if the shortcut exists and is not disabled in Task Manager.
    - The position and size of the window and "On top" are remembered in HKCU\Software\tbshiki\andon and restored at the next start.
      They are saved after the window is moved or resized, when "On top" is switched, and when andon exits.
      If the remembered position is off the screen, the window moves to the nearest screen. If they cannot be read, andon uses the default (bottom right of the primary screen).
    - "Theme" in the tray menu selects Light, Dark, or Match Windows (the default). The choice is remembered in the same place.
      With Match Windows, andon repaints as soon as the app mode of Windows changes.
    - The list shows whether a session is of Claude Code or Codex ("Claude" or "Codex"). In the table layout, this comes before the name in the "Session"
      column ("Claude · name", or only the label without a name). In the vertical layout, it is at the right end of the middle line. For remote Orca sessions,
      it comes from the type of agent that Orca returns.
    - Names like "claude-a1", which Claude Code gives automatically (in folders whose name has no letters or digits, such as only Japanese), are replaced
      with the name of the working folder in the list and in notifications.
    - The layout is vertical at first, with 3 lines for each session (the state and the elapsed time, the name and the label, and the folder). If the folder does not
      fit, the middle is shortened to "…" so that the name of the last folder stays. "Table layout" in the tray menu switches to a list with columns. The choice is remembered in the same place.
      Switching does not change the position or size of the window.
    - When the mouse stays on a row (in either layout), a small window shows its contents (the state and the elapsed time, the label and the name, and the folder)
      in full. It closes when the mouse leaves the row, after a click, and after 10 seconds. It does not change the foreground window and does not receive the mouse.
    - When a session starts waiting or finishes and this window is not in front, andon shows a Windows notification.
      Sessions are in two groups. "Terminal sessions" and "Orca sessions" in the tray menu each select
      "Show and notify", "Show without notifying", or "Hide". The choice is remembered in the same place.
      Orca sessions are those in Orca's panes and the remote ones. Terminal sessions are all the others
      (sessions in VS Code, panels of the extension, terminals outside VS Code, and background sessions).
      To find out whether a session is in an Orca pane, andon follows the parents of its process once, and checks whether it reaches Orca.exe before VS Code.
      Orca sends its own notifications, so Orca sessions are "Show without notifying" by default (they still flash and are listed). If the option of 0.3.2 to notify
      of Orca sessions was on, "Show and notify" is carried over. Sessions of a hidden group are not in the list, the counts, the icon color, the flashing, or the
      notifications. A session whose group cannot be found is shown and notified.
      Clicking a notification opens its session. To show "andon" as the sender, andon sets an app ID (tbshiki.andon) for the process and
      registers the display name in HKCU.
      The ID applies to the whole process, so andon sets it only in a PowerShell that was started only for andon.
    - If the window is shown, its title bar flashes too. The flashing stops when andon comes to the front, when the window of the session that caused it
      comes to the front, and when that session is no longer waiting or finished.
      VS Code windows are recognized by the name of the folder or workspace in the title, and windows of terminals outside VS Code by the window itself.
    - When the user brings the window of an announced session to the front and uses the keyboard or mouse, the session counts as seen (a finished one becomes idle).
      andon looks only at the foreground window and the time of the last input. A waiting session or an error that was seen stays where it is, in light red, as in
      "Needs permission (seen)", and does not count for the icon color and the counts. The same applies after opening it from a row or a notification, and after marking it as read.
    - "Ignore" in the menu of a row ignores that session. Until it is undone or the session ends, the session is shown in gray at the bottom of the list,
      as "Ignored (idle)" or "Ignored (needs permission)", and does not count for the icon color, the counts, the flashing, notifications, or the color and counts on an external device.
    - "Show usage limits" in the tray menu (off by default, remembered in the same place) shows the usage of the 5-hour and weekly limits as bars and numbers
      at the bottom of the window. In the table layout, they are on one line if they fit, otherwise on one line each for Claude and Codex. In the vertical layout and in a narrow window, there is one line for each limit.
      While the window is shown, andon starts claude (get_usage) and codex (account/rateLimits/read of app-server) for a short time every 5 minutes
      and asks them over standard input. It sends no prompt and does not read login information. A limit with less than 30% left is yellow, and one with less than 10% left is red.
      The 5-hour and weekly limits also show the time until they reset. With the mouse on them, the time of the reset is shown. The claude that andon started is left out of the list (andon chooses its session ID).
      If the limits cannot be read, the last values are shown with their time, and andon asks again later.
    - Clicking a row opens the session. If it runs in a terminal outside VS Code (Windows Terminal, or a window of cmd or PowerShell),
      that window comes to the front (restored if it was minimized). andon finds the window by following the parents of the session's process
      to the window that shows its console. For sessions in VS Code (the integrated terminal or a panel of the extension) and sessions whose window is
      unknown (including background sessions), andon opens the *.code-workspace that contains cwd (or the root of the repository) in
      VS Code. If a window already has it open, that window comes to the front. andon does not select a tab of a terminal.
    - For a session in an Orca pane (terminal), Orca's window comes to the front. The console of a pane does not say which window shows it,
      so andon follows the parents further to an Orca.exe that has a window. Sessions that Orca runs without a console
      (agents in the form of a chat) are also found through an Orca.exe with a window among their parents. Then andon gets the list of terminals in the background with Orca's CLI
      (resources\bin\orca.exe in the folder of that Orca.exe), and if exactly one terminal in the worktree that contains the working folder has the same type of agent (Claude or Codex),
      it switches to that tab. If it cannot tell, it only brings the window to the front.
    - Sessions on the paired Orca servers selected in "Remote Orca servers" in the tray menu are listed too.
      Only while a window of Orca is shown on this PC, andon runs Orca's CLI (orca worktree ps --environment <ID> --json) in the background
      (every 10 seconds if a session is running or waiting, otherwise every 60 seconds). The CLI connects from this PC to the paired server. andon uses only
      the state, the type of agent, the pane, the name of the workspace, the path, and the time when the state changed. A click brings Orca's window to the front and
      switches to that tab. The IDs of the selected servers are remembered in the same place.
    - andon also starts if VS Code (code.cmd) is not found. Then it brings windows of VS Code to the front as they are, and a click on
      a session whose window is unknown only marks it as read. andon looks for VS Code only at the start.
    - andon exits when it receives the signal of a named event (Local\andon-exit), so that install.ps1 can close it before updating or uninstalling.
    - Shortly after the start, and then once a day, andon checks whether GitHub has a newer release (releases/latest).
      If so, "Update to v<version>" appears in the tray menu, and there is one notification per start. andon does not update on its own.
      Clicking the notification and choosing the menu item both open a dialog that asks whether to update. Only if "Update" is chosen,
      andon downloads the zip, compares it with the sha256 of the release, extracts it, starts the new install.ps1 in a visible console, and exits. With -NoUpdateCheck, and if there is a .git next to andon.ps1
      (developing in a clone), andon does not check.

.PARAMETER FallbackSec
    How often to call `claude agents --json` even if no modification time changed (in seconds).
    Also how often to read the records of the Codex hooks again without a change (to remove sessions whose Codex process has ended).

.PARAMETER ScanMs
    How often to look at the names and modification times of sessions/*.json (in milliseconds). A larger value notices changes later.
    The elapsed time is updated every 5 seconds, so it cannot be longer than that.

.PARAMETER NoUpdateCheck
    Do not check for a new version (no connection to GitHub).

.EXAMPLE
    Start-Process conhost.exe '--headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\andon.ps1'
#>
[CmdletBinding()]
param(
    [ValidateRange(5, 600)]
    [int]$FallbackSec = 30,

    [ValidateRange(200, 5000)]
    [int]$ScanMs = 1000,

    [switch]$NoUpdateCheck
)

# The version (MAJOR.MINOR.PATCH). The same as the tag of the release (v<version>). install.ps1 reads the version from this line
$script:AndonVersion = '0.7.0'
# The GitHub repository to check for a new version
$script:AndonRepository = 'tbshiki/andon'

# ---------------------------------------------------------------------------
# Keeping the states (the part that does not depend on the GUI; it can be dot-sourced and tested alone)
# ---------------------------------------------------------------------------

# The text to show, in Japanese and English (andon-text.ps1). Without the file, andon still runs and shows the keys.
# The keys that are used as formats have values here too, because a key as a date format would show nonsense
$script:TextLoaded = $false
try {
    . (Join-Path $PSScriptRoot 'andon-text.ps1')
    $script:TextLoaded = $true
}
catch {
    $script:AndonLanguage = 'en'
    $script:AndonLanguageChoices = @('System', 'Japanese', 'English')
    $script:FallbackFormats = @{ 'time.dateFormat' = 'MMM d HH:mm'; 'time.fullFormat' = 'yyyy-MM-dd HH:mm:ss'; 'list.separator' = ', ' }
    function Get-AndonText {
        param([string]$Key, [object[]]$Values = @(), [string]$Language)
        if ($script:FallbackFormats.ContainsKey($Key)) { return $script:FallbackFormats[$Key] }
        return (@($Key) + @($Values)) -join ' '
    }
    function Get-WindowsUILanguage { return '' }
    function Resolve-AndonLanguage { return 'en' }
}

$script:State = @{}        # pid -> entry
$script:DeviceStateLast = $null   # The last state written for external devices (without now). If it is the same, it is not written again (Export-AndonDeviceState)
$script:DeviceStateMaxBytes = 16384 - 23   # The largest state to write: the longest line that a device accepts (devices/protocol.md), minus {"t":"state","state":…} and the newline that the bridge adds
$script:DeviceStateLeft = $false   # Whether the state file for external devices could not be deleted. While true, it is tried again whenever the list is made (Remove-AndonDeviceState)

function Get-JsonValue {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($p) { return $p.Value }
    return $null
}

function ConvertFrom-SessionJson {
    param([string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { throw (Get-AndonText 'error.outputEmpty' 'claude agents --json') }
    # Lines such as notices may come before or after it, so try the pairs of a [ at the start of a line and a ] at the end of a line, and use the one that is valid JSON
    $starts = @([regex]::Matches($Json, '(?m)^[ \t]*\[') | ForEach-Object { $_.Index + $_.Length - 1 })
    $ends = @([regex]::Matches($Json, '\][ \t]*\r?$', 'Multiline') | ForEach-Object { $_.Index })
    [array]::Reverse($ends)
    foreach ($start in $starts) {
        foreach ($end in $ends) {
            if ($end -lt $start) { break }
            try { $parsed = ConvertFrom-Json -InputObject $Json.Substring($start, $end - $start + 1) -ErrorAction Stop }
            catch { continue }
            # Windows PowerShell 5.1 returns an array as one object, so unroll it here
            return , @(foreach ($x in $parsed) { $x })
        }
    }
    throw (Get-AndonText 'error.outputNotArray' 'claude agents --json')
}

function New-StateEntry {
    <# A session that appears in the list for the first time. If it is idle when andon starts, nobody knows when it finished, so it counts as read #>
    param([string]$Key, [string]$Status, $StartedAt, [datetime]$Now)
    $entry = [pscustomobject]@{
        Key = $Key; Status = $Status; Since = $null; Unread = ($Status -eq 'waiting')
        Name = ''; Cwd = ''; Kind = ''; WaitingFor = ''; AlertAt = $null
        Sdk = $null   # Whether it runs from an SDK, such as a panel of the extension, and not in a terminal. $null: not checked yet
        StartedAt = $StartedAt
        HookSnapshot = $null; DaemonWait = $null; ResolvedApprovalAt = [long]0
        # When the query for the last wait that was announced from the daemon started (UTC ticks). Kept even after a permission request from the hook cleared DaemonWait.
        # WaitMoved is whether the daemon has reported the end of that wait since then ($true also if the connection was lost and it is unknown).
        # Both are used to recognize a hook that arrives for a wait that is still going on (Update-CodexState)
        WaitAskedAt = [long]0; WaitMoved = $true
        # A permission request of Codex that is held back before announcing it. It waits until Until. Answered is whether it turned out not to wait for the user (D-244)
        ApprovalHold = $null
        # For Codex sessions: the turn of the last event, the time when the query that found an error started (UTC ticks),
        # and the turn for which systemError is not used, because it went on after the error (Invoke-CodexMessage. D-242)
        CodexTurn = ''; ErrorAskedAt = [long]0; ErrorSkipTurn = ''
        CodexAt = $null   # For Codex sessions: the time of the last event (Update-CodexState)
        CodexMovedAt = [long]0   # For Codex sessions: when the parent last made progress or finished (the time of the last event that is not a permission request)
        # Permission requests of Codex subagents (thread ID -> New-CodexAsk), and what is shown over the state of the parent while waiting for one (Update-CodexAskWait. D-261)
        Asks = @{}; AskWait = $null
        # For Codex sessions: the Codex process (PID and start time in UTC ticks), and its kind (terminal, daemon, vscode)
        HostPid = 0; HostStart = [long]0; HostKind = ''
        # For sessions on paired Orca servers: the type of agent (claude or codex), the server (EnvId, EnvName), and
        # the pane (PaneKey). Set by Update-OrcaRemoteState. Empty and $null for other sessions
        Agent = ''; Remote = $null
        # The group of the session (orca or local, or unknown if it cannot be found). $null: not checked yet (Update-SessionGroups. D-156)
        Group = $null
        # For shell sessions: whether a process under the background shells listens on TCP (a dev server) (Update-ServerShells. $null: not checked yet),
        # the choice of "Treat as idle" in the menu of the row ($null: not chosen), and whether to show the session as idle after it is seen,
        # decided from those two and the tray menu (Update-ShellIdle). D-171, D-172
        Server = $null; ShellOverride = $null; ShellIdle = $false
        # Whether "Ignore" was chosen in the menu of the row (Ignored. Lasts until it is undone or the session ends. D-256), and the wait or error that was seen
        # by opening it or looking at its window (Seen. Keeps the mark of the state at that time (Get-EntryMark), and stops applying when the state changes. Empty: not seen. D-253)
        Ignored = $false; Seen = ''
        # When the session was last known not to be running (IdleSeenAt), and a copy from before it went from idle or shell to running (BusyFrom. Update-SessionState).
        # If that running turns out to be only a compaction, the copy is restored (D-258). CompactUsed is the "before" time of a compaction that is known to be over (so that the same record is not applied to the next run)
        IdleSeenAt = $null; BusyFrom = $null; CompactUsed = [long]0
    }
    if ($entry.Unread) { $entry.AlertAt = $Now }
    return $entry
}

function Set-EntryStatus {
    <# Changes the state of a session. $true if it starts waiting or has finished (busy to idle or shell).
       shell means that the turn has ended and only a background shell is running (Get-SessionFileStatus. D-167) #>
    param($Entry, [string]$Status, [datetime]$Now)
    if ($Entry.Status -eq $Status) { return $false }
    $prev = $Entry.Status
    $Entry.Status = $Status
    if ($Status -eq 'waiting' -or (($Status -eq 'idle' -or $Status -eq 'shell') -and $prev -eq 'busy')) {
        $Entry.Since = $Now
        $Entry.Unread = $true
        $Entry.AlertAt = $Now
        return $true
    }
    # Between shell and idle, the turn has already ended, and a background shell only stopped or started. Nobody responded.
    # An unread finish stays as it is (and its elapsed time goes on from when it finished)
    if (($prev -eq 'shell' -and $Status -eq 'idle') -or ($prev -eq 'idle' -and $Status -eq 'shell')) {
        if (-not $Entry.Unread) { $Entry.Since = $Now }
        return $false
    }
    $Entry.Since = $Now
    $Entry.Unread = $false   # Back to busy: somebody responded. waiting -> idle: the user declined
    return $false
}

function Test-CompactionStart {
    <# Whether a record of a compaction ($Record. Pre and Post are UTC ticks, written by andon-claude-hook.ps1) matches the start of the run
       described by $From (the copy from before the run): the time before the compaction must be between the last time that the session was known not to be running
       (minus 5 seconds, for the time a refresh takes) and the time when it was found running (plus 2 seconds). Compactions in the middle of a turn, and records of earlier compactions, do not match #>
    param($Record, $From)
    if (-not $Record -or -not $From -or $null -eq $From.IdleSeenAt) { return $false }
    $pre = [long]$Record.Pre
    if ($pre -le 0 -or $pre -le [long]$From.Used) { return $false }
    return $pre -ge $From.IdleSeenAt.ToUniversalTime().AddSeconds(-5).Ticks -and $pre -le $From.BusySeenAt.ToUniversalTime().AddSeconds(2).Ticks
}

function Test-CompactionHold {
    <# Whether to keep showing the previous state of a running session, because it is in the middle of a compaction. Without a record of the end: up to 2 minutes from the start of the compaction (the ones seen took about 35 seconds. This avoids showing idle for long when that record never arrives and a turn of the user goes on).
       With a record of the end: up to 5 seconds from it (if it keeps running longer, a turn of the user is going on) #>
    param($Record, $From, [datetime]$Now)
    if (-not (Test-CompactionStart $Record $From)) { return $false }
    $ticks = $Now.ToUniversalTime().Ticks
    if ([long]$Record.Post -ge [long]$Record.Pre) { return $ticks -le [long]$Record.Post + 5 * [TimeSpan]::TicksPerSecond }
    return $ticks -le [long]$Record.Pre + 120 * [TimeSpan]::TicksPerSecond
}

function Test-CompactionDone {
    <# Whether the run of a session that stopped running was only a compaction. $true only if there is a record of the end and the session stopped running within
       5 seconds of it. If that is not certain (no record of the end, or later than 5 seconds), $false, and the session is announced as finished (D-258) #>
    param($Record, $From, [datetime]$Now)
    if (-not (Test-CompactionStart $Record $From)) { return $false }
    if ([long]$Record.Post -lt [long]$Record.Pre) { return $false }
    return $Now.ToUniversalTime().Ticks -le [long]$Record.Post + 5 * [TimeSpan]::TicksPerSecond
}

function Restore-EntryBusyFrom {
    <# Restores the state from the copy made before the run (BusyFrom). An unread finish stays unread, and its elapsed time goes on from before #>
    param($Entry)
    $from = $Entry.BusyFrom
    if (-not $from) { return }
    $Entry.Status = $from.Status; $Entry.Since = $from.Since; $Entry.Unread = $from.Unread; $Entry.AlertAt = $from.AlertAt
}

function Get-SessionFileStatus {
    <# The status in Claude Code's sessions/<pid>.json. $null if it cannot be read.
       When a turn has ended and only a background shell (such as a dev server) is running, Claude Code writes shell here, but
       claude agents --json returns busy (seen in Claude Code 2.1.332; not documented. D-167).
       Only status is used. The file name is made from the PID, so the key files in the same place are not touched #>
    param([string]$Path, [string]$ProcessId)
    if (-not $Path -or $ProcessId -notmatch '^[1-9][0-9]{0,9}\z') { return $null }
    $file = Join-Path $Path ($ProcessId + '.json')
    try {
        $info = New-Object IO.FileInfo $file
        if (-not $info.Exists -or $info.Length -gt 262144) { return $null }   # Claude Code's record is a few hundred bytes
        # Allow writing and replacing, so that this does not get in the way while Claude Code is writing
        $stream = New-Object IO.FileStream($file, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
        try { $text = (New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8)).ReadToEnd() }
        finally { $stream.Dispose() }
        $record = ConvertFrom-Json -InputObject $text -ErrorAction Stop
        # Get-JsonValue would unroll an array with one element, and it would look like a string, so check the type here
        $p = $record.PSObject.Properties['status']
        if ($p -and $p.Value -is [string]) { return $p.Value }
    }
    catch { }
    return $null
}

function Get-CwdLeaf {
    <# The name of the last folder of the working folder $Cwd. Ignores a separator at the end. Empty if there is none, such as directly under a drive #>
    param([string]$Cwd)
    if (-not $Cwd) { return '' }
    $leaf = ''
    try { $leaf = [IO.Path]::GetFileName($Cwd.TrimEnd('\', '/')) }
    catch { }   # If the path has characters that are not allowed, treat it as having no name
    if (-not $leaf) { return '' }
    return $leaf
}

function Get-SessionName {
    <# Makes the session name for the list and the notifications from the name in claude agents --json. Usually the same.
       A name that Claude Code gave automatically, "claude-" and two hexadecimal digits (such as claude-a1), is replaced with the name of the working folder.
       Claude Code makes names from the letters and digits of the working folder, and uses claude if there are none (such as only Japanese)
       (a rule inferred from comparing Claude Code's output). Other names that start with "claude-" (such as claude-review, given by the user) do not change.
       If the folder has no name, the name stays #>
    param([string]$Name, [string]$Cwd)
    if ($Name -cnotmatch '^claude-[0-9a-f]{2}\z') { return $Name }
    $leaf = Get-CwdLeaf $Cwd
    if (-not $leaf) { return $Name }
    return $leaf
}

function Update-SessionState {
    <# Takes in the list of claude agents --json, and returns $true if a session has started waiting or has finished.
       Codex sessions (keys that start with codex:) belong to Update-CodexState, and remote Orca sessions (keys that start with orca:)
       to Update-OrcaRemoteState, so they are not removed here.
       With $SessionsDir (Claude Code's sessions folder), a busy session becomes shell if the status in its file
       is exactly shell (Get-SessionFileStatus. D-167).
       If a shell session went back to busy only because its file could not be read for a moment, the same finish would be announced again the next time.
       So for sessions that were shell, the file is read up to 3 times, 20 milliseconds apart. If that fails too, the session is busy (D-235).
       With $Compactions (a table from the session ID to the record of a compaction. Read-AndonClaudeCompactions), a session that was idle or shell
       and is busy only during a compaction keeps its previous state and is not announced as finished (D-258) #>
    param([object[]]$Sessions, [datetime]$Now, [string]$SessionsDir = '', [hashtable]$Compactions = $null)
    $alert = $false
    $alive = @{}
    foreach ($s in $Sessions) {
        $procId = Get-JsonValue $s 'pid'
        if (-not $procId) { continue }   # Skip background sessions whose process has ended
        $key = [string]$procId
        $alive[$key] = $true
        $status = Get-JsonValue $s 'status'
        if (-not $status) { $status = 'unknown' }
        $startedAt = Get-JsonValue $s 'startedAt'

        $entry = $script:State[$key]
        # If a new session reuses the PID of an ended one, do not carry over the state
        if ($entry -and $null -ne $startedAt -and $null -ne $entry.StartedAt -and $entry.StartedAt -ne $startedAt) {
            $entry = $null
        }
        if ($status -ceq 'busy' -and $SessionsDir) {
            $fileStatus = Get-SessionFileStatus -Path $SessionsDir -ProcessId $key
            if ($entry -and $entry.Status -ceq 'shell') {
                for ($i = 0; $i -lt 3 -and $null -eq $fileStatus; $i++) {
                    Start-Sleep -Milliseconds 20
                    $fileStatus = Get-SessionFileStatus -Path $SessionsDir -ProcessId $key
                }
            }
            if ($fileStatus -ceq 'shell') { $status = 'shell' }
        }
        $raw = $status
        if ($entry) {
            $record = $null
            $sessionId = [string](Get-JsonValue $s 'sessionId')
            if ($Compactions -and $sessionId -and $Compactions.ContainsKey($sessionId)) { $record = $Compactions[$sessionId] }
            if ($raw -ceq 'busy') {
                if (-not $entry.BusyFrom -and ($entry.Status -ceq 'idle' -or $entry.Status -ceq 'shell')) {
                    $entry.BusyFrom = [pscustomobject]@{
                        Status = $entry.Status; Since = $entry.Since; Unread = $entry.Unread; AlertAt = $entry.AlertAt
                        IdleSeenAt = $entry.IdleSeenAt; BusySeenAt = $Now; Used = $entry.CompactUsed
                    }
                }
                # During a compaction, keep showing the previous state. If the record arrives after the session was found running, go back to the previous state here.
                # Go back only if it was shown as running, so that something marked as read in the meantime does not become unread again
                if ($entry.BusyFrom -and (Test-CompactionHold $record $entry.BusyFrom $Now)) {
                    if ($entry.Status -ceq 'busy') { Restore-EntryBusyFrom $entry }
                    $status = $entry.Status
                }
            }
            else {
                if ($entry.BusyFrom -and ($raw -ceq 'idle' -or $raw -ceq 'shell')) {
                    if (Test-CompactionDone $record $entry.BusyFrom $Now) {
                        if ($entry.Status -ceq 'busy') { Restore-EntryBusyFrom $entry }
                    }
                    # The previous state was shown, but it is not certain that this was only a compaction. Treat it as having run, and announce the finish below
                    elseif ($entry.Status -cne 'busy') { $entry.Status = 'busy' }
                }
                $entry.BusyFrom = $null
                # Mark the record of a compaction that is over as used (so that it is not applied to a prompt sent right after the compaction)
                if ($record -and [long]$record.Post -ge [long]$record.Pre) { $entry.CompactUsed = [long]$record.Pre }
            }
        }
        if (-not $entry) {
            $entry = New-StateEntry -Key $key -Status $status -StartedAt $startedAt -Now $Now
            $script:State[$key] = $entry
            if ($entry.Unread) { $alert = $true }
        }
        elseif (Set-EntryStatus -Entry $entry -Status $status -Now $Now) { $alert = $true }
        if ($raw -cne 'busy') { $entry.IdleSeenAt = $Now }
        $entry.Cwd = [string](Get-JsonValue $s 'cwd')
        $entry.Name = Get-SessionName -Name ([string](Get-JsonValue $s 'name')) -Cwd $entry.Cwd
        $entry.Kind = [string](Get-JsonValue $s 'kind')
        $entry.WaitingFor = [string](Get-JsonValue $s 'waitingFor')
        if ($null -ne $startedAt) { $entry.StartedAt = $startedAt }
    }
    foreach ($k in @($script:State.Keys)) {
        if (-not (Test-CodexKey $k) -and -not (Test-OrcaKey $k) -and -not $alive.ContainsKey($k)) { $script:State.Remove($k) }
    }
    return $alert
}

function Test-EntryError {
    <# Whether it is a Codex session that stopped with an error (known from the shared daemon. D-102, D-242). Not the same as an unknown state "error" from Claude Code or Orca #>
    param($Entry)
    return $Entry.Kind -eq 'codex' -and $Entry.Status -eq 'error'
}

function Test-EntryAsking {
    <# Whether the session needs the user (it is waiting, or it is a Codex session that stopped with an error). Shown in red #>
    param($Entry)
    return $Entry.Status -eq 'waiting' -or (Test-EntryError $Entry)
}

function Get-EntryMark {
    <# The mark of the current state (the state, the reason for waiting, and when it started). "Seen" remembers this mark and stops applying when the mark
       changes (at the next change of the state. D-253). It also stops applying when the user answered and the session waits for the same thing again, because the time differs.
       When the same wait is restored after reconnecting to the Codex shared daemon, the time is restored too, so it keeps applying.
       The same permission request of Codex arrives as "permission prompt" from the hook and as "approval" from the shared daemon, so both count as the same reason
       (so that "seen" does not end when the daemon confirms the request, or when andon goes back to the hook after losing the connection) #>
    param($Entry)
    $since = ''
    if ($Entry.Since) { $since = [string]([datetime]$Entry.Since).Ticks }
    $reason = [string]$Entry.WaitingFor
    if ($reason -eq 'approval') { $reason = 'permission prompt' }
    return '{0}|{1}|{2}' -f $Entry.Status, $reason, $since
}

function Test-EntryIgnored {
    <# Whether "Ignore" was chosen in the menu of the row (D-252, D-256). Shown in gray at the bottom of the list, and does not count for the icon color, the counts, the flashing,
       and notifications. Lasts even when the state changes, until it is undone or the session ends #>
    param($Entry)
    return [bool]$Entry.Ignored
}

function Test-EntrySeen {
    <# Whether it is a wait or an error that was seen (opened from a row or a notification, its window was brought to the front and used, or it was marked as read. D-253).
       It stays sorted with the waiting ones, in light red, and does not count for the icon color, the counts, and the flashing. An ignored row counts as ignored #>
    param($Entry)
    if (-not $Entry.Seen -or -not (Test-EntryAsking $Entry) -or (Test-EntryIgnored $Entry)) { return $false }
    return [string]$Entry.Seen -ceq (Get-EntryMark $Entry)
}

function Test-EntryPending {
    <# Whether the session is still being announced (waiting, an error, or finished, and neither ignored nor seen). Counts for the icon color, "N waiting", and the flashing #>
    param($Entry)
    if ((Get-Rank $Entry) -gt 1) { return $false }
    return -not (Test-EntrySeen $Entry)
}

function Set-EntrySeen {
    <# Marks a session as seen. A finished one becomes idle, and a wait or an error is shown as seen (D-253) #>
    param($Entry)
    $Entry.Unread = $false
    if (Test-EntryAsking $Entry) { $Entry.Seen = Get-EntryMark $Entry }
}

function Set-EntryIgnored {
    <# Ignores a session, or undoes it if $On is false. Works for a session in any state (D-256).
       A finish that happens while it is ignored is not marked as read. After undoing, it is shown as finished (without a notification) #>
    param($Entry, [bool]$On)
    $Entry.Ignored = $On
}

function Get-Rank {
    <# The sort order. 0: waiting or error, 1: finished, 2: running, 3: idle, 4: ignored (at the bottom. D-252) #>
    param($Entry)
    if (Test-EntryIgnored $Entry) { return 4 }
    return Get-StateRank $Entry
}

function Get-StateRank {
    <# The sort order of the state itself (0 to 3, before looking at "ignored". Get-Rank) #>
    param($Entry)
    if (Test-EntryAsking $Entry) { return 0 }
    if (($Entry.Status -eq 'idle' -or $Entry.Status -eq 'shell') -and $Entry.Unread) { return 1 }
    # If a background shell is still running after the session is seen, sort it like running, and count it as running in the tray (D-169). For the color of the row, see Get-RowStyle.
    # If it is shown as idle (a dev server and so on. ShellIdle. D-171, D-172), it is the same as idle
    if ($Entry.Status -eq 'busy' -or ($Entry.Status -eq 'shell' -and -not $Entry.ShellIdle)) { return 2 }
    return 3
}

function Get-StatusLabel {
    <# The text of the state for the list and notifications. An ignored row and a seen wait also show the real state, as in "Ignored (needs permission)",
       "Ignored (idle)", and "Needs permission (seen)" #>
    param($Entry, [string]$Language = $script:AndonLanguage)
    $label = Get-StateLabel $Entry $Language
    if (Test-EntryIgnored $Entry) {
        # "Ignored (idle)", not "Ignored (Idle)"
        if ($Language -ceq 'en' -and $label) { $label = $label.Substring(0, 1).ToLowerInvariant() + $label.Substring(1) }
        return Get-AndonText 'status.ignored' $label $Language
    }
    if (Test-EntrySeen $Entry) { return Get-AndonText 'status.seen' $label $Language }
    return $label
}

function Get-ActionSummary {
    param($Entries)
    $approval = 0
    $done = 0
    foreach ($entry in $Entries) {
        if (-not (Test-EntryPending $entry)) { continue }
        if ((Get-Rank $entry) -eq 1) { $done++ }
        elseif ($entry.Status -eq 'waiting' -and $entry.WaitingFor -in 'approval', 'permission prompt') { $approval++ }
    }
    return [pscustomobject]@{ Approval = $approval; Done = $done }
}

function Get-StateCode {
    <# The status of the session itself, as the last part of a status.* key in andon-text.ps1. '' if andon does not know the status.
       External devices also get this code (devices/protocol.md) #>
    param($Entry)
    switch ($Entry.Status) {
        'waiting' {
            if ($Entry.Kind -eq 'codex' -and $Entry.WaitingFor -eq 'permission prompt') { return 'request' }
            if ($Entry.WaitingFor -in 'approval', 'permission prompt') { return 'permission' }
            if ($Entry.WaitingFor -eq 'input needed') { return 'question' }
            return 'waiting'
        }
        'idle' { if ($Entry.Unread) { return 'done' } else { return 'idle' } }
        'shell' {
            if ($Entry.Unread) { return 'done' }
            if ($Entry.ShellIdle) { if ($Entry.Server -eq $true) { return 'idleServer' } else { return 'idleShell' } }
            return 'shell'
        }
        'busy' { return 'busy' }
        default {
            if (Test-EntryError $Entry) { return 'error' }
            return ''
        }
    }
}

function Get-StateLabel {
    <# The text of the state itself (before adding ignored and seen. Get-StatusLabel) #>
    param($Entry, [string]$Language = $script:AndonLanguage)
    $code = Get-StateCode $Entry
    if (-not $code) { return [string]$Entry.Status }
    if ($code -ceq 'waiting' -and $Entry.WaitingFor) { return Get-AndonText 'status.waitingFor' $Entry.WaitingFor $Language }
    return Get-AndonText "status.$code" -Language $Language
}

function Test-SdkCommandLine {
    <# Decides from the command line of the process whether the session is run by an SDK (such as a panel of the VS Code extension) and not in a terminal.
       claude agents --json returns kind: interactive for both, so the command line is the only difference #>
    param([string]$CommandLine)
    if (-not $CommandLine) { return $false }
    return [regex]::IsMatch($CommandLine, '(?:^|\s)--input-format(?:=|\s+)"?stream-json\b')
}

function Get-ProcessCommandLine {
    <# The command line of a process, or $null #>
    param([int]$Id)
    try {
        $p = Get-CimInstance Win32_Process -Filter "ProcessId=$Id" -ErrorAction Stop
        if ($p) { return [string]$p.CommandLine }
    }
    catch { }
    return $null
}

function Test-SessionVisible {
    <# Whether to list the session. Not if the setting of its group ($LocalMode, $OrcaMode. Get-EntryMode) is "Hide" (D-158).
       A session of a panel of the extension stays idle after the panel is closed, so it is not listed while it is idle (and read) #>
    param($Entry, [int]$LocalMode = 2, [int]$OrcaMode = 2)
    if ((Get-EntryMode -Entry $Entry -LocalMode $LocalMode -OrcaMode $OrcaMode) -le 0) { return $false }
    return -not ($Entry.Sdk -and (Get-StateRank $Entry) -eq 3)   # Not listed if idle, even if it is ignored
}

function Get-AlertLevel {
    <# Decides the color of the tray icon: waiting if a session is waiting or has an error, done if one has finished, busy if all are running, and none otherwise.
       With some running and some idle, or with no sessions, it is none. $Entries has only the sessions that are listed
       (an idle panel of the extension that is not listed does not prevent green) #>
    param([object[]]$Entries)
    # Decide as if ignored rows, and waits and errors that were seen, did not exist (they do not prevent green either. D-252, D-253)
    $ranks = @(foreach ($e in $Entries) { if (-not (Test-EntryIgnored $e) -and -not (Test-EntrySeen $e)) { Get-Rank $e } })
    if ($ranks -contains 0) { return 'waiting' }
    if ($ranks -contains 1) { return 'done' }
    if ($ranks.Count -gt 0 -and @($ranks | Where-Object { $_ -ne 2 }).Count -eq 0) { return 'busy' }
    return 'none'
}

function Limit-NoticeText {
    <# Shortens the text of a notification to $Max characters, and ends it with "…" if it was shortened. Does not cut a character that consists of two chars, such as an emoji #>
    param([string]$Text, [int]$Max)
    if ($Text.Length -le $Max) { return $Text }
    $keep = $Max - 1
    if ([char]::IsHighSurrogate($Text[$keep - 1])) { $keep-- }
    return $Text.Substring(0, $keep) + '…'
}

function Get-NoticeHeadline {
    <# The state and the name of one session for a notification ("Needs permission · api-refactor"). The state uses the same words as the list.
       Without a name, it is the name of the folder, as in the list. Line breaks become spaces, so that no lines are added #>
    param($Entry)
    $name = Get-VerticalName -Name $Entry.Name -Cwd $Entry.Cwd
    if (-not $name) { $name = [string]$Entry.Key }
    return '{0} · {1}' -f (Get-StatusLabel $Entry), ($name -replace '\s+', ' ').Trim()
}

function Get-NoticeTool {
    <# The kind of the session, for a notification #>
    param($Entry)
    if ((Get-SessionAgent $Entry) -eq 'codex') { return 'Codex' }
    return 'Claude Code'
}

function Get-AlertNotice {
    <# Makes the title and the text of a notification, and the session to open with a click, from the sessions that started waiting or finished at $Now. $null if there are none.
       The title is the state and the name of the first session, which a click opens. The text is the kind and the name of the folder for one session (only the kind if the name in the title is the same),
       and for two or more, up to $MaxLines of the other sessions (D-267).
       Sessions in $Quiet (key -> $true) are left out (those whose group is "Show without notifying". Get-QuietKeys. D-156) #>
    param([object[]]$Entries, [datetime]$Now, [int]$MaxLines = 3, [hashtable]$Quiet = $null)
    $hits = @($Entries | Where-Object { $_.AlertAt -eq $Now -and (Get-Rank $_) -le 1 -and -not ($Quiet -and $Quiet.ContainsKey([string]$_.Key)) } |
            Sort-Object @{ Expression = { Get-Rank $_ } }, @{ Expression = { $_.Key } })
    if ($hits.Count -eq 0) { return $null }
    $first = $hits[0]
    $rest = @($hits | Select-Object -Skip 1)
    $more = ''
    if ($rest.Count -eq 0) {
        $folder = Get-CwdLeaf $first.Cwd
        if ($folder -eq (Get-VerticalName -Name $first.Name -Cwd $first.Cwd)) { $folder = '' }
        $text = Get-HorizontalName -Name $folder -Label (Get-NoticeTool $first)
    }
    else {
        $more = Get-AndonText 'notice.more' $rest.Count
        $lines = @(foreach ($e in ($rest | Select-Object -First $MaxLines)) {
                Get-AndonText 'notice.line' (Limit-NoticeText (Get-NoticeHeadline $e) 60), (Get-NoticeTool $e)
            })
        if ($rest.Count -gt $MaxLines) { $lines += '…' }
        $text = $lines -join "`n"
    }
    # A Windows notification has up to 63 characters in the title and 255 in the text. In the title, shorten the name, and keep the number of other sessions
    return [pscustomobject]@{
        Title = (Limit-NoticeText (Get-NoticeHeadline $first) (63 - $more.Length)) + $more
        Text  = Limit-NoticeText $text 250
        Key   = $first.Key
    }
}

function Get-PendingFlashKeys {
    <# The sessions that caused the flashing (key -> how to recognize the window. Get-FlashMark) for which there is still a reason to flash.
       Leaves out sessions that have ended, that are no longer waiting or finished, and whose window is in front.
       Sessions in a terminal outside VS Code (with Window) are recognized by the foreground window ($ForegroundWindow), and the others by the title of the
       VS Code window in front ($ForegroundTitle, empty if VS Code is not in front).
       Also leaves out sessions whose group is set to "Hide" ($LocalMode, $OrcaMode) (item 4 of D-161) #>
    param([hashtable]$FlashKeys, [hashtable]$State, [string]$ForegroundTitle, [long]$ForegroundWindow = 0, [int]$LocalMode = 2, [int]$OrcaMode = 2)
    $keep = @{}
    foreach ($k in @($FlashKeys.Keys)) {
        $e = $State[$k]
        if (-not $e -or -not (Test-EntryPending $e)) { continue }
        if ((Get-EntryMode -Entry $e -LocalMode $LocalMode -OrcaMode $OrcaMode) -le 0) { continue }
        $mark = $FlashKeys[$k]
        if (Test-FlashMarkForeground -Mark $mark -ForegroundTitle $ForegroundTitle -ForegroundWindow $ForegroundWindow) { continue }
        $keep[$k] = $mark
    }
    return $keep
}

function Test-FlashMarkForeground {
    <# Whether the window of the session ($Mark. Get-FlashMark) is in front. Sessions in a terminal outside VS Code (with Window) are recognized
       by the foreground window, and the others by the title of the VS Code window in front #>
    param($Mark, [string]$ForegroundTitle, [long]$ForegroundWindow = 0)
    if (-not $Mark) { return $false }
    if ($Mark.Window) { return $ForegroundWindow -ne 0 -and [long]$Mark.Window -eq $ForegroundWindow }
    return Test-VSCodeWindowTitle -Title $ForegroundTitle -RootName $Mark.RootName
}

function Get-SeenKeys {
    <# The keys of the announced sessions ($Marks. key -> how to recognize the window) that count as seen by the user:
       those whose window is in front, with keyboard or mouse input ($LastInput, the time of the last input) after they were announced.
       A session that finished while the user was away stays, even if its window is in front, until the user comes back and does something (D-253).
       All sessions of the same window count as seen (andon can only tell windows apart).
       Sessions whose group is set to "Hide" do not count as seen #>
    param([hashtable]$Marks, [hashtable]$State, [string]$ForegroundTitle, [long]$ForegroundWindow = 0, $LastInput = $null,
        [int]$LocalMode = 2, [int]$OrcaMode = 2)
    $keys = @()
    if ($null -eq $LastInput) { return $keys }
    foreach ($k in @($Marks.Keys)) {
        $e = $State[$k]
        if (-not $e -or -not (Test-EntryPending $e)) { continue }
        if ((Get-EntryMode -Entry $e -LocalMode $LocalMode -OrcaMode $OrcaMode) -le 0) { continue }
        $at = $e.AlertAt
        if (-not $at) { $at = $e.Since }
        if (-not $at -or [datetime]$LastInput -le [datetime]$at) { continue }
        if (Test-FlashMarkForeground -Mark $Marks[$k] -ForegroundTitle $ForegroundTitle -ForegroundWindow $ForegroundWindow) { $keys += [string]$k }
    }
    return $keys
}

function Format-Elapsed {
    param([TimeSpan]$Span)
    if ($Span.TotalSeconds -lt 60) { return Get-AndonText 'time.seconds' ([int][Math]::Floor($Span.TotalSeconds)) }
    if ($Span.TotalMinutes -lt 60) { return Get-AndonText 'time.minutes' ([int][Math]::Floor($Span.TotalMinutes)) }
    return Get-AndonText 'time.hoursMinutes' ([int][Math]::Floor($Span.TotalHours)), $Span.Minutes
}

function Get-ClaudeConfigDir {
    if ($env:CLAUDE_CONFIG_DIR) { return $env:CLAUDE_CONFIG_DIR }
    return Join-Path $env:USERPROFILE '.claude'
}

function Test-ClaudePollDue {
    param([string]$ClaudeExe, [string]$Signature, $Previous, [datetime]$Now, [datetime]$NextPoll)
    return [bool]$ClaudeExe -and ($Signature -ne $Previous -or $Now -ge $NextPoll)
}

function Get-SessionSignature {
    <# A signature made only from the names and modification times of sessions/*.json. Does not read their contents, and does not look at the key files #>
    param([string]$Path)
    if (-not [IO.Directory]::Exists($Path)) { return '' }
    $parts = foreach ($f in [IO.Directory]::GetFiles($Path, '*.json')) {
        '{0}:{1}' -f [IO.Path]::GetFileName($f), [IO.File]::GetLastWriteTimeUtc($f).Ticks
    }
    return ($parts | Sort-Object) -join '|'
}

# ---------------------------------------------------------------------------
# Recognizing dev servers (D-171, D-172). In a session whose reply has ended and where only background shells are running (shell),
# if there is a process that listens on TCP under every background shell, only dev servers are running (D-173)
# ---------------------------------------------------------------------------

# What Claude Code runs as a background shell (the Bash tool, and the PowerShell tool without cmd.exe in between).
# cmd.exe counts only if a PowerShell runs under it (the PowerShell tool) (D-173)
$script:ShellProcessNames = @('bash.exe', 'sh.exe', 'pwsh.exe', 'powershell.exe')
$script:PowerShellProcessNames = @('pwsh.exe', 'powershell.exe')

function New-ProcessIndex {
    <# Makes it possible to look up a process by its PID (ById) and the list of children by the PID of the parent (Children) in $Processes
       (with ProcessId, ParentProcessId, Name and CreationDate) #>
    param([object[]]$Processes)
    $byId = @{}
    $children = @{}
    foreach ($p in $Processes) {
        if ($null -eq $p) { continue }
        $id = [int]$p.ProcessId
        $byId[$id] = $p
        $parent = [int]$p.ParentProcessId
        if ($parent -eq $id) { continue }
        if (-not $children.ContainsKey($parent)) { $children[$parent] = New-Object System.Collections.ArrayList }
        [void]$children[$parent].Add($p)
    }
    return [pscustomobject]@{ ById = $byId; Children = $children }
}

function Get-ChildProcess {
    <# The children of $Parent that started after it. A process that started before the parent is not its child (PIDs are reused.
       The same as in Get-ProcessDescendant). Processes without a known start time are left out too #>
    param($Index, $Parent)
    $id = [int]$Parent.ProcessId
    if ($null -eq $Parent.CreationDate -or -not $Index.Children.ContainsKey($id)) { return @() }
    return @($Index.Children[$id] | Where-Object { $null -ne $_.CreationDate -and $_.CreationDate -ge $Parent.CreationDate })
}

function Get-BackgroundShell {
    <# Claude Code's background shells directly under the process of the session $Session: bash.exe and the like, and a cmd.exe with a pwsh.exe or powershell.exe
       under it (the PowerShell tool). A cmd.exe with node or something else under it (such as an MCP server started with cmd /c npx) is not included (D-173) #>
    param($Index, $Session)
    $result = @()
    foreach ($c in @(Get-ChildProcess -Index $Index -Parent $Session)) {
        $name = [string]$c.Name
        if ($script:ShellProcessNames -contains $name) { $result += $c; continue }
        if ($name -ieq 'cmd.exe' -and
            @(Get-ChildProcess -Index $Index -Parent $c | Where-Object { $script:PowerShellProcessNames -contains [string]$_.Name }).Count -gt 0) {
            $result += $c
        }
    }
    return $result   # The caller wraps this in @()
}

function Test-ProcessTreeListening {
    <# Whether $Root or one of its descendants is in $Listening (PID -> $true) #>
    param($Index, $Root, [hashtable]$Listening)
    $queue = New-Object System.Collections.Queue
    $queue.Enqueue($Root)
    $seen = @{}
    while ($queue.Count -gt 0) {
        $p = $queue.Dequeue()
        $id = [int]$p.ProcessId
        if ($seen.ContainsKey($id)) { continue }
        $seen[$id] = $true
        if ($Listening.ContainsKey($id)) { return $true }
        foreach ($c in @(Get-ChildProcess -Index $Index -Parent $p)) { $queue.Enqueue($c) }
    }
    return $false
}

function Test-ServerShell {
    <# $true if the process of the session $SessionId has at least one background shell (Get-BackgroundShell), and there is a process in $Listening (PID -> $true,
       the owners of listening TCP ports) under every one of them (only dev servers are running. D-173). $false if a shell that does not listen, such as a build, is running too.
       Without $Index (New-ProcessIndex), it is made from $Processes #>
    param([object[]]$Processes, [hashtable]$Listening, [int]$SessionId, $Index = $null)
    if ($null -eq $Index) { $Index = New-ProcessIndex -Processes $Processes }
    $self = $Index.ById[$SessionId]
    if ($null -eq $self -or $null -eq $self.CreationDate) { return $false }
    $shells = @(Get-BackgroundShell -Index $Index -Session $self)
    if ($shells.Count -eq 0) { return $false }
    foreach ($shell in $shells) {
        if (-not (Test-ProcessTreeListening -Index $Index -Root $shell -Listening $Listening)) { return $false }
    }
    return $true
}

function Get-ShellIdleChoice {
    <# Whether to show a shell session as idle after it is seen: the choice in the menu of the row (ShellOverride) if there is one, otherwise
       if the option in the tray menu ($AutoIdle) is on and there is a dev server (Server) #>
    param($Entry, [bool]$AutoIdle)
    if ($null -ne $Entry.ShellOverride) { return [bool]$Entry.ShellOverride }
    return ($AutoIdle -and $Entry.Server -eq $true)
}

function Update-ShellIdle {
    <# Decides again for each session whether to show it as idle after it is seen (ShellIdle). $false for sessions that are not shell #>
    param([object[]]$Entries, [bool]$AutoIdle)
    foreach ($e in $Entries) {
        if ($null -eq $e) { continue }
        $e.ShellIdle = ($e.Status -eq 'shell' -and (Get-ShellIdleChoice -Entry $e -AutoIdle $AutoIdle))
    }
}

function Update-ServerShells {
    <# Checks for each shell session whether there is a dev server (Test-ServerShell), and sets Server. $null for sessions that are not shell.
       Without a shell session, nothing is looked up ($GetProcesses and $GetListening are not called). If the lookup fails, the previous value stays #>
    param([object[]]$Entries, [scriptblock]$GetProcesses, [scriptblock]$GetListening)
    $shells = @()
    foreach ($e in $Entries) {
        if ($null -eq $e) { continue }
        if ($e.Status -eq 'shell' -and [string]$e.Key -match '^[1-9][0-9]{0,9}\z') { $shells += $e }
        elseif ($e.Status -ne 'shell') { $e.Server = $null }
    }
    if ($shells.Count -eq 0) { return }
    try {
        $procs = @(& $GetProcesses)
        $listening = @{}
        foreach ($id in @(& $GetListening)) { $listening[[int]$id] = $true }
    }
    catch { return }
    $index = New-ProcessIndex -Processes $procs   # Make it only once per refresh
    foreach ($e in $shells) { $e.Server = Test-ServerShell -Processes $procs -Listening $listening -SessionId ([int]$e.Key) -Index $index }
}

function Initialize-ShellProbeType {
    <# Defines the type (AndonShellProbe) that gets the list of processes and the owners of listening TCP ports. Get-NetTCPConnection and Win32_Process
       each take more than 0.3 seconds, which would freeze the refresh (it runs in the same flow as the window), so this calls the Windows API directly.
       Windows PowerShell 5.1 compiles it as C# 5, so do not use newer syntax #>
    if ('AndonShellProbe' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class AndonProcessInfo {
    public int ProcessId;
    public int ParentProcessId;
    public string Name;
    public DateTime? CreationDate;
}
public static class AndonShellProbe {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct ProcessEntry {
        public uint dwSize; public uint cntUsage; public uint th32ProcessID; public IntPtr th32DefaultHeapID; public uint th32ModuleID;
        public uint cntThreads; public uint th32ParentProcessID; public int pcPriClassBase; public uint dwFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string szExeFile;
    }
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr CreateToolhelp32Snapshot(uint flags, uint pid);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool Process32FirstW(IntPtr snapshot, ref ProcessEntry entry);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool Process32NextW(IntPtr snapshot, ref ProcessEntry entry);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll")] static extern bool GetProcessTimes(IntPtr process, out long creation, out long exit, out long kernel, out long user);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    [DllImport("iphlpapi.dll")] static extern uint GetExtendedTcpTable(IntPtr table, ref int size, bool order, int family, int tableClass, uint reserved);

    // The PID, the parent PID, the name and the start time of the processes (null for processes that cannot be opened)
    public static List<AndonProcessInfo> GetProcesses() {
        List<AndonProcessInfo> list = new List<AndonProcessInfo>();
        IntPtr snapshot = CreateToolhelp32Snapshot(2, 0);   // TH32CS_SNAPPROCESS
        if (snapshot == IntPtr.Zero || snapshot == new IntPtr(-1)) throw new InvalidOperationException("CreateToolhelp32Snapshot");
        try {
            ProcessEntry entry = new ProcessEntry();
            entry.dwSize = (uint)Marshal.SizeOf(typeof(ProcessEntry));
            if (!Process32FirstW(snapshot, ref entry)) return list;
            do {
                AndonProcessInfo p = new AndonProcessInfo();
                p.ProcessId = (int)entry.th32ProcessID;
                p.ParentProcessId = (int)entry.th32ParentProcessID;
                p.Name = entry.szExeFile;
                IntPtr h = OpenProcess(0x1000, false, entry.th32ProcessID);   // PROCESS_QUERY_LIMITED_INFORMATION
                if (h != IntPtr.Zero) {
                    long creation, exit, kernel, user;
                    if (GetProcessTimes(h, out creation, out exit, out kernel, out user) && creation > 0) p.CreationDate = DateTime.FromFileTime(creation);
                    CloseHandle(h);
                }
                list.Add(p);
            } while (Process32NextW(snapshot, ref entry));
        }
        finally { CloseHandle(snapshot); }
        return list;
    }

    // The PIDs of the owners of TCP ports in the LISTEN state, for IPv4 and IPv6
    public static int[] GetListeningProcessIds() {
        Dictionary<int, bool> ids = new Dictionary<int, bool>();
        Collect(ids, 2, 24, 20);    // AF_INET: MIB_TCPROW_OWNER_PID (6 DWORDs, the last one is the PID)
        Collect(ids, 23, 56, 52);   // AF_INET6: MIB_TCP6ROW_OWNER_PID (56 bytes, the last DWORD is the PID)
        int[] result = new int[ids.Count];
        ids.Keys.CopyTo(result, 0);
        return result;
    }

    static void Collect(Dictionary<int, bool> ids, int family, int rowSize, int pidOffset) {
        int size = 0;
        GetExtendedTcpTable(IntPtr.Zero, ref size, false, family, 3, 0);   // TCP_TABLE_OWNER_PID_LISTENER
        for (int attempt = 0; attempt < 4; attempt++) {
            if (size < 4) size = 4;
            IntPtr buffer = Marshal.AllocHGlobal(size);
            try {
                uint result = GetExtendedTcpTable(buffer, ref size, false, family, 3, 0);
                if (result == 122) continue;   // ERROR_INSUFFICIENT_BUFFER. size is the new size
                if (result != 0) throw new InvalidOperationException("GetExtendedTcpTable " + result);
                int count = Marshal.ReadInt32(buffer);
                for (int i = 0; i < count; i++) {
                    int pid = Marshal.ReadInt32(buffer, 4 + i * rowSize + pidOffset);
                    if (pid > 4) ids[pid] = true;   // Leave out 0 (Idle) and 4 (System)
                }
                return;
            }
            finally { Marshal.FreeHGlobal(buffer); }
        }
        throw new InvalidOperationException("GetExtendedTcpTable: buffer");
    }
}
'@
}

# ---------------------------------------------------------------------------
# Finding the VS Code window
# ---------------------------------------------------------------------------

function Test-PathUnder {
    param([string]$Path, [string]$Root)
    $p = $Path.TrimEnd('\')
    $r = $Root.TrimEnd('\')
    return ($p -ieq $r) -or $p.StartsWith($r + '\', [StringComparison]::OrdinalIgnoreCase)
}

function ConvertFrom-Jsonc {
    <# Reads JSONC (JSON that allows comments and trailing commas, the format of *.code-workspace). Does not change the contents of strings #>
    param([string]$Text)
    $keepStrings = {
        param($m)
        if ($m.Value.StartsWith('"')) { return $m.Value }
        return ''
    }
    # Remove the comments first. If a comment follows a comma, the comma cannot be recognized as a trailing one
    $json = [regex]::Replace($Text, '"(?:[^"\\]|\\.)*"|//[^\r\n]*|/\*[\s\S]*?\*/', $keepStrings)
    $json = [regex]::Replace($json, '"(?:[^"\\]|\\.)*"|,(?=\s*[\]}])', $keepStrings)
    return ConvertFrom-Json -InputObject $json -ErrorAction Stop
}

function Get-WorkspaceFolders {
    <# Returns folders[].path of a *.code-workspace as absolute paths, or nothing if it cannot be read #>
    param([string]$Path)
    $dir = Split-Path -Parent $Path
    $text = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    if (-not $text) { return @() }
    try { $workspace = ConvertFrom-Jsonc $text } catch { return @() }
    $result = @()
    foreach ($folder in @(Get-JsonValue $workspace 'folders')) {
        if ($null -eq $folder) { continue }
        $p = Get-JsonValue $folder 'path'   # Skip folders that have only a remote uri
        if (-not $p) { continue }
        try { $result += [IO.Path]::GetFullPath([IO.Path]::Combine($dir, [string]$p)) } catch { }
    }
    return $result
}

function Get-WorkspaceFile {
    <# Returns the *.code-workspace files directly in a folder, sorted by name #>
    param([string]$Dir)
    return @(Get-ChildItem -LiteralPath $Dir -Filter '*.code-workspace' -File -ErrorAction SilentlyContinue |
            Sort-Object Name)
}

function Resolve-VSCodeTarget {
    <# Decides from the working folder of a session what to open with `code` (a *.code-workspace or a folder) #>
    param([string]$Cwd)
    # Treat a worktree that Claude made (<repo>\.claude\worktrees\<name>) as the original repository
    $base = $Cwd -replace '\\\.claude\\worktrees\\.*$', ''

    # The root of the repository, or the working folder itself outside git.
    # Step 1 does not use workspaces above it, so that unrelated ones (such as downloaded files) are not opened
    $top = $base
    $dir = $base
    while ($dir) {
        if (Test-Path -LiteralPath (Join-Path $dir '.git')) { $top = $dir; break }
        $dir = Split-Path -Parent $dir
    }

    # 1) From the working folder up to the root of the repository, use the nearest *.code-workspace
    $dir = $base
    while ($dir) {
        $ws = Get-WorkspaceFile -Dir $dir | Select-Object -First 1
        if ($ws) { return $ws.FullName }
        if ($dir -ieq $top) { break }
        $dir = Split-Path -Parent $dir
    }

    # 2) In the parent folder of the repository and the folders next to the repository, use a *.code-workspace whose folders list the repository
    #    (or a folder in it that contains the working folder) (multi-root).
    #    Folders wider than the repository, such as the whole parent folder (".."), do not count, so that the workspace of a neighboring repository
    #    does not take over all its siblings. If there are several, use the one that lists the folder nearest to the working folder
    $parent = Split-Path -Parent $top
    if ($parent) {
        $candidates = @(Get-WorkspaceFile -Dir $parent) +
            @(Get-ChildItem -LiteralPath $parent -Directory -ErrorAction SilentlyContinue | Sort-Object Name |
                ForEach-Object { Get-WorkspaceFile -Dir $_.FullName })
        $best = $null
        $bestLength = -1
        foreach ($ws in $candidates) {
            foreach ($folder in (Get-WorkspaceFolders -Path $ws.FullName)) {
                if ((Test-PathUnder -Path $base -Root $folder) -and (Test-PathUnder -Path $folder -Root $top)) {
                    $length = $folder.TrimEnd('\').Length
                    if ($length -gt $bestLength) { $best = $ws.FullName; $bestLength = $length }
                }
            }
        }
        if ($best) { return $best }
    }

    # 3) If there is none, open the root of the repository (or the working folder outside git).
    #    Opening a subfolder would open a new window instead of the existing one that has the root open
    return $top
}

function Find-VSCodeTarget {
    <# Decided again at every click (so that a workspace that was made later is used at once) #>
    param([string]$Cwd)
    if (-not $Cwd) { return $null }
    return Resolve-VSCodeTarget -Cwd $Cwd
}

function Get-ListTopIndex {
    <# The number of the row to show at the top after the contents of the list changed. Keeps the session that was at the top ($TopKey) at the top.
       If that session is gone, the same row number ($TopIndex, or the last row if there are fewer).
       If the first row was at the top, it stays that way, so that rows added above it (such as a new wait) can be seen (D-235) #>
    param([string[]]$Keys, [string]$TopKey, [int]$TopIndex)
    if ($TopIndex -le 0 -or -not $Keys) { return 0 }
    $i = [Array]::IndexOf($Keys, $TopKey)
    if ($i -ge 0) { return $i }
    return [Math]::Min($TopIndex, $Keys.Count - 1)
}

function Set-ListRows {
    <# Makes the rows of the list (ListView) match $Rows (Key, Texts, Back, Fore and Bold, from the top). An Empty Back or Fore means the color of the list.
       Removing all rows and adding them again makes the scroll bar visibly jump to the top and back, so this uses the existing rows and rewrites only what changed.
       If the number differs, rows are added or removed at the end (D-237). If there is a row for $SelectedKey, it stays selected #>
    param($List, [object[]]$Rows, [string]$SelectedKey, $BoldFont)
    $selected = -1
    for ($i = 0; $i -lt $Rows.Count; $i++) {
        $row = $Rows[$i]
        $isNew = $i -ge $List.Items.Count
        if ($isNew) { $item = New-Object System.Windows.Forms.ListViewItem(, [string[]]$row.Texts) }
        else {
            $item = $List.Items[$i]
            for ($j = 0; $j -lt $row.Texts.Count; $j++) {
                if ($item.SubItems[$j].Text -cne $row.Texts[$j]) { $item.SubItems[$j].Text = $row.Texts[$j] }
            }
        }
        $item.Tag = $row.Key
        $shown = $row.Back
        if ($shown.IsEmpty) { $shown = $List.BackColor }
        if ($item.BackColor.ToArgb() -ne $shown.ToArgb()) { $item.BackColor = $row.Back }
        $shown = $row.Fore
        if ($shown.IsEmpty) { $shown = $List.ForeColor }
        if ($item.ForeColor.ToArgb() -ne $shown.ToArgb()) { $item.ForeColor = $row.Fore }
        if ([object]::ReferenceEquals($item.Font, $BoldFont) -ne $row.Bold) {
            if ($row.Bold) { $item.Font = $BoldFont } else { $item.Font = $null }   # $null means the font of the list
        }
        if ($isNew) { [void]$List.Items.Add($item) }
        if ($SelectedKey -and $row.Key -ceq $SelectedKey) { $selected = $i }
    }
    while ($List.Items.Count -gt $Rows.Count) { $List.Items.RemoveAt($List.Items.Count - 1) }
    $current = -1
    if ($List.SelectedIndices.Count -gt 0) { $current = $List.SelectedIndices[0] }
    if ($current -ne $selected) {
        $List.SelectedIndices.Clear()
        if ($selected -ge 0) { $List.Items[$selected].Selected = $true; $List.Items[$selected].Focused = $true }
    }
}

function Get-VSCodeRootName {
    <# The name of what is open, as VS Code shows it in the title of its window: for a workspace, the file name without the extension,
       and for a folder, its name. For the root of a drive (C:\), it is C: (VS Code shows c:). $null if it is unknown #>
    param([string]$Target)
    if (-not $Target) { return $null }
    $folder = $Target.TrimEnd('\')
    if ($Target -imatch '\.code-workspace$') { $name = [IO.Path]::GetFileNameWithoutExtension($Target) }
    elseif ($folder -match '^[A-Za-z]:\z') { $name = $folder }   # Split-Path -Leaf returns the name of the current folder of that drive
    else { $name = Split-Path -Leaf $folder }
    if (-not $name) { return $null }
    return $name
}

function Test-VSCodeWindowTitle {
    <# Whether the title of a VS Code window contains the name of what is open (Get-VSCodeRootName).
       By default, the title is "file - name - Visual Studio Code", and a workspace is shown as "name (Workspace)".
       If there is more than the name and the name of the app, the first part (the file in the editor) is ignored.
       If the name contains " - ", the same number of consecutive parts of the title is compared #>
    param([string]$Title, [string]$RootName)
    if (-not $Title -or -not $RootName) { return $false }
    $parts = @($Title -split ' - ' | ForEach-Object { $_.Trim() })
    $nameParts = @($RootName -split ' - ' | ForEach-Object { $_.Trim() })
    $name = $nameParts -join ' - '
    $first = 0
    if ($parts.Count -ge $nameParts.Count + 2) { $first = 1 }
    for ($i = $first; $i + $nameParts.Count -le $parts.Count; $i++) {
        $p = $parts[$i..($i + $nameParts.Count - 1)] -join ' - '
        if ($p -ieq $name -or $p.StartsWith($name + ' (', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Find-CodeCmd {
    $cmd = Get-Command code.cmd -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    foreach ($candidate in @(
            (Join-Path $env:LOCALAPPDATA 'Programs\Microsoft VS Code\bin\code.cmd'),
            (Join-Path $env:ProgramFiles 'Microsoft VS Code\bin\code.cmd'))) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return $null
}

function Find-CodeExe {
    <# Returns the Code.exe next to code.cmd (<VS Code>\bin\code.cmd), or $null #>
    param([string]$CodeCmd)
    if (-not $CodeCmd) { return $null }
    $exe = Join-Path (Split-Path -Parent (Split-Path -Parent $CodeCmd)) 'Code.exe'
    if (Test-Path -LiteralPath $exe -PathType Leaf) { return $exe }
    return $null
}

function ConvertTo-ArgumentString {
    <# Quotes one argument so that the rules of CommandLineToArgvW give it back.
       A Windows path has no ", so it is enough to double the \ just before the closing " ("C:\" would become C:") #>
    param([string]$Value)
    return '"' + ($Value -replace '(\\+)$', '$1$1') + '"'
}

function Start-VSCode {
    <# Makes VS Code open a workspace or folder. If a window already has it open, VS Code brings that window to the front #>
    param([string]$Target, [string]$CodeExe, [string]$CodeCmd)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.UseShellExecute = $false
    $psi.WorkingDirectory = $env:USERPROFILE
    $psi.Arguments = ConvertTo-ArgumentString $Target
    if ($CodeExe) {
        # code.cmd goes through cmd.exe, which would expand %VAR% in the path. Pass it directly to Code.exe
        $psi.FileName = $CodeExe
        # If this were inherited, Code.exe would run as Node and try to run the path as a script
        $psi.EnvironmentVariables.Remove('ELECTRON_RUN_AS_NODE')
    }
    else {
        $psi.FileName = $CodeCmd
        $psi.CreateNoWindow = $true
    }
    $p = [Diagnostics.Process]::Start($psi)
    if ($p) { $p.Dispose() }
}

# ---------------------------------------------------------------------------
# Finding the window that shows a session (terminals outside VS Code)
# ---------------------------------------------------------------------------

function Find-SessionConsoleWindow {
    <# Finds the window that shows a session (PID $Id) from the list of processes (ProcessId, ParentProcessId, CreationDate, Name) and
       the list of console windows (Get-ConsoleWindowList), or returns $null.
       Follows the parents from the session, and uses the first process that has a console window, because Windows returns a console window
       as belonging to the process that created the console (such as a shell).
       - ConsoleWindowClass (a console that conhost draws itself): that window
       - PseudoConsoleWindow (a hidden window of Windows Terminal, the terminal of VS Code, and so on): its owner (the window that shows it)
       For a window that is not visible, and a PseudoConsoleWindow without an owner, it is unknown which window shows it, so $null (it does not look further up).
       But a pane (terminal) of Orca has a PseudoConsoleWindow without an owner. In that case, this follows the parents further, and if there is an Orca
       with a visible window (one in $AppWindows) among the ancestors, uses that window of Orca (Find-OrcaWindow. D-131).
       If it reaches VS Code ($CodeProcessName) on the way, the session is run by VS Code (such as a panel of the extension), so $null.
       It follows a parent only if it started before its child (so that it does not follow unrelated processes that reuse the PID of an ended parent).
       If found, returns Handle (the window to bring to the front), whether that window is VS Code's (IsCode), and for a window of Orca,
       the path of that Orca.exe (OrcaPath, used to find Orca's CLI. $null if it is not Orca).
       It does not decide by the parent process alone. For a shell opened from the terminal of VS Code in another window (such as Windows Terminal), the parents
       lead to VS Code, but that other window shows it #>
    param([object[]]$Processes, [object[]]$Windows, [int]$Id, [string]$CodeProcessName = 'Code', [object[]]$AppWindows = @())
    $byId = @{}
    foreach ($p in $Processes) { if ($null -ne $p) { $byId[[int]$p.ProcessId] = $p } }
    $cur = $byId[$Id]
    for ($depth = 0; $cur -and $depth -lt 32; $depth++) {
        $curId = [int]$cur.ProcessId
        if ($depth -gt 0 -and [IO.Path]::GetFileNameWithoutExtension([string]$cur.Name) -ieq $CodeProcessName) { return $null }
        foreach ($w in $Windows) {
            if ($null -eq $w -or [int]$w.ProcessId -ne $curId) { continue }
            if ($w.ClassName -eq 'ConsoleWindowClass') {
                if (-not $w.Visible) { return $null }
                return [pscustomobject]@{ Handle = [long]$w.Handle; IsCode = $false; OrcaPath = $null }
            }
            if ($w.ClassName -eq 'PseudoConsoleWindow') {
                if (-not [long]$w.OwnerHandle -or -not $w.OwnerVisible) {
                    return Find-OrcaWindow -ById $byId -Start $cur -AppWindows $AppWindows -CodeProcessName $CodeProcessName
                }
                $owner = $byId[[int]$w.OwnerProcessId]
                $isCode = [bool]($owner -and [IO.Path]::GetFileNameWithoutExtension([string]$owner.Name) -ieq $CodeProcessName)
                # If the owner is a window of Orca (in case Orca starts to set owners for the consoles of its panes), make it possible to select the tab too
                $orcaPath = $null
                if ($owner -and [IO.Path]::GetFileNameWithoutExtension([string]$owner.Name) -ieq $script:OrcaProcessName) {
                    foreach ($a in $AppWindows) {
                        if ($a -and [int]$a.ProcessId -eq [int]$owner.ProcessId) { $orcaPath = [string]$a.Path; break }
                    }
                }
                return [pscustomobject]@{ Handle = [long]$w.OwnerHandle; IsCode = $isCode; OrcaPath = $orcaPath }
            }
        }
        # A session that Orca started without a console (such as an agent that Orca runs in the form of a chat) reaches Orca before
        # a console window. If that Orca has a visible window (one in $AppWindows), use it (D-165).
        # The Orca that runs the panes (daemon-host) has no window, so go on to its parent (the main Orca)
        if ($depth -gt 0 -and [IO.Path]::GetFileNameWithoutExtension([string]$cur.Name) -ieq $script:OrcaProcessName) {
            foreach ($a in $AppWindows) {
                if ($a -and [int]$a.ProcessId -eq $curId -and [long]$a.Handle) {
                    return [pscustomobject]@{ Handle = [long]$a.Handle; IsCode = $false; OrcaPath = [string]$a.Path }
                }
            }
        }
        $parent = $byId[[int]$cur.ParentProcessId]
        if (-not (Test-ParentProcess -Child $cur -Parent $parent)) { return $null }
        $cur = $parent
    }
    return $null
}

function Test-ParentProcess {
    <# Whether $Parent may be followed as the parent of $Child. A "parent" that started after the child reuses the PID of the ended parent, so do not follow it #>
    param($Child, $Parent)
    return [bool]($Parent -and [int]$Parent.ProcessId -ne [int]$Child.ProcessId -and $null -ne $Child.CreationDate -and
        $null -ne $Parent.CreationDate -and $Parent.CreationDate -le $Child.CreationDate)
}

$script:OrcaProcessName = 'Orca'   # The name of Orca's process (Orca.exe)

function Find-OrcaWindow {
    <# Finds Orca's window for a session that runs in an Orca pane (D-131). Follows the parents from $Start (the process that has a PseudoConsoleWindow
       without an owner), and returns the window of the first Orca process that has a visible one (one in $AppWindows).
       The Orca that runs the panes (daemon-host) has no window, so this goes on to its parent (the main Orca).
       If it does not reach Orca, it is unknown which window shows the session, so $null. Also $null if it reaches VS Code on the way.
       $ById is ProcessId -> process. $AppWindows has the form of Get-OrcaWindowList (ProcessId, Handle, Path) #>
    param([hashtable]$ById, $Start, [object[]]$AppWindows, [string]$CodeProcessName = 'Code')
    $cur = $Start
    for ($depth = 0; $cur -and $depth -lt 32; $depth++) {
        $name = [IO.Path]::GetFileNameWithoutExtension([string]$cur.Name)
        if ($depth -gt 0 -and $name -ieq $CodeProcessName) { return $null }
        if ($name -ieq $script:OrcaProcessName) {
            foreach ($a in $AppWindows) {
                if ($a -and [int]$a.ProcessId -eq [int]$cur.ProcessId -and [long]$a.Handle) {
                    return [pscustomobject]@{ Handle = [long]$a.Handle; IsCode = $false; OrcaPath = [string]$a.Path }
                }
            }
        }
        $parent = $ById[[int]$cur.ParentProcessId]
        if (-not (Test-ParentProcess -Child $cur -Parent $parent)) { return $null }
        $cur = $parent
    }
    return $null
}

function Initialize-SessionWindowType {
    <# Defines the type (AndonSessionWindow) that lists console windows and brings a window to the front.
       It is separate from AndonNative for the same reason as AndonAppId (a type cannot be defined again if one from an older version remains in the same session).
       Windows PowerShell 5.1 compiles it as C# 5, so do not use newer syntax #>
    if ('AndonSessionWindow' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public class AndonConsoleWindow {
    public long Handle;
    public string ClassName;
    public int ProcessId;
    public bool Visible;
    public long OwnerHandle;
    public int OwnerProcessId;
    public bool OwnerVisible;
}
public static class AndonSessionWindow {
    delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumWindowsProc callback, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr hWnd, StringBuilder name, int max);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr hWnd, uint cmd);
    [DllImport("user32.dll")] static extern bool IsWindow(IntPtr hWnd);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr hWnd, int cmd);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr hWnd);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool AttachThreadInput(uint attach, uint attachTo, bool on);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();

    // Console windows. ConsoleWindowClass is a console that conhost draws itself, and PseudoConsoleWindow is a hidden window of Windows Terminal,
    // the terminal of VS Code and so on (its owner is the window that shows it). Both are returned as belonging to the process that created the console
    public static List<AndonConsoleWindow> GetConsoleWindows() {
        List<AndonConsoleWindow> list = new List<AndonConsoleWindow>();
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            StringBuilder sb = new StringBuilder(256);
            GetClassName(h, sb, sb.Capacity);
            string cls = sb.ToString();
            if (cls != "ConsoleWindowClass" && cls != "PseudoConsoleWindow") return true;
            uint pid;
            GetWindowThreadProcessId(h, out pid);
            IntPtr owner = GetWindow(h, 4);   // GW_OWNER
            uint ownerPid = 0;
            if (owner != IntPtr.Zero) GetWindowThreadProcessId(owner, out ownerPid);
            AndonConsoleWindow w = new AndonConsoleWindow();
            w.Handle = h.ToInt64();
            w.ClassName = cls;
            w.ProcessId = (int)pid;
            w.Visible = IsWindowVisible(h);
            w.OwnerHandle = owner.ToInt64();
            w.OwnerProcessId = (int)ownerPid;
            w.OwnerVisible = owner != IntPtr.Zero && IsWindowVisible(owner);
            list.Add(w);
            return true;
        }, IntPtr.Zero);
        return list;
    }

    // Brings a window to the front, and restores it if it is minimized. Windows can refuse this while andon is not in front (such as after a click on a notification),
    // so then attach to the input of the foreground window for a moment and try again. true if the window came to the front
    public static bool Show(long handle) {
        IntPtr h = new IntPtr(handle);
        if (!IsWindow(h)) return false;
        if (IsIconic(h)) ShowWindow(h, 9);   // SW_RESTORE
        if (SetForegroundWindow(h) && GetForegroundWindow() == h) return true;
        IntPtr fg = GetForegroundWindow();
        uint unused;
        uint fgThread = fg == IntPtr.Zero ? 0u : GetWindowThreadProcessId(fg, out unused);
        uint self = GetCurrentThreadId();
        bool attached = fgThread != 0u && fgThread != self && AttachThreadInput(self, fgThread, true);
        try {
            BringWindowToTop(h);
            SetForegroundWindow(h);
        }
        finally {
            if (attached) AttachThreadInput(self, fgThread, false);
        }
        return GetForegroundWindow() == h;
    }
}
'@
}

function Get-ConsoleWindowList {
    <# The list of console windows (ConsoleWindowClass and PseudoConsoleWindow), for Find-SessionConsoleWindow.
       The caller wraps this in @(), so that a single one is still an array #>
    Initialize-SessionWindowType
    return @([AndonSessionWindow]::GetConsoleWindows())
}

function Get-OrcaWindowList {
    <# The list of Orca processes that have a visible window (MainWindowHandle) (ProcessId, Handle, Path), for Find-SessionConsoleWindow.
       Empty if Orca is not running. The caller wraps this in @(), so that a single one is still an array.
       If the path of the executable cannot be read, Path is $null (the window can come to the front, but no tab is selected, because the CLI cannot be found) #>
    $result = @()
    foreach ($p in @(Get-Process -Name $script:OrcaProcessName -ErrorAction SilentlyContinue)) {
        try {
            $h = $p.MainWindowHandle.ToInt64()
            if ($h -ne 0) {
                $path = $null
                try { $path = [string]$p.Path } catch { }
                $result += [pscustomobject]@{ ProcessId = [int]$p.Id; Handle = [long]$h; Path = $path }
            }
        }
        catch { }
        finally { $p.Dispose() }
    }
    return $result
}

function Get-SessionWindowProcessId {
    <# The process from which to look for the window ($Id of Find-SessionConsoleWindow). 0 for sessions without a search.
       - A Claude session: the process of the session. A background session (kind in claude agents --json is not interactive) does not run
         in the terminal that started it, so there is no search (its working folder is opened in VS Code). If kind is unknown, it is
         treated as an interactive session
       - A Codex session: the Codex process, only if it is a codex.exe in a terminal (HostKind is terminal) (D-127).
         For the shared daemon (daemon) and the VS Code extension (vscode), the terminal is unknown, so there is no search
       - A remote Orca session (Kind is orca) has no process on this PC, so there is no search #>
    param($Entry)
    if ($Entry.Kind -eq 'codex') {
        if ($Entry.HostKind -eq 'terminal' -and [int]$Entry.HostPid -gt 0) { return [int]$Entry.HostPid }
        return 0
    }
    if ($Entry.Kind -and $Entry.Kind -ne 'interactive') { return 0 }
    return [int]$Entry.Key
}

function Find-SessionWindow {
    <# Finds the window that shows a session from the current processes and windows (Find-SessionConsoleWindow), or returns $null.
       Uses $Processes, $Windows and $AppWindows if they are given (to look up several sessions at once when flashing starts).
       Get-SessionWindowProcessId decides where to start. If the start time of a Codex process differs from the record (its PID was reused), there is no search #>
    param($Entry, [string]$CodeProcessName = 'Code', [object[]]$Processes = $null, [object[]]$Windows = $null, [object[]]$AppWindows = $null)
    $id = Get-SessionWindowProcessId $Entry
    if ($id -le 0) { return $null }
    if ($null -eq $Processes) {
        $Processes = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, CreationDate, Name -ErrorAction Stop)
    }
    if ($Entry.Kind -eq 'codex' -and [long]$Entry.HostStart -gt 0) {
        $self = @($Processes | Where-Object { $null -ne $_ -and [int]$_.ProcessId -eq $id }) | Select-Object -First 1
        if (-not $self -or $null -eq $self.CreationDate) { return $null }
        $start = ([datetime]$self.CreationDate).ToUniversalTime().Ticks
        if ([Math]::Abs($start - [long]$Entry.HostStart) -ge [TimeSpan]::TicksPerSecond) { return $null }
    }
    if ($null -eq $Windows) { $Windows = @(Get-ConsoleWindowList) }
    if ($null -eq $AppWindows) { $AppWindows = @(Get-OrcaWindowList) }
    return Find-SessionConsoleWindow -Processes $Processes -Windows $Windows -Id $id -CodeProcessName $CodeProcessName -AppWindows $AppWindows
}

# ---------------------------------------------------------------------------
# Groups of sessions (D-156 to D-162). orca: sessions in Orca's panes and remote ones. local: all other sessions on this PC
# ("Terminal sessions" in the menu). Each group is set to show and notify (2), show without notifying (1), or hide (0)
# ---------------------------------------------------------------------------

$script:ModeNotify = 2   # Show and notify
$script:ModeShow = 1     # Show without notifying (it still flashes. D-137)
$script:ModeHide = 0     # Hide (not in the list, the counts, the icon color, the flashing, or notifications. D-158)

function Test-OrcaAncestor {
    <# Follows the parents from process $Id. $true if it reaches Orca (Orca.exe; the daemon-host that runs the panes has the same name) before VS Code ($CodeProcessName),
       $false otherwise, and $null if $Id is not in the list (unknown). It does not look at windows, so it also works when no window of Orca is
       visible. It follows a parent only if it started before its child (Test-ParentProcess). $ById is ProcessId -> process #>
    param([hashtable]$ById, [int]$Id, [string]$CodeProcessName = 'Code')
    $cur = $ById[$Id]
    if (-not $cur) { return $null }
    for ($depth = 0; $cur -and $depth -lt 32; $depth++) {
        if ($depth -gt 0) {
            $name = [IO.Path]::GetFileNameWithoutExtension([string]$cur.Name)
            if ($name -ieq $script:OrcaProcessName) { return $true }
            if ($name -ieq $CodeProcessName) { return $false }
        }
        $parent = $ById[[int]$cur.ParentProcessId]
        if (-not (Test-ParentProcess -Child $cur -Parent $parent)) { return $false }
        $cur = $parent
    }
    return $false
}

function Get-SessionGroup {
    <# The group of a session: orca or local, or unknown if it cannot be found (then it is shown and notified. D-160).
       - A remote session (its key starts with orca:) is orca
       - For a Codex session, follow the Codex process if it is a codex.exe in a terminal (HostKind is terminal).
         Sessions of the shared daemon (daemon) and the VS Code extension (vscode) are local. If HostKind is unknown, unknown
       - For a Claude session, follow the process of the session (also for background sessions)
       If $ById is $null, decide only what can be decided without looking at processes, and return $null (not checked yet) for the rest #>
    param($Entry, [hashtable]$ById = $null, [string]$CodeProcessName = 'Code')
    if (Test-OrcaKey ([string]$Entry.Key)) { return 'orca' }
    $id = 0
    if ($Entry.Kind -eq 'codex') {
        if ($Entry.HostKind -eq 'daemon' -or $Entry.HostKind -eq 'vscode') { return 'local' }
        if ($Entry.HostKind -ne 'terminal' -or [int]$Entry.HostPid -le 0) { return 'unknown' }
        $id = [int]$Entry.HostPid
    }
    elseif (-not [int]::TryParse([string]$Entry.Key, [ref]$id) -or $id -le 0) { return 'unknown' }
    if ($null -eq $ById) { return $null }
    if ($Entry.Kind -eq 'codex' -and [long]$Entry.HostStart -gt 0) {
        # If the start time differs from the record, the PID was reused (the same as in Find-SessionWindow)
        $self = $ById[$id]
        if (-not $self -or $null -eq $self.CreationDate) { return 'unknown' }
        $start = ([datetime]$self.CreationDate).ToUniversalTime().Ticks
        if ([Math]::Abs($start - [long]$Entry.HostStart) -ge [TimeSpan]::TicksPerSecond) { return 'unknown' }
    }
    $orca = Test-OrcaAncestor -ById $ById -Id $id -CodeProcessName $CodeProcessName
    if ($null -eq $orca) { return 'unknown' }
    if ($orca) { return 'orca' }
    return 'local'
}

function Update-SessionGroups {
    <# Finds and remembers the group (Get-SessionGroup) of sessions that have not been checked yet (Group is $null). When a Codex session is resumed somewhere else,
       Update-CodexState resets it. The list of processes (which takes about 0.2 seconds) is read once, only if there is something to follow. Uses $Processes if it is given
       (for the tests). If the list cannot be read, those sessions stay unchecked and are tried again the next time (until then, they are shown and notified. D-160).
       $true if any group was decided #>
    param([hashtable]$State, [string]$CodeProcessName = 'Code', [object[]]$Processes = $null)
    $todo = @(foreach ($e in @($State.Values)) { if ($null -ne $e -and $null -eq $e.Group) { $e } })
    if ($todo.Count -eq 0) { return $false }
    $changed = $false
    $walk = @()
    foreach ($e in $todo) {
        $g = Get-SessionGroup -Entry $e
        if ($null -eq $g) { $walk += $e } else { $e.Group = $g; $changed = $true }
    }
    if ($walk.Count -eq 0) { return $changed }
    if ($null -eq $Processes) {
        try { $Processes = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, CreationDate, Name -ErrorAction Stop) }
        catch { return $changed }
    }
    $byId = @{}
    foreach ($p in $Processes) { if ($null -ne $p) { $byId[[int]$p.ProcessId] = $p } }
    foreach ($e in $walk) {
        $e.Group = Get-SessionGroup -Entry $e -ById $byId -CodeProcessName $CodeProcessName
        $changed = $true
    }
    return $changed
}

function Get-EntryGroup {
    <# The group whose setting applies (orca or local). A remote session is orca even before it is checked. Empty for sessions that have not been checked yet
       and those whose group is unknown #>
    param($Entry)
    if (Test-OrcaKey ([string]$Entry.Key)) { return 'orca' }
    if ($Entry.Group -eq 'orca' -or $Entry.Group -eq 'local') { return [string]$Entry.Group }
    return ''
}

function Get-EntryMode {
    <# How to treat a session ($script:ModeNotify, ModeShow, ModeHide), from the settings of the groups ($LocalMode, $OrcaMode).
       Sessions that have not been checked yet, and those whose group is unknown, are shown and notified (D-160) #>
    param($Entry, [int]$LocalMode = 2, [int]$OrcaMode = 2)
    switch (Get-EntryGroup $Entry) {
        'orca' { return $OrcaMode }
        'local' { return $LocalMode }
    }
    return $script:ModeNotify
}

function Get-QuietKeys {
    <# The sessions to leave out of notifications (key -> $true): those whose group is not set to "Show and notify". For $Quiet of Get-AlertNotice #>
    param([object[]]$Entries, [int]$LocalMode = 2, [int]$OrcaMode = 2)
    $keys = @{}
    foreach ($e in @($Entries)) {
        if ($null -ne $e -and (Get-EntryMode -Entry $e -LocalMode $LocalMode -OrcaMode $OrcaMode) -lt $script:ModeNotify) { $keys[[string]$e.Key] = $true }
    }
    return $keys
}

function Clear-GroupUnread {
    <# For a group ($Group) that was changed from "Hide": marks the sessions that finished while it was hidden as read (they are shown as idle. Item 5 of D-161).
       Waits and errors are the current state, so they stay (in red). Ignored rows stay too (after undoing, they are shown as finished). $true if any was marked as read #>
    param([object[]]$Entries, [string]$Group)
    $changed = $false
    foreach ($e in @($Entries)) {
        if ($null -eq $e -or (Get-EntryGroup $e) -ne $Group -or (Test-EntryAsking $e) -or (Test-EntryIgnored $e) -or -not $e.Unread) { continue }
        $e.Unread = $false
        $changed = $true
    }
    return $changed
}

function Get-SessionModes {
    <# Decides how to treat the groups from the settings (the result of Read-AndonSettings). Terminal sessions (LocalSessions) are shown and
       notified if nothing is remembered. For Orca sessions (OrcaSessions), if nothing is remembered, the option of 0.3.2 to notify of Orca sessions
       (OrcaNotify) is carried over: show and notify if it was on, otherwise show without notifying (D-140, item 2 of D-161) #>
    param($Settings)
    $local = $script:ModeNotify
    $orca = $script:ModeShow
    if ($null -ne $Settings.LocalSessions) { $local = [int]$Settings.LocalSessions }
    if ($null -ne $Settings.OrcaSessions) { $orca = [int]$Settings.OrcaSessions }
    elseif ($Settings.OrcaNotify -eq $true) { $orca = $script:ModeNotify }
    return [pscustomobject]@{ Local = $local; Orca = $orca }
}

function Get-SessionAgent {
    <# The type of agent that Orca gives to a terminal (agentIdentity in orca terminal list --json) for this session.
       The label in the list (Get-AgentLabel) uses it too #>
    param($Entry)
    if ($Entry.Kind -eq 'codex' -or $Entry.Agent -eq 'codex') { return 'codex' }
    return 'claude'
}

function Get-AgentLabel {
    <# The label in the list that shows whether a session is of Claude Code or Codex (D-175, D-176): Codex for Codex, and Claude for all others #>
    param($Entry)
    if ((Get-SessionAgent $Entry) -eq 'codex') { return 'Codex' }
    return 'Claude'
}

function Get-HorizontalName {
    <# The text of the "Session" column in the table layout: the label (Get-AgentLabel) before the name ("Claude · name". Item 2 of D-179).
       Without a name (also if it is only white space), only the label #>
    param([string]$Name, [string]$Label)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $Label }
    return '{0} · {1}' -f $Label, $Name
}

function ConvertFrom-OrcaTerminalList {
    <# Returns the list of terminals (result.terminals) from the output of orca terminal list --json. Throws if it is not ok or cannot be read.
       Also throws if the list is cut off (result.truncated): if a second terminal of the same worktree were cut off, there would seem to be only one, and the wrong tab could be selected #>
    param([string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { throw (Get-AndonText 'error.outputEmpty' 'orca terminal list --json') }
    $start = $Json.IndexOf('{')
    $end = $Json.LastIndexOf('}')
    if ($start -lt 0 -or $end -lt $start) { throw (Get-AndonText 'error.outputNotJson' 'orca terminal list --json') }
    $o = ConvertFrom-Json -InputObject $Json.Substring($start, $end - $start + 1) -ErrorAction Stop
    if ((Get-JsonValue $o 'ok') -ne $true) { throw (Get-AndonText 'error.commandFailed' 'orca terminal list --json') }
    $result = Get-JsonValue $o 'result'
    if ((Get-JsonValue $result 'truncated') -eq $true) { throw (Get-AndonText 'error.listTruncated' 'orca terminal list --json') }
    return , @(foreach ($t in @(Get-JsonValue $result 'terminals')) { if ($null -ne $t) { $t } })
}

function Select-OrcaTerminal {
    <# Chooses the tab of a session from Orca's list of terminals (ConvertFrom-OrcaTerminalList) (D-124, D-131).
       Among the terminals whose type of agent (agentIdentity) is $Agent and whose worktree contains the working folder $Cwd of the session,
       returns the handle if exactly one is in the deepest worktree. $null if there is none, or if there are two or more and they cannot be told apart.
       The handle is passed as an argument to the CLI, so it must start with a letter or digit and have only letters, digits, and _ . : - (otherwise $null).
       Orca returns paths as C:/…, so this changes / to \ and compares them without regard to case #>
    param([object[]]$Terminals, [string]$Cwd, [string]$Agent)
    if (-not $Cwd -or -not $Agent) { return $null }
    $path = $Cwd.Replace('/', '\')
    $best = @()
    $bestLength = -1
    foreach ($t in $Terminals) {
        if ($null -eq $t) { continue }
        if ([string](Get-JsonValue $t 'agentIdentity') -ine $Agent) { continue }
        if ((Get-JsonValue $t 'orphaned') -eq $true) { continue }
        $handle = [string](Get-JsonValue $t 'handle')
        $root = [string](Get-JsonValue $t 'worktreePath')
        if (-not $handle -or -not $root) { continue }
        $root = $root.Replace('/', '\')
        if (-not (Test-PathUnder -Path $path -Root $root)) { continue }
        $length = $root.TrimEnd('\').Length
        if ($length -gt $bestLength) { $best = @($handle); $bestLength = $length }
        elseif ($length -eq $bestLength) { $best += $handle }
    }
    # Check the form of the handle after counting (if handles of another form were left out first, the remaining one would be selected)
    if ($best.Count -eq 1 -and $best[0] -cmatch '^[A-Za-z0-9][A-Za-z0-9_.:-]*\z') { return $best[0] }
    return $null
}

function Get-OrcaCliPath {
    <# The path of Orca's CLI (orca.exe): resources\bin\orca.exe in the folder of the Orca.exe that has a window (D-131).
       Does not look at PATH (so that another orca is not started). $null if there is none #>
    param([string]$OrcaPath)
    if (-not $OrcaPath) { return $null }
    $dir = Split-Path -Parent $OrcaPath
    if (-not $dir) { return $null }
    $cli = Join-Path $dir 'resources\bin\orca.exe'
    if (Test-Path -LiteralPath $cli -PathType Leaf) { return $cli }
    return $null
}

function New-OrcaCliStartInfo {
    <# How to start Orca's CLI without a window. If andon was started from an Orca pane, the environment variables of the pane (those that start with ORCA_,
       which point to the current pane and to the Orca to connect to) are removed first, so that they do not reach the CLI. With $Capture, standard output is captured #>
    param([string]$Cli, [string[]]$Arguments, [switch]$Capture)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Cli
    $psi.Arguments = (@($Arguments | ForEach-Object { ConvertTo-ArgumentString $_ }) -join ' ')
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $env:USERPROFILE
    foreach ($name in @($psi.EnvironmentVariables.Keys)) {
        if ([string]$name -like 'ORCA_*') { $psi.EnvironmentVariables.Remove([string]$name) }
    }
    if ($Capture) {
        $psi.RedirectStandardOutput = $true
        $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    }
    return $psi
}

function Get-FlashMark {
    <# How to recognize the window of a session when deciding to stop flashing. If it runs in a terminal outside VS Code, that window (Window).
       Otherwise, the name in the title of the VS Code window (RootName). $SessionWindow is the result of Find-SessionWindow #>
    param($Entry, $SessionWindow)
    if ($SessionWindow -and -not $SessionWindow.IsCode) {
        return [pscustomobject]@{ RootName = $null; Window = [long]$SessionWindow.Handle }
    }
    # A remote Orca session has no folder on this PC. If Orca's window is unknown, do not recognize it by window
    if (Test-OrcaKey ([string]$Entry.Key)) { return [pscustomobject]@{ RootName = $null; Window = [long]0 } }
    return [pscustomobject]@{ RootName = (Get-VSCodeRootName (Find-VSCodeTarget -Cwd $Entry.Cwd)); Window = [long]0 }
}

function Test-DedicatedProcess {
    <# Whether the command line of the process contains this script (andon.ps1). $true for a PowerShell that was started only for andon, such as
       with the command in the docs or the shortcut in the Startup folder. $false when it is run directly in an interactive shell #>
    param([string[]]$Arguments, [string]$ScriptName)
    if (-not $ScriptName) { return $false }
    $pattern = '(^|[\\/])' + [regex]::Escape($ScriptName) + '$'
    foreach ($a in $Arguments) {
        if ($a -and [regex]::IsMatch($a.Trim('"', "'"), $pattern, 'IgnoreCase')) { return $true }
    }
    return $false
}

function Register-AppUserModelId {
    <# Registers the display name and the icon (PNG) that notifications show as their sender for an app ID (in HKCU, so no administrator rights are needed). $true if the display name was registered.
       Without this, Windows shows the ID itself as the sender, with its default picture #>
    param([string]$Id, [string]$DisplayName, [string]$IconPath, [string]$Root = 'HKCU:\Software\Classes\AppUserModelId')
    try {
        $key = Join-Path $Root $Id
        if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force -ErrorAction Stop | Out-Null }
        Set-ItemProperty -LiteralPath $key -Name DisplayName -Value $DisplayName -ErrorAction Stop
    }
    catch { return $false }
    # If the icon cannot be registered, only the default picture is shown, so go on. If there is no image, do not keep the location that was registered before
    try {
        if ($IconPath -and [IO.File]::Exists($IconPath)) { Set-ItemProperty -LiteralPath $key -Name IconUri -Value $IconPath -ErrorAction Stop }
        else { Remove-ItemProperty -LiteralPath $key -Name IconUri -ErrorAction Stop }
    }
    catch { }
    return $true
}

function Get-ProcessDescendant {
    <# Returns the descendants of process $Id in $Processes (with ProcessId, ParentProcessId and CreationDate; a list of Win32_Process),
       in the order in which to stop them (the deepest first). $StartTime is the start time of process $Id.
       A process that started before its parent does not count as a child. Windows does not change the ParentProcessId of a child when its parent ends,
       so if the PID of the parent is reused, an unrelated process looks like a child. Processes without a known start time are left out too #>
    param([object[]]$Processes, [int]$Id, [datetime]$StartTime)
    $result = @()
    foreach ($p in $Processes) {
        if ($null -eq $p -or [int]$p.ParentProcessId -ne $Id -or [int]$p.ProcessId -eq $Id) { continue }
        if ($null -eq $p.CreationDate -or $p.CreationDate -lt $StartTime) { continue }
        $result += @(Get-ProcessDescendant -Processes $Processes -Id ([int]$p.ProcessId) -StartTime $p.CreationDate)
        $result += $p
    }
    return $result
}

function Stop-ProcessTree {
    <# Stops a process and its descendants. If claude is a .cmd, stopping only cmd.exe would leave node running.
       $StartTime is the start time of process $Id (Process.StartTime). Without it, the start time of the process that is running now is used.
       If neither is known (it has already ended), the descendants are not stopped: without the start time, they cannot be told apart from unrelated processes #>
    param([int]$Id, $StartTime = $null)
    $all = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
    if ($null -eq $StartTime) {
        $self = @($all | Where-Object { [int]$_.ProcessId -eq $Id })
        if ($self.Count -gt 0) { $StartTime = $self[0].CreationDate }
    }
    if ($null -ne $StartTime) {
        foreach ($p in @(Get-ProcessDescendant -Processes $all -Id $Id -StartTime ([datetime]$StartTime))) {
            try { (Get-Process -Id ([int]$p.ProcessId) -ErrorAction Stop).Kill() } catch { }
        }
    }
    try { (Get-Process -Id $Id -ErrorAction Stop).Kill() } catch { }
}

# ---------------------------------------------------------------------------
# Checking for updates (GitHub releases)
# ---------------------------------------------------------------------------

function Test-NewerVersion {
    <# Whether $Version is newer than $Current. $false if either is not in the form MAJOR.MINOR.PATCH #>
    param([string]$Version, [string]$Current)
    if ($Version -notmatch '^\d+\.\d+\.\d+\z' -or $Current -notmatch '^\d+\.\d+\.\d+\z') { return $false }
    try { return ([version]$Version) -gt ([version]$Current) }
    catch { return $false }   # A number is too large for a version
}

function Get-UpdateInfo {
    <# Returns the new version that can be installed from the response of releases/latest (after ConvertFrom-Json), or $null.
       - Only a published release (not a draft or a pre-release) that is immutable (its assets and tag cannot change after publishing)
       - The tag is v<MAJOR.MINOR.PATCH> and newer than $CurrentVersion
       - The zip is andon-<version>.zip, downloaded only from the release of that tag in this repository. Without a sha256 digest, it is not used #>
    param($Release, [string]$CurrentVersion, [string]$Repository = $script:AndonRepository)
    if ($null -eq $Release) { return $null }
    foreach ($flag in @(@('draft', $false), @('prerelease', $false), @('immutable', $true))) {
        $value = Get-JsonValue $Release $flag[0]
        if ($value -isnot [bool] -or $value -ne $flag[1]) { return $null }
    }
    $tag = [string](Get-JsonValue $Release 'tag_name')
    $m = [regex]::Match($tag, '^v(\d+\.\d+\.\d+)\z')
    if (-not $m.Success) { return $null }
    $version = $m.Groups[1].Value
    if (-not (Test-NewerVersion -Version $version -Current $CurrentVersion)) { return $null }

    $name = "andon-$version.zip"
    $url = "https://github.com/$Repository/releases/download/$tag/$name"
    $asset = $null
    foreach ($a in @(Get-JsonValue $Release 'assets')) {
        if ($null -ne $a -and [string](Get-JsonValue $a 'name') -ceq $name) { $asset = $a; break }
    }
    if (-not $asset) { return $null }
    if ([string](Get-JsonValue $asset 'browser_download_url') -cne $url) { return $null }
    $d = [regex]::Match([string](Get-JsonValue $asset 'digest'), '^sha256:([0-9a-fA-F]{64})\z')
    if (-not $d.Success) { return $null }
    return [pscustomobject]@{
        Version = $version
        ZipUrl  = $url
        Sha256  = $d.Groups[1].Value.ToLowerInvariant()
    }
}

function Get-UpdatePrompt {
    <# The text of the dialog that asks whether to update. A click on the notification and the item in the tray menu show the same dialog #>
    param([string]$Version, [string]$CurrentVersion)
    return (@(
            (Get-AndonText 'update.available' $Version, $CurrentVersion)
            ''
            (Get-AndonText 'update.explain')
        ) -join "`r`n")
}

function Test-UpdateCheckEnabled {
    <# Whether to check for a new version. Not with -NoUpdateCheck ($Disabled), and not if there is a .git next to andon.ps1
       (developing in a clone). In a worktree, .git is a file, so any kind counts #>
    param([string]$ScriptDir, [bool]$Disabled)
    if ($Disabled -or -not $ScriptDir) { return $false }
    return -not (Test-Path -LiteralPath (Join-Path $ScriptDir '.git'))
}

function New-UpdateWorkDir {
    <# Makes the folder in which to extract the zip of an update (<temporary folder>\andon-update-<version>-<random>).
       Deletes folders that remain from earlier updates (andon-update-*) if possible #>
    param([string]$Version, [string]$TempDir = [IO.Path]::GetTempPath())
    foreach ($old in @(Get-ChildItem -LiteralPath $TempDir -Directory -Filter 'andon-update-*' -ErrorAction SilentlyContinue)) {
        try { Remove-Item -LiteralPath $old.FullName -Recurse -Force -ErrorAction Stop } catch { }
    }
    $dir = Join-Path $TempDir ('andon-update-{0}-{1}' -f $Version, [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    return $dir
}

function Expand-UpdatePackage {
    <# Checks the downloaded zip ($Bytes), extracts it to $WorkDir, and returns the path of the extracted install.ps1. Throws if a check fails.
       - Whether its sha256 is the digest of the release ($Sha256)
       - Whether andon.ps1 and install.ps1 are at the top level. Rejects items with folders or paths (which could be written somewhere else)
       It does not compare the files with the list of distributed files (Get-AndonPayload in install.ps1), so that versions with more files can be installed.
       If there are extra files, the new install.ps1 still copies only the files in its own list #>
    param([byte[]]$Bytes, [string]$Sha256, [string]$WorkDir, [long]$MaxBytes = 16MB)
    if (-not $Bytes -or $Bytes.Length -eq 0) { throw (Get-AndonText 'update.zipEmpty') }
    if ($Bytes.Length -gt $MaxBytes) { throw (Get-AndonText 'update.zipTooLarge') }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $actual = -join ($sha.ComputeHash($Bytes) | ForEach-Object { $_.ToString('x2') }) }
    finally { $sha.Dispose() }
    if (-not $Sha256 -or $actual -ne $Sha256.ToLowerInvariant()) { throw (Get-AndonText 'update.zipHash') }

    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $stream = New-Object IO.MemoryStream(, $Bytes)
    try {
        $zip = New-Object IO.Compression.ZipArchive($stream, [IO.Compression.ZipArchiveMode]::Read)
        try {
            $entries = @{}   # Names are compared without regard to case (as Windows does for file names)
            $total = 0
            foreach ($e in $zip.Entries) {
                if ($e.FullName -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*\z') { throw (Get-AndonText 'update.zipBadEntry' $e.FullName) }
                if ($entries.ContainsKey($e.FullName)) { throw (Get-AndonText 'update.zipDuplicate' $e.FullName) }
                $entries[$e.FullName] = $e
                $total += $e.Length
            }
            if ($total -gt $MaxBytes) { throw (Get-AndonText 'update.zipExpanded') }
            foreach ($required in @('andon.ps1', 'install.ps1')) {
                if (-not $entries.ContainsKey($required)) { throw (Get-AndonText 'update.zipMissing' $required) }
            }
            if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
            foreach ($e in $entries.Values) {
                [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $WorkDir $e.FullName), $false)
            }
        }
        finally { $zip.Dispose() }
    }
    finally { $stream.Dispose() }
    return Join-Path $WorkDir 'install.ps1'
}

function Get-UpdateCommand {
    <# The command that runs the extracted install.ps1 of the new version in a visible console. andon starts it and exits.
       - It has no arguments. In every version, install.ps1 without arguments updates andon (and keeps the arguments of the shortcuts and the Startup setting)
       - If install.ps1 fails (the exit code is not 0), it stays open until the Enter key is pressed, so that the reason can be read.
         If it succeeds, it waits a little before closing, so that the result can be read
       - It is passed with -EncodedCommand, so that the path is quoted correctly. In single quotes, U+2018, U+2019 and others also count as ', so they are doubled #>
    param([string]$InstallScript, [string]$SystemRoot = $env:SystemRoot)
    $quoted = $InstallScript -replace '([''\u2018\u2019\u201A\u201B])', '$1$1'
    $title = (Get-AndonText 'update.title') -replace '([''\u2018\u2019\u201A\u201B])', '$1$1'
    $failed = (Get-AndonText 'update.consoleFailed') -replace '([''\u2018\u2019\u201A\u201B])', '$1$1'
    $command = @"
`$Host.UI.RawUI.WindowTitle = '$title'
try { & '$quoted'; `$code = `$LASTEXITCODE } catch { Write-Host (`$_.Exception.Message) -ForegroundColor Red; `$code = 1 }
if (`$null -eq `$code) { `$code = 0 }
if (`$code -ne 0) { [void](Read-Host '$failed') } else { Start-Sleep -Seconds 3 }
exit `$code
"@
    return [pscustomobject]@{
        FilePath  = Join-Path $SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        Arguments = '-NoProfile -ExecutionPolicy Bypass -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    }
}

# ---------------------------------------------------------------------------
# Start at sign-in (the tray menu). The setting is simply whether the shortcut exists in the Startup folder.
# The names of the functions must differ from those in install.ps1 (the tests dot-source both files in the same scope)
# ---------------------------------------------------------------------------

function Get-LogonStartupLayout {
    <# Where andon is installed, the shortcuts in the Start menu and the Startup folder, and the key where Windows records whether they are enabled
       under "Startup apps" in Task Manager. The same places as Get-AndonLayout in install.ps1 #>
    return [pscustomobject]@{
        InstallDir  = Join-Path $env:LOCALAPPDATA 'Programs\andon'
        StartMenu   = Join-Path ([Environment]::GetFolderPath('Programs')) 'andon.lnk'
        Startup     = Join-Path ([Environment]::GetFolderPath('Startup')) 'andon.lnk'
        ApprovedKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'
    }
}

function Test-LogonStartupAvailable {
    <# Whether to show "Start at sign-in" in the tray menu: only if this is the installed andon.ps1 and
       there is a shortcut in the Start menu to copy. Not when running from a clone #>
    param([string]$ScriptDir, [string]$InstallDir, [string]$StartMenu)
    if (-not $ScriptDir -or -not $InstallDir -or -not $StartMenu) { return $false }
    try {
        if ([IO.Path]::GetFullPath($ScriptDir).TrimEnd('\') -ine [IO.Path]::GetFullPath($InstallDir).TrimEnd('\')) { return $false }
    }
    catch { return $false }
    return (Test-LogonStartupShortcut -Path $StartMenu)
}

function Test-LogonStartupShortcut {
    <# Whether a shortcut starts andon.ps1. A shortcut with the same name that starts something else does not count as andon's #>
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    $shell = New-Object -ComObject WScript.Shell
    try { $arguments = [string]$shell.CreateShortcut($Path).Arguments }
    finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell) }
    return [bool]($arguments -match '(?i)[\\/"\s]andon\.ps1')
}

function Test-LogonStartupDisabled {
    <# Whether there is a record that andon.lnk is disabled in Task Manager. It is disabled if the lowest bit of the first byte is 1
       (02 is enabled and 03 is disabled. The same as Test-StartupDisabled in install.ps1) #>
    param([string]$ApprovedKey)
    if (-not $ApprovedKey -or -not (Test-Path -LiteralPath $ApprovedKey)) { return $false }
    $value = (Get-Item -LiteralPath $ApprovedKey).GetValue('andon.lnk')
    return [bool]($value -is [byte[]] -and $value.Length -gt 0 -and ($value[0] -band 1))
}

function Get-LogonStartup {
    <# Whether "Start at sign-in" is checked: $true if andon's shortcut is in the Startup folder and is not disabled in Task Manager #>
    param([string]$Startup, [string]$ApprovedKey)
    if (-not (Test-LogonStartupShortcut -Path $Startup)) { return $false }
    return -not (Test-LogonStartupDisabled -ApprovedKey $ApprovedKey)
}

function Set-LogonStartup {
    <# Changes "Start at sign-in".
       - On: copies the shortcut of the Start menu to the Startup folder (keeps one that is already andon's).
         It has the same contents as the one that install.ps1 makes, including the arguments at the end of the target (such as -ScanMs)
       - Off: deletes andon's shortcut from the Startup folder
       In both cases, deletes the record of Windows about whether it is enabled in Task Manager. The record remains after the shortcut is deleted,
       and an old "disabled" would apply again when it is turned on later. Without a record, Windows treats it as enabled.
       Throws if it cannot be changed (the caller shows a message). andon does not change $ErrorActionPreference, so this uses -ErrorAction Stop #>
    param([bool]$Enabled, [string]$StartMenu, [string]$Startup, [string]$ApprovedKey)
    if ($Enabled) {
        if (-not (Test-LogonStartupShortcut -Path $Startup)) {
            if (-not (Test-LogonStartupShortcut -Path $StartMenu)) { throw (Get-AndonText 'error.noShortcut' $StartMenu) }
            $dir = Split-Path -Parent $Startup
            if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null }
            Copy-Item -LiteralPath $StartMenu -Destination $Startup -Force -ErrorAction Stop
        }
    }
    elseif (Test-LogonStartupShortcut -Path $Startup) {
        Remove-Item -LiteralPath $Startup -Force -ErrorAction Stop
    }
    # If an andon.lnk that is not andon's is still there, the record belongs to that shortcut, so leave it alone
    if ((Test-Path -LiteralPath $Startup -PathType Leaf) -and -not (Test-LogonStartupShortcut -Path $Startup)) { return }
    if ($ApprovedKey -and (Test-Path -LiteralPath $ApprovedKey) -and ((Get-Item -LiteralPath $ApprovedKey).GetValueNames() -contains 'andon.lnk')) {
        Remove-ItemProperty -LiteralPath $ApprovedKey -Name 'andon.lnk' -ErrorAction Stop
    }
}

# ---------------------------------------------------------------------------
# Settings (DWORD values in HKCU\Software\tbshiki\andon): the position and size of the window, "On top", the theme, the vertical layout, and
# how to treat the groups of sessions (LocalSessions, OrcaSessions). OrcaNotify, the option of 0.3.2 to notify of Orca sessions, is only read, to carry it over.
# andon goes on with the defaults if they cannot be read or have impossible values. The names of the functions must differ from those in install.ps1
# ---------------------------------------------------------------------------

function Get-AndonSettingsKey {
    <# The key of the settings. Remove-AndonRegistry in install.ps1 deletes this key when uninstalling #>
    return 'HKCU:\Software\tbshiki\andon'
}

function Read-AndonSettings {
    <# Reads the settings. If a value is missing, is not a DWORD, or is impossible, its group (position, size, on top, theme, vertical layout, Orca notifications,
       how to treat the groups, how to treat dev servers) becomes $null, and the default is used.
       A position can be negative (a screen to the left of or above the primary one). A size that is too small is not used, because the window would be hard to use.
       Does not fail if the key cannot be read #>
    param([string]$Key, [int]$MinWidth = 160, [int]$MinHeight = 80, [int]$Limit = 100000)
    $raw = @{}
    $remoteText = $null
    try {
        if ($Key -and (Test-Path -LiteralPath $Key)) {
            $item = Get-Item -LiteralPath $Key
            $names = $item.GetValueNames()
            # Only the selected Orca servers are a string (IDs separated by ;)
            if ($names -contains 'OrcaRemote' -and $item.GetValueKind('OrcaRemote') -eq [Microsoft.Win32.RegistryValueKind]::String) {
                $remoteText = [string]$item.GetValue('OrcaRemote')
            }
            foreach ($name in 'Left', 'Top', 'Width', 'Height', 'TopMost', 'Theme', 'Vertical', 'OrcaNotify', 'LocalSessions', 'OrcaSessions', 'ServerIdle', 'DeviceExport', 'UseDaemon', 'Limits', 'Language') {
                if ($names -notcontains $name) { continue }
                if ($item.GetValueKind($name) -ne [Microsoft.Win32.RegistryValueKind]::DWord) { continue }
                $raw[$name] = [int]$item.GetValue($name)
            }
        }
    }
    catch { $raw = @{}; $remoteText = $null }
    $s = [pscustomobject]@{
        Left = $null; Top = $null; Width = $null; Height = $null; TopMost = $null; Theme = $null; Vertical = $null; OrcaNotify = $null; OrcaRemote = @()
        LocalSessions = $null; OrcaSessions = $null; ServerIdle = $null; DeviceExport = $null; UseDaemon = $false; Limits = $false; Language = $null
    }
    $s.OrcaRemote = ConvertFrom-OrcaRemoteSetting $remoteText   # This returns an array (wrapping it in @() would make an array of arrays)
    if ($raw.ContainsKey('Left') -and $raw.ContainsKey('Top') -and
        [Math]::Abs($raw['Left']) -le $Limit -and [Math]::Abs($raw['Top']) -le $Limit) {
        $s.Left = $raw['Left']; $s.Top = $raw['Top']
    }
    if ($raw.ContainsKey('Width') -and $raw.ContainsKey('Height') -and
        $raw['Width'] -ge $MinWidth -and $raw['Height'] -ge $MinHeight -and $raw['Width'] -le $Limit -and $raw['Height'] -le $Limit) {
        $s.Width = $raw['Width']; $s.Height = $raw['Height']
    }
    if ($raw.ContainsKey('TopMost') -and ($raw['TopMost'] -eq 0 -or $raw['TopMost'] -eq 1)) { $s.TopMost = ($raw['TopMost'] -eq 1) }
    if ($raw.ContainsKey('Theme') -and $raw['Theme'] -ge 0 -and $raw['Theme'] -lt $script:ThemeChoices.Count) { $s.Theme = $script:ThemeChoices[$raw['Theme']] }
    if ($raw.ContainsKey('Language') -and $raw['Language'] -ge 0 -and $raw['Language'] -lt $script:AndonLanguageChoices.Count) { $s.Language = $script:AndonLanguageChoices[$raw['Language']] }
    if ($raw.ContainsKey('Vertical') -and ($raw['Vertical'] -eq 0 -or $raw['Vertical'] -eq 1)) { $s.Vertical = ($raw['Vertical'] -eq 1) }
    if ($raw.ContainsKey('OrcaNotify') -and ($raw['OrcaNotify'] -eq 0 -or $raw['OrcaNotify'] -eq 1)) { $s.OrcaNotify = ($raw['OrcaNotify'] -eq 1) }
    # "Treat dev servers as idle" (D-172. On by default)
    if ($raw.ContainsKey('ServerIdle') -and ($raw['ServerIdle'] -eq 0 -or $raw['ServerIdle'] -eq 1)) { $s.ServerIdle = ($raw['ServerIdle'] -eq 1) }
    if ($raw.ContainsKey('UseDaemon')) { $s.UseDaemon = $raw['UseDaemon'] -eq 1 }
    # "Show usage limits" (off by default. D-260)
    if ($raw.ContainsKey('Limits')) { $s.Limits = $raw['Limits'] -eq 1 }
    # "Show on a USB device" (off by default)
    if ($raw.ContainsKey('DeviceExport') -and ($raw['DeviceExport'] -eq 0 -or $raw['DeviceExport'] -eq 1)) { $s.DeviceExport = ($raw['DeviceExport'] -eq 1) }
    # How to treat a group: 0 (hide), 1 (show without notifying), 2 (show and notify)
    foreach ($name in 'LocalSessions', 'OrcaSessions') {
        if ($raw.ContainsKey($name) -and $raw[$name] -ge 0 -and $raw[$name] -le 2) { $s.$name = $raw[$name] }
    }
    return $s
}

# ---------------------------------------------------------------------------
# Theme (Match Windows, Light, Dark). Theme in the settings is the index in $script:ThemeChoices.
# Colors are arrays of R, G, B, and the GUI part turns them into Color. The colors of the light window are $null (the defaults of Windows)
# ---------------------------------------------------------------------------

$script:ThemeChoices = @('System', 'Light', 'Dark')   # 0: Match Windows (default), 1: Light, 2: Dark

function Get-SystemAppsTheme {
    <# The "app mode" of Windows. Dark if AppsUseLightTheme is 0, and Light otherwise (1, no value, or it cannot be read) #>
    param([string]$Key)
    try {
        if ($Key -and (Test-Path -LiteralPath $Key)) {
            $item = Get-Item -LiteralPath $Key
            if ($item.GetValueNames() -contains 'AppsUseLightTheme' -and
                $item.GetValueKind('AppsUseLightTheme') -eq [Microsoft.Win32.RegistryValueKind]::DWord -and
                [int]$item.GetValue('AppsUseLightTheme') -eq 0) { return 'Dark' }
        }
    }
    catch { }
    return 'Light'
}

function Resolve-AndonTheme {
    <# Decides the palette to use (Light or Dark) from the chosen theme (System, Light, Dark; anything else and $null mean System) and the app mode of Windows #>
    param([string]$Choice, [string]$SystemTheme)
    if ($Choice -eq 'Light' -or $Choice -eq 'Dark') { return $Choice }
    if ($SystemTheme -eq 'Dark') { return 'Dark' }
    return 'Light'
}

function Set-MenuRenderer {
    <# Sets the renderer of a menu. $null goes back to the default drawing of Windows.
       Setting RenderMode to ManagerRenderMode to go back would leave the previous renderer inside the menu. Setting the same one again later would then
       count as "no change" and do nothing, and only the menu would stay light after going back to dark. Setting $null leaves nothing inside #>
    param($Menu, $Renderer)
    $Menu.Renderer = $Renderer
}

function Get-ThemePalette {
    <# The palettes. Rows has the background (Back), the text (Fore), bold (Bold), and the background under the mouse in the vertical layout (Hover: a little darker
       in light, a little lighter in dark. D-77) of a row for each sort order (Get-Rank). RowLine is the line between rows in the vertical layout. Tip, TipText and TipBorder are the background, the text, and
       the border of the small window that shows the contents of the row under the mouse (they have a color in both themes). A $null color stays at the default #>
    param([string]$Theme)
    if ($Theme -eq 'Dark') {
        return [pscustomobject]@{
            Name = 'Dark'
            Back = @(32, 32, 32); Text = @(235, 235, 235); SubText = @(160, 160, 160)
            List = @(25, 25, 25); ListText = @(235, 235, 235); RowLine = @(55, 55, 55)
            Header = @(43, 43, 43); HeaderText = @(235, 235, 235); HeaderLine = @(70, 70, 70)
            Button = @(55, 55, 55); ButtonHover = @(70, 70, 70); ButtonBorder = @(90, 90, 90)
            Menu = @(43, 43, 43); MenuText = @(235, 235, 235); MenuDisabled = @(130, 130, 130); MenuSelected = @(65, 65, 65); MenuBorder = @(70, 70, 70)
            Tip = @(43, 43, 43); TipText = @(235, 235, 235); TipBorder = @(100, 100, 100)
            # Hover is the background with 12% white. For idle, it stays dark enough for the gray text to be readable (a contrast ratio of 4.5 or more)
            Rows = @{
                0 = [pscustomobject]@{ Back = @(110, 38, 38); Fore = @(255, 255, 255); Bold = $true; Hover = @(127, 64, 64) }    # Waiting: dark red
                1 = [pscustomobject]@{ Back = @(105, 85, 20); Fore = @(255, 255, 255); Bold = $true; Hover = @(123, 105, 48) }   # Finished: dark yellow
                2 = [pscustomobject]@{ Back = @(30, 64, 38); Fore = @(235, 235, 235); Bold = $false; Hover = @(56, 86, 64) }     # Running: dark green
                3 = [pscustomobject]@{ Back = @(25, 25, 25); Fore = @(140, 140, 140); Bold = $false; Hover = @(37, 37, 37) }     # Idle
                # Ignored: the same gray as idle (D-252). Seen waits and errors: the dark red of waiting, halfway to the background, and not bold (D-253)
                ignored = [pscustomobject]@{ Back = @(25, 25, 25); Fore = @(140, 140, 140); Bold = $false; Hover = @(37, 37, 37) }
                seen = [pscustomobject]@{ Back = @(68, 32, 32); Fore = @(235, 235, 235); Bold = $false; Hover = @(90, 59, 59) }
                # Shell running (a shell that was seen): the dark green of running with 15% white (D-170)
                shell = [pscustomobject]@{ Back = @(64, 93, 71); Fore = @(235, 235, 235); Bold = $false; Hover = @(87, 112, 93) }
            }
        }
    }
    return [pscustomobject]@{
        Name = 'Light'
        Back = $null; Text = $null; SubText = @(105, 105, 105)   # The status text is DimGray
        List = $null; ListText = $null; RowLine = @(225, 225, 225)
        Header = $null; HeaderText = $null; HeaderLine = $null
        Button = $null; ButtonHover = $null; ButtonBorder = $null
        Menu = $null; MenuText = $null; MenuDisabled = $null; MenuSelected = $null; MenuBorder = $null
        Tip = @(255, 255, 255); TipText = @(40, 40, 40); TipBorder = @(118, 118, 118)
        # Hover is the background (white for idle) with 7% black
        Rows = @{
            0 = [pscustomobject]@{ Back = @(255, 210, 210); Fore = $null; Bold = $true; Hover = @(237, 195, 195) }
            1 = [pscustomobject]@{ Back = @(255, 240, 180); Fore = $null; Bold = $true; Hover = @(237, 223, 167) }
            2 = [pscustomobject]@{ Back = @(228, 248, 230); Fore = $null; Bold = $false; Hover = @(212, 230, 214) }
            3 = [pscustomobject]@{ Back = $null; Fore = @(128, 128, 128); Bold = $false; Hover = @(237, 237, 237) }      # Gray
            # Ignored: the same gray as idle (D-252). Seen waits and errors: the light red of waiting with 55% white, and not bold (D-253)
            ignored = [pscustomobject]@{ Back = $null; Fore = @(128, 128, 128); Bold = $false; Hover = @(237, 237, 237) }
            seen = [pscustomobject]@{ Back = @(255, 235, 235); Fore = $null; Bold = $false; Hover = @(237, 219, 219) }
            # Shell running (a shell that was seen): the light green of running with 40% white (D-170)
            shell = [pscustomobject]@{ Back = @(239, 251, 240); Fore = $null; Bold = $false; Hover = @(222, 233, 223) }
        }
    }
}

function Get-RowStyle {
    <# The colors of a row (one of Rows in Get-ThemePalette): one for each sort order (Get-Rank). Only a shell that was seen (Shell running)
       is paler than running, although it is sorted like running (D-170) #>
    param($Palette, $Entry)
    if (Test-EntryIgnored $Entry) { return $Palette.Rows['ignored'] }
    if (Test-EntrySeen $Entry) { return $Palette.Rows['seen'] }
    if ($Entry.Status -eq 'shell' -and -not $Entry.Unread -and -not $Entry.ShellIdle) { return $Palette.Rows['shell'] }
    return $Palette.Rows[(Get-Rank $Entry)]
}

function Get-ContrastRatio {
    <# The contrast ratio (WCAG 2) of two colors (R, G, B). Used to check that text is readable #>
    param([int[]]$Fore, [int[]]$Back)
    $lum = {
        param([int[]]$c)
        $v = foreach ($x in $c) {
            $s = $x / 255.0
            if ($s -le 0.03928) { $s / 12.92 } else { [Math]::Pow(($s + 0.055) / 1.055, 2.4) }
        }
        0.2126 * $v[0] + 0.7152 * $v[1] + 0.0722 * $v[2]
    }
    $a = & $lum $Fore
    $b = & $lum $Back
    return ([Math]::Max($a, $b) + 0.05) / ([Math]::Min($a, $b) + 0.05)
}

function Write-AndonSettings {
    <# Writes settings. $Values is name -> integer, written as DWORDs. Creates the key if it does not exist #>
    param([string]$Key, [System.Collections.IDictionary]$Values)
    if (-not $Key) { throw (Get-AndonText 'error.settingsKey') }
    if (-not (Test-Path -LiteralPath $Key)) { New-Item -Path $Key -Force | Out-Null }
    foreach ($name in $Values.Keys) {
        New-ItemProperty -LiteralPath $Key -Name $name -PropertyType DWord -Value ([int]$Values[$name]) -Force | Out-Null
    }
}

function Write-AndonSettingText {
    <# Writes a setting as a string (the IDs of the selected Orca servers). Creates the key if it does not exist #>
    param([string]$Key, [string]$Name, [string]$Value)
    if (-not $Key) { throw (Get-AndonText 'error.settingsKey') }
    if (-not (Test-Path -LiteralPath $Key)) { New-Item -Path $Key -Force | Out-Null }
    New-ItemProperty -LiteralPath $Key -Name $Name -PropertyType String -Value $Value -Force | Out-Null
}

function Test-VerticalLayout {
    <# Whether to start with the vertical layout. $Saved is the result of Read-AndonSettings. Follows the last choice if there is one, otherwise vertical (D-269) #>
    param($Saved)
    return $null -eq $Saved -or $Saved.Vertical -ne $false
}

function Get-StatusColumnWidth {
    <# The width of the Status column in the table layout, at 96 dpi. English labels are longer #>
    param([string]$Language = $script:AndonLanguage)
    if ($Language -ceq 'en') { return 180 }
    return 80
}

function Get-CounterSplit {
    <# The width of the left counter (permissions) above the vertical list: 55% of the width, or more if its text needs more and the right one (finished) can spare it.
       $Left and $Right are the widths of the texts #>
    param([int]$Width, [int]$Left, [int]$Right)
    $share = [int]($Width * 0.55)
    return [Math]::Max($share, [Math]::Min($Left, $Width - $Right))
}

function Get-DefaultClientSize {
    <# The size of the contents of the window when no size is remembered (at 96 dpi). Narrow and tall in the vertical layout, wide enough for the columns in the table layout (D-269) #>
    param([bool]$Vertical, [string]$Language = $script:AndonLanguage)
    if ($Vertical) { return [pscustomobject]@{ Width = 300; Height = 420 } }
    return [pscustomobject]@{ Width = 560 + (Get-StatusColumnWidth $Language); Height = 230 }
}

function Get-WindowPlacement {
    <# Decides the position and size of the window. $Screens has the working areas of the screens (without the taskbar; with Left, Top, Width and Height),
       the primary screen first. $Saved is the result of Read-AndonSettings.
       - Without a remembered position, it goes to the bottom right of the primary screen ($Margin from the edges)
       - With one, it is moved to fit in the screen with the largest overlap (or, without any overlap, the screen whose center is nearest)
       - The size is the remembered one (or $DefaultWidth x $DefaultHeight), made smaller if it is larger than the screen #>
    param($Saved, [object[]]$Screens, [int]$DefaultWidth, [int]$DefaultHeight, [int]$Margin = 8)
    $w = $DefaultWidth
    $h = $DefaultHeight
    if ($null -ne $Saved -and $null -ne $Saved.Width -and $null -ne $Saved.Height) { $w = [int]$Saved.Width; $h = [int]$Saved.Height }
    $hasPosition = $null -ne $Saved -and $null -ne $Saved.Left -and $null -ne $Saved.Top
    # Make them integers (with strings, + would join them and the calculation would be wrong)
    $left = 0
    $top = 0
    if ($hasPosition) { $left = [int]$Saved.Left; $top = [int]$Saved.Top }
    $screen = $Screens[0]
    if ($hasPosition) {
        $best = $null
        $bestArea = 0
        foreach ($s in $Screens) {
            $overlapX = [Math]::Min($left + $w, $s.Left + $s.Width) - [Math]::Max($left, $s.Left)
            $overlapY = [Math]::Min($top + $h, $s.Top + $s.Height) - [Math]::Max($top, $s.Top)
            if ($overlapX -gt 0 -and $overlapY -gt 0 -and [double]$overlapX * $overlapY -gt $bestArea) {
                $best = $s
                $bestArea = [double]$overlapX * $overlapY
            }
        }
        if (-not $best) {
            $bestDistance = [double]::MaxValue
            foreach ($s in $Screens) {
                $dx = ($left + $w / 2.0) - ($s.Left + $s.Width / 2.0)
                $dy = ($top + $h / 2.0) - ($s.Top + $s.Height / 2.0)
                if ($dx * $dx + $dy * $dy -lt $bestDistance) { $best = $s; $bestDistance = $dx * $dx + $dy * $dy }
            }
        }
        $screen = $best
    }
    $w = [Math]::Min($w, $screen.Width)
    $h = [Math]::Min($h, $screen.Height)
    if ($hasPosition) {
        $x = [Math]::Min([Math]::Max($left, $screen.Left), $screen.Left + $screen.Width - $w)
        $y = [Math]::Min([Math]::Max($top, $screen.Top), $screen.Top + $screen.Height - $h)
    }
    else {
        $x = [Math]::Max($screen.Left, $screen.Left + $screen.Width - $w - $Margin)
        $y = [Math]::Max($screen.Top, $screen.Top + $screen.Height - $h - $Margin)
    }
    return [pscustomobject]@{ Left = [int]$x; Top = [int]$y; Width = [int]$w; Height = [int]$h }
}

# ---------------------------------------------------------------------------
# The vertical layout (D-35, D-74 to D-79). Each session has 3 lines: the state (left) and the elapsed time (right end),
# the name (left) and the Claude Code or Codex label (right end. D-175), and the folder. Vertical in the settings is 1 (vertical) or 0 (table). The GUI part draws the rows (Show-VerticalItem)
# ---------------------------------------------------------------------------

function Get-VerticalName {
    <# The text of the middle line in the vertical layout: the name of the session, or without one, the name of the folder (the last folder of cwd, decided as for notifications).
       If the folder has no name, such as directly under a drive, cwd itself. The bottom line shows cwd in all cases #>
    param([string]$Name, [string]$Cwd)
    if (-not [string]::IsNullOrWhiteSpace($Name)) { return $Name }
    if (-not $Cwd) { return '' }
    $leaf = Get-CwdLeaf $Cwd
    if (-not $leaf) { return $Cwd }   # If there is none (also if the path has characters that are not allowed), show cwd itself
    return $leaf
}

function Get-VerticalRowHeight {
    <# The height of a session in the vertical layout: 3 lines of text ($LineHeight each) and the space above and below #>
    param([int]$LineHeight, [int]$Padding)
    return 3 * $LineHeight + 2 * $Padding
}

function Get-VerticalItemLayout {
    <# Where the text goes in a session of the vertical layout (Left, Top, Width, Height). $Left, $Top and $Width are the position and width of the row.
       In the top line, the state is on the left and the elapsed time at the right end (drawn right-aligned in the full width of the line). The state is narrower by
       the width of the elapsed time ($ElapsedWidth) and a gap ($Gap), so that they do not overlap. In the middle line, the name is on the left and the Claude Code or Codex label at the right end
       (drawn right-aligned in the full width of the line. D-175, item 1 of D-179). The name is narrower by the width of the label ($AgentWidth) and the gap.
       The bottom line is the folder. If there is not enough width, it stops at 0 #>
    param([int]$Left, [int]$Top, [int]$Width, [int]$LineHeight, [int]$Padding, [int]$ElapsedWidth, [int]$Gap, [int]$AgentWidth = 0)
    $x = $Left + $Padding
    $w = [Math]::Max(0, $Width - 2 * $Padding)
    $y = $Top + $Padding
    $statusWidth = $w
    if ($ElapsedWidth -gt 0) { $statusWidth = [Math]::Max(0, $w - $ElapsedWidth - $Gap) }
    $nameWidth = $w
    if ($AgentWidth -gt 0) { $nameWidth = [Math]::Max(0, $w - $AgentWidth - $Gap) }
    return [pscustomobject]@{
        Status  = [pscustomobject]@{ Left = $x; Top = $y; Width = $statusWidth; Height = $LineHeight }
        Elapsed = [pscustomobject]@{ Left = $x; Top = $y; Width = $w; Height = $LineHeight }
        Name    = [pscustomobject]@{ Left = $x; Top = $y + $LineHeight; Width = $nameWidth; Height = $LineHeight }
        Agent   = [pscustomobject]@{ Left = $x; Top = $y + $LineHeight; Width = $w; Height = $LineHeight }
        Folder  = [pscustomobject]@{ Left = $x; Top = $y + 2 * $LineHeight; Width = $w; Height = $LineHeight }
    }
}

# ---------------------------------------------------------------------------
# The small window that shows the contents of the row under the mouse. When the mouse stays on a row, it shows the contents in full
# (the folder in the bottom line of the vertical layout is shortened in the middle if it does not fit, so this makes it readable).
# This does not use the ToolTip of Windows Forms. When the text set with SetToolTip on the list (ListView) changes, ToolTip destroys its own window,
# and nothing appears after that (seen in .NET Framework 4.8 and .NET 10). The text changes for each row, so andon shows its own window.
# The type of the window is defined here, and the GUI part shows and hides it (Show-HoverTip)
# ---------------------------------------------------------------------------

function Format-HoverTime {
    # startedAt can be a number in seconds or milliseconds, or an ISO date and time. Do not guess a time from an unknown value.
    param($Value, [datetime]$Now)
    if ($null -eq $Value) { return }
    if ($Value -is [datetime]) {
        $at = $Value
        if ($at.Kind -eq 'Utc') { $at = $at.ToLocalTime() }
    }
    elseif ([string]$Value -match '^[0-9]{13}\z') { $at = [DateTimeOffset]::FromUnixTimeMilliseconds([long]$Value).LocalDateTime }
    elseif ([string]$Value -match '^[0-9]{10}\z') { $at = [DateTimeOffset]::FromUnixTimeSeconds([long]$Value).LocalDateTime }
    elseif ([string]$Value -match '^[0-9]{4}-[0-9]{2}-[0-9]{2}T') { $at = ConvertTo-LimitTime $Value }
    else { return }
    if (-not $at -or $at -gt $Now) { return }
    if ($at.Date -eq $Now.Date) { return $at.ToString('HH:mm:ss') }
    return $at.ToString((Get-AndonText 'time.fullFormat'), [Globalization.CultureInfo]::InvariantCulture)
}

function Get-HoverTipText {
    <# Uses only the values of the row from the regular refresh. Does not look at files, processes or external services when the mouse is on a row. #>
    param($Entry, [datetime]$Now)
    if ($null -eq $Entry) { return '' }
    $first = Get-StatusLabel $Entry
    if (Test-EntryPending $Entry) { $first += Get-AndonText 'hover.unseen' }
    $since = Format-HoverTime $Entry.Since $Now
    if ($since) { $first += ' · ' + (Format-Elapsed ($Now - $Entry.Since)) }
    $lines = @($first, (Get-HorizontalName -Name $Entry.Name -Label (Get-AgentLabel $Entry)))
    if ($Entry.Status -eq 'shell') {
        if ($Entry.Server -eq $true) { $lines += Get-AndonText 'hover.serverOnly' }
        else { $lines += Get-AndonText 'hover.shellRunning' }
    }
    if ($Entry.AskWait.Under) { $lines += Get-AndonText 'hover.askSubagent' }
    if ($since) { $lines += Get-AndonText 'hover.since' $since }
    $started = Format-HoverTime $Entry.StartedAt $Now
    if ($started) { $lines += Get-AndonText 'hover.started' $started }

    $source = if ($Entry.Remote) { Get-AndonText 'hover.sourceOrcaRemote' }
    elseif ($Entry.Group -eq 'orca') { 'Orca' }
    elseif ($Entry.Kind -eq 'codex') {
        switch ($Entry.HostKind) {
            'terminal' { Get-AndonText 'hover.sourceTerminal' }
            'vscode' { 'VS Code' }
            'daemon' { Get-AndonText 'hover.sourceDaemon' }
        }
    }
    elseif ($Entry.Sdk) { 'SDK' }
    if ($source) { $lines += Get-AndonText 'hover.source' $source }
    if ($Entry.Kind -eq 'codex' -and (Test-CodexKey ([string]$Entry.Key))) {
        $id = $Entry.Key.Substring($script:CodexKeyPrefix.Length)
        if ($id) { $lines += Get-AndonText 'hover.sessionId' $id.Substring([Math]::Max(0, $id.Length - 8)) }
    }
    if ($Entry.Remote.EnvName) { $lines += Get-AndonText 'hover.server' $Entry.Remote.EnvName }
    if (-not [string]::IsNullOrWhiteSpace($Entry.Cwd)) { $lines += $Entry.Cwd }
    return ($lines -join "`n")
}

function Get-HoverTipLocation {
    <# Where to put the window (Left and Top). Below the cursor ($CursorX, $CursorY), with its left edge at the cursor
       ($Below lower, so that it does not overlap the picture of the cursor). If it would go past the right of the working area of the screen ($Area, with Left, Top, Width and Height),
       it moves left until it fits. If it would go past the bottom, it goes above the cursor ($Above higher). andon is often at the bottom right of the screen,
       so both happen often. If it still does not fit, it is aligned with the left and top of the working area #>
    param([int]$CursorX, [int]$CursorY, [int]$Width, [int]$Height, $Area, [int]$Below, [int]$Above)
    $x = $CursorX
    $y = $CursorY + $Below
    if ($x + $Width -gt $Area.Left + $Area.Width) { $x = $Area.Left + $Area.Width - $Width }
    if ($y + $Height -gt $Area.Top + $Area.Height) { $y = $CursorY - $Above - $Height }
    if ($x -lt $Area.Left) { $x = $Area.Left }
    if ($y -lt $Area.Top) { $y = $Area.Top }
    return [pscustomobject]@{ Left = [int]$x; Top = [int]$y }
}

function Get-FormsTypeReferences {
    <# The assemblies to reference when Add-Type compiles a type that inherits from Windows Forms. In PowerShell 7 (.NET), the types of Windows Forms are
       in separate assemblies, so those are added too. Loads them by name if they are not loaded yet (Windows PowerShell 5.1 does not
       have them, so those that cannot be loaded are skipped) #>
    $refs = @([System.Windows.Forms.Form].Assembly.Location, [System.Drawing.Color].Assembly.Location, [System.Drawing.Graphics].Assembly.Location,
        [System.ComponentModel.Component].Assembly.Location)
    foreach ($n in 'System.Windows.Forms.Primitives', 'System.Drawing.Primitives', 'System.ComponentModel.Primitives', 'System.Runtime', 'netstandard', 'System.Private.Windows.Core') {
        $a = [AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -eq $n } | Select-Object -First 1
        if (-not $a) { try { $a = [Reflection.Assembly]::Load($n) } catch { $a = $null } }
        if ($a -and $a.Location) { $refs += $a.Location }
    }
    return @($refs | Sort-Object -Unique)
}

function Initialize-HoverTipType {
    <# Defines the type of the window that shows the contents of the row under the mouse (AndonTipWindow). It differs from an ordinary form in three ways.
       Showing it does not change the foreground window (andon is watched while working in other windows, so it must not take the focus).
       It appears in front of other windows, and not in Alt+Tab or on the taskbar. It does not receive the mouse (even when the window is under the cursor, the mouse
       reaches the list below. Otherwise the mouse would count as having left the list, and the window would close and appear again and again).
       RaiseWithoutActivation raises the window to the top of the "always on top" windows. andon can be always on top too, so after a click on
       andon, andon is higher, and a window shown without taking the focus would be hidden behind it. Called every time it is shown.
       Windows PowerShell 5.1 compiles it as C# 5, so do not use newer syntax #>
    if ('AndonTipWindow' -as [type]) { return }
    Add-Type -ReferencedAssemblies (Get-FormsTypeReferences) -ErrorAction Stop -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public class AndonTipWindow : Form {
    [DllImport("user32.dll")]
    private static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
    public AndonTipWindow() {
        // Draw off the screen first and then show it at once (so that it does not flicker when the text changes)
        SetStyle(ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint, true);
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
        get {
            CreateParams cp = base.CreateParams;
            // WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST
            cp.ExStyle |= 0x08000000 | 0x00000080 | 0x00000008;
            return cp;
        }
    }
    protected override void WndProc(ref Message m) {
        // Return HTTRANSPARENT for WM_NCHITTEST (the same as the tooltips of Windows)
        if (m.Msg == 0x0084) { m.Result = new IntPtr(-1); return; }
        base.WndProc(ref m);
    }
    public void RaiseWithoutActivation() {
        // If the window does not exist yet, do nothing (it appears at the top when it is created)
        if (!IsHandleCreated) { return; }
        // HWND_TOPMOST. SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE (does not change the position or size, and does not take the focus)
        SetWindowPos(Handle, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010);
    }
}
'@
}

# ---------------------------------------------------------------------------
# Codex sessions (D-109 to D-115). andon-codex-hook.ps1, which runs from Codex's hooks, writes the state of each session to
# %LOCALAPPDATA%\andon\codex\<session ID>.json. andon watches the names and modification times of the files in that folder and
# reads them when they change (andon's own hook wrote them, so their contents are read). The key of a Codex session is codex:<session ID>.
# In an ordinary terminal, codex runs in the shared daemon, so andon does not look for a window, and opens the working folder in VS Code.
# If the Codex process is a codex.exe in a terminal (HostKind is terminal, such as Codex in an Orca pane), andon looks for the window
# from that process, as for Claude (Get-SessionWindowProcessId. D-127)
# ---------------------------------------------------------------------------

$script:CodexKeyPrefix = 'codex:'

# The functions for hooks.json and the location of the records are in the hook script. If it cannot be loaded, Codex sessions are not listed
$script:CodexHookScript = Join-Path $PSScriptRoot 'andon-codex-hook.ps1'
$script:CodexHookLoaded = $false
if (Test-Path -LiteralPath $script:CodexHookScript -PathType Leaf) {
    try {
        . $script:CodexHookScript
        $script:CodexHookLoaded = $true
    }
    catch { $script:CodexHookLoaded = $false }
}

function Find-CodexCommand {
    <# The codex on PATH. Installed with npm, it is codex.cmd (the codex without an extension in the same place cannot be started on Windows). $null if there is none #>
    $c = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue |
        Where-Object { @('.exe', '.cmd', '.bat') -contains [IO.Path]::GetExtension($_.Source).ToLowerInvariant() } |
        Select-Object -First 1
    if ($c) { return $c.Source }
    return $null
}

function Get-WebSocketHandshake {
    <# The HTTP request that starts a WebSocket (Upgrade). $Key is the base64 of 16 random bytes #>
    param([string]$Key)
    return "GET / HTTP/1.1`r`nHost: localhost`r`nUpgrade: websocket`r`nConnection: Upgrade`r`n" +
    "Sec-WebSocket-Key: $Key`r`nSec-WebSocket-Version: 13`r`n`r`n"
}

function Read-WebSocketHandshake {
    <# Reads the headers of the response to the Upgrade from the received bytes ($Count bytes from the start of $Buffer). $null if the headers are not complete.
       If they are, whether it is 101 (Switching Protocols) (Ok), and the length of the headers in bytes (Length). What follows can already be the first frame #>
    param([byte[]]$Buffer, [int]$Count)
    for ($i = 3; $i -lt $Count; $i++) {
        if ($Buffer[$i - 3] -eq 13 -and $Buffer[$i - 2] -eq 10 -and $Buffer[$i - 1] -eq 13 -and $Buffer[$i] -eq 10) {
            $head = [Text.Encoding]::ASCII.GetString($Buffer, 0, $i + 1)
            $first = ($head -split "`r`n")[0]
            return [pscustomobject]@{ Ok = ($first -match '^HTTP/1\.[01] 101(\s|$)'); Length = $i + 1 }
        }
    }
    return $null
}

function New-WebSocketFrame {
    <# A frame to send from the client (with FIN). Frames from a client must be masked with the 4 bytes of $Mask #>
    param([byte[]]$Payload, [int]$Opcode = 1, [byte[]]$Mask)
    if ($null -eq $Payload) { $Payload = New-Object byte[] 0 }
    $len = $Payload.Length
    $head = New-Object System.Collections.Generic.List[byte]
    $head.Add([byte](0x80 -bor $Opcode))
    if ($len -lt 126) { $head.Add([byte](0x80 -bor $len)) }
    elseif ($len -lt 65536) {
        $head.Add([byte]0xFE)
        $head.Add([byte](($len -shr 8) -band 0xFF))
        $head.Add([byte]($len -band 0xFF))
    }
    else {
        $head.Add([byte]0xFF)
        for ($i = 7; $i -ge 0; $i--) { $head.Add([byte](([long]$len -shr (8 * $i)) -band 0xFF)) }
    }
    $head.AddRange($Mask)
    $frame = New-Object byte[] ($head.Count + $len)
    $head.CopyTo($frame, 0)
    $o = $head.Count
    for ($i = 0; $i -lt $len; $i++) { $frame[$o + $i] = [byte]($Payload[$i] -bxor $Mask[$i % 4]) }
    return , $frame
}

function Read-WebSocketFrame {
    <# Reads one frame from the received bytes ($Count bytes from $Offset of $Buffer). $null if it is not complete.
       If it is, Fin, Opcode, Payload (unmasked if there is a mask), and the number of bytes used (Length) #>
    param([byte[]]$Buffer, [int]$Offset = 0, [int]$Count, [int]$MaxLength = 16MB)
    if ($Count -lt 2) { return $null }
    $b0 = $Buffer[$Offset]
    $b1 = $Buffer[$Offset + 1]
    $len = [long]($b1 -band 0x7F)
    $pos = 2
    if ($len -eq 126) {
        if ($Count -lt 4) { return $null }
        $len = ([long]$Buffer[$Offset + 2] -shl 8) -bor $Buffer[$Offset + 3]
        $pos = 4
    }
    elseif ($len -eq 127) {
        if ($Count -lt 10) { return $null }
        $len = [long]0
        for ($i = 0; $i -lt 8; $i++) { $len = ($len -shl 8) -bor $Buffer[$Offset + 2 + $i] }
        $pos = 10
    }
    if ($len -lt 0 -or $len -gt $MaxLength) { throw (Get-AndonText 'error.frameTooLarge' $len) }
    $mask = $null
    if (($b1 -band 0x80) -ne 0) {
        if ($Count -lt $pos + 4) { return $null }
        $mask = New-Object byte[] 4
        [Array]::Copy($Buffer, $Offset + $pos, $mask, 0, 4)
        $pos += 4
    }
    if ($Count -lt $pos + $len) { return $null }
    $payload = New-Object byte[] $len
    [Array]::Copy($Buffer, $Offset + $pos, $payload, 0, $len)
    if ($mask) { for ($i = 0; $i -lt $len; $i++) { $payload[$i] = [byte]($payload[$i] -bxor $mask[$i % 4]) } }
    return [pscustomobject]@{ Fin = (($b0 -band 0x80) -ne 0); Opcode = [int]($b0 -band 0x0F); Payload = $payload; Length = [int]($pos + $len) }
}

function New-CodexClient {
    <# The state of the exchange with the daemon. Phase is Handshake (waiting for the response to the Upgrade) -> Initializing (waiting for the response to initialize) -> Ready,
       and Closed when the connection is lost. Ready is whether initialize ever succeeded (it decides whether to keep the sessions and connect again after a loss).
       Outbox has the frames to send (Send-CodexOutbox writes them) #>
    param([string]$Version)
    $rng = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
    $key = New-Object byte[] 16
    $rng.GetBytes($key)
    return [pscustomobject]@{
        Key = [Convert]::ToBase64String($key); Version = $Version; Phase = 'Handshake'; Ready = $false
        Rx = New-Object byte[] 65536; RxCount = 0; Fragment = New-Object System.IO.MemoryStream
        NextId = 1; Pending = @{}; Seen = @{}
        Outbox = New-Object System.Collections.ArrayList; Rng = $rng
    }
}

function Send-CodexFrame {
    param($Client, [byte[]]$Payload, [int]$Opcode = 1)
    $mask = New-Object byte[] 4
    $Client.Rng.GetBytes($mask)
    [void]$Client.Outbox.Add((New-WebSocketFrame -Payload $Payload -Opcode $Opcode -Mask $mask))
}

function Send-CodexRequest {
    <# Sends a request (adds it to Outbox). Kept in Pending until the answer arrives (after 10 seconds without one, the connection is closed. Test-CodexStalled).
       $ThreadId is the thread to ask about, and $EntryKey the session to which the answer applies (for the thread of a subagent, the parent session) #>
    param($Client, [string]$Method, [hashtable]$Params, [datetime]$Now, [string]$ThreadId = '', [string]$EntryKey = '')
    $id = $Client.NextId
    $Client.NextId++
    $json = ConvertTo-Json -InputObject @{ id = $id; method = $Method; params = $Params } -Compress -Depth 6
    $Client.Pending[[string]$id] = [pscustomobject]@{ Method = $Method; ThreadId = $ThreadId; EntryKey = $EntryKey; SentAt = $Now }
    Send-CodexFrame -Client $Client -Payload ([Text.Encoding]::UTF8.GetBytes($json))
}

function Test-CodexStalled {
    <# Whether a request that was sent more than $TimeoutSec ago has no answer yet (when the daemon is replaced, the connection stops without a notice that it was closed) #>
    param($Client, [datetime]$Now, [int]$TimeoutSec = 10)
    foreach ($p in $Client.Pending.Values) {
        if (($Now - $p.SentAt).TotalSeconds -gt $TimeoutSec) { return $true }
    }
    return $false
}

function Add-CodexBytes {
    <# Adds bytes read from the proxy, and returns the complete text messages. Sends initialize when the response to the Upgrade is complete.
       Answers a ping with a pong. Sets Phase to Closed after a close, or if the response to the Upgrade is not 101 #>
    param($Client, [byte[]]$Bytes, [int]$Count, [datetime]$Now)
    if ($Client.Phase -eq 'Handshake' -and $Client.RxCount -gt 65536) { throw (Get-AndonText 'error.upgradeTooLong') }
    if ($Client.RxCount + $Count -gt $Client.Rx.Length) {
        $grown = New-Object byte[] ([Math]::Max($Client.Rx.Length * 2, $Client.RxCount + $Count))
        [Array]::Copy($Client.Rx, $grown, $Client.RxCount)
        $Client.Rx = $grown
    }
    [Array]::Copy($Bytes, 0, $Client.Rx, $Client.RxCount, $Count)
    $Client.RxCount += $Count
    $messages = New-Object System.Collections.ArrayList
    $pos = 0
    if ($Client.Phase -eq 'Handshake') {
        $h = Read-WebSocketHandshake -Buffer $Client.Rx -Count $Client.RxCount
        if (-not $h) { return , $messages.ToArray() }
        if (-not $h.Ok) { $Client.Phase = 'Closed'; return , $messages.ToArray() }
        $pos = $h.Length
        $Client.Phase = 'Initializing'
        Send-CodexRequest -Client $Client -Method 'initialize' -Now $Now -Params @{
            clientInfo = @{ name = 'andon'; title = 'andon'; version = $Client.Version }
        }
    }
    while ($Client.Phase -ne 'Closed') {
        $f = Read-WebSocketFrame -Buffer $Client.Rx -Offset $pos -Count ($Client.RxCount - $pos)
        if (-not $f) { break }
        $pos += $f.Length
        if ($f.Opcode -eq 8) { $Client.Phase = 'Closed' }
        elseif ($f.Opcode -eq 9) { Send-CodexFrame -Client $Client -Payload $f.Payload -Opcode 10 }
        elseif ($f.Opcode -le 2) {
            # 0 is a continuation frame. Join the frames up to the one with FIN into one message
            if ($Client.Fragment.Length + $f.Payload.Length -gt 16MB) { throw (Get-AndonText 'error.messageTooLarge') }
            $Client.Fragment.Write($f.Payload, 0, $f.Payload.Length)
            if ($f.Fin) {
                [void]$messages.Add([Text.Encoding]::UTF8.GetString($Client.Fragment.ToArray()))
                $Client.Fragment.SetLength(0)
            }
        }
    }
    $rest = $Client.RxCount - $pos
    if ($pos -gt 0 -and $rest -gt 0) { [Array]::Copy($Client.Rx, $pos, $Client.Rx, 0, $rest) }
    $Client.RxCount = $rest
    return , $messages.ToArray()
}


function Get-CodexParentStatus {
    <# The state of the parent of a session. While the wait of a subagent is shown over it, the state below #>
    param($Entry)
    if ($Entry.AskWait -and $Entry.AskWait.Under) { return $Entry.AskWait.Under.Status }
    return $Entry.Status
}

function Test-CodexAsksOpen {
    <# Whether there is a permission request of a subagent to keep asking the daemon about. If it turned out not to wait and its thread has stopped too, there is no need to ask again
       (so that the connection does not stay open after the parent has finished) #>
    param($Entry)
    foreach ($id in $Entry.Asks.Keys) {
        if ((Test-AndonCodexThreadId $id) -and ($Entry.Asks[$id].Answer -ne 'clear' -or $Entry.Asks[$id].Live)) { return $true }
    }
    return $false
}

function Get-CodexDaemonEntries {
    # Add only to sessions of the shared daemon that the hooks showed as running or waiting, and those with a subagent's permission request whose answer is being followed. Finishing is left to the hooks.
    # Do not ask about a session that stopped with an error until the next hook.
    foreach ($entry in $script:State.Values) {
        if ($entry.Kind -ne 'codex' -or $entry.HostKind -ne 'daemon') { continue }
        if ((Get-CodexParentStatus $entry) -in @('busy','waiting') -or (Test-CodexAsksOpen $entry)) { $entry }
    }
}

function Request-CodexRefresh {
    param($Client, [datetime]$Now, [switch]$NewOnly)
    if ($Client.Phase -ne 'Ready') { return }
    foreach ($entry in Get-CodexDaemonEntries) {
        $threads = [ordered]@{}   # Thread ID to ask about -> the time of the last event of that thread
        if ((Get-CodexParentStatus $entry) -in @('busy','waiting')) { $threads[$entry.Key.Substring($script:CodexKeyPrefix.Length)] = $entry.CodexAt }
        # For the thread of a subagent, ask with the ID of that thread. The mark "waiting for permission" is on the thread that asked (D-261)
        foreach ($id in $entry.Asks.Keys) {
            if ((Test-AndonCodexThreadId $id) -and -not $threads.Contains($id)) { $threads[$id] = $entry.Asks[$id].At }
        }
        foreach ($tid in $threads.Keys) {
            if ($NewOnly -and $Client.Seen[$tid] -eq $threads[$tid]) { continue }
            if ($Client.Pending.Values.ThreadId -contains $tid) { continue }
            $Client.Seen[$tid] = $threads[$tid]
            Send-CodexRequest $Client 'thread/read' @{ threadId = $tid; includeTurns = $false } $Now $tid $entry.Key
        }
    }
}

function New-CodexAsk {
    <# One permission request of a subagent. At is when it asked (from the record of the hook), and Until is when to show it as the hook says if the daemon has not answered.
       Answer is the answer of the daemon (waiting: it waits for the user, clear: it does not, empty: unknown). Live is whether the thread is running.
       Shown is whether it is shown as waiting, and Told is whether this request was announced #>
    return @{ At = [long]0; Until = [datetime]::MinValue; Answer = ''; Live = $true; Shown = $false; Told = $false }
}

function Update-CodexAsks {
    <# Takes in the permission requests of subagents from the record of the hook ($Session.Asks). Requests are told apart by their own times (At of the record belongs to the parent).
       With $Hold, waits up to $script:CodexHoldSec seconds for the answer of the daemon. If the daemon already answered that it is waiting, it counts as the same request #>
    param($Entry, $Session, [datetime]$Now, [bool]$Hold)
    foreach ($id in @($Entry.Asks.Keys)) { if (-not $Session.Asks.Contains($id)) { $Entry.Asks.Remove($id) } }
    foreach ($id in $Session.Asks.Keys) {
        if (-not $Entry.Asks[$id]) { $Entry.Asks[$id] = New-CodexAsk }
        $ask = $Entry.Asks[$id]
        if ($ask.At -eq $Session.Asks[$id]) { continue }
        # More requests in a row do not make the wait longer
        $held = $ask.At -and -not $ask.Answer -and -not $ask.Told
        $ask.At = $Session.Asks[$id]
        $ask.Live = $true
        if ($ask.Answer -eq 'waiting') { continue }
        if (-not $held) { $ask.Until = if ($Hold -and (Test-AndonCodexThreadId $id)) { $Now.AddSeconds($script:CodexHoldSec) } else { $Now } }
        $ask.Answer = ''
        $ask.Told = $false
    }
}

function Hide-CodexAskWait {
    <# Removes the wait of a subagent that is shown over the parent, and restores the state of the parent. Called before reading or writing the state of the parent (afterwards, Show-CodexAskWait shows it again) #>
    param($Entry)
    $wait = $Entry.AskWait
    if (-not $wait -or -not $wait.Under) { return }
    # If the window was seen while it was shown, what is below (such as a finish) counts as seen too
    if ($wait.Unread -and -not $Entry.Unread) { $wait.Under.Unread = $false }
    $wait.Unread = $Entry.Unread
    foreach ($name in $wait.Under.Keys) { $Entry.$name = $wait.Under[$name] }
    $wait.Under = $null
}

function Show-CodexAskWait {
    <# If a subagent is waiting, shows that over the state of the parent. If the parent is waiting too (or has an error), shows the one that started later #>
    param($Entry)
    $wait = $Entry.AskWait
    $shown = @($Entry.Asks.Values | Where-Object { $_.Shown })
    if (-not $wait -or $wait.Under -or -not $shown.Count) { return }
    if ((Test-EntryAsking $Entry) -and $Entry.Since -ge $wait.Since) { return }
    $wait.Under = @{}
    foreach ($name in 'Status','WaitingFor','Since','AlertAt','Unread') { $wait.Under[$name] = $Entry.$name }
    $Entry.Status = 'waiting'
    $Entry.WaitingFor = if (@($shown | Where-Object { $_.Answer -eq 'waiting' }).Count) { 'approval' } else { 'permission prompt' }
    $Entry.Since = $wait.Since
    $Entry.AlertAt = $wait.AlertAt
    $Entry.Unread = $wait.Unread
}

function Update-CodexAskWait {
    <# Decides again for each permission request of a subagent whether to show it as waiting, and shows it. $true if there is something new to announce.
       Follows the answer of the daemon if there is one. Otherwise, as the hook says: it is waiting if the parent has not made progress since the request #>
    param($Entry, [datetime]$Now)
    Hide-CodexAskWait $Entry
    $alert = $false
    foreach ($ask in $Entry.Asks.Values) {
        $due = $ask.Answer -eq 'waiting' -or $Now -ge $ask.Until
        if ($ask.Answer -eq 'clear' -or (-not $ask.Answer -and $ask.At -le $Entry.CodexMovedAt)) { $ask.Shown = $false }
        elseif ($due) { $ask.Shown = $true }
        if ($ask.Shown -and $due -and -not $ask.Told) {
            $ask.Told = $true
            $alert = $true
        }
    }
    # The elapsed time and the notification start again for each request. When a wait that was announced is shown again (such as after reconnecting), keep its time and whether it was read
    if ($alert) { $Entry.AskWait = @{ Since = $Now; AlertAt = $Now; Unread = $true; Under = $null } }
    Show-CodexAskWait $Entry
    return $alert
}

function Set-CodexAskAnswer {
    <# Applies the answer ($Message) about the state of a subagent's thread. The return value is the same as that of Invoke-CodexMessage #>
    param($Entry, $Ask, [string]$ThreadId, $Message, [datetime]$Now)
    $thread = $Message.result.thread
    $type = if (-not $Message.error -and $thread.id -ceq $ThreadId) { [string]$thread.status.type } else { '' }
    $flags = $thread.status.activeFlags
    if ($type -ceq 'active' -and $flags -contains 'waitingOnApproval') {
        $Ask.Answer = 'waiting'
        $Ask.Live = $true
    }
    elseif ($type -ceq 'idle' -or $type -ceq 'notLoaded' -or ($type -ceq 'active' -and $null -ne $flags -and -not $flags.Count)) {
        # It can really start waiting later, so keep the record and ask again when the state changes
        $Ask.Answer = 'clear'
        $Ask.Live = $type -ceq 'active'
        $Ask.Told = $false
    }
    elseif ($type -cne 'active') { Reset-CodexAskAnswer $Ask }   # Cannot be read. systemError is also returned for a turn that is still going on, so do not rely on it
    $before = '{0}|{1}|{2}' -f $Entry.Status, $Entry.WaitingFor, $Entry.Since
    $alert = Update-CodexAskWait $Entry $Now
    return [pscustomobject]@{ Changed = $before -cne ('{0}|{1}|{2}' -f $Entry.Status, $Entry.WaitingFor, $Entry.Since); Alert = $alert }
}

function Reset-CodexAskAnswer {
    <# The connection was lost, or the state cannot be read. Go by the hook. Requests that turned out not to wait stay that way #>
    param($Ask)
    if ($Ask.Answer -eq 'clear') { return }
    $Ask.Answer = ''
    $Ask.Until = [datetime]::MinValue
}

function Restore-CodexHookStatus {
    param($Entry)
    # A permission request that could not be confirmed before the connection was lost, or that cannot be read, is shown as the hook says (Resolve-CodexHolds)
    if ($Entry.ApprovalHold -and -not $Entry.ApprovalHold.Answered) { $Entry.ApprovalHold.Until = [datetime]::MinValue }
    if (-not $Entry.HookSnapshot) { return }
    # Do not make a request that was seen in the meantime unseen again because of a lost connection or a failed query.
    if (-not $Entry.Unread) { $Entry.HookSnapshot.Unread = $false }
    # Losing the connection does not mean that the wait has ended. Keep what is needed to match hooks that arrive later.
    if ($Entry.DaemonWait) { $Entry.DaemonWait.Unread = $Entry.Unread }
    foreach ($name in $Entry.HookSnapshot.Keys) { $Entry.$name = $Entry.HookSnapshot[$name] }
    $Entry.HookSnapshot = $null
}

function Restore-CodexWait {
    param($Entry)
    $Entry.Status = 'waiting'
    $Entry.Since = $Entry.DaemonWait.Since
    $Entry.AlertAt = $Entry.DaemonWait.AlertAt
    $Entry.Unread = $Entry.DaemonWait.Unread
}

# How long to wait for the answer of the daemon after the hook of a permission request (in seconds). After that, announce it as the hook says (D-244)
$script:CodexHoldSec = 5

function Test-CodexHoldReady {
    <# Whether the shared daemon is likely to confirm it soon. If not, a permission request is announced without holding it back #>
    param([datetime]$Now)
    return [bool]($script:UseDaemon -and ($script:DaemonConnection -or $Now -ge $script:NextDaemonTry))
}

function Resolve-CodexHolds {
    <# Shows the held permission requests that could not be confirmed (the time is over, the connection was lost, or they cannot be read) as the hook says.
       $true if there is something to announce. Prefers announcing too much to not announcing #>
    param([datetime]$Now)
    $alert = $false
    foreach ($entry in $script:State.Values) {
        if ($entry.Asks.Count -and (Update-CodexAskWait $entry $Now)) { $alert = $true }
        $hold = $entry.ApprovalHold
        if (-not $hold -or $hold.Answered -or $Now -lt $hold.Until) { continue }
        Hide-CodexAskWait $entry
        $entry.ApprovalHold = $null
        $entry.HookSnapshot = $null
        $entry.DaemonWait = $null
        $entry.Status = 'waiting'
        $entry.WaitingFor = 'permission prompt'
        $entry.Since = $Now
        $entry.AlertAt = $Now
        $entry.Unread = $true
        $alert = $true
        Show-CodexAskWait $entry
    }
    return $alert
}

function Invoke-CodexMessage {
    param($Client, [string]$Text, [datetime]$Now)
    $r = [pscustomobject]@{ Changed = $false; Alert = $false }
    $m = ConvertFrom-Json -InputObject $Text -ErrorAction Stop
    # Do not respond to requests from the server. When a change of the state is announced, read the latest state again.
    if ($m.method) {
        if ($null -eq $m.id -and $m.method -eq 'thread/status/changed') {
            $Client.Seen.Remove([string]$m.params.threadId)
            $entry = $script:State[$script:CodexKeyPrefix + [string]$m.params.threadId]
            $flags = $m.params.status.activeFlags
            if ($entry -and $flags -notcontains 'waitingOnApproval' -and $flags -notcontains 'waitingOnUserInput') {
                # The wait has ended (also assumed if the state cannot be read). Apply the busy hook that arrived during the wait and was not applied.
                # Otherwise, if the next wait starts right away, it would count as the same wait and would not be announced
                $entry.WaitMoved = $true
                Hide-CodexAskWait $entry
                if ($entry.Status -eq 'waiting' -and $entry.HookSnapshot.Status -eq 'busy' -and -not $entry.ApprovalHold) {
                    Restore-CodexHookStatus $entry
                    $entry.DaemonWait = $null
                    $r.Changed = $true
                }
                Show-CodexAskWait $entry
            }
        }
        return $r
    }
    $id = [string]$m.id
    $req = $Client.Pending[$id]
    if (-not $req) { return $r }
    $Client.Pending.Remove($id)
    if ($req.Method -eq 'initialize') {
        if ($m.error -or -not $m.result) { $Client.Phase = 'Closed'; return $r }
        Send-CodexFrame $Client ([Text.Encoding]::UTF8.GetBytes('{"method":"initialized"}'))
        $Client.Phase = 'Ready'
        $Client.Ready = $true
        Request-CodexRefresh $Client $Now
        return $r
    }
    $tid = $req.ThreadId
    $entry = $script:State[$req.EntryKey]
    if (-not $entry -or $entry.HostKind -ne 'daemon') { return $r }
    if ($entry.Key -cne $script:CodexKeyPrefix + $tid) {
        $ask = $entry.Asks[$tid]
        if (-not $ask -or $ask.At -ne $Client.Seen[$tid]) { return $r }
        return Set-CodexAskAnswer $entry $ask $tid $m $Now
    }
    if ($entry.CodexAt -ne $Client.Seen[$tid]) { return $r }
    Hide-CodexAskWait $entry
    try { return Set-CodexThreadAnswer $entry $req $m $Now }
    finally { Show-CodexAskWait $entry }
}

function Set-CodexThreadAnswer {
    <# Applies the answer ($M) about the state of the parent thread of a session. $Req is the query that was sent (from Pending). The return value is the same as that of Invoke-CodexMessage #>
    param($Entry, $Req, $M, [datetime]$Now)
    $r = [pscustomobject]@{ Changed = $false; Alert = $false }
    $tid = $req.ThreadId
    $thread = $m.result.thread
    $failed = -not $m.error -and $thread.id -ceq $tid -and $thread.status.type -ceq 'systemError'
    if ($failed -and $entry.ErrorSkipTurn -and $entry.ErrorSkipTurn -ceq $entry.CodexTurn) { $failed = $false }
    if (-not $failed -and ($m.error -or $thread.id -cne $tid -or $thread.status.type -ne 'active')) {
        # If the turn has ended, it is not waiting for the user
        if ($entry.ApprovalHold -and -not $m.error -and $thread.id -ceq $tid -and $thread.status.type -ceq 'idle') { $entry.ApprovalHold.Answered = $true }
        $r.Changed = $null -ne $entry.HookSnapshot
        Restore-CodexHookStatus $entry
        return $r
    }
    $flags = $thread.status.activeFlags
    $reason = ''
    if ($failed) { $reason = 'error' }
    elseif ($flags -contains 'waitingOnApproval') { $reason = 'approval' }
    elseif ($flags -contains 'waitingOnUserInput') { $reason = 'input needed' }
    elseif ($null -eq $flags -or $flags.Count) { return $r }
    # Record that the wait has ended even if the restored state is already busy.
    if ($entry.DaemonWait -and $entry.DaemonWait.Reason -ne $reason) {
        if ($entry.DaemonWait.Reason -eq 'approval') {
            # At of the hook is the start time of its process (UTC). Compare with the time when the query started, not when the answer arrived,
            # so that a new request that came up while waiting for the answer is not dropped.
            $entry.ResolvedApprovalAt = $req.SentAt.ToUniversalTime().Ticks
        }
        $entry.DaemonWait = $null
    }
    if ($failed) {
        # When a turn ends with an error, such as a usage limit, Codex does not run the Stop hook. The turn has ended, so unlike a wait,
        # do not go back to the state of the hook (running) when the connection is lost. Keep the error until the next hook (D-242)
        $entry.HookSnapshot = $null
        $entry.ApprovalHold = $null
        $entry.ErrorAskedAt = $req.SentAt.ToUniversalTime().Ticks
        $entry.Status = 'error'
        $entry.WaitingFor = ''
        $entry.Since = $Now
        $entry.AlertAt = $Now
        $entry.Unread = $true
        $r.Changed = $true
        $r.Alert = $true
        return $r
    }
    # The held permission request has an answer. Codex also runs the hook for permissions that go to an automatic review, so if it is not waiting, do not announce it (D-244)
    if ($entry.ApprovalHold) {
        if ($reason -eq 'approval') {
            # Announced below as a new wait. When the connection is lost, go back to the permission request of the hook
            $entry.ApprovalHold = $null
            $entry.HookSnapshot = @{ Status = 'waiting'; WaitingFor = 'permission prompt'; Since = $Now; AlertAt = $Now; Unread = $true }
            $entry.Status = 'busy'
            $entry.WaitingFor = ''
        }
        else {
            # It can really start waiting later (for example, it is waiting for other hooks to finish), so keep the held record
            $entry.ApprovalHold.Answered = $true
            if (-not $reason) {
                $r.Changed = $entry.Status -ne 'busy'
                [void](Set-EntryStatus -Entry $entry -Status 'busy' -Now $Now)
                $entry.WaitingFor = ''
                $entry.HookSnapshot = $null
                return $r
            }
        }
    }
    $status = if ($reason) { 'waiting' } else { 'busy' }
    if ($entry.Status -eq $status -and $entry.WaitingFor -eq $reason) { return $r }
    if (-not $entry.HookSnapshot) {
        $entry.HookSnapshot = @{}
        foreach ($name in 'Status','WaitingFor','Since','AlertAt','Unread') { $entry.HookSnapshot[$name] = $entry.$name }
    }
    if ($entry.DaemonWait) {
        Restore-CodexWait $entry
        $entry.WaitingFor = $reason
        $r.Changed = $true
        return $r
    }
    $r.Alert = Set-EntryStatus $entry $status $Now
    if ($reason -and $entry.WaitingFor -ne $reason -and -not ($reason -eq 'approval' -and $entry.WaitingFor -eq 'permission prompt')) {
        $entry.Since = $Now
        $entry.AlertAt = $Now
        $entry.Unread = $true
        $r.Alert = $true
    }
    # Remember the wait that the daemon announced, and if it is the same wait after reconnecting, restore whether it was read and its elapsed time
    if ($reason -and $r.Alert) {
        $entry.DaemonWait = @{ Reason = $reason; Since = $entry.Since; AlertAt = $entry.AlertAt; Unread = $entry.Unread }
        $entry.WaitAskedAt = $req.SentAt.ToUniversalTime().Ticks
        $entry.WaitMoved = $false
    }
    $entry.WaitingFor = $reason
    $r.Changed = $true
    return $r
}

function Start-RedirectedProcess {
    <# Starts a process without a window, with its standard input and output connected.
       .NET Framework writes the BOM of Console.InputEncoding at the start of the child's standard input. With a BOM, the other side cannot read the first line.
       Only if the encoding has a BOM, this switches to UTF-8 without a BOM while starting #>
    param([string]$Exe, [string]$Arguments)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = $Arguments
    $psi.WorkingDirectory = $env:USERPROFILE
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $saved = $null
    try {
        if ([Console]::InputEncoding.GetPreamble().Length -gt 0) {
            $saved = [Console]::InputEncoding
            [Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)
        }
    }
    catch { $saved = $null }
    try { return [Diagnostics.Process]::Start($psi) }
    finally { if ($saved) { try { [Console]::InputEncoding = $saved } catch { } } }
}

function Start-CodexConnection {
    <# Starts codex app-server proxy and sends the Upgrade request. Throws if it cannot be started #>
    param([string]$CodexExe, [string]$Version, [datetime]$Now)
    $proc = Start-RedirectedProcess -Exe $CodexExe -Arguments 'app-server proxy'
    $startTime = $null
    try { $startTime = $proc.StartTime } catch { }
    [void]$proc.StandardError.ReadToEndAsync()   # If it is not read, writing in the proxy can get stuck
    $conn = [pscustomobject]@{
        Process = $proc; StartTime = $startTime; Input = $proc.StandardInput.BaseStream; Output = $proc.StandardOutput.BaseStream
        Buffer = New-Object byte[] 65536; ReadTask = $null; Writer = $null; Client = (New-CodexClient -Version $Version)
        StartedAt = $Now; NextHeartbeat = $null   # Receive-CodexConnection decides it
    }
    try {
        # The FileStream for standard input in .NET Framework keeps what is written until Flush. Flush would freeze the window while the proxy is not reading,
        # so write to the same pipe with a FileStream that keeps nothing (a buffer of 1 byte), so that WriteAsync alone delivers it (Send-CodexOutbox)
        $conn.Input = New-Object IO.FileStream($proc.StandardInput.BaseStream.SafeFileHandle, [IO.FileAccess]::Write, 1, $false)
        $conn.ReadTask = $conn.Output.ReadAsync($conn.Buffer, 0, $conn.Buffer.Length)
        $hs = [Text.Encoding]::ASCII.GetBytes((Get-WebSocketHandshake -Key $conn.Client.Key))
        $conn.Input.Write($hs, 0, $hs.Length)
        $conn.Input.Flush()
    }
    catch {
        Stop-CodexConnection -Connection $conn
        throw
    }
    return $conn
}

function Send-CodexOutbox {
    param($Connection)
    $out = $Connection.Client.Outbox
    if ($Connection.Writer) {
        if (-not $Connection.Writer.IsCompleted) { return }
        if ($Connection.Writer.IsFaulted -or $Connection.Writer.IsCanceled) { throw (Get-AndonText 'error.proxySend') }
    }
    if ($out.Count -eq 0) { return }
    $buffer = New-Object IO.MemoryStream
    try {
        foreach ($f in $out) { $buffer.Write($f, 0, $f.Length) }
        $Connection.Writer = $Connection.Input.WriteAsync($buffer.ToArray(), 0, [int]$buffer.Length)
        $out.Clear()
    }
    finally { $buffer.Dispose() }
}

function Receive-CodexConnection {
    <# Handles the bytes that were read, and sends the waiting frames. Does not wait (called from the timer). Changed if the list changed, and Alert if a session started
       waiting, stopped with an error, or finished. Closed if the connection is lost (the proxy ended, a close arrived, no response for $TimeoutSec seconds, or it cannot send).
       Asks again every $HeartbeatSec (so that a missed notice is corrected here, and a lost connection is noticed when there is no response) #>
    param($Connection, [datetime]$Now, [int]$TimeoutSec = 10, [int]$HeartbeatSec = 30)
    $r = [pscustomobject]@{ Changed = $false; Alert = $false; Closed = $false }
    $c = $Connection
    $client = $c.Client
    try {
        $chunks = 0
        while ($c.ReadTask -and $c.ReadTask.IsCompleted -and $client.Phase -ne 'Closed' -and $chunks -lt 8) {
            $chunks++
            $n = 0
            try { $n = $c.ReadTask.Result } catch { $n = 0 }
            if ($n -le 0) { $client.Phase = 'Closed'; break }   # The proxy ended (there is no daemon, it was replaced, and so on)
            $messages = Add-CodexBytes -Client $client -Bytes $c.Buffer -Count $n -Now $Now
            $c.ReadTask = $c.Output.ReadAsync($c.Buffer, 0, $c.Buffer.Length)
            foreach ($m in $messages) {
                $x = Invoke-CodexMessage -Client $client -Text $m -Now $Now
                if ($x.Changed) { $r.Changed = $true }
                if ($x.Alert) { $r.Alert = $true }
            }
        }
        if ($null -eq $c.NextHeartbeat) { $c.NextHeartbeat = $Now.AddSeconds($HeartbeatSec) }
        if ($client.Phase -eq 'Ready' -and $Now -ge $c.NextHeartbeat) {
            $c.NextHeartbeat = $Now.AddSeconds($HeartbeatSec)
            Request-CodexRefresh -Client $client -Now $Now
        }
        else { Request-CodexRefresh $client $Now -NewOnly }
        # No answer to the Upgrade or initialize, or to a request that was sent
        if ($client.Phase -ne 'Ready' -and ($Now - $c.StartedAt).TotalSeconds -gt $TimeoutSec) { $client.Phase = 'Closed' }
        if (Test-CodexStalled -Client $client -Now $Now -TimeoutSec $TimeoutSec) { $client.Phase = 'Closed' }
        if ($client.Phase -ne 'Closed') { Send-CodexOutbox -Connection $c }
    }
    catch { $client.Phase = 'Closed' }
    $r.Closed = ($client.Phase -eq 'Closed')
    return $r
}

function Stop-CodexConnection {
    <# Stops the proxy. Started through codex.cmd, there is a chain of cmd, node and codex.exe, so stop it with its descendants #>
    param($Connection)
    if (-not $Connection) { return }
    $p = $Connection.Process
    try { if (-not $p.HasExited) { Stop-ProcessTree -Id $p.Id -StartTime $Connection.StartTime } } catch { }
    try { $p.Dispose() } catch { }
    try { $Connection.Client.Rng.Dispose() } catch { }
    try { $Connection.Client.Fragment.Dispose() } catch { }
}


function Disconnect-CodexDaemon {
    Stop-CodexConnection $script:DaemonConnection
    $script:DaemonConnection = $null
    foreach ($entry in @(Get-CodexDaemonEntries)) {
        Hide-CodexAskWait $entry
        Restore-CodexHookStatus $entry
        $entry.WaitMoved = $true   # If it ends while the connection is lost, there is no way to know
        # A confirmed wait goes back to "Permission requested" if it is also a wait for the hook. Resolve-CodexHolds announces those without an answer
        foreach ($ask in $entry.Asks.Values) {
            Reset-CodexAskAnswer $ask
            if ($ask.At -le $entry.CodexMovedAt) { $ask.Shown = $false }
        }
        Show-CodexAskWait $entry
    }
}

function Update-CodexDaemon {
    param([datetime]$Now)
    if (-not $script:UseDaemon -or -not @(Get-CodexDaemonEntries).Count) {
        if ($script:DaemonConnection) { Disconnect-CodexDaemon }
        return
    }
    if (-not $script:DaemonConnection) {
        if ($Now -lt $script:NextDaemonTry) { return }
        # Check that the process seen by the hook exists, so that andon does not connect to another daemon first.
        $observed = $false
        foreach ($e in Get-CodexDaemonEntries) {
            if ($e.HostPid -gt 0 -and $e.HostStart -gt 0 -and (Test-CodexHostAlive $e.HostPid $e.HostStart)) {
                $observed = $true
                break
            }
        }
        if (-not $observed) { return }
        $exe = Find-CodexCommand
        if (-not $exe) { $script:NextDaemonTry = $Now.AddSeconds(30); return }
        $script:DaemonConnection = Start-CodexConnection $exe $script:AndonVersion $Now
    }
    $result = Receive-CodexConnection $script:DaemonConnection $Now
    if ($result.Closed) {
        Disconnect-CodexDaemon
        $script:NextDaemonTry = $Now.AddSeconds(30)
        $result.Changed = $true
        $result.Alert = $false
    }
    return $result
}

function Test-CodexKey {
    param([string]$Key)
    return $Key.StartsWith($script:CodexKeyPrefix, [StringComparison]::Ordinal)
}

function ConvertTo-CodexSession {
    <# Turns a record written by the hook into the form for Update-CodexState. $null if it cannot be read or has an unknown state #>
    param($State)
    $id = [string](Get-JsonValue $State 'SessionId')
    $status = [string](Get-JsonValue $State 'Status')
    if (-not $id -or @('busy', 'waiting', 'idle') -notcontains $status) { return $null }
    $at = [long](Get-JsonValue $State 'At')
    $waitingFor = [string](Get-JsonValue $State 'WaitingFor')
    # Permission requests of subagents (thread ID -> when it asked). One whose ID has another form becomes a request that the daemon cannot be asked about (-)
    $asks = @{}
    $lastAt = $at
    $list = Get-JsonValue $State 'AgentAsks'
    if ($list) {
        foreach ($p in $list.PSObject.Properties) {
            $name = if (Test-AndonCodexThreadId $p.Name) { $p.Name } else { '-' }
            if ([long]$p.Value -gt [long]$asks[$name]) { $asks[$name] = [long]$p.Value }
            if ([long]$p.Value -gt $lastAt) { $lastAt = [long]$p.Value }
        }
    }
    # Records of the hook up to 0.4.2 wrote a permission request of a subagent as the state of the parent, with a mark (Agent)
    if ($status -eq 'waiting' -and [bool](Get-JsonValue $State 'Agent')) {
        $asks['-'] = $at
        $at--
        $status = 'busy'
        $waitingFor = ''
    }
    return [pscustomobject]@{
        Key = $script:CodexKeyPrefix + $id; Status = $status; WaitingFor = $waitingFor
        Done = [bool](Get-JsonValue $State 'Done'); Interrupted = [bool](Get-JsonValue $State 'Interrupted')
        Cwd = [string](Get-JsonValue $State 'Cwd'); At = $at; LastAt = $lastAt; Asks = $asks
        Turn = [string](Get-JsonValue $State 'Turn')
        HostPid = [int](Get-JsonValue $State 'HostPid'); HostStart = [long](Get-JsonValue $State 'HostStart')
        HostKind = [string](Get-JsonValue $State 'HostKind')
    }
}

function Get-CodexDiagnostics {
    # Does not change records or settings, and does not show conversations, commands or paths.
    param([string]$Path, [string]$Dir, [int]$Count)
    $total = $script:AndonCodexHookEvents.Count
    try {
        $missing = @(Get-MissingCodexHooks (Read-AndonCodexHooksFile $Path))
        $lines = @(Get-AndonText 'codex.checkHooks' ($total - $missing.Count), $total)
        if ($missing.Count) { $lines += Get-AndonText 'codex.checkMissing' ($missing -join (Get-AndonText 'list.separator')) }
    }
    catch { $lines = @(Get-AndonText 'codex.checkUnreadable') }
    $errors = 0
    $last = $null
    if ([IO.Directory]::Exists($Dir)) {
        try {
            $files = [IO.Directory]::GetFiles($Dir, '*.json')
            $lines += Get-AndonText 'codex.checkFolder'
            foreach ($file in $files) {
                try {
                    $record = ConvertFrom-Json -InputObject (Read-AndonCodexText $file) -ErrorAction Stop
                    if ($record.Status -ne 'ended' -and -not (ConvertTo-CodexSession $record)) { $errors++; continue }
                    if ([long]$record.At -le 0) { $errors++; continue }
                    $time = [datetime]::new([long]$record.At, [DateTimeKind]::Utc).ToLocalTime()
                    if ($null -eq $last -or $time -gt $last) { $last = $time }
                }
                catch { $errors++ }
            }
        }
        catch { $lines += Get-AndonText 'codex.checkFolderUnreadable' }
    }
    else { $lines += Get-AndonText 'codex.checkFolderMissing' }
    $when = if ($last) { $last.ToString('yyyy-MM-dd HH:mm:ss') } else { Get-AndonText 'codex.checkNone' }
    $lines += (Get-AndonText 'codex.checkLatest' $when), (Get-AndonText 'codex.checkCount' $Count),
    (Get-AndonText 'codex.checkErrors' $errors), (Get-AndonText 'codex.checkTrust')
    return ($lines -join "`n")
}

function Read-CodexSessions {
    <# Reads the Codex sessions from the folder of the records. Deletes and leaves out records whose last event is more than $StaleHours hours ago and that are not known to be alive in their own terminal,
       and records whose Codex process is gone ($IsAlive returns $false), for sessions that ended without a SessionEnd.
       $IsAlive receives the PID and the start time (UTC ticks) of the Codex process. Records that cannot be read are skipped, not deleted.
       An ended mark (the hook writes ended at SessionEnd, so that an event that arrives late does not bring the session back. D-231) is not listed, and
       is deleted after $EndedMinutes minutes (a hook may run for up to 30 seconds, so none writes later than that).
       Throws if a hook is writing a record (the caller keeps the current list and reads again the next time). A record that is being replaced is invisible for a moment,
       and reading then would make the session disappear and come back, and its finish would not be announced #>
    param([string]$Dir, [datetime]$Now, [scriptblock]$IsAlive, [int]$StaleHours = 24, [int]$EndedMinutes = 5)
    $result = @()
    if (-not [IO.Directory]::Exists($Dir)) { return , $result }
    $limit = $Now.ToUniversalTime().AddHours(-$StaleHours).Ticks
    $endedLimit = $Now.ToUniversalTime().AddMinutes(-$EndedMinutes).Ticks
    $lock = Enter-AndonCodexLock -WaitMs 100
    try {
        if ($lock.Busy) { throw (Get-AndonText 'error.codexHookBusy') }
        foreach ($f in [IO.Directory]::GetFiles($Dir, '*.json')) {
            $s = $null
            $dead = $false
            try {
                $record = ConvertFrom-Json -InputObject (Read-AndonCodexText -Path $f) -ErrorAction Stop
                if ([string](Get-JsonValue $record 'Status') -eq 'ended') { $dead = [long](Get-JsonValue $record 'At') -lt $endedLimit }
                else {
                    $s = ConvertTo-CodexSession $record
                    # The shared process stays after a single session ends, so it does not extend the limit.
                    if ($s) {
                        $dedicated = $s.HostKind -eq 'terminal' -and $s.HostPid -gt 0 -and $s.HostStart -gt 0 -and $IsAlive
                        $dead = $s.LastAt -lt $limit -and -not $dedicated
                    }
                }
            }
            catch { $s = $null; $dead = $false }
            if (-not $s -and -not $dead) { continue }
            if (-not $dead -and $s.HostPid -gt 0 -and $IsAlive) { $dead = -not (& $IsAlive $s.HostPid $s.HostStart) }
            if ($dead) {
                try { [IO.File]::Delete($f) } catch { }
                continue
            }
            $result += $s
        }
        # Delete temporary files of hooks that were stopped halfway (a new one may still be in use)
        $tmpLimit = $Now.ToUniversalTime().AddHours(-1)
        foreach ($f in [IO.Directory]::GetFiles($Dir, '*.tmp')) {
            try { if ([IO.File]::GetLastWriteTimeUtc($f) -lt $tmpLimit) { [IO.File]::Delete($f) } } catch { }
        }
    }
    finally { Exit-AndonCodexLock $lock }
    return , $result
}

function Update-CodexState {
    <# Takes in the list of Codex sessions (in the form of ConvertTo-CodexSession), and returns $true if one has started waiting or has finished.
       Removes Codex sessions that are not in the list. Does not touch Claude sessions.
       A finish (Stop) is always unread, whatever the state was before (andon does not use PostToolUse, so the end of a turn after a permission was given
       looks like a change from waiting to idle). An interruption (Interrupt) counts as read (the user stopped it). A session of the VS Code extension
       is not listed while it is idle (Sdk. D-112). With $HoldApproval, a permission request of the shared daemon is held back without announcing it, until the daemon answers
       (Invoke-CodexMessage) or the time is over (Resolve-CodexHolds). Permission requests of subagents are kept apart from the state of the parent, and
       are only shown over it (Update-CodexAsks. D-261) #>
    param([object[]]$Sessions, [datetime]$Now, [switch]$HoldApproval)
    $alert = $false
    $alive = @{}
    foreach ($s in $Sessions) { if ($s -and $script:State[$s.Key]) { Hide-CodexAskWait $script:State[$s.Key] } }
    foreach ($s in $Sessions) {
        if (-not $s) { continue }
        $alive[$s.Key] = $true
        $entry = $script:State[$s.Key]
        $sameHostApproval = $entry -and $s.At -gt $entry.CodexAt -and $s.Status -eq 'waiting' -and
            $s.WaitingFor -eq 'permission prompt' -and $s.HostKind -eq 'daemon' -and
            $s.HostPid -eq $entry.HostPid -and $s.HostStart -eq $entry.HostStart
        # A hook that started before the wait or the error arrived late (a hook needs about 2 seconds from its start to writing). After an error, the turn
        # has ended, so its permission request is old too
        $askedAt = [long]0
        $lateStatus = @('busy')
        if ($entry -and (Test-EntryError $entry)) { $askedAt = $entry.ErrorAskedAt; $lateStatus = @('busy', 'waiting') }
        elseif ($entry -and ($entry.DaemonWait -or $entry.Status -eq 'waiting')) { $askedAt = $entry.WaitAskedAt }
        # Unless the daemon reports the end of the wait, the wait goes on even if a hook started after it (such as one for a tool that runs in parallel).
        # The time alone cannot tell (it takes about 1 second from asking to reading the answer, and hooks also start in between)
        $waitGoesOn = $entry -and $entry.Status -eq 'waiting' -and $entry.HookSnapshot -and -not $entry.WaitMoved -and $s.Status -eq 'busy'
        $lateHook = $entry -and $lateStatus -contains $s.Status -and $s.At -gt $entry.CodexAt -and ($s.At -le $askedAt -or $waitGoesOn) -and
            $s.HostPid -eq $entry.HostPid -and $s.HostStart -eq $entry.HostStart
        # A permission request after the previous wait ended does not belong to the earlier request whose hook has not arrived yet
        if ($sameHostApproval -and $entry.WaitMoved -and $s.At -gt $entry.WaitAskedAt -and $entry.DaemonWait.Reason -eq 'approval') { $entry.DaemonWait = $null }
        # A request that was resolved is not shown again when it is read again. The session itself stays in alive.
        if ($sameHostApproval -and $s.At -le $entry.ResolvedApprovalAt) { continue }
        $hold = $null
        if ($HoldApproval -and $s.Status -eq 'waiting' -and $s.WaitingFor -eq 'permission prompt' -and $s.HostKind -eq 'daemon') {
            $hold = @{ Until = $Now.AddSeconds($script:CodexHoldSec); Answered = $false }
            # More requests in a row do not make the wait longer
            if ($entry.ApprovalHold -and -not $entry.ApprovalHold.Answered) { $hold.Until = $entry.ApprovalHold.Until }
        }
        # A late hook does not drop a request that is being confirmed
        if ($entry -and $entry.CodexAt -ne $s.At -and -not $lateHook) { $entry.ApprovalHold = $null }
        if (-not $entry) {
            $status = if ($hold) { 'busy' } else { $s.Status }
            $entry = New-StateEntry -Key $s.Key -Status $status -StartedAt $null -Now $Now
            $entry.ApprovalHold = $hold
            $entry.Kind = 'codex'   # Look for the window only if the Codex process is in a terminal (Get-SessionWindowProcessId)
            $script:State[$s.Key] = $entry
            if ($entry.Unread) { $alert = $true }
        }
        elseif ($entry.DaemonWait.Reason -eq 'approval' -and $sameHostApproval) {
            # While connected, update only the state to go back to. While disconnected, switch to the state of the hook without announcing it.
            if ($entry.HookSnapshot) {
                $entry.HookSnapshot = @{
                    Status = $s.Status; WaitingFor = $s.WaitingFor; Since = $entry.Since
                    AlertAt = $entry.AlertAt; Unread = $entry.Unread
                }
            }
            else { Restore-CodexWait $entry }
            $entry.DaemonWait = $null
        }
        elseif ($lateHook) {
            # The wait or error is still going on, so do not clear it (otherwise the next query would announce the same thing again, and it would become unread). For a wait,
            # only the state to go back to after losing the connection becomes running. If the hook of the permission request has arrived too (there is no DaemonWait) and this hook started before the query, that does not change either
            if ((Test-EntryError $entry) -or (-not $entry.DaemonWait -and $s.At -le $entry.WaitAskedAt)) { }
            elseif ($entry.HookSnapshot) {
                if ($entry.HookSnapshot.Status -ne 'busy') { $entry.HookSnapshot.Since = $Now }
                $entry.HookSnapshot.Status = 'busy'
                $entry.HookSnapshot.WaitingFor = ''
                $entry.HookSnapshot.Unread = $false
            }
            else { [void](Set-EntryStatus -Entry $entry -Status 'busy' -Now $Now) }
        }
        elseif ($hold -and $entry.CodexAt -ne $s.At) {
            # If the wait is already shown, keep it until it is confirmed
            if (-not $sameHostApproval -or $entry.Status -ne 'waiting') {
                Restore-CodexHookStatus $entry
                $entry.DaemonWait = $null
                [void](Set-EntryStatus -Entry $entry -Status 'busy' -Now $Now)
                $entry.WaitingFor = ''
            }
            $entry.ApprovalHold = $hold
        }
        elseif ($entry.CodexAt -ne $s.At) {
            Restore-CodexHookStatus $entry
            $entry.DaemonWait = $null
            # The daemon also returns systemError for errors that do not stop the turn (such as refusing to interrupt a turn in progress), and keeps it until the next turn.
            # If the same turn goes on, it had not stopped, so do not use it for that turn (otherwise every call of the model would send a notification)
            if ((Test-EntryError $entry) -and $s.Status -eq 'busy' -and $s.Turn -ceq $entry.CodexTurn) { $entry.ErrorSkipTurn = $s.Turn }
            $changed = $false
            if ($s.Done -or $s.Status -eq 'waiting') {
                # Permission requests can come one after another in the same turn. The elapsed time and the notification start again for each new one.
                if ($s.Status -eq 'waiting' -or $entry.Status -ne $s.Status) { $entry.Status = $s.Status; $entry.Since = $Now }
                $entry.Unread = $true
                $entry.AlertAt = $Now
                $changed = $true
            }
            elseif (Set-EntryStatus -Entry $entry -Status $s.Status -Now $Now) { $changed = $true }
            if ($s.Interrupted) {
                $entry.Unread = $false
                $entry.AlertAt = $null
                $changed = $false
            }
            if ($changed) { $alert = $true }
        }
        # Keep it if the record is from before the wait ended (the hook of the permission request that ended can still arrive)
        if ($s.At -gt $entry.ResolvedApprovalAt) { $entry.ResolvedApprovalAt = [long]0 }
        $entry.CodexAt = $s.At
        $entry.CodexTurn = $s.Turn
        if ($s.Status -ne 'waiting') { $entry.CodexMovedAt = $s.At }
        $entry.Cwd = $s.Cwd
        if (-not $entry.HookSnapshot -and -not $entry.ApprovalHold -and -not ($lateHook -and $entry.Status -eq 'waiting')) { $entry.WaitingFor = $s.WaitingFor }
        $entry.Sdk = ($s.HostKind -eq 'vscode')
        # Even with the same session ID, find the group again if it was resumed in another process.
        if ($entry.HostPid -ne $s.HostPid -or $entry.HostStart -ne $s.HostStart -or $entry.HostKind -ne $s.HostKind) {
            $entry.Group = $null
        }
        $entry.HostPid = $s.HostPid
        $entry.HostStart = $s.HostStart
        $entry.HostKind = $s.HostKind
    }
    foreach ($s in $Sessions) {
        if (-not $s) { continue }
        Update-CodexAsks $script:State[$s.Key] $s $Now ($HoldApproval -and $s.HostKind -eq 'daemon')
        if (Update-CodexAskWait $script:State[$s.Key] $Now) { $alert = $true }
    }
    foreach ($k in @($script:State.Keys)) {
        if ((Test-CodexKey $k) -and -not $alive.ContainsKey($k)) { $script:State.Remove($k) }
    }
    return $alert
}

function Update-CodexNames {
    <# Decides the names of the listed Codex sessions. $Entries has only those that are listed (filtered with Test-SessionVisible).
       If there are two or more in the same folder, a number in the order of their IDs is added ("app #2"). A single one stays empty (and is shown with the name of the folder).
       Sessions that are not listed (such as idle ones of VS Code) do not count (otherwise there would be a number although only one row is visible).
       Some disappear from the list just by being seen, so the names are decided again whenever the list is drawn and a notification is shown #>
    param([object[]]$Entries)
    $rows = @($Entries | Where-Object { $_ -and $_.Kind -eq 'codex' } | Sort-Object { [string]$_.Key })
    $totals = @{}
    $numbers = @{}
    foreach ($row in $rows) { $totals[[string]$row.Cwd]++ }
    foreach ($row in $rows) {
        $row.Name = ''
        $cwd = [string]$row.Cwd
        if ($totals[$cwd] -gt 1) {
            $numbers[$cwd]++
            $row.Name = '{0} #{1}' -f (Get-CwdLeaf $cwd), $numbers[$cwd]
        }
    }
}

function Clear-CodexState {
    <# Removes all Codex sessions (when andon's hooks were removed). $true if there were any #>
    $removed = $false
    foreach ($k in @($script:State.Keys)) {
        if (Test-CodexKey $k) { $script:State.Remove($k); $removed = $true }
    }
    return $removed
}

# ---------------------------------------------------------------------------
# Remote Orca sessions (on paired Orca servers) (D-141, D-143, D-145, D-147).
# andon reads only the servers that the user selected in the tray menu, with Orca's CLI (orca worktree ps --environment <ID> --json).
# The CLI connects from this PC to the server. andon reads only while Orca is running on this PC, and does not start Orca itself.
# The output also contains the text of prompts and replies, but andon uses only the state, the type of agent, the pane, the names of the project and workspace, the path, and when the state changed.
# It drops the rest and stores nothing. It does not trust the text that the CLI returns, and checks the form and length of IDs before using them.
# The key of a session is orca:<server ID>:<pane (paneKey)>. There is no process on this PC, so there is no search for a window
# ---------------------------------------------------------------------------

$script:OrcaKeyPrefix = 'orca:'

function Test-OrcaKey {
    param([string]$Key)
    return $Key.StartsWith($script:OrcaKeyPrefix, [StringComparison]::Ordinal)
}

function Test-OrcaId {
    <# The form of the IDs that Orca's CLI returns (the ID of a server, the paneKey of a pane, the handle of a terminal). They are used as arguments of the CLI and in keys,
       so they must start with a letter or digit and have up to 128 letters, digits, and _ . : - #>
    param([string]$Value)
    return $Value -cmatch '^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}\z'
}

function ConvertTo-OrcaText {
    <# Turns text that Orca's CLI returns (names and paths) into one line for the list: control characters become spaces, spaces at both ends are removed, and it is cut at $Max characters #>
    param($Value, [int]$Max = 200)
    if ($null -eq $Value -or $Value -isnot [string]) { return '' }
    $text = ([regex]::Replace([string]$Value, '[\x00-\x1F\x7F]', ' ')).Trim()
    if ($text.Length -gt $Max) { $text = $text.Substring(0, $Max) }
    return $text
}

function ConvertFrom-OrcaResult {
    <# Returns result from the --json output of Orca's CLI. Throws if it is empty, is not JSON, or is not ok. $What is the name of the command for the message #>
    param([string]$Json, [string]$What = 'orca')
    if ([string]::IsNullOrWhiteSpace($Json)) { throw (Get-AndonText 'error.outputEmpty' $What) }
    $start = $Json.IndexOf('{')
    $end = $Json.LastIndexOf('}')
    if ($start -lt 0 -or $end -lt $start) { throw (Get-AndonText 'error.outputNotJson' $What) }
    $o = ConvertFrom-Json -InputObject $Json.Substring($start, $end - $start + 1) -ErrorAction Stop
    if ((Get-JsonValue $o 'ok') -ne $true) { throw (Get-AndonText 'error.commandFailed' $What) }
    return (Get-JsonValue $o 'result')
}

function ConvertFrom-OrcaEnvironmentList {
    <# Returns the list of paired servers (Id, Name) from the output of orca environment list --json. Leaves out those whose ID has another form.
       Without a name, the ID is the name. Throws if it cannot be read #>
    param([string]$Json)
    $result = ConvertFrom-OrcaResult -Json $Json -What 'orca environment list --json'
    $list = @()
    foreach ($e in @(Get-JsonValue $result 'environments')) {
        if ($null -eq $e) { continue }
        $id = Get-JsonValue $e 'id'
        if ($id -isnot [string] -or -not (Test-OrcaId $id)) { continue }
        $name = ConvertTo-OrcaText (Get-JsonValue $e 'name') -Max 60
        if (-not $name) { $name = $id }
        $list += [pscustomobject]@{ Id = $id; Name = $name }
    }
    return , $list
}

function ConvertTo-OrcaRemoteSessions {
    <# Makes the list of sessions on the server $EnvId from the output of orca worktree ps --environment <ID> --json. Throws if it cannot be read.
       Also throws if the list is cut off (result.truncated), so that the missing sessions are not removed as if they had ended.
       - Uses only rows whose type of agent (agentType) is claude or codex
       - Leaves out rows that were started from another pane (with parentPaneKey)
       - Leaves out rows whose pane (paneKey) has another form
       - The name is "project : workspace". If the same workspace has two or more, a number in the order of the pane IDs is added
       - The state: working is running (busy), waiting is waiting, done is finished (idle with Done), and idle is idle.
         A waiting one that Orca considers blocked (programStatus.state is blocked; checked with a screen that asks for permission) needs permission.
         An interrupted done does not count as finished (the user stopped it).
         An unknown state that has only lowercase letters and - is used as it is (listed, but not announced. Get-Rank is 3)
       - At is when the state changed (stateStartedAt, by the clock of the server). Used only to see whether it changed, not for the elapsed time
       - Active is whether it is running or waiting (it decides how often to read. Get-OrcaRemoteInterval) #>
    param([string]$Json, [string]$EnvId)
    if (-not (Test-OrcaId $EnvId)) { throw (Get-AndonText 'error.orcaId') }
    $result = ConvertFrom-OrcaResult -Json $Json -What 'orca worktree ps --json'
    if ((Get-JsonValue $result 'truncated') -eq $true) { throw (Get-AndonText 'error.listTruncated' 'orca worktree ps --json') }
    $sessions = @()
    $seen = @{}
    foreach ($w in @(Get-JsonValue $result 'worktrees')) {
        if ($null -eq $w) { continue }
        # The name is "project : workspace" (workspaces are often called main and so on, which does not tell them apart. D-151).
        # If there is only one of the two, that one
        $project = ConvertTo-OrcaText (Get-JsonValue $w 'repo') -Max 60
        $name = ConvertTo-OrcaText (Get-JsonValue $w 'displayName') -Max 100
        if ($project -and $name) { $name = '{0} : {1}' -f $project, $name }
        elseif ($project) { $name = $project }
        $path = ConvertTo-OrcaText (Get-JsonValue $w 'path') -Max 260
        $inWorkspace = @()   # The sessions of this workspace. If there are two or more, their names get numbers
        foreach ($a in @(Get-JsonValue $w 'agents')) {
            if ($null -eq $a) { continue }
            $agent = Get-JsonValue $a 'agentType'
            if ($agent -isnot [string] -or @('claude', 'codex') -cnotcontains $agent) { continue }
            if (Get-JsonValue $a 'parentPaneKey') { continue }
            $pane = Get-JsonValue $a 'paneKey'
            if ($pane -isnot [string] -or -not (Test-OrcaId $pane)) { continue }
            $key = $script:OrcaKeyPrefix + $EnvId + ':' + $pane
            if ($seen.ContainsKey($key)) { continue }
            $state = Get-JsonValue $a 'state'
            if ($state -isnot [string]) { continue }
            $status = $null
            $done = $false
            $waitingFor = ''
            switch -CaseSensitive ($state) {
                'working' { $status = 'busy' }
                'waiting' {
                    $status = 'waiting'
                    if ((Get-JsonValue (Get-JsonValue $a 'programStatus') 'state') -ceq 'blocked') { $waitingFor = 'permission prompt' }
                }
                'done' { $status = 'idle'; $done = ((Get-JsonValue $a 'interrupted') -ne $true) }
                'idle' { $status = 'idle' }
                # The names of states that andon uses with its own meaning (busy, shell) are not shown as unknown states
                default { if ($state -cmatch '^[a-z][a-z-]{0,23}\z' -and @('busy', 'shell') -cnotcontains $state) { $status = $state } }
            }
            if (-not $status) { continue }
            $at = [long]0
            $started = Get-JsonValue $a 'stateStartedAt'
            if ($started -is [int] -or $started -is [long] -or $started -is [double] -or $started -is [decimal]) {
                try { $at = [long]$started } catch { $at = [long]0 }
            }
            $seen[$key] = $true
            $inWorkspace += [pscustomobject]@{
                Key = $key; Status = $status; WaitingFor = $waitingFor; Done = $done; Name = $name; Cwd = $path
                Agent = $agent; PaneKey = $pane; At = $at; Active = ($status -eq 'busy' -or $status -eq 'waiting')
            }
        }
        # If the same workspace has two or more, add (1), (2) and so on in the order of the pane IDs (D-152). The pane IDs do not change,
        # so the numbers stay the same unless sessions are added or removed
        if ($inWorkspace.Count -ge 2) {
            $panes = [string[]]@($inWorkspace | ForEach-Object { $_.PaneKey })
            [Array]::Sort($panes, [StringComparer]::Ordinal)
            foreach ($s in $inWorkspace) {
                $number = '({0})' -f ([Array]::IndexOf($panes, [string]$s.PaneKey) + 1)
                if ($s.Name) { $s.Name = '{0} {1}' -f $s.Name, $number } else { $s.Name = $number }
            }
        }
        $sessions += $inWorkspace
    }
    return , $sessions
}

function Update-OrcaRemoteState {
    <# Takes in the list of sessions on the server $EnvId (in the form of ConvertTo-OrcaRemoteSessions), and returns $true if one has started
       waiting or has finished. Removes sessions of that server that are not in the list. Does not touch other sessions.
       A finish (Done) is unread whatever the state was before, if the time when the state changed (At) differs from the last one (with the long
       interval between reads, a session can finish again without being seen running. D-147). If it is finished when it is seen for the first time, nobody knows
       when it finished, so it counts as read (New-StateEntry) #>
    param([object[]]$Sessions, [string]$EnvId, [string]$EnvName, [datetime]$Now)
    $alert = $false
    $alive = @{}
    $prefix = $script:OrcaKeyPrefix + $EnvId + ':'
    foreach ($s in $Sessions) {
        if (-not $s -or -not ([string]$s.Key).StartsWith($prefix, [StringComparison]::Ordinal)) { continue }
        $alive[$s.Key] = $true
        $entry = $script:State[$s.Key]
        if (-not $entry) {
            $entry = New-StateEntry -Key $s.Key -Status $s.Status -StartedAt $null -Now $Now
            $entry.Kind = 'orca'    # There is no process on this PC, so do not look for a window (Get-SessionWindowProcessId)
            $entry.Sdk = $false     # Do not look up the command line
            $script:State[$s.Key] = $entry
            if ($entry.Unread) { $alert = $true }
        }
        elseif ($s.Done -and $entry.CodexAt -ne $s.At) {
            if ($entry.Status -ne $s.Status) { $entry.Status = $s.Status; $entry.Since = $Now }
            $entry.Unread = $true
            $entry.AlertAt = $Now
            $alert = $true
        }
        elseif ($entry.Status -eq 'waiting' -and $s.Status -eq 'waiting' -and $entry.CodexAt -ne $s.At) {
            # Between two reads, the user answered, and the session waits for the same thing again. Do not carry over "seen" from the previous wait to this one
            $entry.Seen = ''
        }
        elseif (Set-EntryStatus -Entry $entry -Status $s.Status -Now $Now) {
            # A change to idle without a finish (such as an interrupted done) is not announced
            if ($s.Status -eq 'idle' -and -not $s.Done) { $entry.Unread = $false; $entry.AlertAt = $null }
            else { $alert = $true }
        }
        $entry.CodexAt = $s.At   # When the state changed (by the clock of the server). In the same field as for Codex sessions
        $entry.Name = $s.Name
        $entry.Cwd = $s.Cwd
        $entry.WaitingFor = $s.WaitingFor
        $entry.Agent = $s.Agent
        $entry.Remote = [pscustomobject]@{ EnvId = $EnvId; EnvName = $EnvName; PaneKey = $s.PaneKey }
    }
    foreach ($k in @($script:State.Keys)) {
        if (([string]$k).StartsWith($prefix, [StringComparison]::Ordinal) -and -not $alive.ContainsKey($k)) { $script:State.Remove($k) }
    }
    return $alert
}

function Clear-OrcaRemoteState {
    <# Removes remote Orca sessions (when a server was unselected, when Orca is not running, or after repeated failures to read).
       With $EnvId, only those of that server. $true if there were any #>
    param([string]$EnvId = '')
    $prefix = $script:OrcaKeyPrefix
    if ($EnvId) { $prefix = $script:OrcaKeyPrefix + $EnvId + ':' }
    $removed = $false
    foreach ($k in @($script:State.Keys)) {
        if (([string]$k).StartsWith($prefix, [StringComparison]::Ordinal)) { $script:State.Remove($k); $removed = $true }
    }
    return $removed
}

function Get-OrcaRemoteInterval {
    <# How many seconds to wait before reading a server again (D-147): $ActiveSec if at least one session is running or waiting, otherwise $IdleSec.
       Finished and idle rows stay in Orca, so they do not count. After a failure ($Failed), $IdleSec #>
    param([object[]]$Sessions, [switch]$Failed, [int]$ActiveSec = 10, [int]$IdleSec = 60)
    if ($Failed) { return $IdleSec }
    foreach ($s in @($Sessions)) { if ($s -and $s.Active) { return $ActiveSec } }
    return $IdleSec
}

function Get-OrcaRemoteStep {
    <# Decides what the reading of paired servers does this time.
       - clear: no server is selected, or Orca is not running. Stop the running CLI and remove the remote sessions
       - wait: the CLI is running and has not returned yet
       - timeout: the CLI has not returned after $TimeoutSec. Stop it, and treat it as a failure
       - collect: the CLI has returned. Take in its output
       - start: it is time for the next read ($Next). Start the CLI
       - none: do nothing #>
    param([datetime]$Now, [int]$Selected, [bool]$OrcaRunning, [bool]$Running, [bool]$Completed, $Started, $Next, [int]$TimeoutSec = 15)
    if ($Selected -le 0 -or -not $OrcaRunning) { return 'clear' }
    if ($Running) {
        if ($Completed) { return 'collect' }
        if ($Started -is [datetime] -and ($Now - $Started).TotalSeconds -gt $TimeoutSec) { return 'timeout' }
        return 'wait'
    }
    if ($Next -isnot [datetime] -or $Now -ge $Next) { return 'start' }
    return 'none'
}

function Get-OrcaRemoteDue {
    <# The server to read next (its ID and when to read it) among the selected ones ($Ids). One without a time (not in $Next) comes
       first (with $null as the time), then the one with the earliest time. $null if none is selected #>
    param([string[]]$Ids, [hashtable]$Next)
    $best = $null
    foreach ($id in @($Ids)) {
        if (-not $id) { continue }
        if (-not $Next -or $Next[$id] -isnot [datetime]) { return [pscustomobject]@{ Id = $id; At = $null } }
        if ($null -eq $best -or $Next[$id] -lt $best.At) { $best = [pscustomobject]@{ Id = $id; At = $Next[$id] } }
    }
    return $best
}

function Select-OrcaTerminalByPane {
    <# Chooses the handle of the terminal of a pane (paneKey, <tabId>:<leafId>) from Orca's list of terminals (ConvertFrom-OrcaTerminalList).
       The handle if there is exactly one. $null if there is none, if there are two or more, or if the handle has another form #>
    param([object[]]$Terminals, [string]$PaneKey)
    if (-not $PaneKey) { return $null }
    $hits = @()
    foreach ($t in $Terminals) {
        if ($null -eq $t) { continue }
        $tab = Get-JsonValue $t 'tabId'
        $leaf = Get-JsonValue $t 'leafId'
        if ($tab -isnot [string] -or $leaf -isnot [string] -or -not $tab -or -not $leaf) { continue }
        if (($tab + ':' + $leaf) -cne $PaneKey) { continue }
        $hits += [string](Get-JsonValue $t 'handle')
    }
    if ($hits.Count -eq 1 -and (Test-OrcaId $hits[0])) { return $hits[0] }
    return $null
}

function Get-EntryFolder {
    <# The text for "Folder" in the list. For a remote Orca session, the name of the server comes first (D-145). Otherwise, the working folder #>
    param($Entry)
    if ($Entry.Remote -and $Entry.Remote.EnvName) { return ('{0}: {1}' -f $Entry.Remote.EnvName, $Entry.Cwd) }
    return [string]$Entry.Cwd
}

function Get-DeviceStateModel {
    <# A copy of the state for external devices (displays outside andon, such as a small screen connected with USB).
       It uses the same sorted list that Update-ListView made for the window (filtered with Test-SessionVisible and sorted by
       Get-Rank and Since), so it always agrees with the list and the tray icon.
       The color of a row is passed as style (decided as in Get-RowStyle: the sort order 0 to 3, and a shell that was seen), and the device has
       the colors themselves. The device counts the elapsed time, so Since is in Unix seconds (this way, the file is written only when a state
       changes). It has only the state, the name, the folder and the time, and no text of prompts
       or replies #>
    param([object[]]$Entries, [datetime]$Now)
    $rows = @(foreach ($e in $Entries) {
        $style = Get-Rank $e
        $rank = $style
        if ($e.Status -eq 'shell' -and -not $e.Unread -and -not $e.ShellIdle) { $style = 'shell' }
        # Ignored sessions, and waits and errors that were seen, are not announced, so their rank is 3, the same as idle (the device uses rank for flashing and sound).
        # The style tells the colors apart (a device shows an unknown style in the color of idle. devices/protocol.md)
        if (Test-EntryIgnored $e) { $style = 'ignored'; $rank = 3 }
        elseif (Test-EntrySeen $e) { $style = 'seen'; $rank = 3 }
        $row = [ordered]@{
            key    = [string]$e.Key
            rank   = $rank
            style  = $style
            # label stays Japanese: device programs written before 0.7.0 decide by it. Newer ones use status and text (devices/protocol.md)
            label  = Get-StatusLabel $e 'ja'
            status = Get-StateCode $e
            agent  = Get-AgentLabel $e
            name   = Get-VerticalName -Name $e.Name -Cwd $e.Cwd
            folder = Get-EntryFolder $e
            since  = if ($e.Since) { [long]([DateTimeOffset]$e.Since).ToUnixTimeSeconds() } else { $null }
            unread = [bool]$e.Unread
        }
        # The text in andon's language. Left out when it is the same as label, because the bridge sends only about 1 KB per second
        if ($script:AndonLanguage -cne 'ja') { $row['text'] = Get-StatusLabel $e }
        $row
    })
    return [ordered]@{
        v       = 1
        lang    = $script:AndonLanguage
        now     = [long]([DateTimeOffset]$Now).ToUnixTimeSeconds()
        alert   = Get-AlertLevel $Entries
        pending = @($Entries | Where-Object { Test-EntryPending $_ }).Count
        rows    = $rows
    }
}

function Limit-DeviceStateRows {
    <# If the JSON of the state (Get-DeviceStateModel) is larger than $MaxBytes, removes rows from the end until it fits. Otherwise the bridge would not send it, and
       the device would keep showing the old state. Waiting and finished ones come first, so the rows that are removed matter least. The overall state (alert) and the count (pending)
       still include the removed rows #>
    param($Model, [int]$MaxBytes = $script:DeviceStateMaxBytes)
    $utf8 = [Text.Encoding]::UTF8
    $size = $utf8.GetByteCount(($Model | ConvertTo-Json -Depth 5 -Compress))
    if ($size -le $MaxBytes) { return }
    $rows = @($Model.rows)
    $count = $rows.Count
    while ($size -gt $MaxBytes -and $count -gt 0) {
        $count--
        $size -= $utf8.GetByteCount(($rows[$count] | ConvertTo-Json -Depth 5 -Compress)) + 1   # 1 is the comma between rows
    }
    $Model.rows = @($rows | Select-Object -First $count)
}

function Get-AndonDeviceStatePath {
    <# The state file for external devices. Placed in the same way as the records of Codex (%LOCALAPPDATA%\andon\codex) #>
    return Join-Path $env:LOCALAPPDATA 'andon\device\state.json'
}

function Export-AndonDeviceState {
    <# Writes the state for external devices as JSON in UTF-8 without a BOM. Does not write if the contents are the same as before (now changes every time, so it is left out of the comparison).
       Writes a temporary file and then replaces the file, so that a reader never sees a part of it.
       If the file cannot be replaced because a reader has it open, it does not count as written, and is written again at the next call.
       andon goes on after a failure. $Path is for the tests, to write somewhere else #>
    param([object[]]$Entries, [datetime]$Now, [string]$Path = (Get-AndonDeviceStatePath))
    try {
        $model = Get-DeviceStateModel -Entries $Entries -Now $Now
        Limit-DeviceStateRows -Model $model
        $json = $model | ConvertTo-Json -Depth 5 -Compress
        $model.Remove('now')
        $compare = $model | ConvertTo-Json -Depth 5 -Compress
        # A name or folder that differs only in case also counts as changed
        if ($compare -ceq $script:DeviceStateLast) { return }
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
        $tmp = $Path + '.tmp'
        # [Text.Encoding]::UTF8 adds a BOM, and some readers cannot read JSON with a BOM
        [IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
        # andon does not change $ErrorActionPreference, so -ErrorAction Stop makes a failure to replace the file reach catch
        Move-Item -LiteralPath $tmp -Destination $Path -Force -ErrorAction Stop
        $script:DeviceStateLast = $compare
    }
    catch { }
}

function Remove-AndonDeviceState {
    <# Deletes the state file for external devices and its temporary file. Called at the start, when the option is turned off, and when andon exits.
       While there is no file, readers stop showing the state.
       If the file cannot be deleted because a reader has it open, $script:DeviceStateLeft becomes true, and this is called again whenever the list is made (Update-ListView).
       What cannot be deleted at exit is deleted at the next start. $Path is for the tests, to write somewhere else #>
    param([string]$Path = (Get-AndonDeviceStatePath))
    $left = $false
    foreach ($file in $Path, ($Path + '.tmp')) {
        try {
            if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force -ErrorAction Stop }
        }
        catch { }
        # Whether it was deleted is decided by whether the file still exists, not by whether there was an exception
        try { if (Test-Path -LiteralPath $file) { $left = $true } } catch { $left = $true }
    }
    $script:DeviceStateLeft = $left
    $script:DeviceStateLast = $null
}

# The bridge to external devices (andon-device-bridge.ps1): a separate process that reads the state file and sends it to a device over USB serial.
# andon runs it while "Show on a USB device" in the tray menu is checked, and starts it again after a pause if it ends
$script:DeviceBridgeStopSec = 5   # From sending the signal until stopping the process

function New-DeviceBridgeStartInfo {
    <# How to start the bridge without a window. The bridge exits on its own when the process of -ParentPid (andon) ends.
       It runs in Windows PowerShell 5.1 even if andon runs in PowerShell 7. The module path of 7 is not passed on to 5.1
       (for the same reason as in Start-Andon of install.ps1). Its working folder is not andon's own folder, which can be deleted or replaced #>
    param([string]$ScriptPath, [int]$ParentPid)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File ' + (ConvertTo-ArgumentString $ScriptPath) + " -ParentPid $ParentPid"
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $env:USERPROFILE
    $psi.EnvironmentVariables.Remove('PSModulePath')
    return $psi
}

function New-DeviceBridgeState {
    <# The state of the bridge. Process is the running process, StopAt is when the signal to stop was sent ($null if it was not),
       NextStart is the earliest time to start it again, and Failures is how many times in a row it ended #>
    return @{ Process = $null; StartedAt = [datetime]::MinValue; StopAt = $null; NextStart = [datetime]::MinValue; Failures = 0 }
}

function Get-DeviceBridgeRetryDelay {
    <# How many seconds to wait before starting the bridge again: longer after each failure in a row (5, 10, 20 seconds and so on, up to 5 minutes).
       Exit code 2 means that another bridge is running (such as one started by hand), so not less than 60 seconds #>
    param([int]$Failures, $ExitCode = $null)
    $delay = [Math]::Min(300, 5 * [Math]::Pow(2, [Math]::Min(10, [Math]::Max(0, $Failures - 1))))
    if ($ExitCode -eq 2) { $delay = [Math]::Max(60, $delay) }
    return [int]$delay
}

function Send-DeviceBridgeStop {
    <# Tells the bridge to exit. $false if there is no bridge that receives the signal (for example, while it is starting) #>
    param([string]$EventName = 'Local\andon-device-bridge-stop')
    $e = $null
    try {
        if (-not [System.Threading.EventWaitHandle]::TryOpenExisting($EventName, [ref]$e)) { return $false }
        return $e.Set()
    }
    catch { return $false }
    finally { if ($e) { $e.Dispose() } }
}

function Update-DeviceBridge {
    <# Makes the bridge match $Wanted (whether to show the state on external devices). Called again and again from the timer. Does not wait.
       - To run: starts it if it is not running. If it ended, starts it again after a pause
       - To stop: sends the signal, and stops the process if it has not exited after $script:DeviceBridgeStopSec
       $Bridge is the result of New-DeviceBridgeState. $Start starts the process and returns it, and $Signal sends the signal (the tests replace them) #>
    param([hashtable]$Bridge, [bool]$Wanted, [datetime]$Now, [scriptblock]$Start, [scriptblock]$Signal = { [void](Send-DeviceBridgeStop) })
    if ($Bridge.Process -and $Bridge.Process.HasExited) {
        $exitCode = $null
        try { $exitCode = $Bridge.Process.ExitCode } catch { }
        try { $Bridge.Process.Dispose() } catch { }
        $Bridge.Process = $null
        if ($null -ne $Bridge.StopAt) {
            # andon stopped it
            $Bridge.StopAt = $null
            $Bridge.Failures = 0
            $Bridge.NextStart = [datetime]::MinValue
        }
        else {
            if (($Now - $Bridge.StartedAt).TotalSeconds -ge 60) { $Bridge.Failures = 0 }   # It had been running for a while
            $Bridge.Failures++
            $Bridge.NextStart = $Now.AddSeconds((Get-DeviceBridgeRetryDelay -Failures $Bridge.Failures -ExitCode $exitCode))
        }
    }
    if ($Bridge.Process) {
        if (-not $Wanted -and $null -eq $Bridge.StopAt) {
            $Bridge.StopAt = $Now
            try { & $Signal } catch { }
        }
        # If the option is turned on again while the bridge is stopping, wait for it to exit first, and then start it again
        elseif ($null -ne $Bridge.StopAt -and ($Now - $Bridge.StopAt).TotalSeconds -ge $script:DeviceBridgeStopSec) {
            try { $Bridge.Process.Kill() } catch { }
        }
        return
    }
    if (-not $Wanted) {
        # After turning the option off and on again, start without waiting
        $Bridge.Failures = 0
        $Bridge.NextStart = [datetime]::MinValue
        return
    }
    if ($Now -lt $Bridge.NextStart) { return }
    try {
        $Bridge.Process = & $Start
        $Bridge.StartedAt = $Now
    }
    catch {
        $Bridge.Process = $null
        $Bridge.Failures++
        $Bridge.NextStart = $Now.AddSeconds((Get-DeviceBridgeRetryDelay -Failures $Bridge.Failures))
    }
}

function Stop-DeviceBridge {
    <# Stops the bridge and waits for it when andon exits. Stops the process if it has not exited within $WaitMs.
       The bridge exits on its own when andon's process ends, but if andon was run in an interactive shell, that shell stays #>
    param([hashtable]$Bridge, [int]$WaitMs = 2000, [scriptblock]$Signal = { [void](Send-DeviceBridgeStop) })
    if (-not $Bridge -or -not $Bridge.Process) { return }
    try {
        if (-not $Bridge.Process.HasExited) {
            try { & $Signal } catch { }
            if (-not $Bridge.Process.WaitForExit($WaitMs)) { $Bridge.Process.Kill() }
        }
    }
    catch { }
    try { $Bridge.Process.Dispose() } catch { }
    $Bridge.Process = $null
}

function ConvertFrom-OrcaRemoteSetting {
    <# Turns the IDs of the selected servers in the settings (separated by ;) into an array. Leaves out IDs of another form and duplicates. Up to 16 #>
    param($Value)
    $ids = @()
    if ($Value -isnot [string]) { return , $ids }
    foreach ($part in $Value.Split(';')) {
        $id = $part.Trim()
        if ((Test-OrcaId $id) -and $ids -cnotcontains $id -and $ids.Count -lt 16) { $ids += $id }
    }
    return , $ids
}

# ---------------------------------------------------------------------------
# Usage limits (such as the 5-hour and weekly ones. "Show usage limits" in the tray menu. D-259, D-260).
# andon starts the official claude and codex for a short time every 5 minutes, asks them over standard input, and takes only the usage and the time of the reset. It sends no prompt.
# andon does not read login information (claude and codex use their own).
# get_usage of claude does not appear in the official documentation, so if it stops working, the list of sessions must not be affected
# ---------------------------------------------------------------------------

$script:LimitIntervalSec = 300     # How often to ask
$script:LimitRetryMaxSec = 1800    # The longest pause after failures in a row
$script:LimitTimeoutSec = 20       # The longest time to wait for an answer
$script:LimitCloseSec = 5          # The longest time to wait for the process to exit on its own after the answer
$script:LimitKeyPrefix = '#limit:' # The key of the row under the mouse (Get-HoverKey). In a form that differs from the keys of sessions
$script:LimitSessionIds = @()      # The session IDs of the claude processes started to ask for the limits (the newest 4). They are left out of the list

function New-LimitState {
    <# The state for each one to ask (claude or codex). Windows has the limits of the last answer, At is when they were read ($null if it is unknown how old they are),
       Stale is whether claude answered with values it had read earlier (Read-LimitAnswer), Failures is the number of failures in a row,
       Next is the earliest time to ask again, and Poll is the process that is being asked #>
    param([string]$Agent, [string]$Label, [string]$Exe)
    return [pscustomobject]@{
        Agent = $Agent; Label = $Label; Exe = $Exe; Windows = @(); At = $null; Stale = $false; Failures = 0; Next = [datetime]::MinValue; Poll = $null
    }
}

function ConvertTo-LimitTime {
    <# Turns the time of a reset into the local time of this PC. It can be epoch seconds (Codex), ISO 8601 text (Claude, in Windows PowerShell 5.1), or
       a date that ConvertFrom-Json of PowerShell 7 made. $null if it cannot be read #>
    param($Value)
    if ($null -eq $Value -or $Value -is [bool]) { return $null }
    try {
        if ($Value -is [datetime]) { return $Value.ToLocalTime() }
        if ($Value -is [string]) {
            $parsed = [DateTimeOffset]::MinValue
            if (-not [DateTimeOffset]::TryParse($Value, [Globalization.CultureInfo]::InvariantCulture,
                    [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$parsed)) { return $null }
            return $parsed.LocalDateTime
        }
        if ($Value -isnot [ValueType] -or [long]$Value -le 0) { return $null }
        return [DateTimeOffset]::FromUnixTimeSeconds([long]$Value).LocalDateTime
    }
    catch { return $null }
}

function New-LimitWindow {
    <# One limit. Label is the short name at the bottom of the window, Title the name when the mouse is on it, and Used the usage (0 to 100). $null if the usage is not a number #>
    param([string]$Label, [string]$Title, $Used, $ResetsAt, [string]$TitleKey = '', $TitleValue = $null)
    if ($null -eq $Used -or $Used -isnot [ValueType] -or $Used -is [bool] -or $Used -is [datetime]) { return $null }
    # TitleKey and TitleValue are kept so that the title can follow a change of language (Update-LimitTitles)
    if ($TitleKey) { $Title = Get-AndonText $TitleKey $TitleValue }
    return [pscustomobject]@{
        Label = $Label; Title = $Title; TitleKey = $TitleKey; TitleValue = $TitleValue; Used = [Math]::Max(0.0, [Math]::Min(100.0, [double]$Used)); ResetsAt = (ConvertTo-LimitTime $ResetsAt)
    }
}

function Update-LimitTitles {
    <# Writes the titles of the limits again, in the current language #>
    param([object[]]$States)
    foreach ($s in $States) {
        foreach ($w in $s.Windows) { if ($w.TitleKey) { $w.Title = Get-AndonText $w.TitleKey $w.TitleValue } }
    }
}

function ConvertFrom-ClaudeLimits {
    <# Turns rate_limits in the answer to get_usage of claude into an array of limits. Uses limits (the list), and keeps limits of an unknown kind under a name.
       When claude answers with values it had read earlier, there is no limits (Read-LimitAnswer). Then it uses five_hour, seven_day and model_scoped #>
    param($RateLimits)
    $windows = @()
    foreach ($l in @(Get-JsonValue $RateLimits 'limits')) {
        if ($null -eq $l) { continue }
        $kind = ConvertTo-OrcaText (Get-JsonValue $l 'kind') 20
        $model = ConvertTo-OrcaText (Get-JsonValue (Get-JsonValue (Get-JsonValue $l 'scope') 'model') 'display_name') 20
        $titleKey = ''
        switch -CaseSensitive ($kind) {
            'session' { $label = '5h'; $titleKey = 'limit.fiveHours' }
            'weekly_all' { $label = '7d'; $titleKey = 'limit.week' }
            default {
                $label = $model
                if (-not $label) { $label = $kind }
                if (-not $label) { $label = '?' }
                if ($kind -ceq 'weekly_scoped') { $titleKey = 'limit.weekOf' }
            }
        }
        $w = New-LimitWindow -Label $label -Title $label -TitleKey $titleKey -TitleValue $label -Used (Get-JsonValue $l 'percent') -ResetsAt (Get-JsonValue $l 'resets_at')
        if ($w) { $windows += $w }
    }
    if ($windows.Count -gt 0) { return , $windows }
    $rows = @(
        [pscustomobject]@{ Label = '5h'; TitleKey = 'limit.fiveHours'; Value = (Get-JsonValue $RateLimits 'five_hour') }
        [pscustomobject]@{ Label = '7d'; TitleKey = 'limit.week'; Value = (Get-JsonValue $RateLimits 'seven_day') }
        foreach ($m in @(Get-JsonValue $RateLimits 'model_scoped')) {
            $model = ConvertTo-OrcaText (Get-JsonValue $m 'display_name') 20
            if ($model) { [pscustomobject]@{ Label = $model; TitleKey = 'limit.weekOf'; Value = $m } }
        }
    )
    foreach ($row in $rows) {
        $w = New-LimitWindow -Label $row.Label -TitleKey $row.TitleKey -TitleValue $row.Label -Used (Get-JsonValue $row.Value 'utilization') -ResetsAt (Get-JsonValue $row.Value 'resets_at')
        if ($w) { $windows += $w }
    }
    return , $windows
}

function ConvertFrom-CodexLimits {
    <# Turns rateLimits in the answer to account/rateLimits/read of codex into an array of limits. The name comes from the length of the limit (in minutes) #>
    param($RateLimits)
    $windows = @()
    foreach ($name in 'primary', 'secondary') {
        $l = Get-JsonValue $RateLimits $name
        if ($null -eq $l) { continue }
        $minutes = 0
        try { $minutes = [int](Get-JsonValue $l 'windowDurationMins') } catch { $minutes = 0 }
        $length = $null
        if ($minutes -eq 10080) { $label = '7d'; $titleKey = 'limit.week' }
        elseif ($minutes -le 0) { $label = '?'; $titleKey = 'limit.unknownLength' }
        elseif ($minutes % 1440 -eq 0) { $length = $minutes / 1440; $label = "${length}d"; $titleKey = 'limit.days' }
        elseif ($minutes % 60 -eq 0) { $length = $minutes / 60; $label = "${length}h"; $titleKey = 'limit.hours' }
        else { $length = $minutes; $label = "${minutes}m"; $titleKey = 'limit.minutes' }
        $w = New-LimitWindow -Label $label -TitleKey $titleKey -TitleValue $length -Used (Get-JsonValue $l 'usedPercent') -ResetsAt (Get-JsonValue $l 'resetsAt')
        if ($w) { $windows += $w }
    }
    return , $windows
}

function Read-LimitAnswer {
    <# Looks at one line of standard output. $null if it is not the answer to what was asked. For an answer, whether it succeeded (Ok), the limits (Windows), and whether the values are old (Stale).
       When the server refuses claude because of too many requests (429), claude does not say so, and answers with values it had read earlier (which can be tens of minutes old).
       Such an answer has no limits (seen in 2.1.354), so without limits, the values count as old.
       Other values (the plan, the ID of the account, and so on) are not used #>
    param([string]$Agent, [string]$Line)
    if ([string]::IsNullOrWhiteSpace($Line)) { return $null }
    try { $o = ConvertFrom-Json -InputObject $Line -ErrorAction Stop } catch { return $null }
    $failed = [pscustomobject]@{ Ok = $false; Windows = @(); Stale = $false }
    $stale = $false
    if ($Agent -eq 'claude') {
        if ((Get-JsonValue $o 'type') -cne 'control_response') { return $null }
        $response = Get-JsonValue $o 'response'
        if ((Get-JsonValue $response 'request_id') -cne 'andon-limits') { return $null }
        if ((Get-JsonValue $response 'subtype') -cne 'success') { return $failed }
        $body = Get-JsonValue $response 'response'
        # There are no limits, for example with an API key
        if ((Get-JsonValue $body 'rate_limits_available') -eq $false) { return [pscustomobject]@{ Ok = $true; Windows = @(); Stale = $false } }
        $limits = Get-JsonValue $body 'rate_limits'
        $windows = ConvertFrom-ClaudeLimits $limits
        # An empty list ([]) counts as a new answer. Get-JsonValue turns an empty array into $null, so look at the property directly here
        if ($null -ne $limits) { $list = $limits.PSObject.Properties['limits']; $stale = -not $list -or $null -eq $list.Value }
    }
    else {
        if ([string](Get-JsonValue $o 'id') -cne '2') { return $null }
        $limits = Get-JsonValue (Get-JsonValue $o 'result') 'rateLimits'
        if ($null -eq $limits) { return $failed }
        $windows = ConvertFrom-CodexLimits $limits
    }
    # There are limits but none can be read: the format has changed
    if ($windows.Count -eq 0) { return $failed }
    return [pscustomobject]@{ Ok = $true; Windows = $windows; Stale = $stale }
}

function Get-LimitRequest {
    <# The arguments for starting (Arguments), and the lines to write to standard input (Text).
       claude: does not save the conversation, and does not load the settings of the user (hooks, plugins and so on) and MCP servers. andon chooses the session ID, because
       it appears in claude agents --json while it runs and has to be left out of the list (Select-ForeignSession) #>
    param([string]$Agent, [string]$SessionId = '', [string]$Version = '')
    if ($Agent -eq 'claude') {
        return [pscustomobject]@{
            Arguments = '-p --input-format stream-json --output-format stream-json --verbose --strict-mcp-config --no-session-persistence ' +
            "--session-id $SessionId --setting-sources `"`""
            Text = '{"type":"control_request","request_id":"andon-limits","request":{"subtype":"get_usage","skip_behaviors":true}}' + "`n"
        }
    }
    $lines = @(
        (ConvertTo-Json -Compress -Depth 5 -InputObject ([ordered]@{ id = 1; method = 'initialize'; params = [ordered]@{ clientInfo = [ordered]@{ name = 'andon'; title = 'andon'; version = $Version } } }))
        '{"method":"initialized"}'
        '{"id":2,"method":"account/rateLimits/read","params":{"excludeResetCreditDetails":true}}'
    )
    return [pscustomobject]@{ Arguments = 'app-server'; Text = ($lines -join "`n") + "`n" }
}

function Start-LimitPoll {
    <# Starts the process that is asked for the limits, and writes the lines. Standard input stays open until the answer arrives (codex would exit before answering).
       Throws if it cannot be started #>
    param([string]$Agent, [string]$Exe, [datetime]$Now, [string]$Version = '')
    $sessionId = ''
    if ($Agent -eq 'claude') {
        $sessionId = [guid]::NewGuid().ToString()
        # Remember it before starting (it can appear in the list right after the start)
        $script:LimitSessionIds = @(@($sessionId) + $script:LimitSessionIds | Select-Object -First 4)
    }
    $request = Get-LimitRequest -Agent $Agent -SessionId $sessionId -Version $Version
    $proc = Start-RedirectedProcess -Exe $Exe -Arguments $request.Arguments
    $startTime = $null
    try { $startTime = $proc.StartTime } catch { }
    $poll = [pscustomobject]@{
        Agent = $Agent; Process = $proc; StartTime = $startTime; StartedAt = $Now; ClosingAt = $null; ReadTask = $null
    }
    try {
        [void]$proc.StandardError.ReadToEndAsync()   # If it is not read, writing on the other side can get stuck
        $poll.ReadTask = $proc.StandardOutput.ReadLineAsync()
        $bytes = [Text.Encoding]::UTF8.GetBytes($request.Text)
        $proc.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $proc.StandardInput.BaseStream.Flush()
    }
    catch {
        Stop-LimitPoll -Poll $poll
        throw
    }
    return $poll
}

function Receive-LimitPoll {
    <# Looks at the lines that arrived. Does not wait (called from the timer). Phase is running (not yet), answered (succeeded), failed (the answer says that it failed, or the
       process ended before answering), or timeout ($TimeoutSec seconds have passed). Stale is whether the values are old although it succeeded #>
    param($Poll, [datetime]$Now, [int]$TimeoutSec = $script:LimitTimeoutSec)
    $lines = 0
    while ($Poll.ReadTask.IsCompleted -and $lines -lt 50) {
        $lines++
        $line = $null
        try { $line = $Poll.ReadTask.Result } catch { $line = $null }
        if ($null -eq $line) { return [pscustomobject]@{ Phase = 'failed'; Windows = @(); Stale = $false } }
        $answer = Read-LimitAnswer -Agent $Poll.Agent -Line $line
        if ($answer) {
            $phase = 'failed'
            if ($answer.Ok) { $phase = 'answered' }
            return [pscustomobject]@{ Phase = $phase; Windows = $answer.Windows; Stale = $answer.Stale }
        }
        $Poll.ReadTask = $Poll.Process.StandardOutput.ReadLineAsync()
    }
    $phase = 'running'
    if (($Now - $Poll.StartedAt).TotalSeconds -gt $TimeoutSec) { $phase = 'timeout' }
    return [pscustomobject]@{ Phase = $phase; Windows = @(); Stale = $false }
}

function Close-LimitPoll {
    <# Closes standard input and starts waiting for the process to exit on its own (Update-LimitState does the waiting) #>
    param($Poll, [datetime]$Now)
    $Poll.ClosingAt = $Now
    try { $Poll.Process.StandardInput.Close() } catch { }
    try { [void]$Poll.Process.StandardOutput.ReadToEndAsync() } catch { }   # So that the rest of the output does not get stuck
}

function Stop-LimitPoll {
    <# Cleans up the process. If it is still running, stops it with its descendants (started through codex.cmd, there is a chain of cmd, node and codex.exe) #>
    param($Poll)
    if (-not $Poll) { return }
    try { if (-not $Poll.Process.HasExited) { Stop-ProcessTree -Id $Poll.Process.Id -StartTime $Poll.StartTime } } catch { }
    try { $Poll.Process.Dispose() } catch { }
}

function Test-LimitWindowsKnown {
    <# Whether every limit in $Windows is in $Known with the same usage and the same time of the reset #>
    param([object[]]$Windows, [object[]]$Known)
    foreach ($w in $Windows) {
        $same = @($Known | Where-Object {
                $_.Label -ceq $w.Label -and [Math]::Round($_.Used) -eq [Math]::Round($w.Used) -and
                ($null -eq $_.ResetsAt) -eq ($null -eq $w.ResetsAt) -and
                ($null -eq $w.ResetsAt -or [Math]::Abs(($_.ResetsAt - $w.ResetsAt).TotalSeconds) -lt 60)
            })
        if ($same.Count -eq 0) { return $false }
    }
    return $true
}

function Set-LimitResult {
    <# Remembers the result and decides when to ask again. After a success, 5 minutes later (or 10 seconds after a limit resets, if that is earlier).
       After a failure, keeps the previous values and waits longer after each failure in a row (5, 10, 20, 30 minutes).
       For old values (-Stale), it keeps when they were read. claude returns the last values that andon got, or newer ones (that another claude got),
       so if they differ from the remembered ones, they replace them, and it is unknown how old they are. It asks again 5 minutes later
       (after being refused, claude does not contact the server for 5 minutes, even if it is asked) #>
    param($State, [object[]]$Windows = @(), [switch]$Failed, [switch]$Stale, [datetime]$Now)
    if ($Failed) {
        $State.Failures++
        $wait = [Math]::Min($script:LimitRetryMaxSec, $script:LimitIntervalSec * [Math]::Pow(2, [Math]::Min(10, $State.Failures - 1)))
        $State.Next = $Now.AddSeconds($wait)
        return
    }
    $State.Failures = 0
    $State.Stale = [bool]$Stale
    if (-not $Stale) {
        $State.Windows = @($Windows)
        $State.At = $Now
    }
    elseif (-not (Test-LimitWindowsKnown -Windows $Windows -Known $State.Windows)) {
        $State.Windows = @($Windows)
        $State.At = $null
    }
    $next = $Now.AddSeconds($script:LimitIntervalSec)
    foreach ($w in $State.Windows) {
        if ($null -eq $w.ResetsAt -or $w.ResetsAt -le $Now) { continue }
        $after = $w.ResetsAt.AddSeconds(10)
        if ($after -lt $next) { $next = $after }
    }
    $State.Next = $next
}

function Update-LimitState {
    <# Moves the query for the limits one step forward. Does not wait (called from the timer). If $Wanted is false (andon is hidden), it does not start a new query.
       $Start starts the process and returns it (Start-LimitPoll). $true if what is shown at the bottom changes #>
    param($State, [datetime]$Now, [bool]$Wanted, [scriptblock]$Start)
    $poll = $State.Poll
    if ($poll -and $poll.ClosingAt) {
        $exited = $true
        try { $exited = $poll.Process.HasExited } catch { }
        if ($exited -or ($Now - $poll.ClosingAt).TotalSeconds -gt $script:LimitCloseSec) {
            $State.Poll = $null
            Stop-LimitPoll -Poll $poll
        }
        return $false
    }
    if ($poll) {
        $r = Receive-LimitPoll -Poll $poll -Now $Now
        if ($r.Phase -eq 'running') { return $false }
        if ($r.Phase -eq 'timeout') { $State.Poll = $null; Stop-LimitPoll -Poll $poll }
        else { Close-LimitPoll -Poll $poll -Now $Now }
        Set-LimitResult -State $State -Windows $r.Windows -Failed:($r.Phase -ne 'answered') -Stale:$r.Stale -Now $Now
        return $true
    }
    if (-not $Wanted -or $Now -lt $State.Next) { return $false }
    try { $State.Poll = & $Start $State }
    catch {
        Set-LimitResult -State $State -Failed -Now $Now
        return $true
    }
    return $false
}

function Select-ForeignSession {
    <# Leaves the claude processes that andon started to ask for the limits out of the list of claude agents --json. While they run, they appear as idle sessions
       (seen in Claude Code 2.1.354). They are recognized by the session ID that andon chose, not by the PID (if claude is a .cmd,
       the process that was started is not the process of the session) #>
    param([object[]]$Sessions, [string[]]$OwnIds)
    return , @($Sessions | Where-Object { -not $OwnIds -or $OwnIds -notcontains [string](Get-JsonValue $_ 'sessionId') })
}

function Get-LimitLevel {
    <# The level for the color of a limit: 2 (red) with less than 10% left, 1 (yellow) with less than 30% left, and 0 otherwise #>
    param([double]$Used)
    if ($Used -gt 90) { return 2 }
    if ($Used -gt 70) { return 1 }
    return 0
}

function Format-LimitTime {
    <# A time: 12:30 if it is today, otherwise with the date (Dec 28, 11:00) #>
    param([datetime]$At, [datetime]$Now)
    if ($At.Date -eq $Now.Date) { return $At.ToString('HH:mm') }
    return $At.ToString((Get-AndonText 'time.dateFormat'), [Globalization.CultureInfo]::InvariantCulture)
}

function Format-LimitRest {
    <# The time until a reset. With -Short, the short form for the line at the bottom (5d 22h, 4h 32m, 27m). Less than 1 minute counts as 1 minute #>
    param([TimeSpan]$Span, [switch]$Short)
    $days = [int][Math]::Floor($Span.TotalDays)
    if ($days -gt 0) { $values = $days, $Span.Hours; $key = 'time.daysHours'; $units = 'd', 'h' }
    elseif ($Span.Hours -gt 0) { $values = $Span.Hours, $Span.Minutes; $key = 'time.hoursMinutes'; $units = 'h', 'm' }
    else {
        $minutes = [Math]::Max(1, $Span.Minutes)
        if ($Short) { return "${minutes}m" }
        return Get-AndonText 'time.minutes' $minutes
    }
    if ($Short) { return "$($values[0])$($units[0]) $($values[1])$($units[1])" }
    return Get-AndonText $key $values
}

function Get-LimitSegments {
    <# The limits to show to the right of the name (Claude, Codex) at the bottom: the name of the limit (Label), the usage (Used), the level for the color (Level), and the time until the reset (Rest).
       Rest is shown only for limits defined by their length (such as 5h and 7d. Timed). Limits for a model reset at about the same time as the weekly one, so they do not have it.
       An explanation when there are no limits, and the time of the values when they cannot be read or are old, come last as a text without a usage (Text. Used is $null) #>
    param($State, [datetime]$Now)
    $segments = @(foreach ($w in $State.Windows) {
            $rest = ''
            $timed = $w.Label -cmatch '^\d+[mhd]\z'
            if ($timed -and $w.ResetsAt -and $w.ResetsAt -gt $Now) { $rest = (Format-LimitRest ($w.ResetsAt - $Now) -Short) -replace ' ', '' }
            [pscustomobject]@{ Label = $w.Label; Used = $w.Used; Level = (Get-LimitLevel $w.Used); Rest = $rest; Timed = $timed; Text = '' }
        })
    $text = ''
    if ($segments.Count -eq 0) {
        $text = Get-AndonText 'limit.loading'
        if ($State.Failures -gt 0) { $text = Get-AndonText 'limit.unavailable' }
        elseif ($State.At) { $text = Get-AndonText 'limit.none' }
    }
    elseif ($State.Failures -gt 0 -or $State.Stale) {
        $text = Get-AndonText 'limit.old'
        if ($State.At) { $text = Get-AndonText 'limit.asOf' (Format-LimitTime $State.At $Now) }
    }
    if ($text) { $segments += [pscustomobject]@{ Label = ''; Used = $null; Level = 0; Rest = ''; Timed = $false; Text = $text } }
    return , $segments
}

function Select-LimitLayout {
    <# Chooses by the width how to arrange the limits at the bottom (D-270). Kind is one of these.
       - line: one line, with Claude and Codex side by side
       - rows: one line each for Claude and Codex, with the limits aligned
       - stack: one line for each limit. The vertical layout ($Vertical) always uses this
       line and rows are chosen if the bars of all limits can be at least $MinBar wide. Bars grow up to $MaxBar.
       $Rows has, for Claude and Codex, the width of the name (NameWidth) and the limits (Items). A limit has the width of its name (Label), whether it has a time until the reset (Timed),
       and for a text without a usage, its width (Note). $Percent and $Time are the widths of a usage and a time with the most digits. With the real widths,
       the number of lines, and with it the height of the list, would change whenever the number of digits changes.
       The returned Rows have the lines to use (Lines lines from Line), the horizontal range for the mouse (X, Width), the left edge of the name (NameX), and the places of the limits (Cells).
       TimeX in Cells is -1 if the time is not shown #>
    param([object[]]$Rows, [int]$Width, [int]$Gap, [int]$Percent, [int]$Time, [int]$StackLabel, [int]$MinBar, [int]$MaxBar, [switch]$Vertical)
    $names = ($Rows | Measure-Object NameWidth -Maximum).Maximum
    $space = 2 * $Gap
    foreach ($kind in 'line', 'rows') {
        if ($Vertical) { break }
        # The width of the names of the limits, and the place of the time. With one line each, limits in the same position are aligned
        $plan = @(foreach ($row in $Rows) {
                $columns = @(for ($i = 0; $i -lt $row.Items.Count; $i++) {
                        $same = @($row.Items[$i])
                        if ($kind -eq 'rows' -and -not $row.Items[$i].Note) { $same = @($Rows | Where-Object { $_.Items.Count -gt $i -and -not $_.Items[$i].Note } | ForEach-Object { $_.Items[$i] }) }
                        $timed = @($same | Where-Object { $_.Timed }).Count -gt 0
                        $label = ($same | Measure-Object Label -Maximum).Maximum
                        $fixed = $row.Items[$i].Note
                        if (-not $fixed) { $fixed = $label + $Percent; if ($timed) { $fixed += $Time } }
                        [pscustomobject]@{ Label = $label; Timed = $timed; Fixed = $fixed; Note = $row.Items[$i].Note }
                    })
                $name = $names
                if ($kind -eq 'line') { $name = $row.NameWidth }
                [pscustomobject]@{
                    Name = $name; Columns = $columns; Bars = @($columns | Where-Object { -not $_.Note }).Count
                    Fixed = $name + $Gap + ($columns | Measure-Object Fixed -Sum).Sum + $space * ($columns.Count - 1)
                }
            })
        # For each line, the width needed besides the bars, and the number of bars. The tightest line decides the length of the bars
        $needs = $plan
        if ($kind -eq 'line') {
            $needs = @([pscustomobject]@{ Fixed = ($plan | Measure-Object Fixed -Sum).Sum + 2 * $space * ($plan.Count - 1); Bars = ($plan | Measure-Object Bars -Sum).Sum })
        }
        $bar = $MaxBar
        foreach ($need in $needs) {
            $left = $Width - 2 * $Gap - $need.Fixed
            if ($need.Bars -gt 0) { $bar = [Math]::Min($bar, [int][Math]::Floor($left / $need.Bars)) }
            elseif ($left -lt 0) { $bar = -1 }
        }
        if ($bar -lt $MinBar) { continue }
        $x = $Gap
        $line = 0
        $result = @(foreach ($p in $plan) {
                $nameX = $x
                $x += $p.Name + $Gap
                $cells = @(foreach ($c in $p.Columns) {
                        if ($c.Note) { $cell = [pscustomobject]@{ Line = $line; X = $x; Label = 0; BarX = 0; Bar = 0; PercentX = 0; TimeX = -1; Note = $c.Note } }
                        else {
                            $barX = $x + $c.Label
                            $cell = [pscustomobject]@{ Line = $line; X = $x; Label = $c.Label; BarX = $barX; Bar = $bar; PercentX = $barX + $bar; TimeX = -1; Note = 0 }
                            if ($c.Timed) { $cell.TimeX = $barX + $bar + $Percent }
                            $x += $bar
                        }
                        $x += $c.Fixed + $space
                        $cell
                    })
                [pscustomobject]@{ Line = $line; Lines = 1; X = 0; Width = $Width; NameX = $nameX; NameWidth = $p.Name; Cells = $cells }
                if ($kind -eq 'line') { $x += $space } else { $x = $Gap; $line++ }
            })
        if ($kind -eq 'line') {
            $line = 1
            for ($i = 1; $i -lt $result.Count; $i++) {
                $result[$i].X = $result[$i].NameX - $space
                $result[$i - 1].Width = $result[$i].X - $result[$i - 1].X
                $result[$i].Width = $Width - $result[$i].X
            }
        }
        return [pscustomobject]@{ Kind = $kind; Lines = $line; Rows = $result }
    }
    # One line for each limit. The time is shown only if it fits
    $x = 2 * $Gap + $names
    $barX = $x + $StackLabel
    $end = $Width - $Gap - $Percent
    $withTime = $end - $barX -ge $Time
    if ($withTime) { $end -= $Time }
    $line = 0
    $result = @(foreach ($row in $Rows) {
            $first = $line
            $cells = @(foreach ($item in $row.Items) {
                    if ($item.Note) { $cell = [pscustomobject]@{ Line = $line; X = $x; Label = 0; BarX = 0; Bar = 0; PercentX = 0; TimeX = -1; Note = $Width - $Gap - $x } }
                    else {
                        $cell = [pscustomobject]@{ Line = $line; X = $x; Label = [Math]::Min($StackLabel, $end - $x); BarX = $barX; Bar = $end - $barX; PercentX = $end; TimeX = -1; Note = 0 }
                        if ($withTime) { $cell.TimeX = $end + $Percent }
                    }
                    $line++
                    $cell
                })
            [pscustomobject]@{ Line = $first; Lines = $line - $first; X = 0; Width = $Width; NameX = $Gap; NameWidth = $names; Cells = $cells }
        })
    return [pscustomobject]@{ Kind = 'stack'; Lines = $line; Rows = $result }
}

function Get-LimitTipText {
    <# The text shown when the mouse is on a line at the bottom: the usage and the time of the reset for each limit, and the time of the values #>
    param($State, [datetime]$Now, [switch]$Remaining)
    if ($null -eq $State) { return '' }
    $mode = if ($Remaining) { 'limit.remaining' } else { 'limit.used' }
    $lines = @(Get-AndonText 'limit.title' $State.Label, (Get-AndonText $mode))
    foreach ($w in $State.Windows) {
        $value = [Math]::Round($w.Used)
        if ($Remaining) { $value = 100 - $value }
        $line = "$($w.Title): $value%"
        if ($w.ResetsAt) {
            $at = Format-LimitTime $w.ResetsAt $Now
            if ($w.ResetsAt -gt $Now) { $line += Get-AndonText 'limit.resetIn' $at, (Format-LimitRest ($w.ResetsAt - $Now)) }
            else { $line += Get-AndonText 'limit.reset' $at }
        }
        $lines += $line
    }
    if ($State.At) {
        if (@($State.Windows).Count -eq 0) { $lines += Get-AndonText 'limit.noWindows' }
        $lines += Get-AndonText 'limit.fetched' (Format-LimitTime $State.At $Now)
    }
    if ($State.Failures -gt 0) { $lines += Get-AndonText 'limit.failed' (Format-LimitTime $State.Next $Now) }
    elseif ($State.Stale) { $lines += Get-AndonText 'limit.stale' (Format-LimitTime $State.Next $Now) }
    elseif (-not $State.At) { $lines += Get-AndonText 'limit.fetching' }
    return ($lines -join "`n")
}

# When this file is dot-sourced, stop after defining the functions
if ($MyInvocation.InvocationName -eq '.') { return }

# ---------------------------------------------------------------------------
# Start
# ---------------------------------------------------------------------------

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

$createdNew = $false
$script:Mutex = New-Object System.Threading.Mutex($true, 'Local\andon', [ref]$createdNew)
if (-not $createdNew) { return }   # Do not start twice

# The signal with which install.ps1 closes andon before replacing or deleting files. Checked in the timer.
# If it cannot be created, install.ps1 just stops the process, so go on
$script:ExitEvent = $null
try { $script:ExitEvent = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::AutoReset, 'Local\andon-exit') }
catch { }

$script:ClaudeExe = (Get-Command claude -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
$script:CodeCmd = Find-CodeCmd
# andon starts without VS Code (code.cmd) too. Only a click cannot open VS Code then (terminal windows still come to the front)
$script:CodeExe = Find-CodeExe -CodeCmd $script:CodeCmd
$script:SessionsDir = Join-Path (Get-ClaudeConfigDir) 'sessions'
# The folder of the records that the Codex hook writes. Without the hook script, Codex sessions are not listed
$script:CodexStateDir = $null
if ($script:CodexHookLoaded) { $script:CodexStateDir = Get-AndonCodexStateDir }

# The records of compactions (D-258). The functions for Claude Code's settings.json and the location of the records are in the hook script.
# If it cannot be loaded, the item in the tray menu is not shown and the records are not read (a compaction is announced as finished)
$script:ClaudeHookScript = Join-Path $PSScriptRoot 'andon-claude-hook.ps1'
$script:ClaudeHookLoaded = $false
$script:ClaudeStateDir = $null
if (Test-Path -LiteralPath $script:ClaudeHookScript -PathType Leaf) {
    try {
        . $script:ClaudeHookScript
        $script:ClaudeStateDir = Get-AndonClaudeStateDir
        $script:ClaudeHookLoaded = $true
    }
    catch { $script:ClaudeHookLoaded = $false; $script:ClaudeStateDir = $null }
}

# Show andon, not PowerShell, as the sender of notifications. Windows decides the sender of a tray notification from the app ID of the process
# (AppUserModelID). The ID must be set before andon's windows are created.
# If the message above was shown, andon exits right away, so it does not need the ID.
# If it cannot be set, the sender is just PowerShell, so go on.
# The ID applies to the whole process and cannot be removed. When run directly in an interactive shell, it would stay in the shell after andon exits, so it is not set.
# The ID is tbshiki.andon, so that the notification settings do not mix with those of other apps, and the display name and icon are registered so that andon is shown as the sender.
# If they cannot be registered, the ID itself would be shown as the sender, so the ID is andon then.
# This is a separate type from AndonNative: if an older andon was run in the same session, its AndonNative remains and
# cannot be defined again
if (Test-DedicatedProcess -Arguments ([Environment]::GetCommandLineArgs()) -ScriptName ([IO.Path]::GetFileName($PSCommandPath))) {
    $appId = 'andon'
    if (Register-AppUserModelId -Id 'tbshiki.andon' -DisplayName 'andon' -IconPath (Join-Path $PSScriptRoot 'andon.png')) { $appId = 'tbshiki.andon' }
    try {
        if (-not ('AndonAppId' -as [type])) {
            Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
public static class AndonAppId {
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);
}
'@
        }
        [void][AndonAppId]::SetCurrentProcessExplicitAppUserModelID($appId)
    }
    catch { }
}

if (-not ('AndonNative' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AndonNative {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [StructLayout(LayoutKind.Sequential)]
    public struct FLASHWINFO { public uint cbSize; public IntPtr hwnd; public uint dwFlags; public uint uCount; public uint dwTimeout; }
    [DllImport("user32.dll")] static extern bool FlashWindowEx(ref FLASHWINFO pwfi);
    // FLASHW_ALL | FLASHW_TIMERNOFG: flash until the window comes to the front (it is not on the taskbar, so only the title bar flashes)
    public static void Flash(IntPtr hwnd) {
        FLASHWINFO f = new FLASHWINFO();
        f.cbSize = (uint)Marshal.SizeOf(typeof(FLASHWINFO));
        f.hwnd = hwnd; f.dwFlags = 3 | 12; f.uCount = 0; f.dwTimeout = 0;
        FlashWindowEx(ref f);
    }
}
'@
}

# Looks up the foreground window, to decide when to stop flashing. Separate from AndonNative for the same reason as AndonAppId
if (-not ('AndonWindow' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class AndonWindow {
    [StructLayout(LayoutKind.Sequential)]
    struct FLASHWINFO { public uint cbSize; public IntPtr hwnd; public uint dwFlags; public uint uCount; public uint dwTimeout; }
    [DllImport("user32.dll")] static extern bool FlashWindowEx(ref FLASHWINFO pwfi);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int max);
    // FLASHW_STOP: stops flashing and restores the window
    public static void StopFlash(IntPtr hwnd) {
        FLASHWINFO f = new FLASHWINFO();
        f.cbSize = (uint)Marshal.SizeOf(typeof(FLASHWINFO));
        f.hwnd = hwnd; f.dwFlags = 0; f.uCount = 0; f.dwTimeout = 0;
        FlashWindowEx(ref f);
    }
    [StructLayout(LayoutKind.Sequential)]
    struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
    [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO info);
    // Milliseconds since the last keyboard or mouse input, or -1 if unknown. Only the time is known, not what the input was
    public static long GetIdleMilliseconds() {
        LASTINPUTINFO i = new LASTINPUTINFO();
        i.cbSize = (uint)Marshal.SizeOf(typeof(LASTINPUTINFO));
        if (!GetLastInputInfo(ref i)) return -1;
        return (long)unchecked((uint)Environment.TickCount - i.dwTime);
    }
    public static uint GetProcessId(IntPtr hWnd) { uint pid; GetWindowThreadProcessId(hWnd, out pid); return pid; }
    public static string GetTitle(IntPtr hWnd) {
        StringBuilder sb = new StringBuilder(1024);
        GetWindowText(hWnd, sb, sb.Capacity);
        return sb.ToString();
    }
}
'@
}

# The type that finds the terminal window that shows a session and brings it to the front. Defined at the start (so that the first click does not have to wait).
# If it cannot be defined, the window of a session counts as unknown (it is opened in VS Code)
try { Initialize-SessionWindowType } catch { }

# In dark, darkens the title bar and the scroll bar and header of the list. Separate from AndonNative for the same reason as AndonAppId
if (-not ('AndonThemeNative' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AndonThemeNative {
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);
    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] static extern int SetWindowTheme(IntPtr hwnd, string appName, string idList);
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
    // DWMWA_USE_IMMERSIVE_DARK_MODE is 20 since Windows 10 20H1, and 19 before that
    public static void SetDarkTitleBar(IntPtr hwnd, bool dark) {
        int value = dark ? 1 : 0;
        if (DwmSetWindowAttribute(hwnd, 20, ref value, 4) != 0) DwmSetWindowAttribute(hwnd, 19, ref value, 4);
        // Redraws the frame (SWP_NOSIZE | SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED)
        SetWindowPos(hwnd, IntPtr.Zero, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0004 | 0x0010 | 0x0020);
    }
    // If theme is null, goes back to the default look
    public static void SetTheme(IntPtr hwnd, string theme) { SetWindowTheme(hwnd, theme, null); }
    // The window of the header of the list (ListView) (LVM_GETHEADER)
    public static IntPtr GetListViewHeader(IntPtr listView) { return SendMessage(listView, 0x101F, IntPtr.Zero, IntPtr.Zero); }
}
'@
}

function Sync-DeviceBridge {
    <# Makes the bridge match "Show on a USB device" #>
    Update-DeviceBridge -Bridge $script:DeviceBridge -Wanted $script:DeviceExport -Now (Get-Date) -Start {
        $path = Join-Path $script:ScriptDir 'andon-device-bridge.ps1'
        [Diagnostics.Process]::Start((New-DeviceBridgeStartInfo -ScriptPath $path -ParentPid $PID))
    }
}

function Start-Poll {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:ClaudeExe
    $psi.Arguments = 'agents --json'
    $psi.WorkingDirectory = $env:USERPROFILE
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $script:PollProc = [Diagnostics.Process]::Start($psi)
    # Used when stopping, to tell the descendants apart by their start time (Stop-ProcessTree). If it cannot be read, it is looked up when stopping
    $script:PollStartTime = $null
    try { $script:PollStartTime = $script:PollProc.StartTime } catch { }
    $script:PollTask = $script:PollProc.StandardOutput.ReadToEndAsync()
    [void]$script:PollProc.StandardError.ReadToEndAsync()
    $script:PollStarted = Get-Date
}

function Open-OrcaRemoteSession {
    <# Opens a remote Orca session: brings the window of Orca on this PC to the front, and switches to its tab with Orca's CLI (D-145).
       If Orca is not running, only marks the session as read (there is no folder on this PC, so it is not opened in VS Code) #>
    param($Entry)
    $app = $null
    try { $app = @(Get-OrcaWindowList) | Select-Object -First 1 } catch { $app = $null }
    if ($app) {
        try { [void][AndonSessionWindow]::Show([long]$app.Handle) } catch { }
        if ($Entry.Remote) {
            try { Start-OrcaTabSwitch -OrcaPath $app.Path -Agent (Get-SessionAgent $Entry) -Environment $Entry.Remote.EnvId -PaneKey $Entry.Remote.PaneKey }
            catch { Stop-OrcaTabSwitch }
        }
    }
    Set-EntrySeen -Entry $Entry
}

function Open-Session {
    <# Opens a session. If it runs in a terminal outside VS Code, brings that window to the front. If it runs in an Orca pane, brings
       Orca's window to the front and switches to its tab with Orca's CLI (D-124. Start-OrcaTabSwitch). For sessions in VS Code and
       sessions whose window is unknown, opens the working folder in VS Code. If VS Code was not found, brings a window of VS Code to the front
       as it is, and if the window is unknown, only marks the session as read #>
    param($Entry)
    if (Test-OrcaKey ([string]$Entry.Key)) { Open-OrcaRemoteSession -Entry $Entry; return }
    $window = $null
    try { $window = Find-SessionWindow -Entry $Entry -CodeProcessName $script:CodeProcessName } catch { }
    if ($window -and (-not $window.IsCode -or -not $script:CodeCmd)) {
        try { [void][AndonSessionWindow]::Show([long]$window.Handle) } catch { }
        if ($window.OrcaPath) {
            try { Start-OrcaTabSwitch -OrcaPath $window.OrcaPath -Cwd $Entry.Cwd -Agent (Get-SessionAgent $Entry) } catch { Stop-OrcaTabSwitch }
        }
        Set-EntrySeen -Entry $Entry
        return
    }
    if (-not $script:CodeCmd) {
        Set-EntrySeen -Entry $Entry
        return
    }
    $target = Find-VSCodeTarget -Cwd $Entry.Cwd
    if (-not $target) { return }
    Start-VSCode -Target $target -CodeExe $script:CodeExe -CodeCmd $script:CodeCmd
    Set-EntrySeen -Entry $Entry
}

function Invoke-OpenSession {
    <# Opens a session after a click on a row or a notification. If it cannot be opened (for example, VS Code cannot be started), shows a notification.
       If an exception in an event were not caught, Windows Forms would show its error dialog #>
    param($Entry)
    try { Open-Session -Entry $Entry }
    catch {
        $script:NoticeKey = $null   # A click on this notification opens nothing
        $script:NoticeUpdate = $false
        $tray.ShowBalloonTip(10000, (Get-AndonText 'notice.openFailed'), $_.Exception.GetBaseException().Message, [System.Windows.Forms.ToolTipIcon]::Warning)
    }
}

# Switching tabs in Orca (D-124, D-131). Orca's CLI runs in the background and $script:OrcaTimer receives the result, so that andon's window does not freeze
$script:OrcaSwitch = $null       # The running CLI (Proc, Task, Started, Cwd, Agent, Cli, Phase)
$script:OrcaTimeoutSec = 5       # If the CLI takes longer than this, stop it and give up

function Stop-OrcaTabSwitch {
    <# Stops the running CLI of Orca (after a timeout, or when another row is clicked before the previous one is done).
       Also stops the child processes that the CLI (orca.exe, a launcher) started #>
    $s = $script:OrcaSwitch
    $script:OrcaSwitch = $null
    if (-not $s) { return }
    try { if (-not $s.Proc.HasExited) { Stop-ProcessTree -Id $s.Proc.Id -StartTime $s.StartTime } } catch { }
    try { $s.Proc.Dispose() } catch { }
}

function New-OrcaSwitchState {
    <# A CLI of Orca that was just started (for $script:OrcaSwitch) #>
    param($Proc, $Task, [datetime]$Started, [string]$Cwd, [string]$Agent, [string]$Cli, [string]$Phase, [string]$Environment = '', [string]$PaneKey = '')
    $startTime = $null
    try { $startTime = $Proc.StartTime } catch { }
    return [pscustomobject]@{
        Proc = $Proc; StartTime = $startTime; Task = $Task; Started = $Started
        Cwd = $Cwd; Agent = $Agent; Cli = $Cli; Phase = $Phase; Environment = $Environment; PaneKey = $PaneKey
    }
}

function Start-OrcaTabSwitch {
    <# Starts getting the list of terminals (orca terminal list --json) in the background with Orca's CLI. When it arrives (Update-OrcaTabSwitch),
       and there is exactly one tab for the session, orca terminal switch switches to it. Without the CLI, nothing happens (the window has only come
       to the front).
       For a remote session, pass the ID of the server ($Environment) and the pane ($PaneKey). Both the list and the switch then go to that
       server (--environment), and the tab is chosen by the pane (Select-OrcaTerminalByPane) #>
    param([string]$OrcaPath, [string]$Cwd, [string]$Agent, [string]$Environment = '', [string]$PaneKey = '')
    Stop-OrcaTabSwitch
    $cli = Get-OrcaCliPath -OrcaPath $OrcaPath
    if (-not $cli) { return }
    $arguments = @('terminal', 'list', '--json')
    if ($Environment) {
        if (-not (Test-OrcaId $Environment) -or -not (Test-OrcaId $PaneKey)) { return }
        $arguments = @('terminal', 'list', '--environment', $Environment, '--json')
    }
    elseif (-not $Cwd) { return }
    $p = [Diagnostics.Process]::Start((New-OrcaCliStartInfo -Cli $cli -Arguments $arguments -Capture))
    if (-not $p) { return }
    $script:OrcaSwitch = New-OrcaSwitchState -Proc $p -Task $p.StandardOutput.ReadToEndAsync() -Started (Get-Date) `
        -Cwd $Cwd -Agent $Agent -Cli $cli -Phase 'list' -Environment $Environment -PaneKey $PaneKey
    $script:OrcaTimer.Start()
}

function Update-OrcaTabSwitch {
    <# Called from $script:OrcaTimer. When the list has arrived, chooses the tab and switches to it, and waits for that CLI to end.
       Stops it after $script:OrcaTimeoutSec. After a failure, does nothing (the window is already in front) #>
    param([datetime]$Now)
    $s = $script:OrcaSwitch
    if (-not $s) { $script:OrcaTimer.Stop(); return }
    if ($s.Phase -eq 'list') {
        if (-not $s.Task.IsCompleted) {
            if (($Now - $s.Started).TotalSeconds -gt $script:OrcaTimeoutSec) { Stop-OrcaTabSwitch }
            return
        }
        $handle = $null
        try {
            $terminals = ConvertFrom-OrcaTerminalList $s.Task.Result
            if ($s.Environment) { $handle = Select-OrcaTerminalByPane -Terminals $terminals -PaneKey $s.PaneKey }
            else { $handle = Select-OrcaTerminal -Terminals $terminals -Cwd $s.Cwd -Agent $s.Agent }
        }
        catch { $handle = $null }
        # The output has been read, so the CLI is about to end. Wait a little before cleaning up (if it has not ended, stop it with its child processes)
        try { [void]$s.Proc.WaitForExit(1000) } catch { }
        Stop-OrcaTabSwitch
        if (-not $handle) { $script:OrcaTimer.Stop(); return }
        $arguments = @('terminal', 'switch', '--terminal', $handle, '--json')
        if ($s.Environment) { $arguments = @('terminal', 'switch', '--terminal', $handle, '--environment', $s.Environment, '--json') }
        $p = [Diagnostics.Process]::Start((New-OrcaCliStartInfo -Cli $s.Cli -Arguments $arguments))
        if (-not $p) { $script:OrcaTimer.Stop(); return }
        $script:OrcaSwitch = New-OrcaSwitchState -Proc $p -Task $null -Started $Now -Cwd $s.Cwd -Agent $s.Agent -Cli $s.Cli -Phase 'switch' `
            -Environment $s.Environment -PaneKey $s.PaneKey
        return
    }
    if ($s.Proc.HasExited -or ($Now - $s.Started).TotalSeconds -gt $script:OrcaTimeoutSec) {
        Stop-OrcaTabSwitch
        $script:OrcaTimer.Stop()
    }
}

# Remote Orca sessions (on paired servers) (D-141, D-145, D-147, D-149). Orca's CLI runs in the background, and the timer that watches the states receives the result
$script:OrcaRemoteIds = @()        # The IDs of the selected servers (OrcaRemote in the settings). Set from the settings below
$script:OrcaRemoteNames = @{}      # Server ID -> name (orca environment list --json). Shown before the folder
$script:OrcaRemoteNamesAt = $null  # When the names of the servers were last read
$script:OrcaRemotePoll = $null     # The running CLI (Proc, StartTime, Task, Started, Phase (envs or ps), EnvId)
$script:OrcaRemoteNext = @{}       # Server ID -> when to read it next
$script:OrcaRemoteFails = @{}      # Server ID -> the number of failures in a row
$script:OrcaRemoteApps = @()       # Whether there is an Orca with a visible window (Get-OrcaWindowList). Checked every 10 seconds and before reading
$script:OrcaRemoteAppsAt = $null
$script:OrcaRemoteFailLimit = 3    # After this many failures in a row, remove the sessions of that server
$script:OrcaRemoteLimit = 500      # How many workspaces to read at once (--limit). If there are more and the list is cut off, it counts as a failure

function Stop-OrcaRemotePoll {
    <# Cleans up the CLI that reads a server. If it is still running, waits a little and then stops it with its child processes #>
    $poll = $script:OrcaRemotePoll
    $script:OrcaRemotePoll = $null
    if (-not $poll) { return }
    try {
        if (-not $poll.Proc.HasExited -and -not $poll.Proc.WaitForExit(200)) { Stop-ProcessTree -Id $poll.Proc.Id -StartTime $poll.StartTime }
    }
    catch { }
    try { $poll.Proc.Dispose() } catch { }
}

function Start-OrcaRemotePoll {
    <# Starts Orca's CLI in the background. $Phase is envs for the list of paired servers (only on this PC), or ps for the
       sessions on the server $EnvId (connects to the server). $false if it cannot be started #>
    param([string]$Phase, [string]$EnvId = '')
    $app = @($script:OrcaRemoteApps) | Select-Object -First 1
    if (-not $app) { return $false }
    $cli = Get-OrcaCliPath -OrcaPath $app.Path
    if (-not $cli) { return $false }
    $arguments = @('environment', 'list', '--json')
    if ($Phase -eq 'ps') {
        if (-not (Test-OrcaId $EnvId)) { return $false }
        $arguments = @('worktree', 'ps', '--environment', $EnvId, '--limit', [string]$script:OrcaRemoteLimit, '--json')
    }
    $p = [Diagnostics.Process]::Start((New-OrcaCliStartInfo -Cli $cli -Arguments $arguments -Capture))
    if (-not $p) { return $false }
    $startTime = $null
    try { $startTime = $p.StartTime } catch { }
    $script:OrcaRemotePoll = [pscustomobject]@{
        Proc = $p; StartTime = $startTime; Task = $p.StandardOutput.ReadToEndAsync(); Started = (Get-Date); Phase = $Phase; EnvId = $EnvId
    }
    return $true
}

function Set-OrcaRemoteFailed {
    <# The server $EnvId could not be read. Waits 60 seconds, and after $script:OrcaRemoteFailLimit failures in a row, removes its sessions.
       $true if any were removed #>
    param([string]$EnvId, [datetime]$Now)
    $script:OrcaRemoteFails[$EnvId] = [int]$script:OrcaRemoteFails[$EnvId] + 1
    $script:OrcaRemoteNext[$EnvId] = $Now.AddSeconds((Get-OrcaRemoteInterval -Failed))
    if ($script:OrcaRemoteFails[$EnvId] -ge $script:OrcaRemoteFailLimit) { return (Clear-OrcaRemoteState -EnvId $EnvId) }
    return $false
}

function Update-OrcaRemote {
    <# Reads the sessions on the selected servers from time to time (Get-OrcaRemoteStep). Called from the timer.
       Returns whether the list changed (Changed) and whether a session has started waiting or has finished (Alert) #>
    param([datetime]$Now)
    $r = [pscustomobject]@{ Changed = $false; Alert = $false }
    $ids = @($script:OrcaRemoteIds)
    # If Orca sessions are set to "Hide", do not read the remote ones either (the selected servers stay remembered. D-157, item 6 of D-161)
    if ($script:OrcaMode -eq $script:ModeHide) { $ids = @() }
    if ($ids.Count -eq 0 -and -not $script:OrcaRemotePoll) {
        if (Clear-OrcaRemoteState) { $r.Changed = $true }
        return $r
    }
    $due = Get-OrcaRemoteDue -Ids $ids -Next $script:OrcaRemoteNext
    $dueNow = $due -and ($due.At -isnot [datetime] -or $Now -ge $due.At)
    # Check whether Orca is running every 10 seconds and before reading (only every 10 seconds while it is known not to run)
    if ($script:OrcaRemoteAppsAt -isnot [datetime] -or ($Now - $script:OrcaRemoteAppsAt).TotalSeconds -ge 10 -or
        ($dueNow -and -not $script:OrcaRemotePoll -and @($script:OrcaRemoteApps).Count -gt 0)) {
        try { $script:OrcaRemoteApps = @(Get-OrcaWindowList) } catch { $script:OrcaRemoteApps = @() }
        $script:OrcaRemoteAppsAt = $Now
    }
    $poll = $script:OrcaRemotePoll
    $next = $null
    if ($due) { $next = $due.At }
    $started = $null
    $completed = $false
    if ($poll) { $started = $poll.Started; $completed = [bool]$poll.Task.IsCompleted }
    $step = Get-OrcaRemoteStep -Now $Now -Selected $ids.Count -OrcaRunning (@($script:OrcaRemoteApps).Count -gt 0) -Running ([bool]$poll) `
        -Completed $completed -Started $started -Next $next
    switch ($step) {
        'clear' {
            Stop-OrcaRemotePoll
            if (Clear-OrcaRemoteState) { $r.Changed = $true }
            # When Orca starts, read at once
            $script:OrcaRemoteNext = @{}
            $script:OrcaRemoteFails = @{}
        }
        'timeout' {
            $envId = $poll.EnvId
            $phase = $poll.Phase
            Stop-OrcaRemotePoll
            if ($phase -eq 'ps' -and $envId) { if (Set-OrcaRemoteFailed -EnvId $envId -Now $Now) { $r.Changed = $true } }
        }
        'collect' {
            $envId = $poll.EnvId
            $phase = $poll.Phase
            $json = $null
            try { $json = $poll.Task.Result } catch { $json = $null }
            Stop-OrcaRemotePoll
            if ($phase -eq 'envs') {
                # If it cannot be read, keep the ID as the name, and try again after 60 seconds
                try {
                    $names = @{}
                    $list = ConvertFrom-OrcaEnvironmentList $json
                    foreach ($e in $list) { $names[$e.Id] = $e.Name }
                    $script:OrcaRemoteNames = $names
                }
                catch { }
            }
            elseif ($ids -cnotcontains $envId) {
                # The server was unselected while it was being read
                if (Clear-OrcaRemoteState -EnvId $envId) { $r.Changed = $true }
            }
            else {
                $sessions = $null
                try { $sessions = ConvertTo-OrcaRemoteSessions -Json $json -EnvId $envId } catch { $sessions = $null }
                if ($null -eq $sessions) {
                    if (Set-OrcaRemoteFailed -EnvId $envId -Now $Now) { $r.Changed = $true }
                }
                else {
                    $name = [string]$script:OrcaRemoteNames[$envId]
                    if (-not $name) { $name = $envId }
                    $script:OrcaRemoteFails[$envId] = 0
                    $script:OrcaRemoteNext[$envId] = $Now.AddSeconds((Get-OrcaRemoteInterval -Sessions $sessions))
                    if (Update-OrcaRemoteState -Sessions $sessions -EnvId $envId -EnvName $name -Now $Now) { $r.Alert = $true }
                    $r.Changed = $true
                }
            }
        }
        'start' {
            # If there is a server without a known name, get the list first (at most once every 60 seconds)
            $unnamed = @($ids | Where-Object { -not $script:OrcaRemoteNames.ContainsKey($_) }).Count -gt 0
            if ($unnamed -and ($script:OrcaRemoteNamesAt -isnot [datetime] -or ($Now - $script:OrcaRemoteNamesAt).TotalSeconds -ge 60)) {
                $script:OrcaRemoteNamesAt = $Now
                if (Start-OrcaRemotePoll -Phase 'envs') { return $r }
            }
            if (-not (Start-OrcaRemotePoll -Phase 'ps' -EnvId $due.Id)) {
                if (Set-OrcaRemoteFailed -EnvId $due.Id -Now $Now) { $r.Changed = $true }
            }
        }
    }
    return $r
}

function Get-OrcaEnvironments {
    <# Gets the list of paired servers (Id, Name) with Orca's CLI (orca environment list --json). Called when the menu opens.
       This happens only on this PC (it does not connect to the servers). Stops it if it does not return within $TimeoutMs. $null if Orca is not running
       or the list cannot be read #>
    param([int]$TimeoutMs = 3000)
    $app = $null
    try { $app = @(Get-OrcaWindowList) | Select-Object -First 1 } catch { $app = $null }
    if (-not $app) { return $null }
    $cli = Get-OrcaCliPath -OrcaPath $app.Path
    if (-not $cli) { return $null }
    $p = $null
    try {
        $p = [Diagnostics.Process]::Start((New-OrcaCliStartInfo -Cli $cli -Arguments @('environment', 'list', '--json') -Capture))
        if (-not $p) { return $null }
        $startTime = $null
        try { $startTime = $p.StartTime } catch { }
        $task = $p.StandardOutput.ReadToEndAsync()
        if (-not $task.Wait($TimeoutMs)) {
            try { Stop-ProcessTree -Id $p.Id -StartTime $startTime } catch { }
            return $null
        }
        $list = ConvertFrom-OrcaEnvironmentList $task.Result
        return , $list
    }
    catch { return $null }
    finally { if ($p) { try { $p.Dispose() } catch { } } }
}

function Set-OrcaRemoteSelected {
    <# Selects or unselects the server $EnvId. Remembers it in the settings, removes its sessions when it is unselected, and reads it at once when it is selected #>
    param([string]$EnvId, [string]$EnvName, [bool]$Selected)
    if (-not (Test-OrcaId $EnvId)) { return }
    $ids = @($script:OrcaRemoteIds | Where-Object { $_ -cne $EnvId })
    if ($Selected) { $ids += $EnvId }
    $script:OrcaRemoteIds = ConvertFrom-OrcaRemoteSetting ($ids -join ';')
    try { Write-AndonSettingText -Key $script:SettingsKey -Name 'OrcaRemote' -Value ($script:OrcaRemoteIds -join ';') }
    catch { }   # Switch in this andon even if it cannot be remembered
    $script:OrcaRemoteNext.Remove($EnvId)
    $script:OrcaRemoteFails.Remove($EnvId)
    if ($Selected) {
        if ($EnvName) { $script:OrcaRemoteNames[$EnvId] = $EnvName }
    }
    elseif (Clear-OrcaRemoteState -EnvId $EnvId) { Update-ListView }
}

# Codex sessions (D-109 to D-115)
$script:CodexSignature = $null        # The names and modification times of the files in the folder of the records (Get-SessionSignature)
$script:NextCodexCheck = Get-Date     # When to read again even without a change (to remove sessions whose Codex process has ended)

function Update-Codex {
    <# Reads the folder of the Codex records again if it changed or -FallbackSec has passed. Called from the timer.
       Returns whether it was read (Changed) and whether a session has started waiting or has finished (Alert) #>
    param([datetime]$Now)
    $r = [pscustomobject]@{ Changed = $false; Alert = $false }
    if (-not $script:CodexStateDir) { return $r }
    $sig = Get-SessionSignature -Path $script:CodexStateDir
    if ($sig -eq $script:CodexSignature -and $Now -lt $script:NextCodexCheck) { return $r }
    $sessions = Read-CodexSessions -Dir $script:CodexStateDir -Now $Now -IsAlive {
        param($HostPid, $HostStart)
        Test-CodexHostAlive -HostPid $HostPid -HostStart $HostStart
    }
    # If records were deleted while reading, the signature changes the next time and they are read once more (which does no harm)
    $script:CodexSignature = $sig
    $script:NextCodexCheck = $Now.AddSeconds($FallbackSec)
    $r.Alert = Update-CodexState -Sessions $sessions -Now $Now -HoldApproval:(Test-CodexHoldReady $Now)
    $r.Changed = $true
    return $r
}

function Get-CodexHooksPath { return Join-Path (Get-AndonCodexHome) 'hooks.json' }

function Set-CodexHooksEnabled {
    <# "Show Codex sessions" in the tray menu. Adds andon's hooks to ~/.codex/hooks.json ($Enabled) or removes them (D-110).
       After adding them, explains that the hooks have to be trusted and VS Code has to be restarted. After removing them, also deletes the records of the hooks
       and removes the Codex sessions from the list. Throws, for example, if hooks.json cannot be read #>
    param([bool]$Enabled, [switch]$MissingOnly)
    # Removing them moves other hooks (of other apps) after andon's hook forward, and Codex asks to trust them again (D-116).
    # In that case, ask before removing
    $shifted = @()
    if (-not $Enabled) {
        $shifted = @(Get-AndonCodexHooksShifted (Read-AndonCodexHooksFile -Path (Get-CodexHooksPath)))
        if ($shifted.Count -gt 0) {
            $ask = Get-AndonText 'codex.shiftedAsk' ($shifted -join (Get-AndonText 'list.separator'))
            if (-not (Confirm-AndonAction -Text $ask -DefaultNo)) { return }
        }
    }
    Set-AndonCodexHooks -Enabled $Enabled -Path (Get-CodexHooksPath) -Command (Get-AndonCodexHookCommand -ScriptPath $script:CodexHookScript) -MissingOnly:$MissingOnly
    if ($Enabled) {
        Show-AndonMessage -Text (Get-AndonText 'codex.added' (Get-CodexHooksPath))
        return
    }
    if ($script:CodexStateDir -and [IO.Directory]::Exists($script:CodexStateDir)) {
        foreach ($f in [IO.Directory]::GetFiles($script:CodexStateDir, '*.json')) { try { [IO.File]::Delete($f) } catch { } }
    }
    if (Clear-CodexState) { Update-ListView }
    if ($shifted.Count -gt 0) {
        Show-AndonMessage -Text (Get-AndonText 'codex.removedShifted' ($shifted -join (Get-AndonText 'list.separator')))
    }
}

function Get-ClaudeSettingsPath { return Join-Path (Get-AndonClaudeHome) 'settings.json' }

function Set-ClaudeCompactHookEnabled {
    <# "Don't count Claude's compaction as finished" in the tray menu. Adds andon's hooks (which run before and after a compaction)
       to Claude Code's settings.json ($Enabled) or removes them (D-257, D-258). Before adding them, shows what will be written and asks. After removing them, also deletes the records of the hooks.
       Throws, for example, if settings.json cannot be read #>
    param([bool]$Enabled)
    $path = Get-ClaudeSettingsPath
    if ($Enabled) {
        if (-not (Confirm-AndonAction -Text (Get-AndonText 'claude.compactAsk' $path, $script:ClaudeStateDir))) { return }
        Set-AndonClaudeHooks -Enabled $true -Path $path -ScriptPath $script:ClaudeHookScript
        return
    }
    Set-AndonClaudeHooks -Enabled $false -Path $path
    if ($script:ClaudeStateDir -and [IO.Directory]::Exists($script:ClaudeStateDir)) {
        foreach ($f in [IO.Directory]::GetFiles($script:ClaudeStateDir, '*.json')) { try { [IO.File]::Delete($f) } catch { } }
    }
}

function Invoke-Alert {
    <# Announces the sessions that started waiting or finished at $Now by flashing and with a notification. Does nothing if andon is in front.
       If Claude and Codex both announce something in the same round, the later notification replaces the earlier one and contains the sessions of both.
       Sessions whose group ($script:LocalMode, $script:OrcaMode) is "Hide" neither flash nor notify. Those of "Show without notifying"
       flash, but are not in the notification (D-137, D-156, D-158). The groups have been found when the list was made (Update-SessionGroups) #>
    param([datetime]$Now)
    if ($form.ContainsFocus) { return }
    try { [void](Update-SessionGroups -State $script:State -CodeProcessName $script:CodeProcessName) } catch { }
    $visible = @($script:State.Values | Where-Object { Test-SessionVisible $_ -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode })
    $hits = @($visible | Where-Object { $_.AlertAt -eq $Now -and (Get-Rank $_) -le 1 })
    if ($hits.Count -eq 0) { return }
    # Look up the windows only for flashing (while andon is shown)
    if ($form.Visible) {
        $windows = $null
        try { $windows = Get-AlertWindows -Hits $hits } catch { $windows = $null }
        Start-Flash -Hits $hits -Windows $windows
    }
    Update-CodexNames -Entries $visible
    $quiet = Get-QuietKeys -Entries $hits -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode
    $notice = Get-AlertNotice -Entries $hits -Now $Now -Quiet $quiet
    if ($notice) {
        # A click on the notification opens this session. It is enough to remember the latest one,
        # because Windows replaces a notification of the same icon with the new one, and keeps only the latest in the notification center
        $script:NoticeKey = $notice.Key
        $script:NoticeUpdate = $false
        $tray.ShowBalloonTip(10000, $notice.Title, $notice.Text, [System.Windows.Forms.ToolTipIcon]::None)
    }
}

$script:CodeProcessName = 'Code'
if ($script:CodeExe) { $script:CodeProcessName = [IO.Path]::GetFileNameWithoutExtension($script:CodeExe) }
$script:FlashKeys = @{}   # The sessions that caused the flashing -> how to recognize their window (Get-FlashMark)
$script:SeenMarks = @{}   # The sessions that are still being announced -> how to recognize their window (Get-FlashMark). Update-SeenByForeground

function Get-ForegroundCodeTitle {
    <# The title of the foreground window if it is VS Code, or $null #>
    $hwnd = [AndonWindow]::GetForegroundWindow()
    if ($hwnd -eq [IntPtr]::Zero) { return $null }
    try {
        $p = Get-Process -Id ([AndonWindow]::GetProcessId($hwnd)) -ErrorAction Stop
        $name = $p.ProcessName
        $p.Dispose()
    }
    catch { return $null }
    if ($name -ine $script:CodeProcessName) { return $null }
    return [AndonWindow]::GetTitle($hwnd)
}

function Get-AlertWindows {
    <# For the sessions that started waiting or finished ($Hits): key -> the window that shows the session (the result of Find-SessionWindow,
       or $null if it is unknown). Used to decide when to stop flashing.
       Looks up the processes and windows once to find the terminal windows. If that fails, all are $null (they are recognized by the title of VS Code) #>
    param([object[]]$Hits)
    $map = @{}
    $procs = $null
    $wins = $null
    $apps = $null
    try {
        $procs = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, CreationDate, Name -ErrorAction Stop)
        $wins = @(Get-ConsoleWindowList)
    }
    catch { $procs = $null }
    # Even if Orca's windows cannot be looked up, recognize the other terminal sessions (only Orca sessions go by the title of VS Code)
    try { $apps = @(Get-OrcaWindowList) } catch { $apps = @() }
    foreach ($e in $Hits) {
        $window = $null
        if (Test-OrcaKey ([string]$e.Key)) {
            # Recognize a remote Orca session by the window of Orca on this PC, if there is one
            $app = @($apps) | Select-Object -First 1
            if ($app) { $window = [pscustomobject]@{ Handle = [long]$app.Handle; IsCode = $false; OrcaPath = [string]$app.Path } }
        }
        elseif ($null -ne $procs) {
            $window = Find-SessionWindow -Entry $e -CodeProcessName $script:CodeProcessName -Processes $procs -Windows $wins -AppWindows $apps
        }
        $map[[string]$e.Key] = $window
    }
    return $map
}

function Start-Flash {
    <# Flashes andon's window for the sessions that started waiting or finished ($Hits). $Windows is the result of Get-AlertWindows.
       Does not flash if the window of the session (a VS Code window, or a terminal window outside VS Code) is already in front #>
    param([object[]]$Hits, [hashtable]$Windows)
    if (@($Hits).Count -eq 0) { return }
    try {
        if ($null -eq $Windows) { throw (Get-AndonText 'error.windows') }
        $keys = @{}
        foreach ($e in $Hits) {
            $keys[$e.Key] = Get-FlashMark -Entry $e -SessionWindow $Windows[[string]$e.Key]
            $script:SeenMarks[[string]$e.Key] = $keys[$e.Key]   # Also used for watching whether a session was seen (Update-SeenByForeground)
        }
        $keys = Get-PendingFlashKeys -FlashKeys $keys -State $script:State -ForegroundTitle (Get-ForegroundCodeTitle) `
            -ForegroundWindow ([AndonWindow]::GetForegroundWindow().ToInt64()) -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode
        if ($keys.Count -eq 0) { return }
        foreach ($k in $keys.Keys) { $script:FlashKeys[$k] = $keys[$k] }
    }
    catch { }   # Flash even if it cannot be looked up (the flashing then stops only when andon comes to the front)
    [AndonNative]::Flash($form.Handle)
}

function Update-Flash {
    <# Stops the flashing when there is no reason left for any of the sessions that caused it: the window of the session came to the front,
       it is no longer waiting or finished, it has ended, or its group was set to "Hide" #>
    if ($script:FlashKeys.Count -eq 0) { return }
    if ($form.ContainsFocus) { $script:FlashKeys = @{}; return }   # When andon comes to the front, Windows stops the flashing
    try {
        $script:FlashKeys = Get-PendingFlashKeys -FlashKeys $script:FlashKeys -State $script:State -ForegroundTitle (Get-ForegroundCodeTitle) `
            -ForegroundWindow ([AndonWindow]::GetForegroundWindow().ToInt64()) -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode
        if ($script:FlashKeys.Count -eq 0) { [AndonWindow]::StopFlash($form.Handle) }
    }
    catch { $script:FlashKeys = @{} }   # If it cannot be looked up, go on flashing until andon comes to the front
}

function Update-SeenByForeground {
    <# If the user brought the window of an announced session (waiting, an error, or finished) to the front and used it, marks the session as seen
       (a finished one becomes idle, and a wait or an error is shown as seen. D-251, D-253). $true if any was marked.
       It looks only at the foreground window and the time of the last keyboard or mouse input, not at what the input was.
       How to recognize the window is looked up once for each session and remembered (when there is input after the session was announced).
       Does nothing while andon is in front #>
    param([datetime]$Now)
    $pending = @{}
    foreach ($e in @($script:State.Values)) {
        if ((Test-EntryPending $e) -and (Test-SessionVisible $e -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode)) { $pending[[string]$e.Key] = $e }
    }
    foreach ($k in @($script:SeenMarks.Keys)) { if (-not $pending.ContainsKey($k)) { $script:SeenMarks.Remove($k) } }
    if ($pending.Count -eq 0 -or $form.ContainsFocus) { return $false }
    $idle = [AndonWindow]::GetIdleMilliseconds()
    if ($idle -lt 0) { return $false }
    $lastInput = $Now.AddMilliseconds(-$idle)
    $hwnd = [AndonWindow]::GetForegroundWindow()
    if ($hwnd -eq [IntPtr]::Zero) { return $false }
    # Look up the windows only of sessions with input after they were announced (so processes are not looked up while the user is away)
    $need = @($pending.Values | Where-Object {
            $at = $_.AlertAt
            if (-not $at) { $at = $_.Since }
            $at -and $lastInput -gt $at -and -not $script:SeenMarks.ContainsKey([string]$_.Key)
        })
    if ($need.Count -gt 0) {
        $windows = Get-AlertWindows -Hits $need
        foreach ($e in $need) { $script:SeenMarks[[string]$e.Key] = Get-FlashMark -Entry $e -SessionWindow $windows[[string]$e.Key] }
    }
    $seen = @(Get-SeenKeys -Marks $script:SeenMarks -State $script:State -ForegroundTitle (Get-ForegroundCodeTitle) `
            -ForegroundWindow $hwnd.ToInt64() -LastInput $lastInput -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode)
    foreach ($k in $seen) {
        Set-EntrySeen -Entry $script:State[$k]
        $script:SeenMarks.Remove($k)
    }
    return $seen.Count -gt 0
}

[void][AndonNative]::SetProcessDPIAware()
[System.Windows.Forms.Application]::EnableVisualStyles()

$form = New-Object System.Windows.Forms.Form
$form.Text = 'andon'
$form.Font = New-Object System.Drawing.Font('Yu Gothic UI', 9)
$form.TopMost = $true
$form.StartPosition = 'Manual'
$g = $form.CreateGraphics()
$scale = $g.DpiX / 96
$g.Dispose()
# Restore the remembered position and size, or use the bottom right of the primary screen. If it is off the screen, move it into the nearest one
$script:SettingsKey = Get-AndonSettingsKey
$script:Settings = Read-AndonSettings -Key $script:SettingsKey
# The language: the user's choice in the tray menu, or the display language of Windows. Decided before any text is made
$script:LanguageChoice = 'System'
if ($script:Settings.Language) { $script:LanguageChoice = $script:Settings.Language }
$script:WindowsLanguage = Get-WindowsUILanguage
$script:AndonLanguage = Resolve-AndonLanguage -Choice $script:LanguageChoice -WindowsLanguage $script:WindowsLanguage
# Menu items, buttons and columns with a fixed text, so that Update-AndonLanguage can write them again
$script:TextTargets = New-Object System.Collections.ArrayList

function Set-FixedText {
    <# Gives $Target (anything with a Text property) the text for $Key, now and whenever the language changes #>
    param($Target, [string]$Key)
    $Target.Text = Get-AndonText $Key
    [void]$script:TextTargets.Add([pscustomobject]@{ Target = $Target; Key = $Key })
}

function New-TextMenuItem {
    param([string]$Key)
    $mi = New-Object System.Windows.Forms.ToolStripMenuItem
    Set-FixedText $mi $Key
    return $mi
}

$script:Vertical = Test-VerticalLayout $script:Settings
$defaultSize = Get-DefaultClientSize -Vertical $script:Vertical
$form.ClientSize = New-Object System.Drawing.Size([int]($defaultSize.Width * $scale), [int]($defaultSize.Height * $scale))
$script:UseDaemon = $script:Settings.UseDaemon -and $script:CodexHookLoaded
$script:NextDaemonTry = [datetime]::MinValue
$script:DaemonConnection = $null
$screens = @([System.Windows.Forms.Screen]::AllScreens | Sort-Object { -not $_.Primary } | ForEach-Object {
        $area = $_.WorkingArea
        [pscustomobject]@{ Left = $area.Left; Top = $area.Top; Width = $area.Width; Height = $area.Height }
    })
$placement = Get-WindowPlacement -Saved $script:Settings -Screens $screens -DefaultWidth $form.Width -DefaultHeight $form.Height
$form.Bounds = New-Object System.Drawing.Rectangle($placement.Left, $placement.Top, $placement.Width, $placement.Height)
$boldFont = New-Object System.Drawing.Font($form.Font, [System.Drawing.FontStyle]::Bold)
# Not on the taskbar. The icon in the notification area (system tray) shows the state
$form.ShowInTaskbar = $false

function New-StateIcon {
    <# The round icon that shows the state. One for each state is made at the start, and they are swapped when the state changes #>
    param([System.Drawing.Color]$Color)
    $size = [System.Windows.Forms.SystemInformation]::SmallIconSize.Width
    $bmp = New-Object System.Drawing.Bitmap($size, $size)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $margin = [Math]::Max(1, [int]($size / 16))
    $d = $size - 2 * $margin - 1
    $brush = New-Object System.Drawing.SolidBrush($Color)
    $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(140, 0, 0, 0), [float][Math]::Max(1, $size / 16))
    $g.FillEllipse($brush, $margin, $margin, $d, $d)
    $g.DrawEllipse($pen, $margin, $margin, $d, $d)
    $pen.Dispose(); $brush.Dispose(); $g.Dispose()
    $icon = [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
    $bmp.Dispose()
    return $icon
}
$script:Icons = @{
    waiting = New-StateIcon ([System.Drawing.Color]::FromArgb(220, 40, 40))
    done    = New-StateIcon ([System.Drawing.Color]::FromArgb(240, 180, 0))
    busy    = New-StateIcon ([System.Drawing.Color]::FromArgb(40, 200, 60))
    none    = New-StateIcon ([System.Drawing.Color]::FromArgb(150, 150, 150))
}
$form.Icon = $script:Icons['none']
# The app's own icon is a stack light, and the tray shows the color of the state. Without the image, it works with the previous icon.
$script:AppIcon = $null
try {
    $script:AppIcon = New-Object System.Drawing.Icon((Join-Path $PSScriptRoot 'andon.ico'), [System.Windows.Forms.SystemInformation]::SmallIconSize)
    $form.Icon = $script:AppIcon
}
catch { }

$tray = New-Object System.Windows.Forms.NotifyIcon
$tray.Icon = $script:Icons['none']
$tray.Text = 'andon'
$trayMenu = New-Object System.Windows.Forms.ContextMenuStrip
# Show the version, so that it is clear which one is installed on which PC
$miVersion = $trayMenu.Items.Add("andon $script:AndonVersion")
$miVersion.Enabled = $false
# Shown only when a new version was found
$miUpdate = $trayMenu.Items.Add('')   # Set-UpdateAction writes the text
$miUpdate.Visible = $false
[void]$trayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miShow = New-TextMenuItem 'menu.show'
[void]$trayMenu.Items.Add($miShow)
$miTrayRead = New-TextMenuItem 'menu.markAllRead'
[void]$trayMenu.Items.Add($miTrayRead)
[void]$trayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miView = New-TextMenuItem 'menu.view'
[void]$trayMenu.Items.Add($miView)
$miUsage = New-TextMenuItem 'menu.usage'
[void]$trayMenu.Items.Add($miUsage)
$miSessions = New-TextMenuItem 'menu.sessions'
[void]$trayMenu.Items.Add($miSessions)
$miAgents = New-TextMenuItem 'menu.agents'
[void]$trayMenu.Items.Add($miAgents)
# Start at sign-in is shown only when andon is installed.
$miLogon = New-TextMenuItem 'menu.logon'
# Adds andon's hooks to Codex or removes them (D-110). Not shown without the hook script. Gray if Codex is not used
$miCompact = New-TextMenuItem 'menu.compact'
$miCompact.Visible = $script:ClaudeHookLoaded
$miCodex = New-TextMenuItem 'menu.codex'
$miRepair = New-Object System.Windows.Forms.ToolStripMenuItem   # the text is written when the menu opens
$miDiagnostics = New-TextMenuItem 'menu.codexCheck'
$miDiagnostics.Visible = $script:CodexHookLoaded
$miDaemon = New-TextMenuItem 'menu.daemon'
$miDaemon.Visible = $script:CodexHookLoaded
$miDaemon.Checked = $script:UseDaemon
# Shows the usage limits (5-hour, weekly and so on) at the bottom of the window (D-259, D-260). Cannot be chosen without both claude and codex (checked when the menu opens)
$miLimits = New-TextMenuItem 'menu.limits'
# How to treat each group of sessions (D-156 to D-162). One of three choices, as for the theme. Tag tells which one was clicked.
# "Orca sessions" is shown only while Orca is running, or if it was changed from its first value (show without notifying) (decided when the menu opens)
function New-GroupModeMenu {
    param([string]$Key, [string]$Group)
    $parent = New-TextMenuItem $Key
    foreach ($choice in @(@{ Key = 'menu.modeNotify'; Mode = $script:ModeNotify }, @{ Key = 'menu.modeShow'; Mode = $script:ModeShow },
            @{ Key = 'menu.modeHide'; Mode = $script:ModeHide })) {
        $mi = New-TextMenuItem $choice.Key
        $mi.Tag = [pscustomobject]@{ Group = $Group; Mode = [int]$choice.Mode }
        [void]$parent.DropDownItems.Add($mi)
    }
    return $parent
}
$miLocalSessions = New-GroupModeMenu -Key 'menu.localSessions' -Group 'local'
$miOrcaSessions = New-GroupModeMenu -Key 'menu.orcaSessions' -Group 'orca'
# Shows sessions on paired Orca servers (D-141). The names of the servers are listed below it (read when it opens)
$miOrcaRemote = New-TextMenuItem 'menu.orcaRemote'
[void]$miOrcaRemote.DropDownItems.Add((New-TextMenuItem 'menu.loading'))
# Shows a session whose reply has ended and where only a dev server is running as idle after it is seen (D-171, D-172)
$miServerIdle = New-TextMenuItem 'menu.serverIdle'
# Shows the state on an external device (such as a small screen connected with USB). andon writes the state to a local file, and the bridge sends it to the device
$miDevice = New-TextMenuItem 'menu.device'
$miTheme = New-TextMenuItem 'menu.theme'
$miThemeItems = @()
foreach ($choice in @(@{ Key = 'menu.themeLight'; Name = 'Light' }, @{ Key = 'menu.themeDark'; Name = 'Dark' }, @{ Key = 'menu.matchWindows'; Name = 'System' })) {
    $mi = New-TextMenuItem $choice.Key
    $mi.Tag = $choice.Name   # Tag tells which one was clicked
    [void]$miTheme.DropDownItems.Add($mi)
    $miThemeItems += $mi
}
$miHorizontal = New-TextMenuItem 'menu.horizontal'
# The names of the languages are written in the languages themselves
$miLanguage = New-TextMenuItem 'menu.language'
$miLanguageItems = @((New-TextMenuItem 'menu.matchWindows'), (New-Object System.Windows.Forms.ToolStripMenuItem('日本語')), (New-Object System.Windows.Forms.ToolStripMenuItem('English')))
for ($i = 0; $i -lt $miLanguageItems.Count; $i++) {
    $miLanguageItems[$i].Tag = $script:AndonLanguageChoices[$i]
    [void]$miLanguage.DropDownItems.Add($miLanguageItems[$i])
}
[void]$miView.DropDownItems.Add($miTheme)
[void]$miView.DropDownItems.Add($miLanguage)
[void]$miView.DropDownItems.Add($miHorizontal)
$miFolderOnly = New-TextMenuItem 'menu.folderOnly'
[void]$miView.DropDownItems.Add($miFolderOnly)
$miFolderOnly.CheckOnClick = $true
$miFolderOnly.Checked = $true
[void]$miUsage.DropDownItems.Add($miLimits)
$miRemaining = New-TextMenuItem 'menu.remaining'
[void]$miUsage.DropDownItems.Add($miRemaining)
$miRemaining.CheckOnClick = $true
[void]$miSessions.DropDownItems.Add($miLocalSessions)
[void]$miSessions.DropDownItems.Add($miOrcaSessions)
[void]$miSessions.DropDownItems.Add($miOrcaRemote)
[void]$miSessions.DropDownItems.Add($miServerIdle)
[void]$miAgents.DropDownItems.Add($miCompact)
[void]$miAgents.DropDownItems.Add($miCodex)
[void]$miAgents.DropDownItems.Add($miDaemon)
[void]$miAgents.DropDownItems.Add($miDiagnostics)
[void]$miAgents.DropDownItems.Add($miRepair)
$miAgents.Visible = $script:ClaudeHookLoaded -or $script:CodexHookLoaded
[void]$trayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
[void]$trayMenu.Items.Add($miDevice)
[void]$trayMenu.Items.Add($miLogon)
[void]$trayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miExit = New-TextMenuItem 'menu.exit'
[void]$trayMenu.Items.Add($miExit)
$script:LogonLayout = Get-LogonStartupLayout
$script:ScriptDir = $PSScriptRoot   # Do not rely on $PSScriptRoot in events
$tray.ContextMenuStrip = $trayMenu
$script:Exiting = $false
$script:NoticeKey = $null
$script:NoticeUpdate = $false   # Whether the last notification was about a new version (a click then asks whether to update)
# How to treat the groups of sessions. Terminal sessions are shown and notified by default. Orca sessions are shown without notifying by default (Orca sends its own
# notifications. D-140), but if the option of 0.3.2 to notify of Orca sessions was on, they are shown and notified (Get-SessionModes)
$sessionModes = Get-SessionModes $script:Settings
$script:LocalMode = $sessionModes.Local
$script:OrcaMode = $sessionModes.Orca
$script:OrcaRemoteIds = @($script:Settings.OrcaRemote)   # The selected Orca servers. None by default
# "Treat dev servers as idle" (D-171, D-172). On by default. If the type for recognizing them cannot be made, they are not recognized (and stay "Shell running")
$script:ServerIdle = $script:Settings.ServerIdle -ne $false
$script:DeviceExport = $script:Settings.DeviceExport -eq $true   # Whether to show the state on external devices (off by default)
$script:DeviceBridge = New-DeviceBridgeState   # The state of the bridge. The timer starts and stops it to match the value above
Remove-AndonDeviceState   # At the start, delete what remains from the last time (if andon crashed, or a reader had the file open). If the option is on, the first list writes it again
$script:ShellProbeReady = $false
try { Initialize-ShellProbeType; $script:ShellProbeReady = $true } catch { $script:ShellProbeReady = $false }

$lv = New-Object System.Windows.Forms.ListView
$lv.Dock = 'Fill'
$lv.View = 'Details'
$lv.FullRowSelect = $true
$lv.MultiSelect = $false
$lv.HideSelection = $true
$lv.Activation = 'OneClick'
foreach ($column in @(@{ Key = 'column.status'; Width = (Get-StatusColumnWidth) }, @{ Key = 'column.elapsed'; Width = 70 },
        @{ Key = 'column.session'; Width = 170 }, @{ Key = 'column.folder'; Width = 300 })) {
    Set-FixedText $lv.Columns.Add('', [int]($column.Width * $scale)) $column.Key
}

# The list of the vertical layout (D-78, D-79). A list with one column and no header, with rows as high as 3 lines, drawn by andon (Show-VerticalItem).
# It is separate from the list of the table layout, and the one to show is swapped (the height of the rows can only be undone by making the list again)
$lvV = New-Object System.Windows.Forms.ListView
$lvV.Dock = 'Fill'
$lvV.View = 'Details'
$lvV.HeaderStyle = 'None'
$lvV.FullRowSelect = $true
$lvV.MultiSelect = $false
$lvV.HideSelection = $true
$lvV.Activation = 'OneClick'
$lvV.OwnerDraw = $true
# When a row is drawn again, such as the one under the mouse, it is first cleared with the background color, so it flickers. Draw off the screen and show it at once (double buffering).
# ListView passes DoubleBuffered to the list as LVS_EX_DOUBLEBUFFER, but it cannot be set from outside, so set it with reflection.
# If that fails, it only flickers a little, so go on
try { $lvV.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance, NonPublic').SetValue($lvV, $true, $null) }
catch { }
[void]$lvV.Columns.Add('', [int](300 * $scale))   # The width is adjusted to that of the list (Update-VerticalColumn)
$script:VerticalLine = [Math]::Max([System.Windows.Forms.TextRenderer]::MeasureText('漢Ag', $form.Font).Height,
    [System.Windows.Forms.TextRenderer]::MeasureText('漢Ag', $boldFont).Height)
$script:VerticalPadding = [int](3 * $scale)
$script:VerticalGap = [int](8 * $scale)   # Between the state and the elapsed time in the top line
$script:VerticalHot = -1                  # The number of the row under the mouse, or -1
# The rows become as high as the images in the list of small images. The images are not drawn (they can be up to 256 high)
$verticalRowImages = New-Object System.Windows.Forms.ImageList
$verticalRowImages.ImageSize = New-Object System.Drawing.Size(1, [Math]::Min(256, (Get-VerticalRowHeight -LineHeight $script:VerticalLine -Padding $script:VerticalPadding)))
$lvV.SmallImageList = $verticalRowImages
$lv.Visible = -not $script:Vertical
$lvV.Visible = $script:Vertical

$panel = New-Object System.Windows.Forms.FlowLayoutPanel
$panel.Dock = 'Top'
$panel.AutoSize = $true
$panel.WrapContents = $false
$chkTop = New-Object System.Windows.Forms.CheckBox
Set-FixedText $chkTop 'window.alwaysOnTop'
$chkTop.Checked = $true
# Restore the remembered "On top". The handler that saves a change is added later, so nothing is saved here
if ($null -ne $script:Settings.TopMost) {
    $chkTop.Checked = $script:Settings.TopMost
    $form.TopMost = $script:Settings.TopMost
}
$chkTop.Appearance = 'Button'
$chkTop.TextAlign = 'MiddleRight'
$chkTop.Add_Paint({
        param($source, $e)
        $g = $e.Graphics
        $saved = $g.Save()
        $pen = [Drawing.Pen]::new($source.ForeColor, 1.5)
        try {
            $g.SmoothingMode = 'AntiAlias'
            $g.TranslateTransform(11 * $scale, $source.Height / 2)
            $g.ScaleTransform($scale, $scale)
            if (-not $source.Checked) { $g.RotateTransform(40) }
            $g.DrawLine($pen, -3, -6, 3, -6)
            $g.DrawLine($pen, -2, -6, -2, -1)
            $g.DrawLine($pen, 2, -6, 2, -1)
            $g.DrawLine($pen, -2, -1, -4, 1)
            $g.DrawLine($pen, 2, -1, 4, 1)
            $g.DrawLine($pen, -4, 1, 4, 1)
            $g.DrawLine($pen, 0, 1, 0, 6)
        }
        finally { $pen.Dispose(); $g.Restore($saved) }
    })
$btnRead = New-Object System.Windows.Forms.Button
Set-FixedText $btnRead 'window.markAllRead'
foreach ($action in $chkTop, $btnRead) {
    $action.FlatStyle = 'Flat'
    $action.FlatAppearance.BorderSize = 0
    $leftGap = if ($action -eq $chkTop) { 7 } else { 4 }
    $action.Margin = [Windows.Forms.Padding]::new([int]($leftGap * $scale), [int](3 * $scale), [int](4 * $scale), [int](3 * $scale))
    $action.Height = $script:VerticalLine + [int](10 * $scale)
}

function Update-ActionWidths {
    <# The widths of the two buttons at the top follow their texts. $chkTop also has an icon #>
    foreach ($action in $chkTop, $btnRead) {
        $extra = if ($action -eq $chkTop) { 24 } else { 12 }
        $action.Width = [Windows.Forms.TextRenderer]::MeasureText($action.Text, $form.Font).Width + [int]($extra * $scale)
    }
}
Update-ActionWidths
$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.AutoSize = $true
$lblStatus.Margin = [Windows.Forms.Padding]::new([int](7 * $scale), [int](8 * $scale), [int](7 * $scale), 0)
$lblStatus.ForeColor = [System.Drawing.Color]::DimGray
$script:StatusLine = $null   # what $lblStatus shows: a key of andon-text.ps1 and its value

function Set-StatusLine {
    param([string]$Key, $Value = $null)
    # Without the texts, the window shows keys such as status.busy. Say why, in the place that is always visible
    if (-not $script:TextLoaded) { $lblStatus.Text = 'andon-text.ps1 not found'; return }
    $script:StatusLine = @($Key, $Value)
    $lblStatus.Text = Get-AndonText $Key $Value
}
$panel.Controls.AddRange(@($chkTop, $btnRead, $lblStatus))

# One line at the bottom, only while there is a new version. A click opens the same dialog as the notification and the item in the tray menu (D-233).
# The line at the top does not wrap, and its right end is cut off in the narrow vertical layout, so this is at the bottom
$btnUpdate = New-Object System.Windows.Forms.Button
$btnUpdate.Dock = 'Bottom'
$btnUpdate.AutoSize = $true
$btnUpdate.AutoEllipsis = $true
$btnUpdate.Visible = $false

# The lines for the usage limits (D-259, D-260). At the bottom, above the update button. They take no space if the option is off.
# Each limit has its own color, so andon draws them (Show-LimitRows). The arrangement and the height are decided before drawing (Update-LimitLayout)
$script:LimitStates = @()
$script:LimitLayout = $null
$script:LimitTextFlags = [System.Windows.Forms.TextFormatFlags]'SingleLine, NoPrefix, VerticalCenter'
$script:LimitPadding = [int](3 * $scale)
$script:LimitLine = $script:VerticalLine + [int](2 * $scale)
$limitPanel = New-Object System.Windows.Forms.Panel
$limitPanel.Dock = 'Bottom'
$limitPanel.Visible = $false
try { $limitPanel.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance, NonPublic').SetValue($limitPanel, $true, $null) }
catch { }   # If that fails, it only flickers a little

# Add Fill first, and Top and Bottom later (what is added later is placed first). Of the two lists, only the one that is shown takes space
$form.Controls.Add($lv)
$form.Controls.Add($lvV)
$summaryPanel = New-Object System.Windows.Forms.Panel
$summaryPanel.Dock = 'Top'
$summaryPanel.Height = 2 * $script:VerticalLine
$summaryPanel.Visible = $script:Vertical
$approvalLabel = New-Object System.Windows.Forms.Label
$doneLabel = New-Object System.Windows.Forms.Label
$counterFont = [Drawing.Font]::new($form.Font.FontFamily, 11, [Drawing.FontStyle]::Bold)
foreach ($counter in $approvalLabel, $doneLabel) {
    $counter.Font = $counterFont
    $counter.TextAlign = 'MiddleCenter'
    $summaryPanel.Controls.Add($counter)
}
$approvalLabel.Dock = 'Left'
$divider = [Windows.Forms.Panel]::new()
$divider.Width = [Math]::Max(1, [int]$scale)
$divider.Dock = 'Left'
$summaryPanel.Controls.Add($divider)
$divider.BringToFront()
$doneLabel.Dock = 'Fill'
$doneLabel.BringToFront()
function Update-CounterLayout {
    <# Divides the width between the two counters. Called when the width or the numbers change #>
    $widths = foreach ($counter in $approvalLabel, $doneLabel) { [System.Windows.Forms.TextRenderer]::MeasureText($counter.Text, $counter.Font).Width }
    $approvalLabel.Width = Get-CounterSplit -Width $summaryPanel.ClientSize.Width -Left $widths[0] -Right ($widths[1] + $divider.Width)
}
$summaryPanel.Add_Resize({ Update-CounterLayout })
$form.Controls.Add($summaryPanel)
$form.Controls.Add($panel)
$form.Controls.Add($limitPanel)
$form.Controls.Add($btnUpdate)

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$miOpen = New-TextMenuItem 'row.open'
[void]$menu.Items.Add($miOpen)
$miRead = New-TextMenuItem 'row.markRead'
[void]$menu.Items.Add($miRead)
# Ignores a session until it is undone or the session ends (gray at the bottom, not counted for the icon color and the counts, and no notifications. D-252, D-256)
$miIgnore = New-TextMenuItem 'row.ignore'
[void]$menu.Items.Add($miIgnore)
# Chooses for one session with only background shells whether to show it as idle after it is seen (D-172)
$miShellIdle = New-TextMenuItem 'row.showIdle'
[void]$menu.Items.Add($miShellIdle)
$lv.ContextMenuStrip = $menu
$lvV.ContextMenuStrip = $menu

# ---------------------------------------------------------------------------
# Painting the theme. Light keeps the default look of Windows. Dark is painted with the palette (Get-ThemePalette)
# ---------------------------------------------------------------------------

$script:PersonalizeKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
$script:ThemeChoice = 'System'
if ($script:Settings.Theme) { $script:ThemeChoice = $script:Settings.Theme }
$script:Palette = Get-ThemePalette -Theme 'Light'   # Decided again in Update-AndonTheme
$script:ThemeApplied = $false
$script:DarkMenuRenderer = $null
$script:DarkMenuFailed = $false
$script:NextThemeCheck = Get-Date

function Get-AccentColor {
    param([string]$Kind)
    $dark = $script:Palette.Name -eq 'Dark'
    $hex = switch ($Kind) {
        'approval' { if ($dark) { '#FF897F' } else { '#AA2222' } }
        'done'     { if ($dark) { '#FFDD58' } else { '#775500' } }
        'seenApproval' { if ($dark) { '#DF9999' } else { '#934545' } }
        'busy'     { if ($dark) { '#81DB91' } else { '#14753C' } }
        'Claude'   { if ($dark) { '#FFC09C' } else { '#94431A' } }
        'Codex'    { if ($dark) { '#9DD9FF' } else { '#126392' } }
        default    { if ($dark) { '#B2B6BE' } else { '#555962' } }
    }
    return [Drawing.ColorTranslator]::FromHtml($hex)
}

function ConvertTo-ThemeColor {
    param([int[]]$Rgb)
    return [System.Drawing.Color]::FromArgb($Rgb[0], $Rgb[1], $Rgb[2])
}

function Set-ThemeColors {
    <# Paints the background and text colors. $null goes back to the defaults of Windows #>
    param($Control, [int[]]$Back, [int[]]$Fore)
    if ($Back) { $Control.BackColor = ConvertTo-ThemeColor $Back } else { $Control.ResetBackColor() }
    if ($Fore) { $Control.ForeColor = ConvertTo-ThemeColor $Fore } else { $Control.ResetForeColor() }
}

function Set-ThemeButton {
    <# Paints a button. In dark, it becomes a flat button (a standard Windows button is drawn light even if its background color is changed) #>
    param($Button, $Palette)
    if ($Palette.Button) {
        $Button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $Button.BackColor = ConvertTo-ThemeColor $Palette.Button
        $Button.ForeColor = ConvertTo-ThemeColor $Palette.Text
        $Button.FlatAppearance.BorderColor = ConvertTo-ThemeColor $Palette.ButtonBorder
        $Button.FlatAppearance.MouseOverBackColor = ConvertTo-ThemeColor $Palette.ButtonHover
        $Button.FlatAppearance.MouseDownBackColor = ConvertTo-ThemeColor $Palette.ButtonBorder
    }
    else {
        $Button.FlatStyle = [System.Windows.Forms.FlatStyle]::Standard
        $Button.ResetBackColor()
        $Button.ResetForeColor()
        $Button.UseVisualStyleBackColor = $true
    }
}

function Get-DarkMenuRenderer {
    <# What draws dark menus. Compiled when it is used for the first time. $null if that fails (menus stay light) #>
    if ($script:DarkMenuRenderer) { return $script:DarkMenuRenderer }
    if ($script:DarkMenuFailed) { return $null }
    try {
        if (-not ('AndonMenuRenderer' -as [type])) {
            Add-Type -ReferencedAssemblies (Get-FormsTypeReferences) -ErrorAction Stop -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;
public class AndonMenuColors : ProfessionalColorTable {
    private readonly Color back, selected, border;
    public AndonMenuColors(Color back, Color selected, Color border) { this.back = back; this.selected = selected; this.border = border; UseSystemColors = false; }
    public override Color ToolStripDropDownBackground { get { return back; } }
    public override Color ImageMarginGradientBegin { get { return back; } }
    public override Color ImageMarginGradientMiddle { get { return back; } }
    public override Color ImageMarginGradientEnd { get { return back; } }
    public override Color MenuBorder { get { return border; } }
    public override Color MenuItemBorder { get { return selected; } }
    public override Color MenuItemSelected { get { return selected; } }
    public override Color MenuItemSelectedGradientBegin { get { return selected; } }
    public override Color MenuItemSelectedGradientEnd { get { return selected; } }
    public override Color MenuItemPressedGradientBegin { get { return selected; } }
    public override Color MenuItemPressedGradientMiddle { get { return selected; } }
    public override Color MenuItemPressedGradientEnd { get { return selected; } }
    public override Color SeparatorDark { get { return border; } }
    public override Color SeparatorLight { get { return border; } }
    public override Color CheckBackground { get { return back; } }
    public override Color CheckSelectedBackground { get { return selected; } }
    public override Color CheckPressedBackground { get { return selected; } }
}
public class AndonMenuRenderer : ToolStripProfessionalRenderer {
    private readonly Color text, disabled;
    public AndonMenuRenderer(AndonMenuColors colors, Color text, Color disabled) : base(colors) { this.text = text; this.disabled = disabled; RoundedEdges = false; }
    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e) { e.TextColor = e.Item.Enabled ? text : disabled; base.OnRenderItemText(e); }
    protected override void OnRenderArrow(ToolStripArrowRenderEventArgs e) { e.ArrowColor = text; base.OnRenderArrow(e); }
    // The default check mark is a black image, which cannot be seen on a dark background. Draw it with a light line
    protected override void OnRenderItemCheck(ToolStripItemImageRenderEventArgs e) {
        Rectangle r = e.ImageRectangle;
        float w = r.Width, h = r.Height;
        PointF[] points = { new PointF(r.Left + w * 0.2f, r.Top + h * 0.52f), new PointF(r.Left + w * 0.42f, r.Top + h * 0.74f), new PointF(r.Left + w * 0.8f, r.Top + h * 0.28f) };
        SmoothingMode saved = e.Graphics.SmoothingMode;
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        using (Pen pen = new Pen(text, Math.Max(1.5f, w / 8f))) { e.Graphics.DrawLines(pen, points); }
        e.Graphics.SmoothingMode = saved;
    }
}
'@
        }
        $p = Get-ThemePalette -Theme 'Dark'
        $colors = New-Object AndonMenuColors((ConvertTo-ThemeColor $p.Menu), (ConvertTo-ThemeColor $p.MenuSelected), (ConvertTo-ThemeColor $p.MenuBorder))
        $script:DarkMenuRenderer = New-Object AndonMenuRenderer($colors, (ConvertTo-ThemeColor $p.MenuText), (ConvertTo-ThemeColor $p.MenuDisabled))
    }
    catch { $script:DarkMenuFailed = $true; return $null }
    return $script:DarkMenuRenderer
}

function Set-DialogTheme {
    <# Paints dialogs, such as the one that asks whether to update, with the current palette (does nothing in light) #>
    param($Dialog, [object[]]$Buttons)
    $p = $script:Palette
    if ($p.Name -ne 'Dark') { return }
    try {
        Set-ThemeColors -Control $Dialog -Back $p.Back -Fore $p.Text
        foreach ($b in $Buttons) { Set-ThemeButton -Button $b -Palette $p }
        [AndonThemeNative]::SetDarkTitleBar($Dialog.Handle, $true)
    }
    catch { }   # The dialog also works if it cannot be painted
}

function Update-AndonTheme {
    <# Decides the palette from the chosen theme and the app mode of Windows, and repaints only if it changed. Always repaints with -Force #>
    param([switch]$Force)
    $name = Resolve-AndonTheme -Choice $script:ThemeChoice -SystemTheme (Get-SystemAppsTheme -Key $script:PersonalizeKey)
    if (-not $Force -and $script:ThemeApplied -and $script:Palette.Name -eq $name) { return }
    $p = Get-ThemePalette -Theme $name
    $script:Palette = $p
    $script:ThemeApplied = $true
    $dark = $name -eq 'Dark'
    Set-ThemeColors -Control $form -Back $p.Back -Fore $p.Text
    Set-ThemeColors -Control $panel -Back $p.Back -Fore $p.Text
    Set-ThemeColors -Control $summaryPanel -Back $p.List -Fore $p.ListText
    $divider.BackColor = ConvertTo-ThemeColor $p.RowLine
    foreach ($action in $chkTop, $btnRead) {
        Set-ThemeColors -Control $action -Back $p.Back -Fore $p.Text
        $action.FlatAppearance.MouseOverBackColor = if ($dark) { [Drawing.Color]::FromArgb(58,62,68) } else { [Drawing.Color]::Gainsboro }
        $action.FlatAppearance.MouseDownBackColor = if ($dark) { [Drawing.Color]::FromArgb(71,77,85) } else { [Drawing.Color]::Silver }
    }
    $chkTop.FlatAppearance.CheckedBackColor = if ($dark) { [Drawing.Color]::FromArgb(39,65,85) } else { [Drawing.Color]::FromArgb(209,233,252) }
    Set-ThemeButton -Button $btnUpdate -Palette $p
    Set-ThemeColors -Control $limitPanel -Back $p.Back -Fore $p.Text
    $limitPanel.Invalidate()
    $lblStatus.ForeColor = ConvertTo-ThemeColor $p.SubText
    Set-ThemeColors -Control $lv -Back $p.List -Fore $p.ListText
    Set-ThemeColors -Control $lvV -Back $p.List -Fore $p.ListText
    # In dark, andon draws the header itself (in light, Windows does). In the vertical layout, andon draws the rows in both themes
    $lv.OwnerDraw = $dark
    try {
        # Darken the scroll bar and the empty space at the right of the header. $null goes back to the default look
        $listTheme = $null
        $headerTheme = $null
        if ($dark) { $listTheme = 'DarkMode_Explorer'; $headerTheme = 'DarkMode_ItemsView' }
        [AndonThemeNative]::SetTheme($lv.Handle, $listTheme)
        [AndonThemeNative]::SetTheme($lvV.Handle, $listTheme)
        $header = [AndonThemeNative]::GetListViewHeader($lv.Handle)
        if ($header -ne [IntPtr]::Zero) { [AndonThemeNative]::SetTheme($header, $headerTheme) }
        [AndonThemeNative]::SetDarkTitleBar($form.Handle, $dark)
    }
    catch { }   # Even if this does not work in an old Windows, the colors are painted
    $renderer = $null
    if ($dark) { $renderer = Get-DarkMenuRenderer }
    foreach ($m in @($trayMenu, $menu, $miView.DropDown, $miUsage.DropDown, $miSessions.DropDown, $miAgents.DropDown,
            $miTheme.DropDown, $miLocalSessions.DropDown, $miOrcaSessions.DropDown, $miOrcaRemote.DropDown)) {
        Set-MenuRenderer -Menu $m -Renderer $renderer   # $null (light, or it could not be compiled) means the default drawing
    }
    Update-ListView
    $lv.Invalidate()
    $lvV.Invalidate()
}

# Draw the header only in dark. Windows draws the rows (Update-ListView sets their colors)
$lv.Add_DrawColumnHeader({
        param($source, $e)
        $p = $script:Palette
        if ($p.Name -ne 'Dark') { $e.DrawDefault = $true; return }
        $back = New-Object System.Drawing.SolidBrush((ConvertTo-ThemeColor $p.Header))
        $line = New-Object System.Drawing.Pen((ConvertTo-ThemeColor $p.HeaderLine))
        try {
            $b = $e.Bounds
            $e.Graphics.FillRectangle($back, $b)
            $e.Graphics.DrawLine($line, $b.Right - 1, $b.Top + 3, $b.Right - 1, $b.Bottom - 4)
            $e.Graphics.DrawLine($line, $b.Left, $b.Bottom - 1, $b.Right, $b.Bottom - 1)
            $pad = [int](6 * $scale)
            $rect = New-Object System.Drawing.Rectangle(($b.Left + $pad), $b.Top, [Math]::Max(0, $b.Width - $pad - 2), $b.Height)
            $flags = [System.Windows.Forms.TextFormatFlags]::Left -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor
            [System.Windows.Forms.TextFormatFlags]::EndEllipsis -bor [System.Windows.Forms.TextFormatFlags]::SingleLine
            [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $e.Header.Text, $lv.Font, $rect, (ConvertTo-ThemeColor $p.HeaderText), $flags)
        }
        finally { $back.Dispose(); $line.Dispose() }
    })
$lv.Add_DrawItem({ param($source, $e) $e.DrawDefault = $true })
$lv.Add_DrawSubItem({ param($source, $e) $e.DrawDefault = $true })

function Show-StatusBadge {
    # Drawn in a square of 16 units and scaled to the height of the text, so that the lines are equally thick in every font.
    param($Graphics, $Bounds, $Color, $Symbol)
    $saved = $Graphics.Save()
    $path = [Drawing.Drawing2D.GraphicsPath]::new()
    $pen = [Drawing.Pen]::new($Color, 1.5)
    try {
        $Graphics.SmoothingMode = 'AntiAlias'
        $Graphics.TranslateTransform($Bounds.X, $Bounds.Y)
        $Graphics.ScaleTransform($Bounds.Width / 16, $Bounds.Height / 16)
        $pen.LineJoin = 'Round'
        $path.AddArc(1, 1, 5, 5, 180, 90)
        $path.AddArc(10, 1, 5, 5, 270, 90)
        $path.AddArc(10, 10, 5, 5, 0, 90)
        $path.AddArc(1, 10, 5, 5, 90, 90)
        $path.CloseFigure()
        $Graphics.DrawPath($pen, $path)
        $pen.StartCap = $pen.EndCap = 'Round'
        switch ($Symbol) {
            '▷' {
                $Graphics.DrawPolygon($pen, [Drawing.Point[]]@([Drawing.Point]::new(6,4), [Drawing.Point]::new(12,8), [Drawing.Point]::new(6,12)))
            }
            '>_' {
                $Graphics.DrawLine($pen, 4, 5, 7, 8)
                $Graphics.DrawLine($pen, 7, 8, 4, 11)
                $Graphics.DrawLine($pen, 8, 11, 12, 11)
            }
            '✓' {
                $Graphics.DrawLine($pen, 4, 8, 7, 11)
                $Graphics.DrawLine($pen, 7, 11, 12, 5)
            }
            'Ⅱ' {
                $Graphics.DrawLine($pen, 6, 5, 6, 11)
                $Graphics.DrawLine($pen, 10, 5, 10, 11)
            }
            '×' {
                $Graphics.DrawLine($pen, 5, 5, 11, 11)
                $Graphics.DrawLine($pen, 5, 11, 11, 5)
            }
            '?' {
                $Graphics.DrawArc($pen, 6, 4, 4, 4, 180, 270)
                $Graphics.DrawLine($pen, 8, 8, 8, 9)
                $Graphics.DrawLine($pen, 8, 12, 8, 12.1)
            }
            default {
                $Graphics.DrawLine($pen, 8, 4, 8, 9)
                $Graphics.DrawLine($pen, 8, 12, 8, 12.1)
            }
        }
    }
    finally { $pen.Dispose(); $path.Dispose(); $Graphics.Restore($saved) }
}

function Show-VerticalItem {
    <# Draws a session of the vertical layout in 3 lines (D-78, D-79). The top line has the state and the elapsed time (bold for waiting and finished). The middle line has the name (if it does not fit, the end
       is shortened to "…") and the Claude Code or Codex label at the right end (D-175), and the bottom line the folder (if it does not fit, the middle is shortened to "…", so that the name of the last folder stays. D-75). The middle and bottom lines are not bold.
       Draws a line below the row. A selected row has the highlight color of Windows only while the list has the focus (as in the table layout.
       The selection is cleared after opening, so the highlight does not stay. Clear-ListSelection).
       The row under the mouse uses Hover of the palette (D-77) #>
    param($DrawArgs)
    $item = $DrawArgs.Item
    $g = $DrawArgs.Graphics
    $b = $DrawArgs.Bounds
    $p = $script:Palette
    # The column is adjusted to the width of the list, but this can run before that, so paint up to the right edge
    $rect = New-Object System.Drawing.Rectangle($b.Left, $b.Top, [Math]::Max($b.Width, $lvV.ClientSize.Width - $b.Left), $b.Height)
    $entry = $script:State[[string]$item.Tag]
    $rank = Get-Rank $entry
    $kind = @('approval','done','busy','idle','idle')[$rank]
    $symbol = @('!', '✓', '▷', 'Ⅱ', '×')[$rank]
    if ($rank -eq 2 -and $entry.Status -eq 'shell') { $symbol = '>_' }
    if ($rank -eq 0 -and $entry.WaitingFor -eq 'input needed') { $symbol = '?' }
    # Waits and errors use the same red background and hover color as in the table layout, before and after they are seen (D-268).
    $askStyle = $null
    if ($rank -eq 0) {
        $askStyle = Get-RowStyle -Palette $p -Entry $entry
        if (Test-EntrySeen $entry) { $kind = 'seenApproval' }
    }
    # The vertical layout tells the states apart with a pale background. Idle and ignored keep the background of the list.
    $dark = $p.Name -eq 'Dark'
    $back = switch ($kind) {
        'done'     { if ($dark) { [Drawing.Color]::FromArgb(52,45,25) } else { [Drawing.Color]::FromArgb(255,246,207) } }
        'busy' {
            if ($entry.Status -eq 'shell') {
                if ($dark) { [Drawing.Color]::FromArgb(34,45,42) } else { [Drawing.Color]::FromArgb(232,246,241) }
            }
            elseif ($dark) { [Drawing.Color]::FromArgb(23,46,31) }
            else { [Drawing.Color]::FromArgb(218,244,225) }
        }
        default { $lvV.BackColor }
    }
    if ($askStyle) { $back = ConvertTo-ThemeColor $askStyle.Back }
    $fore = $lvV.ForeColor
    $iconColor = Get-AccentColor $kind
    # The contrast goes down in the order state, name, folder.
    $nameColor = if ($p.Name -eq 'Dark') { [Drawing.Color]::FromArgb(207, 211, 218) } else { [Drawing.Color]::FromArgb(54, 59, 66) }
    $secondary = if ($p.Name -eq 'Dark') { [Drawing.Color]::FromArgb(158, 164, 173) } else { [Drawing.Color]::FromArgb(88, 94, 102) }
    if ($rank -eq 4) { $fore = $nameColor = $secondary }
    if ($item.Selected -and $lvV.Focused) {
        $back = [System.Drawing.SystemColors]::Highlight
        $fore = [System.Drawing.SystemColors]::HighlightText
        $iconColor = $nameColor = $secondary = $fore
    }
    elseif ($DrawArgs.ItemIndex -eq $script:VerticalHot) {
        # Keep the color of the state when the mouse is on the row.
        if ($askStyle) {
            $back = ConvertTo-ThemeColor $askStyle.Hover
            if ($dark) { $secondary = [Drawing.Color]::FromArgb(210,205,205) }
        }
        elseif ($dark) {
            $back = [Drawing.Color]::FromArgb(($back.R + 12), ($back.G + 12), ($back.B + 12))
            $secondary = [Drawing.Color]::FromArgb(181,187,196)
        }
        else {
            # The background of idle in light is a color of Windows. In high contrast black, nothing can be subtracted from it, so stop at 0 (an exception would make the row disappear)
            $back = [Drawing.Color]::FromArgb([Math]::Max(0, $back.R - 14), [Math]::Max(0, $back.G - 14), [Math]::Max(0, $back.B - 14))
        }
    }
    $brush = New-Object System.Drawing.SolidBrush($back)
    $pen = New-Object System.Drawing.Pen((ConvertTo-ThemeColor $p.RowLine))
    try {
        $g.FillRectangle($brush, $rect)
        $g.DrawLine($pen, $rect.Left, $rect.Bottom - 1, $rect.Right, $rect.Bottom - 1)
        $flags = [System.Windows.Forms.TextFormatFlags]'SingleLine, NoPrefix, VerticalCenter'
        $elapsed = ''
        $name = ''
        $folder = ''
        $agent = ''
        if ($item.SubItems.Count -gt 1) { $elapsed = $item.SubItems[1].Text }
        if ($item.SubItems.Count -gt 2) { $name = $item.SubItems[2].Text }
        if ($item.SubItems.Count -gt 3) { $folder = $item.SubItems[3].Text }
        if ($item.SubItems.Count -gt 4) { $agent = $item.SubItems[4].Text }
        $unbounded = New-Object System.Drawing.Size([int]::MaxValue, [int]::MaxValue)
        $elapsedWidth = 0
        if ($elapsed) {
            $elapsedWidth = [System.Windows.Forms.TextRenderer]::MeasureText($g, $elapsed, $item.Font, $unbounded, $flags).Width
        }
        # The label at the right end of the middle line (Claude or Codex. D-175, item 1 of D-179). In the same font as the name (not bold)
        $agentWidth = 0
        if ($agent) {
            $agentWidth = [System.Windows.Forms.TextRenderer]::MeasureText($g, $agent, $lvV.Font, $unbounded, $flags).Width
        }
        $size = $script:VerticalLine + [int](2 * $scale)
        $margin = $script:VerticalPadding + [int](2 * $scale)
        # Get-VerticalItemLayout also adds space to the left of the text. Move only the icon 1 px to the right, to match the gap that drawing text leaves.
        $inset = $size + 2 * $margin - $script:VerticalPadding
        $badgeTop = $rect.Top + [int][Math]::Floor(($rect.Height - $size) / 2)
        $badge = [Drawing.Rectangle]::new($rect.Left + $margin + 1, $badgeTop, $size, $size)
        Show-StatusBadge $g $badge $iconColor $symbol
        $layout = Get-VerticalItemLayout -Left ($rect.Left + $inset) -Top $rect.Top -Width ($rect.Width - $inset) -LineHeight $script:VerticalLine `
            -Padding $script:VerticalPadding -ElapsedWidth $elapsedWidth -Gap $script:VerticalGap -AgentWidth $agentWidth
        $toRect = { param($r) New-Object System.Drawing.Rectangle($r.Left, $r.Top, $r.Width, $r.Height) }
        [System.Windows.Forms.TextRenderer]::DrawText($g, $item.Text, $boldFont, (& $toRect $layout.Status), $fore,
            ($flags -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis))
        if ($elapsed) {
            [System.Windows.Forms.TextRenderer]::DrawText($g, $elapsed, $item.Font, (& $toRect $layout.Elapsed), $fore,
                ($flags -bor [System.Windows.Forms.TextFormatFlags]::Right))
        }
        if ($name) {
            [System.Windows.Forms.TextRenderer]::DrawText($g, $name, $lvV.Font, (& $toRect $layout.Name), $nameColor,
                ($flags -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis))
        }
        if ($agent) {
            if (-not $item.Selected -and $rank -ne 4) { $fore = Get-AccentColor $agent }
            [System.Windows.Forms.TextRenderer]::DrawText($g, $agent, $lvV.Font, (& $toRect $layout.Agent), $fore,
                ($flags -bor [System.Windows.Forms.TextFormatFlags]::Right))
        }
        if ($folder) {
            [System.Windows.Forms.TextRenderer]::DrawText($g, $folder, $lvV.Font, (& $toRect $layout.Folder), $secondary,
                ($flags -bor [System.Windows.Forms.TextFormatFlags]::PathEllipsis))
        }
    }
    finally {
        $brush.Dispose()
        $pen.Dispose()
    }
}

function Set-VerticalHot {
    <# Changes the row of the vertical list under the mouse to $Index (or -1), and draws the previous and the new row again #>
    param([int]$Index)
    if ($Index -eq $script:VerticalHot) { return }
    $old = $script:VerticalHot
    $script:VerticalHot = $Index
    foreach ($i in @($old, $Index)) {
        if ($i -lt 0 -or $i -ge $lvV.Items.Count) { continue }
        $r = $lvV.GetItemRect($i)
        $lvV.Invalidate((New-Object System.Drawing.Rectangle(0, $r.Top, $lvV.ClientSize.Width, $r.Height)))
    }
}

function Update-VerticalColumn {
    <# Adjusts the column of the vertical list to the width of the list (without the scroll bar). If it is wider, a horizontal scroll bar appears #>
    $w = $lvV.ClientSize.Width
    if ($w -gt 0 -and $lvV.Columns[0].Width -ne $w) { $lvV.Columns[0].Width = $w }
}

# In the vertical list, Show-VerticalItem draws the whole row. Do not let Windows draw the columns (SubItem) (DrawDefault stays off)
$lvV.Add_DrawItem({
        param($source, $e)
        try { Show-VerticalItem -DrawArgs $e }
        catch { }   # andon goes on even if it cannot be drawn
    })
$lvV.Add_DrawSubItem({ param($source, $e) })
$lvV.Add_MouseMove({
        param($source, $mouse)
        $hit = $lvV.GetItemAt($mouse.X, $mouse.Y)
        $index = -1
        if ($hit) { $index = $hit.Index }
        Set-VerticalHot -Index $index
        try { Update-HoverRow -List $lvV -Point $mouse.Location } catch { }   # The list also works if the window cannot be shown
    })
$lvV.Add_MouseLeave({
        Set-VerticalHot -Index -1
        try { Clear-HoverRow } catch { }
    })
# After a click (also a right-click), close the window with the contents of the row. When the wheel moves the rows, forget the row under the mouse (it is checked again when the mouse moves)
$lvV.Add_MouseDown({ try { Hide-HoverTip } catch { } })
$lvV.Add_MouseWheel({ try { Clear-HoverRow } catch { } })
# The same for the table layout. It cuts text that does not fit in a column with "...", and Windows does not show the full text under the mouse.
# The row is found over any of its columns (FullRowSelect). Over the header, the mouse counts as outside the list
$lv.Add_MouseMove({
        param($source, $mouse)
        try { Update-HoverRow -List $lv -Point $mouse.Location } catch { }   # The list also works if the window cannot be shown
    })
$lv.Add_MouseLeave({ try { Clear-HoverRow } catch { } })
$lv.Add_MouseDown({ try { Hide-HoverTip } catch { } })
$lv.Add_MouseWheel({ try { Clear-HoverRow } catch { } })
# A selected row has the highlight color only with the focus, so draw it again when the focus changes
$lvV.Add_GotFocus({ $lvV.Invalidate() })
$lvV.Add_LostFocus({ $lvV.Invalidate() })
# When the vertical scroll bar appears or disappears, or the window is resized, adjust the column to the width of the list.
# If the width of the column changes while the list is being resized, the list does not remove its horizontal scroll bar, so do it afterwards
$lvV.Add_ClientSizeChanged({
        if ($lvV.IsHandleCreated) { [void]$lvV.BeginInvoke([Action] { Update-VerticalColumn }) }
        else { Update-VerticalColumn }
    })
# When the window gets narrower, make the column narrower before the list (the form raises Layout before resizing its children).
# If the list became narrower first, the column would be wider for a moment, and a horizontal scroll bar would flash. Whether there is a vertical scroll bar is assumed not to change
$form.Add_Layout({
        # When the width changes, also decide the arrangement and the height of the limits before the children are placed (changing the height during that would push the lines below the edge)
        $width = $form.ClientSize.Width
        if ($script:LimitStates.Count -gt 0 -and (-not $script:LimitLayout -or $script:LimitLayout.Width -ne $width)) {
            try { Update-LimitLayout -Width $width } catch { }
        }
        if (-not $lvV.Visible -or -not $lvV.IsHandleCreated) { return }
        $target = $form.ClientSize.Width - ($lvV.Width - $lvV.ClientSize.Width)
        if ($target -gt 0 -and $target -lt $lvV.Columns[0].Width) { $lvV.Columns[0].Width = $target }
    })

function Get-ActiveList {
    <# The list that is shown (the vertical list in the vertical layout) #>
    if ($script:Vertical) { return $lvV }
    return $lv
}

function Get-SelectedEntry {
    $list = Get-ActiveList
    if ($list.SelectedItems.Count -eq 0) { return $null }
    return $script:State[[string]$list.SelectedItems[0].Tag]
}

# ---------------------------------------------------------------------------
# The small window that shows the contents of the row under the mouse (Get-HoverTipText, Initialize-HoverTipType). Connected to both lists.
# When the mouse stops on a row, it appears after a moment. It closes when the mouse leaves the row, after a click, when the wheel turns, and when the window is hidden.
# It also closes after a while if the mouse stays (the mouse may just lie there while the user works in another window. It appears again when the mouse moves).
# The row is remembered by the key of its session, not by its number (rows are reused, so the same number can belong to another session)
# ---------------------------------------------------------------------------
$script:HoverTip = $null       # The window. Stays $null if it cannot be created (andon goes on without it)
$script:HoverKey = $null       # The key of the session in the row under the mouse, or $null
$script:HoverPoint = $null     # The last position of the mouse (in the coordinates of the list). Used to recognize a MouseMove without movement
$script:HoverCursor = $null    # The position of the cursor when the window was shown (in screen coordinates). When the text changes, the window is placed from the same position
$script:HoverTipText = ''
$script:HoverHeading = ''
$script:HoverBody = ''
$script:HoverHeadingHeight = 0
# Wrap lines that are longer than the width of the screen (TextBoxControl also wraps a path without spaces in the middle). Show & as it is
$script:HoverTipFlags = [System.Windows.Forms.TextFormatFlags]'NoPrefix, WordBreak, TextBoxControl'
$script:HoverTipPadX = [int](10 * $scale)
$script:HoverTipPadY = [int](7 * $scale)
$script:HoverShowMs = 500      # From stopping on a row until it is shown
$script:HoverReshowMs = 100    # From moving to another row while it is shown until it is shown again
$hoverShowTimer = New-Object System.Windows.Forms.Timer
$hoverHideTimer = New-Object System.Windows.Forms.Timer
$hoverHideTimer.Interval = 10000   # From showing it until closing it even if the mouse stays
try {
    Initialize-HoverTipType
    $tipWindow = New-Object AndonTipWindow
    $tipWindow.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
    $tipWindow.ShowInTaskbar = $false
    $tipWindow.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
    $tipWindow.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
    $tipWindow.Font = $form.Font
    $tipWindow.Add_Paint({
            param($source, $e)
            try {
                $r = $source.ClientRectangle
                $pen = New-Object System.Drawing.Pen((ConvertTo-ThemeColor $script:Palette.TipBorder))
                try { $e.Graphics.DrawRectangle($pen, 0, 0, $r.Width - 1, $r.Height - 1) }
                finally { $pen.Dispose() }
                $rect = New-Object System.Drawing.Rectangle($script:HoverTipPadX, $script:HoverTipPadY,
                    [Math]::Max(0, $r.Width - 2 * $script:HoverTipPadX), [Math]::Max(0, $r.Height - 2 * $script:HoverTipPadY))
                if ($script:HoverHeading) {
                    [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $script:HoverHeading, $boldFont, $rect, $script:HoverHeadingColor, $script:HoverTipFlags)
                    $rect.Y += $script:HoverHeadingHeight
                    $rect.Height = [Math]::Max(0, $rect.Height - $script:HoverHeadingHeight)
                }
                [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $script:HoverBody, $source.Font, $rect, $source.ForeColor, $script:HoverTipFlags)
            }
            catch { }   # andon goes on even if it cannot be drawn
        })
    $script:HoverTip = $tipWindow
}
catch { $script:HoverTip = $null }   # If the type cannot be compiled, show nothing

function Hide-HoverTip {
    <# Closes the window, or cancels it if it is about to be shown. The row under the mouse is still remembered (moving the mouse in the same row shows it again) #>
    $hoverShowTimer.Stop()
    $hoverHideTimer.Stop()
    if ($script:HoverTip -and $script:HoverTip.Visible) { $script:HoverTip.Visible = $false }
}

function Get-HoverKey {
    <# The key of the row that is under the cursor now (a row of a session, or a line of the limits at the bottom). $null if andon is hidden or the cursor is on neither #>
    if (-not $form.Visible) { return $null }
    $limitKey = Get-LimitKeyAt $limitPanel.PointToClient([System.Windows.Forms.Cursor]::Position)
    if ($limitKey) { return $limitKey }
    $list = Get-ActiveList
    $at = $list.PointToClient([System.Windows.Forms.Cursor]::Position)
    if (-not $list.ClientRectangle.Contains($at)) { return $null }
    $hit = $list.GetItemAt($at.X, $at.Y)
    if (-not $hit) { return $null }
    return [string]$hit.Tag
}

function Show-HoverTip {
    <# Shows the contents of the row under the mouse ($script:HoverKey) in the window. With -Refresh, only replaces the text of the window that is shown
       (when the list was rewritten, because the elapsed time and the state change). The place comes from the position of the cursor when it was shown (Get-HoverTipLocation) #>
    param([switch]$Refresh)
    $w = $script:HoverTip
    if (-not $w) { return }
    if ($Refresh -and -not $w.Visible) { return }
    $text = ''
    $entry = $null
    if (([string]$script:HoverKey).StartsWith($script:LimitKeyPrefix)) {
        $limit = @($script:LimitStates | Where-Object { $script:LimitKeyPrefix + $_.Agent -ceq $script:HoverKey }) | Select-Object -First 1
        $text = Get-LimitTipText -State $limit -Now (Get-Date) -Remaining:$miRemaining.Checked
    }
    else {
        if ($script:HoverKey) { $entry = $script:State[[string]$script:HoverKey] }
        $text = Get-HoverTipText -Entry $entry -Now (Get-Date)
    }
    if (-not $text) { Hide-HoverTip; return }
    if ($Refresh -and $text -ceq $script:HoverTipText -and $script:HoverTheme -eq $script:Palette.Name) { return }
    if (-not $Refresh -or $null -eq $script:HoverCursor) { $script:HoverCursor = [System.Windows.Forms.Cursor]::Position }
    $cursor = $script:HoverCursor
    $area = [System.Windows.Forms.Screen]::FromPoint($cursor).WorkingArea
    $room = New-Object System.Drawing.Size([Math]::Max(1, $area.Width - 2 * $script:HoverTipPadX), [int]::MaxValue)
    # For the limits, the window has only text. For a session, the state is the heading and is measured separately.
    $script:HoverTheme = $script:Palette.Name
    $script:HoverHeading = ''
    $script:HoverHeadingHeight = 0
    $script:HoverBody = $text
    $headingWidth = 0
    if ($entry) {
        $room.Width = [Math]::Min($room.Width, [int](420 * $scale))
        $script:HoverHeading, $script:HoverBody = $text -split "`n", 2
        $kind = @('approval','done','busy','idle','idle')[(Get-Rank $entry)]
        if (Test-EntrySeen $entry) { $kind = 'seenApproval' }
        $script:HoverHeadingColor = Get-AccentColor $kind
        $heading = [System.Windows.Forms.TextRenderer]::MeasureText($script:HoverHeading, $boldFont, $room, $script:HoverTipFlags)
        $headingWidth = $heading.Width
        $script:HoverHeadingHeight = $heading.Height + [int](4 * $scale)
    }
    $size = [System.Windows.Forms.TextRenderer]::MeasureText($script:HoverBody, $w.Font, $room, $script:HoverTipFlags)
    $width = [Math]::Min($area.Width, [Math]::Max($headingWidth, $size.Width) + 2 * $script:HoverTipPadX)
    $height = [Math]::Min($area.Height, $size.Height + $script:HoverHeadingHeight + 2 * $script:HoverTipPadY)
    $at = Get-HoverTipLocation -CursorX $cursor.X -CursorY $cursor.Y -Width $width -Height $height -Area $area `
        -Below ([int](22 * $scale)) -Above ([int](4 * $scale))
    $script:HoverTipText = $text
    $w.BackColor = ConvertTo-ThemeColor $script:Palette.Tip
    $w.ForeColor = ConvertTo-ThemeColor $script:Palette.TipText
    $w.SetBounds($at.Left, $at.Top, $width, $height)
    $w.Invalidate()
    if (-not $w.Visible) {
        $w.Visible = $true
        $hoverHideTimer.Stop()
        $hoverHideTimer.Start()
    }
    # Showing it without taking the focus does not change the stacking order. If andon is higher, the window would be hidden behind it, so raise it to the top
    $w.RaiseWithoutActivation()
}

function Set-HoverRow {
    <# Changes the row under the mouse to the one with the key $Key ($null if it is not on a row). Closes the window. On a row, shows it after a moment.
       When the mouse moved to another row while the window was shown, the wait is short (moving from row to row soon shows the next one) #>
    param($Key)
    $shown = [bool]($script:HoverTip -and $script:HoverTip.Visible)
    Hide-HoverTip
    $script:HoverKey = $Key
    if (-not $Key -or -not $script:HoverTip) { return }
    $hoverShowTimer.Interval = $script:HoverShowMs
    if ($shown) { $hoverShowTimer.Interval = $script:HoverReshowMs }
    $hoverShowTimer.Start()
}

function Clear-HoverRow {
    <# Called when the mouse left the list, when the rows moved (the wheel, or switching the layout), and when andon was hidden.
       Closes the window, and forgets the row under the mouse and the position of the mouse #>
    Set-HoverRow -Key $null
    $script:HoverPoint = $null
}

function Update-HoverRow {
    <# Called when the mouse moved over a list or the limits at the bottom. $Point is in their coordinates #>
    param($List, [System.Drawing.Point]$Point)
    if (-not $script:HoverTip) { return }
    # MouseMove also arrives without movement, for example when the list was rewritten. If the mouse did not move, do nothing
    if ($null -ne $script:HoverPoint -and $script:HoverPoint -eq $Point) { return }
    $script:HoverPoint = $Point
    $key = $null
    if ([object]::ReferenceEquals($List, $limitPanel)) { $key = Get-LimitKeyAt $Point }
    else {
        $hit = $List.GetItemAt($Point.X, $Point.Y)
        if ($hit) { $key = [string]$hit.Tag }
    }
    if ($key -ne $script:HoverKey) { Set-HoverRow -Key $key; return }
    # It moved within the same row. If the window is not shown yet, wait again until it stops. If it is shown, leave it
    if ($key -and -not $script:HoverTip.Visible) {
        $hoverShowTimer.Stop()
        $hoverShowTimer.Interval = $script:HoverShowMs
        $hoverShowTimer.Start()
    }
}

function Sync-HoverTip {
    <# Called after the list was rewritten. Does something only if the window is shown or about to be shown. If the order changed and another row is under the cursor,
       changes to that row (or closes the window if there is none). If it is the same row, only replaces the text #>
    if (-not $script:HoverTip) { return }
    if (-not $script:HoverTip.Visible -and -not $hoverShowTimer.Enabled) { return }
    $key = Get-HoverKey
    if ($key -ne $script:HoverKey) { Set-HoverRow -Key $key; return }
    Show-HoverTip -Refresh
}

$hoverShowTimer.Add_Tick({
        $hoverShowTimer.Stop()
        try {
            # Check that the row under the cursor has not changed during the wait (MouseLeave may not arrive when andon is hidden)
            $key = Get-HoverKey
            if ($key -ne $script:HoverKey) { Set-HoverRow -Key $key; return }
            # Do not show it while a mouse button is down (such as when moving the scroll bar)
            if ($key -and [System.Windows.Forms.Control]::MouseButtons -eq [System.Windows.Forms.MouseButtons]::None) { Show-HoverTip }
        }
        catch { try { Hide-HoverTip } catch { } }   # andon goes on even if it cannot be shown
    })
$hoverHideTimer.Add_Tick({ try { Hide-HoverTip } catch { } })

# ---------------------------------------------------------------------------
# The lines for the usage limits at the bottom (D-259, D-260)
# ---------------------------------------------------------------------------

function Get-LimitKeyAt {
    <# The key of the line at $Point in the coordinates of $limitPanel ($script:LimitKeyPrefix and claude or codex), or $null if it is not on a line #>
    param([System.Drawing.Point]$Point)
    if (-not $limitPanel.Visible -or -not $limitPanel.ClientRectangle.Contains($Point) -or -not $script:LimitLayout) { return $null }
    $line = [int][Math]::Floor(($Point.Y - $script:LimitPadding) / $script:LimitLine)
    foreach ($row in $script:LimitLayout.Rows) {
        if ($line -ge $row.Line -and $line -lt $row.Line + $row.Lines -and $Point.X -ge $row.X -and $Point.X -lt $row.X + $row.Width) {
            return $script:LimitKeyPrefix + $row.State.Agent
        }
    }
    return $null
}

function Update-LimitLayout {
    <# Decides the limits to show and their arrangement (Select-LimitLayout), adjusts the height of the lines, and draws them again. $Width is the width of the lines (inside the window).
       Called when the values, the time or the width changed. While the window is minimized, the width is 0, so nothing changes #>
    param([int]$Width)
    if ($script:LimitStates.Count -eq 0 -or $Width -le 0) { return }
    $unbounded = New-Object System.Drawing.Size([int]::MaxValue, [int]::MaxValue)
    $measure = { param([string]$Text) [System.Windows.Forms.TextRenderer]::MeasureText($Text, $limitPanel.Font, $unbounded, $script:LimitTextFlags).Width }
    $now = Get-Date
    $rows = @(foreach ($state in $script:LimitStates) {
            $segments = Get-LimitSegments -State $state -Now $now
            [pscustomobject]@{
                State = $state; Segments = $segments; NameWidth = (& $measure $state.Label)
                Items = @(foreach ($segment in $segments) {
                        $note = 0
                        if ($null -eq $segment.Used) { $note = & $measure $segment.Text }
                        [pscustomobject]@{ Label = (& $measure $segment.Label); Timed = $segment.Timed; Note = $note }
                    })
            }
        })
    $percent = & $measure '100%'
    $time = & $measure '00h00m'
    $layout = Select-LimitLayout -Rows $rows -Width $Width -Gap ([int](6 * $scale)) -Percent $percent -Time $time -StackLabel (& $measure 'Fable') `
        -MinBar ([int](32 * $scale)) -MaxBar ([int](90 * $scale)) -Vertical:$script:Vertical
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $layout.Rows[$i] | Add-Member -NotePropertyMembers @{ State = $rows[$i].State; Segments = $rows[$i].Segments }
    }
    $layout | Add-Member -NotePropertyMembers @{ Width = $Width; PercentWidth = $percent; TimeWidth = $time }
    $script:LimitLayout = $layout
    $height = $layout.Lines * $script:LimitLine + 2 * $script:LimitPadding
    if ($limitPanel.Height -ne $height) { $limitPanel.Height = $height }
    $limitPanel.Invalidate()
}

function Show-LimitRows {
    <# Draws the lines of the limits in the arrangement of Update-LimitLayout: the name on the left, and then the limits (the name, the bar and number of the usage, and in gray the time until the reset).
       Limits with little left have the same colors as waiting and finished (red and yellow). When the values cannot be read or are old, they are gray #>
    param([System.Drawing.Graphics]$Graphics)
    $pen = New-Object System.Drawing.Pen((ConvertTo-ThemeColor $script:Palette.RowLine))
    try { $Graphics.DrawLine($pen, 0, 0, $limitPanel.Width, 0) } finally { $pen.Dispose() }
    $layout = $script:LimitLayout
    if (-not $layout) { return }
    $line = $script:LimitLine
    $barHeight = [Math]::Max(2, [int]($line / 4)) + [Math]::Max(1, [int]$scale)
    $sub = Get-AccentColor 'idle'
    $track = if ($script:Palette.Name -eq 'Dark') { [Drawing.Brushes]::DimGray } else { [Drawing.Brushes]::LightGray }
    $drawBar = {
        param($Brush, [int]$X, [int]$Y, [int]$Length)
        if ($Length -le 0) { return }
        # So that the rounded ends of a short bar do not make the usage look larger.
        $diameter = [Math]::Min($Length, $barHeight)
        $path = [Drawing.Drawing2D.GraphicsPath]::new()
        try {
            $path.AddArc($X, $Y, $diameter, $barHeight, 90, 180)
            $path.AddArc(($X + $Length - $diameter), $Y, $diameter, $barHeight, 270, 180)
            $path.CloseFigure()
            $Graphics.FillPath($Brush, $path)
        }
        finally { $path.Dispose() }
    }
    $draw = {
        param($Text, [int]$X, [int]$Y, [int]$W, $Color, [switch]$Right)
        if ($W -le 0 -or -not $Text) { return }
        $flags = $script:LimitTextFlags -bor [Windows.Forms.TextFormatFlags]::EndEllipsis
        if ($Right) { $flags = $flags -bor [Windows.Forms.TextFormatFlags]::Right }
        [Windows.Forms.TextRenderer]::DrawText($Graphics, [string]$Text, $limitPanel.Font, [Drawing.Rectangle]::new($X, $Y, $W, $line), $Color, $flags)
    }
    foreach ($row in $layout.Rows) {
        $agent = Get-AccentColor $row.State.Agent
        & $draw $row.State.Label $row.NameX ($script:LimitPadding + $row.Line * $line) $row.NameWidth $agent
        for ($i = 0; $i -lt $row.Cells.Count; $i++) {
            $cell = $row.Cells[$i]
            $segment = $row.Segments[$i]
            $top = $script:LimitPadding + $cell.Line * $line
            if ($cell.Note) {
                & $draw $segment.Text $cell.X $top $cell.Note $sub
                continue
            }
            $value = [Math]::Round([Math]::Max(0.0, [Math]::Min(100.0, [double]$segment.Used)))
            if ($miRemaining.Checked) { $value = 100 - $value }
            $color = $agent
            if ($segment.Level -eq 1) { $color = Get-AccentColor 'done' }
            if ($segment.Level -eq 2) { $color = Get-AccentColor 'approval' }
            if ($row.State.Stale -or $row.State.Failures) { $color = $sub }
            & $draw $segment.Label $cell.X $top $cell.Label $limitPanel.ForeColor
            if ($cell.Bar -gt 0) {
                $y = $top + [int](($line - $barHeight) / 2)
                $brush = [Drawing.SolidBrush]::new($color)
                $saved = $Graphics.Save()
                try {
                    $Graphics.SmoothingMode = 'AntiAlias'
                    $Graphics.PixelOffsetMode = 'Half'
                    & $drawBar $track $cell.BarX $y $cell.Bar
                    & $drawBar $brush $cell.BarX $y ([int]($cell.Bar * $value / 100))
                }
                finally { $Graphics.Restore($saved); $brush.Dispose() }
            }
            & $draw "$value%" $cell.PercentX $top $layout.PercentWidth $color -Right
            if ($cell.TimeX -ge 0) { & $draw $segment.Rest $cell.TimeX $top $layout.TimeWidth $sub -Right }
        }
    }
}

function Stop-Limits {
    <# Cleans up the processes that are being asked #>
    foreach ($state in $script:LimitStates) {
        $poll = $state.Poll
        $state.Poll = $null
        Stop-LimitPoll -Poll $poll
    }
}

function Set-LimitsShown {
    <# Shows or hides the lines of the limits. Shows only the lines of the commands that were found (claude, codex). After showing them, the next timer asks for the limits #>
    param([bool]$Shown)
    Stop-Limits
    $script:LimitStates = @()
    if ($Shown) {
        if ($script:ClaudeExe) { $script:LimitStates += New-LimitState -Agent 'claude' -Label 'Claude' -Exe $script:ClaudeExe }
        $codex = Find-CodexCommand
        if ($codex) { $script:LimitStates += New-LimitState -Agent 'codex' -Label 'Codex' -Exe $codex }
    }
    $script:LimitLayout = $null
    Update-LimitLayout -Width $form.ClientSize.Width
    $limitPanel.Visible = $script:LimitStates.Count -gt 0
}

$limitPanel.Add_Paint({
        param($source, $e)
        try { Show-LimitRows -Graphics $e.Graphics } catch { }   # andon goes on even if it cannot be drawn
    })
$limitPanel.Add_SizeChanged({ $limitPanel.Invalidate() })   # Layout of $form decides the arrangement. Only draw again here
$limitPanel.Add_MouseMove({
        param($source, $mouse)
        try { Update-HoverRow -List $limitPanel -Point $mouse.Location } catch { }   # The lines are visible even if the window cannot be shown
    })
$limitPanel.Add_MouseLeave({ try { Clear-HoverRow } catch { } })
$limitPanel.Add_MouseDown({ try { Hide-HoverTip } catch { } })

function Update-ListView {
    $now = Get-Date
    # Find the groups of new sessions before showing them (returns at once if there is nothing to find). Show the list even if this fails (they are shown and notified. D-160)
    try { [void](Update-SessionGroups -State $script:State -CodeProcessName $script:CodeProcessName) } catch { }
    $entries = @($script:State.Values | Where-Object { Test-SessionVisible $_ -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode } | Sort-Object `
            @{ Expression = { Get-Rank $_ } }, `
            @{ Expression = { if ($_.Since) { $_.Since } else { [datetime]::MinValue } } })
    Update-CodexNames -Entries $entries
    $summary = Get-ActionSummary $entries
    $approvalLabel.Text = Get-AndonText 'window.countPermission' $summary.Approval
    $doneLabel.Text = Get-AndonText 'window.countDone' $summary.Done
    try { Update-CounterLayout } catch { }   # Show the list even if this fails
    $neutral = if ($script:Palette.Name -eq 'Dark') { [Drawing.Color]::White } else { [Drawing.Color]::Black }
    $approvalLabel.ForeColor = if ($summary.Approval) { Get-AccentColor 'approval' } else { $neutral }
    $doneLabel.ForeColor = if ($summary.Done) { Get-AccentColor 'done' } else { $neutral }
    $list = Get-ActiveList
    $selectedKey = $null
    if ($list.SelectedItems.Count -gt 0) { $selectedKey = $list.SelectedItems[0].Tag }
    # Keep the session at the top there even if the order changes. Remember it before rewriting the rows, and scroll to it afterwards
    $topKey = $null
    $topIndex = -1
    try { if ($list.TopItem) { $topKey = [string]$list.TopItem.Tag; $topIndex = $list.TopItem.Index } } catch { }

    $rows = @(foreach ($e in $entries) {
            $elapsed = ''
            if ($e.Since) { $elapsed = Format-Elapsed ($now - $e.Since) }
            # In the middle line of the vertical layout, a session without a name has the name of the folder (Show-VerticalItem draws it).
            # The Claude Code or Codex label comes before the name in the table layout, and at the right end of the middle line in the vertical layout (the 5th SubItem. D-175, D-179)
            $label = Get-AgentLabel $e
            if ($script:Vertical) { $name = Get-VerticalName -Name $e.Name -Cwd $e.Cwd }
            else { $name = Get-HorizontalName -Name $e.Name -Label $label }
            $texts = @((Get-StatusLabel $e), $elapsed, $name, (Get-EntryFolder $e))
            if ($script:Vertical) { $texts += $label }
            if ($script:Vertical -and $miFolderOnly.Checked) {
                $leaf = Get-CwdLeaf $e.Cwd
                if ($leaf) {
                    $texts[3] = $leaf
                    if ($e.Remote.EnvName) { $texts[3] = "$($e.Remote.EnvName): $leaf" }
                }
            }
            # The colors of the rows come from the palette of the theme (Get-ThemePalette). A running session does not need attention, so it is not bold
            $style = Get-RowStyle -Palette $script:Palette -Entry $e
            $back = [System.Drawing.Color]::Empty
            $fore = [System.Drawing.Color]::Empty
            if ($style.Back) { $back = ConvertTo-ThemeColor $style.Back }
            if ($style.Fore) { $fore = ConvertTo-ThemeColor $style.Fore }
            [pscustomobject]@{ Key = $e.Key; Texts = $texts; Back = $back; Fore = $fore; Bold = [bool]$style.Bold }
        })
    Set-ListRows -List $list -Rows $rows -SelectedKey $selectedKey -BoldFont $boldFont
    if ($script:Vertical) { Update-VerticalColumn }
    # Adjust the scroll position, only if the order changed. Show the list even if this fails
    try {
        $top = Get-ListTopIndex -Keys @($entries | ForEach-Object { [string]$_.Key }) -TopKey $topKey -TopIndex $topIndex
        if ($list.TopItem -and $list.TopItem.Index -ne $top) { $list.TopItem = $list.Items[$top] }
    }
    catch { }
    # Also update the time until the reset in the lines of the limits
    try { Update-LimitLayout -Width $form.ClientSize.Width } catch { }
    # If the contents of the row under the mouse are shown, match them to the new list. Show the list even if this fails
    try { Sync-HoverTip } catch { }

    $pending = @($entries | Where-Object { Test-EntryPending $_ }).Count
    if ($pending -gt 0) { $form.Text = Get-AndonText 'window.title' $pending } else { $form.Text = 'andon' }

    # Replace it only if it changed (otherwise the tray icon would flicker)
    $icon = $script:Icons[(Get-AlertLevel $entries)]
    if (-not [object]::ReferenceEquals($tray.Icon, $icon)) {
        $tray.Icon = $icon
        if (-not $script:AppIcon) { $form.Icon = $icon }
    }
    if ($tray.Text -ne $form.Text) { $tray.Text = $form.Text }

    # Write the same order as in the window for external devices (written only if the contents changed).
    # If the option is off, only try again to delete a file that could not be deleted
    if ($script:DeviceExport) { Export-AndonDeviceState -Entries $entries -Now $now }
    elseif ($script:DeviceStateLeft) { Remove-AndonDeviceState }
}

function Save-WindowSettings {
    <# Saves the position and size of the window and "On top". Does not save the position and size while the window is minimized or maximized
       (the position of a minimized window is off the screen). andon goes on even if they cannot be saved #>
    try {
        $values = [ordered]@{ TopMost = [int]$chkTop.Checked }
        if ($form.WindowState -eq [System.Windows.Forms.FormWindowState]::Normal) {
            $b = $form.Bounds
            $values['Left'] = $b.Left
            $values['Top'] = $b.Top
            $values['Width'] = $b.Width
            $values['Height'] = $b.Height
        }
        Write-AndonSettings -Key $script:SettingsKey -Values $values
    }
    catch { }
}

function Show-AndonWindow {
    $form.Show()
    if ($form.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized) {
        $form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
    }
    $form.Activate()
}

function Switch-AndonWindow {
    if ($form.Visible) { $form.Hide() } else { Show-AndonWindow }
}

function Set-AllRead {
    # Leave ignored rows as they are (after undoing, a finish that happened in the meantime is visible). Mark waits and errors as seen
    # Leave waits and errors that are hidden with "Hide" as they are too (do not mark what is not visible as seen. They are shown in red when the group is shown again)
    foreach ($e in $script:State.Values) {
        if (Test-EntryIgnored $e) { continue }
        if ((Test-EntryAsking $e) -and (Get-EntryMode -Entry $e -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode) -le 0) { continue }
        Set-EntrySeen -Entry $e
    }
    Update-ListView
}

function Update-ListLayout {
    <# Swaps the list to show to match the layout, and fills it. Does not change the position and size of the window (D-76) #>
    $script:VerticalHot = -1
    try { Clear-HoverRow } catch { }
    $hide = $lvV
    if ($script:Vertical) { $hide = $lv }
    $hide.Visible = $false
    $hide.Items.Clear()
    (Get-ActiveList).Visible = $true
    $summaryPanel.Visible = $script:Vertical
    $script:LimitLayout = $null
    Update-ListView
}

# Checking for a new version and downloading the zip of an update. As with claude agents --json, the timer only looks whether it is done, and does not wait
$script:UpdateEnabled = Test-UpdateCheckEnabled -ScriptDir $PSScriptRoot -Disabled $NoUpdateCheck.IsPresent
$script:NextUpdateCheck = (Get-Date).AddSeconds(30)   # Right after sign-in, the network may not be connected yet
$script:CheckClient = $null
$script:CheckTask = $null
$script:Update = $null           # The new version that was found (Get-UpdateInfo)
$script:UpdateAction = $null     # The key and the version that Set-UpdateAction showed last
$script:NotifiedUpdate = $null   # The version that was announced. The same version is announced only once per start
$script:DownloadClient = $null
$script:DownloadTask = $null
$script:DownloadInfo = $null

function New-UpdateClient {
    <# The HttpClient for GitHub. Gives up after 30 seconds. The API of GitHub requires a User-Agent #>
    param([switch]$Api)
    if (-not ('System.Net.Http.HttpClient' -as [type])) { Add-Type -AssemblyName System.Net.Http }
    # Windows PowerShell 5.1 on an old Windows 10 may not use TLS 1.2. If it is left to the OS (SystemDefault), do not change it
    $protocol = [Net.ServicePointManager]::SecurityProtocol
    if ($protocol -ne 0 -and -not ($protocol -band [Net.SecurityProtocolType]::Tls12)) {
        [Net.ServicePointManager]::SecurityProtocol = $protocol -bor [Net.SecurityProtocolType]::Tls12
    }
    $client = New-Object System.Net.Http.HttpClient
    $client.Timeout = [TimeSpan]::FromSeconds(30)
    $client.MaxResponseContentBufferSize = 16MB
    $client.DefaultRequestHeaders.UserAgent.ParseAdd("andon/$script:AndonVersion")
    if ($Api) {
        $client.DefaultRequestHeaders.Accept.ParseAdd('application/vnd.github+json')
        $client.DefaultRequestHeaders.Add('X-GitHub-Api-Version', '2022-11-28')
    }
    return $client
}

function Set-UpdateAction {
    <# Shows the update in the tray menu and on the button at the bottom of the window, with the same text. If $Enabled is false, the menu item cannot be chosen.
       The button can still be clicked, because the text of a disabled button is unreadable in dark. A click while the zip is being downloaded does
       nothing (Request-AndonUpdate) #>
    param([string]$Key, [string]$Version, [bool]$Enabled)
    $script:UpdateAction = @($Key, $Version)
    $text = Get-AndonText $Key $Version
    $miUpdate.Text = $text
    $miUpdate.Enabled = $Enabled
    $miUpdate.Visible = $true
    $btnUpdate.Text = $text
    $btnUpdate.Visible = $true
}

function Show-UpdateAvailable {
    <# Shows a new version in the tray menu and at the bottom of the window, and sends a notification if that version has not been announced yet #>
    param($Info)
    $script:Update = $Info
    if (-not $script:DownloadTask) { Set-UpdateAction -Key 'update.menu' -Version $Info.Version -Enabled $true }
    if ($script:NotifiedUpdate -ne $Info.Version) {
        $script:NotifiedUpdate = $Info.Version
        $script:NoticeKey = $null
        $script:NoticeUpdate = $true
        $tray.ShowBalloonTip(10000, (Get-AndonText 'update.noticeTitle'),
            (Get-AndonText 'update.noticeText' $Info.Version),
            [System.Windows.Forms.ToolTipIcon]::None)
    }
}

function New-AndonDialog {
    <# Makes the dialogs for questions and messages (Confirm-AndonAction and Show-AndonMessage show them). Windows' own MessageBox is not used, because its buttons are not
       in andon's language and it has no dark colors (D-280). If $No is empty, there is only one button.
       The button that is selected at first (the one for Enter) is $Yes, or $No with $DefaultNo. Esc means $No (or the only button).
       The margin is set on the container of the contents (TableLayoutPanel). Padding of the Form does not apply to the left and top of contents that are not docked, and the text would touch the edge #>
    param([string]$Title, [string]$Text, [string]$Yes, [string]$No = '', [switch]$DefaultNo)
    $dlg = New-Object System.Windows.Forms.Form
    try {
        $dlg.Text = $Title
        $dlg.Font = $form.Font
        $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
        $dlg.MaximizeBox = $false
        $dlg.MinimizeBox = $false
        $dlg.ShowInTaskbar = $true   # So that it does not get lost even if andon's window is hidden
        $dlg.TopMost = $true
        $dlg.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
        $dlg.AutoSize = $true
        $dlg.AutoSizeMode = [System.Windows.Forms.AutoSizeMode]::GrowAndShrink
        if ($script:AppIcon) { $dlg.Icon = $script:AppIcon }

        $layout = New-Object System.Windows.Forms.TableLayoutPanel
        $layout.AutoSize = $true
        $layout.Margin = New-Object System.Windows.Forms.Padding(0)
        $layout.Padding = New-Object System.Windows.Forms.Padding([int](20 * $scale), [int](18 * $scale), [int](20 * $scale), [int](14 * $scale))
        $layout.ColumnCount = 1
        $label = New-Object System.Windows.Forms.Label
        $label.AutoSize = $true
        $label.UseMnemonic = $false   # a path can contain &
        $label.MaximumSize = New-Object System.Drawing.Size([int](420 * $scale), 0)
        $label.Text = $Text
        $label.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, [int](18 * $scale))
        $buttons = New-Object System.Windows.Forms.FlowLayoutPanel
        $buttons.AutoSize = $true
        $buttons.FlowDirection = [System.Windows.Forms.FlowDirection]::RightToLeft
        $buttons.Dock = [System.Windows.Forms.DockStyle]::Fill
        $buttons.Margin = New-Object System.Windows.Forms.Padding(0)
        $yesButton = New-Object System.Windows.Forms.Button
        $yesButton.Text = $Yes
        $yesButton.AutoSize = $true
        $yesButton.Margin = New-Object System.Windows.Forms.Padding(0)
        $yesButton.DialogResult = [System.Windows.Forms.DialogResult]::Yes
        $noButton = $null
        if ($No) {
            $noButton = New-Object System.Windows.Forms.Button
            $noButton.Text = $No
            $noButton.AutoSize = $true
            $noButton.Margin = New-Object System.Windows.Forms.Padding([int](8 * $scale), 0, 0, 0)
            $noButton.DialogResult = [System.Windows.Forms.DialogResult]::No
        }
        $all = @(@($noButton, $yesButton) | Where-Object { $_ })
        $buttons.Controls.AddRange($all)   # They are placed from the right, so $Yes is on the left and $No on the right
        $layout.Controls.Add($label)
        $layout.Controls.Add($buttons)
        $dlg.Controls.Add($layout)
        $default = $yesButton
        if ($DefaultNo -and $noButton) { $default = $noButton }
        $dlg.AcceptButton = $default
        $dlg.CancelButton = $all[0]
        $dlg.ActiveControl = $default   # Enter presses the button that has the focus, which is the first one in the tab order otherwise
        Set-DialogTheme -Dialog $dlg -Buttons $all
        $dlg.Add_Shown({ param($source) $source.Activate() })   # So that it comes to the front and can be used even when it was opened from a notification
        return $dlg
    }
    catch { $dlg.Dispose(); throw }
}

function Confirm-AndonAction {
    <# Shows a question, and returns $true if $Yes was chosen. Esc and X are $false.
       Without andon-text.ps1, the question could not say what would happen, so it is not asked and the answer is $false.
       $WithoutText asks even then (for the update, which brings the file back) #>
    param([string]$Text, [string]$Title = 'andon', [string]$Yes = (Get-AndonText 'dialog.yes'), [string]$No = (Get-AndonText 'dialog.no'), [switch]$DefaultNo, [switch]$WithoutText)
    if (-not $script:TextLoaded -and -not $WithoutText) {
        Show-AndonMessage -Text 'andon-text.ps1 was not found, so andon cannot explain this option. Install andon again to use it.'
        return $false
    }
    $dlg = New-AndonDialog -Title $Title -Text $Text -Yes $Yes -No $No -DefaultNo:$DefaultNo
    try { return ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::Yes) }
    finally { $dlg.Dispose() }
}

function Show-AndonMessage {
    <# Shows a message, and waits until it is closed #>
    param([string]$Text, [string]$Title = 'andon')
    $dlg = New-AndonDialog -Title $Title -Text $Text -Yes (Get-AndonText 'dialog.ok')
    try { [void]$dlg.ShowDialog() }
    finally { $dlg.Dispose() }
}

function Confirm-AndonUpdate {
    <# Asks whether to update to the new version. $true for "Update". Enter means "Update", and Esc means "Not now" #>
    param($Info)
    return Confirm-AndonAction -Title (Get-AndonText 'update.title') -Text (Get-UpdatePrompt -Version $Info.Version -CurrentVersion $script:AndonVersion) `
        -Yes (Get-AndonText 'update.yes') -No (Get-AndonText 'update.no') -WithoutText
}

$script:Confirming = $false
function Request-AndonUpdate {
    <# A click on the notification, and "Update" in the tray and at the bottom of the window. Asks whether to update, and for "Update", starts downloading the zip.
       While it asks, no second dialog is shown (the tray menu can still be opened then) #>
    if (-not $script:Update -or $script:DownloadTask -or $script:Confirming) { return }
    $script:Confirming = $true
    try {
        if (Confirm-AndonUpdate -Info $script:Update) { Start-AndonUpdate }
    }
    finally { $script:Confirming = $false }
}

function Start-AndonUpdate {
    <# Starts downloading the zip of the new version. Complete-AndonUpdate goes on from there #>
    if (-not $script:Update -or $script:DownloadTask) { return }
    $info = $script:Update
    Set-UpdateAction -Key 'update.preparing' -Version $info.Version -Enabled $false
    try {
        $script:DownloadInfo = $info
        $script:DownloadClient = New-UpdateClient
        $script:DownloadTask = $script:DownloadClient.GetByteArrayAsync($info.ZipUrl)
    }
    catch {
        if ($script:DownloadClient) { $script:DownloadClient.Dispose(); $script:DownloadClient = $null }
        $script:DownloadTask = $null
        Show-UpdateFailure -Info $info -Message $_.Exception.Message
    }
}

function Show-UpdateFailure {
    param($Info, [string]$Message)
    Set-UpdateAction -Key 'update.menu' -Version $Info.Version -Enabled $true
    $script:NoticeKey = $null
    $script:NoticeUpdate = $false
    $tray.ShowBalloonTip(10000, (Get-AndonText 'update.failed'), $Message, [System.Windows.Forms.ToolTipIcon]::Warning)
}

function Complete-AndonUpdate {
    <# Checks and extracts the downloaded zip, starts install.ps1 of the new version in a visible console, and exits andon.
       install.ps1 waits until andon has exited (the mutex is gone), replaces the files, and starts andon again #>
    $task = $script:DownloadTask
    $info = $script:DownloadInfo
    $script:DownloadTask = $null
    try {
        if ($task.Status -ne [System.Threading.Tasks.TaskStatus]::RanToCompletion) {
            $reason = Get-AndonText 'update.downloadFailed'
            if ($task.Exception) { $reason += ': ' + $task.Exception.GetBaseException().Message }
            throw $reason
        }
        $work = New-UpdateWorkDir -Version $info.Version
        $installer = Expand-UpdatePackage -Bytes $task.Result -Sha256 $info.Sha256 -WorkDir $work
        $command = Get-UpdateCommand -InstallScript $installer
        # Start-Process opens a new console (andon's own console is invisible because of --headless).
        # Do not pass the module path of 7 on to 5.1 (for the same reason as in Start-Andon of install.ps1)
        $saved = $env:PSModulePath
        try {
            $env:PSModulePath = $null
            Start-Process -FilePath $command.FilePath -ArgumentList $command.Arguments -WorkingDirectory $env:USERPROFILE
        }
        finally { $env:PSModulePath = $saved }
    }
    catch {
        Show-UpdateFailure -Info $info -Message $_.Exception.Message
        return
    }
    finally {
        if ($script:DownloadClient) { $script:DownloadClient.Dispose(); $script:DownloadClient = $null }
    }
    $script:Exiting = $true
    $form.Close()
}

function Update-UpdateCheck {
    <# Called from the timer. If the zip of an update has been downloaded, goes on with it. Otherwise starts checking for a new version, or looks whether that is done.
       Checks again after 1 hour if the check failed, and after 1 day if it succeeded. A failed check is not announced #>
    param([datetime]$Now)
    if ($script:DownloadTask -and $script:DownloadTask.IsCompleted) { Complete-AndonUpdate; return }
    if ($script:CheckTask) {
        if (-not $script:CheckTask.IsCompleted) { return }   # HttpClient gives up after 30 seconds
        $task = $script:CheckTask
        $script:CheckTask = $null
        try {
            if ($task.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion) {
                $info = Get-UpdateInfo -Release (ConvertFrom-Json -InputObject $task.Result) -CurrentVersion $script:AndonVersion
                $script:NextUpdateCheck = $Now.AddDays(1)
                if ($info) { Show-UpdateAvailable -Info $info }
            }
        }
        finally {
            $script:CheckClient.Dispose()
            $script:CheckClient = $null
        }
        return
    }
    if ($Now -lt $script:NextUpdateCheck) { return }
    # Set the next time first, so that it is not tried at every tick if it cannot be started
    $script:NextUpdateCheck = $Now.AddHours(1)
    $client = New-UpdateClient -Api
    try { $script:CheckTask = $client.GetStringAsync("https://api.github.com/repos/$script:AndonRepository/releases/latest") }
    catch { $client.Dispose(); throw }
    $script:CheckClient = $client
}

function Clear-ListSelection {
    <# Clears the selection in the list. While the list has the focus, a selected row has the highlight color of Windows (blue), and the color of its state is not visible.
       andon can keep the focus after opening a session (for example, if there is no window to bring to the front), so clear it when the action on the row is done #>
    try { (Get-ActiveList).SelectedItems.Clear() } catch { }
}

# A click on a row (Activation = OneClick) opens its session, in both lists.
# After opening, clear the selection (Clear-ListSelection)
$onItemActivate = {
    $e = Get-SelectedEntry
    if ($e) { Invoke-OpenSession -Entry $e; Clear-ListSelection; Update-ListView }
}
$lv.Add_ItemActivate($onItemActivate)
$lvV.Add_ItemActivate($onItemActivate)
$miOpen.Add_Click({
        $e = Get-SelectedEntry
        if ($e) { Invoke-OpenSession -Entry $e; Clear-ListSelection; Update-ListView }
    })
$miRead.Add_Click({
        $e = Get-SelectedEntry
        if ($e) { Set-EntrySeen -Entry $e; Clear-ListSelection; Update-ListView }
    })
# "Ignore" can be chosen for every row. It is checked for an ignored row, and choosing it again undoes it
$miIgnore.Add_Click({
        $e = Get-SelectedEntry
        if ($e) { Set-EntryIgnored -Entry $e -On (-not (Test-EntryIgnored $e)); Update-Flash }
        Clear-ListSelection
        Update-ListView
    })
# "Treat as idle" can be chosen only for a session with only background shells (shell). The check mark shows what applies to that session now
$menu.Add_Opening({
        $e = Get-SelectedEntry
        $miIgnore.Enabled = $null -ne $e
        $miIgnore.Checked = $null -ne $e -and (Test-EntryIgnored $e)
        $isShell = $null -ne $e -and $e.Status -eq 'shell'
        $miShellIdle.Enabled = $isShell
        $miShellIdle.Checked = $isShell -and (Get-ShellIdleChoice -Entry $e -AutoIdle $script:ServerIdle)
    })
$miShellIdle.Add_Click({
        $e = Get-SelectedEntry
        if ($e -and $e.Status -eq 'shell') {
            # Remembered until the session ends (not carried over to a new session that reuses the PID. New-StateEntry)
            $e.ShellOverride = -not (Get-ShellIdleChoice -Entry $e -AutoIdle $script:ServerIdle)
            Update-ShellIdle -Entries @($script:State.Values) -AutoIdle $script:ServerIdle
        }
        Clear-ListSelection
        Update-ListView
    })
$btnRead.Add_Click({ Set-AllRead })
$chkTop.Add_CheckedChanged({
        $form.TopMost = $chkTop.Checked
        Save-WindowSettings
    })
# Save after the window was moved or resized (if it were saved only at exit, it would be lost when the process is stopped)
$form.Add_ResizeEnd({ Save-WindowSettings })

$tray.Add_MouseClick({
        param($source, $mouse)
        if ($mouse.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Switch-AndonWindow }
    })
$tray.Add_BalloonTipClicked({
        if ($script:NoticeUpdate) {
            # For the notification about a new version, ask whether to update, like "Update" in the tray
            Request-AndonUpdate
            return
        }
        $e = $script:State[[string]$script:NoticeKey]
        if ($e) { Invoke-OpenSession -Entry $e; Update-ListView }
    })
$miUpdate.Add_Click({ Request-AndonUpdate })
$btnUpdate.Add_Click({ Request-AndonUpdate })
$miShow.Add_Click({ Show-AndonWindow })
$miTrayRead.Add_Click({ Set-AllRead })
# Read again whenever the menu opens, so that it shows changes such as disabling it in Task Manager or deleting the shortcut by hand
$trayMenu.Add_Opening({
        $available = $false
        $checked = $false
        try {
            $l = $script:LogonLayout
            $available = Test-LogonStartupAvailable -ScriptDir $script:ScriptDir -InstallDir $l.InstallDir -StartMenu $l.StartMenu
            if ($available) { $checked = Get-LogonStartup -Startup $l.Startup -ApprovedKey $l.ApprovedKey }
        }
        catch { $available = $false }   # Do not show it if it cannot be checked
        $miLogon.Visible = $available
        $miLogon.Checked = $checked
        # For the Codex hooks, the setting is simply whether hooks.json has andon's hooks (if they are deleted by hand, the menu shows it the next time)
        $miRepair.Visible = $false
        $miCodex.Visible = $script:CodexHookLoaded
        if ($script:CodexHookLoaded) {
            $codexUsed = $false
            $codexOn = $false
            try {
                $codexUsed = Test-Path -LiteralPath (Get-AndonCodexHome) -PathType Container
                if ($codexUsed) {
                    $json = Read-AndonCodexHooksFile -Path (Get-CodexHooksPath)
                    $codexOn = Test-AndonCodexHooks $json
                    if ($codexOn) {
                        $missing = @(Get-MissingCodexHooks $json)
                        $miRepair.Visible = $missing.Count -gt 0
                        $miRepair.Text = Get-AndonText 'menu.codexRepair' $missing.Count
                    }
                }
            }
            catch { $codexUsed = $false }
            $miCodex.Enabled = $codexUsed
            $miCodex.Checked = $codexOn
        }
        # For the compaction hooks too, the setting is simply whether settings.json has andon's hooks
        if ($script:ClaudeHookLoaded) {
            $compactOn = $false
            try { $compactOn = Test-AndonClaudeHooks (Read-AndonClaudeSettingsFile -Path (Get-ClaudeSettingsPath)) }
            catch { $compactOn = $false }
            $miCompact.Checked = $compactOn
        }
        $miLimits.Checked = $script:LimitsShown
        $miLimits.Enabled = $script:LimitsShown -or [bool]$script:ClaudeExe -or [bool](Find-CodexCommand)
        foreach ($mi in $miThemeItems) { $mi.Checked = ([string]$mi.Tag -eq $script:ThemeChoice) }
        foreach ($mi in $miLanguageItems) { $mi.Checked = ([string]$mi.Tag -eq $script:LanguageChoice) }
        $miHorizontal.Checked = -not $script:Vertical
        $miFolderOnly.Enabled = $script:Vertical
        $miRemaining.Enabled = $script:LimitsShown
        $miServerIdle.Checked = $script:ServerIdle
        $miDevice.Checked = $script:DeviceExport
        $miServerIdle.Enabled = $script:ShellProbeReady   # Cannot be chosen if the type for recognizing dev servers could not be made
        $orcaRunning = $false
        try { $orcaRunning = @(Get-OrcaWindowList).Count -gt 0 } catch { $orcaRunning = $false }
        foreach ($mi in $miLocalSessions.DropDownItems) { $mi.Checked = ($mi.Tag.Mode -eq $script:LocalMode) }
        foreach ($mi in $miOrcaSessions.DropDownItems) { $mi.Checked = ($mi.Tag.Mode -eq $script:OrcaMode) }
        $miOrcaSessions.Visible = $orcaRunning -or $script:OrcaMode -ne $script:ModeShow
        $miOrcaRemote.Visible = $orcaRunning -or @($script:OrcaRemoteIds).Count -gt 0
        $miOrcaRemote.Checked = @($script:OrcaRemoteIds).Count -gt 0
        # While Orca sessions are set to "Hide", the remote ones are not read, so this cannot be chosen (item 6 of D-161)
        $miOrcaRemote.Enabled = $script:OrcaMode -ne $script:ModeHide
    })
# When "Remote Orca servers" opens, get the list of servers and show it. Also show selected ones that are not in the list, so that they can be unselected
$miOrcaRemote.Add_DropDownOpening({
        $miOrcaRemote.DropDownItems.Clear()
        $envs = $null
        try { $envs = Get-OrcaEnvironments } catch { $envs = $null }
        $shown = @{}
        $rows = @()
        foreach ($e in @($envs)) { if ($e) { $rows += [pscustomobject]@{ Id = $e.Id; Name = $e.Name; Text = $e.Name }; $shown[$e.Id] = $true } }
        foreach ($id in @($script:OrcaRemoteIds)) {
            if (-not $shown.ContainsKey($id)) { $rows += [pscustomobject]@{ Id = $id; Name = ''; Text = (Get-AndonText 'orca.notFound' $id) } }
        }
        if ($rows.Count -eq 0) {
            $text = Get-AndonText 'orca.noServers'
            if ($null -eq $envs) { $text = Get-AndonText 'orca.listFailed' }
            $none = $miOrcaRemote.DropDownItems.Add($text)
            $none.Enabled = $false
            return
        }
        foreach ($row in $rows) {
            $mi = New-Object System.Windows.Forms.ToolStripMenuItem(([string]$row.Text).Replace('&', '&&'))
            $mi.Tag = $row
            $mi.Checked = @($script:OrcaRemoteIds) -ccontains $row.Id
            $mi.Add_Click({
                    param($source)
                    $row = $source.Tag
                    $select = -not $source.Checked
                    if ($select) {
                        if (-not (Confirm-AndonAction -Text (Get-AndonText 'orca.ask' $row.Name) -DefaultNo)) { return }
                    }
                    try { Set-OrcaRemoteSelected -EnvId $row.Id -EnvName $row.Name -Selected $select } catch { }
                })
            [void]$miOrcaRemote.DropDownItems.Add($mi)
        }
    })
# When a theme is chosen, remember it and repaint
foreach ($mi in $miThemeItems) {
    $mi.Add_Click({
            param($source)
            $script:ThemeChoice = [string]$source.Tag
            try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ Theme = [array]::IndexOf($script:ThemeChoices, $script:ThemeChoice) }) }
            catch { }   # Change the colors of this andon even if it cannot be remembered
            Update-AndonTheme
        })
}

function Update-AndonLanguage {
    <# Decides the language again after the user's choice changed, and writes every text again if it is different #>
    $language = Resolve-AndonLanguage -Choice $script:LanguageChoice -WindowsLanguage $script:WindowsLanguage
    if ($language -ceq $script:AndonLanguage) { return }
    $script:AndonLanguage = $language
    foreach ($t in $script:TextTargets) { $t.Target.Text = Get-AndonText $t.Key }
    Update-ActionWidths
    $lv.Columns[0].Width = [int]((Get-StatusColumnWidth) * $scale)
    if ($script:StatusLine) { $lblStatus.Text = Get-AndonText $script:StatusLine[0] $script:StatusLine[1] }
    if ($script:UpdateAction) { Set-UpdateAction -Key $script:UpdateAction[0] -Version $script:UpdateAction[1] -Enabled $miUpdate.Enabled }
    Update-LimitTitles $script:LimitStates
    try { Hide-HoverTip } catch { }
    Update-ListView   # also the window title, the limits and the external device
}
foreach ($mi in $miLanguageItems) {
    $mi.Add_Click({
            param($source)
            $script:LanguageChoice = [string]$source.Tag
            try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ Language = [array]::IndexOf($script:AndonLanguageChoices, $script:LanguageChoice) }) }
            catch { }   # the current andon changes its language even if the choice cannot be saved
            Update-AndonLanguage
        })
}
# When "Treat dev servers as idle" is switched, remember it and make the list again (sessions with a choice in the menu of the row stay as they are)
$miServerIdle.Add_Click({
        $script:ServerIdle = -not $script:ServerIdle
        try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ ServerIdle = [int]$script:ServerIdle }) }
        catch { }   # Change what this andon shows even if it cannot be remembered
        Update-ShellIdle -Entries @($script:State.Values) -AutoIdle $script:ServerIdle
        Update-ListView
    })
# When "Show on a USB device" is switched, remember it. On: write the state at once and start the bridge. Off: delete the state and stop the bridge
$miDevice.Add_Click({
        $script:DeviceExport = -not $script:DeviceExport
        try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ DeviceExport = [int]$script:DeviceExport }) }
        catch { }   # Change what this andon shows even if it cannot be remembered
        if ($script:DeviceExport) { Update-ListView } else { Remove-AndonDeviceState }
        try { Sync-DeviceBridge } catch { }
    })
$miFolderOnly.Add_Click({ Update-ListView })
$miRemaining.Add_Click({ Update-LimitLayout -Width $form.ClientSize.Width })
# When the layout is switched, remember it and swap the lists
$miHorizontal.Add_Click({
        $script:Vertical = -not $script:Vertical
        try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ Vertical = [int]$script:Vertical }) }
        catch { }   # Change what this andon shows even if it cannot be remembered
        Update-ListLayout
    })
# When the treatment of a group is chosen, remember it and make the list again. For notifications, it applies from the next one.
# With "Hide", also stop the flashing of the sessions in that group. When it is changed from "Hide", mark what finished in the meantime as read (items 4 and 5 of D-161)
function Set-GroupMode {
    param([string]$Group, [int]$Mode)
    $prev = $script:LocalMode
    $name = 'LocalSessions'
    if ($Group -eq 'orca') { $prev = $script:OrcaMode; $name = 'OrcaSessions' }
    if ($prev -eq $Mode) { return }
    if ($Group -eq 'orca') { $script:OrcaMode = $Mode } else { $script:LocalMode = $Mode }
    try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ $name = $Mode }) }
    catch { }   # Change how this andon treats them even if it cannot be remembered
    if ($prev -eq $script:ModeHide) { [void](Clear-GroupUnread -Entries @($script:State.Values) -Group $Group) }
    Update-Flash
    Update-ListView
}
foreach ($mi in @($miLocalSessions.DropDownItems) + @($miOrcaSessions.DropDownItems)) {
    $mi.Add_Click({
            param($source)
            Set-GroupMode -Group ([string]$source.Tag.Group) -Mode ([int]$source.Tag.Mode)
        })
}
$miLogon.Add_Click({
        $l = $script:LogonLayout
        $enable = -not $miLogon.Checked
        try { Set-LogonStartup -Enabled $enable -StartMenu $l.StartMenu -Startup $l.Startup -ApprovedKey $l.ApprovedKey }
        catch {
            $what = Get-AndonText 'notice.logonOffFailed'
            if ($enable) { $what = Get-AndonText 'notice.logonOnFailed' }
            $script:NoticeKey = $null   # A click on this notification opens nothing
            $script:NoticeUpdate = $false
            $tray.ShowBalloonTip(10000, $what, $_.Exception.Message, [System.Windows.Forms.ToolTipIcon]::Warning)
        }
    })
$miDaemon.Add_Click({
        $enabled = -not $script:UseDaemon
        if ($enabled) {
            if (-not (Confirm-AndonAction -Text (Get-AndonText 'codex.daemonAsk') -DefaultNo)) { return }
        }
        try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ UseDaemon = [int]$enabled }) }
        catch {
            Show-AndonMessage -Text (Get-AndonText 'codex.daemonSaveFailed')
            return
        }
        $script:UseDaemon = $enabled
        $miDaemon.Checked = $enabled
        $script:NextDaemonTry = [datetime]::MinValue
        if (-not $enabled) { Disconnect-CodexDaemon; Update-ListView }
    })
# When the limits are switched, remember it and show or hide the lines at the bottom. Before showing them, explain what runs and what it connects to, and ask
$miLimits.Add_Click({
        $enabled = -not $script:LimitsShown
        if ($enabled) {
            if (-not (Confirm-AndonAction -Text (Get-AndonText 'limit.ask'))) { return }
        }
        $script:LimitsShown = $enabled
        try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ Limits = [int]$enabled }) }
        catch { }   # Change what this andon shows even if it cannot be remembered
        try { Set-LimitsShown $enabled } catch { }
    })
$miDiagnostics.Add_Click({
        $count = @($script:State.Keys | Where-Object { Test-CodexKey $_ }).Count
        $report = Get-CodexDiagnostics -Path (Get-CodexHooksPath) -Dir $script:CodexStateDir -Count $count
        $phase = 'codex.daemonOff'
        if ($script:UseDaemon) {
            $phase = 'codex.daemonNone'
            if ($script:DaemonConnection) {
                $phase = if ($script:DaemonConnection.Client.Ready) { 'codex.daemonReady' } else { 'codex.daemonConnecting' }
            }
        }
        Show-AndonMessage -Text ($report + "`n" + (Get-AndonText 'codex.checkDaemon' (Get-AndonText $phase))) -Title (Get-AndonText 'codex.checkTitle')
    })
$miRepair.Add_Click({
        try { Set-CodexHooksEnabled -Enabled $true -MissingOnly }
        catch { Show-AndonMessage -Text (Get-AndonText 'codex.repairFailed') }
    })
$miCodex.Add_Click({
        $enable = -not $miCodex.Checked
        try { Set-CodexHooksEnabled -Enabled $enable }
        catch {
            $what = Get-AndonText 'notice.codexRemoveFailed'
            if ($enable) { $what = Get-AndonText 'notice.codexAddFailed' }
            $script:NoticeKey = $null   # A click on this notification opens nothing
            $script:NoticeUpdate = $false
            $tray.ShowBalloonTip(10000, $what, $_.Exception.Message, [System.Windows.Forms.ToolTipIcon]::Warning)
        }
    })
$miCompact.Add_Click({
        $enable = -not $miCompact.Checked
        try { Set-ClaudeCompactHookEnabled -Enabled $enable }
        catch {
            $what = Get-AndonText 'notice.claudeRemoveFailed'
            if ($enable) { $what = Get-AndonText 'notice.claudeAddFailed' }
            $script:NoticeKey = $null   # A click on this notification opens nothing
            $script:NoticeUpdate = $false
            $tray.ShowBalloonTip(10000, $what, $_.Exception.Message, [System.Windows.Forms.ToolTipIcon]::Warning)
        }
    })
$miExit.Add_Click({
        $script:Exiting = $true
        $form.Close()
    })
# When minimized, hide it in the tray (it is not on the taskbar, so a minimized window would stay in the corner of the screen)
$form.Add_Resize({
        if ($form.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized) { $form.Hide() }
    })
# When hidden, forget the row under the mouse in the vertical list, and close the window with the contents of the row (MouseLeave may not arrive when hiding)
$form.Add_VisibleChanged({
        if (-not $form.Visible) {
            $script:VerticalHot = -1
            try { Clear-HoverRow } catch { }
        }
    })
# X and Alt+F4 (SC_CLOSE) hide andon in the tray without exiting. To exit, use the tray menu.
# At sign-out, and when another program closes it with WM_CLOSE (such as taskkill), it is not UserClosing, so andon exits
$form.Add_FormClosing({
        param($source, $closing)
        if ($closing.CloseReason -eq [System.Windows.Forms.CloseReason]::UserClosing -and -not $script:Exiting) {
            $closing.Cancel = $true
            $form.Hide()
            return
        }
        Save-WindowSettings   # Save before exiting
        Remove-AndonDeviceState   # Delete the state that was written, so that an old state does not stay on an external device
    })

$script:PollTask = $null
$script:PollProc = $null
$script:PollStartTime = $null
$script:LastSignature = $null
$script:NextPoll = Get-Date
$script:NextRender = Get-Date

# The timer that waits for Orca's CLI (Start-OrcaTabSwitch starts it, and it stops when done). Shorter than the timer that watches the states, so that the tab switches quickly
$script:OrcaTimer = New-Object System.Windows.Forms.Timer
$script:OrcaTimer.Interval = 100
$script:OrcaTimer.Add_Tick({
        try { Update-OrcaTabSwitch -Now (Get-Date) }
        catch {
            Stop-OrcaTabSwitch
            $script:OrcaTimer.Stop()
        }
    })

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = $ScanMs
$timer.Add_Tick({
        # The signal of install.ps1. Exit as with "Exit" in the tray
        if ($script:ExitEvent -and $script:ExitEvent.WaitOne(0)) {
            $script:Exiting = $true
            $form.Close()
            return
        }
        # The part for claude agents --json below returns halfway, so do this before it. If it fails, go on showing the states
        if ($script:UpdateEnabled) {
            try { Update-UpdateCheck -Now (Get-Date) } catch { }
            if ($script:Exiting) { return }   # install.ps1 of the new version was started, and andon is about to exit
        }
        # The bridge to external devices. Start it again if it ended. If this fails, go on showing the states
        try { Sync-DeviceBridge } catch { }
        # With "Match Windows", check every 2 seconds whether the app mode of Windows changed. If this fails, go on showing the states
        if ($script:ThemeChoice -eq 'System' -and (Get-Date) -ge $script:NextThemeCheck) {
            $script:NextThemeCheck = (Get-Date).AddSeconds(2)
            try { Update-AndonTheme } catch { }
        }
        try {
            $now = Get-Date
            Update-Flash
            # Mark the sessions as seen whose window the user brought to the front. If this fails, go on showing the states
            try { if (Update-SeenByForeground -Now $now) { Update-ListView } } catch { }
            # Codex sessions. The part for claude agents --json below returns halfway, so do this before it.
            # If this fails, go on showing the Claude sessions (it is read again the next time)
            try {
                $codex = Update-Codex -Now $now
                if ($codex.Changed) {
                    Update-ListView
                    $script:NextRender = $now.AddSeconds(5)
                }
                if ($codex.Alert) { Invoke-Alert -Now $now }
            }
            catch { $script:CodexSignature = $null }
            try {
                $daemon = Update-CodexDaemon $now
                if ($daemon.Changed) { Update-ListView }
                if ($daemon.Alert) { Invoke-Alert -Now $now }
            }
            catch {
                Disconnect-CodexDaemon
                $script:NextDaemonTry = $now.AddSeconds(30)
            }
            # The held permission requests that the daemon could not confirm. Announce them even if something above failed (D-244)
            try {
                if (Resolve-CodexHolds $now) {
                    Update-ListView
                    Invoke-Alert -Now $now
                }
            }
            catch { }
            # Remote Orca sessions. If this fails, go on showing the other sessions
            try {
                $remote = Update-OrcaRemote -Now $now
                if ($remote.Changed) {
                    Update-ListView
                    $script:NextRender = $now.AddSeconds(5)
                }
                if ($remote.Alert) { Invoke-Alert -Now $now }
            }
            catch { try { Stop-OrcaRemotePoll } catch { } }
            # The usage limits. Not asked for while andon is hidden, but when it is shown again. If this fails, go on showing the list
            foreach ($limit in $script:LimitStates) {
                try {
                    $changed = Update-LimitState -State $limit -Now $now -Wanted $form.Visible -Start {
                        param($State)
                        Start-LimitPoll -Agent $State.Agent -Exe $State.Exe -Now (Get-Date) -Version $script:AndonVersion
                    }
                    if ($changed) { Update-LimitLayout -Width $form.ClientSize.Width }
                }
                catch { }
            }
            if ($script:PollTask) {
                if (-not $script:PollTask.IsCompleted) {
                    if (($now - $script:PollStarted).TotalSeconds -gt 30) {
                        try { Stop-ProcessTree -Id $script:PollProc.Id -StartTime $script:PollStartTime } catch { }
                        $script:PollProc.Dispose()
                        $script:PollProc = $null
                        $script:PollTask = $null
                        $script:NextPoll = $now.AddSeconds(5)
                        Set-StatusLine 'window.claudeSilent'
                    }
                    return
                }
                $json = $script:PollTask.Result
                $script:PollTask = $null
                $script:PollProc.Dispose()
                $script:PollProc = $null
                # The records of compactions (written by andon's hook). If they cannot be read, go on as if there were none
                $compactions = $null
                if ($script:ClaudeStateDir) {
                    try { $compactions = Read-AndonClaudeCompactions -Dir $script:ClaudeStateDir -Now $now } catch { $compactions = $null }
                }
                $alert = Update-SessionState -Sessions (Select-ForeignSession (ConvertFrom-SessionJson $json) $script:LimitSessionIds) -Now $now -SessionsDir $script:SessionsDir -Compactions $compactions
                foreach ($e in $script:State.Values) {
                    # The command line does not change, so look at it once, only for new sessions. If it cannot be read, treat the session as an ordinary one
                    if ($null -eq $e.Sdk) { $e.Sdk = Test-SdkCommandLine (Get-ProcessCommandLine -Id $e.Key) }
                }
                # Check whether sessions with only background shells have a dev server, and decide whether to show them as idle after they are seen (D-171, D-172).
                # If this fails, go on with the list
                if ($script:ShellProbeReady) {
                    try {
                        Update-ServerShells -Entries @($script:State.Values) -GetProcesses { [AndonShellProbe]::GetProcesses() } `
                            -GetListening { [AndonShellProbe]::GetListeningProcessIds() }
                    }
                    catch { }
                }
                Update-ShellIdle -Entries @($script:State.Values) -AutoIdle $script:ServerIdle
                Update-ListView
                $script:NextRender = $now.AddSeconds(5)
                Set-StatusLine 'window.refreshed' $now.ToString('HH:mm:ss')
                if ($alert) { Invoke-Alert -Now $now }
                $script:NextPoll = $now.AddSeconds($FallbackSec)
                return
            }

            $sig = if ($script:ClaudeExe) { Get-SessionSignature -Path $script:SessionsDir } else { '' }
            # Also refresh at once when a record of a compaction changed (so that its end is seen within 5 seconds)
            if ($sig -and $script:ClaudeStateDir) { $sig += '#' + (Get-SessionSignature -Path $script:ClaudeStateDir) }
            if (Test-ClaudePollDue $script:ClaudeExe $sig $script:LastSignature $now $script:NextPoll) {
                $script:LastSignature = $sig
                Start-Poll
                return
            }
            if (-not $script:ClaudeExe) { Set-StatusLine 'window.noClaude' }
            if ($now -ge $script:NextRender) {
                Update-ListView   # Only update the elapsed times
                $script:NextRender = $now.AddSeconds(5)
            }
        }
        catch {
            $script:PollTask = $null
            if ($script:PollProc) {
                try { $script:PollProc.Dispose() } catch { }
                $script:PollProc = $null
            }
            $script:NextPoll = (Get-Date).AddSeconds(5)
            Set-StatusLine 'window.error' $_.Exception.Message
        }
    })

$form.Add_FormClosed({
        $timer.Stop()
        Disconnect-CodexDaemon
        $script:OrcaTimer.Stop()
        try { Stop-OrcaTabSwitch } catch { }
        try { Stop-OrcaRemotePoll } catch { }
        try { Stop-Limits } catch { }
        # Stop it before releasing the mutex, so that it does not collide with the bridge of an andon that starts next
        try { Stop-DeviceBridge -Bridge $script:DeviceBridge } catch { }
        # Also clean up the window with the contents of the row
        $hoverShowTimer.Stop()
        $hoverHideTimer.Stop()
        if ($script:HoverTip) { try { $script:HoverTip.Dispose() } catch { } }
        # Without this, the icon would stay in the tray until the mouse moves over it
        $tray.Visible = $false
        $tray.Dispose()
        $counterFont.Dispose()
        if ($script:AppIcon) { $script:AppIcon.Dispose() }
        if ($script:PollProc -and -not $script:PollProc.HasExited) { try { Stop-ProcessTree -Id $script:PollProc.Id -StartTime $script:PollStartTime } catch { } }
        foreach ($client in @($script:CheckClient, $script:DownloadClient)) { if ($client) { try { $client.Dispose() } catch { } } }
        $script:Mutex.ReleaseMutex()
        $script:Mutex.Dispose()
        if ($script:ExitEvent) { $script:ExitEvent.Dispose() }
    })

# The lines of the usage limits (off by default)
$script:LimitsShown = [bool]$script:Settings.Limits
try { Set-LimitsShown $script:LimitsShown } catch { }
# Paint with the remembered theme. If this fails, andon runs with the default look
try { Update-AndonTheme -Force } catch { }
$tray.Visible = $true
$timer.Start()
# ShowDialog would end when the window is hidden, so run it with Application.Run, so that it can be hidden in the tray
[System.Windows.Forms.Application]::Run($form)
