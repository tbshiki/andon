#Requires -Version 5.1
<#
.SYNOPSIS
    Claude Code の hook から呼ばれ、会話の圧縮（compaction）の前と後の時刻を、andon の記録のフォルダに書く。

.DESCRIPTION
    Claude Code は、待機しているセッションの会話を自分で圧縮することがある。そのあいだ claude agents --json は busy を返すので、
    andon には、利用者のターンが終わったのと見分けられない。利用者がトレイのメニューで選んだときだけ、andon は Claude Code の
    settings.json に、圧縮の前（PreCompact）と後（PostCompact）に動くこの hook を足す。このスクリプトは、次のものだけを
    %LOCALAPPDATA%\andon\claude\<セッションの ID>.json に書く。

    - セッションの ID、圧縮の前の時刻（Pre）、後の時刻（Post）、きっかけ（manual か auto）

    会話の中身、会話の記録の場所、作業フォルダは書かない。標準出力には何も出さず、終了コードはいつも 0
    （PreCompact の hook は、出力や終了コードで圧縮を止められるため）。

    andon.ps1 と install.ps1 は、settings.json に andon の hook を足す・外す関数を、このファイルからドットソースして使う。
    settings.json は、JSON として読んで書き直すことをせず、文字のまま、andon の hook のところだけを差し込み、外す
    （ほかの設定を 1 文字も変えないため）。

.EXAMPLE
    例: '{"session_id":"s1","hook_event_name":"PreCompact","trigger":"auto"}' | powershell.exe -NoProfile -File .\andon-claude-hook.ps1
#>

# ---------------------------------------------------------------------------
# 場所と、settings.json に書くもの
# ---------------------------------------------------------------------------

# andon が使うイベント
$script:AndonClaudeHookEvents = @('PreCompact', 'PostCompact')
# andon の hook は、handler の文字にこの名前を含むもので見分ける
$script:AndonClaudeHookName = 'andon-claude-hook.ps1'

function Get-AndonClaudeHookText {
    <# The text of an error, from andon-text.ps1 when andon or install.ps1 has loaded it. Claude Code runs this script alone;
       nothing is shown then, so the key is enough #>
    param([string]$Key, [object[]]$Values = @())
    if (Get-Command Get-AndonText -CommandType Function -ErrorAction SilentlyContinue) { return Get-AndonText $Key $Values }
    return (@($Key) + $Values) -join ' '
}

function Get-AndonClaudeHome {
    <# Claude Code の設定のフォルダ。CLAUDE_CONFIG_DIR があればそこ、なければ ~/.claude #>
    if ($env:CLAUDE_CONFIG_DIR) { return $env:CLAUDE_CONFIG_DIR }
    return Join-Path $env:USERPROFILE '.claude'
}

function Get-AndonClaudeStateDir {
    <# hook が書き、andon が読む記録のフォルダ。andon のインストール先の外に置く（アップデートで消えないように） #>
    param([string]$LocalAppData = $env:LOCALAPPDATA)
    return Join-Path $LocalAppData 'andon\claude'
}

function Get-AndonClaudePowerShell {
    <# hook を動かす Windows PowerShell 5.1 の場所。PATH に左右されないよう、絶対パスにする #>
    param([string]$SystemRoot = $env:SystemRoot)
    return Join-Path $SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
}

# ---------------------------------------------------------------------------
# JSON の文字の中の位置を調べる（値は作らない。settings.json を、文字のまま書き換えるため）
# ---------------------------------------------------------------------------

# 空白のあとの、文字列（s）、記号（p）、数と true・false・null（v）のどれか 1 つ
$script:AndonJsonTokenPattern = [regex]'\G[ \t\r\n]*(?:(?<s>"(?:[^"\\]|\\[\s\S])*")|(?<p>[{}\[\]:,])|(?<v>-?[0-9]+(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?|true|false|null))'
$script:AndonJsonSpacePattern = [regex]'\G[ \t\r\n]*'

