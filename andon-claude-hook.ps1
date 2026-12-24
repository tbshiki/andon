#Requires -Version 5.1
<#
.SYNOPSIS
    Called from Claude Code's hooks. Writes the times before and after the compaction of a conversation to andon's folder.

.DESCRIPTION
    Claude Code sometimes compacts the conversation of an idle session on its own. During that time, claude agents --json returns
    busy, so andon cannot tell it apart from a turn of the user that has just finished. Only when the user chooses so in the tray
    menu, andon adds this hook, which runs before (PreCompact) and after (PostCompact) a compaction, to Claude Code's settings.json.
    This script writes only the following to %LOCALAPPDATA%\andon\claude\<session ID>.json.

    - The session ID, the times before (Pre) and after (Post) the compaction, and the trigger (manual or auto)

    It does not write the conversation, the location of its transcript, or the working folder. It prints nothing, and the exit code
    is always 0 (the output or the exit code of a PreCompact hook can stop the compaction).

    andon.ps1 and install.ps1 dot-source this file for the functions that add andon's hooks to settings.json and remove them.
    They do not parse settings.json and write it again. They insert and remove only andon's hooks in the text itself, so that
    not a single character of the other settings changes.

.EXAMPLE
    Example: '{"session_id":"s1","hook_event_name":"PreCompact","trigger":"auto"}' | powershell.exe -NoProfile -File .\andon-claude-hook.ps1
#>

# ---------------------------------------------------------------------------
# Places, and what goes into settings.json
# ---------------------------------------------------------------------------

# The events that andon uses
$script:AndonClaudeHookEvents = @('PreCompact', 'PostCompact')
# andon's hooks are recognized by this name in the text of the handler
$script:AndonClaudeHookName = 'andon-claude-hook.ps1'

function Get-AndonClaudeHookText {
    <# The text of an error, from andon-text.ps1 when andon or install.ps1 has loaded it. Claude Code runs this script alone;
       nothing is shown then, so the key is enough #>
    param([string]$Key, [object[]]$Values = @())
    if (Get-Command Get-AndonText -CommandType Function -ErrorAction SilentlyContinue) { return Get-AndonText $Key $Values }
    return (@($Key) + $Values) -join ' '
}

function Get-AndonClaudeHome {
    <# The folder of Claude Code's settings: CLAUDE_CONFIG_DIR if it is set, ~/.claude otherwise #>
    if ($env:CLAUDE_CONFIG_DIR) { return $env:CLAUDE_CONFIG_DIR }
    return Join-Path $env:USERPROFILE '.claude'
}

function Get-AndonClaudeStateDir {
    <# The folder of the records that the hook writes and andon reads. Outside andon's own folder, so that an update does not delete them #>
    param([string]$LocalAppData = $env:LOCALAPPDATA)
    return Join-Path $LocalAppData 'andon\claude'
}

function Get-AndonClaudePowerShell {
    <# The location of Windows PowerShell 5.1, which runs the hook. An absolute path, so that it does not depend on PATH #>
    param([string]$SystemRoot = $env:SystemRoot)
    return Join-Path $SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
}

# ---------------------------------------------------------------------------
# Finding positions in the text of the JSON (without creating values, because settings.json is edited as text)
# ---------------------------------------------------------------------------

# After white space, one of: a string (s), a punctuation character (p), or a number, true, false or null (v)
$script:AndonJsonTokenPattern = [regex]'\G[ \t\r\n]*(?:(?<s>"(?:[^"\\]|\\[\s\S])*")|(?<p>[{}\[\]:,])|(?<v>-?[0-9]+(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?|true|false|null))'
$script:AndonJsonSpacePattern = [regex]'\G[ \t\r\n]*'

