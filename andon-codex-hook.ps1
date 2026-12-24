#Requires -Version 5.1
<#
.SYNOPSIS
    Called from the hooks of Codex (OpenAI's Codex CLI). Writes the state of a session to andon's folder.

.DESCRIPTION
    andon gets the state of Codex sessions from Codex's hooks (D-109). At each event, Codex runs the command in ~/.codex/hooks.json
    and passes the details of the event as JSON on standard input. This script writes only the following to
    %LOCALAPPDATA%\andon\codex\<session ID>.json. andon watches that folder and shows the sessions in its list.

    - The session ID, the state (running, waiting for permission, finished, idle), the working folder, and the time of the event
    - The Codex process that runs the session (PID, start time, and whether it is the VS Code extension). Looked up only at the first event of a session

    When a session ends, the record is replaced with an "ended" mark (only the ID, ended, and the time). Hooks run in the background, so an
    event from before the end can arrive late, and if the record were just deleted, the ended session would come back (D-231).
    andon deletes the mark after 5 minutes.

    It does not write prompts, commands or replies. It prints nothing (Codex passes the output of SessionStart and some others to the model).
    It is registered in hooks.json with async: true, so Codex does not wait for it to finish, and it cannot take part in decisions such as permissions
    (only for SessionEnd, Codex waits up to 3 seconds even with async, and then stops it. Checked in the source of Codex 0.177.3).

    andon.ps1 and install.ps1 dot-source this file for the functions that add andon's hooks to hooks.json and remove them.

.EXAMPLE
    Example: '{"session_id":"s1","hook_event_name":"UserPromptSubmit","cwd":"C:\\work"}' | powershell.exe -NoProfile -File .\andon-codex-hook.ps1
#>

# ---------------------------------------------------------------------------
# Places, and what goes into hooks.json
# ---------------------------------------------------------------------------

# The events that andon uses (D-111, D-115). It does not use PreToolUse and PostToolUse
$script:AndonCodexHookEvents = @('SessionStart', 'UserPromptSubmit', 'PermissionRequest', 'PreModelRequest', 'Stop', 'Interrupt', 'SessionEnd')
# andon's hooks are recognized by this name in the command
$script:AndonCodexHookName = 'andon-codex-hook.ps1'
# The mutex to hold while reading and writing a record (so that hooks do not overlap with each other or with andon reading)
$script:AndonCodexLockName = 'Local\andon-codex'

function Get-AndonCodexHome {
    <# The folder of Codex's settings: CODEX_HOME if it is set, ~/.codex otherwise #>
    if ($env:CODEX_HOME) { return $env:CODEX_HOME }
    return Join-Path $env:USERPROFILE '.codex'
}

function Get-AndonCodexStateDir {
    <# The folder of the records that the hook writes and andon reads. Outside andon's own folder, so that an update does not delete them #>
    param([string]$LocalAppData = $env:LOCALAPPDATA)
    return Join-Path $LocalAppData 'andon\codex'
}

function Get-AndonCodexHookCommand {
    <# The command for hooks.json. Codex runs hook commands with PowerShell (checked on 2026-11-07).
       The path is in single quotes (so that $ and the like are not expanded; a single quote is doubled). To not depend on the execution policy,
       it starts Windows PowerShell 5.1 with -ExecutionPolicy Bypass #>
    param([string]$ScriptPath)
    return "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File '{0}'" -f $ScriptPath.Replace("'", "''")
}

function Get-AndonCodexHookText {
    <# The text of an error, from andon-text.ps1 when andon or install.ps1 has loaded it. Codex runs this script alone;
       nothing is shown then, so the key is enough #>
    param([string]$Key, [object[]]$Values = @())
    if (Get-Command Get-AndonText -CommandType Function -ErrorAction SilentlyContinue) { return Get-AndonText $Key $Values }
    return (@($Key) + $Values) -join ' '
}

function Test-AndonCodexHandler {
    <# Whether a handler in hooks.json is andon's hook #>
    param($Handler)
    if ($null -eq $Handler) { return $false }
    $p = $Handler.PSObject.Properties['command']
    if (-not $p) { return $false }
    return ([string]$p.Value).IndexOf($script:AndonCodexHookName, [StringComparison]::OrdinalIgnoreCase) -ge 0
}

function ConvertFrom-AndonCodexHooksJson {
    <# Reads the contents of hooks.json. If empty, returns empty hooks. Throws if the text is not valid JSON (so that andon reports it without touching the file) #>
    param([string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { return [pscustomobject]@{ hooks = [pscustomobject]@{} } }
    $root = ConvertFrom-Json -InputObject $Json -ErrorAction Stop
    if ($null -eq $root -or $root -is [array] -or $root -is [string] -or $root -is [ValueType]) { throw (Get-AndonCodexHookText 'hook.rootNotObject' 'hooks.json') }
    if (-not $root.PSObject.Properties['hooks']) { $root | Add-Member -NotePropertyName hooks -NotePropertyValue ([pscustomobject]@{}) }
    elseif ($null -eq $root.hooks -or $root.hooks -is [array] -or $root.hooks -is [string] -or $root.hooks -is [ValueType]) { throw (Get-AndonCodexHookText 'hook.hooksNotObject' 'hooks.json') }
    return $root
}

function Remove-AndonCodexHandlers {
    <# Removes andon's hooks from the parsed hooks.json ($Root), and also groups and events that become empty. Leaves the events in $ExceptEvents alone.
       The order of the other groups does not change, but those after andon's hook move forward
       (Codex remembers which hooks are trusted by their position in the event and their contents, so a hook that moves has to be trusted again. D-116) #>
    param($Root, [string[]]$ExceptEvents = @())
    foreach ($ev in @($Root.hooks.PSObject.Properties)) {
        if ($ExceptEvents -contains $ev.Name) { continue }
        $groups = @($ev.Value)
        $keep = @()
        $changed = $false
        foreach ($g in $groups) {
            $hp = $null
            if ($null -ne $g) { $hp = $g.PSObject.Properties['hooks'] }
            if (-not $hp) { $keep += , $g; continue }
            $handlers = @($hp.Value)
            $rest = @($handlers | Where-Object { -not (Test-AndonCodexHandler $_) })
            if ($rest.Count -eq $handlers.Count) { $keep += , $g; continue }
            $changed = $true
            if ($rest.Count -eq 0) { continue }
            $g.hooks = $rest
            $keep += , $g
        }
        if (-not $changed) { continue }
        if ($keep.Count -eq 0) { $Root.hooks.PSObject.Properties.Remove($ev.Name) }
        else { $Root.hooks.($ev.Name) = $keep }
    }
}

function ConvertTo-AndonCodexHooksText {
    param($Root)
    return (ConvertTo-Json -InputObject $Root -Depth 32) + "`n"
}

function Add-AndonCodexHooks {
    <# Returns the contents of hooks.json ($Json) with andon's hooks added. Does not change the position of other hooks (item 8 of D-115, D-116).
       - In an event without andon's hook, adds andon's group at the end.
       - In an event that already has andon's hook, rewrites it in place (for example, when the path changed. Removing and adding it would move the hooks after it).
         If there are two or more of andon's hooks, keeps only the first.
       - Removes andon's hooks from events that andon no longer uses #>
    param([string]$Json, [string]$Command, [switch]$MissingOnly)
    $root = ConvertFrom-AndonCodexHooksJson $Json
    $events = $script:AndonCodexHookEvents
    if ($MissingOnly) {
        $events = @(Get-MissingCodexHooks $Json)
        if (-not $events.Count -or -not (Test-AndonCodexHooks $Json)) { return $Json }
    }
    else { Remove-AndonCodexHandlers $root -ExceptEvents $events }
    foreach ($ev in $events) {
        # Codex limits SessionEnd and Interrupt to 3 seconds (a longer value is cut to 3 seconds)
        $timeout = 30
        if ($ev -eq 'SessionEnd' -or $ev -eq 'Interrupt') { $timeout = 3 }
        $handler = [pscustomobject][ordered]@{ type = 'command'; command = $Command; async = $true; timeout = $timeout }
        $p = $root.hooks.PSObject.Properties[$ev]
        if (-not $p) {
            $root.hooks | Add-Member -NotePropertyName $ev -NotePropertyValue @([pscustomobject]@{ hooks = @($handler) })
            continue
        }
        $groups = @($p.Value)
        $found = $false
        $keep = @()
        foreach ($g in $groups) {
            $hp = $null
            if ($null -ne $g) { $hp = $g.PSObject.Properties['hooks'] }
            if (-not $hp) { $keep += , $g; continue }
            $handlers = @()
            foreach ($h in @($hp.Value)) {
                if (-not (Test-AndonCodexHandler $h)) { $handlers += , $h; continue }
                if ($found) { continue }   # Leave out the second and later of andon's hooks
                $handlers += , $handler
                $found = $true
            }
            if ($handlers.Count -eq 0) { continue }
            $g.hooks = $handlers
            $keep += , $g
        }
        if (-not $found) { $keep += , ([pscustomobject]@{ hooks = @($handler) }) }
        $root.hooks.$ev = $keep
    }
    return ConvertTo-AndonCodexHooksText $root
}

function Get-AndonCodexHooksShifted {
    <# Outputs the names of the events in which removing andon's hook would move other hooks forward (and Codex would ask to trust them again):
       the events that have another hook after andon's hook. Outputs nothing if the text cannot be read.
       The caller uses @(...) (an empty array if there are none) #>
    param([string]$Json)
    $result = @()
    try { $root = ConvertFrom-AndonCodexHooksJson $Json }
    catch { return }
    foreach ($ev in $root.hooks.PSObject.Properties) {
        $seenAndon = $false
        $shifted = $false
        foreach ($g in @($ev.Value)) {
            if ($null -eq $g -or -not $g.PSObject.Properties['hooks']) { continue }
            foreach ($h in @($g.hooks)) {
                if (Test-AndonCodexHandler $h) { $seenAndon = $true }
                elseif ($seenAndon) { $shifted = $true }
            }
        }
        if ($shifted) { $result += $ev.Name }
    }
    return $result
}

function Remove-AndonCodexHooks {
    <# Returns the contents of hooks.json ($Json) without andon's hooks #>
    param([string]$Json)
    $root = ConvertFrom-AndonCodexHooksJson $Json
    Remove-AndonCodexHandlers $root
    return ConvertTo-AndonCodexHooksText $root
}

function Get-MissingCodexHooks {
    param([string]$Json)
    $root = ConvertFrom-AndonCodexHooksJson $Json
    foreach ($ev in $script:AndonCodexHookEvents) {
        $found = $false
        foreach ($group in @($root.hooks.$ev)) {
            foreach ($handler in @($group.hooks)) {
                if (Test-AndonCodexHandler $handler) { $found = $true; break }
            }
        }
        if (-not $found) { $ev }
    }
}

function Test-AndonCodexHooks {
    <# Whether the contents of hooks.json have andon's hook. $false if they cannot be read #>
    param([string]$Json)
    try { $root = ConvertFrom-AndonCodexHooksJson $Json }
    catch { return $false }
    foreach ($ev in $root.hooks.PSObject.Properties) {
        foreach ($g in @($ev.Value)) {
            if ($null -eq $g -or -not $g.PSObject.Properties['hooks']) { continue }
            foreach ($h in @($g.hooks)) { if (Test-AndonCodexHandler $h) { return $true } }
        }
    }
    return $false
}

function Read-AndonCodexHooksFile {
    <# The contents of hooks.json, or an empty string if there is no file #>
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    return [IO.File]::ReadAllText($Path, (New-Object System.Text.UTF8Encoding($false)))
}

function Set-AndonCodexHooks {
    <# Adds andon's hooks to hooks.json ($Enabled) or removes them. Makes a copy (hooks.json.andon-backup) before changing the file.
       Throws without touching hooks.json if it is not valid JSON. Writes nothing if nothing has to change. Keeps the file even if it becomes empty #>
    param([bool]$Enabled, [string]$Path, [string]$Command, [switch]$MissingOnly)
    $old = Read-AndonCodexHooksFile -Path $Path
    if (-not $Enabled -and -not (Test-AndonCodexHooks $old)) { return }
    if ($Enabled) { $new = Add-AndonCodexHooks -Json $old -Command $Command -MissingOnly:$MissingOnly }
    else { $new = Remove-AndonCodexHooks -Json $old }
    if ($new -ceq $old) { return }
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (Test-Path -LiteralPath $Path -PathType Leaf) { [IO.File]::WriteAllText("$Path.andon-backup", $old, $utf8) }
    [IO.File]::WriteAllText($Path, $new, $utf8)
}

# ---------------------------------------------------------------------------
# The hook itself (decides the state to write from the event)
# ---------------------------------------------------------------------------

function Test-AndonCodexThreadId {
    <# Whether the text has the form of a subagent's thread ID (starts with a letter or digit, and up to 128 letters, digits, and . _ -) #>
    param([string]$Id)
    return $Id -match '^[A-Za-z0-9][A-Za-z0-9._-]{0,127}\z'
}

function ConvertFrom-AndonCodexHookEvent {
    <# Decides which event to apply to the record from the JSON that the hook received ($Payload). $null for anything else.
       SessionStart makes an idle record only if there is none yet (it happens at almost the same time as UserPromptSubmit of the first prompt, and the order can change).
       Stop means finished. The Stop of a subagent (with agent_id or agent_type) arrives with the ID of the parent session, so it is not applied.
       The PermissionRequest of a subagent also arrives with the ID of the parent, so AgentId gets the thread ID of the subagent (agent_id)
       (andon uses it to ask the shared daemon whether it is waiting for the user. D-261). "-" if there is no ID or it has another form. The type is not written.
       Interrupt means idle (and read). SessionEnd means ended (the record is replaced with the ended mark) #>
    param($Payload)
    if ($null -eq $Payload) { return $null }
    $session = [string]$Payload.session_id
    # The ID becomes a file name, so allow only letters, digits, and . _ -
    if ($session -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,127}\z') { return $null }
    $e = [pscustomobject]@{
        SessionId = $session; Status = ''; WaitingFor = ''; Done = $false; Interrupted = $false; CreateOnly = $false
        Turn = [string]$Payload.turn_id; Cwd = [string]$Payload.cwd; AgentId = ''
    }
    switch ([string]$Payload.hook_event_name) {
        'SessionStart' { $e.Status = 'idle'; $e.CreateOnly = $true }
        'UserPromptSubmit' { $e.Status = 'busy' }
        'PreModelRequest' {
            # Clear a permission request only when the parent starts the next inference in the same turn
            if (-not $e.Turn -or $Payload.agent_id -or $Payload.agent_type) { return $null }
            $e.Status = 'busy'
            $e | Add-Member -NotePropertyName ModelRequest -NotePropertyValue $true
        }
        'PermissionRequest' {
            $e.Status = 'waiting'; $e.WaitingFor = 'permission prompt'
            if ([string]$Payload.agent_id -or [string]$Payload.agent_type) {
                $e.AgentId = if (Test-AndonCodexThreadId ([string]$Payload.agent_id)) { [string]$Payload.agent_id } else { '-' }
            }
        }
        'Stop' {
            if ([string]$Payload.agent_id -or [string]$Payload.agent_type) { return $null }
            $e.Status = 'idle'; $e.Done = $true
        }
        'Interrupt' { $e.Status = 'idle'; $e.Interrupted = $true }
        'SessionEnd' { $e.Status = 'ended' }
        default { return $null }
    }
    return $e
}

function Get-AndonCodexEndMargin {
    <# How much to subtract from the time of $Entry (an event or a record) when comparing it with an end (SessionEnd), in ticks: 2 seconds for finished, waiting
       for permission, and interrupted, 0 for the others. Hooks for events at almost the same time can start in another order (a few milliseconds apart).
       In a resumed session, these three happen only after a prompt was sent, so one within 2 seconds after an end belongs to the session that ended (D-232) #>
    param($Entry)
    if ($Entry.CreateOnly -or @('waiting', 'idle') -notcontains [string]$Entry.Status) { return [long]0 }
    return [long](2 * [TimeSpan]::TicksPerSecond)
}

function Add-AndonCodexAsk {
    <# Returns the record ($Current, or $null if there is none) with the permission request of a subagent ($Event) added, or $null to write nothing.
       It adds only AgentAsks (thread ID and the last time it asked for permission, the newest 8), and does not change the state of the parent.
       Subagents run side by side, so there is one entry per ID. If a request from before the parent finished arrives late, nothing is written.
       Without a record, the parent is assumed to have been running (with a time just before the request) #>
    param($Current, $Event, [long]$At, $HostInfo)
    $asks = [ordered]@{}
    if ($Current) {
        if ([string]$Current.Status -eq 'idle' -and -not $Current.CreateOnly -and [long]$Current.At -ge $At) { return $null }
        if ($Current.AgentAsks) { foreach ($p in $Current.AgentAsks.PSObject.Properties) { $asks[$p.Name] = [long]$p.Value } }
        if ($asks.Contains($Event.AgentId)) {
            if ($asks[$Event.AgentId] -ge $At) { return $null }
            $asks.Remove($Event.AgentId)
        }
        $state = $Current | Select-Object -Property * -ExcludeProperty AgentAsks
    }
    else {
        $state = [pscustomobject][ordered]@{
            SessionId = $Event.SessionId; Status = 'busy'; WaitingFor = ''; Done = $false; Interrupted = $false; CreateOnly = $false
            Turn = ''; Cwd = $Event.Cwd; At = $At - 1; HostPid = 0; HostStart = [long]0; HostKind = ''
        }
    }
    if ([int]$state.HostPid -le 0 -and $HostInfo) {
        $state.HostPid = [int]$HostInfo.Pid; $state.HostStart = [long]$HostInfo.Start; $state.HostKind = [string]$HostInfo.Kind
    }
    $asks[$Event.AgentId] = $At
    while ($asks.Count -gt 8) { $asks.RemoveAt(0) }
    $state | Add-Member -NotePropertyName AgentAsks -NotePropertyValue ([pscustomobject]$asks)
    return $state
}

function Merge-AndonCodexState {
    <# Returns the record ($Current, or $null if there is none) with the event ($Event) applied, or $null to write nothing.
       $At is the time of the event (the start time of this hook's process, in UTC ticks). Hooks run in the background, so events can arrive in another order.
       If the record is newer, nothing is written. But a record made only by SessionStart (CreateOnly) is replaced by another event even if it is newer
       (the hook of SessionStart can start later and still write first). A Stop that arrives after an Interrupt in the same turn does not count as finished.
       The Codex process ($HostInfo) is taken from the record if it is there.
       An end replaces the record with the ended mark, unless the record is newer (the session was resumed). If the record is an ended mark, only a newer event
       is applied, as if there were no record (a resumed session runs in another process, so the mark does not keep the Codex process).
       A permission request of a subagent is added to AgentAsks without changing the state of the parent (Add-AndonCodexAsk). It is removed when the parent becomes idle or ends #>
    param($Current, $Event, [long]$At, $HostInfo)
    # Keep the time of an inference in the same turn in At even while running. An old permission request that is written late is dropped by the comparison below
    if ($Event.ModelRequest -and (-not $Current -or $Current.Status -notin @('busy', 'waiting') -or
        $Current.Turn -cne $Event.Turn)) { return $null }
    if ($Event.Status -eq 'ended') {
        if ($Current -and [long]$Current.At - (Get-AndonCodexEndMargin $Current) -gt $At) { return $null }
        return [pscustomobject][ordered]@{ SessionId = $Event.SessionId; Status = 'ended'; At = $At }
    }
    if ($Current -and [string]$Current.Status -eq 'ended') {
        if ($At - (Get-AndonCodexEndMargin $Event) -le [long]$Current.At) { return $null }
        $Current = $null
    }
    if ($Event.AgentId) { return Add-AndonCodexAsk $Current $Event $At $HostInfo }
    if ($Current) {
        if ($Event.CreateOnly) { return $null }
        if ([long]$Current.At -gt $At -and -not $Current.CreateOnly) { return $null }
        if ($Event.Done -and $Current.Interrupted -and $Event.Turn -and [string]$Current.Turn -eq $Event.Turn) { return $null }
    }
    $hostPid = 0; $hostStart = [long]0; $hostKind = ''
    if ($Current -and [int]$Current.HostPid -gt 0) {
        $hostPid = [int]$Current.HostPid; $hostStart = [long]$Current.HostStart; $hostKind = [string]$Current.HostKind
    }
    elseif ($HostInfo) { $hostPid = [int]$HostInfo.Pid; $hostStart = [long]$HostInfo.Start; $hostKind = [string]$HostInfo.Kind }
    $cwd = $Event.Cwd
    if (-not $cwd -and $Current) { $cwd = [string]$Current.Cwd }
    $turn = $Event.Turn
    if (-not $turn -and $Current) { $turn = [string]$Current.Turn }
    $state = [pscustomobject][ordered]@{
        SessionId = $Event.SessionId; Status = $Event.Status; WaitingFor = $Event.WaitingFor; Done = $Event.Done
        Interrupted = $Event.Interrupted; CreateOnly = $Event.CreateOnly; Turn = $turn; Cwd = $cwd; At = $At
        HostPid = $hostPid; HostStart = $hostStart; HostKind = $hostKind
    }
    if ($Current -and $Current.AgentAsks -and $Event.Status -ne 'idle') { $state | Add-Member -NotePropertyName AgentAsks -NotePropertyValue $Current.AgentAsks }
    return $state
}

function Test-CodexHostAlive {
    <# Whether the Codex process is still running. If the start time differs, the PID was reused, so $false. If the start time cannot be read, $true #>
    param([int]$HostPid, [long]$HostStart)
    $p = $null
    try { $p = [Diagnostics.Process]::GetProcessById($HostPid) }
    catch { return $false }
    try {
        if ($HostStart -le 0) { return $true }
        $start = $p.StartTime.ToUniversalTime().Ticks
        return [Math]::Abs($start - $HostStart) -lt [TimeSpan]::TicksPerSecond
    }
    catch { return $true }
    finally { $p.Dispose() }
}

function Find-AndonCodexHost {
    <# Finds the nearest codex.exe among the ancestors of process $Id in $Processes (a list of Win32_Process, with ProcessId, ParentProcessId, CreationDate,
       Name and CommandLine). Follows a parent only if it started before its child (because PIDs are reused).
       Kind is vscode for the app-server of the VS Code extension (its parent is VS Code), daemon for the shared daemon, and terminal for anything else.
       $null if not found #>
    param([object[]]$Processes, [int]$Id)
    $byId = @{}
    foreach ($p in $Processes) { if ($null -ne $p) { $byId[[int]$p.ProcessId] = $p } }
    $cur = $byId[$Id]
    for ($i = 0; $cur -and $i -lt 16; $i++) {
        if ([string]$cur.Name -ieq 'codex.exe') {
            $cmd = [string]$cur.CommandLine
            $kind = 'terminal'
            if ($cmd -match '(^|\s)app-server(\s|$)') {
                if ($cmd -match '--managed-daemon') { $kind = 'daemon' }
                else {
                    $parent = $byId[[int]$cur.ParentProcessId]
                    if ($parent -and $parent.CreationDate -le $cur.CreationDate -and [string]$parent.Name -match '^Code( - Insiders)?\.exe\z') { $kind = 'vscode' }
                }
            }
            return [pscustomobject]@{ Pid = [int]$cur.ProcessId; Start = ([datetime]$cur.CreationDate).ToUniversalTime().Ticks; Kind = $kind }
        }
        $parent = $byId[[int]$cur.ParentProcessId]
        if (-not $parent -or [int]$parent.ProcessId -eq [int]$cur.ProcessId -or $parent.CreationDate -gt $cur.CreationDate) { break }
        $cur = $parent
    }
    return $null
}

function Enter-AndonCodexLock {
    <# Takes the mutex for reading and writing records. Busy is $true if it could not be taken within $WaitMs milliseconds. If the mutex cannot be created or opened
       (for example, because an elevated process created it first), both Taken and Busy are $false (go on without a lock).
       Pass the result to Exit-AndonCodexLock when done #>
    param([int]$WaitMs)
    $lock = [pscustomobject]@{ Mutex = $null; Taken = $false; Busy = $false }
    try {
        $lock.Mutex = New-Object System.Threading.Mutex($false, $script:AndonCodexLockName)
        $lock.Taken = $lock.Mutex.WaitOne($WaitMs)
        $lock.Busy = -not $lock.Taken
    }
    catch {
        # The process that held it ended without releasing it (for example, stopped by Codex after a timeout). The mutex is taken in this case, too
        if ($_.Exception.GetBaseException() -is [System.Threading.AbandonedMutexException]) { $lock.Taken = $true }
    }
    return $lock
}

function Exit-AndonCodexLock {
    param($Lock)
    if (-not $Lock.Mutex) { return }
    try { if ($Lock.Taken) { $Lock.Mutex.ReleaseMutex() } }
    finally { $Lock.Mutex.Dispose() }
}

function Invoke-AndonCodexRetry {
    <# Runs $Action. After a failure, waits $WaitMs milliseconds and tries again, up to $Times times. The last failure is thrown as it is #>
    param([scriptblock]$Action, [int]$Times, [int]$WaitMs)
    for ($i = 1; ; $i++) {
        try { return (& $Action) }
        catch {
            if ($i -ge $Times) { throw }
            Start-Sleep -Milliseconds $WaitMs
        }
    }
}

function Read-AndonCodexText {
    <# The text of a record file. Opens it so that other processes can write, replace and delete it at the same time (while [IO.File]::ReadAllText has it open,
       a hook cannot replace it). For a moment during a replacement it cannot be opened, so this tries a few times #>
    param([string]$Path)
    return Invoke-AndonCodexRetry -Times 4 -WaitMs 20 -Action {
        $stream = New-Object System.IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
        try { (New-Object System.IO.StreamReader($stream, (New-Object System.Text.UTF8Encoding($false)))).ReadToEnd() }
        finally { $stream.Dispose() }
    }
}

function Read-AndonCodexState {
    <# Reads a record file. $null if it does not exist or cannot be read #>
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try { return (ConvertFrom-Json -InputObject (Read-AndonCodexText -Path $Path) -ErrorAction Stop) }
    catch { return $null }
}

function Write-AndonCodexState {
    <# Writes a record. Writes a temporary file and then replaces the record, so that two hooks writing at the same time do not break it. If another process has
       the record open and it cannot be replaced, tries a few times. If that fails too, deletes the temporary file and throws #>
    param([string]$Path, $State)
    $tmp = '{0}.{1}.tmp' -f $Path, [guid]::NewGuid().ToString('N')
    try {
        [IO.File]::WriteAllText($tmp, (ConvertTo-Json -InputObject $State -Compress), (New-Object System.Text.UTF8Encoding($false)))
        Invoke-AndonCodexRetry -Times 10 -WaitMs 50 -Action { Move-Item -LiteralPath $tmp -Destination $Path -Force -ErrorAction Stop }
    }
    finally {
        if ([IO.File]::Exists($tmp)) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
}

function Invoke-AndonCodexHook {
    <# The hook itself. Applies $Payload and writes the record in $StateDir. $GetProcesses is a script block that returns the list of processes
       when looking for the Codex process (the tests replace it). $At is the time of the event (UTC ticks) #>
    param($Payload, [string]$StateDir, [long]$At, [scriptblock]$GetProcesses, [int]$SelfId = $PID,
        [scriptblock]$IsAlive = { param($id, $start) Test-CodexHostAlive $id $start })
    $e = ConvertFrom-AndonCodexHookEvent $Payload
    if (-not $e) { return }
    $path = Join-Path $StateDir ($e.SessionId + '.json')
    $hostInfo = $null
    $known = $null
    if (-not (Test-Path -LiteralPath $StateDir)) { New-Item -ItemType Directory -Path $StateDir -Force | Out-Null }
    # Codex waits only 3 seconds for the hook of SessionEnd. The ended mark does not need the Codex process, so do not look for it
    $staleHost = $false
    if ($e.Status -ne 'ended' -and -not $e.ModelRequest) {
        # Finding the Codex process takes hundreds of milliseconds, so do it before taking the mutex
        $known = Read-AndonCodexState -Path $path
        $hasHost = $known -and [int]$known.HostPid -gt 0
        if ($hasHost -and ($e.CreateOnly -or $e.Status -eq 'busy')) {
            $staleHost = -not (& $IsAlive $known.HostPid $known.HostStart)
        }
        if (-not $hasHost -or $staleHost) {
            try { $hostInfo = Find-AndonCodexHost -Processes @(& $GetProcesses) -Id $SelfId } catch { $hostInfo = $null }
        }
    }
    # Another hook may have written in the meantime, so read the record again before applying the event (#6). If the mutex cannot be taken in time, write without it
    # (better than losing the event)
    $lock = Enter-AndonCodexLock -WaitMs 1500
    try {
        $current = Read-AndonCodexState -Path $path
        # Resumed after a crash. Keep a newer record that another hook wrote during the lookup
        if ($staleHost -and $current -and $current.At -eq $known.At -and $current.At -le $At -and
            $current.HostPid -eq $known.HostPid -and $current.HostStart -eq $known.HostStart) { $current = $null }
        # If a record that was there before is gone, do not write (#8). A record disappears only when andon saw that the Codex process has ended, or that
        # 24 hours have passed since the last event. Writing would make a record without a known Codex process, and andon could not delete it when the process ends.
        # The ended mark disappears after 5 minutes, so in that case write even if it is gone
        if (-not $staleHost -and $known -and [string]$known.Status -ne 'ended' -and -not $current -and -not (Test-Path -LiteralPath $path -PathType Leaf)) { return }
        $state = Merge-AndonCodexState -Current $current -Event $e -At $At -HostInfo $hostInfo
        if ($state) { Write-AndonCodexState -Path $path -State $state }
    }
    finally { Exit-AndonCodexLock $lock }
}

# When this file is dot-sourced (by andon.ps1, install.ps1 or the tests), stop after defining the functions
if ($MyInvocation.InvocationName -eq '.') { return }

# Called by Codex. Even after a failure, return nothing to Codex (no output, and exit code 0)
try {
    # The time of the event is the start time of this process, so that it does not vary with the time PowerShell needs to start
    $at = [Diagnostics.Process]::GetCurrentProcess().StartTime.ToUniversalTime().Ticks
    # Read standard input as UTF-8 ([Console]::In would use the code page of the console)
    $reader = New-Object System.IO.StreamReader([Console]::OpenStandardInput(), (New-Object System.Text.UTF8Encoding($false)))
    $payload = ConvertFrom-Json -InputObject ($reader.ReadToEnd()) -ErrorAction Stop
    Invoke-AndonCodexHook -Payload $payload -StateDir (Get-AndonCodexStateDir) -At $at -GetProcesses {
        Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, CreationDate, Name, CommandLine -ErrorAction Stop
    }
}
catch { }
exit 0