function Read-AndonJsonRoot {
    <# $Text の全体を、1 つの JSON の object として読み、値ごとの種類（Type）と範囲（Start から End の手前まで）を返す。
       object は Members（Key、Start（キーの始まり）、End、Value）、array は Items を持つ。JSON として読めなければ、
       全体が object でなければ、例外。キーは、エスケープを解かない文字のまま（andon が探すキーは、英字だけ）。
       1 文字ずつ見ると遅いので、正規表現で区切りながら、関数を呼ばずに読む（設定は、数百の値を持つことがある） #>
    param([string]$Text)
    $stack = New-Object System.Collections.Stack
    $top = $null
    $root = $null
    # 次に来てよいもの: value、valueOrEnd（配列の初め）、keyOrEnd（オブジェクトの初め）、key、colon、commaOrEnd、end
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
        # 次の区切り。位置を渡して Match を呼び直すより、NextMatch のほうが PowerShell 7 でずっと速い（\G は、前の一致の終わりに当たる）
        $m = $m.NextMatch()
    }
    $pos += $script:AndonJsonSpacePattern.Match($Text, $pos).Length
    if ($expect -cne 'end' -or $pos -ne $Text.Length) { throw (Get-AndonClaudeHookText 'hook.jsonInvalid') }
    if ($root.Type -cne 'object') { throw (Get-AndonClaudeHookText 'hook.rootNotObject' 'settings.json') }
    return $root
}
function Get-AndonJsonMember {
    <# object の node から、キーが $Key のもの。なければ $null #>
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
    <# $Pos のある行の、行頭の空白 #>
    param([string]$Text, [int]$Pos)
    $start = 0
    if ($Pos -gt 0) { $start = $Text.LastIndexOf([char]10, $Pos - 1) + 1 }
    return ([regex]'^[ \t]*').Match($Text.Substring($start, $Pos - $start)).Value
}

function Add-AndonJsonChild {
    <# object か array の node（$Node）の最後に、$ChildText（「"キー": 値」か、値）を足した文字を返す。
       $ChildText の 2 行目からは、足す場所の字下げを付ける。ほかの文字は変えない #>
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
    <# object か array の node（$Node）から、$Index 番目の子を除いた文字を返す。前後の区切りも除く。ほかの文字は変えない #>
    param([string]$Text, $Node, [int]$Index)
    $children = @($Node.Members) + @($Node.Items)
    if ($Index -gt 0) { $from = $children[$Index - 1].End; $to = $children[$Index].End }
    elseif ($children.Count -gt 1) { $from = $children[0].Start; $to = $children[1].Start }
    else { $from = $Node.Start + 1; $to = $Node.End - 1 }
    return $Text.Remove($from, $to - $from)
}