function Read-AndonJsonRoot {
    <# Reads the whole of $Text as one JSON object, and returns the type (Type) and the range (from Start to just before End) of each value.
       An object has Members (Key, Start (where the key starts), End, Value), and an array has Items. Throws if the text is not valid JSON
       or is not an object. Keys stay as they are written, with their escapes (the keys that andon looks for have only letters).
       Going through single characters is slow, so this splits the text with a regular expression and calls no functions
       (the settings can have hundreds of values) #>
    param([string]$Text)
    $stack = New-Object System.Collections.Stack
    $top = $null
    $root = $null
    # What may come next: value, valueOrEnd (start of an array), keyOrEnd (start of an object), key, colon, commaOrEnd, end
    $expect = 'value'
    $pos = 0
    $m = $script:AndonJsonTokenPattern.Match($Text, 0)
    while ($m.Success) {
        $pos = $m.Index + $m.Length
        $done = $null
        $wantsValue = $expect -ceq 'value' -or $expect -ceq 'valueOrEnd'
        $s = $m.Groups['s']
        if ($s.Success) {
            if ($expect -ceq 'key' -or $expect -ceq 'keyOrEnd') {
                $top.Key = $s.Value.Substring(1, $s.Length - 2)
                $top.KeyStart = $s.Index
                $expect = 'colon'
            }
            elseif ($wantsValue) { $done = [pscustomobject]@{ Type = 'string'; Start = $s.Index; End = $s.Index + $s.Length; Members = @(); Items = @() } }
            else { throw (Get-AndonClaudeHookText 'hook.jsonString') }
        }
        elseif ($m.Groups['v'].Success) {
            $v = $m.Groups['v']
            if (-not $wantsValue) { throw (Get-AndonClaudeHookText 'hook.jsonValue') }
            $done = [pscustomobject]@{ Type = 'scalar'; Start = $v.Index; End = $v.Index + $v.Length; Members = @(); Items = @() }
        }
        else {
            $p = $m.Groups['p']
            $c = $p.Value
            if ($c -ceq '{' -or $c -ceq '[') {
                if (-not $wantsValue) { throw (Get-AndonClaudeHookText 'hook.jsonOpen') }
                if ($stack.Count -ge 64) { throw (Get-AndonClaudeHookText 'hook.jsonDepth') }
                $type = 'array'
                $expect = 'valueOrEnd'
                if ($c -ceq '{') { $type = 'object'; $expect = 'keyOrEnd' }
                $top = [pscustomobject]@{
                    Type = $type; Start = $p.Index; End = 0; Members = @(); Items = @()
                    List = (New-Object System.Collections.ArrayList); Key = ''; KeyStart = 0
                }
                $stack.Push($top)
            }
            elseif ($c -ceq '}' -or $c -ceq ']') {
                $type = 'array'
                $empty = 'valueOrEnd'
                if ($c -ceq '}') { $type = 'object'; $empty = 'keyOrEnd' }
                if (-not $top -or $top.Type -cne $type -or ($expect -cne $empty -and $expect -cne 'commaOrEnd')) { throw (Get-AndonClaudeHookText 'hook.jsonClose') }
                $done = $stack.Pop()
                $done.End = $p.Index + 1
                if ($type -ceq 'object') { $done.Members = $done.List.ToArray() } else { $done.Items = $done.List.ToArray() }
                $top = $null
                if ($stack.Count -gt 0) { $top = $stack.Peek() }
            }
            elseif ($c -ceq ':') {
                if ($expect -cne 'colon') { throw (Get-AndonClaudeHookText 'hook.jsonColon') }
                $expect = 'value'
            }
            else {
                if ($expect -cne 'commaOrEnd' -or -not $top) { throw (Get-AndonClaudeHookText 'hook.jsonComma') }
                $expect = 'value'
                if ($top.Type -ceq 'object') { $expect = 'key' }
            }
        }
        if ($done) {
            if (-not $top) { $root = $done; $expect = 'end' }
            else {
                if ($top.Type -ceq 'object') {
                    [void]$top.List.Add([pscustomobject]@{ Key = $top.Key; Start = $top.KeyStart; End = $done.End; Value = $done })
                }
                else { [void]$top.List.Add($done) }
                $expect = 'commaOrEnd'
            }
        }
        # The next token. NextMatch is much faster in PowerShell 7 than calling Match again with a position (\G matches at the end of the previous match)
        $m = $m.NextMatch()
    }
    $pos += $script:AndonJsonSpacePattern.Match($Text, $pos).Length
    if ($expect -cne 'end' -or $pos -ne $Text.Length) { throw (Get-AndonClaudeHookText 'hook.jsonInvalid') }
    if ($root.Type -cne 'object') { throw (Get-AndonClaudeHookText 'hook.rootNotObject' 'settings.json') }
    return $root
}
function Get-AndonJsonMember {
    <# The member of an object node whose key is $Key, or $null #>
    param($Node, [string]$Key)
    foreach ($m in @($Node.Members)) { if ($m.Key -ceq $Key) { return $m } }
    return $null
}

