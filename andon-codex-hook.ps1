#Requires -Version 5.1
<#
.SYNOPSIS
    Codex（OpenAI の Codex CLI）の hook から呼ばれ、セッションの状態を andon の記録のフォルダに書く。

.DESCRIPTION
    andon は、Codex のセッションの状態を、Codex の hooks で受け取る（D-109）。Codex は、イベントのたびに、~/.codex/hooks.json に
    書いたコマンドを動かし、イベントの中身を JSON で標準入力に渡す。このスクリプトは、そのうち次のものだけを、
    %LOCALAPPDATA%\andon\codex\<セッションの ID>.json に書く。andon は、そのフォルダを見て一覧に出す。

    - セッションの ID、状態（実行中・許可待ち・完了・待機）、作業フォルダ、イベントの時刻
    - セッションを動かしている Codex のプロセス（PID、起動時刻、VS Code の拡張機能か）。セッションの最初のイベントのときだけ調べる

    セッションが終了したら、記録を「終了」の印（ID、ended、時刻だけ）に置き換える。hook は裏で動くので、終了より前のイベントが
    遅れて届くことがあり、記録を消すだけだと、終わったセッションが戻るため（D-231）。印は、andon が 5 分たったら消す。

    プロンプト、コマンド、返事の中身は書かない。標準出力には何も出さない（SessionStart などの出力は、Codex がモデルに渡すため）。
    hooks.json には async: true で登録するので、Codex はこのスクリプトの終わりを待たず、このスクリプトは許可などの判断に関われない
    （SessionEnd だけは、async でも Codex が最大 3 秒待ち、過ぎたら止める。Codex 0.177.3 のソースで確かめた）。

    andon.ps1 と install.ps1 は、hooks.json に andon の hook を足す・消す関数を、このファイルからドットソースして使う。

.EXAMPLE
    例: '{"session_id":"s1","hook_event_name":"UserPromptSubmit","cwd":"C:\\work"}' | powershell.exe -NoProfile -File .\andon-codex-hook.ps1
#>

# ---------------------------------------------------------------------------
# 場所と、hooks.json に書くもの
# ---------------------------------------------------------------------------

# andon が使うイベント（D-111、D-115）。PreToolUse と PostToolUse は使わない
$script:AndonCodexHookEvents = @('SessionStart', 'UserPromptSubmit', 'PermissionRequest', 'PreModelRequest', 'Stop', 'Interrupt', 'SessionEnd')
# andon の hook は、コマンドにこの名前を含むもので見分ける
$script:AndonCodexHookName = 'andon-codex-hook.ps1'
# 記録を読み書きするあいだ取るミューテックス（hook どうしと、andon の読み取りが重ならないように）
$script:AndonCodexLockName = 'Local\andon-codex'

function Get-AndonCodexHome {
    <# Codex の設定のフォルダ。CODEX_HOME があればそこ、なければ ~/.codex #>
    if ($env:CODEX_HOME) { return $env:CODEX_HOME }
    return Join-Path $env:USERPROFILE '.codex'
}

function Get-AndonCodexStateDir {
    <# hook が書き、andon が読む記録のフォルダ。andon のインストール先の外に置く（アップデートで消えないように） #>
    param([string]$LocalAppData = $env:LOCALAPPDATA)
    return Join-Path $LocalAppData 'andon\codex'
}

function Get-AndonCodexHookCommand {
    <# hooks.json に書くコマンド。Codex は、hook のコマンドを PowerShell で動かす（2026-11-07 に確かめた）。
       パスは単一引用符で囲む（$ などを展開させない。単一引用符は 2 つ重ねる）。実行ポリシーに左右されないよう、
       Windows PowerShell 5.1 を -ExecutionPolicy Bypass で起動する #>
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
    <# hooks.json の 1 つの handler が、andon の hook か #>
    param($Handler)
    if ($null -eq $Handler) { return $false }
    $p = $Handler.PSObject.Properties['command']
    if (-not $p) { return $false }
    return ([string]$p.Value).IndexOf($script:AndonCodexHookName, [StringComparison]::OrdinalIgnoreCase) -ge 0
}