function ConvertTo-AndonJsonString {
    <# 文字を、JSON の文字列（引用符つき）にする。日本語などは、そのまま書く #>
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
# settings.json の hooks
# ---------------------------------------------------------------------------

function Get-AndonClaudeHookGroupText {
    <# settings.json のイベントに足す 1 組（andon の hook だけを持つ）の文字。改行は LF、字下げは 2 文字。
       シェルを挟まないよう、command と args で書く。実行ポリシーに左右されないよう、Windows PowerShell 5.1 を
       -ExecutionPolicy Bypass で起動する #>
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
    <# settings.json の文字（$Json）の hooks から、andon の hook（handler）を探す。1 つずつ、イベントの名前（Event）、
       イベントの member（Member）、組の配列（Groups）、組の番号（GroupIndex）、組の hooks の配列（Handlers）、
       handler の番号（HandlerIndex）、handler の文字（Text）を出す。hooks がなければ何も出さない。JSON として読めなければ例外 #>
    param([string]$Json)
    $root = Read-AndonJsonRoot $Json
    $hooks = Get-AndonJsonMember $root 'hooks'
    if (-not $hooks -or $hooks.Value.Type -cne 'object') { return }
    foreach ($ev in @($hooks.Value.Members)) {
        # andon が使うイベントの中だけを見る（ほかのイベントの hook には、名前を含んでいても触らない）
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
                # 動かすもの（command か、args の要素）に名前があるものだけ。説明などに名前を含むだけの hook は数えない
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
    <# settings.json の文字に、andon の hook が、andon が使うイベントの全部にあるか。$ScriptPath を渡すと、
       そのパスを動かすものだけを数える。読めなければ $false #>
    param([string]$Json, [string]$ScriptPath = '')
    # 名前がどこにもなければ、JSON として読まずに済ませる（トレイのメニューを開くたびに呼ばれる）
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
    <# settings.json の文字に、andon の hook が 1 つでもあるか。読めなければ $false #>
    param([string]$Json)
    if (-not $Json -or $Json.IndexOf($script:AndonClaudeHookName, [StringComparison]::OrdinalIgnoreCase) -lt 0) { return $false }
    try { return @(Find-AndonClaudeHandlers $Json).Count -gt 0 }
    catch { return $false }
}

function Remove-AndonClaudeHooks {
    <# settings.json の文字（$Json）から、andon の hook を外した文字を返す。andon の hook だけの組と、それだけのイベントも外す。
       ほかの文字は変えない。JSON として読めなければ例外 #>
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
    <# settings.json の文字（$Json）に、andon の hook を足した文字を返す。前からある andon の hook は外してから、
       andon が使うイベントごとに、組を最後に足す。ほかの文字は変えない。空なら、hooks だけの設定を作る。
       JSON として読めなければ、hooks やイベントの形が違えば、例外 #>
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
    <# settings.json の中身（先頭の BOM は除く）。なければ空。UTF-8 として読めないバイトがあれば例外
       （読めないバイトを別の文字に置き換えて書き戻さないため） #>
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
    <# settings.json に andon の hook を足す（$Enabled）か、外す。書き換える前に、写し（settings.json.andon-backup）を作る。
       settings.json が JSON として読めなければ、触らずに例外にする。変えなくてよければ書かない。
       Claude Code は、動いているセッションでもこのファイルを読み直すので、一時ファイルに書いてから置き換える #>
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
    # BOM があれば、あるまま書く。写しは、バイトのまま作る
    $bom = $false
    if ($exists) {
        $bom = Test-AndonUtf8Bom ([IO.File]::ReadAllBytes($Path))
        [IO.File]::Copy($Path, "$Path.andon-backup", $true)
    }
    $utf8 = New-Object System.Text.UTF8Encoding($bom)
    $tmp = '{0}.{1}.andon-tmp' -f $Path, [guid]::NewGuid().ToString('N')
    try {
        [IO.File]::WriteAllText($tmp, $new, $utf8)
        # 読んでから書くまでのあいだに、ほかのもの（Claude Code など）が書き換えていたら、やめる
        if ((Read-AndonClaudeSettingsFile -Path $Path) -cne $old) { throw (Get-AndonClaudeHookText 'hook.fileChanged') }
        if ($exists) { [IO.File]::Replace($tmp, $Path, [NullString]::Value) }
        else { [IO.File]::Move($tmp, $Path) }
    }
    finally {
        if ([IO.File]::Exists($tmp)) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
}

# ---------------------------------------------------------------------------
# hook の本体と、記録
# ---------------------------------------------------------------------------

function ConvertFrom-AndonClaudeHookEvent {
    <# hook に渡された JSON を読んだもの（$Payload）から、記録に当てるイベントを決める。当てないものは $null #>
    param($Payload)
    if ($null -eq $Payload) { return $null }
    $session = [string]$Payload.session_id
    # ファイル名に使うので、英数字と . _ - だけのものに限る
    if ($session -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,127}\z') { return $null }
    $name = [string]$Payload.hook_event_name
    if ($script:AndonClaudeHookEvents -cnotcontains $name) { return $null }
    $trigger = [string]$Payload.trigger
    if (@('manual', 'auto') -cnotcontains $trigger) { $trigger = '' }
    return [pscustomobject]@{ SessionId = $session; Event = $name; Trigger = $trigger }
}

function Merge-AndonClaudeCompaction {
    <# 今の記録（$Current。なければ $null）に、イベント（$Event）を当てた記録を返す。$At はイベントの時刻（UTC の Ticks） #>
    param($Current, $Event, [long]$At)
    $pre = [long]0; $post = [long]0
    if ($Current) {
        try { $pre = [long]$Current.Pre; $post = [long]$Current.Post } catch { $pre = [long]0; $post = [long]0 }
    }
    if ($Event.Event -ceq 'PreCompact') { $pre = $At } else { $post = $At }
    return [pscustomobject][ordered]@{ SessionId = $Event.SessionId; Pre = $pre; Post = $post; Trigger = $Event.Trigger }
}

function Read-AndonClaudeCompaction {
    <# 記録のファイルを読む。なければ、読めなければ、形が違えば $null。hook が置き換える途中でも読めるよう、置き換えを許して開く #>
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
    <# 記録のフォルダ（$Dir）を読み、セッションの ID から記録（Pre、Post。UTC の Ticks）を引く表を返す。
       24 時間より前に書かれた記録は消す（セッションの終わりを知らせるイベントは使わないため）。フォルダがなければ空の表 #>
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
    <# hook の本体。$Payload を当て、$StateDir の記録を書く。$At はイベントの時刻（UTC の Ticks）。
       別の hook と同時に書いても壊れないよう、一時ファイルに書いてから置き換える #>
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

# ドットソースされたときは関数の定義だけで止める（andon.ps1、install.ps1、テスト）
if ($MyInvocation.InvocationName -eq '.') { return }

# Claude Code から呼ばれたとき。失敗しても、Claude Code には何も返さない（標準出力に出さず、終了コードは 0）
try {
    # イベントの時刻は、このプロセスの起動時刻にする（PowerShell の起動にかかる時間の揺れを入れない）
    $at = [Diagnostics.Process]::GetCurrentProcess().StartTime.ToUniversalTime().Ticks
    # 標準入力は UTF-8 で読む（[Console]::In は、コンソールのコードページで読んでしまう）
    $reader = New-Object System.IO.StreamReader([Console]::OpenStandardInput(), (New-Object System.Text.UTF8Encoding($false)))
    $payload = ConvertFrom-Json -InputObject ($reader.ReadToEnd()) -ErrorAction Stop
    Invoke-AndonClaudeHook -Payload $payload -StateDir (Get-AndonClaudeStateDir) -At $at | Out-Null
}
catch { }
exit 0