function Get-AndonJsonNewline {
    param([string]$Text)
    if ($Text.IndexOf("`r`n", [StringComparison]::Ordinal) -ge 0) { return "`r`n" }
    return "`n"
}

function Get-AndonJsonIndent {
    <# The white space at the start of the line that contains $Pos #>
    param([string]$Text, [int]$Pos)
    $start = 0
    if ($Pos -gt 0) { $start = $Text.LastIndexOf([char]10, $Pos - 1) + 1 }
    return ([regex]'^[ \t]*').Match($Text.Substring($start, $Pos - $start)).Value
}

function Add-AndonJsonChild {
    <# Returns the text with $ChildText ("key": value, or a value) added at the end of an object or array node ($Node).
       The second and later lines of $ChildText get the indentation of that place. No other character changes #>
    param([string]$Text, $Node, [string]$ChildText)
    $nl = Get-AndonJsonNewline $Text
    $children = @($Node.Members) + @($Node.Items)
    $outer = Get-AndonJsonIndent $Text $Node.Start
    $inner = $outer + '  '
    if ($children.Count -gt 0) {
        $first = Get-AndonJsonIndent $Text $children[0].Start
        if ($first.Length -gt $outer.Length) { $inner = $first }
    }
    $body = $ChildText.Replace("`n", $nl + $inner)
    if ($children.Count -gt 0) {
        return $Text.Insert($children[$children.Count - 1].End, ',' + $nl + $inner + $body)
    }
    $open = [string]$Text[$Node.Start]
    $close = [string]$Text[$Node.End - 1]
    return $Text.Substring(0, $Node.Start) + $open + $nl + $inner + $body + $nl + $outer + $close + $Text.Substring($Node.End)
}

function Remove-AndonJsonChild {
    <# Returns the text without child number $Index of an object or array node ($Node), and without the comma next to it. No other character changes #>
    param([string]$Text, $Node, [int]$Index)
    $children = @($Node.Members) + @($Node.Items)
    if ($Index -gt 0) { $from = $children[$Index - 1].End; $to = $children[$Index].End }
    elseif ($children.Count -gt 1) { $from = $children[0].Start; $to = $children[1].Start }
    else { $from = $Node.Start + 1; $to = $Node.End - 1 }
    return $Text.Remove($from, $to - $from)
}