function ConvertFrom-AndonCodexHooksJson {
    <# hooks.json の中身を読む。空なら、空の hooks を返す。JSON として読めなければ例外（触らずに知らせるため） #>
    param([string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { return [pscustomobject]@{ hooks = [pscustomobject]@{} } }
    $root = ConvertFrom-Json -InputObject $Json -ErrorAction Stop
    if ($null -eq $root -or $root -is [array] -or $root -is [string] -or $root -is [ValueType]) { throw (Get-AndonCodexHookText 'hook.rootNotObject' 'hooks.json') }
    if (-not $root.PSObject.Properties['hooks']) { $root | Add-Member -NotePropertyName hooks -NotePropertyValue ([pscustomobject]@{}) }
    elseif ($null -eq $root.hooks -or $root.hooks -is [array] -or $root.hooks -is [string] -or $root.hooks -is [ValueType]) { throw (Get-AndonCodexHookText 'hook.hooksNotObject' 'hooks.json') }
    return $root
}

function Remove-AndonCodexHandlers {
    <# hooks.json を読んだもの（$Root）から、andon の hook を除く。中身がなくなった組とイベントも除く。$ExceptEvents の
       イベントには触らない。ほかの hook の組の並びは変えないが、andon の hook の後ろにあるものは前に詰まる
       （Codex は、hook の信頼を、イベントの中の位置と中身で覚えているので、詰まった hook は信頼し直しになる。D-116） #>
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
    <# hooks.json の中身（$Json）に、andon の hook を足した中身を返す。ほかの hook の位置を変えない（D-115 の 8、D-116）。
       - andon の hook がまだないイベントでは、andon の組を最後に足す。
       - andon の hook がもうあるイベントでは、その場で書き換える（パスが変わったときなど。消して足し直すと、後ろの hook が詰まる）。
         andon の hook が 2 つ以上あれば、最初の 1 つだけを残す。
       - andon が使わなくなったイベントに残っている andon の hook は消す #>
    param([string]$Json, [string]$Command, [switch]$MissingOnly)
    $root = ConvertFrom-AndonCodexHooksJson $Json
    $events = $script:AndonCodexHookEvents
    if ($MissingOnly) {
        $events = @(Get-MissingCodexHooks $Json)
        if (-not $events.Count -or -not (Test-AndonCodexHooks $Json)) { return $Json }
    }
    else { Remove-AndonCodexHandlers $root -ExceptEvents $events }
    foreach ($ev in $events) {
        # SessionEnd と Interrupt は、Codex の時間の上限が 3 秒（長い値を書いても、3 秒に縮められる）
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
                if ($found) { continue }   # 2 つ目からの andon の hook は除く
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
    <# andon の hook を消すと、後ろのほかの hook が前に詰まる（Codex で信頼し直しになる）イベントの名前を、1 つずつ出す。
       イベントの中で、andon の hook より後ろに、ほかの hook があるもの。読めなければ何も出さない。
       呼ぶ側は @(...) で受ける（なければ空の配列） #>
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
    <# hooks.json の中身（$Json）から、andon の hook を除いた中身を返す #>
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
    <# hooks.json の中身に、andon の hook があるか。読めなければ $false #>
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
    <# hooks.json の中身。なければ空 #>
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    return [IO.File]::ReadAllText($Path, (New-Object System.Text.UTF8Encoding($false)))
}

function Set-AndonCodexHooks {
    <# hooks.json に andon の hook を足す（$Enabled）か、消す。書き換える前に、写し（hooks.json.andon-backup）を作る。
       hooks.json が JSON として読めなければ、触らずに例外にする。変えなくてよければ書かない。消して空になっても、ファイルは残す #>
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
# hook の本体（イベントから、記録に書く状態を決める）
# ---------------------------------------------------------------------------

function Test-AndonCodexThreadId {
    <# サブエージェントのスレッドの ID として扱う形か（英数字で始まり、英数字と . _ - だけの 128 文字まで） #>
    param([string]$Id)
    return $Id -match '^[A-Za-z0-9][A-Za-z0-9._-]{0,127}\z'
}

function ConvertFrom-AndonCodexHookEvent {
    <# hook に渡された JSON を読んだもの（$Payload）から、記録に当てるイベントを決める。当てないものは $null。
       SessionStart は、記録がまだないときだけ待機で作る（最初のプロンプトの UserPromptSubmit とほぼ同時に起き、順が入れ替わるため）。
       Stop は完了。サブエージェントの Stop（agent_id か agent_type があるもの）は、親のセッションの ID で届くので当てない。
       サブエージェントの PermissionRequest も親の ID で届くので、サブエージェントのスレッドの ID（agent_id）を AgentId に入れる
       （andon が、利用者を待っているかを共有デーモンに尋ねるのに使う。D-261）。ID がないか、形が違えば「-」にする。種類は書かない。
       Interrupt は待機（既読）。SessionEnd は終了（記録を、終了の印に置き換える） #>
    param($Payload)
    if ($null -eq $Payload) { return $null }
    $session = [string]$Payload.session_id
    # ファイル名に使うので、英数字と . _ - だけのものに限る
    if ($session -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,127}\z') { return $null }
    $e = [pscustomobject]@{
        SessionId = $session; Status = ''; WaitingFor = ''; Done = $false; Interrupted = $false; CreateOnly = $false
        Turn = [string]$Payload.turn_id; Cwd = [string]$Payload.cwd; AgentId = ''
    }
    switch ([string]$Payload.hook_event_name) {
        'SessionStart' { $e.Status = 'idle'; $e.CreateOnly = $true }
        'UserPromptSubmit' { $e.Status = 'busy' }
        'PreModelRequest' {
            # 同じターンの親が次の推論を始めたときだけ、許可要求を解除する。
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
    <# 終了（SessionEnd）と比べるときに、$Entry（イベントか記録）の時刻から差し引く幅（Ticks）。完了・許可待ち・中断は 2 秒、ほかは 0。
       hook の起動の順は、ほぼ同時のイベントでは入れ替わる（起動時刻の差は数ミリ秒）。再開したセッションの完了・許可待ち・中断は、
       プロンプトを送ったあとにしか起きないので、終了から 2 秒以内のものは、終わったセッションのものとみなす（D-232） #>
    param($Entry)
    if ($Entry.CreateOnly -or @('waiting', 'idle') -notcontains [string]$Entry.Status) { return [long]0 }
    return [long](2 * [TimeSpan]::TicksPerSecond)
}

function Add-AndonCodexAsk {
    <# 今の記録（$Current。なければ $null）に、サブエージェントの許可要求（$Event）を足した記録を返す。書かないなら $null。
       足すのは AgentAsks（スレッドの ID と、最後に許可を求めた時刻。新しいものから 8 つまで）だけで、親の状態は変えない。
       サブエージェントは並んで動くので、ID ごとに持つ。親が終わったあとに、それより前の許可要求が遅れて届いたら、書かない。
       記録がなければ、親は実行中だったことにする（時刻は、許可要求の直前） #>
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
    <# 今の記録（$Current。なければ $null）に、イベント（$Event）を当てた記録を返す。書かないなら $null。
       $At は、このイベントの時刻（この hook のプロセスの起動時刻。UTC の Ticks）。hook は裏で動くので、届く順が入れ替わりうる。
       記録のほうが新しければ書かない。ただし、SessionStart だけの記録（CreateOnly）は、ほかのイベントがあれば新しくても置き換える
       （SessionStart の hook のほうが後に起動して、先に書くことがあるため）。同じターンで Interrupt のあとに届いた Stop は、完了にしない。
       Codex のプロセス（$HostInfo）は、記録にあればそれを使う。
       終了は、記録を「終了」の印に置き換える。記録のほうが新しければ（再開したあとなら）置き換えない。記録が終了の印なら、それより
       新しいイベントだけを、記録がないときと同じように当てる（別のプロセスで再開するので、印には Codex のプロセスを残さない）。
       サブエージェントの許可要求は、親の状態を変えずに AgentAsks に足す（Add-AndonCodexAsk）。親が待機か終了になったら消す #>
    param($Current, $Event, [long]$At, $HostInfo)
    # 実行中でも同じターンの推論時刻を At に残す。遅れて書きに来た古い許可要求は下の時刻比較で除く。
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
    <# Codex のプロセスがまだ動いているか。起動時刻が違えば、PID が使い回されたものとして $false。起動時刻を読めなければ $true #>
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
    <# $Processes（ProcessId、ParentProcessId、CreationDate、Name、CommandLine を持つもの。Win32_Process の一覧）から、
       $Id のプロセスの先祖のうち、最初の codex.exe を探す。親は、子より前に起動したものだけたどる（PID の使い回しのため）。
       Kind は、VS Code の拡張機能の app-server（親が VS Code）なら vscode、共有のデーモンなら daemon、それ以外は terminal。
       見つからなければ $null #>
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
    <# 記録を読み書きするミューテックスを取る。$WaitMs ミリ秒待っても取れなければ Busy が $true。ミューテックスを作れない、開けないとき
       （管理者として動いているプロセスが先に作ったときなど）は、Taken も Busy も $false（ロックなしで続ける）。
       終わったら Exit-AndonCodexLock に渡す #>
    param([int]$WaitMs)
    $lock = [pscustomobject]@{ Mutex = $null; Taken = $false; Busy = $false }
    try {
        $lock.Mutex = New-Object System.Threading.Mutex($false, $script:AndonCodexLockName)
        $lock.Taken = $lock.Mutex.WaitOne($WaitMs)
        $lock.Busy = -not $lock.Taken
    }
    catch {
        # 持っていたプロセスが、放さずに終わった（Codex が時間切れで止めたときなど）。この例外のときも、ミューテックスは取れている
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
    <# $Action を行い、失敗したら $WaitMs ミリ秒ずつ待って、$Times 回まで試す。最後も失敗なら、その例外のまま #>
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
    <# 記録のファイルの文字。読んでいるあいだも、ほかのプロセスが書き換え、置き換え、消せるように開く（[IO.File]::ReadAllText で
       開くと、そのあいだ hook が置き換えられない）。置き換えの途中で一瞬開けないことがあるので、少し試し直す #>
    param([string]$Path)
    return Invoke-AndonCodexRetry -Times 4 -WaitMs 20 -Action {
        $stream = New-Object System.IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
        try { (New-Object System.IO.StreamReader($stream, (New-Object System.Text.UTF8Encoding($false)))).ReadToEnd() }
        finally { $stream.Dispose() }
    }
}

function Read-AndonCodexState {
    <# 記録のファイルを読む。なければ、読めなければ $null #>
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try { return (ConvertFrom-Json -InputObject (Read-AndonCodexText -Path $Path) -ErrorAction Stop) }
    catch { return $null }
}

function Write-AndonCodexState {
    <# 記録を書く。別の hook と同時に書いても壊れないよう、一時ファイルに書いてから置き換える。ほかのプロセスが記録を開いていて
       置き換えられなければ、少し試し直す。それでもだめなら、一時ファイルを消して例外 #>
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
    <# hook の本体。$Payload を当て、$StateDir の記録を書く。$GetProcesses は、Codex のプロセスを探すときに
       プロセスの一覧を返す scriptblock（テストで差し替える）。$At はイベントの時刻（UTC の Ticks） #>
    param($Payload, [string]$StateDir, [long]$At, [scriptblock]$GetProcesses, [int]$SelfId = $PID,
        [scriptblock]$IsAlive = { param($id, $start) Test-CodexHostAlive $id $start })
    $e = ConvertFrom-AndonCodexHookEvent $Payload
    if (-not $e) { return }
    $path = Join-Path $StateDir ($e.SessionId + '.json')
    $hostInfo = $null
    $known = $null
    if (-not (Test-Path -LiteralPath $StateDir)) { New-Item -ItemType Directory -Path $StateDir -Force | Out-Null }
    # SessionEnd の hook は、Codex が 3 秒までしか待たない。終了の印に Codex のプロセスは要らないので、探さない
    $staleHost = $false
    if ($e.Status -ne 'ended' -and -not $e.ModelRequest) {
        # Codex のプロセスを探すのは数百ミリ秒かかるので、ミューテックスを取る前に済ませる
        $known = Read-AndonCodexState -Path $path
        $hasHost = $known -and [int]$known.HostPid -gt 0
        if ($hasHost -and ($e.CreateOnly -or $e.Status -eq 'busy')) {
            $staleHost = -not (& $IsAlive $known.HostPid $known.HostStart)
        }
        if (-not $hasHost -or $staleHost) {
            try { $hostInfo = Find-AndonCodexHost -Processes @(& $GetProcesses) -Id $SelfId } catch { $hostInfo = $null }
        }
    }
    # 探すあいだに別の hook が書いているかもしれないので、記録を読み直してから当てる（#6）。待っても取れなければ、取らずに書く
    # （イベントを捨てるより良い）
    $lock = Enter-AndonCodexLock -WaitMs 1500
    try {
        $current = Read-AndonCodexState -Path $path
        # 異常終了後の再開。調査中に別の hook が書いた新しい記録は残す。
        if ($staleHost -and $current -and $current.At -eq $known.At -and $current.At -le $At -and
            $current.HostPid -eq $known.HostPid -and $current.HostStart -eq $known.HostStart) { $current = $null }
        # 取る前にあった記録が無くなっていたら、書かない（#8）。記録が消えるのは、Codex のプロセスが終わったか、最後のイベントから
        # 24 時間たったと、andon が見たときだけ。書くと、Codex のプロセスが分からない記録になり、andon がプロセスの終了で消せない。
        # 終了の印は、5 分たつと消えるので、無くなっていても書く
        if (-not $staleHost -and $known -and [string]$known.Status -ne 'ended' -and -not $current -and -not (Test-Path -LiteralPath $path -PathType Leaf)) { return }
        $state = Merge-AndonCodexState -Current $current -Event $e -At $At -HostInfo $hostInfo
        if ($state) { Write-AndonCodexState -Path $path -State $state }
    }
    finally { Exit-AndonCodexLock $lock }
}

# ドットソースされたときは関数の定義だけで止める（andon.ps1、install.ps1、テスト）
if ($MyInvocation.InvocationName -eq '.') { return }

# Codex から呼ばれたとき。失敗しても、Codex には何も返さない（標準出力に出さず、終了コードは 0）
try {
    # イベントの時刻は、このプロセスの起動時刻にする（PowerShell の起動にかかる時間の揺れを入れない）
    $at = [Diagnostics.Process]::GetCurrentProcess().StartTime.ToUniversalTime().Ticks
    # 標準入力は UTF-8 で読む（[Console]::In は、コンソールのコードページで読んでしまう）
    $reader = New-Object System.IO.StreamReader([Console]::OpenStandardInput(), (New-Object System.Text.UTF8Encoding($false)))
    $payload = ConvertFrom-Json -InputObject ($reader.ReadToEnd()) -ErrorAction Stop
    Invoke-AndonCodexHook -Payload $payload -StateDir (Get-AndonCodexStateDir) -At $at -GetProcesses {
        Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, CreationDate, Name, CommandLine -ErrorAction Stop
    }
}
catch { }
exit 0