function ConvertTo-AndonJsonString {
    <# Turns a text into a JSON string with quotes. Japanese and other non-ASCII characters are written as they are #>
    param([string]$Value)
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    foreach ($c in $Value.ToCharArray()) {
        if ($c -eq [char]'"') { [void]$sb.Append('\"') }
        elseif ($c -eq [char]'\') { [void]$sb.Append('\\') }
        elseif ([int]$c -lt 0x20) { [void]$sb.Append(('\u{0:x4}' -f [int]$c)) }
        else { [void]$sb.Append($c) }
    }
    [void]$sb.Append('"')
    return $sb.ToString()
}

# ---------------------------------------------------------------------------
# hooks in settings.json
# ---------------------------------------------------------------------------

function Get-AndonClaudeHookGroupText {
    <# The text of one group (with only andon's hook) to add to an event in settings.json. Lines end with LF, and the indentation is 2 spaces.
       It uses command and args, so that no shell is involved, and starts Windows PowerShell 5.1 with -ExecutionPolicy Bypass, so that
       it does not depend on the execution policy #>
    param([string]$ScriptPath, [string]$PowerShellPath = (Get-AndonClaudePowerShell))
    $lines = @(
        '{'
        '  "hooks": ['
        '    {'
        '      "type": "command",'
        ('      "command": ' + (ConvertTo-AndonJsonString $PowerShellPath) + ',')
        '      "args": ['
        '        "-NoProfile",'
        '        "-NonInteractive",'
        '        "-ExecutionPolicy",'
        '        "Bypass",'
        '        "-File",'
        ('        ' + (ConvertTo-AndonJsonString $ScriptPath))
        '      ],'
        '      "timeout": 10'
        '    }'
        '  ]'
        '}'
    )
    return $lines -join "`n"
}

function Find-AndonClaudeHandlers {
    <# Finds andon's hooks (handlers) in hooks in the text of settings.json ($Json). For each one, outputs the name of the event (Event),
       the member of the event (Member), the array of groups (Groups), the number of the group (GroupIndex), the hooks array of the group (Handlers),
       the number of the handler (HandlerIndex), and the text of the handler (Text). Outputs nothing without hooks. Throws if the text is not valid JSON #>
    param([string]$Json)
    $root = Read-AndonJsonRoot $Json
    $hooks = Get-AndonJsonMember $root 'hooks'
    if (-not $hooks -or $hooks.Value.Type -cne 'object') { return }
    foreach ($ev in @($hooks.Value.Members)) {
        # Look only at the events that andon uses (hooks of other events are left alone, even if they contain the name)
        if ($script:AndonClaudeHookEvents -cnotcontains $ev.Key) { continue }
        if ($ev.Value.Type -cne 'array') { continue }
        $groups = @($ev.Value.Items)
        for ($g = 0; $g -lt $groups.Count; $g++) {
            if ($groups[$g].Type -cne 'object') { continue }
            $hp = Get-AndonJsonMember $groups[$g] 'hooks'
            if (-not $hp -or $hp.Value.Type -cne 'array') { continue }
            $handlers = @($hp.Value.Items)
            for ($h = 0; $h -lt $handlers.Count; $h++) {
                if ($handlers[$h].Type -cne 'object') { continue }
                $text = $Json.Substring($handlers[$h].Start, $handlers[$h].End - $handlers[$h].Start)
                # Only if the name is in what runs (command, or an element of args). A hook that only mentions the name, such as in a description, does not count
                $isAndon = $false
                foreach ($hm in @($handlers[$h].Members)) {
                    $values = @()
                    if ($hm.Key -ceq 'command' -and $hm.Value.Type -ceq 'string') { $values = @($hm.Value) }
                    elseif ($hm.Key -ceq 'args' -and $hm.Value.Type -ceq 'array') { $values = @($hm.Value.Items | Where-Object { $_.Type -ceq 'string' }) }
                    foreach ($v in $values) {
                        if ($Json.Substring($v.Start, $v.End - $v.Start).IndexOf($script:AndonClaudeHookName, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $isAndon = $true }
                    }
                }
                if (-not $isAndon) { continue }
                [pscustomobject]@{
                    Event = $ev.Key; Hooks = $hooks.Value; Member = $ev; Groups = $ev.Value; GroupIndex = $g
                    Handlers = $hp.Value; HandlerIndex = $h; Text = $text
                }
            }
        }
    }
}

function Test-AndonClaudeHooks {
    <# Whether the text of settings.json has andon's hooks in all the events that andon uses. With $ScriptPath, only those that run
       that path count. $false if the text cannot be read #>
    param([string]$Json, [string]$ScriptPath = '')
    # If the name is nowhere, there is no need to parse the JSON (this runs whenever the tray menu opens)
    if (-not $Json -or $Json.IndexOf($script:AndonClaudeHookName, [StringComparison]::OrdinalIgnoreCase) -lt 0) { return $false }
    try { $found = @(Find-AndonClaudeHandlers $Json) }
    catch { return $false }
    $needle = ''
    if ($ScriptPath) { $needle = ConvertTo-AndonJsonString $ScriptPath }
    foreach ($ev in $script:AndonClaudeHookEvents) {
        $ok = $false
        foreach ($f in $found) {
            if ($f.Event -cne $ev) { continue }
            if ($needle -and $f.Text.IndexOf($needle, [StringComparison]::Ordinal) -lt 0) { continue }
            $ok = $true
        }
        if (-not $ok) { return $false }
    }
    return $true
}

function Test-AndonClaudeHooksAny {
    <# Whether the text of settings.json has at least one of andon's hooks. $false if the text cannot be read #>
    param([string]$Json)
    if (-not $Json -or $Json.IndexOf($script:AndonClaudeHookName, [StringComparison]::OrdinalIgnoreCase) -lt 0) { return $false }
    try { return @(Find-AndonClaudeHandlers $Json).Count -gt 0 }
    catch { return $false }
}

function Remove-AndonClaudeHooks {
    <# Returns the text of settings.json ($Json) without andon's hooks. Groups that have only andon's hook, and events that have only such groups,
       are removed too. No other character changes. Throws if the text is not valid JSON #>
    param([string]$Json)
    for ($i = 0; $i -lt 100; $i++) {
        $found = @(Find-AndonClaudeHandlers $Json)
        if ($found.Count -eq 0) { return $Json }
        $f = $found[0]
        if (@($f.Handlers.Items).Count -gt 1) { $Json = Remove-AndonJsonChild $Json $f.Handlers $f.HandlerIndex; continue }
        if (@($f.Groups.Items).Count -gt 1) { $Json = Remove-AndonJsonChild $Json $f.Groups $f.GroupIndex; continue }
        $index = [array]::IndexOf(@($f.Hooks.Members), $f.Member)
        $Json = Remove-AndonJsonChild $Json $f.Hooks $index
    }
    throw (Get-AndonClaudeHookText 'hook.removeFailed')
}

function Add-AndonClaudeHooks {
    <# Returns the text of settings.json ($Json) with andon's hooks added. Removes the ones that are already there, then adds a group at the end
       of each event that andon uses. No other character changes. If the text is empty, makes settings with only hooks.
       Throws if the text is not valid JSON, or if hooks or an event has another type #>
    param([string]$Json, [string]$ScriptPath, [string]$PowerShellPath = (Get-AndonClaudePowerShell))
    if ([string]::IsNullOrWhiteSpace($Json)) { $Json = "{}`n" }
    $Json = Remove-AndonClaudeHooks $Json
    $group = Get-AndonClaudeHookGroupText -ScriptPath $ScriptPath -PowerShellPath $PowerShellPath
    foreach ($ev in $script:AndonClaudeHookEvents) {
        $root = Read-AndonJsonRoot $Json
        $hooks = Get-AndonJsonMember $root 'hooks'
        if (-not $hooks) {
            $Json = Add-AndonJsonChild $Json $root '"hooks": {}'
            $hooks = Get-AndonJsonMember (Read-AndonJsonRoot $Json) 'hooks'
        }
        if ($hooks.Value.Type -cne 'object') { throw (Get-AndonClaudeHookText 'hook.hooksNotObject' 'settings.json') }
        $member = Get-AndonJsonMember $hooks.Value $ev
        if (-not $member) {
            $Json = Add-AndonJsonChild $Json $hooks.Value ((ConvertTo-AndonJsonString $ev) + ': []')
            $member = Get-AndonJsonMember (Get-AndonJsonMember (Read-AndonJsonRoot $Json) 'hooks').Value $ev
        }
        if ($member.Value.Type -cne 'array') { throw (Get-AndonClaudeHookText 'hook.eventNotArray' $ev) }
        $Json = Add-AndonJsonChild $Json $member.Value $group
    }
    [void](Read-AndonJsonRoot $Json)
    if (-not (Test-AndonClaudeHooks -Json $Json -ScriptPath $ScriptPath)) { throw (Get-AndonClaudeHookText 'hook.addFailed') }
    return $Json
}

function Read-AndonClaudeSettingsFile {
    <# The contents of settings.json (without a BOM), or an empty string if there is no file. Throws if there are bytes that are not
       valid UTF-8 (so that they are not replaced with other characters and written back) #>
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    $bytes = [IO.File]::ReadAllBytes($Path)
    $skip = 0
    if (Test-AndonUtf8Bom $bytes) { $skip = 3 }
    return (New-Object System.Text.UTF8Encoding($false, $true)).GetString($bytes, $skip, $bytes.Length - $skip)
}

function Test-AndonUtf8Bom {
    param([byte[]]$Bytes)
    return $null -ne $Bytes -and $Bytes.Length -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF
}

function Set-AndonClaudeHooks {
    <# Adds andon's hooks to settings.json ($Enabled) or removes them. Makes a copy (settings.json.andon-backup) before changing the file.
       Throws without touching settings.json if it is not valid JSON. Writes nothing if nothing has to change.
       Claude Code reads this file again even while sessions are running, so this writes a temporary file and then replaces settings.json #>
    param([bool]$Enabled, [string]$Path, [string]$ScriptPath = '', [string]$PowerShellPath = (Get-AndonClaudePowerShell))
    $old = Read-AndonClaudeSettingsFile -Path $Path
    if ($Enabled) {
        if (Test-AndonClaudeHooks -Json $old -ScriptPath $ScriptPath) { return }
        $new = Add-AndonClaudeHooks -Json $old -ScriptPath $ScriptPath -PowerShellPath $PowerShellPath
    }
    else {
        if (-not $old) { return }
        $new = Remove-AndonClaudeHooks -Json $old
    }
    if ($new -ceq $old) { return }
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $exists = Test-Path -LiteralPath $Path -PathType Leaf
    # Keep a BOM if there is one. The copy is made byte for byte
    $bom = $false
    if ($exists) {
        $bom = Test-AndonUtf8Bom ([IO.File]::ReadAllBytes($Path))
        [IO.File]::Copy($Path, "$Path.andon-backup", $true)
    }
    $utf8 = New-Object System.Text.UTF8Encoding($bom)
    $tmp = '{0}.{1}.andon-tmp' -f $Path, [guid]::NewGuid().ToString('N')
    try {
        [IO.File]::WriteAllText($tmp, $new, $utf8)
        # Stop if something else, such as Claude Code, changed the file since it was read
        if ((Read-AndonClaudeSettingsFile -Path $Path) -cne $old) { throw (Get-AndonClaudeHookText 'hook.fileChanged') }
        if ($exists) { [IO.File]::Replace($tmp, $Path, [NullString]::Value) }
        else { [IO.File]::Move($tmp, $Path) }
    }
    finally {
        if ([IO.File]::Exists($tmp)) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
}

# ---------------------------------------------------------------------------
# The hook itself, and the records
# ---------------------------------------------------------------------------

function ConvertFrom-AndonClaudeHookEvent {
    <# Decides which event to apply to the record from the JSON that the hook received ($Payload). $null for anything else #>
    param($Payload)
    if ($null -eq $Payload) { return $null }
    $session = [string]$Payload.session_id
    # The ID becomes a file name, so allow only letters, digits, and . _ -
    if ($session -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,127}\z') { return $null }
    $name = [string]$Payload.hook_event_name
    if ($script:AndonClaudeHookEvents -cnotcontains $name) { return $null }
    $trigger = [string]$Payload.trigger
    if (@('manual', 'auto') -cnotcontains $trigger) { $trigger = '' }
    return [pscustomobject]@{ SessionId = $session; Event = $name; Trigger = $trigger }
}

function Merge-AndonClaudeCompaction {
    <# Returns the record ($Current, or $null if there is none) with the event ($Event) applied. $At is the time of the event (UTC ticks) #>
    param($Current, $Event, [long]$At)
    $pre = [long]0; $post = [long]0
    if ($Current) {
        try { $pre = [long]$Current.Pre; $post = [long]$Current.Post } catch { $pre = [long]0; $post = [long]0 }
    }
    if ($Event.Event -ceq 'PreCompact') { $pre = $At } else { $post = $At }
    return [pscustomobject][ordered]@{ SessionId = $Event.SessionId; Pre = $pre; Post = $post; Trigger = $Event.Trigger }
}

function Read-AndonClaudeCompaction {
    <# Reads a record file. $null if it does not exist, cannot be read, or has another form. Opens it so that a hook can replace it at the same time #>
    param([string]$Path)
    try {
        $info = New-Object IO.FileInfo $Path
        if (-not $info.Exists -or $info.Length -gt 4096) { return $null }
        $stream = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
        try { $text = (New-Object IO.StreamReader($stream, (New-Object System.Text.UTF8Encoding($false)))).ReadToEnd() }
        finally { $stream.Dispose() }
        $r = ConvertFrom-Json -InputObject $text -ErrorAction Stop
        $session = [string]$r.SessionId
        if ($session -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,127}\z') { return $null }
        return [pscustomobject]@{ SessionId = $session; Pre = [long]$r.Pre; Post = [long]$r.Post }
    }
    catch { return $null }
}

function Read-AndonClaudeCompactions {
    <# Reads the folder of the records ($Dir) and returns a table from the session ID to the record (Pre and Post, in UTC ticks).
       Deletes records written more than 24 hours ago (andon does not use an event for the end of a session). An empty table if there is no folder #>
    param([string]$Dir, [datetime]$Now)
    $table = @{}
    if (-not $Dir -or -not [IO.Directory]::Exists($Dir)) { return $table }
    $limit = $Now.ToUniversalTime().AddHours(-24)
    foreach ($f in [IO.Directory]::GetFiles($Dir, '*.json')) {
        try {
            if ([IO.File]::GetLastWriteTimeUtc($f) -lt $limit) { [IO.File]::Delete($f); continue }
        }
        catch { continue }
        $r = Read-AndonClaudeCompaction -Path $f
        if ($r) { $table[$r.SessionId] = $r }
    }
    return $table
}

function Invoke-AndonClaudeHook {
    <# The hook itself. Applies $Payload and writes the record in $StateDir. $At is the time of the event (UTC ticks).
       Writes a temporary file and then replaces the record, so that two hooks writing at the same time do not break it #>
    param($Payload, [string]$StateDir, [long]$At)
    $e = ConvertFrom-AndonClaudeHookEvent $Payload
    if (-not $e) { return }
    if (-not (Test-Path -LiteralPath $StateDir)) { New-Item -ItemType Directory -Path $StateDir -Force | Out-Null }
    $path = Join-Path $StateDir ($e.SessionId + '.json')
    $state = Merge-AndonClaudeCompaction -Current (Read-AndonClaudeCompaction -Path $path) -Event $e -At $At
    $tmp = '{0}.{1}.tmp' -f $path, [guid]::NewGuid().ToString('N')
    try {
        [IO.File]::WriteAllText($tmp, (ConvertTo-Json -InputObject $state -Compress), (New-Object System.Text.UTF8Encoding($false)))
        for ($i = 1; ; $i++) {
            try { Move-Item -LiteralPath $tmp -Destination $path -Force -ErrorAction Stop; break }
            catch {
                if ($i -ge 10) { throw }
                Start-Sleep -Milliseconds 50
            }
        }
    }
    finally {
        if ([IO.File]::Exists($tmp)) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
}

# When this file is dot-sourced (by andon.ps1, install.ps1 or the tests), stop after defining the functions
if ($MyInvocation.InvocationName -eq '.') { return }

# Called by Claude Code. Even after a failure, return nothing to Claude Code (no output, and exit code 0)
try {
    # The time of the event is the start time of this process, so that it does not vary with the time PowerShell needs to start
    $at = [Diagnostics.Process]::GetCurrentProcess().StartTime.ToUniversalTime().Ticks
    # Read standard input as UTF-8 ([Console]::In would use the code page of the console)
    $reader = New-Object System.IO.StreamReader([Console]::OpenStandardInput(), (New-Object System.Text.UTF8Encoding($false)))
    $payload = ConvertFrom-Json -InputObject ($reader.ReadToEnd()) -ErrorAction Stop
    Invoke-AndonClaudeHook -Payload $payload -StateDir (Get-AndonClaudeStateDir) -At $at | Out-Null
}
catch { }
exit 0
