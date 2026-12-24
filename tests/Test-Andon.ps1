#Requires -Version 5.1
<#
.SYNOPSIS
    Checks the parts of andon.ps1 and install.ps1 that do not depend on the GUI or on the real installation. Needs no Pester or other modules.
    Returns exit code 1 if anything fails.

.EXAMPLE
    Example: powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Andon.ps1

.EXAMPLE
    Example: pwsh -NoProfile -File .\tests\Test-Andon.ps1
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'andon.ps1')
. (Join-Path $root 'install.ps1')
# The checks below compare Japanese texts, so do not depend on the display language of this Windows (GitHub's runners use English)
$script:AndonLanguage = 'ja'

$script:Count = 0
$script:Failures = 0

function Assert-Equal {
    param($Actual, $Expected, [string]$Message)
    $script:Count++
    if ($Actual -ceq $Expected) {
        Write-Host "[OK] $Message"
    }
    else {
        Write-Host "[FAIL] $Message`n       expected: $Expected`n       actual:   $Actual" -ForegroundColor Red
        $script:Failures++
    }
}

function Assert-PathEqual {
    param([string]$Actual, [string]$Expected, [string]$Message)
    $script:Count++
    if ($Actual -ieq $Expected) {
        Write-Host "[OK] $Message"
    }
    else {
        Write-Host "[FAIL] $Message`n       expected: $Expected`n       actual:   $Actual" -ForegroundColor Red
        $script:Failures++
    }
}

function Assert-True {
    param($Condition, [string]$Message)
    Assert-Equal ([bool]$Condition) $true $Message
}

function Assert-Throws {
    param([scriptblock]$Block, [string]$Message)
    $script:Count++
    $threw = $false
    try { & $Block } catch { $threw = $true }
    if ($threw) {
        Write-Host "[OK] $Message"
    }
    else {
        Write-Host "[FAIL] $Message（例外が出なかった）" -ForegroundColor Red
        $script:Failures++
    }
}

function New-Session {
    param([int]$Id, [string]$Status, [string]$WaitingFor)
    $o = [ordered]@{ pid = $Id; cwd = "C:\work\s$Id"; kind = 'interactive'; name = "s$Id"; status = $Status }
    if ($WaitingFor) { $o.waitingFor = $WaitingFor }
    return [pscustomobject]$o
}

# ---------------------------------------------------------------------------
Write-Host '== エンコーディング（Windows PowerShell 5.1 は BOM なし UTF-8 を読み違える）'
foreach ($f in Get-ChildItem -LiteralPath $root -Filter '*.ps1' -Recurse -File -Force |
        Where-Object { $_.FullName -notmatch '\\\.git\\' }) {
    $rel = $f.FullName.Substring($root.Length + 1)
    $bytes = [IO.File]::ReadAllBytes($f.FullName)
    Assert-True ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) "$rel は UTF-8 BOM 付き"
    # With two BOMs, the comment at the top breaks, and the lines in it run as commands (on 2026-12-10, the tests kept starting
    # themselves). Commands in examples in comments start with "Example: ", so that they do not run even if the comment breaks
    Assert-True (-not ($bytes.Length -ge 6 -and $bytes[3] -eq 0xEF -and $bytes[4] -eq 0xBB -and $bytes[5] -eq 0xBF)) "$rel の BOM は 1 つだけ"
    $text = [Text.Encoding]::UTF8.GetString($bytes)
    Assert-True (-not [regex]::IsMatch($text, "(?<!`r)`n")) "$rel の改行は CRLF"
}

# ---------------------------------------------------------------------------
Write-Host '== ConvertFrom-SessionJson'
$list = ConvertFrom-SessionJson '[{"pid":1,"status":"idle"}]'
Assert-Equal $list.Count 1 '要素が 1 つの配列でも 1 件として返す'
Assert-Equal $list[0].pid 1 '要素の値を読める'
Assert-Equal (ConvertFrom-SessionJson '[{"pid":1},{"pid":2}]').Count 2 '2 件の配列'
Assert-Equal (ConvertFrom-SessionJson '[]').Count 0 '空の配列'
Assert-Equal (ConvertFrom-SessionJson "notice`n[{`"pid`":3}]").Count 1 '配列の前に余計な行があっても読める'
Assert-Equal (ConvertFrom-SessionJson "[notice] update available`n[{`"pid`":4}]")[0].pid 4 '[ で始まる通知の行が前にあっても読める'
Assert-Equal (ConvertFrom-SessionJson "[{`"pid`":5}]`n[done]")[0].pid 5 '] で終わる行が後ろにあっても読める'
Assert-Equal (ConvertFrom-SessionJson "[`r`n  {`r`n    `"pid`": 6,`r`n    `"tags`": [1, 2]`r`n  }`r`n]`r`n")[0].pid 6 '複数行に整形された JSON'
Assert-Throws { ConvertFrom-SessionJson '' } '空の出力は例外にする（直前の状態を消さない）'
Assert-Throws { ConvertFrom-SessionJson 'error' } 'JSON 配列でない出力は例外にする'

# ---------------------------------------------------------------------------
Write-Host '== Update-SessionState'
$script:State = @{}
$t0 = [datetime]'2026-01-01T00:00:00'

$alert = Update-SessionState -Sessions @((New-Session 1 'busy'), (New-Session 2 'idle'), (New-Session 3 'waiting' 'permission prompt')) -Now $t0
Assert-Equal $alert $true '起動時に waiting があれば通知する'
Assert-Equal $script:State['2'].Unread $false '起動時に idle のものは既読として扱う'
Assert-Equal $script:State['3'].Unread $true '起動時に waiting のものは未読'
Assert-Equal (Get-StatusLabel $script:State['3']) '許可待ち' 'permission prompt は許可待ち'
Assert-Equal (Get-StatusLabel $script:State['2']) '待機' '既読の idle は待機'
Assert-Equal (Get-StatusLabel $script:State['1']) '実行中' 'busy は実行中'

$alert = Update-SessionState -Sessions @((New-Session 1 'idle'), (New-Session 2 'idle'), (New-Session 3 'busy')) -Now $t0.AddSeconds(5)
Assert-Equal $alert $true 'busy から idle に変わったら通知する'
Assert-Equal (Get-StatusLabel $script:State['1']) '完了' 'busy から idle に変わったものは完了'
Assert-Equal $script:State['1'].Since $t0.AddSeconds(5) '変わった時刻を記録する'
Assert-Equal $script:State['3'].Unread $false 'busy に戻ったら既読になる'

$alert = Update-SessionState -Sessions @((New-Session 1 'idle'), (New-Session 2 'idle'), (New-Session 3 'busy')) -Now $t0.AddSeconds(10)
Assert-Equal $alert $false '変化がなければ通知しない'
Assert-Equal $script:State['1'].Unread $true '確認するまで完了のまま'

$alert = Update-SessionState -Sessions @((New-Session 1 'idle'), (New-Session 3 'waiting' 'input needed')) -Now $t0.AddSeconds(15)
Assert-Equal $alert $true 'busy から waiting に変わったら通知する'
Assert-Equal (Get-StatusLabel $script:State['3']) '質問待ち' 'input needed は質問待ち'
Assert-Equal $script:State.ContainsKey('2') $false '終了したセッションは一覧から外す'

$null = Update-SessionState -Sessions @((New-Session 1 'idle'), (New-Session 3 'idle')) -Now $t0.AddSeconds(20)
Assert-Equal $script:State['3'].Unread $false 'waiting から idle（手元で拒否）は未読にしない'

$null = Update-SessionState -Sessions @([pscustomobject]@{ id = 'bg1'; kind = 'background'; state = 'done' }) -Now $t0.AddSeconds(25)
Assert-Equal $script:State.Count 0 'プロセスのない background セッションは扱わない'

# Reused PIDs: if startedAt changes, the same PID is another session
$script:State = @{}
$old = New-Session 8 'busy'; $old | Add-Member startedAt 1000
$null = Update-SessionState -Sessions @($old) -Now $t0
$script:State['8'].Sdk = $true
$old.status = 'idle'
$null = Update-SessionState -Sessions @($old) -Now $t0.AddSeconds(5)
Assert-Equal $script:State['8'].Unread $true '使い回しの前: busy から idle で完了'
$reused = New-Session 8 'idle'; $reused | Add-Member startedAt 2000
$alert = Update-SessionState -Sessions @($reused) -Now $t0.AddSeconds(10)
Assert-Equal $script:State['8'].Unread $false 'PID を使い回した新しいセッションは、前の完了を引き継がない'
Assert-Equal $script:State['8'].Sdk $null 'PID を使い回した新しいセッションは、拡張機能のパネルかを判定し直す'
Assert-Equal $script:State['8'].Since $null 'PID を使い回した新しいセッションは、前の経過時間を引き継がない'
Assert-Equal $alert $false 'PID を使い回した新しいセッションが idle なら通知しない'
$same = New-Session 8 'busy'; $same | Add-Member startedAt 2000
$null = Update-SessionState -Sessions @($same) -Now $t0.AddSeconds(15)
Assert-Equal $script:State['8'].Since $t0.AddSeconds(15) 'startedAt が同じなら同じセッションとして状態の変化を記録する'
$noStart = New-Session 8 'idle'
$null = Update-SessionState -Sessions @($noStart) -Now $t0.AddSeconds(20)
Assert-Equal $script:State['8'].Unread $true 'startedAt がなければ PID だけで見分ける（busy から idle で完了）'

# ---------------------------------------------------------------------------
Write-Host '== Get-SessionName / Get-CwdLeaf（Claude Code が自動で付けた claude-xx の名前）'
Assert-Equal (Get-SessionName -Name 'claude-a1' -Cwd 'C:\work\日本語のフォルダ') '日本語のフォルダ' 'claude- と 16 進の 2 文字だけの名前は、作業フォルダの名前にする'
Assert-Equal (Get-SessionName -Name 'claude-02' -Cwd 'C:\work\日本語のフォルダ\') '日本語のフォルダ' 'cwd の末尾の区切りは無視する'
Assert-Equal (Get-SessionName -Name 'claude-a1' -Cwd '\\server\share\日本語') '日本語' '共有フォルダの中でも、最後のフォルダの名前'
Assert-Equal (Get-SessionName -Name 'claude-a1' -Cwd 'C:\') 'claude-a1' 'ドライブの直下で、フォルダの名前が取れなければ name のまま'
Assert-Equal (Get-SessionName -Name 'claude-a1' -Cwd '') 'claude-a1' 'cwd がなければ name のまま'
Assert-Equal (Get-SessionName -Name 'claude-review' -Cwd 'C:\work\日本語のフォルダ') 'claude-review' 'claude- で始まるだけの名前（利用者が付けたもの）は変えない'
Assert-Equal (Get-SessionName -Name 'claude-a1c' -Cwd 'C:\work\日本語のフォルダ') 'claude-a1c' '16 進が 3 文字なら変えない'
Assert-Equal (Get-SessionName -Name 'claude-5' -Cwd 'C:\work\日本語のフォルダ') 'claude-5' '16 進が 1 文字なら変えない'
Assert-Equal (Get-SessionName -Name 'claude-5g' -Cwd 'C:\work\日本語のフォルダ') 'claude-5g' '16 進でない文字なら変えない'
Assert-Equal (Get-SessionName -Name 'Claude-A1' -Cwd 'C:\work\日本語のフォルダ') 'Claude-A1' '大文字は変えない（Claude Code が付ける名前は小文字）'
Assert-Equal (Get-SessionName -Name "claude-a1`n" -Cwd 'C:\work\日本語のフォルダ') "claude-a1`n" '末尾に改行があれば変えない'
Assert-Equal (Get-SessionName -Name 'x claude-a1' -Cwd 'C:\work\日本語のフォルダ') 'x claude-a1' '途中に claude-xx があるだけなら変えない'
Assert-Equal (Get-SessionName -Name 'backend-29' -Cwd 'C:\work\backend') 'backend-29' 'フォルダの名前から付いた名前は変えない'
Assert-Equal (Get-SessionName -Name '' -Cwd 'C:\work\backend') '' '名前がなければ空のまま（縦表示と通知が、フォルダの名前にする）'
Assert-Equal (Get-CwdLeaf 'C:\work\backend') 'backend' 'Get-CwdLeaf: 最後のフォルダの名前'
Assert-Equal (Get-CwdLeaf 'C:\work\backend/') 'backend' 'Get-CwdLeaf: 末尾の / も無視する'
Assert-Equal (Get-CwdLeaf 'C:\') '' 'Get-CwdLeaf: ドライブの直下は空'
Assert-Equal (Get-CwdLeaf '') '' 'Get-CwdLeaf: cwd がなければ空'

# Through Update-SessionState, the name in the lists (table and vertical) and in notifications is the name of the folder
$script:State = @{}
$autoNamed = New-Session 21 'busy'; $autoNamed.name = 'claude-a1'; $autoNamed.cwd = 'C:\work\日本語のフォルダ'
$userNamed = New-Session 22 'busy'; $userNamed.name = 'claude-review'; $userNamed.cwd = 'C:\work\日本語のフォルダ'
$null = Update-SessionState -Sessions @($autoNamed, $userNamed) -Now $t0
Assert-Equal $script:State['21'].Name '日本語のフォルダ' 'Update-SessionState: 自動で付いた claude-xx の名前は、フォルダの名前にする'
Assert-Equal $script:State['21'].Cwd 'C:\work\日本語のフォルダ' 'Update-SessionState: cwd はそのまま'
Assert-Equal $script:State['22'].Name 'claude-review' 'Update-SessionState: 利用者が付けた名前は変えない'
$autoNamed.status = 'idle'
$null = Update-SessionState -Sessions @($autoNamed, $userNamed) -Now $t0.AddSeconds(5)
$autoNotice = Get-AlertNotice -Entries @($script:State['21']) -Now $t0.AddSeconds(5)
Assert-Equal "$($autoNotice.Title)|$($autoNotice.Text)" '完了 · 日本語のフォルダ|Claude Code' '通知の題も、フォルダの名前。本文では繰り返さない'
Assert-Equal (Get-HorizontalName -Name $script:State['21'].Name -Label (Get-AgentLabel $script:State['21'])) 'Claude · 日本語のフォルダ' '横の一覧は「Claude · フォルダの名前」'
Assert-Equal (Get-VerticalName -Name $script:State['21'].Name -Cwd $script:State['21'].Cwd) '日本語のフォルダ' '縦表示の中の段も、フォルダの名前'
$autoNamed.cwd = 'C:\work\別の日本語'
$null = Update-SessionState -Sessions @($autoNamed, $userNamed) -Now $t0.AddSeconds(10)
Assert-Equal $script:State['21'].Name '別の日本語' 'Update-SessionState: 取り込むたびに、今の cwd で決め直す'
$script:State = @{}

Assert-Equal (Get-Rank ([pscustomobject]@{ Status = 'waiting'; Unread = $false })) 0 '並び順: 待ちが先頭'
Assert-Equal (Get-Rank ([pscustomobject]@{ Status = 'idle'; Unread = $true })) 1 '並び順: 完了が次'
Assert-Equal (Get-Rank ([pscustomobject]@{ Status = 'busy'; Unread = $false })) 2 '並び順: 実行中'
Assert-Equal (Get-Rank ([pscustomobject]@{ Status = 'idle'; Unread = $false })) 3 '並び順: 待機が最後'
Assert-Equal (Get-StatusLabel ([pscustomobject]@{ Status = 'waiting'; WaitingFor = 'sandbox request' })) '待ち（sandbox request）' '未知の waitingFor はそのまま表示する'
# shell (the turn has ended and only a background shell is running. D-167 to D-169)
Assert-Equal (Get-Rank ([pscustomobject]@{ Status = 'shell'; Unread = $true })) 1 '並び順: 未確認の shell は完了と同じ'
Assert-Equal (Get-Rank ([pscustomobject]@{ Status = 'shell'; Unread = $false })) 2 '並び順: 確認した shell は実行中と同じ'
Assert-Equal (Get-StatusLabel ([pscustomobject]@{ Status = 'shell'; Unread = $true })) '完了' '未確認の shell は完了'
Assert-Equal (Get-StatusLabel ([pscustomobject]@{ Status = 'shell'; Unread = $false })) 'シェル実行中' '確認した shell はシェル実行中'
Assert-Equal (Get-AlertLevel @([pscustomobject]@{ Key = '1'; Status = 'busy'; Unread = $false }, [pscustomobject]@{ Key = '2'; Status = 'shell'; Unread = $false })) 'busy' 'トレイ: 実行中とシェル実行中だけなら緑'
Assert-Equal (Get-AlertLevel @([pscustomobject]@{ Key = '2'; Status = 'shell'; Unread = $true })) 'done' 'トレイ: 未確認の shell は完了'

# ---------------------------------------------------------------------------
Write-Host '== dev サーバーの見分け（Test-ServerShell / Update-ServerShells / Update-ShellIdle。D-171、D-172）'
$tp = [datetime]'2026-01-03T00:00:00'
function New-Proc {
    param([int]$Id, [int]$Parent, [string]$Name, $Created)
    return [pscustomobject]@{ ProcessId = $Id; ParentProcessId = $Parent; Name = $Name; CreationDate = $Created }
}
$script:FakeProcs = @(
    # 100: the only background shell (the Bash tool) is a dev server. There are also MCP servers (node directly below, and in the form cmd /c npx)
    (New-Proc 100 1 'claude.exe' $tp)
    (New-Proc 101 100 'bash.exe' $tp.AddSeconds(1))
    (New-Proc 102 101 'bash.exe' $tp.AddSeconds(2))
    (New-Proc 103 102 'python.exe' $tp.AddSeconds(3))
    (New-Proc 110 100 'node.exe' $tp.AddSeconds(1))
    (New-Proc 111 110 'node.exe' $tp.AddSeconds(2))
    (New-Proc 112 100 'cmd.exe' $tp.AddSeconds(1))
    (New-Proc 113 112 'node.exe' $tp.AddSeconds(2))
    # 150: a background shell with a dev server, and one that does not listen (such as a build)
    (New-Proc 150 1 'claude.exe' $tp)
    (New-Proc 151 150 'bash.exe' $tp.AddSeconds(1))
    (New-Proc 152 151 'node.exe' $tp.AddSeconds(2))
    (New-Proc 153 150 'bash.exe' $tp.AddSeconds(5))
    (New-Proc 154 153 'node.exe' $tp.AddSeconds(6))
    # 170: a dev server from the PowerShell tool (pwsh.exe under cmd.exe)
    (New-Proc 170 1 'claude.exe' $tp)
    (New-Proc 171 170 'cmd.exe' $tp.AddSeconds(1))
    (New-Proc 172 171 'pwsh.exe' $tp.AddSeconds(2))
    (New-Proc 173 172 'node.exe' $tp.AddSeconds(3))
    (New-Proc 174 170 'powershell.exe' $tp.AddSeconds(4))
    # 175: the only background shell is a pwsh.exe under cmd.exe (the PowerShell tool)
    (New-Proc 175 1 'claude.exe' $tp)
    (New-Proc 176 175 'cmd.exe' $tp.AddSeconds(1))
    (New-Proc 177 176 'pwsh.exe' $tp.AddSeconds(2))
    (New-Proc 178 177 'node.exe' $tp.AddSeconds(3))
    # 180: a shell that started before the session (a reused PID). 190: a child that started before its parent
    (New-Proc 180 1 'claude.exe' $tp)
    (New-Proc 181 180 'bash.exe' $tp.AddSeconds(-5))
    (New-Proc 182 180 'pwsh.exe' $tp.AddSeconds(1))
    (New-Proc 190 1 'claude.exe' $tp)
    (New-Proc 191 190 'pwsh.exe' $tp.AddSeconds(1))
    (New-Proc 192 191 'node.exe' $tp.AddSeconds(-10))
    # 200: the case of names, and a child without a known start time
    (New-Proc 200 1 'claude.exe' $tp)
    (New-Proc 201 200 'BASH.EXE' $tp.AddSeconds(1))
    (New-Proc 202 201 'node.exe' $null)
    # 300: the start time of the session is unknown. 310: no background shell (only an MCP server listens)
    (New-Proc 300 1 'claude.exe' $null)
    (New-Proc 301 300 'bash.exe' $tp.AddSeconds(1))
    (New-Proc 310 1 'claude.exe' $tp)
    (New-Proc 311 310 'cmd.exe' $tp.AddSeconds(1))
    (New-Proc 312 311 'node.exe' $tp.AddSeconds(2))
)
Assert-True (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 103 = $true } -SessionId 100) '裏のシェルの子孫が待ち受けていれば dev サーバー（MCP サーバーは裏のシェルと数えない）'
Assert-True (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 101 = $true } -SessionId 100) 'シェルそのものが待ち受けていても dev サーバー'
Assert-Equal (Test-ServerShell -Processes $script:FakeProcs -Listening @{} -SessionId 100) $false '待ち受けるプロセスがなければ dev サーバーでない'
Assert-Equal (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 100 = $true; 110 = $true; 111 = $true; 112 = $true; 113 = $true } -SessionId 100) $false 'セッションそのものと、MCP サーバー（直下の node と、下で node が動く cmd.exe）は見ない'
Assert-True (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 152 = $true; 154 = $true } -SessionId 150) '裏のシェルが全部 dev サーバーなら dev サーバー'
Assert-Equal (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 152 = $true } -SessionId 150) $false '待ち受けない裏のシェル（ビルドなど）も動いていれば、dev サーバーだけではない（D-173）'
Assert-Equal (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 173 = $true } -SessionId 170) $false 'cmd.exe の下の pwsh.exe（PowerShell のツール）は裏のシェルと数える（待ち受けない powershell.exe があれば dev サーバーだけではない）'
Assert-True (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 173 = $true; 174 = $true } -SessionId 170) 'cmd.exe の下の pwsh.exe と、直下の powershell.exe が両方待ち受けていれば dev サーバー'
Assert-True (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 178 = $true } -SessionId 175) '裏のシェルが cmd.exe の下の pwsh.exe（PowerShell のツール）だけでも、dev サーバーを見分ける'
Assert-Equal (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 182 = $true } -SessionId 180) $true 'セッションより前に起動したシェル（PID の使い回し）は、裏のシェルと数えない'
Assert-Equal (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 192 = $true } -SessionId 190) $false '親より前に起動した子はたどらない'
Assert-True (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 201 = $true } -SessionId 200) 'シェルの名前は大文字小文字を区別しない'
Assert-Equal (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 202 = $true } -SessionId 200) $false '起動時刻が分からない子はたどらない'
Assert-Equal (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 103 = $true } -SessionId 200) $false 'ほかのセッションの dev サーバーは見ない'
Assert-Equal (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 301 = $true } -SessionId 300) $false 'セッションの起動時刻が分からなければ、たどらない'
Assert-Equal (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 311 = $true; 312 = $true } -SessionId 310) $false '裏のシェルがなければ（MCP サーバーだけが待ち受けていても）dev サーバーでない'
Assert-Equal (Test-ServerShell -Processes $script:FakeProcs -Listening @{ 103 = $true } -SessionId 999) $false 'セッションのプロセスがなければ dev サーバーでない'
$fakeIndex = New-ProcessIndex -Processes $script:FakeProcs
Assert-True (Test-ServerShell -Processes @() -Listening @{ 103 = $true } -SessionId 100 -Index $fakeIndex) '作っておいた表（New-ProcessIndex）を渡せば、それを使う'

$fresh = New-StateEntry -Key '100' -Status 'shell' -StartedAt $null -Now $tp
Assert-Equal "$($null -eq $fresh.Server)|$($null -eq $fresh.ShellOverride)|$($fresh.ShellIdle)" 'True|True|False' '新しいセッションは、見分けも右クリックの選択もまだ'
$eShell = New-StateEntry -Key '100' -Status 'shell' -StartedAt $null -Now $tp
$eBusy = New-StateEntry -Key '200' -Status 'busy' -StartedAt $null -Now $tp; $eBusy.Server = $true
$eCodex = New-StateEntry -Key 'codex:s1' -Status 'idle' -StartedAt $null -Now $tp
$eOdd = New-StateEntry -Key 'orca:e:p' -Status 'shell' -StartedAt $null -Now $tp
$script:ProbeCalls = 0
$getProcs = { $script:ProbeCalls++; $script:FakeProcs }
$getListen = { @(103) }
Update-ServerShells -Entries @($eShell, $eBusy, $eCodex, $eOdd) -GetProcesses $getProcs -GetListening $getListen
Assert-Equal $eShell.Server $true 'shell のセッションに dev サーバーがあるかを見分ける'
Assert-Equal $eBusy.Server $null 'shell でないセッションは、見分けを消す'
Assert-Equal $eOdd.Server $null 'PID でないキーのセッションは、見分けない'
Assert-Equal $script:ProbeCalls 1 'プロセスの一覧は、1 回の取り込みで 1 回だけ取る'
Update-ServerShells -Entries @($eBusy, $eCodex) -GetProcesses $getProcs -GetListening $getListen
Assert-Equal $script:ProbeCalls 1 'shell のセッションがなければ、プロセスを調べない'
Update-ServerShells -Entries @($eShell) -GetProcesses { throw 'probe failed' } -GetListening $getListen
Assert-Equal $eShell.Server $true '調べられなければ、前の見分けのまま'

$eSrv = New-StateEntry -Key '1' -Status 'shell' -StartedAt $null -Now $tp; $eSrv.Server = $true
$eSh = New-StateEntry -Key '2' -Status 'shell' -StartedAt $null -Now $tp; $eSh.Server = $false
$eRun = New-StateEntry -Key '3' -Status 'busy' -StartedAt $null -Now $tp; $eRun.ShellOverride = $true
Update-ShellIdle -Entries @($eSrv, $eSh, $eRun) -AutoIdle $true
Assert-Equal "$($eSrv.ShellIdle)|$($eSh.ShellIdle)|$($eRun.ShellIdle)" 'True|False|False' 'メニューがオンなら、dev サーバーのセッションだけ待機として出す（shell でなければ出さない）'
Assert-Equal "$(Get-StatusLabel $eSrv)|$(Get-Rank $eSrv)" '待機（サーバー）|3' '待機として出す dev サーバーは「待機（サーバー）」で、並びは待機'
Assert-Equal "$(Get-StatusLabel $eSh)|$(Get-Rank $eSh)" 'シェル実行中|2' 'dev サーバーでないシェルは、シェル実行中のまま'
$pd = Get-ThemePalette -Theme 'Dark'
Assert-True ([object]::ReferenceEquals((Get-RowStyle -Palette $pd -Entry $eSrv), $pd.Rows[3])) '待機として出す行は、待機の色'
Assert-Equal (Get-AlertLevel @($eRun, $eSrv)) 'none' 'トレイ: 待機として出すものは、待機と数える'
Assert-Equal (Test-SessionVisible ([pscustomobject]@{ Status = 'shell'; Unread = $false; Sdk = $true; ShellIdle = $true })) $false '拡張機能のパネルのセッションは、待機として出すなら一覧に出さない'
Update-ShellIdle -Entries @($eSrv, $eSh) -AutoIdle $false
Assert-Equal "$($eSrv.ShellIdle)|$(Get-StatusLabel $eSrv)" 'False|シェル実行中' 'メニューがオフなら、dev サーバーもシェル実行中'
$eSh.ShellOverride = $true
Update-ShellIdle -Entries @($eSrv, $eSh) -AutoIdle $false
Assert-Equal "$($eSh.ShellIdle)|$(Get-StatusLabel $eSh)" 'True|待機（シェル）' '右クリックで選べば、dev サーバーでないシェルも待機（シェル）として出す（メニューがオフでも）'
$eSrv.ShellOverride = $false
Update-ShellIdle -Entries @($eSrv, $eSh) -AutoIdle $true
Assert-Equal "$($eSrv.ShellIdle)|$(Get-StatusLabel $eSrv)" 'False|シェル実行中' '右クリックで外せば、メニューがオンでも dev サーバーをシェル実行中として出す'
Assert-Equal "$(Get-ShellIdleChoice -Entry $eSrv -AutoIdle $true)|$(Get-ShellIdleChoice -Entry $eSh -AutoIdle $false)" 'False|True' '右クリックの選択は、メニューより先に当てる'
$eSh.Unread = $true
Assert-Equal "$(Get-StatusLabel $eSh)|$(Get-Rank $eSh)" '完了|1' '待機として出すものでも、確認するまでは完了（D-171 の Q6）'
$eSh.Unread = $false
$eSh.Status = 'idle'
Update-ShellIdle -Entries @($eSh) -AutoIdle $true
Assert-Equal "$($eSh.ShellIdle)|$(Get-StatusLabel $eSh)" 'False|待機' '裏のシェルが止まれば、ふつうの待機'
Assert-Equal $eSh.ShellOverride $true '右クリックの選択は、セッションが終わるまで覚える'

Write-Host '== AndonShellProbe（プロセスの一覧と、TCP で待ち受けるポートの持ち主。D-172）'
Initialize-ShellProbeType
Initialize-ShellProbeType   # The second time does nothing (does not define it again)
$sw = [Diagnostics.Stopwatch]::StartNew()
$native = @([AndonShellProbe]::GetProcesses())
$nativeMs = $sw.ElapsedMilliseconds
$me = @($native | Where-Object { $_.ProcessId -eq $PID })
Assert-Equal $me.Count 1 'プロセスの一覧に、このプロセスがいる'
$meProc = Get-Process -Id $PID
Assert-True ($me.Count -eq 1 -and $me[0].ParentProcessId -gt 0 -and $me[0].Name -ieq ($meProc.ProcessName + '.exe')) 'このプロセスの親の PID と名前を読める'
Assert-True ($me.Count -eq 1 -and $me[0].CreationDate -is [datetime] -and [Math]::Abs(($me[0].CreationDate - $meProc.StartTime).TotalSeconds) -lt 2) 'このプロセスの起動時刻は、Get-Process と同じ'
$parentId = 0; if ($me.Count -eq 1) { $parentId = $me[0].ParentProcessId }
Assert-True (@($native | Where-Object { $_.ProcessId -eq $parentId }).Count -le 1) '親の PID で、親を引ける（重ならない）'
$sw.Restart()
$listeningBefore = @([AndonShellProbe]::GetListeningProcessIds())
$listenMs = $sw.ElapsedMilliseconds
Write-Host ("       プロセス {0} 個を {1} ms、待ち受けの持ち主 {2} 個を {3} ms で取った" -f $native.Count, $nativeMs, $listeningBefore.Count, $listenMs)
$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
$listener.Start()
try { Assert-True (@([AndonShellProbe]::GetListeningProcessIds()) -contains $PID) 'IPv4 で待ち受けを始めたら、持ち主の一覧にこのプロセスが入る' }
finally { $listener.Stop() }
$listener6 = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::IPv6Loopback, 0)
$started6 = $false
try { $listener6.Start(); $started6 = $true } catch { Write-Host '[SKIP] IPv6 で待ち受けられないので、IPv6 の持ち主の一覧は確かめない' }
if ($started6) {
    try {
        $listening6 = @([AndonShellProbe]::GetListeningProcessIds())
        Assert-True ($listening6 -contains $PID) 'IPv6 で待ち受けを始めたら、持ち主の一覧にこのプロセスが入る'
    }
    finally { $listener6.Stop() }
}
Assert-True (@([AndonShellProbe]::GetListeningProcessIds() | Where-Object { $_ -le 4 }).Count -eq 0) '持ち主の一覧に、Idle（0）と System（4）は入れない'

# Whether the GUI part recognizes them at every refresh, and decides again from the tray menu and the menu of the row
$shellAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'andon.ps1'), [ref]$null, [ref]$null)
$serverCalls = @($shellAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Update-ServerShells' }, $true))
$idleCalls = @($shellAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Update-ShellIdle' }, $true))
Assert-Equal "$($serverCalls.Count)|$($idleCalls.Count)" '1|3' 'Update-ServerShells は取り込みの 1 か所で、Update-ShellIdle は取り込み・トレイのメニュー・右クリックの 3 か所で呼ぶ'
$menuIds = @($shellAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'New-TextMenuItem' }, $true) | ForEach-Object { $_.CommandElements[1].Extent.Text.Trim("'") })
Assert-True ($menuIds -ccontains 'menu.serverIdle' -and $menuIds -ccontains 'row.showIdle' -and (Get-AndonText 'menu.serverIdle') -ceq 'dev サーバーは待機として出す' -and (Get-AndonText 'row.showIdle') -ceq '待機として出す') 'トレイのメニューに「dev サーバーは待機として出す」、行の右クリックに「待機として出す」がある'

# ---------------------------------------------------------------------------
Write-Host '== Get-AlertLevel / Get-AlertNotice'
$script:State = @{}
$null = Update-SessionState -Sessions @((New-Session 1 'busy'), (New-Session 2 'idle')) -Now $t0
Assert-Equal $script:State['1'].AlertAt $null '通知していないものは AlertAt が空'
Assert-Equal (Get-AlertLevel @($script:State.Values)) 'none' '実行中と待機が混ざれば none'
Assert-Equal (Get-AlertLevel @()) 'none' 'セッションがなければ none'
Assert-Equal (Get-AlertLevel @($script:State['1'])) 'busy' '実行中が 1 件だけなら busy'
$busy2 = [pscustomobject]@{ Key = '7'; Status = 'busy'; Unread = $false }
Assert-Equal (Get-AlertLevel @($script:State['1'], $busy2)) 'busy' '全部が実行中なら busy'
$unknown = [pscustomobject]@{ Key = '8'; Status = 'unknown'; Unread = $false }
Assert-Equal (Get-AlertLevel @($script:State['1'], $unknown)) 'none' '実行中と、状態の分からないものが混ざれば none'
Assert-Equal (Get-AlertLevel @($script:State['1'], ([pscustomobject]@{ Key = '9'; Status = 'idle'; Unread = $true }))) 'done' '実行中と完了なら done'
Assert-Equal (Get-AlertLevel @($script:State['1'], ([pscustomobject]@{ Key = '9'; Status = 'waiting'; Unread = $true }))) 'waiting' '実行中と待ちなら waiting'

# The tray icons are made in the GUI part (after the dot-source boundary), so check with the syntax tree that $script:Icons has an icon
# for every color that Get-AlertLevel returns. Without one, the tray icon would disappear in that color
$andonAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'andon.ps1'), [ref]$null, [ref]$null)
$levelAst = $andonAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-AlertLevel' }, $true)
$levels = @($levelAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.ReturnStatementAst] }, $true) |
        ForEach-Object { $_.Pipeline.GetPureExpression().Value } | Sort-Object)
Assert-Equal ($levels -join ',') 'busy,done,none,waiting' 'Get-AlertLevel が返す色は 4 つ'
$iconsAst = $andonAst.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:Icons' }, $true)
$iconKeys = @()
if ($iconsAst) {
    $iconKeys = @($iconsAst.Right.Find({ param($n) $n -is [System.Management.Automation.Language.HashtableAst] }, $true).KeyValuePairs |
            ForEach-Object { $_.Item1.Value })
}
foreach ($level in $levels) {
    Assert-True ($iconKeys -contains $level) "トレイのアイコン（`$script:Icons）に $level がある"
}
Assert-Equal (Get-AlertNotice -Entries @($script:State.Values) -Now $t0) $null '新しい待ちも完了もなければ通知しない'

$t1 = $t0.AddSeconds(5)
$null = Update-SessionState -Sessions @((New-Session 1 'idle'), (New-Session 2 'idle')) -Now $t1
Assert-Equal $script:State['1'].AlertAt $t1 '完了した時刻を記録する'
Assert-Equal (Get-AlertLevel @($script:State.Values)) 'done' '完了だけなら done'
$notice = Get-AlertNotice -Entries @($script:State.Values) -Now $t1
Assert-Equal $notice.Title '完了 · s1' '題は、状態とセッション名'
Assert-Equal $notice.Text 'Claude Code' '本文は種類。フォルダの名前は、セッション名と同じなら繰り返さない'
Assert-Equal $notice.Key '1' '通知のクリックで開くセッション'

$t2 = $t0.AddSeconds(10)
$null = Update-SessionState -Sessions @((New-Session 1 'idle'), (New-Session 2 'busy'), (New-Session 3 'waiting' 'permission prompt')) -Now $t2
Assert-Equal (Get-AlertLevel @($script:State.Values)) 'waiting' '待ちがあれば、完了があっても waiting'
$notice = Get-AlertNotice -Entries @($script:State.Values) -Now $t2
Assert-Equal "$($notice.Title)|$($notice.Text)" '許可待ち · s3|Claude Code' '前の回に通知したもの（s1 の完了）は含めない'

$t3 = $t0.AddSeconds(15)
$null = Update-SessionState -Sessions @((New-Session 1 'idle'), (New-Session 2 'idle'), (New-Session 3 'waiting' 'permission prompt'),
    (New-Session 4 'waiting' 'input needed'), (New-Session 5 'waiting'), (New-Session 6 'waiting')) -Now $t3
$notice = Get-AlertNotice -Entries @($script:State.Values) -Now $t3
Assert-Equal $notice.Title '質問待ち · s4（ほか 3 件）' '2 件以上なら、先頭の待ちを題にして、残りの件数を添える'
Assert-Equal $notice.Text "待ち · s5（Claude Code）`n待ち · s6（Claude Code）`n完了 · s2（Claude Code）" '残りは、待ちを先に、種類を付けて本文に並べる'
Assert-Equal $notice.Key '4' 'クリックで開くのは、題に出ているセッション'
$notice = Get-AlertNotice -Entries @($script:State.Values) -Now $t3 -MaxLines 2
Assert-Equal "$($notice.Title)|$($notice.Text)" "質問待ち · s4（ほか 3 件）|待ち · s5（Claude Code）`n待ち · s6（Claude Code）`n…" '本文に並べきれなければ、最後を「…」にする'
$script:State['2'].Unread = $false
Assert-Equal (Get-AlertNotice -Entries @($script:State['2']) -Now $t3) $null '既読にした完了は通知しない'

$noName = [pscustomobject]@{ Key = '9'; Status = 'waiting'; Unread = $true; Name = ''; Cwd = 'C:\work\proj'; WaitingFor = ''; AlertAt = $t3 }
$notice = Get-AlertNotice -Entries @($noName) -Now $t3
Assert-Equal "$($notice.Title)|$($notice.Text)" '待ち · proj|Claude Code' 'セッション名がなければ、題はフォルダの名前'
$noName.Name = 'api-refactor'
$notice = Get-AlertNotice -Entries @($noName) -Now $t3
Assert-Equal "$($notice.Title)|$($notice.Text)" '待ち · api-refactor|Claude Code · proj' '名前がフォルダの名前と違えば、本文にフォルダの名前も出す'
$noName.Name = "a`r`n  b"
Assert-Equal (Get-AlertNotice -Entries @($noName) -Now $t3).Title '待ち · a b' '名前の改行は空白にする（題の行を増やさない）'
$noName.Name = ''; $noName.Cwd = ''
$notice = Get-AlertNotice -Entries @($noName) -Now $t3
Assert-Equal "$($notice.Title)|$($notice.Text)" '待ち · 9|Claude Code' '名前もフォルダもなくても、題と本文は空にしない（本文が空だと、通知を出せない）'
# A Windows notification has up to 63 characters in the title and 255 in the text. In 5.1, the rest is silently lost
$noName.Name = 'x' * 300
$notice = Get-AlertNotice -Entries @($noName) -Now $t3
Assert-Equal $notice.Title ('待ち · ' + 'x' * 57 + '…') '長い名前は、題が 63 文字に収まるように縮める'
$noName.Name = 'x' * 56 + [char]::ConvertFromUtf32(0x1F431) + 'x' * 10
Assert-Equal (Get-AlertNotice -Entries @($noName) -Now $t3).Title ('待ち · ' + 'x' * 56 + '…') '絵文字の途中では切らない'
$noName.Name = 'x' * 300
$long = @(foreach ($k in '9', 'a', 'b', 'c', 'd') { $o = $noName.PSObject.Copy(); $o.Key = $k; $o })
$notice = Get-AlertNotice -Entries $long -Now $t3
Assert-Equal "$($notice.Title.Length)|$($notice.Title.EndsWith('x…（ほか 4 件）'))" '63|True' '名前が長くても、題に「ほか N 件」を残す'
$noticeLines = @($notice.Text -split "`n")
Assert-Equal "$($noticeLines.Count)|$(@($noticeLines | Where-Object { $_.EndsWith('x…（Claude Code）') }).Count)|$($noticeLines[-1])|$($notice.Text.Length -le 250)" '4|3|…|True' '名前が長くても、本文の各行に種類を残し、全体を収める'
$noName.Name = 's'; $noName.Cwd = 'C:\work\' + 'y' * 300
Assert-Equal (Get-AlertNotice -Entries @($noName) -Now $t3).Text.Length 250 '長いフォルダの名前も、本文に収まるように縮める'

# Sessions that are left out of notifications ($Quiet. When Orca sessions are set not to notify. D-136)
$notice = Get-AlertNotice -Entries @($script:State.Values) -Now $t3 -Quiet @{ '4' = $true }
Assert-Equal "$($notice.Title)|$($notice.Text)" '待ち · s5（ほか 1 件）|待ち · s6（Claude Code）' 'Quiet にあるセッションは、通知に載せず、件数にも入れない'
Assert-Equal $notice.Key '5' 'Quiet にあるセッションは、通知のクリックで開くセッションにもならない'
Assert-Equal (Get-AlertNotice -Entries @($script:State.Values) -Now $t3 -Quiet @{ '4' = $true; '5' = $true; '6' = $true }) $null '新しい待ち・完了がどれも Quiet なら、通知しない'
Assert-Equal (Get-AlertNotice -Entries @($script:State.Values) -Now $t3 -Quiet @{}).Key '4' 'Quiet が空なら、これまでと同じ'
Assert-Equal (Get-AlertNotice -Entries @($script:State.Values) -Now $t3 -Quiet $null).Key '4' 'Quiet が $null でも、これまでと同じ'

# ---------------------------------------------------------------------------
Write-Host '== デバイス表示用の状態の書き出し（Get-DeviceStateModel / Export-AndonDeviceState / Remove-AndonDeviceState）'
$deviceNow = [datetime]'2026-01-01T12:00:00'
$deviceEntries = @(
    (New-StateEntry -Key '101' -Status 'waiting' -StartedAt $null -Now $deviceNow),
    (New-StateEntry -Key '102' -Status 'busy' -StartedAt $null -Now $deviceNow),
    (New-StateEntry -Key '103' -Status 'shell' -StartedAt $null -Now $deviceNow)
)
$deviceEntries[0].Name = 'alpha'; $deviceEntries[0].Cwd = 'C:\work\alpha'; $deviceEntries[0].WaitingFor = 'permission prompt'
$deviceEntries[0].Since = $deviceNow.AddMinutes(-3)
$deviceEntries[1].Name = ''; $deviceEntries[1].Cwd = 'C:\work\beta'
$deviceEntries[2].Name = 'gamma'; $deviceEntries[2].Cwd = 'C:\work\gamma'; $deviceEntries[2].Kind = 'codex'
$model = Get-DeviceStateModel -Entries $deviceEntries -Now $deviceNow
Assert-Equal $model.v 1 'デバイス表示: 形式の版'
Assert-Equal $model.alert 'waiting' 'デバイス表示: 全体の状態は待ち'
Assert-Equal $model.pending 1 'デバイス表示: 待ち・完了の件数'
Assert-Equal $model.rows.Count 3 'デバイス表示: 行の数'
Assert-Equal $model.rows[0].label '許可待ち' 'デバイス表示: 許可待ちの文'
Assert-Equal "$($model.lang)|$($model.rows[0].status)|$($model.rows[1].status)|$($model.rows[2].status)|$($model.rows[0].Contains('text'))" 'ja|permission|busy|shell|False' 'デバイス表示: 言語と、状態の符号。日本語なら text は書かない'
$script:AndonLanguage = 'en'
try {
    $modelEn = Get-DeviceStateModel -Entries $deviceEntries -Now $deviceNow
    $modelOne = Get-DeviceStateModel -Entries $deviceEntries[0] -Now $deviceNow
    Assert-Equal "$($modelEn.lang)|$(@($modelEn.rows | ForEach-Object { $_.label + '=' + $_.text }) -join ',')" 'en|許可待ち=Needs permission,実行中=Running,シェル実行中=Shell running' 'デバイス表示: 英語なら text に英語。label は、前の端末のために日本語のまま'
    Assert-Equal "$(@($modelOne.rows).Count)|$(@($modelOne.rows)[0].text)" '1|Needs permission' 'デバイス表示: 1 件だけでも同じ'
}
finally { $script:AndonLanguage = 'ja' }
Assert-Equal $model.rows[0].style 0 'デバイス表示: 待ちの色の番号'
Assert-Equal $model.rows[0].since ([long]([DateTimeOffset]$deviceNow.AddMinutes(-3)).ToUnixTimeSeconds()) 'デバイス表示: Since は Unix 秒'
Assert-Equal $model.rows[1].name 'beta' 'デバイス表示: 名前がなければフォルダの名前'
Assert-Equal $model.rows[2].style 'shell' 'デバイス表示: 確認した shell は shell の色'
Assert-Equal $model.rows[2].agent 'Codex' 'デバイス表示: Codex の印'
$modelEmpty = Get-DeviceStateModel -Entries @() -Now $deviceNow
Assert-Equal $modelEmpty.alert 'none' 'デバイス表示: セッションがなければ none'
Assert-Equal $modelEmpty.rows.Count 0 'デバイス表示: セッションがなければ行なし'

$deviceDir = Join-Path ([IO.Path]::GetTempPath()) ('andon-device-test-' + [Guid]::NewGuid().ToString('N'))
$devicePath = Join-Path $deviceDir 'state.json'
try {
    Export-AndonDeviceState -Entries $deviceEntries -Now $deviceNow -Path $devicePath
    Assert-True (Test-Path -LiteralPath $devicePath) 'デバイス表示: 状態ファイルが書かれる'
    $written = [IO.File]::ReadAllText($devicePath, [Text.Encoding]::UTF8)
    $parsed = $written | ConvertFrom-Json
    Assert-Equal $parsed.rows[0].label '許可待ち' 'デバイス表示: 書かれた JSON が読める'
    Export-AndonDeviceState -Entries $deviceEntries -Now $deviceNow.AddMinutes(5) -Path $devicePath
    Assert-Equal ([IO.File]::ReadAllText($devicePath, [Text.Encoding]::UTF8)) $written 'デバイス表示: 中身が同じなら書き直さない（now だけの違いでは書かない）'
    $deviceEntries[1].Status = 'idle'; $deviceEntries[1].Unread = $true
    Export-AndonDeviceState -Entries $deviceEntries -Now $deviceNow.AddMinutes(6) -Path $devicePath
    Assert-True (([IO.File]::ReadAllText($devicePath, [Text.Encoding]::UTF8)) -cne $written) 'デバイス表示: 状態が変われば書き直す'
    Assert-Equal ([int]([IO.File]::ReadAllBytes($devicePath)[0])) 0x7B 'デバイス表示: BOM を付けない（先頭のバイトは {）'
    $deviceEntries[0].Name = 'Alpha'
    Export-AndonDeviceState -Entries $deviceEntries -Now $deviceNow.AddMinutes(7) -Path $devicePath
    Assert-True (([IO.File]::ReadAllText($devicePath, [Text.Encoding]::UTF8)) -cmatch '"name":"Alpha"') 'デバイス表示: 大文字と小文字だけの違いでも書き直す'

    # While a reader has the file open. Called with the setting that does not stop on errors (Continue), as in the GUI part of andon
    $deviceEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $deviceReader = New-Object IO.FileStream($devicePath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        try {
            $deviceEntries[0].Name = 'held'
            Export-AndonDeviceState -Entries $deviceEntries -Now $deviceNow.AddMinutes(8) -Path $devicePath
            Assert-True (([IO.File]::ReadAllText($devicePath, [Text.Encoding]::UTF8)) -cmatch '"name":"Alpha"') 'デバイス表示: 読む側が開いているあいだは、置き換えられない'
        }
        finally { $deviceReader.Dispose() }
        Export-AndonDeviceState -Entries $deviceEntries -Now $deviceNow.AddMinutes(9) -Path $devicePath
        Assert-True (([IO.File]::ReadAllText($devicePath, [Text.Encoding]::UTF8)) -cmatch '"name":"held"') 'デバイス表示: 置き換えられなかった分は、次に呼ばれたときに書く'

        $deviceReader = New-Object IO.FileStream($devicePath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        try {
            [IO.File]::WriteAllText($devicePath + '.tmp', 'x')
            Remove-AndonDeviceState -Path $devicePath
            Assert-True (Test-Path -LiteralPath $devicePath) 'デバイス表示: 読む側が開いているあいだは、消せない'
            Assert-Equal $script:DeviceStateLeft $true 'デバイス表示: 消せなかったことを覚える'
            Assert-True (-not (Test-Path -LiteralPath ($devicePath + '.tmp'))) 'デバイス表示: 一時ファイルも消す'
        }
        finally { $deviceReader.Dispose() }
        Remove-AndonDeviceState -Path $devicePath
        Assert-True (-not (Test-Path -LiteralPath $devicePath)) 'デバイス表示: 読む側が閉じたあとに呼び直すと、消える'
        Assert-Equal $script:DeviceStateLeft $false 'デバイス表示: 消せたら、覚えた印を戻す'
    }
    finally { $ErrorActionPreference = $deviceEap }
    Export-AndonDeviceState -Entries $deviceEntries -Now $deviceNow.AddMinutes(10) -Path $devicePath
    Assert-True (Test-Path -LiteralPath $devicePath) 'デバイス表示: 消したあとは、中身が同じでも書き直す'
    Remove-AndonDeviceState -Path $devicePath
    Assert-True (-not (Test-Path -LiteralPath $devicePath)) 'デバイス表示: 消すとファイルがなくなる'

    # Rows at the end are removed when the state does not fit in the longest line that a device accepts (devices/protocol.md)
    $bridgeText = Get-Content -LiteralPath (Join-Path $root 'andon-device-bridge.ps1') -Raw -Encoding UTF8
    $bridgeMax = [int][regex]::Match($bridgeText, '(?m)^\$script:MaxLineBytes = (\d+)').Groups[1].Value
    Assert-Equal ($script:DeviceStateMaxBytes + 23) $bridgeMax 'デバイス表示: 大きさの上限は、ブリッジが送れる大きさ（包む 23 バイトを除く）と同じ'
    $manyEntries = @(foreach ($i in 1..120) {
            $e = New-StateEntry -Key "$i" -Status 'busy' -StartedAt $null -Now $deviceNow
            $e.Name = ('セッション' * 8) + $i; $e.Cwd = "C:\work\folder$i"
            $e
        })
    $manyEntries[119].Status = 'waiting'
    Export-AndonDeviceState -Entries $manyEntries -Now $deviceNow -Path $devicePath
    $bytes = [IO.File]::ReadAllBytes($devicePath).Length
    $many = [IO.File]::ReadAllText($devicePath, [Text.Encoding]::UTF8) | ConvertFrom-Json
    $sent = @($many.rows).Count
    # The size of the first row that did not fit (with the comma before it)
    $nextRow = @((Get-DeviceStateModel -Entries $manyEntries -Now $deviceNow).rows)[[Math]::Min($sent, 119)]
    $next = [Text.Encoding]::UTF8.GetByteCount((ConvertTo-Json -InputObject $nextRow -Compress)) + 1
    Assert-True ($bytes -le $script:DeviceStateMaxBytes -and $bytes + $next -gt $script:DeviceStateMaxBytes) "デバイス表示: 長すぎれば、上限に収まるだけの行を書く（$bytes バイト、$sent 行）"
    Assert-Equal "$($many.rows[0].name)|$($many.rows[-1].name)" "$($manyEntries[0].Name)|$($manyEntries[$sent - 1].Name)" 'デバイス表示: 除くのは後ろの行'
    Assert-Equal "$($many.alert)|$($many.pending)" 'waiting|1' 'デバイス表示: 除いた行も、全体の状態と件数には数える'
    Export-AndonDeviceState -Entries $manyEntries -Now $deviceNow.AddMinutes(1) -Path $devicePath
    Assert-Equal ([IO.File]::ReadAllText($devicePath, [Text.Encoding]::UTF8) | ConvertFrom-Json).now $many.now 'デバイス表示: 行を除いていても、中身が同じなら書き直さない'
    Remove-AndonDeviceState -Path $devicePath
    Remove-AndonDeviceState -Path $devicePath
    Assert-True (-not (Test-Path -LiteralPath $devicePath)) 'デバイス表示: ないファイルを消しても失敗しない'
}
finally {
    if (Test-Path -LiteralPath $deviceDir) { Remove-Item -LiteralPath $deviceDir -Recurse -Force }
}

# ---------------------------------------------------------------------------
Write-Host '== 外部デバイスへの表示: ブリッジの起動・停止（Update-DeviceBridge など）'
function New-FakeBridgeProcess {
    $p = New-Object PSObject -Property @{ HasExited = $false; ExitCode = $null; Killed = 0; Disposed = $false; ExitsInTime = $true }
    $p | Add-Member ScriptMethod Kill { $this.Killed++; $this.HasExited = $true }
    $p | Add-Member ScriptMethod Dispose { $this.Disposed = $true }
    $p | Add-Member ScriptMethod WaitForExit { param($ms) if ($this.ExitsInTime) { $this.HasExited = $true }; return $this.ExitsInTime }
    return $p
}
$b0 = [datetime]'2026-01-01T00:00:00'
$bridgeLog = New-Object System.Collections.Generic.List[string]
$bridgeStart = { $bridgeLog.Add('start'); New-FakeBridgeProcess }
$bridgeSignal = { $bridgeLog.Add('stop') }
function Step-Bridge { param($Bridge, [bool]$Wanted, [double]$At) Update-DeviceBridge -Bridge $Bridge -Wanted $Wanted -Now $b0.AddSeconds($At) -Start $bridgeStart -Signal $bridgeSignal }

$bridge = New-DeviceBridgeState
Step-Bridge $bridge $false 0
Assert-Equal "$($bridgeLog -join ',')|$($null -eq $bridge.Process)" '|True' 'オフなら、ブリッジを起動しない'
Step-Bridge $bridge $true 1
Step-Bridge $bridge $true 2
Assert-Equal ($bridgeLog -join ',') 'start' 'オンなら起動する。動いているあいだは、もう 1 つ起動しない'
$proc = $bridge.Process
Step-Bridge $bridge $false 10
Step-Bridge $bridge $false 11
Assert-Equal "$($bridgeLog -join ',')|$($proc.Killed)" 'start,stop|0' 'オフにしたら、止める合図を 1 回だけ送る（すぐにはプロセスを止めない）'
Step-Bridge $bridge $false 14.9
Assert-Equal $proc.Killed 0 '合図を送ってから 5 秒は待つ'
Step-Bridge $bridge $false 15
Assert-Equal $proc.Killed 1 '合図から 5 秒たっても終わらなければ、プロセスを止める'
Step-Bridge $bridge $false 16
Assert-Equal "$($null -eq $bridge.Process)|$($proc.Disposed)|$($bridge.Failures)" 'True|True|0' '終わったら片付ける。andon が止めたものは、落ちたことにしない'

# Turned on again while it is stopping
$bridgeLog.Clear()
$bridge = New-DeviceBridgeState
Step-Bridge $bridge $true 0
$proc = $bridge.Process
Step-Bridge $bridge $false 1
Step-Bridge $bridge $true 2
Assert-Equal ($bridgeLog -join ',') 'start,stop' '止める途中でオンに戻しても、前のブリッジが終わるまで、次を起動しない'
$proc.HasExited = $true
Step-Bridge $bridge $true 3
Assert-Equal "$($bridgeLog -join ',')|$($bridge.Failures)" 'start,stop,start|0' '前のブリッジが終わったら、すぐ起動し直す'
$proc = $bridge.Process
Step-Bridge $bridge $true 60
Assert-Equal $proc.Killed 0 '起動し直したブリッジは、止めない'
$bridge = New-DeviceBridgeState
Step-Bridge $bridge $true 0
$proc = $bridge.Process
Step-Bridge $bridge $false 1
Step-Bridge $bridge $true 6
Assert-Equal $proc.Killed 1 '止める途中でオンに戻したときも、5 秒で終わらなければ止める'

# When it ended on its own
$bridgeLog.Clear()
$bridge = New-DeviceBridgeState
Step-Bridge $bridge $true 0
$bridge.Process.ExitCode = 1; $bridge.Process.HasExited = $true
Step-Bridge $bridge $true 1
Step-Bridge $bridge $true 5.9
Assert-Equal ($bridgeLog -join ',') 'start' '落ちたら、すぐには起動し直さない'
Step-Bridge $bridge $true 6
Assert-Equal ($bridgeLog -join ',') 'start,start' '5 秒後に起動し直す'
$bridge.Process.ExitCode = 1; $bridge.Process.HasExited = $true
Step-Bridge $bridge $true 7
Step-Bridge $bridge $true 16
Assert-Equal ($bridgeLog -join ',') 'start,start' '続けて落ちたら、間を長くする'
Step-Bridge $bridge $true 17
Assert-Equal ($bridgeLog -join ',') 'start,start,start' '2 回目は 10 秒後に起動し直す'
$bridge.Process.ExitCode = 1; $bridge.Process.HasExited = $true
Step-Bridge $bridge $true 100
Assert-Equal $bridge.Failures 1 '60 秒より長く動いたあとに落ちたら、数え直す'
Step-Bridge $bridge $false 101
Step-Bridge $bridge $true 102
Assert-Equal ($bridgeLog -join ',') 'start,start,start,start' 'オフにしてオンにし直したら、待たずに起動する'
$bridge.Process.ExitCode = 2; $bridge.Process.HasExited = $true
Step-Bridge $bridge $true 112
Step-Bridge $bridge $true 171
Assert-Equal $bridgeLog.Count 4 'ほかのブリッジが動いていた（終了コード 2）なら、60 秒は起動し直さない'
Step-Bridge $bridge $true 172
Assert-Equal $bridgeLog.Count 5 '60 秒たったら、もう一度起動する'
$bridge = New-DeviceBridgeState
$bridgeThrew = $false
try { Update-DeviceBridge -Bridge $bridge -Wanted $true -Now $b0 -Start { throw 'no powershell' } -Signal $bridgeSignal } catch { $bridgeThrew = $true }
Assert-Equal "$bridgeThrew|$($bridge.NextStart.ToString('HH:mm:ss'))" 'False|00:00:05' '起動できなくても例外にせず、5 秒後に試し直す'
Assert-Equal ((1..8 | ForEach-Object { Get-DeviceBridgeRetryDelay -Failures $_ }) -join ',') '5,10,20,40,80,160,300,300' '起動し直すまでの間は、5 分まで長くする'
Assert-Equal "$(Get-DeviceBridgeRetryDelay -Failures 1 -ExitCode 2)|$(Get-DeviceBridgeRetryDelay -Failures 8 -ExitCode 2)" '60|300' '終了コード 2 の間は、60 秒より短くしない'

# When andon exits
$bridgeLog.Clear()
$bridge = New-DeviceBridgeState
Stop-DeviceBridge -Bridge $bridge -Signal $bridgeSignal
Assert-Equal $bridgeLog.Count 0 '動いていなければ、合図を送らない'
$proc = New-FakeBridgeProcess
$bridge.Process = $proc
Stop-DeviceBridge -Bridge $bridge -Signal $bridgeSignal
Assert-Equal "$($bridgeLog -join ',')|$($proc.Killed)|$($null -eq $bridge.Process)" 'stop|0|True' 'andon を終了するとき、合図を送って終わるのを待つ'
$proc = New-FakeBridgeProcess
$proc.ExitsInTime = $false
$bridge.Process = $proc
Stop-DeviceBridge -Bridge $bridge -Signal $bridgeSignal
Assert-Equal $proc.Killed 1 '待っても終わらなければ、プロセスを止める'

# Sending the signal
$bridgeEventName = 'Local\andon-test-' + [guid]::NewGuid().ToString('N')
Assert-Equal (Send-DeviceBridgeStop -EventName $bridgeEventName) $false '合図を受けるブリッジがなければ $false'
$bridgeEvent = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::ManualReset, $bridgeEventName)
try { Assert-Equal "$(Send-DeviceBridgeStop -EventName $bridgeEventName)|$($bridgeEvent.WaitOne(0))" 'True|True' 'ブリッジに合図が届く' }
finally { $bridgeEvent.Dispose() }

# How it is started. Really starts a stand-in script once, in a folder with spaces and ' (does not start the bridge)
$bridgeDir = Join-Path ([IO.Path]::GetTempPath()) ("andon bridge' test-" + [guid]::NewGuid().ToString('N'))
try {
    [void][IO.Directory]::CreateDirectory($bridgeDir)
    $stub = Join-Path $bridgeDir 'stub.ps1'
    [IO.File]::WriteAllText($stub, "param([int]`$ParentPid)`r`nif (`$ParentPid -eq 4321 -and `$PSVersionTable.PSVersion.Major -eq 5) { `$x = ConvertFrom-Json '{}'; exit 7 }`r`nexit 1`r`n", (New-Object System.Text.UTF8Encoding($true)))
    $bridgePsi = New-DeviceBridgeStartInfo -ScriptPath $stub -ParentPid 4321
    Assert-Equal "$($bridgePsi.CreateNoWindow)|$($bridgePsi.UseShellExecute)|$($bridgePsi.WorkingDirectory -eq $env:USERPROFILE)" 'True|False|True' 'ウィンドウを出さず、作業フォルダをインストール先にしない'
    $stubProc = [Diagnostics.Process]::Start($bridgePsi)
    if (-not $stubProc.WaitForExit(30000)) { $stubProc.Kill(); [void]$stubProc.WaitForExit(5000) }
    Assert-Equal $stubProc.ExitCode 7 'パスに空白や引用符があっても、Windows PowerShell 5.1 で起動し、andon の PID を渡す'
    $stubProc.Dispose()
}
finally { if (Test-Path -LiteralPath $bridgeDir) { Remove-Item -LiteralPath $bridgeDir -Recurse -Force } }

Write-Host '== 一覧の行を書き換える（Set-ListRows）'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
function New-TestRow {
    param([string]$Key, [string]$Text, $Back = [System.Drawing.Color]::Empty, $Fore = [System.Drawing.Color]::Empty, [bool]$Bold = $false)
    return [pscustomobject]@{ Key = $Key; Texts = @($Text, "$Text-2"); Back = $Back; Fore = $Fore; Bold = $Bold }
}
function Get-ListText { param($List) return (@(foreach ($i in $List.Items) { "$($i.Tag)=$($i.SubItems[0].Text),$($i.SubItems[1].Text)" }) -join ' ') }
$rowList = New-Object System.Windows.Forms.ListView
$rowBold = New-Object System.Drawing.Font($rowList.Font, [System.Drawing.FontStyle]::Bold)
try {
    $rowList.View = [System.Windows.Forms.View]::Details
    $rowList.MultiSelect = $false
    [void]$rowList.Columns.Add('a', 100); [void]$rowList.Columns.Add('b', 100)
    [void]$rowList.Handle   # Creates the window and passes the rows to the list of Windows (nothing is shown on the screen)
    $red = [System.Drawing.Color]::FromArgb(255, 200, 0, 0)
    Set-ListRows -List $rowList -Rows @((New-TestRow 'a' '1' $red $red $true), (New-TestRow 'b' '2'), (New-TestRow 'c' '3')) -SelectedKey 'b' -BoldFont $rowBold
    Assert-Equal (Get-ListText $rowList) 'a=1,1-2 b=2,2-2 c=3,3-2' '空の一覧に行を足す'
    Assert-Equal "$($rowList.Items[0].BackColor.ToArgb() -eq $red.ToArgb())|$($rowList.Items[0].ForeColor.ToArgb() -eq $red.ToArgb())|$([object]::ReferenceEquals($rowList.Items[0].Font, $rowBold))" 'True|True|True' '行の色と太字'
    Assert-Equal "$($rowList.Items[1].BackColor -eq $rowList.BackColor)|$($rowList.Items[1].Font.Bold)" 'True|False' '色を決めない行は、一覧の色と字'
    Assert-Equal (@($rowList.SelectedItems | ForEach-Object { $_.Tag }) -join ',') 'b' 'キーの行を選ぶ'
    $before = @($rowList.Items | ForEach-Object { $_ })
    Set-ListRows -List $rowList -Rows @((New-TestRow 'n' '9'), (New-TestRow 'a' '1'), (New-TestRow 'b' '2x' $red $red $true), (New-TestRow 'c' '3')) -SelectedKey 'b' -BoldFont $rowBold
    Assert-Equal (Get-ListText $rowList) 'n=9,9-2 a=1,1-2 b=2x,2x-2 c=3,3-2' '行が増え、並びが変わったら、書き換える'
    Assert-Equal (@(0..2 | Where-Object { [object]::ReferenceEquals($before[$_], $rowList.Items[$_]) }).Count) 3 '今ある行は、消さずに使う（スクロールバーを動かさない）'
    Assert-Equal "$($rowList.Items[0].BackColor -eq $rowList.BackColor)|$($rowList.Items[0].ForeColor -eq $rowList.ForeColor)|$($rowList.Items[0].Font.Bold)" 'True|True|False' '前の行の色と太字が残らない'
    Assert-Equal "$($rowList.Items[2].BackColor.ToArgb() -eq $red.ToArgb())|$([object]::ReferenceEquals($rowList.Items[2].Font, $rowBold))" 'True|True' '今ある行にも、色と太字を付ける'
    Assert-Equal (@($rowList.SelectedItems | ForEach-Object { $_.Tag }) -join ',') 'b' '並びが変わっても、同じセッションを選んだままにする'
    $rowList.BackColor = [System.Drawing.Color]::FromArgb(255, 10, 20, 30)
    Set-ListRows -List $rowList -Rows @((New-TestRow 'n' '9'), (New-TestRow 'c' '3')) -SelectedKey 'b' -BoldFont $rowBold
    Assert-Equal (Get-ListText $rowList) 'n=9,9-2 c=3,3-2' '行が減ったら、末尾を消す'
    Assert-Equal "$($rowList.Items[0].BackColor.ToArgb() -eq $rowList.BackColor.ToArgb())|$($rowList.SelectedItems.Count)" 'True|0' '一覧の色が変わったら従い、選んでいたセッションが消えたら選ばない'
    Set-ListRows -List $rowList -Rows @() -SelectedKey '' -BoldFont $rowBold
    Assert-Equal $rowList.Items.Count 0 '行がなければ空にする'
}
finally { $rowList.Dispose(); $rowBold.Dispose() }

Write-Host '== 一覧を書き換えたあとのスクロール位置（Get-ListTopIndex）'
Assert-Equal (Get-ListTopIndex -Keys @('a', 'b', 'c', 'd') -TopKey 'c' -TopIndex 2) 2 '並びが同じなら、同じ位置'
Assert-Equal (Get-ListTopIndex -Keys @('x', 'a', 'b', 'c') -TopKey 'c' -TopIndex 2) 3 '上に行が増えても、一番上に見えていたセッションを一番上に保つ'
Assert-Equal (Get-ListTopIndex -Keys @('c', 'd') -TopKey 'c' -TopIndex 2) 0 '上の行が減っても、一番上に見えていたセッションを一番上に保つ'
Assert-Equal (Get-ListTopIndex -Keys @('a', 'b', 'd', 'e') -TopKey 'c' -TopIndex 2) 2 'そのセッションが消えたら、同じ行数の位置'
Assert-Equal (Get-ListTopIndex -Keys @('a', 'b') -TopKey 'z' -TopIndex 5) 1 '行が減って届かなければ、最後の行'
Assert-Equal (Get-ListTopIndex -Keys @('x', 'a', 'b') -TopKey 'a' -TopIndex 0) 0 '先頭を見ていたら、上に増えた行（新しい待ちなど）が見えるよう、先頭のまま'
Assert-Equal (Get-ListTopIndex -Keys @() -TopKey 'a' -TopIndex 3) 0 '行がなければ 0'
Assert-Equal (Get-ListTopIndex -Keys @('a', 'b') -TopKey $null -TopIndex -1) 0 '前の一覧に行がなければ 0'

Write-Host '== 点滅を止める（Get-VSCodeRootName / Test-VSCodeWindowTitle / Get-PendingFlashKeys）'
Assert-Equal (Get-VSCodeRootName 'C:\work\proj\proj.code-workspace') 'proj' 'workspace はファイル名から拡張子を除いたもの'
Assert-Equal (Get-VSCodeRootName 'C:\work\proj') 'proj' 'フォルダはフォルダ名'
Assert-Equal (Get-VSCodeRootName 'C:\work\proj\') 'proj' '末尾の区切りを無視する'
Assert-Equal (Get-VSCodeRootName '') $null '開くものがなければ $null'
Assert-Equal "$(Get-VSCodeRootName 'C:\')|$(Get-VSCodeRootName 'd:')" 'C:|d:' 'ドライブの直下は、ドライブの文字（今のフォルダの名前を返さない）'

Assert-True (Test-VSCodeWindowTitle 'andon.ps1 - proj - Visual Studio Code' 'proj') '既定の題名（ファイル - フォルダ - アプリ）'
Assert-True (Test-VSCodeWindowTitle 'proj - Visual Studio Code' 'proj') 'エディタを開いていない題名'
Assert-True (Test-VSCodeWindowTitle 'andon.ps1 - proj (Workspace) - Visual Studio Code' 'proj') 'workspace の題名'
Assert-True (Test-VSCodeWindowTitle 'andon.ps1 - proj (ワークスペース) - Visual Studio Code' 'proj') '日本語の workspace の題名'
Assert-True (Test-VSCodeWindowTitle '● andon.ps1 - PROJ - Visual Studio Code' 'proj') '保存していない印と大文字小文字を無視する'
Assert-True (Test-VSCodeWindowTitle 'a.ps1 - proj - Work - Visual Studio Code' 'proj') 'プロファイル名が入った題名'
Assert-Equal (Test-VSCodeWindowTitle 'proj - other - Visual Studio Code' 'proj') $false '先頭（開いているファイル名）は見ない'
Assert-Equal (Test-VSCodeWindowTitle 'a.ps1 - project2 - Visual Studio Code' 'proj') $false '名前の前半が同じだけの別のフォルダは数えない'
Assert-True (Test-VSCodeWindowTitle 'a.ps1 - c: - Visual Studio Code' 'C:') 'ドライブの直下を開いた題名'
Assert-True (Test-VSCodeWindowTitle 'a.ps1 - My - Proj - Visual Studio Code' 'My - Proj') '名前に「 - 」が入るフォルダの題名'
Assert-True (Test-VSCodeWindowTitle 'My - Proj - Visual Studio Code' 'My - Proj') '名前に「 - 」が入り、エディタを開いていない題名'
Assert-True (Test-VSCodeWindowTitle 'a.ps1 - My - Proj (Workspace) - Visual Studio Code' 'My - Proj') '名前に「 - 」が入る workspace の題名'
Assert-Equal (Test-VSCodeWindowTitle 'My - Proj - other - Visual Studio Code' 'My - Proj') $false '名前に「 - 」が入っていても、先頭（開いているファイル名）は見ない'
Assert-Equal (Test-VSCodeWindowTitle 'a.ps1 - My - Other - Visual Studio Code' 'My - Proj') $false '「 - 」の前だけが同じ別のフォルダは数えない'
Assert-Equal (Test-VSCodeWindowTitle 'My' 'My - Proj') $false '題名のほうが短ければ数えない'
Assert-Equal (Test-VSCodeWindowTitle '' 'proj') $false '前面が VS Code でなければ（題名が空なら）数えない'
Assert-Equal (Test-VSCodeWindowTitle 'proj - Visual Studio Code' $null) $false '名前が分からなければ数えない'

function New-FlashMark { param($RootName, [long]$Window = 0) return [pscustomobject]@{ RootName = $RootName; Window = $Window } }
$flashState = @{
    '1' = [pscustomobject]@{ Key = '1'; Status = 'waiting'; Unread = $true }
    '2' = [pscustomobject]@{ Key = '2'; Status = 'idle'; Unread = $true }
    '3' = [pscustomobject]@{ Key = '3'; Status = 'busy'; Unread = $false }
    '5' = [pscustomobject]@{ Key = '5'; Status = 'waiting'; Unread = $true }
}
$flashKeys = @{ '1' = (New-FlashMark 'p1'); '2' = (New-FlashMark 'p2'); '3' = (New-FlashMark 'p3'); '4' = (New-FlashMark 'p4'); '5' = (New-FlashMark $null 5005) }
$kept = Get-PendingFlashKeys -FlashKeys $flashKeys -State $flashState -ForegroundTitle $null
Assert-Equal ((@($kept.Keys) | Sort-Object) -join ',') '1,2,5' '待ちと完了は残し、実行中に戻ったものと終わったものは外す'
$kept = Get-PendingFlashKeys -FlashKeys $flashKeys -State $flashState -ForegroundTitle 'a.ps1 - p1 - Visual Studio Code' -ForegroundWindow 7007
Assert-Equal ((@($kept.Keys) | Sort-Object) -join ',') '2,5' '前面の VS Code のウィンドウで開いているものは外す（ほかのウィンドウが前面でも、ターミナルのセッションは残す）'
Assert-Equal $kept['2'].RootName 'p2' '残したものは見分け方を保つ'
$kept = Get-PendingFlashKeys -FlashKeys $kept -State $flashState -ForegroundTitle $null -ForegroundWindow 5005
Assert-Equal ((@($kept.Keys) | Sort-Object) -join ',') '2' 'VS Code の外のターミナルのセッションは、そのウィンドウが前面にあれば外す'
$kept = Get-PendingFlashKeys -FlashKeys @{ '5' = (New-FlashMark 'p5' 5005) } -State $flashState -ForegroundTitle 'a.ps1 - p5 - Visual Studio Code'
Assert-Equal $kept.Count 1 'ターミナルのセッションは、題名に同じ名前の VS Code のウィンドウが前面にあっても外さない（ウィンドウで見分ける）'
$flashState['2'].Unread = $false
$kept = Get-PendingFlashKeys -FlashKeys @{ '2' = (New-FlashMark 'p2') } -State $flashState -ForegroundTitle $null
Assert-Equal $kept.Count 0 '既読にした完了も外す（残りがなければ点滅を止める）'
$flashState['1'] | Add-Member -NotePropertyName Group -NotePropertyValue 'orca'
$flashState['5'] | Add-Member -NotePropertyName Group -NotePropertyValue 'local'
$flashBoth = @{ '1' = (New-FlashMark 'p1'); '5' = (New-FlashMark $null 5005) }
$kept = Get-PendingFlashKeys -FlashKeys $flashBoth -State $flashState -ForegroundTitle $null -OrcaMode 0
Assert-Equal ((@($kept.Keys) | Sort-Object) -join ',') '5' '「表示しない」にしたグループのセッションは、点滅のきっかけから外す（D-161 の 4）'
$kept = Get-PendingFlashKeys -FlashKeys $flashBoth -State $flashState -ForegroundTitle $null -LocalMode 0 -OrcaMode 1
Assert-Equal ((@($kept.Keys) | Sort-Object) -join ',') '1' '「表示するだけ」のグループのセッションは、点滅を続ける（D-137）'

$markCwd = Join-Path ([IO.Path]::GetTempPath()) ('andon-mark-' + [guid]::NewGuid().ToString('N'))
$markEntry = [pscustomobject]@{ Key = '1'; Cwd = $markCwd }
$mark = Get-FlashMark -Entry $markEntry -SessionWindow ([pscustomobject]@{ Handle = [long]4242; IsCode = $false })
Assert-Equal "$($mark.RootName)|$($mark.Window)" '|4242' 'VS Code の外のターミナルのセッションは、ウィンドウで見分ける'
$mark = Get-FlashMark -Entry $markEntry -SessionWindow ([pscustomobject]@{ Handle = [long]4242; IsCode = $true })
Assert-Equal "$($mark.RootName)|$($mark.Window)" ((Split-Path -Leaf $markCwd) + '|0') 'VS Code のターミナルのセッションは、これまでどおり VS Code の題名で見分ける'
$mark = Get-FlashMark -Entry $markEntry -SessionWindow $null
Assert-Equal "$($mark.RootName)|$($mark.Window)" ((Split-Path -Leaf $markCwd) + '|0') 'ウィンドウが分からないセッションは、VS Code の題名で見分ける'

# ---------------------------------------------------------------------------
Write-Host '== セッションを映しているウィンドウ（Find-SessionConsoleWindow）'
$t0 = [datetime]'2026-01-01T12:00:00'
function New-Proc { param([int]$Id, [int]$Parent, [string]$Name, [int]$At) return [pscustomobject]@{ ProcessId = $Id; ParentProcessId = $Parent; Name = $Name; CreationDate = $t0.AddSeconds($At) } }
function New-ConsoleWin {
    param([long]$Handle, [string]$Class, [int]$ProcessId, [bool]$Visible = $true, [long]$Owner = 0, [int]$OwnerProcessId = 0, [bool]$OwnerVisible = $true)
    return [pscustomobject]@{ Handle = $Handle; ClassName = $Class; ProcessId = $ProcessId; Visible = $Visible; OwnerHandle = $Owner; OwnerProcessId = $OwnerProcessId; OwnerVisible = $OwnerVisible }
}
$sessionProcs = @(
    (New-Proc 1 0 'explorer.exe' 0)
    (New-Proc 2 1 'Code.exe' 1)              # VS Code
    (New-Proc 3 2 'Code.exe' 2)              # The process that owns the terminals of VS Code
    (New-Proc 4 3 'pwsh.exe' 3)              # A shell in the integrated terminal of VS Code
    (New-Proc 5 4 'claude.exe' 4)            # A session in the integrated terminal of VS Code
    (New-Proc 6 4 'powershell.exe' 5)        # A shell opened from the terminal of VS Code in another window (Windows Terminal)
    (New-Proc 7 6 'claude.exe' 6)            # Its session
    (New-Proc 8 1 'WindowsTerminal.exe' 1)
    (New-Proc 9 2 'Code.exe' 2)              # The process that runs the extensions of VS Code
    (New-Proc 10 9 'claude.exe' 7)           # A session of a panel of the extension
    (New-Proc 11 1 'cmd.exe' 1)              # A cmd window that conhost draws
    (New-Proc 12 11 'claude.exe' 8)          # Its session
    (New-Proc 20 1 'cmd.exe' 0)              # The cmd that started VS Code (it has a window)
    (New-Proc 21 20 'Code.exe' 1)
    (New-Proc 22 21 'claude.exe' 2)          # A session of a panel of the extension in that VS Code
    (New-Proc 30 31 'claude.exe' 10)         # The parent has ended, and another process reuses its PID
    (New-Proc 31 1 'cmd.exe' 20)
    (New-Proc 40 41 'claude.exe' 3)
    (New-Proc 41 42 'powershell.exe' 2)      # A PseudoConsoleWindow without an owner (it is unknown which window shows it)
    (New-Proc 42 1 'cmd.exe' 1)
    (New-Proc 50 51 'claude.exe' 3)
    (New-Proc 51 1 'cmd.exe' 2)              # A hidden console
    (New-Proc 60 8 'claude.exe' 3)           # A session started directly by Windows Terminal (the session created the console)
    (New-Proc 70 71 'claude.exe' 3)
    (New-Proc 71 8 'pwsh.exe' 2)             # The owner (the window of Windows Terminal) is hidden
    (New-Proc 80 1 'Orca.exe' 1)             # The main Orca (it has a window)
    (New-Proc 81 80 'Orca.exe' 2)            # The Orca that runs the panes (daemon-host. It has no window)
    (New-Proc 82 81 'pwsh.exe' 3)            # A shell in an Orca pane (a PseudoConsoleWindow without an owner)
    (New-Proc 83 82 'claude.exe' 4)          # A session in an Orca pane
    (New-Proc 84 82 'codex.exe' 5)           # Codex in an Orca pane
    (New-Proc 85 1 'Orca.exe' 1)             # An Orca without a visible window
    (New-Proc 86 85 'pwsh.exe' 2)
    (New-Proc 87 86 'claude.exe' 3)
    (New-Proc 88 89 'pwsh.exe' 3)            # The parent has ended, and an Orca that started later reuses its PID
    (New-Proc 89 1 'Orca.exe' 10)
    (New-Proc 90 88 'claude.exe' 4)
    (New-Proc 91 80 'pwsh.exe' 3)            # A PseudoConsoleWindow whose owner is a window of Orca
    (New-Proc 92 91 'claude.exe' 4)
    (New-Proc 96 80 'claude.exe' 5)          # A session that the main Orca started without a console window (an agent in the form of a chat)
    (New-Proc 97 81 'claude.exe' 5)          # A session that the Orca that runs the panes (daemon-host) started without a console window
    (New-Proc 98 85 'claude.exe' 4)          # A session that an Orca without a visible window started without a console window
    (New-Proc 95 80 'Code.exe' 2)            # VS Code started from an Orca pane
    (New-Proc 93 95 'pwsh.exe' 3)            # A PseudoConsoleWindow without an owner in the terminal of that VS Code
    (New-Proc 94 93 'claude.exe' 4)
)
$sessionWins = @(
    (New-ConsoleWin 104 'PseudoConsoleWindow' 4 -Visible $false -Owner 2002 -OwnerProcessId 2)
    (New-ConsoleWin 106 'PseudoConsoleWindow' 6 -Owner 8008 -OwnerProcessId 8)
    (New-ConsoleWin 1011 'ConsoleWindowClass' 11)
    (New-ConsoleWin 1020 'ConsoleWindowClass' 20)
    (New-ConsoleWin 1031 'ConsoleWindowClass' 31)
    (New-ConsoleWin 141 'PseudoConsoleWindow' 41 -Visible $false)
    (New-ConsoleWin 1042 'ConsoleWindowClass' 42)
    (New-ConsoleWin 1051 'ConsoleWindowClass' 51 -Visible $false)
    (New-ConsoleWin 160 'PseudoConsoleWindow' 60 -Visible $false -Owner 8009 -OwnerProcessId 8)
    (New-ConsoleWin 171 'PseudoConsoleWindow' 71 -Visible $false -Owner 8010 -OwnerProcessId 8 -OwnerVisible $false)
    (New-ConsoleWin 182 'PseudoConsoleWindow' 82 -Visible $false)
    (New-ConsoleWin 186 'PseudoConsoleWindow' 86 -Visible $false)
    (New-ConsoleWin 188 'PseudoConsoleWindow' 88 -Visible $false)
    (New-ConsoleWin 191 'PseudoConsoleWindow' 91 -Visible $false -Owner 8080 -OwnerProcessId 80)
    (New-ConsoleWin 193 'PseudoConsoleWindow' 93 -Visible $false)
)
# The Orca processes with a visible window (in the form of Get-OrcaWindowList). The Orca with PID 85 has no visible window, so it is not included
$sessionApps = @(
    [pscustomobject]@{ ProcessId = 80; Handle = [long]8080; Path = 'C:\Apps\orca\Orca.exe' }
    [pscustomobject]@{ ProcessId = 89; Handle = [long]8089; Path = 'C:\Apps\orca2\Orca.exe' }
)
function Format-SessionWindow { param($W) if ($null -eq $W) { return 'null' } return '{0}|{1}' -f $W.Handle, $W.IsCode }
function Format-OrcaWindow { param($W) if ($null -eq $W) { return 'null' } return '{0}|{1}|{2}' -f $W.Handle, $W.IsCode, $W.OrcaPath }
function Find-TestSessionWindow { param([int]$Id, [string]$Code = 'Code') return Format-SessionWindow (Find-SessionConsoleWindow -Processes $sessionProcs -Windows $sessionWins -Id $Id -CodeProcessName $Code -AppWindows $sessionApps) }
function Find-TestOrcaWindow { param([int]$Id) return Format-OrcaWindow (Find-SessionConsoleWindow -Processes $sessionProcs -Windows $sessionWins -Id $Id -AppWindows $sessionApps) }
Assert-Equal (Find-TestSessionWindow 5) '2002|True' 'VS Code の統合ターミナルのセッションは、そのターミナルを映している VS Code のウィンドウ（VS Code のもの）'
Assert-Equal (Find-TestSessionWindow 7) '8008|False' '親をたどると VS Code に着いても、Windows Terminal に映っていれば、その Windows Terminal のウィンドウ'
Assert-Equal (Find-TestSessionWindow 10) 'null' '拡張機能のパネルのセッション（VS Code が起動した）は、ターミナルのウィンドウを持たない'
Assert-Equal (Find-TestSessionWindow 12) '1011|False' 'conhost が描く cmd のウィンドウは、そのウィンドウ'
Assert-Equal (Find-TestSessionWindow 22) 'null' 'たどる途中で VS Code に着いたら、それより上（VS Code を起動した cmd のウィンドウ）はたどらない'
Assert-Equal (Find-TestSessionWindow 30) 'null' '子より後に起動した「親」（PID の使い回し）はたどらない'
Assert-Equal (Find-TestSessionWindow 40) 'null' '持ち主のない PseudoConsoleWindow では、映しているウィンドウが分からない（それより上の cmd のウィンドウもたどらない）'
Assert-Equal (Find-TestSessionWindow 50) 'null' '隠れたコンソールのウィンドウは前面に出さない'
Assert-Equal (Find-TestSessionWindow 60) '8009|False' 'セッションがコンソールを作ったときは、セッションのウィンドウの持ち主'
Assert-Equal (Find-TestSessionWindow 70) 'null' '持ち主のウィンドウが隠れていれば、前面に出さない'
Assert-Equal (Find-TestSessionWindow 99) 'null' '一覧にないプロセス（終わったセッション）は $null'
Assert-Equal (Find-TestSessionWindow 5 'Code - Insiders') '2002|False' 'VS Code かどうかは、見つけた VS Code のプロセス名で見分ける'
$kindEntry = [pscustomobject]@{ Key = '7'; Kind = 'background' }
Assert-Equal (Format-SessionWindow (Find-SessionWindow -Entry $kindEntry -Processes $sessionProcs -Windows $sessionWins)) 'null' 'background のセッションは、ターミナルのウィンドウを探さない（作業フォルダを VS Code で開く）'
$kindEntry.Kind = 'interactive'
Assert-Equal (Format-SessionWindow (Find-SessionWindow -Entry $kindEntry -Processes $sessionProcs -Windows $sessionWins)) '8008|False' '対話のセッションは、ターミナルのウィンドウを探す'
$kindEntry.Kind = ''
Assert-Equal (Format-SessionWindow (Find-SessionWindow -Entry $kindEntry -Processes $sessionProcs -Windows $sessionWins)) '8008|False' 'kind が分からなければ、対話のセッションとして探す'

Write-Host '== Orca の区画のセッションのウィンドウ（Find-OrcaWindow）'
Assert-Equal (Find-TestOrcaWindow 83) '8080|False|C:\Apps\orca\Orca.exe' 'Orca の区画のセッションは、区画を動かす Orca の親（ウィンドウを持つ Orca）のウィンドウ'
Assert-Equal (Find-TestOrcaWindow 84) '8080|False|C:\Apps\orca\Orca.exe' 'Orca の区画の Codex のプロセスからも、同じ Orca のウィンドウに着く'
Assert-Equal (Find-TestOrcaWindow 87) 'null' 'Orca のウィンドウが見えなければ、映しているウィンドウが分からない（VS Code で開く）'
Assert-Equal (Find-TestOrcaWindow 90) 'null' '子より後に起動した Orca（PID の使い回し）はたどらない'
Assert-Equal (Find-TestOrcaWindow 92) '8080|False|C:\Apps\orca\Orca.exe' '持ち主が Orca のウィンドウなら、そのウィンドウで、タブも選べるようにする'
Assert-Equal (Find-TestOrcaWindow 94) 'null' '持ち主のない PseudoConsoleWindow から Orca を探す途中で VS Code に着いたら、それより上（VS Code を起動した Orca）はたどらない'
Assert-Equal (Find-TestOrcaWindow 7) '8008|False|' 'Windows Terminal のセッションは、Orca として扱わない'
Assert-Equal (Format-OrcaWindow (Find-SessionConsoleWindow -Processes $sessionProcs -Windows $sessionWins -Id 83)) 'null' 'Orca のウィンドウの一覧を渡さなければ（Orca が動いていなければ）、Orca の区画のセッションは見つからない'
Assert-Equal (Find-TestOrcaWindow 12) '1011|False|' 'conhost が描く cmd のウィンドウは、Orca として扱わない'
Assert-Equal (Find-TestOrcaWindow 96) '8080|False|C:\Apps\orca\Orca.exe' 'Orca の本体がコンソールのウィンドウを持たせずに起動したセッションは、その Orca のウィンドウ（D-165）'
Assert-Equal (Find-TestOrcaWindow 97) '8080|False|C:\Apps\orca\Orca.exe' 'daemon-host が起動したセッションでも、コンソールのウィンドウがなければ、Orca の本体のウィンドウ'
Assert-Equal (Find-TestOrcaWindow 98) 'null' 'ウィンドウが見えない Orca が起動したセッションは、映しているウィンドウが分からない（VS Code で開く）'
Assert-Equal (Format-OrcaWindow (Find-SessionConsoleWindow -Processes $sessionProcs -Windows $sessionWins -Id 96)) 'null' 'Orca のウィンドウの一覧を渡さなければ、Orca が直接起動したセッションも見つからない'

Write-Host '== ウィンドウを探す起点（Get-SessionWindowProcessId）と、Codex のセッションのウィンドウ'
Assert-Equal (Get-SessionWindowProcessId ([pscustomobject]@{ Key = '83'; Kind = 'interactive' })) 83 'Claude の対話のセッションは、セッションのプロセスから探す'
Assert-Equal (Get-SessionWindowProcessId ([pscustomobject]@{ Key = '83'; Kind = 'background' })) 0 'background のセッションは探さない'
$codexTerminal = [pscustomobject]@{ Key = 'codex:t'; Kind = 'codex'; HostPid = 84; HostStart = $t0.AddSeconds(5).ToUniversalTime().Ticks; HostKind = 'terminal' }
Assert-Equal (Get-SessionWindowProcessId $codexTerminal) 84 'ターミナルの中の Codex は、Codex のプロセスから探す（D-127）'
Assert-Equal (Format-OrcaWindow (Find-SessionWindow -Entry $codexTerminal -Processes $sessionProcs -Windows $sessionWins -AppWindows $sessionApps)) '8080|False|C:\Apps\orca\Orca.exe' 'Orca の区画の Codex は、Orca のウィンドウ'
$codexTerminal.HostPid = 7
$codexTerminal.HostStart = $t0.AddSeconds(6).ToUniversalTime().Ticks
Assert-Equal (Format-SessionWindow (Find-SessionWindow -Entry $codexTerminal -Processes $sessionProcs -Windows $sessionWins -AppWindows $sessionApps)) '8008|False' 'Orca の外のターミナルの Codex も、Claude と同じく、そのターミナルのウィンドウ（D-127）'
$codexTerminal.HostStart = $t0.AddSeconds(9).ToUniversalTime().Ticks
Assert-Equal (Find-SessionWindow -Entry $codexTerminal -Processes $sessionProcs -Windows $sessionWins -AppWindows $sessionApps) $null 'Codex のプロセスの起動時刻が記録と違えば（PID の使い回し）、探さない'
$codexTerminal.HostStart = [long]0
Assert-Equal (Format-SessionWindow (Find-SessionWindow -Entry $codexTerminal -Processes $sessionProcs -Windows $sessionWins -AppWindows $sessionApps)) '8008|False' '起動時刻が記録になければ、確かめずに探す'
$codexTerminal.HostPid = 999
$codexTerminal.HostStart = [long]1
Assert-Equal (Find-SessionWindow -Entry $codexTerminal -Processes $sessionProcs -Windows $sessionWins -AppWindows $sessionApps) $null 'Codex のプロセスが一覧になければ、探さない'
foreach ($hostKind in @('daemon', 'vscode', '')) {
    $codexOther = [pscustomobject]@{ Key = 'codex:d'; Kind = 'codex'; HostPid = 84; HostStart = [long]0; HostKind = $hostKind }
    Assert-Equal (Get-SessionWindowProcessId $codexOther) 0 "HostKind が「$hostKind」の Codex は、ウィンドウを探さない（作業フォルダを VS Code で開く）"
}
Assert-Equal (Get-SessionWindowProcessId ([pscustomobject]@{ Key = 'codex:z'; Kind = 'codex'; HostPid = 0; HostStart = [long]0; HostKind = 'terminal' })) 0 'Codex のプロセスが分からなければ、探さない'
Write-Host '== セッションのグループ（Test-OrcaAncestor / Get-SessionGroup / Update-SessionGroups。D-156、D-160、D-161）'
$groupById = @{}
foreach ($p in $sessionProcs) { $groupById[[int]$p.ProcessId] = $p }
function Get-TestGroup { param([string]$Key, [string]$Kind = 'interactive') return Get-SessionGroup -Entry ([pscustomobject]@{ Key = $Key; Kind = $Kind }) -ById $groupById }
Assert-Equal (Get-TestGroup '83') 'orca' 'Orca の区画のセッションは orca'
Assert-Equal (Get-TestGroup '87') 'orca' 'Orca のウィンドウが見えなくても、先祖に Orca があれば orca（ウィンドウは見ない）'
Assert-Equal (Get-TestGroup '92') 'orca' '持ち主が Orca のウィンドウのコンソールのセッションも orca'
Assert-Equal (Get-TestGroup '96') 'orca' 'Orca が直接起動したセッションも、Orca のグループ'
Assert-Equal (Get-TestGroup '94') 'local' 'Orca の区画から起動した VS Code の中のセッションは、VS Code に先に着くので local'
Assert-Equal (Get-TestGroup '90') 'local' '子より後に起動した Orca（親の PID の使い回し）はたどらないので local'
Assert-Equal (Get-TestGroup '5') 'local' 'VS Code の統合ターミナルのセッションは local'
Assert-Equal (Get-TestGroup '10') 'local' 'VS Code の拡張機能のパネルのセッションは local'
Assert-Equal (Get-TestGroup '12') 'local' 'cmd のウィンドウのセッションは local'
Assert-Equal (Get-TestGroup '83' 'background') 'orca' 'background のセッションも、プロセスからたどる'
Assert-Equal (Get-TestGroup '999') 'unknown' 'プロセスが一覧になければ unknown（表示して通知する。D-160）'
Assert-Equal (Get-TestGroup 'abc') 'unknown' 'キーが PID でなければ unknown'
Assert-Equal (Get-SessionGroup -Entry ([pscustomobject]@{ Key = '83'; Kind = 'interactive' })) $null 'プロセスの一覧がなければ、たどるものは未判定（$null）'
Assert-Equal (Get-SessionGroup -Entry ([pscustomobject]@{ Key = 'orca:env-1:pane'; Kind = 'orca' })) 'orca' 'リモートのセッションは、プロセスを見ずに orca'
$codexGroup = [pscustomobject]@{ Key = 'codex:t'; Kind = 'codex'; HostPid = 84; HostStart = $t0.AddSeconds(5).ToUniversalTime().Ticks; HostKind = 'terminal' }
Assert-Equal (Get-SessionGroup -Entry $codexGroup -ById $groupById) 'orca' 'Orca の区画の Codex は、Codex のプロセスからたどって orca'
$codexGroup.HostStart = $t0.AddSeconds(9).ToUniversalTime().Ticks
Assert-Equal (Get-SessionGroup -Entry $codexGroup -ById $groupById) 'unknown' 'Codex のプロセスの起動時刻が記録と違えば（PID の使い回し）unknown'
$codexGroup.HostPid = 7
$codexGroup.HostStart = [long]0
Assert-Equal (Get-SessionGroup -Entry $codexGroup -ById $groupById) 'local' 'Orca の外のターミナルの Codex は local'
foreach ($hostKind in @('daemon', 'vscode')) {
    Assert-Equal (Get-SessionGroup -Entry ([pscustomobject]@{ Key = 'codex:d'; Kind = 'codex'; HostPid = 84; HostStart = [long]0; HostKind = $hostKind })) 'local' "HostKind が $hostKind の Codex は、プロセスを見ずに local"
}
Assert-Equal (Get-SessionGroup -Entry ([pscustomobject]@{ Key = 'codex:u'; Kind = 'codex'; HostPid = 84; HostStart = [long]0; HostKind = '' })) 'unknown' 'Codex のプロセスの種類が分からなければ unknown'
Assert-Equal (Get-SessionGroup -Entry ([pscustomobject]@{ Key = 'codex:z'; Kind = 'codex'; HostPid = 0; HostStart = [long]0; HostKind = 'terminal' })) 'unknown' 'Codex のプロセスが分からなければ unknown'
Assert-Equal (Test-OrcaAncestor -ById $groupById -Id 94 -CodeProcessName 'Code') $false '先に VS Code に着けば、Orca のセッションではない'
Assert-Equal (Test-OrcaAncestor -ById $groupById -Id 94 -CodeProcessName 'Code - Insiders') $true 'VS Code のプロセス名は、渡した名前で見分ける'
Assert-Equal (Test-OrcaAncestor -ById $groupById -Id 999) $null 'プロセスが一覧になければ $null'

$groupState = @{
    '83' = (New-StateEntry -Key '83' -Status 'busy' -StartedAt $null -Now $t0)
    '5' = (New-StateEntry -Key '5' -Status 'busy' -StartedAt $null -Now $t0)
    'orca:env-1:pane' = (New-StateEntry -Key 'orca:env-1:pane' -Status 'busy' -StartedAt $null -Now $t0)
}
$groupState['orca:env-1:pane'].Kind = 'orca'
Assert-Equal $groupState['83'].Group $null '新しいセッションのグループは未判定（$null）'
Assert-Equal (Update-SessionGroups -State $groupState -Processes $sessionProcs) $true '未判定のものがあれば見分けて $true'
Assert-Equal "$($groupState['83'].Group)|$($groupState['5'].Group)|$($groupState['orca:env-1:pane'].Group)" 'orca|local|orca' 'まだ見分けていないセッションのグループを決めて覚える'
Assert-Equal (Update-SessionGroups -State $groupState -Processes @()) $false '見分けたものは見分け直さない（グループはセッションのあいだ変わらない）'
Assert-Equal $groupState['83'].Group 'orca' '覚えたグループは変わらない'
$groupState['86'] = (New-StateEntry -Key 'orca:env-2:pane' -Status 'busy' -StartedAt $null -Now $t0)
Assert-Equal (Update-SessionGroups -State $groupState -Processes $null) $true 'リモートのセッションだけなら、プロセスの一覧を取らずに決める'
Assert-Equal (Update-SessionGroups -State @{}) $false 'セッションがなければ何もしない'

Assert-Equal "$(Get-SessionAgent ([pscustomobject]@{ Kind = 'codex' }))|$(Get-SessionAgent ([pscustomobject]@{ Kind = 'interactive' }))|$(Get-SessionAgent ([pscustomobject]@{ Kind = '' }))" 'codex|claude|claude' 'Orca のターミナルのエージェントの種類は、Codex なら codex、それ以外は claude'

Write-Host '== Orca のターミナルの一覧（ConvertFrom-OrcaTerminalList）とタブの選び方（Select-OrcaTerminal）'
function New-OrcaTerminal {
    param([string]$Handle, [string]$Path, [string]$Agent = 'claude', [switch]$Orphaned)
    $o = [ordered]@{ handle = $Handle; worktreePath = $Path; orphaned = [bool]$Orphaned }
    if ($Agent) { $o.agentIdentity = $Agent }
    return [pscustomobject]$o
}
function ConvertTo-OrcaListJson { param([object[]]$Terminals, [bool]$Ok = $true, [bool]$Truncated = $false) return (ConvertTo-Json -Depth 5 ([ordered]@{ id = 'x'; ok = $Ok; result = [ordered]@{ terminals = @($Terminals); totalCount = @($Terminals).Count; truncated = $Truncated } })) }
$oneJson = ConvertTo-OrcaListJson @((New-OrcaTerminal 'term_a' 'C:/work/repo'))
$parsed = ConvertFrom-OrcaTerminalList $oneJson
Assert-Equal "$($parsed.Count)|$($parsed[0].handle)" '1|term_a' 'ターミナルが 1 つでも、一覧（配列）として読む'
Assert-Equal (ConvertFrom-OrcaTerminalList (ConvertTo-OrcaListJson @())).Count 0 'ターミナルがなければ空'
Assert-Equal (ConvertFrom-OrcaTerminalList ("warning: something`n" + $oneJson)).Count 1 'JSON の前に行が混ざっても読む'
Assert-Throws { ConvertFrom-OrcaTerminalList (ConvertTo-OrcaListJson @((New-OrcaTerminal 'term_a' 'C:/work/repo')) -Ok $false) } 'ok でなければ例外'
Assert-Throws { ConvertFrom-OrcaTerminalList (ConvertTo-OrcaListJson @((New-OrcaTerminal 'term_a' 'C:/work/repo')) -Truncated $true) } '一覧が切れていれば（truncated）例外（2 つ目が切れて 1 つに見えるおそれがあるので、タブを選ばない）'
Assert-Equal (ConvertFrom-OrcaTerminalList (ConvertTo-OrcaListJson @((New-OrcaTerminal 'term_a' 'C:/work/repo')) -Truncated $false)).Count 1 '一覧が切れていなければ（truncated が false）読む'
Assert-Throws { ConvertFrom-OrcaTerminalList 'Orca is not running' } 'JSON でなければ例外'
Assert-Throws { ConvertFrom-OrcaTerminalList '' } '空なら例外'

$orcaTerms = @(
    (New-OrcaTerminal 'term_repo' 'C:/work/repo')
    (New-OrcaTerminal 'term_repo_codex' 'C:/work/repo' -Agent 'codex')
    (New-OrcaTerminal 'term_repo_shell' 'C:/work/repo' -Agent '')
    (New-OrcaTerminal 'term_nested' 'C:/work/repo/.worktrees/b')
    (New-OrcaTerminal 'term_repo2' 'C:/work/repo2')
    (New-OrcaTerminal 'term_two_1' 'C:/work/two')
    (New-OrcaTerminal 'term_two_2' 'C:/work/two')
    (New-OrcaTerminal 'term_orphan' 'C:/work/orphan' -Orphaned)
    (New-OrcaTerminal 'term_case' 'c:/Work/Case/')
)
Assert-Equal (Select-OrcaTerminal -Terminals $orcaTerms -Cwd 'C:\work\repo' -Agent 'claude') 'term_repo' '同じ worktree の Claude のターミナルが 1 つなら、そのタブ'
Assert-Equal (Select-OrcaTerminal -Terminals $orcaTerms -Cwd 'C:\work\repo\src\app' -Agent 'claude') 'term_repo' '作業フォルダが worktree の中のフォルダでも、その worktree のタブ'
Assert-Equal (Select-OrcaTerminal -Terminals $orcaTerms -Cwd 'C:\work\repo' -Agent 'codex') 'term_repo_codex' 'Codex のセッションは、Codex のターミナル'
Assert-Equal (Select-OrcaTerminal -Terminals $orcaTerms -Cwd 'C:\work\repo\.worktrees\b' -Agent 'claude') 'term_nested' 'worktree の中に worktree があれば、最も深い worktree のタブ'
Assert-Equal (Select-OrcaTerminal -Terminals $orcaTerms -Cwd 'C:\work\repo2' -Agent 'claude') 'term_repo2' '名前の前の部分が同じ別のフォルダ（repo と repo2）を取り違えない'
Assert-Equal (Select-OrcaTerminal -Terminals $orcaTerms -Cwd 'C:\work\two' -Agent 'claude') $null '同じ worktree に Claude のターミナルが 2 つあれば、見分けられないので選ばない'
Assert-Equal (Select-OrcaTerminal -Terminals $orcaTerms -Cwd 'C:\work\orphan' -Agent 'claude') $null '区画のなくなったターミナル（orphaned）は選ばない'
Assert-Equal (Select-OrcaTerminal -Terminals $orcaTerms -Cwd 'C:\WORK\case\x' -Agent 'Claude') 'term_case' '/ と \、大文字・小文字、末尾の / を区別しない'
Assert-Equal (Select-OrcaTerminal -Terminals $orcaTerms -Cwd 'C:\work\other' -Agent 'claude') $null '作業フォルダを含む worktree がなければ選ばない'
Assert-Equal (Select-OrcaTerminal -Terminals $orcaTerms -Cwd 'C:\work\two' -Agent 'codex') $null '同じ種類のエージェントのターミナルがなければ選ばない'
Assert-Equal (Select-OrcaTerminal -Terminals $orcaTerms -Cwd '' -Agent 'claude') $null '作業フォルダが分からなければ選ばない'
Assert-Equal (Select-OrcaTerminal -Terminals @() -Cwd 'C:\work\repo' -Agent 'claude') $null 'ターミナルがなければ選ばない'
Assert-Equal (Select-OrcaTerminal -Terminals @((New-OrcaTerminal 'term_3864128f-65cf-40b7-abc1-77775e9f21fd' 'C:/work/h')) -Cwd 'C:\work\h' -Agent 'claude') 'term_3864128f-65cf-40b7-abc1-77775e9f21fd' 'Orca の handle の形（英数字と _ と -）は選ぶ'
Assert-Equal (Select-OrcaTerminal -Terminals @((New-OrcaTerminal 'term_" --x' 'C:/work/h')) -Cwd 'C:\work\h' -Agent 'claude') $null 'handle が英数字と _ . : - だけの形でなければ、CLI に渡さない'
Assert-Equal (Select-OrcaTerminal -Terminals @((New-OrcaTerminal '-x' 'C:/work/h')) -Cwd 'C:\work\h' -Agent 'claude') $null 'handle が - で始まれば（CLI の引数に見える）、渡さない'
Assert-Equal (Select-OrcaTerminal -Terminals @((New-OrcaTerminal 'term_ok' 'C:/work/h'), (New-OrcaTerminal 'bad handle' 'C:/work/h')) -Cwd 'C:\work\h' -Agent 'claude') $null '形の違う handle のターミナルも数える（残ったもう 1 つを選ばない）'

Write-Host '== Orca の CLI（Get-OrcaCliPath、New-OrcaCliStartInfo）'
$orcaTmp = Join-Path ([IO.Path]::GetTempPath()) ('andon-orca-' + [guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Path (Join-Path $orcaTmp 'resources\bin') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $orcaTmp 'resources\bin\orca.exe'), '')
    Assert-PathEqual (Get-OrcaCliPath -OrcaPath (Join-Path $orcaTmp 'Orca.exe')) (Join-Path $orcaTmp 'resources\bin\orca.exe') 'CLI は、Orca.exe と同じフォルダの resources\bin\orca.exe'
    Assert-Equal (Get-OrcaCliPath -OrcaPath (Join-Path $orcaTmp 'none\Orca.exe')) $null 'CLI がなければ $null（ウィンドウを前面に出すだけ）'
    Assert-Equal (Get-OrcaCliPath -OrcaPath '') $null 'Orca.exe のパスが分からなければ $null'
}
finally { Remove-Item -LiteralPath $orcaTmp -Recurse -Force -ErrorAction SilentlyContinue }
$env:ORCA_ANDON_TEST = '1'
try {
    $psi = New-OrcaCliStartInfo -Cli 'C:\Apps\orca\resources\bin\orca.exe' -Arguments @('terminal', 'switch', '--terminal', 'term_a', '--json')
    Assert-Equal $psi.Arguments '"terminal" "switch" "--terminal" "term_a" "--json"' 'CLI の引数は、1 つずつ引用して渡す'
    Assert-Equal "$($psi.UseShellExecute)|$($psi.CreateNoWindow)|$($psi.RedirectStandardOutput)" 'False|True|False' 'CLI はウィンドウを出さずに起動する。切り替えでは出力を受け取らない'
    Assert-Equal $psi.EnvironmentVariables.ContainsKey('ORCA_ANDON_TEST') $false 'andon を Orca の区画から起動していても、区画の環境変数（ORCA_ で始まるもの）を CLI に渡さない'
    Assert-True $psi.EnvironmentVariables.ContainsKey('PATH') 'ほかの環境変数は渡す'
    $psi = New-OrcaCliStartInfo -Cli 'C:\Apps\orca\resources\bin\orca.exe' -Arguments @('terminal', 'list', '--json') -Capture
    Assert-Equal "$($psi.RedirectStandardOutput)|$($psi.StandardOutputEncoding.WebName)" 'True|utf-8' '一覧は、標準出力を UTF-8 で受け取る'
}
finally { Remove-Item Env:\ORCA_ANDON_TEST -ErrorAction SilentlyContinue }
$orcaApps = $null
try { $orcaApps = @(Get-OrcaWindowList) } catch { Write-Host "       $($_.Exception.Message)" }
Assert-True ($null -ne $orcaApps) 'Orca のウィンドウの一覧を取れる（Orca が動いていなければ空）'

Write-Host '== コンソールのウィンドウの一覧（Get-ConsoleWindowList。C# の型を、この PowerShell で定義できるか）'
$consoleWins = $null
try { $consoleWins = @(Get-ConsoleWindowList) } catch { Write-Host "       $($_.Exception.Message)" }
Assert-True ($null -ne $consoleWins) 'コンソールのウィンドウの一覧を取れる（AndonSessionWindow を定義できる）'
Assert-Equal @($consoleWins | Where-Object { @('ConsoleWindowClass', 'PseudoConsoleWindow') -notcontains $_.ClassName }).Count 0 '一覧には、コンソールのウィンドウだけが入る'
$showResult = $null
try { $showResult = [AndonSessionWindow]::Show(0) } catch { }
Assert-Equal $showResult $false 'ないウィンドウは前面に出さない（false を返す）'

# ---------------------------------------------------------------------------
Write-Host '== 拡張機能のパネルのセッション（Test-SdkCommandLine / Test-SessionVisible / Get-ProcessCommandLine）'
$panel = 'C:\ext\anthropic.claude-code-2.1.0-win32-x64\resources\native-binary\claude.exe --output-format stream-json --verbose --input-format stream-json --permission-prompt-tool=stdio'
Assert-True (Test-SdkCommandLine $panel) '拡張機能のパネルの起動引数は SDK'
Assert-True (Test-SdkCommandLine 'claude.exe --input-format=stream-json') '= で区切った形も SDK'
Assert-Equal (Test-SdkCommandLine '"C:\tools\claude.exe"') $false 'ターミナルの claude は SDK ではない'
Assert-Equal (Test-SdkCommandLine 'claude.exe --input-format text') $false '--input-format が stream-json でなければ SDK ではない'
Assert-Equal (Test-SdkCommandLine '') $false '起動引数が取れなければ SDK ではない（一覧に出す）'

$script:State = @{}
$null = Update-SessionState -Sessions @((New-Session 7 'idle')) -Now $t0
Assert-Equal $script:State['7'].Sdk $null '新しいセッションは未判定'

Assert-Equal (Test-SessionVisible ([pscustomobject]@{ Status = 'idle'; Unread = $false; Sdk = $true })) $false 'SDK の待機中は出さない'
Assert-True (Test-SessionVisible ([pscustomobject]@{ Status = 'busy'; Unread = $false; Sdk = $true })) 'SDK でも実行中は出す'
Assert-True (Test-SessionVisible ([pscustomobject]@{ Status = 'waiting'; Unread = $true; Sdk = $true })) 'SDK でも待ちは出す'
Assert-True (Test-SessionVisible ([pscustomobject]@{ Status = 'idle'; Unread = $true; Sdk = $true })) 'SDK でも完了は出す'
Assert-True (Test-SessionVisible ([pscustomobject]@{ Status = 'shell'; Unread = $false; Sdk = $true })) 'SDK でもシェル実行中は出す（実行中と同じ。D-169）'
Assert-True (Test-SessionVisible ([pscustomobject]@{ Status = 'idle'; Unread = $false; Sdk = $false })) 'ターミナルの待機中は出す'
Assert-True (Test-SessionVisible ([pscustomobject]@{ Status = 'idle'; Unread = $false; Sdk = $null })) '未判定の待機中は出す'

Write-Host '== グループの扱い（Get-EntryMode / Test-SessionVisible / Get-QuietKeys / Clear-GroupUnread / Get-SessionModes。D-156〜D-161）'
function New-GroupEntry { param([string]$Key, [string]$Group, [string]$Status = 'waiting', [bool]$Unread = $true) return [pscustomobject]@{ Key = $Key; Status = $Status; Unread = $Unread; Sdk = $false; Group = $Group; AlertAt = $null; Name = "s$Key"; Cwd = ''; WaitingFor = ''; Agent = '' } }
$gOrca = New-GroupEntry '1' 'orca'
$gLocal = New-GroupEntry '2' 'local'
$gUnknown = New-GroupEntry '3' 'unknown'
$gNew = New-GroupEntry '4' $null
$gRemote = New-GroupEntry 'orca:env-1:pane' $null
Assert-Equal "$(Get-EntryMode $gOrca -LocalMode 0 -OrcaMode 1)|$(Get-EntryMode $gLocal -LocalMode 0 -OrcaMode 1)" '1|0' 'グループの設定は、そのグループのセッションにだけ効く'
Assert-Equal "$(Get-EntryMode $gUnknown -LocalMode 0 -OrcaMode 0)|$(Get-EntryMode $gNew -LocalMode 0 -OrcaMode 0)" '2|2' '見分けられなかったものと、まだ見分けていないものは、表示して通知する（D-160）'
Assert-Equal (Get-EntryMode $gRemote -LocalMode 2 -OrcaMode 0) 0 'リモートのセッションは、見分ける前でも Orca の設定に従う（D-157）'
Assert-Equal (Get-EntryMode $gOrca) 2 '設定を渡さなければ、表示して通知する（これまでと同じ）'
Assert-Equal (Test-SessionVisible $gOrca -LocalMode 2 -OrcaMode 0) $false '「表示しない」のグループのセッションは、一覧に出さない（D-158）'
Assert-True (Test-SessionVisible $gOrca -LocalMode 0 -OrcaMode 1) '「表示するだけ」のグループのセッションは、一覧に出す'
Assert-True (Test-SessionVisible $gUnknown -LocalMode 0 -OrcaMode 0) '見分けられなかったセッションは、どちらを「表示しない」にしても出す（D-160）'
Assert-Equal (Test-SessionVisible $gRemote -LocalMode 2 -OrcaMode 0) $false 'Orca を「表示しない」にしたら、リモートのセッションも出さない（D-157）'
$quietKeys = Get-QuietKeys -Entries @($gOrca, $gLocal, $gUnknown, $gNew, $gRemote) -LocalMode 2 -OrcaMode 1
Assert-Equal ((@($quietKeys.Keys) | Sort-Object) -join ',') '1,orca:env-1:pane' '「表示するだけ」のグループのセッションを、通知から外す'
$quietKeys = Get-QuietKeys -Entries @($gOrca, $gLocal, $gUnknown) -LocalMode 1 -OrcaMode 2
Assert-Equal ((@($quietKeys.Keys) | Sort-Object) -join ',') '2' 'ターミナルのセッションも、「表示するだけ」なら通知から外す'
Assert-Equal (Get-QuietKeys -Entries @($gOrca, $gLocal, $gUnknown) -LocalMode 2 -OrcaMode 2).Count 0 'どちらも「表示して通知する」なら、外すものはない'
Assert-True ((Get-QuietKeys -Entries @()) -is [hashtable]) '外すものがなくても、hashtable を返す'
$quietNow = [datetime]'2026-01-01T13:00:00'
foreach ($e in $gOrca, $gLocal) { $e.AlertAt = $quietNow }
$notice = Get-AlertNotice -Entries @($gOrca, $gLocal) -Now $quietNow -Quiet (Get-QuietKeys -Entries @($gOrca, $gLocal) -LocalMode 2 -OrcaMode 1)
Assert-Equal "$($notice.Key)|$($notice.Title)" '2|待ち · s2' '通知には、「表示して通知する」のグループのセッションだけを載せる'

$doneOrca = New-GroupEntry '11' 'orca' 'idle' $true
$waitOrca = New-GroupEntry '12' 'orca' 'waiting' $true
$doneLocal = New-GroupEntry '13' 'local' 'idle' $true
$doneRemote = New-GroupEntry 'orca:env-1:p2' $null 'idle' $true
Assert-Equal (Clear-GroupUnread -Entries @($doneOrca, $waitOrca, $doneLocal, $doneRemote) -Group 'orca') $true '既読にしたものがあれば $true'
Assert-Equal "$($doneOrca.Unread)|$($waitOrca.Unread)|$($doneLocal.Unread)|$($doneRemote.Unread)" 'False|True|True|False' '「表示しない」から戻したグループの完了だけを既読にする（待ちと、ほかのグループはそのまま。D-161 の 5）'
Assert-Equal (Get-StatusLabel $doneOrca) '待機' '既読にした完了は、待機として出る'
Assert-Equal (Clear-GroupUnread -Entries @($doneOrca, $waitOrca) -Group 'orca') $false '既読にするものがなければ $false'

$modes = Get-SessionModes ([pscustomobject]@{ LocalSessions = $null; OrcaSessions = $null; OrcaNotify = $null })
Assert-Equal "$($modes.Local)|$($modes.Orca)" '2|1' '覚えていなければ、ターミナルは表示して通知する、Orca は表示するだけ（D-140）'
$modes = Get-SessionModes ([pscustomobject]@{ LocalSessions = $null; OrcaSessions = $null; OrcaNotify = $true })
Assert-Equal $modes.Orca 2 '0.3.2 で「Orca のセッションも通知する」を選んでいたら、表示して通知するを引き継ぐ（D-161 の 2）'
$modes = Get-SessionModes ([pscustomobject]@{ LocalSessions = $null; OrcaSessions = $null; OrcaNotify = $false })
Assert-Equal $modes.Orca 1 '「Orca のセッションも通知する」を外していたら、表示するだけ'
$modes = Get-SessionModes ([pscustomobject]@{ LocalSessions = 0; OrcaSessions = 1; OrcaNotify = $true })
Assert-Equal "$($modes.Local)|$($modes.Orca)" '0|1' '新しい設定を覚えていれば、OrcaNotify より新しい設定を使う'

# Placed after a PowerShell comment (#), so that it appears only in the command line
$psi = New-Object Diagnostics.ProcessStartInfo 'powershell.exe', '-NoProfile -Command "Start-Sleep -Seconds 30 # --input-format stream-json"'
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$sdkProc = [Diagnostics.Process]::Start($psi)
try {
    $line = Get-ProcessCommandLine -Id $sdkProc.Id
    Assert-True ($line -match 'Start-Sleep') 'プロセスの起動引数を取れる'
    Assert-True (Test-SdkCommandLine $line) '起動引数から SDK のセッションと判定できる'
}
finally {
    try { $sdkProc.Kill() } catch { }
    $sdkProc.Dispose()
}
Assert-Equal (Get-ProcessCommandLine -Id 2147483646) $null '存在しないプロセスは $null'

# ---------------------------------------------------------------------------
Write-Host '== Test-DedicatedProcess'
$ps51 = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
Assert-True (Test-DedicatedProcess -Arguments @($ps51, '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', 'C:\work\andon\andon.ps1') -ScriptName 'andon.ps1') 'README の起動方法（-File で andon.ps1）は andon 専用'
Assert-True (Test-DedicatedProcess -Arguments @('pwsh', '.\andon.ps1', '-ScanMs', '500') -ScriptName 'andon.ps1') 'pwsh に相対パスで渡したものも andon 専用'
Assert-True (Test-DedicatedProcess -Arguments @($ps51, '-Command', "& 'C:\work\andon\andon.ps1'") -ScriptName 'andon.ps1') '-Command で呼んだものも andon 専用'
Assert-True (Test-DedicatedProcess -Arguments @($ps51, '-File', 'C:\work\andon\ANDON.PS1') -ScriptName 'andon.ps1') '大文字小文字を区別しない'
Assert-Equal (Test-DedicatedProcess -Arguments @($ps51) -ScriptName 'andon.ps1') $false '対話で使っているシェル（起動引数に andon.ps1 がない）は andon 専用ではない'
Assert-Equal (Test-DedicatedProcess -Arguments @('C:\Program Files\PowerShell\7\pwsh.dll', '-NoLogo') -ScriptName 'andon.ps1') $false 'pwsh の対話のシェルも andon 専用ではない'
Assert-Equal (Test-DedicatedProcess -Arguments @($ps51, '-File', 'C:\work\not-andon.ps1') -ScriptName 'andon.ps1') $false '名前の一部が同じだけの別のスクリプトは数えない'
Assert-Equal (Test-DedicatedProcess -Arguments @($ps51, '-File', 'C:\work\andon\andon.ps1') -ScriptName '') $false 'スクリプトの名前が分からなければ andon 専用と見なさない'

# ---------------------------------------------------------------------------
Write-Host '== Register-AppUserModelId'
# Does not use the real place (HKCU\Software\Classes\AppUserModelId). Writes to a key for the tests and deletes it
$regRoot = 'HKCU:\Software\andon-test-' + [guid]::NewGuid().ToString('N')
try {
    Assert-True (Register-AppUserModelId -Id 'example.andon' -DisplayName 'andon' -Root $regRoot) '表示名を登録できたら $true'
    Assert-Equal (Get-ItemProperty -LiteralPath (Join-Path $regRoot 'example.andon')).DisplayName 'andon' '表示名を書く'
    Assert-True (Register-AppUserModelId -Id 'example.andon' -DisplayName 'andon 2' -Root $regRoot) '登録済みでも書き直せる'
    Assert-Equal (Get-ItemProperty -LiteralPath (Join-Path $regRoot 'example.andon')).DisplayName 'andon 2' '書き直した表示名'
    $noticeIcon = Join-Path $root 'andon.png'
    Assert-True (Register-AppUserModelId -Id 'example.andon' -DisplayName 'andon' -IconPath $noticeIcon -Root $regRoot) 'アイコンも登録する'
    Assert-Equal (Get-Item -LiteralPath (Join-Path $regRoot 'example.andon')).GetValue('IconUri') $noticeIcon 'アイコンの場所を書く'
    Assert-True (Register-AppUserModelId -Id 'example.andon' -DisplayName 'andon' -IconPath (Join-Path $root 'no-such-file.png') -Root $regRoot) 'アイコンの画像がなくても、表示名は登録できる（ID を andon に戻さない）'
    Assert-Equal ((Get-Item -LiteralPath (Join-Path $regRoot 'example.andon')).GetValueNames() -join ',') 'DisplayName' '画像がなければ、前に登録したアイコンの場所を消す'
}
finally {
    if (Test-Path -LiteralPath $regRoot) { Remove-Item -LiteralPath $regRoot -Recurse -Force }
}
Assert-Equal (Test-Path -LiteralPath $regRoot) $false 'テスト用のキーを消した'
Assert-Equal (Register-AppUserModelId -Id 'example.andon' -DisplayName 'andon' -Root 'NoSuchDrive:\x') $false '書けなければ $false（ID を andon に戻す）'

# ---------------------------------------------------------------------------
Write-Host '== 版'
Assert-True ($script:AndonVersion -match '^\d+\.\d+\.\d+$') '版は MAJOR.MINOR.PATCH'
Assert-Equal (Get-AndonVersion -Path (Join-Path $root 'andon.ps1')) $script:AndonVersion 'install.ps1 は andon.ps1 から版を読める'
Assert-Equal (Get-AndonVersion -Path (Join-Path $root 'no-such-file.ps1')) $null '読めなければ $null'

# ---------------------------------------------------------------------------
Write-Host '== 形を確かめる式は、末尾の改行を通さない'
# In .NET regular expressions, $ also matches before a newline at the end. Expressions that check a form (starting with ^) end with \z
foreach ($name in 'andon.ps1', 'andon-codex-hook.ps1', 'andon-device-bridge.ps1', 'install.ps1') {
    $text = Get-Content -LiteralPath (Join-Path $root $name) -Raw -Encoding UTF8
    $loose = @([regex]::Matches($text, "'\^[^'\r\n]*(?<!\\)\$'") | ForEach-Object { $_.Value })
    Assert-Equal ($loose -join ' ') '' "$name の、形を確かめる式は \z で終える"
}
Assert-Equal (Test-NewerVersion -Version "0.2.0`n" -Current '0.1.0') $false '版の末尾の改行は通さない'
Assert-Equal (Test-OrcaId "tab-1`n") $false 'Orca の ID の末尾の改行は通さない'

Write-Host '== 更新の確認: 版を比べる（Test-NewerVersion）'
Assert-True (Test-NewerVersion -Version '0.1.1' -Current '0.1.0') 'PATCH が上がれば新しい'
Assert-True (Test-NewerVersion -Version '0.2.0' -Current '0.1.9') 'MINOR が上がれば新しい'
Assert-True (Test-NewerVersion -Version '1.0.0' -Current '0.9.9') 'MAJOR が上がれば新しい'
Assert-True (Test-NewerVersion -Version '0.1.10' -Current '0.1.9') '文字ではなく数として比べる'
Assert-Equal (Test-NewerVersion -Version '0.1.0' -Current '0.1.0') $false '同じ版は新しくない'
Assert-Equal (Test-NewerVersion -Version '0.0.9' -Current '0.1.0') $false '古い版は新しくない'
Assert-Equal (Test-NewerVersion -Version 'v0.2.0' -Current '0.1.0') $false 'v の付いた形は扱わない（tag の v を外してから比べる）'
Assert-Equal (Test-NewerVersion -Version '0.2' -Current '0.1.0') $false 'MAJOR.MINOR.PATCH でなければ新しくない'
Assert-Equal (Test-NewerVersion -Version '99999999999.0.0' -Current '0.1.0') $false '版として読めない大きな数は新しくない'

Write-Host '== 更新の確認: Release を読む（Get-UpdateInfo）'
function New-Release {
    <# Returns a response in the form of releases/latest of GitHub (only the fields that are used) through ConvertFrom-Json. The values are passed as JSON #>
    param([string]$Tag = 'v0.2.0', [string]$Draft = 'false', [string]$Prerelease = 'false', [string]$Immutable = 'true',
        [string]$AssetName, [string]$Url, [string]$Digest = ('"sha256:' + ('AB' * 32) + '"'))
    $version = $Tag.TrimStart('v')
    if (-not $AssetName) { $AssetName = "andon-$version.zip" }
    if (-not $Url) { $Url = "https://github.com/tbshiki/andon/releases/download/$Tag/$AssetName" }
    return ConvertFrom-Json -InputObject @"
{
  "html_url": "https://github.com/tbshiki/andon/releases/tag/$Tag",
  "tag_name": "$Tag",
  "name": "andon $version",
  "draft": $Draft,
  "immutable": $Immutable,
  "prerelease": $Prerelease,
  "assets": [
    { "name": "notes.txt", "digest": "sha256:$('0' * 64)", "browser_download_url": "https://github.com/tbshiki/andon/releases/download/$Tag/notes.txt" },
    { "name": "$AssetName", "state": "uploaded", "size": 133847, "digest": $Digest, "browser_download_url": "$Url" }
  ]
}
"@
}
$info = Get-UpdateInfo -Release (New-Release) -CurrentVersion '0.1.0'
Assert-Equal $info.Version '0.2.0' '新しい版を見つける'
Assert-Equal $info.ZipUrl 'https://github.com/tbshiki/andon/releases/download/v0.2.0/andon-0.2.0.zip' 'zip を落とす場所'
Assert-Equal $info.Sha256 ('ab' * 32) 'digest の sha256（小文字にそろえる）'
Assert-Equal (Get-UpdateInfo -Release (New-Release) -CurrentVersion '0.2.0') $null '入っている版と同じなら $null'
Assert-Equal (Get-UpdateInfo -Release (New-Release) -CurrentVersion '0.3.0') $null '入っている版より古ければ $null'
Assert-Equal (Get-UpdateInfo -Release (New-Release -Immutable 'false') -CurrentVersion '0.1.0') $null 'immutable でない Release は使わない'
Assert-Equal (Get-UpdateInfo -Release (New-Release -Immutable 'null') -CurrentVersion '0.1.0') $null 'immutable か分からない Release は使わない'
Assert-Equal (Get-UpdateInfo -Release (New-Release -Draft 'true') -CurrentVersion '0.1.0') $null '下書きは使わない'
Assert-Equal (Get-UpdateInfo -Release (New-Release -Prerelease 'true') -CurrentVersion '0.1.0') $null 'pre-release は使わない'
Assert-Equal (Get-UpdateInfo -Release (New-Release -Tag 'andon-0.2.0') -CurrentVersion '0.1.0') $null 'tag が v<版> の形でなければ使わない'
Assert-Equal (Get-UpdateInfo -Release (New-Release -Tag 'v0.2') -CurrentVersion '0.1.0') $null 'tag の版が MAJOR.MINOR.PATCH でなければ使わない'
Assert-Equal (Get-UpdateInfo -Release (New-Release -AssetName 'andon.zip') -CurrentVersion '0.1.0') $null 'andon-<版>.zip がなければ使わない'
Assert-Equal (Get-UpdateInfo -Release (New-Release -Url 'https://github.com/someone/andon/releases/download/v0.2.0/andon-0.2.0.zip') -CurrentVersion '0.1.0') $null 'ほかのリポジトリから落とす zip は使わない'
Assert-Equal (Get-UpdateInfo -Release (New-Release -Url 'http://github.com/tbshiki/andon/releases/download/v0.2.0/andon-0.2.0.zip') -CurrentVersion '0.1.0') $null 'https でなければ使わない'
Assert-Equal (Get-UpdateInfo -Release (New-Release -Digest 'null') -CurrentVersion '0.1.0') $null 'digest がなければ使わない'
Assert-Equal (Get-UpdateInfo -Release (New-Release -Digest ('"sha1:' + ('a' * 40) + '"')) -CurrentVersion '0.1.0') $null 'sha256 でない digest は使わない'
Assert-Equal (Get-UpdateInfo -Release $null -CurrentVersion '0.1.0') $null '応答がなければ $null'

Write-Host '== 更新の確認: 更新するかを尋ねる画面の文（Get-UpdatePrompt）'
$prompt = Get-UpdatePrompt -Version '0.2.0' -CurrentVersion '0.1.1'
Assert-True ($prompt.StartsWith('andon v0.2.0 があります（今のバージョンは v0.1.1）。')) '新しい版と今の版を出す'
Assert-True ($prompt.EndsWith('アップデートは、いま起動している andon を終了して新しいバージョンをインストールして起動しなおします。')) 'アップデートすると何が起きるかを書く'
Assert-Equal ($prompt -match '更新|版|入れ') $false '状態の「更新」と分けるため、「アップデート」「バージョン」と書く。「入れる」ではなく「インストール」と書く'

Write-Host '== 利用者が読む文の表記: andon を「終わらせる」ではなく「終了する」と書く'
$endPattern = 'andon\s*(を|は|が|に)終わ'
# README.md, SECURITY.md and docs are in English, so they are not checked
Assert-Equal ([regex]::IsMatch((Get-Content -LiteralPath (Join-Path $root 'README.txt') -Raw -Encoding UTF8), $endPattern)) $false 'README.txt は、andon が終わることを「終了」と書く'
foreach ($scriptName in 'andon-text.ps1', 'andon.ps1', 'install.ps1') {
    # Comments are for developers, so they are not checked. Only the strings that appear in the window and the console are
    $scriptAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root $scriptName), [ref]$null, [ref]$null)
    $strings = @($scriptAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] -or
                $n -is [System.Management.Automation.Language.ExpandableStringExpressionAst] }, $true) | ForEach-Object { [string]$_.Value })
    Assert-True ($strings.Count -gt 0) "$scriptName の文字列を読めた"
    Assert-Equal (@($strings | Where-Object { [regex]::IsMatch($_, $endPattern) }) -join ' / ') '' "$scriptName の文字列は、andon が終わることを「終了」と書く"
}

Write-Host '== 文書のリンク: 指しているファイルと見出しがある'
function Get-DocHeadings {
    <# Makes the names that GitHub uses in links from the headings of a document #>
    param([string]$Text)
    foreach ($m in [regex]::Matches(($Text -replace '(?s)```.*?```', ''), '(?m)^#+ (.+?)\r?$')) {
        ($m.Groups[1].Value.ToLowerInvariant() -replace '[^\w\- ]', '') -replace ' ', '-'
    }
}
function Get-DocLinkErrors {
    <# The links in the document $Path to places in the repository whose file or heading does not exist #>
    param([string]$Path)
    $text = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    foreach ($m in [regex]::Matches(($text -replace '(?s)```.*?```', ''), '\]\(([^)\s]+)\)|src="([^"]+)"')) {
        $link = $m.Groups[1].Value + $m.Groups[2].Value
        if ($link -match '^https?:') { continue }
        $file, $heading = $link -split '#', 2
        $target = $Path
        if ($file) { $target = Join-Path (Split-Path -Parent $Path) $file }
        if (-not (Test-Path -LiteralPath $target)) { $link; continue }
        if ($heading -and @(Get-DocHeadings (Get-Content -LiteralPath $target -Raw -Encoding UTF8)) -cnotcontains $heading) { $link }
    }
}
$docFiles = @(@('README.md', 'SECURITY.md', 'assets\README.md', 'devices\README.md', 'devices\protocol.md') | ForEach-Object { Join-Path $root $_ }) +
    @(Get-ChildItem -LiteralPath (Join-Path $root 'docs') -Filter '*.md' | ForEach-Object { $_.FullName })
Assert-True ($docFiles.Count -ge 10) '文書を見つけた'
foreach ($path in $docFiles) {
    Assert-Equal (@(Get-DocLinkErrors $path) -join ', ') '' "$($path.Substring($root.Length + 1)) のリンクが切れていない"
}
$docTemp = Join-Path ([System.IO.Path]::GetTempPath()) "andon-doc-$([guid]::NewGuid().ToString('N')).md"
try {
    [System.IO.File]::WriteAllText($docTemp, "# A ``b`` c, d`n[1](#a-b-c-d) [2](#no) [3](none.md) [4](https://example.com/#x)`n", (New-Object System.Text.UTF8Encoding($false)))
    Assert-Equal (@(Get-DocLinkErrors $docTemp) -join ', ') '#no, none.md' '切れたリンクを見つけ、つながっているものと外のものは見逃す'
}
finally { Remove-Item -LiteralPath $docTemp -Force -ErrorAction SilentlyContinue }

Write-Host '== 更新の確認: 新しい版の install.ps1 を起動するコマンド（Get-UpdateCommand）'
$updateCmd = Get-UpdateCommand -InstallScript "C:\Users\o'neil\AppData\Local\Temp\andon-update-0.2.0-x\install.ps1" -SystemRoot 'C:\Windows'
Assert-Equal $updateCmd.FilePath 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' 'Windows PowerShell 5.1 で実行する'
Assert-True ($updateCmd.Arguments.StartsWith('-NoProfile -ExecutionPolicy Bypass -EncodedCommand ')) '実行ポリシーはそのプロセスだけ Bypass にし、スクリプトは -EncodedCommand で渡す'
Assert-Equal ($updateCmd.Arguments -match '-WindowStyle') $false 'コンソールを隠さない（install.ps1 の結果を読めるように）'
$decoded = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String(($updateCmd.Arguments -split ' ')[-1]))
Assert-True ($decoded.Contains("& 'C:\Users\o''neil\AppData\Local\Temp\andon-update-0.2.0-x\install.ps1';")) 'パスの単一引用符を重ね、引数を付けずに install.ps1 を実行する'
$curly = Get-UpdateCommand -InstallScript ('C:\x\a' + [char]0x2019 + 'b\install.ps1')
$decoded = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String(($curly.Arguments -split ' ')[-1]))
Assert-True ($decoded.Contains("& 'C:\x\a" + [char]0x2019 + [char]0x2019 + "b\install.ps1'")) '単一引用符として扱われる U+2019 も重ねる'

Write-Host '== 更新の確認: -NoUpdateCheck'
Assert-True ((Get-Command (Join-Path $root 'andon.ps1')).Parameters.ContainsKey('NoUpdateCheck')) 'andon.ps1 は -NoUpdateCheck を受け取る'
Assert-Equal (Get-ExtraArguments -Arguments ((Get-AndonLaunch -InstallDir 'C:\Apps\andon' -SystemRoot 'C:\Windows').Arguments + ' -NoUpdateCheck')) '-NoUpdateCheck' 'ショートカットに付けた -NoUpdateCheck は、更新しても引き継ぐ'

# ---------------------------------------------------------------------------
Write-Host '== install.ps1: 実行ポリシー'
Assert-True (Test-ExecutionPolicyAllowed -MachinePolicy 'Undefined' -UserPolicy 'Undefined') 'グループ ポリシーがなければ起動できる（-ExecutionPolicy Bypass が効く）'
Assert-True (Test-ExecutionPolicyAllowed -MachinePolicy 'RemoteSigned' -UserPolicy 'Undefined') 'RemoteSigned なら、印を外したファイルは動く'
Assert-Equal (Test-ExecutionPolicyAllowed -MachinePolicy 'AllSigned' -UserPolicy 'Undefined') $false 'AllSigned では署名のない andon は動かない'
Assert-Equal (Test-ExecutionPolicyAllowed -MachinePolicy 'Undefined' -UserPolicy 'Restricted') $false 'ユーザーのポリシーの Restricted でも動かない'
Assert-True (Test-ExecutionPolicyAllowed -MachinePolicy 'Bypass' -UserPolicy 'AllSigned') 'コンピューターのポリシーがユーザーのポリシーより優先する'
Assert-True (Test-ExecutionPolicyAllowed -MachinePolicy '' -UserPolicy '') '調べられなければ起動できるものとして進める'

# ---------------------------------------------------------------------------
Write-Host '== install.ps1: 起動のしかた'
$launch = Get-AndonLaunch -InstallDir 'C:\Apps\andon' -SystemRoot 'C:\Windows'
Assert-Equal $launch.FilePath 'C:\Windows\System32\conhost.exe' 'conhost.exe でウィンドウなしに起動する'
Assert-Equal $launch.Arguments '--headless "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -File "C:\Apps\andon\andon.ps1"' 'Windows PowerShell 5.1 の -File に andon.ps1 を渡す'
$launchArgs = @([regex]::Matches($launch.Arguments, '"[^"]*"|\S+') | ForEach-Object { $_.Value })
Assert-True (Test-DedicatedProcess -Arguments $launchArgs[1..($launchArgs.Count - 1)] -ScriptName 'andon.ps1') 'この起動のしかたは andon 専用と判定される（アプリ ID を付ける）'
Assert-True (Test-AndonCommandLine -CommandLine ($launchArgs[1..($launchArgs.Count - 1)] -join ' ')) 'この起動のしかたは、古い版を止めるときにも andon と判定される'
Assert-True ((Get-AndonLaunch -InstallDir 'C:\Apps\andon' -ExtraArguments '-ScanMs 500' -SystemRoot 'C:\Windows').Arguments.EndsWith('andon.ps1" -ScanMs 500')) 'andon.ps1 の後ろに引数を付けられる'

Assert-Equal (Get-ExtraArguments -Arguments $launch.Arguments) '' '引数を付けていなければ空'
Assert-Equal (Get-ExtraArguments -Arguments ($launch.Arguments + ' -ScanMs 500 -FallbackSec 60')) '-ScanMs 500 -FallbackSec 60' 'andon.ps1 の後ろの引数を引き継ぐ'
Assert-Equal (Get-ExtraArguments -Arguments '--headless powershell.exe -File C:\work\andon\andon.ps1 -ScanMs 500') '-ScanMs 500' '引用符のないパスでも引き継ぐ'
Assert-Equal (Get-ExtraArguments -Arguments $null) '' 'ショートカットがなければ空'
# When andon is updated, the shortcuts in the Start menu and the Startup folder each keep their own arguments
$withExtra = $launch.Arguments + ' -NoUpdateCheck -ScanMs 500'
Assert-Equal (Get-InheritedExtraArguments -Own $withExtra -Other $launch.Arguments) '-NoUpdateCheck -ScanMs 500' '自分のショートカットの引数を引き継ぐ（スタートアップの方にだけ付けた -NoUpdateCheck を消さない）'
Assert-Equal (Get-InheritedExtraArguments -Own $launch.Arguments -Other $withExtra) '' 'もう一方のショートカットの引数は足さない'
Assert-Equal (Get-InheritedExtraArguments -Own $null -Other $withExtra) '-NoUpdateCheck -ScanMs 500' '自分のショートカットがなければ（新しく作るとき）、もう一方の引数を使う'
Assert-Equal (Get-InheritedExtraArguments -Own $null -Other $null) '' 'どちらのショートカットもなければ空'
$installText = Get-Content -LiteralPath (Join-Path $root 'install.ps1') -Raw -Encoding UTF8
Assert-True ($installText -match '\$menuArguments = Get-ShortcutArguments -Path \$layout\.StartMenu\s+\$startupArguments = Get-ShortcutArguments -Path \$layout\.Startup') 'install.ps1 は、2 つのショートカットの引数を別々に読む'
Assert-True ($installText -match '\$launch = Get-AndonLaunch -InstallDir \$layout\.InstallDir -ExtraArguments \(Get-InheritedExtraArguments -Own \$menuArguments -Other \$startupArguments\)') 'スタートメニューのショートカットと、インストールしたあとの起動は、スタートメニューの引数を使う'
Assert-True ($installText -match '\$startupLaunch = Get-AndonLaunch -InstallDir \$layout\.InstallDir -ExtraArguments \(Get-InheritedExtraArguments -Own \$startupArguments -Other \$menuArguments\)') 'スタートアップのショートカットは、スタートアップの引数を使う'
Assert-True ($installText -match '''create'' \{ New-AndonShortcut -Path \$layout\.Startup -Launch \$startupLaunch \}') 'アップデートでスタートアップのショートカットを書き直すときは、スタートアップの引数を使う'

Assert-True (Test-AndonCommandLine -CommandLine 'powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\andon\andon.ps1') 'README の起動方法（相対パス）は andon'
Assert-True (Test-AndonCommandLine -CommandLine 'pwsh -File andon.ps1 -ScanMs 500') 'フォルダのない andon.ps1 も andon'
Assert-True (Test-AndonCommandLine -CommandLine '"C:\Program Files\PowerShell\7\pwsh.exe" -file "C:\My Apps\andon\ANDON.PS1"') '空白を含むパスと大文字小文字'
Assert-Equal (Test-AndonCommandLine -CommandLine 'powershell.exe -File C:\work\andon\tests\Test-Andon.ps1') $false 'テストのスクリプトは andon ではない'
Assert-Equal (Test-AndonCommandLine -CommandLine 'pwsh -Command "Get-Content .\andon.ps1"') $false 'andon.ps1 を読むだけのコマンドは andon ではない'
Assert-Equal (Test-AndonCommandLine -CommandLine 'powershell.exe -File C:\work\other.ps1 C:\work\andon\andon.ps1') $false 'andon.ps1 を引数に渡しただけのものは andon ではない'
Assert-Equal (Test-AndonCommandLine -CommandLine '') $false '起動引数が取れなければ andon ではない'

# ---------------------------------------------------------------------------
Write-Host '== install.ps1: スタートアップ'
Assert-Equal (Get-StartupAction -NoStartup $false -IsUpdate $false -Exists $false) 'none' '初めて入れるときは作らない（トレイのメニューの「ログオン時に起動」で作る）'
Assert-Equal (Get-StartupAction -NoStartup $false -IsUpdate $true -Exists $true) 'create' '更新のときに、あれば書き直す'
Assert-Equal (Get-StartupAction -NoStartup $false -IsUpdate $true -Exists $false) 'none' '更新のときに、なければ（消した人のために）作らない'
Assert-Equal (Get-StartupAction -NoStartup $true -IsUpdate $false -Exists $false) 'none' '-NoStartup なら作らない'
Assert-Equal (Get-StartupAction -NoStartup $true -IsUpdate $true -Exists $true) 'remove' '-NoStartup なら、あれば消す'

# ---------------------------------------------------------------------------
Write-Host '== install.ps1: 動いている andon を終わらせる'
# Uses names for the tests, so that the real andon (Local\andon) is not touched
$suffix = [guid]::NewGuid().ToString('N')
$mutexName = "Local\andon-test-$suffix"
$eventName = "Local\andon-test-exit-$suffix"
Assert-Equal (Test-AndonRunning -MutexName $mutexName) $false '動いていなければ $false'
Assert-Equal (Send-AndonExit -EventName $eventName) $false '合図を受ける andon がなければ $false'
Assert-True (Wait-AndonExit -MutexName $mutexName -TimeoutSec 1) '動いていなければ、待たずに $true'
# Instead of andon, another thread waits for the signal and holds the mutex. It releases the mutex when it gets the signal
$fake = [powershell]::Create()
[void]$fake.AddScript({
        param($MutexName, $EventName)
        $exit = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::AutoReset, $EventName)
        $mutex = New-Object System.Threading.Mutex($true, $MutexName)
        try { [void]$exit.WaitOne(10000) }
        finally { $mutex.ReleaseMutex(); $mutex.Dispose(); $exit.Dispose() }
    }).AddArgument($mutexName).AddArgument($eventName)
$fakeRun = $fake.BeginInvoke()
try {
    $deadline = (Get-Date).AddSeconds(5)
    while (-not (Test-AndonRunning -MutexName $mutexName) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 50 }
    Assert-True (Test-AndonRunning -MutexName $mutexName) '動いていれば $true'
    Assert-Equal (Wait-AndonExit -MutexName $mutexName -TimeoutSec 1) $false '合図を送らなければ、時間内に終わらない'
    Assert-True (Send-AndonExit -EventName $eventName) '合図を送れる'
    Assert-True (Wait-AndonExit -MutexName $mutexName -TimeoutSec 5) '合図を受けた andon が終わるのを待てる'
}
finally {
    [void]$fake.EndInvoke($fakeRun)
    $fake.Dispose()
}
Assert-Equal (Test-AndonRunning -MutexName $mutexName) $false '調べるために開いた mutex を残さない（残すと、次の andon が二重起動と判断する）'
$andonText = Get-Content -LiteralPath (Join-Path $root 'andon.ps1') -Raw -Encoding UTF8
Assert-True ($andonText.Contains("'Local\andon'")) 'andon.ps1 は、install.ps1 が見る mutex（Local\andon）を使う'
Assert-True ($andonText.Contains("'Local\andon-exit'")) 'andon.ps1 は、install.ps1 が送る合図（Local\andon-exit）を受ける'
Assert-True ($andonText -match '(?m)^\s+if \(\$script:DeviceExport\) \{ Export-AndonDeviceState -Entries \$entries -Now \$now \}\r?\n\s+elseif \(\$script:DeviceStateLeft\) \{ Remove-AndonDeviceState \}') 'デバイス表示: 書き出しがオフで、消せずに残ったファイルがあるあいだは、一覧を作るたびに消し直す'
# The bridge to external devices. Its names are written in 3 files, so check that they match
$bridgeText = Get-Content -LiteralPath (Join-Path $root 'andon-device-bridge.ps1') -Raw -Encoding UTF8
$installText = Get-Content -LiteralPath (Join-Path $root 'install.ps1') -Raw -Encoding UTF8
Assert-True ($andonText.Contains("'Local\andon-device-bridge-stop'") -and $bridgeText.Contains("'Local\andon-device-bridge-stop'")) 'andon.ps1 が送る、ブリッジを止める合図の名前は、ブリッジが受けるものと同じ'
Assert-True ($installText.Contains("'Local\andon-bridge'") -and $bridgeText.Contains("'Local\andon-bridge'")) 'install.ps1 が終わるのを待つブリッジの mutex の名前は、ブリッジが使うものと同じ'
Assert-True ((Get-AndonPayload) -contains 'andon-device-bridge.ps1') '配るファイルに、ブリッジを入れる'
Assert-True ((Get-AndonPayload) -contains 'andon.png' -and $andonText.Contains("-IconPath (Join-Path `$PSScriptRoot 'andon.png')")) '通知のアイコンを配り、同じフォルダのものを登録する'
$noticeImage = [System.Drawing.Image]::FromFile((Join-Path $root 'andon.png'))
try { Assert-Equal "$($noticeImage.RawFormat.Guid -eq [System.Drawing.Imaging.ImageFormat]::Png.Guid)|$($noticeImage.Width)x$($noticeImage.Height)|$($noticeImage.GetPixel(0, 0).A)" 'True|96x96|0' '通知のアイコンは、背景が透明な 96 px の PNG' }
finally { $noticeImage.Dispose() }
Assert-Equal (Test-AndonCommandLine -CommandLine 'powershell.exe -NoProfile -File "C:\x\andon-device-bridge.ps1" -ParentPid 1') $false 'ブリッジを、andon と取り違えて止めない'
Assert-True ($andonText.Contains("`$miDevice = New-TextMenuItem 'menu.device'") -and (Get-AndonText 'menu.device') -ceq '外部デバイスに表示する') 'トレイのメニューに「外部デバイスに表示する」を出す'
Assert-Equal ([regex]::Matches($andonText, '(?m)^\s+try \{ Sync-DeviceBridge \} catch \{ \}').Count) 2 'メニューで切り替えたときと timer で、ブリッジをオン・オフに合わせる'
$bridgeStopAt = $andonText.IndexOf('try { Stop-DeviceBridge -Bridge $script:DeviceBridge } catch { }')
Assert-True ($bridgeStopAt -ge 0 -and $bridgeStopAt -lt $andonText.IndexOf('$script:Mutex.ReleaseMutex()')) 'andon を終了するとき、mutex を放す前にブリッジを止める'
$deviceMutexAt = $andonText.IndexOf('if (-not $createdNew) { return }')
$deviceStartupAt = $andonText.IndexOf('Remove-AndonDeviceState   # At the start, delete what remains from the last time')
Assert-True ($deviceMutexAt -ge 0 -and $deviceStartupAt -gt $deviceMutexAt) 'デバイス表示: 起動したときに、前回の残りを消す。二重起動の確かめより後に置く（テストと 2 つ目の起動は、実際のファイルに触れない）'

Write-Host '== VS Code がなくても起動する・セッションを映しているウィンドウを開く'
Assert-Equal ([regex]::IsMatch($andonText, '(Show-AndonMessage|Confirm-AndonAction)[^\r\n]*code\.cmd')) $false 'VS Code（code.cmd）が見つからなくても起動する（メッセージを出して終わらない）'
Assert-True ($andonText.Contains("`$miOpen = New-TextMenuItem 'row.open'") -and (Get-AndonText 'row.open') -ceq '開く') '行の右クリックのメニューは「開く」（VS Code の外のセッションも開く）'
Assert-True ($andonText -match '(?s)function Open-Session \{.{0,900}?Find-SessionWindow -Entry \$Entry') 'セッションを開くときは、まずセッションを映しているウィンドウを探す'
Assert-True ($andonText -match '(?s)function Open-Session \{.{0,1500}?\[AndonSessionWindow\]::Show\(\[long\]\$window\.Handle\).{0,200}?if \(\$window\.OrcaPath\) \{\s+try \{ Start-OrcaTabSwitch') 'Orca のセッションは、先に Orca のウィンドウを前面に出してから、タブを切り替える（D-124）'
Assert-True ($andonText -match 'Find-SessionWindow -Entry \$e -CodeProcessName \$script:CodeProcessName -Processes \$procs -Windows \$wins -AppWindows \$apps') '点滅を始めるときも、Orca のウィンドウの一覧を渡す（Orca のセッションを見分ける）'
Assert-True ($andonText -match '(?m)^\s+catch \{ \$procs = \$null \}\r?\n(\s+#[^\r\n]*\r?\n)?\s+try \{ \$apps = @\(Get-OrcaWindowList\) \} catch \{ \$apps = @\(\) \}') '点滅を始めるとき、Orca のウィンドウを調べられなくても、ほかのターミナルのセッションの見分けに響かない'
Assert-True ($andonText -match '(?s)\$script:OrcaTimer\.Add_Tick\(\{\s+try \{ Update-OrcaTabSwitch') 'Orca の CLI は、timer で受け取る（andon の画面を止めない）'
Assert-True ($andonText -match '(?s)\$form\.Add_FormClosed\(\{.{0,200}?Stop-OrcaTabSwitch') '終了するとき、動いている Orca の CLI を止める'
Assert-True ($andonText -match '(?m)^try \{ Initialize-SessionWindowType \} catch \{ \}') '起動したときに、ウィンドウを探す型を定義しておく（初めてクリックしたときに待たせない）'
Assert-Equal ([regex]::Matches($andonText, '-ForegroundWindow \(\[AndonWindow\]::GetForegroundWindow\(\)\.ToInt64\(\)\)').Count) 2 '点滅を始めるときと止めるときに、前面のウィンドウも渡す（ターミナルのセッションを見分ける）'
Assert-True ($installText.Contains("(Get-AndonText 'install.noVSCode')") -and (Get-AndonText 'install.noVSCode') -ceq '注意: VS Code の code.cmd が見つかりません。andon は動きますが、クリックしても VS Code では開けません（cmd や PowerShell のウィンドウは前面に出せます）。') 'install.ps1 は、VS Code がなくても andon が動くことを伝える'

# ---------------------------------------------------------------------------
Write-Host '== install.ps1: レジストリ'
# Does not use the real keys. Creates and deletes keys for the tests
$regBase = 'HKCU:\Software\andon-test-' + [guid]::NewGuid().ToString('N')
try {
    $classes = Join-Path $regBase 'AppUserModelId'
    $notifications = Join-Path $regBase 'Notifications'
    $uninstallRoot = Join-Path $regBase 'Uninstall'
    $approved = Join-Path $regBase 'StartupApproved'
    $settingsRoot = Join-Path $regBase 'tbshiki'
    foreach ($k in @((Join-Path $classes 'tbshiki.andon'), (Join-Path $notifications 'tbshiki.andon'), (Join-Path $notifications 'andon'), (Join-Path $notifications 'example.other'), (Join-Path $uninstallRoot 'example.other'), $approved, (Join-Path $settingsRoot 'andon'))) {
        New-Item -Path $k -Force | Out-Null
    }
    New-ItemProperty -LiteralPath (Join-Path $settingsRoot 'andon') -Name 'Width' -PropertyType DWord -Value 640 | Out-Null

    Write-Host '== install.ps1: 「インストールされているアプリ」への登録'
    $layoutKey = (Get-AndonLayout).UninstallKey
    Assert-Equal $layoutKey 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\tbshiki.andon' '登録するのは、このユーザーの Uninstall\tbshiki.andon'
    $defaultRoot = ((Get-Command Remove-AndonRegistry).ScriptBlock.Ast.Body.ParamBlock.Parameters |
            Where-Object { $_.Name.VariablePath.UserPath -eq 'UninstallRoot' }).DefaultValue.Value
    Assert-Equal (Join-Path $defaultRoot 'tbshiki.andon') $layoutKey '消すときも、登録したのと同じキーを見る'
    $ps = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
    $entry = Get-AndonUninstallEntry -InstallDir "C:\Users\o'neil 100% & (1)\AppData\Local\Programs\andon" -Version '0.2.0' -PowerShell $ps -SizeBytes 2049 -Date ([datetime]'2026-11-05')
    Assert-Equal $entry['UninstallString'] ('"' + $ps + '" -NoProfile -ExecutionPolicy Bypass -File "C:\Users\o''neil 100% & (1)\AppData\Local\Programs\andon\install.ps1" -Uninstall -PauseOnError') 'アンインストールのコマンドは、Windows PowerShell 5.1 を絶対パスで起動し、パスを引用符で囲む'
    Assert-Equal ($entry['UninstallString'] -match '(?i)cmd(\.exe)?\b|install\.cmd') $false 'アンインストールのコマンドは cmd.exe を通さない'
    Assert-Equal $entry['DisplayName'] 'andon' '名前'
    Assert-Equal $entry['DisplayVersion'] '0.2.0' 'バージョン'
    Assert-Equal $entry['InstallDate'] '20261105' '入れた日は yyyyMMdd'
    Assert-Equal $entry['EstimatedSize'] 3 '大きさは KB（切り上げ）'
    Assert-Equal $entry['DisplayIcon'] "C:\Users\o'neil 100% & (1)\AppData\Local\Programs\andon\andon.ico" 'アイコンはインストール先の andon.ico'
    Assert-Equal $entry.Contains('DisplayVersion') $true 'バージョンが分かれば書く'
    Assert-Equal (Get-AndonUninstallEntry -InstallDir 'C:\Apps\andon' -Version '' -PowerShell $ps).Contains('DisplayVersion') $false 'バージョンが分からなければ書かない'

    $testKey = Join-Path $uninstallRoot 'tbshiki.andon'
    Set-AndonUninstallEntry -Key $testKey -Values $entry
    $item = Get-Item -LiteralPath $testKey
    Assert-Equal $item.GetValue('UninstallString') $entry['UninstallString'] '登録したアンインストールのコマンドを読める'
    Assert-Equal $item.GetValueKind('NoModify').ToString() 'DWord' 'NoModify は DWORD'
    Assert-Equal $item.GetValueKind('EstimatedSize').ToString() 'DWord' 'EstimatedSize は DWORD'
    Assert-Equal $item.GetValueKind('DisplayVersion').ToString() 'String' 'DisplayVersion は文字列'
    $entry['DisplayVersion'] = '0.2.1'
    Set-AndonUninstallEntry -Key $testKey -Values $entry
    Assert-Equal (Get-Item -LiteralPath $testKey).GetValue('DisplayVersion') '0.2.1' 'もう一度入れると書き直す（バージョンをそろえる）'

    # As in Windows, the first byte is 02 for enabled and 03 for disabled
    New-ItemProperty -LiteralPath $approved -Name 'andon.lnk' -PropertyType Binary -Value ([byte[]](3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)) | Out-Null
    New-ItemProperty -LiteralPath $approved -Name 'other.lnk' -PropertyType Binary -Value ([byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)) | Out-Null
    Assert-True (Test-StartupDisabled -StartupApprovedKey $approved) '先頭が 03 なら、タスク マネージャーで無効にしてある'
    Set-ItemProperty -LiteralPath $approved -Name 'andon.lnk' -Value ([byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    Assert-Equal (Test-StartupDisabled -StartupApprovedKey $approved) $false '先頭が 02 なら有効'
    Set-ItemProperty -LiteralPath $approved -Name 'andon.lnk' -Value ([byte[]](3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    Assert-Equal (Test-StartupDisabled -StartupApprovedKey (Join-Path $regBase 'NoSuchKey')) $false '記録がなければ有効（無効にしていない）'
    # Always pass all the places, so that the real records (StartupApproved\StartupFolder, Uninstall\tbshiki.andon, the settings) are not deleted
    Assert-Equal @(Remove-AndonRegistry -ClassesRoot $classes -NotificationsRoot $notifications -UninstallRoot $uninstallRoot -StartupApprovedKey $approved -SettingsRoot $settingsRoot).Count 7 'アプリ ID の表示名、2 つの ID の通知の設定、「インストールされているアプリ」への登録、設定とその親（空なら）、スタートアップの有効・無効の記録を消す'
    Assert-Equal (Test-Path -LiteralPath $testKey) $false '「インストールされているアプリ」への登録を消した'
    Assert-Equal (Test-Path -LiteralPath $settingsRoot) $false '設定を消し、空になった親（tbshiki）も消した'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $uninstallRoot 'example.other')) $true 'ほかのアプリの登録は消さない'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $notifications 'example.other')) $true 'ほかのアプリの通知の設定は消さない'
    Assert-Equal ((Get-Item -LiteralPath $approved).GetValueNames() -join ',') 'other.lnk' 'ほかのショートカットの有効・無効の記録は消さない'
    Assert-Equal @(Remove-AndonRegistry -ClassesRoot $classes -NotificationsRoot $notifications -UninstallRoot $uninstallRoot -StartupApprovedKey $approved -SettingsRoot $settingsRoot).Count 0 'なければ何もしない'
    Assert-Equal @(Remove-AndonRegistry -ClassesRoot $classes -NotificationsRoot $notifications -UninstallRoot $uninstallRoot -StartupApprovedKey (Join-Path $regBase 'NoSuchKey') -SettingsRoot (Join-Path $regBase 'NoSuchRoot')).Count 0 '記録の場所がなくても失敗しない'
    New-Item -Path (Join-Path $settingsRoot 'andon') -Force | Out-Null
    New-Item -Path (Join-Path $settingsRoot 'other') -Force | Out-Null
    $removedCount = -1   # Counts as a FAIL instead of stopping with an exception
    try { $removedCount = @(Remove-AndonRegistry -ClassesRoot $classes -NotificationsRoot $notifications -UninstallRoot $uninstallRoot -StartupApprovedKey $approved -SettingsRoot $settingsRoot).Count } catch { }
    Assert-Equal $removedCount 1 '親（tbshiki）にほかのものがあれば、andon の設定だけを消す'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $settingsRoot 'other')) $true '親（tbshiki）のほかのものは消さない'
}
finally {
    if (Test-Path -LiteralPath $regBase) { Remove-Item -LiteralPath $regBase -Recurse -Force }
}

# ---------------------------------------------------------------------------
Write-Host '== andon.ps1: 設定（Read-AndonSettings / Write-AndonSettings）'
Assert-Equal (Get-AndonSettingsKey) 'HKCU:\Software\tbshiki\andon' '設定は HKCU\Software\tbshiki\andon に置く'
$settingsDefault = ((Get-Command Remove-AndonRegistry).ScriptBlock.Ast.Body.ParamBlock.Parameters |
        Where-Object { $_.Name.VariablePath.UserPath -eq 'SettingsRoot' }).DefaultValue.Value
Assert-Equal (Join-Path $settingsDefault 'andon') (Get-AndonSettingsKey) 'アンインストールでは、andon が書くのと同じキーを消す'
foreach ($fn in 'Read-AndonSettings', 'Write-AndonSettings') {
    $keyParam = (Get-Command $fn).ScriptBlock.Ast.Body.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'Key' }
    Assert-True ($keyParam -and $null -eq $keyParam.DefaultValue) "$fn はキーの既定を持たない（テストが本物の設定に触れない）"
}
# Checks with a key for the tests, not the real one
$settingsBase = 'HKCU:\Software\andon-test-' + [guid]::NewGuid().ToString('N')
$settingsKey = Join-Path $settingsBase 'andon'
try {
    $s = Read-AndonSettings -Key $settingsKey
    Assert-Equal @(@($s.Left, $s.Top, $s.Width, $s.Height, $s.TopMost, $s.Vertical) | Where-Object { $null -ne $_ }).Count 0 'キーがなければ、どれも覚えていない（既定を使う）'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ Left = -1500; Top = -200; Width = 700; Height = 300; TopMost = 0 })
    $s = Read-AndonSettings -Key $settingsKey
    Assert-Equal "$($s.Left),$($s.Top),$($s.Width),$($s.Height)" '-1500,-200,700,300' '書いた位置と大きさを読める（主画面の左や上の、マイナスの位置も）'
    Assert-Equal $s.TopMost $false '「常に手前」を外したことを覚える'
    Assert-Equal (Get-Item -LiteralPath $settingsKey).GetValueKind('Left').ToString() 'DWord' '値は DWORD で書く'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ TopMost = 1 })
    $s = Read-AndonSettings -Key $settingsKey
    Assert-True ($s.TopMost -eq $true -and $s.Width -eq 700) '一部だけ書いても、ほかの値は残る'

    Remove-ItemProperty -LiteralPath $settingsKey -Name 'Width'
    New-ItemProperty -LiteralPath $settingsKey -Name 'Width' -PropertyType String -Value '700' | Out-Null
    $s = Read-AndonSettings -Key $settingsKey
    Assert-Equal "$($s.Width),$($s.Height)" ',' 'DWORD でない大きさは使わない（大きさの組ごと既定にする）'
    Assert-Equal "$($s.Left),$($s.Top)" '-1500,-200' '大きさが読めなくても、位置は使う'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ Width = 700 })
    Assert-Equal (Get-Item -LiteralPath $settingsKey).GetValueKind('Width').ToString() 'DWord' '型の違う値も、書き直すと DWORD になる'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ Width = 50 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).Width $null '小さすぎる大きさは使わない'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ Width = 700; Left = 200000 })
    $s = Read-AndonSettings -Key $settingsKey
    Assert-True ($null -eq $s.Left -and $null -eq $s.Top -and $s.Width -eq 700) 'ありえない位置は使わない（位置の組ごと既定にする）'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ TopMost = 2 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).TopMost $null '「常に手前」が 0 か 1 でなければ使わない'

    # The vertical layout (D-74). Uses only a DWORD of 0 or 1. Anything else means the default, vertical (D-269)
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ Vertical = 1 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).Vertical $true 'Vertical が 1 なら縦表示'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ Vertical = 0 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).Vertical $false 'Vertical が 0 なら横並び'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ Vertical = 2 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).Vertical $null 'Vertical が 0 か 1 でなければ使わない（既定の縦表示）'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ Vertical = -1 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).Vertical $null 'Vertical がマイナスでも使わない'
    New-ItemProperty -LiteralPath $settingsKey -Name 'Vertical' -PropertyType String -Value '1' -Force | Out-Null
    Assert-Equal (Read-AndonSettings -Key $settingsKey).Vertical $null 'DWORD でない Vertical は使わない'

    # Whether to notify of Orca sessions too (D-136, D-140). Uses only a DWORD of 0 or 1. Anything else means the default (do not notify)
    Assert-Equal (Read-AndonSettings -Key $settingsKey).OrcaNotify $null 'OrcaNotify を覚えていなければ $null（通知しない）'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ OrcaNotify = 1 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).OrcaNotify $true 'OrcaNotify が 1 なら通知する'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ OrcaNotify = 0 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).OrcaNotify $false 'OrcaNotify が 0 なら通知しない'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ OrcaNotify = 2 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).OrcaNotify $null 'OrcaNotify が 0 か 1 でなければ使わない'
    New-ItemProperty -LiteralPath $settingsKey -Name 'OrcaNotify' -PropertyType String -Value '1' -Force | Out-Null
    Assert-Equal (Read-AndonSettings -Key $settingsKey).OrcaNotify $null 'DWORD でない OrcaNotify は使わない'

    # Whether to show the state on external devices. Uses only a DWORD of 0 or 1. Anything else means the default (do not write it)
    Assert-Equal (Read-AndonSettings -Key $settingsKey).DeviceExport $null 'DeviceExport を覚えていなければ $null（書き出さない）'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ DeviceExport = 1 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).DeviceExport $true 'DeviceExport が 1 なら書き出す'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ DeviceExport = 0 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).DeviceExport $false 'DeviceExport が 0 なら書き出さない'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ DeviceExport = 2 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).DeviceExport $null 'DeviceExport が 0 か 1 でなければ使わない'
    New-ItemProperty -LiteralPath $settingsKey -Name 'DeviceExport' -PropertyType String -Value '1' -Force | Out-Null
    Assert-Equal (Read-AndonSettings -Key $settingsKey).DeviceExport $null 'DWORD でない DeviceExport は使わない'

    # How to treat the groups (item 2 of D-161): 0 (hide), 1 (show without notifying), 2 (show and notify)
    $s = Read-AndonSettings -Key $settingsKey
    Assert-Equal "$($null -eq $s.LocalSessions)|$($null -eq $s.OrcaSessions)" 'True|True' 'グループの扱いを覚えていなければ $null（既定を使う）'
    foreach ($mode in 0, 1, 2) {
        Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ LocalSessions = $mode; OrcaSessions = 2 - $mode })
        $s = Read-AndonSettings -Key $settingsKey
        Assert-Equal "$($s.LocalSessions)|$($s.OrcaSessions)" "$mode|$(2 - $mode)" "LocalSessions が $mode、OrcaSessions が $(2 - $mode) なら、そのまま使う"
    }
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ LocalSessions = 3; OrcaSessions = -1 })
    $s = Read-AndonSettings -Key $settingsKey
    Assert-Equal "$($null -eq $s.LocalSessions)|$($null -eq $s.OrcaSessions)" 'True|True' 'グループの扱いが 0〜2 でなければ使わない'
    New-ItemProperty -LiteralPath $settingsKey -Name 'OrcaSessions' -PropertyType String -Value '1' -Force | Out-Null
    Assert-Equal (Read-AndonSettings -Key $settingsKey).OrcaSessions $null 'DWORD でない OrcaSessions は使わない'

    # "Treat dev servers as idle" (D-172). Uses only a DWORD of 0 or 1. Anything else means the default (on)
    Assert-Equal (Read-AndonSettings -Key $settingsKey).ServerIdle $null 'ServerIdle を覚えていなければ $null（既定のオン）'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ ServerIdle = 0 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).ServerIdle $false 'ServerIdle が 0 ならオフ'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ ServerIdle = 1 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).ServerIdle $true 'ServerIdle が 1 ならオン'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ ServerIdle = 2 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).ServerIdle $null 'ServerIdle が 0 か 1 でなければ使わない'
    New-ItemProperty -LiteralPath $settingsKey -Name 'ServerIdle' -PropertyType String -Value '0' -Force | Out-Null
    Assert-Equal (Read-AndonSettings -Key $settingsKey).ServerIdle $null 'DWORD でない ServerIdle は使わない'

    # "Show usage limits" (D-260). Only a DWORD of 1 means on
    Assert-Equal (Read-AndonSettings -Key $settingsKey).Limits $false 'Limits を覚えていなければオフ'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ Limits = 1 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).Limits $true 'Limits が 1 ならオン'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ Limits = 2 })
    Assert-Equal (Read-AndonSettings -Key $settingsKey).Limits $false 'Limits が 1 でなければオフ'
    New-ItemProperty -LiteralPath $settingsKey -Name 'Limits' -PropertyType String -Value '1' -Force | Out-Null
    Assert-Equal (Read-AndonSettings -Key $settingsKey).Limits $false 'DWORD でない Limits は使わない'

    # The selected Orca servers (D-141, D-149). A string with IDs separated by ;. IDs of another form are not used
    Assert-Equal @((Read-AndonSettings -Key $settingsKey).OrcaRemote).Count 0 'OrcaRemote を覚えていなければ、どれも選んでいない'
    Write-AndonSettingText -Key $settingsKey -Name 'OrcaRemote' -Value 'env-1;bad id;env-2'
    Assert-Equal (@((Read-AndonSettings -Key $settingsKey).OrcaRemote) -join ',') 'env-1,env-2' 'OrcaRemote は、形の合う ID だけを読む'
    Write-AndonSettingText -Key $settingsKey -Name 'OrcaRemote' -Value ''
    Assert-Equal @((Read-AndonSettings -Key $settingsKey).OrcaRemote).Count 0 'OrcaRemote が空なら、どれも選んでいない'
    Write-AndonSettings -Key $settingsKey -Values ([ordered]@{ OrcaRemote = 1 })
    Assert-Equal @((Read-AndonSettings -Key $settingsKey).OrcaRemote).Count 0 '文字でない OrcaRemote は使わない'
}
finally {
    if (Test-Path -LiteralPath $settingsBase) { Remove-Item -LiteralPath $settingsBase -Recurse -Force }
}

Write-Host '== andon.ps1: ウィンドウの位置（Get-WindowPlacement）'
# The primary screen, and a screen to its left (working areas, less high because of the taskbar)
$primaryArea = [pscustomobject]@{ Left = 0; Top = 0; Width = 1920; Height = 1040 }
$leftArea = [pscustomobject]@{ Left = -1280; Top = 0; Width = 1280; Height = 984 }
$areas = @($primaryArea, $leftArea)
function Format-Placement { param($P) return '{0},{1},{2},{3}' -f $P.Left, $P.Top, $P.Width, $P.Height }
function New-Saved { param($Left, $Top, $Width, $Height) return [pscustomobject]@{ Left = $Left; Top = $Top; Width = $Width; Height = $Height; TopMost = $null } }
Assert-Equal (Format-Placement (Get-WindowPlacement -Saved (New-Saved) -Screens $areas -DefaultWidth 656 -DefaultHeight 269)) '1256,763,656,269' '覚えていなければ、主画面の右下（端から 8）。これまでと同じ'
Assert-Equal (Format-Placement (Get-WindowPlacement -Saved $null -Screens $areas -DefaultWidth 656 -DefaultHeight 269)) '1256,763,656,269' '設定を読めなくても、主画面の右下'
Assert-Equal (Format-Placement (Get-WindowPlacement -Saved (New-Saved -Width 800 -Height 400) -Screens $areas -DefaultWidth 656 -DefaultHeight 269)) '1112,632,800,400' '大きさだけ覚えていれば、その大きさで主画面の右下'
Assert-Equal (Format-Placement (Get-WindowPlacement -Saved (New-Saved -1000 100 600 300) -Screens $areas -DefaultWidth 656 -DefaultHeight 269)) '-1000,100,600,300' '左の画面の中なら、そのまま戻す'
Assert-Equal (Format-Placement (Get-WindowPlacement -Saved (New-Saved 1700 500 600 300) -Screens $areas -DefaultWidth 656 -DefaultHeight 269)) '1320,500,600,300' '右にはみ出していれば、画面の中に動かす'
Assert-Equal (Format-Placement (Get-WindowPlacement -Saved (New-Saved 100 -50 600 300) -Screens $areas -DefaultWidth 656 -DefaultHeight 269)) '100,0,600,300' '上にはみ出していれば、画面の中に動かす'
Assert-Equal (Format-Placement (Get-WindowPlacement -Saved (New-Saved 3000 200 600 300) -Screens $areas -DefaultWidth 656 -DefaultHeight 269)) '1320,200,600,300' 'どの画面とも重ならなければ（モニターを外したなど）、一番近い画面に収める'
Assert-Equal (Format-Placement (Get-WindowPlacement -Saved (New-Saved -400 100 600 300) -Screens $areas -DefaultWidth 656 -DefaultHeight 269)) '-600,100,600,300' '2 つの画面にまたがっていれば、重なりの大きい画面に寄せる'
Assert-Equal (Format-Placement (Get-WindowPlacement -Saved (New-Saved -1280 0 2000 1200) -Screens $areas -DefaultWidth 656 -DefaultHeight 269)) '-1280,0,1280,984' '画面より大きければ、画面に合わせて縮める'
Assert-Equal (Format-Placement (Get-WindowPlacement -Saved (New-Saved -Width 3000 -Height 2000) -Screens $areas -DefaultWidth 656 -DefaultHeight 269)) '0,0,1920,1040' '位置を覚えていなくても、主画面より大きければ縮める'

# ---------------------------------------------------------------------------
Write-Host '== andon.ps1: テーマ（Get-SystemAppsTheme / Resolve-AndonTheme / Get-ThemePalette）'
Assert-Equal ($script:ThemeChoices -join ',') 'System,Light,Dark' '設定の Theme は 0: Windows に合わせる、1: ライト、2: ダーク'
Assert-True ($andonText.Contains("'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'")) 'Windows のアプリ モードは Themes\Personalize から読む'
$themeBase = 'HKCU:\Software\andon-test-' + [guid]::NewGuid().ToString('N')
try {
    Assert-Equal (Get-SystemAppsTheme -Key $themeBase) 'Light' 'キーがなければ Light'
    New-Item -Path $themeBase -Force | Out-Null
    Assert-Equal (Get-SystemAppsTheme -Key $themeBase) 'Light' 'AppsUseLightTheme がなければ Light'
    New-ItemProperty -LiteralPath $themeBase -Name 'AppsUseLightTheme' -PropertyType DWord -Value 0 -Force | Out-Null
    Assert-Equal (Get-SystemAppsTheme -Key $themeBase) 'Dark' 'AppsUseLightTheme が 0 なら Dark'
    New-ItemProperty -LiteralPath $themeBase -Name 'AppsUseLightTheme' -PropertyType DWord -Value 1 -Force | Out-Null
    Assert-Equal (Get-SystemAppsTheme -Key $themeBase) 'Light' 'AppsUseLightTheme が 1 なら Light'
    Remove-ItemProperty -LiteralPath $themeBase -Name 'AppsUseLightTheme'
    New-ItemProperty -LiteralPath $themeBase -Name 'AppsUseLightTheme' -PropertyType String -Value '0' | Out-Null
    Assert-Equal (Get-SystemAppsTheme -Key $themeBase) 'Light' 'DWORD でなければ Light（読めないものとして扱う）'

    # Remembering the theme (in the same place as the key of the settings)
    $themeKey = Join-Path $themeBase 'andon'
    Assert-Equal (Read-AndonSettings -Key $themeKey).Theme $null 'テーマを覚えていなければ $null（Windows に合わせる）'
    foreach ($i in 0..2) {
        Write-AndonSettings -Key $themeKey -Values ([ordered]@{ Theme = $i })
        Assert-Equal (Read-AndonSettings -Key $themeKey).Theme $script:ThemeChoices[$i] "Theme が $i なら $($script:ThemeChoices[$i])"
    }
    Write-AndonSettings -Key $themeKey -Values ([ordered]@{ Theme = 3 })
    Assert-Equal (Read-AndonSettings -Key $themeKey).Theme $null 'Theme がありえない値なら $null（Windows に合わせる）'
    # With -1, a PowerShell array would return its last element (Dark)
    Write-AndonSettings -Key $themeKey -Values ([ordered]@{ Theme = -1 })
    Assert-Equal (Read-AndonSettings -Key $themeKey).Theme $null 'Theme がマイナスなら $null（配列の後ろから読まない）'
}
finally {
    if (Test-Path -LiteralPath $themeBase) { Remove-Item -LiteralPath $themeBase -Recurse -Force }
}

Assert-Equal (Resolve-AndonTheme -Choice 'Light' -SystemTheme 'Dark') 'Light' 'ライトを選べば、Windows がダークでもライト'
Assert-Equal (Resolve-AndonTheme -Choice 'Dark' -SystemTheme 'Light') 'Dark' 'ダークを選べば、Windows がライトでもダーク'
Assert-Equal (Resolve-AndonTheme -Choice 'System' -SystemTheme 'Dark') 'Dark' 'Windows に合わせるなら、Windows のダークに従う'
Assert-Equal (Resolve-AndonTheme -Choice 'System' -SystemTheme 'Light') 'Light' 'Windows に合わせるなら、Windows のライトに従う'
Assert-Equal (Resolve-AndonTheme -Choice $null -SystemTheme 'Dark') 'Dark' '選んでいなければ（既定）、Windows に合わせる'

$light = Get-ThemePalette -Theme 'Light'
$dark = Get-ThemePalette -Theme 'Dark'
Assert-Equal ((Get-ThemePalette -Theme 'Other').Name) 'Light' '知らない名前ならライト'
Assert-Equal (@($light.PSObject.Properties.Name) -join ',') (@($dark.PSObject.Properties.Name) -join ',') 'ライトとダークは、同じ名前の色を持つ'
function Format-Rgb { param($Rgb) if ($null -eq $Rgb) { return 'default' } return ($Rgb -join ',') }
# Light has the same look as before (the colors of the rows, the gray text of idle, DimGray for the status text. The rest are the defaults of Windows)
Assert-Equal ('{0}|{1}|{2}' -f (Format-Rgb $light.Rows[0].Back), (Format-Rgb $light.Rows[0].Fore), $light.Rows[0].Bold) '255,210,210|default|True' 'ライトの待ちの行は、これまでと同じ（薄い赤、太字）'
Assert-Equal ('{0}|{1}|{2}' -f (Format-Rgb $light.Rows[1].Back), (Format-Rgb $light.Rows[1].Fore), $light.Rows[1].Bold) '255,240,180|default|True' 'ライトの完了の行は、これまでと同じ（薄い黄、太字）'
Assert-Equal ('{0}|{1}|{2}' -f (Format-Rgb $light.Rows[2].Back), (Format-Rgb $light.Rows[2].Fore), $light.Rows[2].Bold) '228,248,230|default|False' 'ライトの実行中の行は、これまでと同じ（薄い緑、太字にしない。D-54）'
Assert-Equal ('{0}|{1}|{2}' -f (Format-Rgb $light.Rows[3].Back), (Format-Rgb $light.Rows[3].Fore), $light.Rows[3].Bold) 'default|128,128,128|False' 'ライトの待機の行は、これまでと同じ（灰色の字）'
Assert-Equal (Format-Rgb $light.SubText) '105,105,105' 'ライトの状態の表示は、これまでと同じ DimGray'
Assert-Equal (@('Back', 'Text', 'List', 'ListText', 'Header', 'Button', 'Menu') | Where-Object { $null -ne $light.$_ }).Count 0 'ライトのウィンドウとメニューは、Windows の既定のまま'
# Dark shows the state with the background of the row (D-72). Waiting and finished are bold, and running is not (as in light)
Assert-Equal (@(0..3 | ForEach-Object { $dark.Rows[$_].Bold }) -join ',') (@(0..3 | ForEach-Object { $light.Rows[$_].Bold }) -join ',') 'ダークでも、太字にする行はライトと同じ'
Assert-Equal (@(0..2 | ForEach-Object { Format-Rgb $dark.Rows[$_].Back } | Sort-Object -Unique).Count) 3 'ダークの待ち・完了・実行中の行は、それぞれ違う背景'
foreach ($rank in 0..3) {
    $ratio = Get-ContrastRatio -Fore $dark.Rows[$rank].Fore -Back $dark.Rows[$rank].Back
    Assert-True ($ratio -ge 4.5) ("ダークの行（{0}）の字は読める（コントラスト比 {1:0.0} が 4.5 以上）" -f $rank, $ratio)
}
foreach ($pair in @(@('Text', 'Back'), @('ListText', 'List'), @('HeaderText', 'Header'), @('Text', 'Button'), @('MenuText', 'Menu'), @('MenuText', 'MenuSelected'), @('SubText', 'Back'))) {
    $ratio = Get-ContrastRatio -Fore $dark.($pair[0]) -Back $dark.($pair[1])
    Assert-True ($ratio -ge 4.5) ("ダークの {0} は {1} の上で読める（コントラスト比 {2:0.0} が 4.5 以上）" -f $pair[0], $pair[1], $ratio)
}
Assert-True ((Get-ContrastRatio -Fore $dark.MenuDisabled -Back $dark.Menu) -ge 3) 'ダークの選べないメニュー（版の表示）も、3 以上で読める'
foreach ($p in @($light, $dark)) {
    $colors = @(foreach ($prop in $p.PSObject.Properties) { if ($prop.Value -is [array]) { , $prop.Value } })
    $colors += @(foreach ($rank in 0..3) { foreach ($c in @($p.Rows[$rank].Back, $p.Rows[$rank].Fore, $p.Rows[$rank].Hover)) { if ($c) { , $c } } })
    Assert-Equal @($colors | Where-Object { $_.Count -ne 3 -or @($_ | Where-Object { $_ -lt 0 -or $_ -gt 255 }).Count -gt 0 }).Count 0 "$($p.Name) の色は、どれも 0〜255 の R, G, B"
}
Assert-Equal ('{0:0.00}' -f (Get-ContrastRatio -Fore @(0, 0, 0) -Back @(255, 255, 255))) '21.00' 'コントラスト比の計算: 黒と白は 21'

# The colors of the vertical layout (D-77, D-78): the line between rows, and the background under the mouse
foreach ($p in @($light, $dark)) {
    Assert-Equal @(0..3 | Where-Object { $null -eq $p.Rows[$_].Hover }).Count 0 "$($p.Name) は、どの行にも、マウスを乗せたときの背景を持つ"
}
Assert-True ((Format-Rgb $light.RowLine) -ne '255,255,255') 'ライトの行の区切りの線は、一覧の地（白）と違う色'
Assert-True ((Format-Rgb $dark.RowLine) -ne (Format-Rgb $dark.List)) 'ダークの行の区切りの線は、一覧の地と違う色'
foreach ($rank in 0..3) {
    $back = $light.Rows[$rank].Back
    if (-not $back) { $back = @(255, 255, 255) }   # The background of idle in light is the default of Windows (white)
    $diff = @(0..2 | ForEach-Object { $back[$_] - $light.Rows[$rank].Hover[$_] })
    Assert-True (@($diff | Where-Object { $_ -lt 0 -or $_ -gt 32 }).Count -eq 0 -and @($diff | Where-Object { $_ -gt 0 }).Count -gt 0) "ライトの行（$rank）は、マウスを乗せると少し暗くなる（状態の色は残る）"
    $diff = @(0..2 | ForEach-Object { $dark.Rows[$rank].Hover[$_] - $dark.Rows[$rank].Back[$_] })
    Assert-True (@($diff | Where-Object { $_ -lt 0 -or $_ -gt 32 }).Count -eq 0 -and @($diff | Where-Object { $_ -gt 0 }).Count -gt 0) "ダークの行（$rank）は、マウスを乗せると少し明るくなる（状態の色は残る）"
    $ratio = Get-ContrastRatio -Fore $dark.Rows[$rank].Fore -Back $dark.Rows[$rank].Hover
    Assert-True ($ratio -ge 4.5) ("ダークの行（{0}）は、マウスを乗せても字が読める（コントラスト比 {1:0.0} が 4.5 以上）" -f $rank, $ratio)
}
foreach ($rank in 0..2) {
    # The text in light is the default of Windows (black)
    $ratio = Get-ContrastRatio -Fore @(0, 0, 0) -Back $light.Rows[$rank].Hover
    Assert-True ($ratio -ge 4.5) ("ライトの行（{0}）は、マウスを乗せても字が読める（コントラスト比 {1:0.0} が 4.5 以上）" -f $rank, $ratio)
}
# Idle in light has gray text whose contrast ratio has always been below 4.5. Keep at least 3 under the mouse
$ratio = Get-ContrastRatio -Fore $light.Rows[3].Fore -Back $light.Rows[3].Hover
Assert-True ($ratio -ge 3) ("ライトの待機の行は、マウスを乗せても 3 以上で読める（コントラスト比 {0:0.0}）" -f $ratio)

# The row of "Shell running" (D-170): a paler green than running. The text, bold, and the rule for the color under the mouse are the same as for running
foreach ($p in @($light, $dark)) {
    $run = $p.Rows[2]; $sh = $p.Rows['shell']
    Assert-True ($null -ne $sh -and $sh.Back -and $sh.Hover) "$($p.Name) は、シェル実行中の行の色を持つ"
    $lighter = @(0..2 | Where-Object { $sh.Back[$_] -le $run.Back[$_] -or $sh.Back[$_] -gt 255 }).Count -eq 0
    Assert-True $lighter "$($p.Name) のシェル実行中の行は、実行中の行より白っぽい（R、G、B のどれも明るい）"
    Assert-True ($sh.Back[1] -gt $sh.Back[0] -and $sh.Back[1] -gt $sh.Back[2]) "$($p.Name) のシェル実行中の行も、緑がかっている"
    Assert-Equal ('{0}|{1}' -f (Format-Rgb $sh.Fore), $sh.Bold) ('{0}|{1}' -f (Format-Rgb $run.Fore), $run.Bold) "$($p.Name) のシェル実行中の字と太字は、実行中と同じ"
    Assert-Equal @(@($sh.Back, $sh.Hover) | Where-Object { $_.Count -ne 3 -or @($_ | Where-Object { $_ -lt 0 -or $_ -gt 255 }).Count -gt 0 }).Count 0 "$($p.Name) のシェル実行中の色は、0〜255 の R, G, B"
}
$diff = @(0..2 | ForEach-Object { $light.Rows['shell'].Back[$_] - $light.Rows['shell'].Hover[$_] })
Assert-True (@($diff | Where-Object { $_ -lt 0 -or $_ -gt 32 }).Count -eq 0 -and @($diff | Where-Object { $_ -gt 0 }).Count -gt 0) 'ライトのシェル実行中の行は、マウスを乗せると少し暗くなる'
$diff = @(0..2 | ForEach-Object { $dark.Rows['shell'].Hover[$_] - $dark.Rows['shell'].Back[$_] })
Assert-True (@($diff | Where-Object { $_ -lt 0 -or $_ -gt 32 }).Count -eq 0 -and @($diff | Where-Object { $_ -gt 0 }).Count -gt 0) 'ダークのシェル実行中の行は、マウスを乗せると少し明るくなる'
foreach ($c in @($dark.Rows['shell'].Back, $dark.Rows['shell'].Hover)) {
    $ratio = Get-ContrastRatio -Fore $dark.Rows['shell'].Fore -Back $c
    Assert-True ($ratio -ge 4.5) ("ダークのシェル実行中の行の字は、マウスを乗せても読める（コントラスト比 {0:0.0} が 4.5 以上）" -f $ratio)
}
foreach ($c in @($light.Rows['shell'].Back, $light.Rows['shell'].Hover)) {
    $ratio = Get-ContrastRatio -Fore @(0, 0, 0) -Back $c
    Assert-True ($ratio -ge 4.5) ("ライトのシェル実行中の行の字は、マウスを乗せても読める（コントラスト比 {0:0.0} が 4.5 以上）" -f $ratio)
}
foreach ($p in @($light, $dark)) {
    Assert-True ([object]::ReferenceEquals((Get-RowStyle -Palette $p -Entry ([pscustomobject]@{ Status = 'shell'; Unread = $false })), $p.Rows['shell'])) "$($p.Name): 確認した shell は、シェル実行中の色"
    Assert-True ([object]::ReferenceEquals((Get-RowStyle -Palette $p -Entry ([pscustomobject]@{ Status = 'shell'; Unread = $true })), $p.Rows[1])) "$($p.Name): 未確認の shell は、完了の色"
    Assert-True ([object]::ReferenceEquals((Get-RowStyle -Palette $p -Entry ([pscustomobject]@{ Status = 'busy'; Unread = $false })), $p.Rows[2])) "$($p.Name): 実行中は、実行中の色"
    Assert-True ([object]::ReferenceEquals((Get-RowStyle -Palette $p -Entry ([pscustomobject]@{ Status = 'waiting'; Unread = $true })), $p.Rows[0])) "$($p.Name): 待ちは、待ちの色"
    Assert-True ([object]::ReferenceEquals((Get-RowStyle -Palette $p -Entry ([pscustomobject]@{ Status = 'idle'; Unread = $false })), $p.Rows[3])) "$($p.Name): 待機は、待機の色"
}
# Whether the GUI part gets the color of a row through Get-RowStyle (and does not look up Rows only by the sort order)
$rankLookups = @($andonAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.IndexExpressionAst] -and $n.Target.Extent.Text -match '\.Rows$' -and $n.Index.Extent.Text -match 'Get-Rank' }, $true))
$styleCalls = @($andonAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Get-RowStyle' }, $true))
Assert-Equal ('{0}|{1}' -f $rankLookups.Count, $styleCalls.Count) '1|2' '行の色は Get-RowStyle の中でだけ並び順から引き、一覧と縦表示のマウスの 2 か所が Get-RowStyle を使う'

# ---------------------------------------------------------------------------
Write-Host '== andon.ps1: 無視と確認済み（Set-EntryIgnored / Set-EntrySeen / Get-SeenKeys）'
$tm = Get-Date '2026-01-01T00:00:00'
function New-MuteEntry {
    param([string]$Key = '1', [string]$Status = 'waiting', [string]$WaitingFor = 'permission prompt')
    $e = New-StateEntry -Key $Key -Status 'busy' -StartedAt $null -Now $tm
    [void](Set-EntryStatus -Entry $e -Status $Status -Now $tm.AddSeconds(1))
    $e.WaitingFor = $WaitingFor
    return $e
}
$busyRow = New-StateEntry -Key '9' -Status 'busy' -StartedAt $null -Now $tm
$idleRow = New-StateEntry -Key '8' -Status 'idle' -StartedAt $null -Now $tm

$ig = New-MuteEntry
Assert-Equal "$(Get-Rank $ig)|$(Get-StatusLabel $ig)|$(Test-EntryPending $ig)|$(Test-EntryIgnored $ig)|$(Test-EntrySeen $ig)" '0|許可待ち|True|False|False' '何もしていない待ちは、赤で、件数に数える'
Set-EntryIgnored -Entry $ig -On $true
Assert-Equal "$(Get-Rank $ig)|$(Get-StatusLabel $ig)|$(Test-EntryPending $ig)" '4|無視（許可待ち）|False' '無視した行は、一番下に「無視（許可待ち）」と出し、件数に数えない（D-252）'
Assert-Equal (Get-Rank $ig) ((Get-Rank $idleRow) + 1) '無視した行は、待機より下に並ぶ'
Assert-Equal "$(Get-AlertLevel @($ig))|$(Get-AlertLevel @($ig, $busyRow))|$(Get-AlertLevel @($ig, $busyRow, $idleRow))" 'none|busy|none' '無視した行は、アイコンの色に数えない（全部が実行中のときの緑も止めない）'
Assert-Equal $ig.Unread $true '無視にしても、既読かは変えない'
Set-EntryIgnored -Entry $ig -On $false
Assert-Equal "$(Get-Rank $ig)|$(Get-StatusLabel $ig)|$(Get-AlertLevel @($ig))" '0|許可待ち|waiting' '無視を戻すと、赤に戻る'
Set-EntryIgnored -Entry $ig -On $true
$ig.WaitingFor = 'input needed'
Assert-Equal "$(Get-Rank $ig)|$(Get-StatusLabel $ig)" '4|無視（質問待ち）' '待っている理由が変わっても、無視は続く（D-256）'
[void](Set-EntryStatus -Entry $ig -Status 'busy' -Now $tm.AddSeconds(2))
Assert-Equal "$(Get-Rank $ig)|$(Get-StatusLabel $ig)|$(Get-AlertLevel @($ig))|$(Test-EntryPending $ig)" '4|無視（実行中）|none|False' '答えて実行中になっても、無視は続く（緑にも数えない）'
$again = Set-EntryStatus -Entry $ig -Status 'waiting' -Now $tm.AddSeconds(3)
Assert-Equal "$again|$(Get-Rank $ig)|$(Get-StatusLabel $ig)|$(Test-EntryPending $ig)|$(Get-AlertLevel @($ig))" 'True|4|無視（質問待ち）|False|none' '次の待ちも、無視のまま（色と件数に出さない）'
Assert-Equal (Get-AlertNotice -Entries @($ig) -Now $tm.AddSeconds(3)) $null '無視したセッションの待ちは、通知に載せない'
$kept = Get-PendingFlashKeys -FlashKeys @{ '1' = (New-FlashMark 'p') } -State @{ '1' = $ig } -ForegroundTitle $null
Assert-Equal $kept.Count 0 '無視したセッションの待ちは、点滅のきっかけにしない'
[void](Set-EntryStatus -Entry $ig -Status 'busy' -Now $tm.AddSeconds(4))
$doneAlert = Set-EntryStatus -Entry $ig -Status 'idle' -Now $tm.AddSeconds(5)
Assert-Equal "$doneAlert|$(Get-StatusLabel $ig)|$($ig.Unread)|$(Get-AlertLevel @($ig))" 'True|無視（完了）|True|none' '無視したセッションの完了も、色に出さない（既読にはしない）'
Assert-Equal (Get-AlertNotice -Entries @($ig) -Now $tm.AddSeconds(5)) $null '無視したセッションの完了は、通知に載せない'
Set-EntryIgnored -Entry $ig -On $false
Assert-Equal "$(Get-Rank $ig)|$(Get-StatusLabel $ig)|$(Test-EntryPending $ig)" '1|完了|True' '無視を戻すと、無視していたあいだの完了が出る'
foreach ($other in @($busyRow, $idleRow, (New-MuteEntry -Key '7' -Status 'idle' -WaitingFor ''))) {
    $before = "$(Get-Rank $other)|$(Get-StatusLabel $other)"
    $label = Get-StatusLabel $other
    Set-EntryIgnored -Entry $other -On $true
    Assert-Equal "$(Get-Rank $other)|$(Get-StatusLabel $other)|$(Get-AlertLevel @($other))" "4|無視（$label）|none" "待ちでない行（$label）も、無視にできる（D-256）"
    Set-EntryIgnored -Entry $other -On $false
    Assert-Equal "$(Get-Rank $other)|$(Get-StatusLabel $other)" $before "無視を戻すと、元の「$label」に戻る"
}
$igErr = New-StateEntry -Key 'codex:e' -Status 'busy' -StartedAt $null -Now $tm
$igErr.Kind = 'codex'; $igErr.Status = 'error'; $igErr.Since = $tm
Set-EntryIgnored -Entry $igErr -On $true
Assert-Equal "$(Get-Rank $igErr)|$(Get-StatusLabel $igErr)" '4|無視（エラー）' 'エラーで止まった Codex の行も、無視にできる'
Assert-Equal (Test-EntryIgnored ([pscustomobject]@{ Status = 'waiting'; Unread = $true })) $false '無視の印を持たない行は、無視ではない'
Assert-Equal (New-StateEntry -Key '1' -Status 'waiting' -StartedAt $null -Now $tm).Ignored $false '新しいセッションは、無視ではない（PID を使い回した新しいセッションに引き継がない）'
Assert-Equal "$(Test-SessionVisible ([pscustomobject]@{ Status = 'idle'; Unread = $false; Sdk = $true; Ignored = $true }))|$(Test-SessionVisible ([pscustomobject]@{ Status = 'busy'; Unread = $false; Sdk = $true; Ignored = $true }))" 'False|True' '拡張機能のパネルのセッションは、無視にしていても、待機なら一覧に出さない'
$igGroup = New-MuteEntry -Key '5'; $igGroup.Group = 'orca'; Set-EntryIgnored -Entry $igGroup -On $true
[void](Clear-GroupUnread -Entries @($igGroup) -Group 'orca')
Assert-Equal $igGroup.Unread $true '「表示しない」から戻しても、無視した待ちは未確認のまま'
$sn = New-MuteEntry
Set-EntrySeen -Entry $sn
Assert-Equal "$(Get-Rank $sn)|$(Get-StatusLabel $sn)|$(Test-EntryPending $sn)|$($sn.Unread)" '0|許可待ち（確認済み）|False|False' '確認した待ちは、並びはそのまま「許可待ち（確認済み）」と出し、件数に数えない（D-253）'
Assert-Equal "$(Get-AlertLevel @($sn))|$(Get-AlertLevel @($sn, $busyRow))" 'none|busy' '確認した待ちは、アイコンの色に数えない'
Set-EntryIgnored -Entry $sn -On $true
Assert-Equal "$(Get-StatusLabel $sn)|$(Test-EntrySeen $sn)" '無視（許可待ち）|False' '確認した待ちを無視にしたら、無視として出す'
Set-EntryIgnored -Entry $sn -On $false
Assert-Equal (Get-StatusLabel $sn) '許可待ち（確認済み）' '無視を戻したら、確認済みに戻る'
[void](Set-EntryStatus -Entry $sn -Status 'busy' -Now $tm.AddSeconds(2))
[void](Set-EntryStatus -Entry $sn -Status 'waiting' -Now $tm.AddSeconds(3))
Assert-Equal "$(Get-StatusLabel $sn)|$(Test-EntryPending $sn)" '許可待ち|True' '次の待ちは、確認済みを引き継がない'
$snDone = New-MuteEntry -Key '6' -Status 'idle' -WaitingFor ''
Assert-Equal "$(Get-StatusLabel $snDone)|$(Test-EntryPending $snDone)" '完了|True' '完了は、確認するまで件数に数える'
Set-EntrySeen -Entry $snDone
Assert-Equal "$(Get-StatusLabel $snDone)|$(Get-Rank $snDone)|$($snDone.Seen)" '待機|3|' '完了を確認したら、待機に戻す（確認済みの印は付けない）'

$igRow = New-MuteEntry -Key '11'; Set-EntryIgnored -Entry $igRow -On $true
$snRow = New-MuteEntry -Key '12'; Set-EntrySeen -Entry $snRow
$rawRow = New-MuteEntry -Key '13'
foreach ($p in @($light, $dark)) {
    Assert-True ([object]::ReferenceEquals((Get-RowStyle -Palette $p -Entry $igRow), $p.Rows['ignored'])) "$($p.Name): 無視した行は、無視の色"
    Assert-True ([object]::ReferenceEquals((Get-RowStyle -Palette $p -Entry $snRow), $p.Rows['seen'])) "$($p.Name): 確認した待ちは、確認済みの色"
    Assert-True ([object]::ReferenceEquals((Get-RowStyle -Palette $p -Entry $rawRow), $p.Rows[0])) "$($p.Name): 何もしていない待ちは、待ちの色"
    Assert-Equal ('{0}|{1}|{2}' -f (Format-Rgb $p.Rows['ignored'].Back), (Format-Rgb $p.Rows['ignored'].Fore), $p.Rows['ignored'].Bold) ('{0}|{1}|{2}' -f (Format-Rgb $p.Rows[3].Back), (Format-Rgb $p.Rows[3].Fore), $p.Rows[3].Bold) "$($p.Name) の無視した行は、待機と同じ灰色"
    $seenRow = $p.Rows['seen']
    Assert-True ($seenRow.Back[0] -gt $seenRow.Back[1] -and $seenRow.Back[0] -gt $seenRow.Back[2] -and -not $seenRow.Bold) "$($p.Name) の確認した待ちの行は、赤がかっていて、太字でない"
    Assert-True ((Format-Rgb $seenRow.Back) -ne (Format-Rgb $p.Rows[0].Back)) "$($p.Name) の確認した待ちの行は、待ちの色と違う"
    $seenFore = $seenRow.Fore
    if (-not $seenFore) { $seenFore = @(0, 0, 0) }
    foreach ($c in @($seenRow.Back, $seenRow.Hover)) {
        $ratio = Get-ContrastRatio -Fore $seenFore -Back $c
        Assert-True ($ratio -ge 4.5) ("$($p.Name) の確認した待ちの行の字は、マウスを乗せても読める（コントラスト比 {0:0.0} が 4.5 以上）" -f $ratio)
    }
}

$muteModel = Get-DeviceStateModel -Entries @($rawRow, $snRow, $busyRow, $igRow) -Now $tm.AddSeconds(5)
Assert-Equal "$($muteModel.alert)|$($muteModel.pending)" 'waiting|1' 'デバイス表示: 無視と確認済みは、色と件数に数えない'
Assert-Equal (@($muteModel.rows | ForEach-Object { "$($_.rank):$($_.style):$($_.label)" }) -join ',') '0:0:許可待ち,3:seen:許可待ち（確認済み）,2:2:実行中,3:ignored:無視（許可待ち）' 'デバイス表示: 無視と確認済みは、rank を 3 にして、style で分ける'
Assert-Equal (Get-DeviceStateModel -Entries @($snRow, $igRow, $busyRow) -Now $tm).alert 'busy' 'デバイス表示: 残りが全部実行中なら緑'

$muteState = @{ '11' = $igRow; '12' = $snRow; '13' = $rawRow }
$muteMarks = @{ '11' = (New-FlashMark 'p'); '12' = (New-FlashMark 'p'); '13' = (New-FlashMark 'p') }
$kept = Get-PendingFlashKeys -FlashKeys $muteMarks -State $muteState -ForegroundTitle $null
Assert-Equal ((@($kept.Keys) | Sort-Object) -join ',') '13' '無視した行と確認した待ちは、点滅のきっかけから外す'

# What counts as seen when the user brings a window to the front (D-253)
$wA = New-MuteEntry -Key '21'                                # Waiting in p1 of VS Code
$wB = New-MuteEntry -Key '22' -Status 'idle' -WaitingFor ''  # Finished in the same p1 of VS Code
$wC = New-MuteEntry -Key '23' -Status 'idle' -WaitingFor ''  # Finished in p2, another window of VS Code
$wD = New-MuteEntry -Key '24'                                # Waiting in a terminal outside VS Code
$wE = New-MuteEntry -Key '25'; Set-EntrySeen -Entry $wE      # A wait that was already seen
$wF = New-MuteEntry -Key '26'; Set-EntryIgnored -Entry $wF -On $true   # A wait that is ignored
$seenState = @{ '21' = $wA; '22' = $wB; '23' = $wC; '24' = $wD; '25' = $wE; '26' = $wF; '27' = $busyRow }
$seenMarks = @{ '21' = (New-FlashMark 'p1'); '22' = (New-FlashMark 'p1'); '23' = (New-FlashMark 'p2'); '24' = (New-FlashMark $null 4004)
    '25' = (New-FlashMark 'p1'); '26' = (New-FlashMark 'p1'); '27' = (New-FlashMark 'p1'); '99' = (New-FlashMark 'p1') }
$alertAt = $wA.AlertAt
$p1Title = 'a.ps1 - p1 - Visual Studio Code'
function Get-TestSeen { param($Title, [long]$Window = 0, $LastInput, [int]$LocalMode = 2) return (@(Get-SeenKeys -Marks $seenMarks -State $seenState -ForegroundTitle $Title -ForegroundWindow $Window -LastInput $LastInput -LocalMode $LocalMode) | Sort-Object) -join ',' }
Assert-Equal (Get-TestSeen $p1Title 7007 $alertAt.AddSeconds(5)) '21,22' 'ウィンドウが前面にあり、知らせたあとに操作があれば、そのウィンドウのセッションをどれも見たとみなす（確認済み・無視・実行中・終わったものは除く）'
Assert-Equal (Get-TestSeen $p1Title 7007 $alertAt.AddSeconds(-5)) '' '知らせたあとに操作がなければ、前面にあっても見たとみなさない（席を外している）'
Assert-Equal (Get-TestSeen $p1Title 7007 $alertAt) '' '知らせたのと同じ時刻の操作は、数えない'
Assert-Equal (Get-TestSeen $p1Title 7007 $null) '' '最後に操作した時刻が分からなければ、見たとみなさない'
Assert-Equal (Get-TestSeen $null 7007 $alertAt.AddSeconds(5)) '' 'そのウィンドウが前面になければ、操作があっても見たとみなさない'
Assert-Equal (Get-TestSeen $null 4004 $alertAt.AddSeconds(5)) '24' 'VS Code の外のターミナルのセッションは、そのウィンドウが前面にあれば見たとみなす'
Assert-Equal (Get-TestSeen 'a.ps1 - p2 - Visual Studio Code' 7007 $alertAt.AddSeconds(5)) '23' '別のウィンドウのセッションは、そのウィンドウを前面に出したときだけ'
$wA.Group = 'local'; $wB.Group = 'orca'
Assert-Equal (Get-TestSeen $p1Title 7007 $alertAt.AddSeconds(5) -LocalMode 0) '22' '「表示しない」にしたグループのセッションは、見たことにしない'
$wA.Group = $null; $wB.Group = $null
$wB.AlertAt = $null
Assert-Equal (Get-TestSeen $p1Title 7007 $wB.Since.AddSeconds(5)) '21,22' '知らせた時刻がなければ、状態が変わった時刻と比べる'
Assert-Equal (Test-FlashMarkForeground -Mark $null -ForegroundTitle $p1Title -ForegroundWindow 7007) $false '見分け方がなければ、前面とみなさない'

# The GUI part: opening a session and marking it as read go through Set-EntrySeen, and the watching is called from the timer
$unreadWrites = @($andonAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -match '^\$(Entry|e)\.Unread$' -and $n.Right.Extent.Text -eq '$false' }, $true) |
    ForEach-Object { $f = $_.Parent; while ($f -and $f -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) { $f = $f.Parent }; if ($f) { $f.Name } else { '' } } | Sort-Object -Unique)
Assert-Equal (@($unreadWrites | Where-Object { $_ -in @('', 'Open-Session', 'Open-OrcaRemoteSession', 'Set-AllRead', 'Update-SeenByForeground') }) -join ',') '' '画面の操作で既読にするのは Set-EntrySeen を通す（開く、既読にする、すべて既読。待ちを確認済みにし忘れない）'
Assert-True ($unreadWrites -contains 'Set-EntrySeen') 'Set-EntrySeen が既読にする'
$seenCalls = @($andonAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Set-EntrySeen' }, $true)).Count
$watchCalls = @($andonAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Update-SeenByForeground' }, $true)).Count
Assert-Equal "$seenCalls|$watchCalls" '7|1' 'Set-EntrySeen は、開く 4 か所・既読にする・すべて既読・ウィンドウの見張りが使い、見張りは timer の 1 か所から呼ぶ'
$ignoreEnabled = @($andonAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$miIgnore.Enabled' }, $true) | ForEach-Object { $_.Right.Extent.Text })
Assert-Equal ($ignoreEnabled -join ';') '$null -ne $e' '「無視する」は、どの状態の行でも選べる（D-256）'
$pendingRankChecks = @($andonAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Where-Object' -and $n.Extent.Text -match '^Where-Object \{ \(Get-Rank \$_\) -le 1 \}$' }, $true)).Count
Assert-Equal $pendingRankChecks 0 '「待ち N 件」は、並び順でなく Test-EntryPending で数える（無視と確認済みを数えない）'

# ---------------------------------------------------------------------------
Write-Host '== andon.ps1: 縦表示（Get-VerticalName / Get-VerticalRowHeight / Get-VerticalItemLayout）'
Assert-Equal (Get-VerticalName -Name 'api-refactor' -Cwd 'C:\work\backend') 'api-refactor' '中の段は、セッション名'
Assert-Equal (Get-VerticalName -Name '' -Cwd 'C:\work\backend') 'backend' '名前がなければ、フォルダの名前（cwd の最後のフォルダ。D-79）'
Assert-Equal (Get-VerticalName -Name '  ' -Cwd 'C:\work\backend') 'backend' '空白だけの名前は、ないものとして扱う'
Assert-Equal (Get-VerticalName -Name '' -Cwd 'C:\work\backend\') 'backend' 'cwd の末尾の区切りは無視する'
Assert-Equal (Get-VerticalName -Name '' -Cwd 'C:\') 'C:\' 'ドライブの直下で、フォルダの名前がなければ cwd のまま'
Assert-Equal (Get-VerticalName -Name '' -Cwd '\\server\share\proj') 'proj' '共有フォルダの中でも、最後のフォルダの名前'
Assert-Equal (Get-VerticalName -Name 'api-refactor' -Cwd '') 'api-refactor' 'フォルダがなくても、名前は出す'
Assert-Equal (Get-VerticalName -Name '' -Cwd '') '' 'どちらもなければ空'
$noticeEntry = [pscustomobject]@{ Key = '9'; Status = 'waiting'; Unread = $true; Name = ''; Cwd = 'C:\work\proj'; WaitingFor = ''; AlertAt = $t0 }
Assert-True ((Get-AlertNotice -Entries @($noticeEntry) -Now $t0).Title.EndsWith((Get-VerticalName -Name '' -Cwd 'C:\work\proj'))) '名前がないときの中の段は、通知の題と同じ（フォルダの名前）'
Assert-Equal (Get-VerticalRowHeight -LineHeight 15 -Padding 4) 53 '1 件の高さは、3 段の字と上下の余白'
function Format-Box { param($B) return '{0},{1},{2},{3}' -f $B.Left, $B.Top, $B.Width, $B.Height }
$layout = Get-VerticalItemLayout -Left 0 -Top 53 -Width 251 -LineHeight 15 -Padding 4 -ElapsedWidth 40 -Gap 8
Assert-Equal (Format-Box $layout.Status) '4,57,195,15' '上の段の状態は、余白の内側で、経過と間の分だけ狭める（重ならない）'
Assert-Equal (Format-Box $layout.Elapsed) '4,57,243,15' '経過は、上の段の幅いっぱいの場所に、右寄せで描く'
Assert-Equal (Format-Box $layout.Name) '4,72,243,15' '中の段（セッション名）は、上の段のすぐ下に、幅いっぱい'
Assert-Equal (Format-Box $layout.Folder) '4,87,243,15' '下の段（フォルダ）は、中の段のすぐ下に、幅いっぱい'
Assert-Equal ($layout.Folder.Top + $layout.Folder.Height + 4) (53 + (Get-VerticalRowHeight -LineHeight 15 -Padding 4)) '下の段は、1 件の高さの中に収まる'
Assert-Equal (Get-VerticalItemLayout -Left 0 -Top 0 -Width 251 -LineHeight 15 -Padding 4 -ElapsedWidth 0 -Gap 8).Status.Width 243 '経過がなければ、状態は幅いっぱい'
$narrow = Get-VerticalItemLayout -Left 0 -Top 0 -Width 30 -LineHeight 15 -Padding 4 -ElapsedWidth 40 -Gap 8
Assert-Equal "$($narrow.Status.Width),$($narrow.Name.Width),$($narrow.Folder.Width)" '0,22,22' '経過より狭くても、状態の幅はマイナスにしない'
$tiny = Get-VerticalItemLayout -Left 0 -Top 0 -Width 5 -LineHeight 15 -Padding 4 -ElapsedWidth 0 -Gap 8
Assert-Equal "$($tiny.Status.Width),$($tiny.Elapsed.Width),$($tiny.Name.Width),$($tiny.Folder.Width)" '0,0,0,0' '余白より狭ければ、どれも 0'
# The Claude Code or Codex label at the right end of the middle line (D-175, item 1 of D-179)
$agentLayout = Get-VerticalItemLayout -Left 0 -Top 53 -Width 251 -LineHeight 15 -Padding 4 -ElapsedWidth 40 -Gap 8 -AgentWidth 43
Assert-Equal (Format-Box $agentLayout.Name) '4,72,192,15' '印があれば、中の段のセッション名は、印の幅と間の分だけ狭める（重ならない）'
Assert-Equal (Format-Box $agentLayout.Agent) '4,72,243,15' '印は、中の段の幅いっぱいの場所に、右寄せで描く'
Assert-Equal "$(Format-Box $agentLayout.Status)|$(Format-Box $agentLayout.Elapsed)|$(Format-Box $agentLayout.Folder)" '4,57,195,15|4,57,243,15|4,87,243,15' '印があっても、上の段と下の段は変わらない'
Assert-Equal (Format-Box $layout.Name) '4,72,243,15' '印がなければ（-AgentWidth を渡さなければ）、セッション名は幅いっぱいのまま'
Assert-Equal (Get-VerticalItemLayout -Left 0 -Top 0 -Width 30 -LineHeight 15 -Padding 4 -ElapsedWidth 0 -Gap 8 -AgentWidth 43).Name.Width 0 '印より狭くても、セッション名の幅はマイナスにしない'

Write-Host '== andon.ps1: Claude Code か Codex かの印（Get-AgentLabel / Get-HorizontalName）'
$labels = @(
    [pscustomobject]@{ Kind = 'interactive'; Agent = '' }
    [pscustomobject]@{ Kind = 'background'; Agent = '' }
    [pscustomobject]@{ Kind = 'codex'; Agent = '' }
    [pscustomobject]@{ Kind = 'orca'; Agent = 'codex' }
    [pscustomobject]@{ Kind = 'orca'; Agent = 'claude' }
    [pscustomobject]@{ Kind = ''; Agent = '' }
) | ForEach-Object { Get-AgentLabel $_ }
Assert-Equal ($labels -join '|') 'Claude|Claude|Codex|Codex|Claude|Claude' '印は、Codex（hook の記録、Orca のリモートの codex）なら Codex、それ以外は Claude'
Assert-Equal (Get-HorizontalName -Name 'api-refactor' -Label 'Claude') 'Claude · api-refactor' '横の一覧の「セッション」は、印を名前の前に付ける（D-179 の 2）'
Assert-Equal (Get-HorizontalName -Name 'proj-a : main (2)' -Label 'Codex') 'Codex · proj-a : main (2)' 'Orca のリモートの名前にも、前に付ける'
Assert-Equal (Get-HorizontalName -Name '' -Label 'Codex') 'Codex' '名前がなければ、印だけ（Codex のセッションには名前がない）'
Assert-Equal (Get-HorizontalName -Name '  ' -Label 'Claude') 'Claude' '空白だけの名前も、ないものとして扱う'
$labelEntry = [pscustomobject]@{ Key = 'codex:n'; Kind = 'codex'; Agent = ''; Status = 'waiting'; Unread = $true; Name = ''; Cwd = 'C:\work\proj'; WaitingFor = 'permission prompt'; AlertAt = $t0 }
$notice = Get-AlertNotice -Entries @($labelEntry) -Now $t0
Assert-Equal "$($notice.Title)|$($notice.Text)" '許可要求 · proj|Codex' '通知では、題に状態と名前、本文に種類を出す（D-267）'
$claudeEntry = [pscustomobject]@{ Key = '1'; Kind = 'interactive'; Agent = ''; Status = 'idle'; Unread = $true; Name = 'docs'; Cwd = 'C:\work\site'; WaitingFor = ''; AlertAt = $t0 }
$notice = Get-AlertNotice -Entries @($claudeEntry, $labelEntry) -Now $t0
Assert-Equal "$($notice.Title)|$($notice.Text)|$($notice.Key)" '許可要求 · proj（ほか 1 件）|完了 · docs（Claude Code）|codex:n' 'Claude Code と Codex が同じ回に知らせたら、待ちを題にして、残りに種類を付ける'

# The vertical list is made in the GUI part (after the dot-source boundary), so check in the text of the script how it is connected
Assert-True ($andonText -match '\$lvV\.Activation = ''OneClick''') '縦の一覧も、1 回のクリックで開く（Activation = OneClick）'
Assert-True ($andonText -match '\$lvV\.Add_ItemActivate\(') '縦の一覧も、行のクリックでセッションを開く（ItemActivate）'
Assert-True ($andonText -match '\$lvV\.ContextMenuStrip = \$menu') '縦の一覧も、右クリックのメニューを出す'
Assert-True ($andonText -match 'if \(\$script:Vertical\) \{ \$name = Get-VerticalName ') '縦の一覧の中の段は、Get-VerticalName で作る（名前がなければフォルダの名前）'
Assert-True ($andonText -match '\$label = Get-AgentLabel \$e\s+if \(\$script:Vertical\) \{ \$name = Get-VerticalName -Name \$e\.Name -Cwd \$e\.Cwd \}\s+else \{ \$name = Get-HorizontalName -Name \$e\.Name -Label \$label \}') '横の一覧の「セッション」は、Get-HorizontalName で印を名前の前に付ける'
Assert-True ($andonText -match '\$texts = @\(\(Get-StatusLabel \$e\), \$elapsed, \$name, \(Get-EntryFolder \$e\)\)\s+if \(\$script:Vertical\) \{ \$texts \+= \$label \}') '縦の一覧は、印を 5 つ目の SubItem に入れる（横の一覧には足さない）'
$verticalItemAst = $andonAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Show-VerticalItem' }, $true)
$verticalItemText = ''
if ($verticalItemAst) { $verticalItemText = $verticalItemAst.Extent.Text }
Assert-True ($verticalItemText -match '\$agent = \$item\.SubItems\[4\]\.Text') '縦の一覧の行は、5 つ目の SubItem から印を読む'
Assert-True ($verticalItemText -match 'MeasureText\(\$g, \$agent, \$lvV\.Font, ') '印の幅は、セッション名と同じ字（太字にしない）で測る'
Assert-True ($verticalItemText -match '-AgentWidth \$agentWidth') '印の幅を Get-VerticalItemLayout に渡し、セッション名を狭める'
Assert-True ($verticalItemText -match 'DrawText\(\$g, \$agent, \$lvV\.Font, \(& \$toRect \$layout\.Agent\), \$fore,\s+\(\$flags -bor \[System\.Windows\.Forms\.TextFormatFlags\]::Right\)\)') '印は、中の段の右端に、行のほかの字と同じ色で右寄せで描く'
Assert-True ($andonText -match '\$lvV\.BeginInvoke\(\[Action\] \{ Update-VerticalColumn \}\)') '縦の一覧の列は、一覧が大きさを変え終えてから合わせる（途中で変えると、横のスクロールバーが残る）'
Assert-True ($andonText -match '\$lvV\.GetType\(\)\.GetProperty\(''DoubleBuffered''') '縦の一覧は二重バッファで描く（マウスを乗せた行を描き直すときに、ちらつかない）'
Assert-True ($andonText -match '(?s)\$form\.Add_Layout\(\{.{0,900}?\$lvV\.Columns\[0\]\.Width = \$target') 'ウィンドウの幅を縮めるときは、一覧が縮む前に列を縮める（横のスクロールバーが一瞬出ない）'
# ListView handles DoubleBuffered and passes it to the list as LVS_EX_DOUBLEBUFFER (there is something to set with reflection)
Add-Type -AssemblyName System.Windows.Forms
$dbProp = [System.Windows.Forms.ListView].GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance, NonPublic')
Assert-True ($dbProp -and $dbProp.DeclaringType -eq [System.Windows.Forms.ListView]) 'ListView は DoubleBuffered を自分で受け持つ（二重バッファを一覧に渡す）'
Assert-True ($andonText -match 'Set-ThemeColors -Control \$lvV ') 'テーマを変えると、縦の一覧も塗る'
Assert-True ($andonText -match '\[AndonThemeNative\]::SetTheme\(\$lvV\.Handle') 'ダークでは、縦の一覧のスクロールバーも暗くする'
$subItemHandler = [regex]::Match($andonText, '\$lvV\.Add_DrawSubItem\(\{[^}]*\}\)')
Assert-True ($subItemHandler.Success -and $subItemHandler.Value -notmatch 'DrawDefault') '縦の一覧の列は、Windows に描かせない（描いた行の上に描かれないように）'
$verticalAst = $andonAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Show-VerticalItem' }, $true)
Assert-True ($verticalAst -and $verticalAst.Extent.Text.Contains('PathEllipsis')) '下の段は、フォルダの途中を省略して最後のフォルダ名を残す（PathEllipsis。D-75）'
$themeAdd = $andonText.IndexOf('$miView.DropDownItems.Add($miTheme)')
$verticalAdd = $andonText.IndexOf('$miView.DropDownItems.Add($miHorizontal)')
$exitAdd = $andonText.IndexOf('$trayMenu.Items.Add($miExit)')
Assert-True ($themeAdd -ge 0 -and $verticalAdd -gt $themeAdd -and $exitAdd -gt $verticalAdd) '「表示」ではテーマの下に横並びを置く'
# Vertical at first. If there is an earlier choice, follow it (D-269)
$layoutCases = @($null, [pscustomobject]@{ Vertical = $null }, [pscustomobject]@{ Vertical = $true }, [pscustomobject]@{ Vertical = $false })
Assert-Equal (@($layoutCases | ForEach-Object { Test-VerticalLayout $_ }) -join ',') 'True,True,True,False' '覚えていなければ縦表示、横並びを選んでいたら横並び'
$layoutSizes = @($true, $false | ForEach-Object { $size = Get-DefaultClientSize -Vertical $_; "$($size.Width)x$($size.Height)" }) -join ','
Assert-Equal $layoutSizes '300x420,640x230' '初めてのウィンドウは、縦表示なら細長く、横並びなら横長にする'
Assert-Equal ([regex]::Matches($andonText, '\$script:Vertical = Test-VerticalLayout \$script:Settings').Count) 1 '起動したときの並べ方は、Test-VerticalLayout で決める'
$layoutAt = @('$script:Settings = Read-AndonSettings', '$script:Vertical = Test-VerticalLayout', '$defaultSize = Get-DefaultClientSize -Vertical $script:Vertical', '$form.ClientSize = ', '$placement = Get-WindowPlacement') | ForEach-Object { $andonText.IndexOf($_) }
Assert-True ($layoutAt[0] -ge 0 -and (@($layoutAt | Sort-Object) -join ',') -eq ($layoutAt -join ',')) '設定を読み、並べ方を決めてから、初めの大きさと置く場所を決める'
Assert-True ($andonText.Contains("`$miHorizontal = New-TextMenuItem 'menu.horizontal'") -and (Get-AndonText 'menu.horizontal') -ceq '横並び') '切り替えの項目は「横並び」'
Assert-True ($andonText.Contains('$miHorizontal.Checked = -not $script:Vertical')) '横並びのときに、チェックを付ける'
Assert-True ($andonText -match '\$miHorizontal\.Add_Click\(\{\s+\$script:Vertical = -not \$script:Vertical\s+try \{ Write-AndonSettings [^\r\n]*Vertical = \[int\]\$script:Vertical') '選ぶと切り替えて、覚える'

Assert-True ($andonText.Contains("`$miShow = New-TextMenuItem 'menu.show'") -and (Get-AndonText 'menu.show') -ceq 'andon を表示') 'トレイのメニューの、ウィンドウを出す項目は「andon を表示」（D-164）'

function Get-AndonFunctionText { param([string]$Name) $f = $andonAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $Name }.GetNewClosure(), $true); if ($f) { return $f.Extent.Text }; return '' }

Write-Host '== andon.ps1: マウスを乗せた行の中身を出す窓（Get-HoverTipText / Get-HoverTipLocation / Initialize-HoverTipType）'
function New-TipEntry {
    param([string]$Status = 'waiting', [string]$WaitingFor = 'permission prompt', [bool]$Unread = $true, [string]$Name = 'api-refactor', [string]$Cwd = 'C:\work\backend',
        $Since = $t0.AddMinutes(-3), [string]$Kind = 'interactive', $Remote = $null)
    return [pscustomobject]@{ Key = '5'; Kind = $Kind; Agent = ''; Status = $Status; WaitingFor = $WaitingFor; Unread = $Unread; Name = $Name; Cwd = $Cwd; Since = $Since; Remote = $Remote }
}
$tipEntry = New-TipEntry
Assert-Equal (Get-HoverTipText -Entry $tipEntry -Now $t0) "許可待ち（未確認） · 3分`nClaude · api-refactor`n状態を検知　11:57:00`nC:\work\backend" '未確認の許可待ちに経過と検知時刻を出す'
$tipLines = @((Get-HoverTipText -Entry $tipEntry -Now $t0) -split "`n")
Assert-Equal $tipLines[0] ('{0}（未確認） · {1}' -f (Get-StatusLabel $tipEntry), (Format-Elapsed ($t0 - $tipEntry.Since))) '見出しは状態、未確認、経過'
Assert-Equal $tipLines[1] (Get-HorizontalName -Name $tipEntry.Name -Label (Get-AgentLabel $tipEntry)) '2 行目は、横の一覧の「セッション」の列と同じ文字'
Assert-Equal $tipLines[-1] (Get-EntryFolder $tipEntry) '末尾にはフルパスを出す'
$tipLongCwd = 'C:\work\' + (@(1..30 | ForEach-Object { 'folder-with-a-long-name-{0:00}' -f $_ }) -join '\')
Assert-True ((Get-HoverTipText -Entry (New-TipEntry -Cwd $tipLongCwd) -Now $t0).EndsWith("`n" + $tipLongCwd)) '長いフォルダも、省略せずに全部出す'
Assert-Equal (Get-HoverTipText -Entry (New-TipEntry -Cwd 'C:\work\R&D\proj a') -Now $t0).Split("`n")[-1] 'C:\work\R&D\proj a' 'フォルダの & と空白は、そのまま出す'
Assert-Equal (Get-HoverTipText -Entry (New-TipEntry -Status 'idle' -WaitingFor '' -Unread $false -Name '' -Cwd 'C:\work\proj' -Since $null -Kind 'codex') -Now $t0) "待機`nCodex`nC:\work\proj" '経過がなければ状態だけ、名前がなければ印だけ'
Assert-Equal (Get-HoverTipText -Entry (New-TipEntry -Status 'busy' -WaitingFor '' -Unread $false -Cwd '' -Since $t0.AddSeconds(-12)) -Now $t0) "実行中 · 12秒`nClaude · api-refactor`n状態を検知　11:59:48" 'フォルダがなければ時刻まで'
$tipRemote = New-TipEntry -Status 'busy' -WaitingFor '' -Unread $false -Name 'proj-a : main' -Cwd '/home/dev/proj-a' -Since $t0.AddHours(-2).AddMinutes(-7) -Kind 'orca' -Remote ([pscustomobject]@{ EnvName = 'build-box' })
Assert-Equal (Get-HoverTipText -Entry $tipRemote -Now $t0) "実行中 · 2時間7分`nClaude · proj-a : main`n状態を検知　09:53:00`n起動元　Orca（リモート）`n接続先　build-box`n/home/dev/proj-a" 'Orca の接続先をフォルダと分ける'
Assert-Equal (Format-HoverTime $t0.AddDays(-1) $t0) '2025/12/31 12:00:00' '前日は日付を付ける'
$tipStart = [DateTimeOffset]::new($t0.AddHours(-1))
foreach ($stamp in $tipStart.ToUnixTimeMilliseconds(), $tipStart.ToUnixTimeSeconds(), $tipStart.ToString('o')) {
    Assert-Equal (Format-HoverTime $stamp $t0) '11:00:00' '開始時刻をローカル時刻にそろえる'
}
$tipShell = New-StateEntry '1234' 'shell' $tipStart.ToUnixTimeMilliseconds() $t0
$tipShell.Sdk = $true
$tipShell.Server = $true
Assert-True ((Get-HoverTipText $tipShell $t0).Contains("バックグラウンド　dev サーバーのみ`nセッション開始　11:00:00`n起動元　SDK")) 'シェルの判定と開始時刻と起動元を出す'
$tipShell.Server = $null
$tipShell.StartedAt = 'invalid'
$tipShell.Sdk = $false
Assert-Equal (Get-HoverTipText $tipShell $t0) "シェル実行中`nClaude`n応答は終了し、シェルが動いています" '判定できない項目は推測しない'
$tipAsk = New-StateEntry 'codex:0123456789' 'waiting' $null $t0
$tipAsk.Kind = 'codex'
$tipAsk.WaitingFor = 'approval'
$tipAsk.AskWait = @{ Under = @{ Status = 'busy' } }
Set-EntrySeen $tipAsk
Assert-Equal (Get-HoverTipText $tipAsk $t0) "許可待ち（確認済み）`nCodex`n許可要求元　サブエージェント`nセッション ID　23456789" '確認済みの要求元と ID 末尾だけを出す'
Assert-Equal (Get-HoverTipText -Entry $null -Now $t0) '' '行がなければ（セッションが終わったあと）、何も出さない'

function Format-TipAt { param($P) return '{0},{1}' -f $P.Left, $P.Top }
function Get-TipAt { param([int]$X, [int]$Y, [int]$Width = 300, [int]$Height = 60, $Area = $tipArea) return Get-HoverTipLocation -CursorX $X -CursorY $Y -Width $Width -Height $Height -Area $Area -Below 22 -Above 4 }
$tipArea = [pscustomobject]@{ Left = 0; Top = 0; Width = 1920; Height = 1040 }
Assert-Equal (Format-TipAt (Get-TipAt 500 300)) '500,322' '窓は、カーソルの下に、左端をカーソルに揃えて置く'
Assert-Equal (Format-TipAt (Get-TipAt 1800 300)) '1620,322' '右にはみ出すなら、はみ出さない所まで左へ寄せる'
Assert-Equal (Format-TipAt (Get-TipAt 500 1020)) '500,956' '下にはみ出すなら、カーソルの上に置く'
Assert-Equal (Format-TipAt (Get-TipAt 1900 1030)) '1620,966' '画面の右下（andon の既定の位置）では、左へ寄せて、カーソルの上に置く'
Assert-Equal (Format-TipAt (Get-TipAt 1620 958)) '1620,980' 'ちょうど収まるなら、動かさない'
foreach ($at in @(@(500, 300), @(1800, 300), @(500, 1020), @(1900, 1030))) {
    $p = Get-TipAt $at[0] $at[1]
    Assert-True ($at[1] -lt $p.Top -or $at[1] -ge $p.Top + 60) "収まるときは、窓がカーソルに重ならない（カーソル $($at -join ',')）"
}
Assert-Equal (Format-TipAt (Get-TipAt 500 300 -Width 2500)) '0,322' '作業領域より幅が広ければ、左に揃える'
Assert-Equal (Format-TipAt (Get-TipAt 500 300 -Height 2000)) '500,0' '作業領域より高ければ、上に揃える'
Assert-Equal (Format-TipAt (Get-TipAt -X (-100) -Y 500 -Area([pscustomobject]@{ Left = -1920; Top = 0; Width = 1920; Height = 1040 }))) '-300,522' '主画面の左の画面でも、その画面の作業領域に収める'
Assert-Equal (Format-TipAt (Get-TipAt 4400 1190 -Area ([pscustomobject]@{ Left = 1920; Top = -200; Width = 2560; Height = 1400 }))) '4180,1126' '主画面と上端の違う画面でも、その画面の作業領域に収める'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Assert-Equal (Format-TipAt (Get-TipAt 1900 1030 -Area (New-Object System.Drawing.Rectangle(0, 0, 1920, 1040)))) '1620,966' '作業領域は、Screen.WorkingArea（Rectangle）のまま渡せる'

foreach ($p in @($light, $dark)) {
    Assert-True ($p.Tip -and $p.TipText -and $p.TipBorder) "$($p.Name) は、窓の地、字、枠の色を持つ（ライトでも、Windows の既定に任せない）"
    $ratio = Get-ContrastRatio -Fore $p.TipText -Back $p.Tip
    Assert-True ($ratio -ge 4.5) ("{0} の窓の字は読める（コントラスト比 {1:0.0} が 4.5 以上）" -f $p.Name, $ratio)
    $ratio = Get-ContrastRatio -Fore $p.TipBorder -Back $p.Tip
    Assert-True ($ratio -ge 2) ("{0} の窓の枠は、地と見分けられる（コントラスト比 {1:0.0} が 2 以上）" -f $p.Name, $ratio)
}

# The type of the window. It must compile in both Windows PowerShell 5.1 and PowerShell 7 (otherwise andon goes on without showing it, and nobody notices)
Assert-Equal @(Get-FormsTypeReferences | Where-Object { -not (Test-Path -LiteralPath $_) }).Count 0 '型を組み立てるときに参照するアセンブリは、どれもある'
Assert-True (@(Get-FormsTypeReferences) -contains [System.Windows.Forms.Form].Assembly.Location) '参照に、Windows Forms のアセンブリが入る'
$tipTypeError = ''
try {
    Initialize-HoverTipType
    Initialize-HoverTipType   # The second time does nothing (does not define it again)
}
catch { $tipTypeError = $_.Exception.Message }
Assert-Equal $tipTypeError '' '窓の型を、エラーなく組み立てられる'
$tipType = 'AndonTipWindow' -as [type]
Assert-True ($tipType -and $tipType.IsSubclassOf([System.Windows.Forms.Form])) '窓の型（AndonTipWindow）は、フォームを継ぐ'
if ($tipType) {
    $tipWindow = New-Object AndonTipWindow
    try {
        $nonPublic = [Reflection.BindingFlags]'Instance, NonPublic'
        Assert-Equal ($tipType.GetProperty('ShowWithoutActivation', $nonPublic).GetValue($tipWindow, $null)) $true '窓は、出すときに前面のウィンドウを変えない（ShowWithoutActivation）'
        $tipParams = $tipType.GetProperty('CreateParams', $nonPublic).GetValue($tipWindow, $null)
        Assert-Equal ('0x{0:X8}' -f ($tipParams.ExStyle -band 0x08000088)) '0x08000088' '窓は、クリックしても前面にならず、Alt+Tab に出ず、ほかのウィンドウの手前に出る（WS_EX_NOACTIVATE、WS_EX_TOOLWINDOW、WS_EX_TOPMOST）'
        $tipMessage = New-Object object[] 1
        $tipMessage[0] = [System.Windows.Forms.Message]::Create([IntPtr]::Zero, 0x0084, [IntPtr]::Zero, [IntPtr]::Zero)
        [void]$tipType.GetMethod('WndProc', $nonPublic).Invoke($tipWindow, $tipMessage)
        Assert-Equal ([long]$tipMessage[0].Result) ([long]-1) '窓は、マウスを受けない（WM_NCHITTEST に HTTRANSPARENT を返す）'
        Assert-True ([bool]$tipType.GetMethod('RaiseWithoutActivation')) '窓は、一番手前へ上げるメソッド（RaiseWithoutActivation）を持つ'
        $tipWindow.RaiseWithoutActivation()
        Assert-Equal $tipWindow.IsHandleCreated $false '出す前に上げても、何もしない（窓を作らない）'
    }
    finally { $tipWindow.Dispose() }

    # The stacking order. andon can be "always on top", so after a click on andon, andon is higher. Showing a window without taking the focus
    # does not change the stacking order, so the window would be hidden behind andon when it is shown again. After raising it, it must be above andon.
    # Checks this with two overlapping windows off the screen that do not take the focus (the lower one stands for andon). Moves neither the mouse nor the focus
    Add-Type -Namespace AndonTest -Name TipOrder -MemberDefinition @'
[DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr hwnd, uint cmd);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
'@
    function Test-TipAbove {
        # Follows the windows upward from $Lower (GW_HWNDPREV = 3) and looks for $Upper
        param([IntPtr]$Upper, [IntPtr]$Lower)
        $h = $Lower
        for ($i = 0; $i -lt 10000; $i++) {
            $h = [AndonTest.TipOrder]::GetWindow($h, 3)
            if ($h -eq [IntPtr]::Zero) { return $false }
            if ($h -eq $Upper) { return $true }
        }
        return $false
    }
    $tipUnder = New-Object AndonTipWindow
    $tipOver = New-Object AndonTipWindow
    $script:TipActivated = 0
    try {
        foreach ($w in @($tipUnder, $tipOver)) {
            $w.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
            $w.ShowInTaskbar = $false
            $w.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
            $w.Add_Activated({ $script:TipActivated++ })
        }
        $tipUnder.SetBounds(-30000, -30000, 200, 100)
        $tipOver.SetBounds(-29950, -29950, 200, 100)
        $tipUnder.Visible = $true
        $tipOver.Visible = $true
        Assert-True (Test-TipAbove $tipOver.Handle $tipUnder.Handle) '初めて出した窓は、先に出ていた「常に手前」のウィンドウの上に出る'
        $tipOver.Visible = $false
        # Raises the lower window to the top of the "always on top" windows (what happens after a click on andon. HWND_TOPMOST, SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE)
        [void][AndonTest.TipOrder]::SetWindowPos($tipUnder.Handle, [IntPtr](-1), 0, 0, 0, 0, 0x0013)
        $tipOver.Visible = $true
        Assert-Equal (Test-TipAbove $tipOver.Handle $tipUnder.Handle) $false '出し直しただけでは、上になったウィンドウの下に隠れる（この確かめが、空振りしていないこと）'
        $tipOver.RaiseWithoutActivation()
        Assert-True (Test-TipAbove $tipOver.Handle $tipUnder.Handle) '上げると、上になったウィンドウの手前に出る'
        Assert-Equal $script:TipActivated 0 '出しても、上げても、フォーカスを取らない'
    }
    finally { $tipOver.Dispose(); $tipUnder.Dispose() }
}

# The window is shown and hidden in the GUI part (after the dot-source boundary), so check in the text of the script how it is connected
$tipMove = [regex]::Match($andonText, '(?s)\$lvV\.Add_MouseMove\(\{.*?\r?\n    \}\)').Value
Assert-True ($tipMove -match 'Update-HoverRow -List \$lvV -Point \$mouse\.Location') '縦の一覧の上でマウスが動いたら、乗せている行を見直す'
$tipLeave = [regex]::Match($andonText, '(?s)\$lvV\.Add_MouseLeave\(\{.*?\r?\n    \}\)').Value
Assert-True ($tipLeave -match 'Clear-HoverRow') '縦の一覧からマウスが外れたら、窓を消す'
Assert-True ($andonText -match '\$lvV\.Add_MouseDown\(\{ try \{ Hide-HoverTip \} catch \{ \} \}\)') 'クリック（右クリックも）したら、窓を消す'
Assert-True ($andonText -match '\$lvV\.Add_MouseWheel\(\{ try \{ Clear-HoverRow \} catch \{ \} \}\)') 'ホイールで行が動いたら、乗せている行を忘れる'
# The same window is connected to the list of the table layout
$tipMoveWide = [regex]::Match($andonText, '(?s)\$lv\.Add_MouseMove\(\{.*?\r?\n    \}\)').Value
Assert-True ($tipMoveWide -match 'Update-HoverRow -List \$lv -Point \$mouse\.Location') '横の一覧の上でマウスが動いたら、乗せている行を見直す'
Assert-True ($andonText -match '\$lv\.Add_MouseLeave\(\{ try \{ Clear-HoverRow \} catch \{ \} \}\)') '横の一覧からマウスが外れたら、窓を消す'
Assert-True ($andonText -match '\$lv\.Add_MouseDown\(\{ try \{ Hide-HoverTip \} catch \{ \} \}\)') '横の一覧でも、クリック（右クリックも）したら、窓を消す'
Assert-True ($andonText -match '\$lv\.Add_MouseWheel\(\{ try \{ Clear-HoverRow \} catch \{ \} \}\)') '横の一覧でも、ホイールで行が動いたら、乗せている行を忘れる'
Assert-True ((Get-AndonFunctionText 'Get-HoverKey') -match '\$list = Get-ActiveList\r?\n\s+\$at = \$list\.PointToClient') 'カーソルの下の行は、表示している方の一覧（縦か横）で見る'
Assert-True ($andonText -match '(?m)^\$lv\.FullRowSelect = \$true\r?$') '横の一覧は、行のどの列の上でも、その行が取れる設定にしている（FullRowSelect）'
# In a list made like that of the table layout, the row must be found over the folder column (the 4th one) too. No window is shown
$tipWideForm = New-Object System.Windows.Forms.Form
$tipWideList = New-Object System.Windows.Forms.ListView
try {
    $tipWideForm.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
    $tipWideList.View = [System.Windows.Forms.View]::Details
    $tipWideList.FullRowSelect = $true
    $tipWideList.Size = New-Object System.Drawing.Size(700, 300)
    foreach ($w in 80, 70, 170, 300) { [void]$tipWideList.Columns.Add('x', $w) }
    $tipWideItem = New-Object System.Windows.Forms.ListViewItem('a')
    foreach ($s in 'b', 'c', 'C:\work\backend') { [void]$tipWideItem.SubItems.Add($s) }
    $tipWideItem.Tag = 'k1'
    [void]$tipWideList.Items.Add($tipWideItem)
    $tipWideForm.Controls.Add($tipWideList)
    $null = $tipWideForm.Handle
    $null = $tipWideList.Handle
    $tipWideRow = $tipWideList.GetItemRect(0)
    $tipWideY = $tipWideRow.Top + [int]($tipWideRow.Height / 2)
    $tipWideX = $tipWideList.Columns[0].Width + $tipWideList.Columns[1].Width + $tipWideList.Columns[2].Width + [int]($tipWideList.Columns[3].Width / 2)
    $tipWideHit = $tipWideList.GetItemAt($tipWideX, $tipWideY)
    Assert-Equal $(if ($tipWideHit) { [string]$tipWideHit.Tag } else { '' }) 'k1' '横の一覧では、フォルダの列の上でも、その行が取れる'
    Assert-True ($null -eq $tipWideList.GetItemAt($tipWideRow.Right + 20, $tipWideY)) '列の右の、何もない所では、行は取れない'
    $tipWideList.FullRowSelect = $false
    Assert-True ($null -eq $tipWideList.GetItemAt($tipWideX, $tipWideY)) 'FullRowSelect がなければ、フォルダの列の上では行が取れない（この確かめが、空振りしていないこと）'
}
finally { $tipWideList.Dispose(); $tipWideForm.Dispose() }
Assert-True ((Get-AndonFunctionText 'Update-ListView') -match 'try \{ Sync-HoverTip \} catch \{ \}') '一覧を作り直したら、出している窓を合わせる（合わせられなくても、一覧は出す）'
Assert-True ((Get-AndonFunctionText 'Update-ListLayout') -match 'Clear-HoverRow') '縦と横を切り替えたら、窓を消す'
Assert-True ($andonText -match '(?s)\$form\.Add_VisibleChanged\(\{.{0,200}?Clear-HoverRow') 'andon を隠したら、窓を消す（隠すときは、MouseLeave が来ないことがある）'
Assert-True ($andonText -match '(?s)\$form\.Add_FormClosed\(\{.{0,600}?\$hoverShowTimer\.Stop\(\).{0,200}?\$script:HoverTip\.Dispose\(\)') '終了するとき、待っている timer を止めて、窓を片付ける'
$tipShow = Get-AndonFunctionText 'Show-HoverTip'
Assert-True ($tipShow -match 'Get-HoverTipText -Entry \$entry ' -and $tipShow -match 'Get-HoverTipLocation ') '窓の文と場所は、Get-HoverTipText と Get-HoverTipLocation で決める'
Assert-True ($tipShow -match '\$script:State\[\[string\]\$script:HoverKey\]') '窓に出す行は、行の番号ではなく、セッションのキーで引く'
Assert-True ($tipShow -match '(?s)\$w\.Visible = \$true.*\r?\n    \$w\.RaiseWithoutActivation\(\)\r?\n\}$') '窓を出したら（文字を差し替えたときも）、一番手前へ上げる（andon が「常に手前」でも、andon の下に隠れない）'
Assert-True ((Get-AndonFunctionText 'Update-HoverRow') -match '\$key = \[string\]\$hit\.Tag') '乗せている行は、セッションのキーで覚える（一覧を作り直すと、同じ番号が別の行を指すことがある）'
Assert-True ((Get-AndonFunctionText 'Sync-HoverTip') -match 'if \(\$key -ne \$script:HoverKey\) \{ Set-HoverRow -Key \$key; return \}') '一覧を作り直してカーソルの下が別の行になったら、その行に変える'
Assert-True ($andonText -match '(?s)try \{\s+Initialize-HoverTipType\s+\$tipWindow = New-Object AndonTipWindow.*?\r?\n\}\r?\ncatch \{ \$script:HoverTip = \$null \}') '窓の型を組み立てられなければ、何も出さずに続ける'
$tipSetToolTip = @($andonAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and $n.Member.Extent.Text -eq 'SetToolTip' }, $true))
Assert-Equal $tipSetToolTip.Count 0 'Windows Forms の ToolTip を一覧に付けない（付けた文字を変えると、ToolTip が自分の窓を壊す）'
Assert-True ((Get-AndonFunctionText 'Get-DarkMenuRenderer') -match 'Add-Type -ReferencedAssemblies \(Get-FormsTypeReferences\) ') 'ダークのメニューを描く型も、同じ参照で組み立てる'

Write-Host '== andon.ps1: メニューを描くものの入れ替え（Set-MenuRenderer）'
# What draws dark menus is made once and reused, so the test sets the same one again too
$menuRenderer = New-Object System.Windows.Forms.ToolStripProfessionalRenderer
$menuManager = [System.Windows.Forms.ToolStripRenderMode]::ManagerRenderMode
$menuCustom = [System.Windows.Forms.ToolStripRenderMode]::Custom
$menuTop = New-Object System.Windows.Forms.ContextMenuStrip
$menuParent = New-Object System.Windows.Forms.ToolStripMenuItem('parent')
[void]$menuParent.DropDownItems.Add('child')
[void]$menuTop.Items.Add($menuParent)
$menuSub = $menuParent.DropDown
$menuSteps = @(
    @{ Dark = $true; Text = 'ダークにすると、渡したもので描く' }
    @{ Dark = $false; Text = 'ライトに戻すと、既定の描き方に戻る' }
    @{ Dark = $true; Text = 'ダークに戻すと、同じものを入れ直しても、また渡したもので描く' }
    @{ Dark = $false; Text = 'もう一度ライトに戻しても、既定の描き方に戻る' }
    @{ Dark = $true; Text = '何度切り替えても、ダークでは渡したもので描く' }
)
foreach ($step in $menuSteps) {
    $given = $null
    if ($step.Dark) { $given = $menuRenderer }
    foreach ($m in $menuTop, $menuSub) { Set-MenuRenderer -Menu $m -Renderer $given }
    if ($step.Dark) {
        Assert-True ($menuTop.RenderMode -eq $menuCustom -and [object]::ReferenceEquals($menuTop.Renderer, $menuRenderer)) ('メニュー: ' + $step.Text)
        Assert-True ($menuSub.RenderMode -eq $menuCustom -and [object]::ReferenceEquals($menuSub.Renderer, $menuRenderer)) ('サブメニュー: ' + $step.Text)
    }
    else {
        Assert-True ($menuTop.RenderMode -eq $menuManager -and -not [object]::ReferenceEquals($menuTop.Renderer, $menuRenderer)) ('メニュー: ' + $step.Text)
        Assert-True ($menuSub.RenderMode -eq $menuManager -and -not [object]::ReferenceEquals($menuSub.Renderer, $menuRenderer)) ('サブメニュー: ' + $step.Text)
    }
}
$menuPlain = New-Object System.Windows.Forms.ContextMenuStrip
Set-MenuRenderer -Menu $menuPlain -Renderer $null
Assert-True ($menuPlain.RenderMode -eq $menuManager -and $null -ne $menuPlain.Renderer) '初めからライト（か、ダークのものを組み立てられなかった）なら、既定の描き方のまま'
Set-MenuRenderer -Menu $menuPlain -Renderer $menuRenderer
Assert-True ([object]::ReferenceEquals($menuPlain.Renderer, $menuRenderer)) '既定の描き方のあとでも、ダークにできる'
$menuTop.Dispose()
$menuPlain.Dispose()
$themeApply = Get-AndonFunctionText 'Update-AndonTheme'
Assert-True ($themeApply.Contains('Set-MenuRenderer -Menu $m -Renderer $renderer') -and -not $themeApply.Contains('RenderMode')) 'テーマを塗るときは、メニューを描くものを Set-MenuRenderer で入れ替える（RenderMode で既定に戻さない）'

Write-Host '== andon.ps1: セッションのグループの扱い（D-156〜D-162）'
$localSessionsAdd = $andonText.IndexOf('$miSessions.DropDownItems.Add($miLocalSessions)')
$orcaSessionsAdd = $andonText.IndexOf('$miSessions.DropDownItems.Add($miOrcaSessions)')
Assert-True ($localSessionsAdd -ge 0 -and $orcaSessionsAdd -gt $localSessionsAdd) '「セッションと通知」はターミナル、Orca の順'
Assert-True ($andonText.Contains('$miAgents.DropDownItems.Add($miCodex)') -and $andonText.Contains('$miAgents.DropDownItems.Add($miRepair)')) 'Codex の設定と修復は同じサブメニューに置く'
Assert-True ($andonText.Contains('$miUsage.DropDownItems.Add($miLimits)') -and $andonText.Contains('$miUsage.DropDownItems.Add($miRemaining)') -and (Get-AndonText 'menu.remaining') -ceq '残量で表示') 'リミットと残量表示を利用状況にまとめる'
Assert-True ((Get-AndonFunctionText 'Update-AndonTheme').Contains('$miView.DropDown, $miUsage.DropDown, $miSessions.DropDown, $miAgents.DropDown')) '設定のサブメニューもテーマに合わせる'
Assert-True ($andonText.Contains("New-GroupModeMenu -Key 'menu.localSessions' -Group 'local'") -and $andonText.Contains("New-GroupModeMenu -Key 'menu.orcaSessions' -Group 'orca'") -and "$(Get-AndonText 'menu.localSessions')|$(Get-AndonText 'menu.orcaSessions')" -ceq 'ターミナルのセッション|Orca のセッション') 'メニューの名前は「ターミナルのセッション」と「Orca のセッション」（D-162）'
$groupMenu = Get-AndonFunctionText 'New-GroupModeMenu'
Assert-True ($groupMenu.Contains("Key = 'menu.modeNotify'; Mode = `$script:ModeNotify") -and $groupMenu.Contains("Key = 'menu.modeShow'; Mode = `$script:ModeShow") -and $groupMenu.Contains("Key = 'menu.modeHide'; Mode = `$script:ModeHide") -and
    (@('menu.modeNotify', 'menu.modeShow', 'menu.modeHide' | ForEach-Object { Get-AndonText $_ }) -join '|') -ceq '表示して通知する|表示するだけ（通知しない）|表示しない') 'グループごとに、表示して通知する・表示するだけ・出さないから選ぶ'
Assert-True ($andonText.Contains('$sessionModes = Get-SessionModes $script:Settings') -and $andonText.Contains('$script:LocalMode = $sessionModes.Local') -and $andonText.Contains('$script:OrcaMode = $sessionModes.Orca')) '起動したときに、覚えた扱い（なければ既定と、OrcaNotify の引き継ぎ）を使う'
Assert-True ($andonText.Contains('$miOrcaSessions.Visible = $orcaRunning -or $script:OrcaMode -ne $script:ModeShow') -and $andonText.Contains('$miOrcaRemote.Enabled = $script:OrcaMode -ne $script:ModeHide')) '「Orca のセッション」は Orca が動いているか既定から変えたときだけ出し、「表示しない」のあいだはリモートを選べない'
Assert-True ((Get-AndonFunctionText 'Update-AndonTheme').Contains('$miLocalSessions.DropDown, $miOrcaSessions.DropDown')) 'ダークでは、グループのサブメニューも暗く塗る'
$setGroup = Get-AndonFunctionText 'Set-GroupMode'
Assert-True ($setGroup.Contains("`$name = 'OrcaSessions'") -and $setGroup.Contains("`$name = 'LocalSessions'") -and $setGroup.Contains('Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ $name = $Mode })')) '選んだ扱いは、グループごとの値に覚える'
Assert-True ($setGroup -match '(?s)if \(\$prev -eq \$script:ModeHide\) \{ \[void\]\(Clear-GroupUnread .{0,80}\}\s+Update-Flash\s+Update-ListView') '「表示しない」から戻したら完了を既読にし、点滅と一覧を直す'
Assert-True ((Get-AndonFunctionText 'Update-ListView') -match '(?s)Update-SessionGroups -State \$script:State.{0,300}Test-SessionVisible \$_ -LocalMode \$script:LocalMode -OrcaMode \$script:OrcaMode') '一覧は、グループを見分けてから、扱いに合わせて出す'
Assert-True ((Get-AndonFunctionText 'Update-OrcaRemote') -match 'if \(\$script:OrcaMode -eq \$script:ModeHide\) \{ \$ids = @\(\) \}') 'Orca のセッションを「表示しない」にしたら、リモートも読まない（D-157）'
foreach ($fn in 'Start-Flash', 'Update-Flash') {
    Assert-True ((Get-AndonFunctionText $fn).Contains('-LocalMode $script:LocalMode -OrcaMode $script:OrcaMode')) "$fn は、「表示しない」のセッションを点滅のきっかけから外す"
}
$alertAst = $andonAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-Alert' }, $true)
Assert-True ($alertAst -and $alertAst.Extent.Text -match '(?s)Update-SessionGroups.{0,300}Test-SessionVisible \$_ -LocalMode \$script:LocalMode -OrcaMode \$script:OrcaMode') '「表示しない」のセッションは、点滅も通知もしない'
Assert-True ($alertAst -and $alertAst.Extent.Text.Contains('$quiet = Get-QuietKeys -Entries $hits -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode')) '「表示するだけ」のセッションは、通知から外す'

Write-Host '== andon.ps1: Orca のリモートのセッションを画面に繋ぐ（D-141、D-145、D-147、D-149）'
Assert-True ($andonText.Contains('$script:OrcaRemoteIds = @($script:Settings.OrcaRemote)')) '読むペアリング先は、設定に覚えたものだけ（既定は、どれも選んでいない）'
$remoteAdd = $andonText.IndexOf('$miSessions.DropDownItems.Add($miOrcaRemote)')
Assert-True ($orcaSessionsAdd -ge 0 -and $remoteAdd -gt $orcaSessionsAdd) 'Orca のリモート設定を Orca のセッションの下に置く'
$startRemote = Get-AndonFunctionText 'Start-OrcaRemotePoll'
Assert-True ($startRemote.Contains("@('worktree', 'ps', '--environment', `$EnvId, '--limit', [string]`$script:OrcaRemoteLimit, '--json')") -and $andonText.Contains('$script:OrcaRemoteLimit = 500') -and $startRemote.Contains('Test-OrcaId $EnvId')) 'ペアリング先は、形を確かめた ID で指定して読む'
Assert-True ($startRemote.Contains('Get-OrcaCliPath -OrcaPath $app.Path') -and $startRemote.Contains('New-OrcaCliStartInfo')) 'CLI は、動いている Orca と同じフォルダのものを、ORCA_ の環境変数を渡さずに起動する'
Assert-True (-not $andonText.Contains("@('open'")) 'andon からは Orca を起動しない（orca open を使わない）'
$updateRemote = Get-AndonFunctionText 'Update-OrcaRemote'
Assert-True ($updateRemote.Contains('Get-OrcaRemoteStep') -and $updateRemote -match "'clear' \{\s*Stop-OrcaRemotePoll") '今の回にすることは Get-OrcaRemoteStep で決め、Orca が動いていなければ CLI を止める'
Assert-True ($updateRemote.Contains('Get-OrcaRemoteInterval -Sessions $sessions') -and $updateRemote.Contains('Set-OrcaRemoteFailed')) '次に読む時刻は、読めたら Get-OrcaRemoteInterval、読めなければ Set-OrcaRemoteFailed で決める'
$failRemote = Get-AndonFunctionText 'Set-OrcaRemoteFailed'
Assert-True ($failRemote.Contains('Get-OrcaRemoteInterval -Failed') -and $failRemote.Contains('-ge $script:OrcaRemoteFailLimit) { return (Clear-OrcaRemoteState -EnvId $EnvId) }')) '読めなかったら間隔をあけ、続けて読めなかったときだけ、そのペアリング先のセッションを消す'
Assert-True ($andonText.Contains('$script:OrcaRemoteFailLimit = 3')) '続けて 3 回読めなければ消す'
Assert-True ($updateRemote.Contains('($dueNow -and -not $script:OrcaRemotePoll -and @($script:OrcaRemoteApps).Count -gt 0)')) 'Orca が動いていないあいだは、Orca を探すのを 10 秒ごとに抑える'
$openSession = Get-AndonFunctionText 'Open-Session'
Assert-True ($openSession.Contains('{ Open-OrcaRemoteSession -Entry $Entry; return }')) 'リモートのセッションは、VS Code では開かず、Orca を開く'
$openRemote = Get-AndonFunctionText 'Open-OrcaRemoteSession'
Assert-True ($openRemote.Contains('-Environment $Entry.Remote.EnvId -PaneKey $Entry.Remote.PaneKey') -and $openRemote -notmatch 'Start-VSCode|Find-VSCodeTarget') 'リモートのセッションのタブは、ペアリング先と区画で選ぶ'
$startSwitch = Get-AndonFunctionText 'Start-OrcaTabSwitch'
Assert-True ($startSwitch.Contains("@('terminal', 'list', '--environment', `$Environment, '--json')") -and $startSwitch.Contains('Test-OrcaId $Environment) -or -not (Test-OrcaId $PaneKey)')) 'リモートのタブの一覧は、形を確かめたペアリング先の ID で取る'
$updateSwitch = Get-AndonFunctionText 'Update-OrcaTabSwitch'
Assert-True ($updateSwitch.Contains('Select-OrcaTerminalByPane -Terminals $terminals -PaneKey $s.PaneKey') -and $updateSwitch.Contains("'--terminal', `$handle, '--environment', `$s.Environment, '--json'")) 'リモートのタブは区画で選び、そのペアリング先に向けて切り替える'
Assert-True ((Get-AndonFunctionText 'Update-ListView').Contains('(Get-EntryFolder $e))')) '一覧の「フォルダ」は Get-EntryFolder（リモートは、ペアリング先の名前を前に付ける）'
Assert-True ((Get-AndonFunctionText 'Get-AlertWindows') -match '(?s)if \(Test-OrcaKey .{0,300}OrcaPath = \[string\]\$app.Path') 'リモートのセッションの点滅は、この PC の Orca のウィンドウで見分ける'
Assert-True ($andonText -match '(?s)\$remote = Update-OrcaRemote -Now \$now.{0,400}catch \{ try \{ Stop-OrcaRemotePoll \} catch \{ \} \}') 'リモートを読む処理が失敗しても、ほかのセッションの表示は続ける'
Assert-True ($andonText -match '(?s)\$form.Add_FormClosed\(\{.{0,300}Stop-OrcaRemotePoll') '終了するときに、リモートを読んでいる CLI を止める'
$remoteClick = [regex]::Match($andonText, '(?s)\$miOrcaRemote.Add_DropDownOpening\(\{.*?\r?\n    \}\)').Value
Assert-True ($remoteClick.Contains("if (-not (Confirm-AndonAction -Text (Get-AndonText 'orca.ask' `$row.Name) -DefaultNo)) { return }") -and (Get-AndonText 'orca.ask' 'x').Contains('通信します')) 'ペアリング先を選ぶときは、通信することを示して確かめる（初めから選ばれているのは「いいえ」）'

$dueNext = @{ 'a' = $t0.AddSeconds(30); 'b' = $t0.AddSeconds(10) }
Assert-Equal "$((Get-OrcaRemoteDue -Ids @('a', 'b') -Next $dueNext).Id)|$((Get-OrcaRemoteDue -Ids @('a', 'b') -Next $dueNext).At -eq $t0.AddSeconds(10))" 'b|True' '次に読むのは、読む時刻が一番早いペアリング先'
Assert-Equal "$((Get-OrcaRemoteDue -Ids @('a', 'c', 'b') -Next $dueNext).Id)|$($null -eq (Get-OrcaRemoteDue -Ids @('a', 'c', 'b') -Next $dueNext).At)" 'c|True' '読む時刻が決まっていないペアリング先を先に読む'
Assert-Equal "$($null -eq (Get-OrcaRemoteDue -Ids @() -Next $dueNext))|$((Get-OrcaRemoteDue -Ids @('a') -Next $null).Id)" 'True|a' '選んだものがなければ $null。時刻の表がなければ、最初のもの'
Assert-True ($alertAst -and $alertAst.Extent.Text -match 'Start-Flash -Hits \$hits -Windows \$windows' -and $alertAst.Extent.Text -notmatch 'Start-Flash[^\r\n]*quiet') '点滅は、Orca のセッションでも変えない（D-137）'
Assert-True ($alertAst -and $alertAst.Extent.Text -match 'Get-AlertNotice -Entries \$hits -Now \$Now -Quiet \$quiet') '通知は、外したセッションを除いて作る'

# ---------------------------------------------------------------------------
$installTmp = [IO.Path]::GetFullPath((Join-Path ([IO.Path]::GetTempPath()) ('andon-install-' + [guid]::NewGuid().ToString('N'))))
try {
    Write-Host '== install.ps1: ファイルを置く'
    $src = Join-Path $installTmp 'src'
    $dst = Join-Path $installTmp 'dst'
    New-Item -ItemType Directory -Path $src -Force | Out-Null
    foreach ($n in @('andon.ps1', 'install.ps1', 'LICENSE', 'notes.txt')) { Set-Content -LiteralPath (Join-Path $src $n) -Value "v1 $n" -Encoding UTF8 }
    Copy-Item -LiteralPath (Join-Path $root 'andon.ico') -Destination (Join-Path $src 'andon.ico')
    # Adds the mark of downloaded files, as after downloading with a browser and extracting with File Explorer
    Set-Content -LiteralPath (Join-Path $src 'andon.ps1') -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3"
    Assert-Equal @(Copy-AndonFiles -SourceDir $src -InstallDir $dst).Count 4 'アイコンを含む配るファイルを 4 つ置く'
    Add-Type -AssemblyName System.Drawing
    foreach ($size in @(16, 32, 48, 128)) {
        $icon = New-Object System.Drawing.Icon((Join-Path $dst 'andon.ico'), $size, $size)
        try { Assert-Equal $icon.Width $size "配ったアイコンを $size px で読める" }
        finally { $icon.Dispose() }
    }
    Assert-Equal (Test-Path -LiteralPath (Join-Path $dst 'notes.txt')) $false '配るファイルでないものは置かない'
    Assert-Equal @(Get-Item -LiteralPath (Join-Path $dst 'andon.ps1') -Stream * | Where-Object { $_.Stream -eq 'Zone.Identifier' }).Count 0 'ダウンロードした印を外す'
    Set-Content -LiteralPath (Join-Path $src 'andon.ps1') -Value 'v2' -Encoding UTF8
    [void](Copy-AndonFiles -SourceDir $src -InstallDir $dst)
    Assert-Equal (Get-Content -LiteralPath (Join-Path $dst 'andon.ps1') -Raw -Encoding UTF8).Trim() 'v2' 'もう一度入れると新しいファイルに置き換える'
    Assert-Equal @(Get-ChildItem -LiteralPath $dst -Filter '*.new').Count 0 '一時ファイルを残さない'
    Assert-Equal @(Copy-AndonFiles -SourceDir $dst -InstallDir $dst).Count 4 '入れた場所の install.ps1 から実行しても失敗しない'
    Remove-Item -LiteralPath (Join-Path $src 'andon.ps1')
    Assert-Throws { Copy-AndonFiles -SourceDir $src -InstallDir $dst } 'andon.ps1 がなければ例外にする'

    Write-Host '== install.ps1: ショートカット'
    $lnk = Join-Path $installTmp 'links\andon.lnk'
    $dstLaunch = Get-AndonLaunch -InstallDir $dst
    New-AndonShortcut -Path $lnk -Launch $dstLaunch
    Assert-Equal (Get-ShortcutArguments -Path $lnk) $dstLaunch.Arguments 'ショートカットに起動の引数を書く'
    $wsh = New-Object -ComObject WScript.Shell
    try {
        Assert-PathEqual $wsh.CreateShortcut($lnk).TargetPath $dstLaunch.FilePath 'ショートカットのリンク先は conhost.exe'
        Assert-PathEqual $wsh.CreateShortcut($lnk).IconLocation ((Join-Path $dst 'andon.ico') + ',0') 'ショートカットはインストール先のアイコンを使う'
        Remove-Item -LiteralPath (Join-Path $dst 'andon.ico')
        New-AndonShortcut -Path $lnk -Launch $dstLaunch
        Assert-PathEqual $wsh.CreateShortcut($lnk).IconLocation ($dstLaunch.PowerShell + ',0') 'アイコンがないときは PowerShell のアイコンで起動できる'
    }
    finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($wsh) }
    Assert-True (Test-AndonShortcut -Path $lnk) 'andon を起動するショートカットと判定する'
    Assert-True (Remove-AndonShortcut -Path $lnk) 'andon を起動するショートカットを消す'
    Assert-Equal (Test-Path -LiteralPath $lnk) $false '消した'
    Assert-Equal (Remove-AndonShortcut -Path $lnk) $false 'ないショートカットは消さない'
    Assert-Equal (Get-ShortcutArguments -Path $lnk) $null 'ないショートカットの引数は $null'
    $other = Join-Path $installTmp 'links\other.lnk'
    New-AndonShortcut -Path $other -Launch ([pscustomobject]@{
            FilePath = $dstLaunch.FilePath; Arguments = '-File C:\work\Test-Andon.ps1'; WorkingDirectory = $installTmp; PowerShell = $dstLaunch.PowerShell
        })
    Assert-Equal (Remove-AndonShortcut -Path $other) $false '別のスクリプトを起動するショートカットは消さない'

    Write-Host '== andon.ps1: ログオン時に起動（トレイのメニュー）'
    $logonLayout = Get-LogonStartupLayout
    $installLayout = Get-AndonLayout
    Assert-PathEqual $logonLayout.InstallDir $installLayout.InstallDir 'インストール先は install.ps1 と同じ'
    Assert-PathEqual $logonLayout.StartMenu $installLayout.StartMenu 'スタートメニューのショートカットは install.ps1 と同じ'
    Assert-PathEqual $logonLayout.Startup $installLayout.Startup 'スタートアップのショートカットは install.ps1 と同じ'
    $approvedDefault = ((Get-Command Remove-AndonRegistry).ScriptBlock.Ast.Body.ParamBlock.Parameters |
            Where-Object { $_.Name.VariablePath.UserPath -eq 'StartupApprovedKey' }).DefaultValue.Value
    Assert-Equal $logonLayout.ApprovedKey $approvedDefault 'タスク マネージャーの記録は、アンインストールで消すのと同じキー'
    foreach ($fn in 'Set-LogonStartup', 'Get-LogonStartup', 'Test-LogonStartupDisabled') {
        $defaults = @((Get-Command $fn).ScriptBlock.Ast.Body.ParamBlock.Parameters | Where-Object { $_.DefaultValue })
        Assert-Equal $defaults.Count 0 "$fn は場所の既定を持たない（テストが本物のスタートアップとレジストリに触れない）"
    }

    # Checks in places for the tests, not in the real Startup folder and key
    $menuLnk = Join-Path $installTmp 'menu\andon.lnk'
    $startLnk = Join-Path $installTmp 'startup\andon.lnk'
    $logonKey = 'HKCU:\Software\andon-test-' + [guid]::NewGuid().ToString('N')
    $disabled = [byte[]](3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    $enabled = [byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    try {
        New-AndonShortcut -Path $menuLnk -Launch (Get-AndonLaunch -InstallDir $dst -ExtraArguments '-ScanMs 500')
        Assert-True (Test-LogonStartupAvailable -ScriptDir $dst -InstallDir $dst -StartMenu $menuLnk) 'インストール先の andon なら出す'
        Assert-True (Test-LogonStartupAvailable -ScriptDir ($dst + '\') -InstallDir $dst.ToUpperInvariant() -StartMenu $menuLnk) '末尾の区切りと大文字小文字は問わない'
        Assert-Equal (Test-LogonStartupAvailable -ScriptDir $src -InstallDir $dst -StartMenu $menuLnk) $false 'clone など、インストール先でない andon では出さない'
        Assert-Equal (Test-LogonStartupAvailable -ScriptDir $dst -InstallDir $dst -StartMenu (Join-Path $installTmp 'menu\none.lnk')) $false 'スタートメニューのショートカットがなければ出さない'
        Assert-Equal (Test-LogonStartupAvailable -ScriptDir $dst -InstallDir $dst -StartMenu $other) $false 'スタートメニューのショートカットが andon を起動しなければ出さない'

        Assert-Equal (Get-LogonStartup -Startup $startLnk -ApprovedKey $logonKey) $false 'ショートカットがなければ、チェックしない'
        Set-LogonStartup -Enabled $true -StartMenu $menuLnk -Startup $startLnk -ApprovedKey $logonKey
        Assert-Equal (Get-ShortcutArguments -Path $startLnk) (Get-ShortcutArguments -Path $menuLnk) '入れると、スタートメニューのショートカットを写す（末尾の引数も揃う）'
        Assert-True (Get-LogonStartup -Startup $startLnk -ApprovedKey $logonKey) '入れたら、チェックする'

        New-Item -Path $logonKey -Force | Out-Null
        New-ItemProperty -LiteralPath $logonKey -Name 'andon.lnk' -PropertyType Binary -Value $disabled -Force | Out-Null
        New-ItemProperty -LiteralPath $logonKey -Name 'other.lnk' -PropertyType Binary -Value $disabled -Force | Out-Null
        Assert-Equal (Get-LogonStartup -Startup $startLnk -ApprovedKey $logonKey) $false 'タスク マネージャーで無効にしてあれば、チェックしない'
        Set-LogonStartup -Enabled $true -StartMenu $menuLnk -Startup $startLnk -ApprovedKey $logonKey
        Assert-True (Get-LogonStartup -Startup $startLnk -ApprovedKey $logonKey) '入れ直すと、無効の記録を消して有効に戻す'
        Assert-Equal ((Get-Item -LiteralPath $logonKey).GetValueNames() -join ',') 'other.lnk' 'ほかのショートカットの記録は消さない'

        New-ItemProperty -LiteralPath $logonKey -Name 'andon.lnk' -PropertyType Binary -Value $enabled -Force | Out-Null
        Set-LogonStartup -Enabled $false -StartMenu $menuLnk -Startup $startLnk -ApprovedKey $logonKey
        Assert-Equal (Test-Path -LiteralPath $startLnk) $false '外すと、ショートカットを消す'
        Assert-Equal ((Get-Item -LiteralPath $logonKey).GetValueNames() -join ',') 'other.lnk' '外すと、有効・無効の記録も消す'
        Assert-Equal (Get-LogonStartup -Startup $startLnk -ApprovedKey $logonKey) $false '外したら、チェックしない'
        Set-LogonStartup -Enabled $false -StartMenu $menuLnk -Startup $startLnk -ApprovedKey $logonKey
        Assert-Equal (Test-Path -LiteralPath $startLnk) $false 'ないときに外しても失敗しない'

        # Windows keeps the record after the shortcut is deleted. Even if an old record says disabled, turning it on must enable it
        New-ItemProperty -LiteralPath $logonKey -Name 'andon.lnk' -PropertyType Binary -Value $disabled -Force | Out-Null
        Set-LogonStartup -Enabled $true -StartMenu $menuLnk -Startup $startLnk -ApprovedKey $logonKey
        Assert-True (Get-LogonStartup -Startup $startLnk -ApprovedKey $logonKey) 'ショートカットを作るとき、残っていた無効の記録を消す'

        # A shortcut with the same name that does not start andon does not count as andon's
        Remove-Item -LiteralPath $startLnk -Force
        Copy-Item -LiteralPath $other -Destination $startLnk
        New-ItemProperty -LiteralPath $logonKey -Name 'andon.lnk' -PropertyType Binary -Value $disabled -Force | Out-Null
        Assert-Equal (Get-LogonStartup -Startup $startLnk -ApprovedKey $logonKey) $false 'andon を起動しない andon.lnk なら、チェックしない'
        Set-LogonStartup -Enabled $false -StartMenu $menuLnk -Startup $startLnk -ApprovedKey $logonKey
        Assert-True (Test-Path -LiteralPath $startLnk) '外しても、andon を起動しない andon.lnk は消さない'
        Assert-True ((Get-Item -LiteralPath $logonKey).GetValueNames() -contains 'andon.lnk') '外しても、andon を起動しない andon.lnk の記録には触れない'

        Remove-Item -LiteralPath $startLnk -Force
        Assert-Throws { Set-LogonStartup -Enabled $true -StartMenu (Join-Path $installTmp 'menu\none.lnk') -Startup $startLnk -ApprovedKey $logonKey } 'スタートメニューのショートカットがなければ、入れられない（例外にする）'
        Assert-Equal (Test-Path -LiteralPath $startLnk) $false '入れられなかったときは、何も作らない'

        # Throws if the file cannot be changed (so that andon can show a message). Called with the setting that does not stop on errors (Continue), as in the GUI part of andon
        $logonEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            Copy-Item -LiteralPath $other -Destination $startLnk
            $held = New-Object IO.FileStream($startLnk, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
            try { Assert-Throws { Set-LogonStartup -Enabled $true -StartMenu $menuLnk -Startup $startLnk -ApprovedKey $logonKey 2>$null } 'ショートカットを書けなければ例外にする' }
            finally { $held.Dispose() }
            Copy-Item -LiteralPath $menuLnk -Destination $startLnk -Force
            $held = New-Object IO.FileStream($startLnk, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
            try { Assert-Throws { Set-LogonStartup -Enabled $false -StartMenu $menuLnk -Startup $startLnk -ApprovedKey $logonKey 2>$null } 'ショートカットを消せなければ例外にする' }
            finally { $held.Dispose() }
        }
        finally { $ErrorActionPreference = $logonEap }
        $changes = @((Get-Command Set-LogonStartup).ScriptBlock.Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and
                    $n.GetCommandName() -match '^(New|Copy|Remove|Set|Move)-Item' }, $true))
        Assert-Equal "$($changes.Count)|$(@($changes | Where-Object { $_.Extent.Text -notmatch '-ErrorAction Stop' }).Count)" '4|0' '変える操作は、どれも失敗したら例外にする'
    }
    finally {
        if (Test-Path -LiteralPath $logonKey) { Remove-Item -LiteralPath $logonKey -Recurse -Force }
    }

    Write-Host '== install.ps1: 配る zip'
    foreach ($name in Get-AndonPayload) {
        # Before extracting the zip of an update, an older andon accepts only names of this form (Expand-UpdatePackage in andon.ps1)
        Assert-True ($name -match '^[A-Za-z0-9][A-Za-z0-9._-]*\z') "配るファイルの名前は英数字と . _ - だけ: $name"
    }
    Assert-True ($andonText.Contains('''^[A-Za-z0-9][A-Za-z0-9._-]*\z''')) 'andon.ps1 が zip の項目の名前を確かめる形は、上と同じ'
    $cmdBytes = [IO.File]::ReadAllBytes((Join-Path $root 'install.cmd'))
    $cmdText = [Text.Encoding]::ASCII.GetString($cmdBytes)
    Assert-Equal @($cmdBytes | Where-Object { $_ -ge 0x80 }).Count 0 'install.cmd は ASCII だけ（cmd.exe はコンソールのコード ページで読む）'
    Assert-True (-not [regex]::IsMatch($cmdText, "(?<!`r)`n")) 'install.cmd の改行は CRLF（LF だけだと goto の飛び先を読み違える）'
    Assert-True ($cmdText.Contains('set "ANDON_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"')) 'install.cmd は Windows PowerShell 5.1 を絶対パスで起動する'
    Assert-True ($cmdText.Contains('if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "ANDON_PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"')) 'install.cmd は、32 ビットの cmd.exe で動いたときは、64 ビットの PowerShell（Sysnative）を起動する'
    Assert-True ($cmdText.Contains('"%ANDON_PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"')) 'install.cmd は、隣の install.ps1 を引用符で囲んで渡す'
    Assert-Equal ([regex]::IsMatch($cmdText, '(?im)^\s*(rem|::).*%')) $false 'install.cmd の注釈に % を書かない（rem の行も % を展開する）'
    $readmeTxt = Get-Content -LiteralPath (Join-Path $root 'README.txt') -Raw -Encoding UTF8
    Assert-True ($readmeTxt.IndexOf('Install and update') -ge 0 -and $readmeTxt.IndexOf('Install and update') -lt $readmeTxt.IndexOf('インストール・アップデート')) 'README.txt は、英語、日本語の順'
    Assert-Equal ([regex]::IsMatch($readmeTxt, '入れ|入る|入り')) $false 'README.txt は「入れる」ではなく「インストール」「アップデート」と書く'
    $removeCalls = @([regex]::Matches((Get-Content -LiteralPath $PSCommandPath -Raw -Encoding UTF8), '(?m)^(?!\s*#).*\bRemove-AndonRegistry\s+-.*$') | ForEach-Object { $_.Value })
    # Get the arguments for places from the definition of the function (so that nothing is missed if an argument is added and this is forgotten)
    $removeParams = @((Get-Command Remove-AndonRegistry).ScriptBlock.Ast.Body.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
    Assert-True ($removeParams.Count -ge 5) 'Remove-AndonRegistry の場所の引数を読めた'
    foreach ($param in $removeParams) {
        Assert-True ($removeCalls.Count -gt 0 -and @($removeCalls | Where-Object { $_ -notmatch ('-' + $param + '\s') }).Count -eq 0) "テストは Remove-AndonRegistry に必ず -$param を渡す（本物の登録や設定を消さない）"
    }
    # Makes a zip from the files of the repository, as the release workflow does
    $zip = New-AndonPackage -SourceDir $root -OutDir (Join-Path $installTmp 'out') -Version $script:AndonVersion
    Assert-Equal (Split-Path -Leaf $zip) "andon-$($script:AndonVersion).zip" 'zip の名前は andon-<版>.zip'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        $entries = @($archive.Entries | ForEach-Object { $_.FullName } | Sort-Object)
        Assert-Equal ($entries -join ',') ((Get-AndonPayload | Sort-Object) -join ',') 'zip の直下に、配るファイルだけを入れる'
        $entry = $archive.GetEntry('andon.ps1')
        $stream = $entry.Open()
        try {
            $buffer = New-Object IO.MemoryStream
            $stream.CopyTo($buffer)
            $zipped = $buffer.ToArray()
        }
        finally { $stream.Dispose() }
        $original = [IO.File]::ReadAllBytes((Join-Path $root 'andon.ps1'))
        Assert-True ([Convert]::ToBase64String($zipped) -ceq [Convert]::ToBase64String($original)) 'zip の andon.ps1 はリポジトリのものと同じ（BOM と CRLF を保つ）'
    }
    finally { $archive.Dispose() }
    Assert-Equal (Split-Path -Leaf (New-AndonPackage -SourceDir $root -OutDir (Join-Path $installTmp 'out') -Version $script:AndonVersion)) "andon-$($script:AndonVersion).zip" '同じ版の zip があれば作り直す'
    Assert-Throws { New-AndonPackage -SourceDir $root -OutDir (Join-Path $installTmp 'out') -Version 'v0.1' } '版の形が違えば例外にする'
    $partial = Join-Path $installTmp 'partial'
    New-Item -ItemType Directory -Path $partial -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $root 'andon.ps1') -Destination $partial
    Assert-Throws { New-AndonPackage -SourceDir $partial -OutDir (Join-Path $installTmp 'out') -Version $script:AndonVersion } '配るファイルが欠けていれば例外にする（欠けた zip を配らない）'

    Write-Host '== 更新の確認: 確かめるか（Test-UpdateCheckEnabled）'
    $plain = Join-Path $installTmp 'plain'
    $cloned = Join-Path $installTmp 'cloned'
    $worktree = Join-Path $installTmp 'worktree'
    foreach ($d in @($plain, (Join-Path $cloned '.git'), $worktree)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    [IO.File]::WriteAllText((Join-Path $worktree '.git'), 'gitdir: C:/work/repo/.git/worktrees/x')
    Assert-True (Test-UpdateCheckEnabled -ScriptDir $plain -Disabled $false) 'インストールした andon は確かめる'
    Assert-Equal (Test-UpdateCheckEnabled -ScriptDir $plain -Disabled $true) $false '-NoUpdateCheck を付けたら確かめない'
    Assert-Equal (Test-UpdateCheckEnabled -ScriptDir $cloned -Disabled $false) $false 'andon.ps1 の隣に .git があれば（clone で開発しているとき）確かめない'
    Assert-Equal (Test-UpdateCheckEnabled -ScriptDir $worktree -Disabled $false) $false 'worktree（.git がファイル）でも確かめない'
    Assert-Equal (Test-UpdateCheckEnabled -ScriptDir '' -Disabled $false) $false 'andon.ps1 の場所が分からなければ確かめない'

    Write-Host '== 更新の確認: 展開するフォルダ（New-UpdateWorkDir）'
    $tempRoot = Join-Path $installTmp 'temp'
    foreach ($d in @('andon-update-0.1.0-old\sub', 'other')) { New-Item -ItemType Directory -Path (Join-Path $tempRoot $d) -Force | Out-Null }
    $work = New-UpdateWorkDir -Version '0.2.0' -TempDir $tempRoot
    Assert-True (Test-Path -LiteralPath $work -PathType Container) '展開するフォルダを作る'
    Assert-True ((Split-Path -Leaf $work) -like 'andon-update-0.2.0-*') 'フォルダの名前に版を入れる'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $tempRoot 'andon-update-0.1.0-old')) $false '前の更新で残ったフォルダを消す'
    Assert-True (Test-Path -LiteralPath (Join-Path $tempRoot 'other')) 'ほかのフォルダは消さない'

    Write-Host '== 更新の確認: 落とした zip を確かめて展開する（Expand-UpdatePackage）'
    function Get-TestSha256 {
        param([byte[]]$Bytes)
        $h = [Security.Cryptography.SHA256]::Create()
        try { return -join ($h.ComputeHash($Bytes) | ForEach-Object { $_.ToString('x2') }) }
        finally { $h.Dispose() }
    }
    function New-TestZip {
        <# Makes a zip in memory from names and contents. The names are used as they are (so items with folders or paths are possible too) #>
        param([System.Collections.IDictionary]$Files)
        Add-Type -AssemblyName System.IO.Compression
        $ms = New-Object IO.MemoryStream
        $archive = New-Object IO.Compression.ZipArchive($ms, [IO.Compression.ZipArchiveMode]::Create, $true)
        try {
            foreach ($name in $Files.Keys) {
                $writer = New-Object IO.StreamWriter($archive.CreateEntry($name).Open())
                try { $writer.Write([string]$Files[$name]) } finally { $writer.Dispose() }
            }
        }
        finally { $archive.Dispose() }
        return , $ms.ToArray()
    }
    # The zip made as in the release workflow (see the zip to distribute above)
    $released = [IO.File]::ReadAllBytes($zip)
    $installer = Expand-UpdatePackage -Bytes $released -Sha256 (Get-TestSha256 $released).ToUpperInvariant() -WorkDir (Join-Path $work 'released')
    Assert-PathEqual $installer (Join-Path $work 'released\install.ps1') '展開した install.ps1 のパスを返す'
    Assert-Equal ((@(Get-ChildItem -LiteralPath (Join-Path $work 'released') -Name) | Sort-Object) -join ',') ((Get-AndonPayload | Sort-Object) -join ',') '配る zip を展開すると、配るファイルがそろう'
    Assert-True ([Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $work 'released\andon.ps1'))) -ceq [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $root 'andon.ps1')))) '展開した andon.ps1 は元と同じ（BOM と CRLF を保つ）'

    $more = New-TestZip ([ordered]@{ 'andon.ps1' = 'a'; 'install.ps1' = 'i'; 'new-file.txt' = 'n' })
    [void](Expand-UpdatePackage -Bytes $more -Sha256 (Get-TestSha256 $more) -WorkDir (Join-Path $work 'more'))
    Assert-True (Test-Path -LiteralPath (Join-Path $work 'more\new-file.txt')) '配るファイルを足した版の zip も展開できる'

    $plainZip = New-TestZip ([ordered]@{ 'andon.ps1' = 'a'; 'install.ps1' = 'i' })
    Assert-Throws { Expand-UpdatePackage -Bytes $plainZip -Sha256 ('0' * 64) -WorkDir (Join-Path $work 'x1') } 'sha256 が Release の値と違えば例外にする'
    Assert-Throws { Expand-UpdatePackage -Bytes $plainZip -Sha256 '' -WorkDir (Join-Path $work 'x2') } 'sha256 が分からなければ例外にする'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $work 'x1')) $false 'sha256 が違えば何も展開しない'
    Assert-Throws { Expand-UpdatePackage -Bytes $plainZip -Sha256 (Get-TestSha256 $plainZip) -WorkDir (Join-Path $work 'x3') -MaxBytes 10 } '大きすぎる zip は例外にする'
    $notZip = [Text.Encoding]::UTF8.GetBytes('not a zip')
    Assert-Throws { Expand-UpdatePackage -Bytes $notZip -Sha256 (Get-TestSha256 $notZip) -WorkDir (Join-Path $work 'x4') } 'zip でなければ例外にする'
    Assert-Throws { Expand-UpdatePackage -Bytes ([byte[]]@()) -Sha256 ('0' * 64) -WorkDir (Join-Path $work 'x5') } '空なら例外にする'
    # A hashtable literal does not distinguish case, so a zip with the same name twice is made separately
    $sameName = New-Object System.Collections.Specialized.OrderedDictionary ([StringComparer]::Ordinal)
    $sameName['andon.ps1'] = 'a'; $sameName['install.ps1'] = 'i'; $sameName['ANDON.PS1'] = 'b'
    $cases = [ordered]@{
        'install.ps1 がなければ例外にする'                        = [ordered]@{ 'andon.ps1' = 'a' }
        'andon.ps1 がなければ例外にする'                          = [ordered]@{ 'install.ps1' = 'i' }
        'フォルダの中の項目は例外にする'                          = [ordered]@{ 'andon.ps1' = 'a'; 'install.ps1' = 'i'; 'sub/x.txt' = 'x' }
        '上のフォルダに書かせる項目（..）は例外にする'            = [ordered]@{ 'andon.ps1' = 'a'; 'install.ps1' = 'i'; '../evil.ps1' = 'x' }
        '\ で区切った項目は例外にする'                            = [ordered]@{ 'andon.ps1' = 'a'; 'install.ps1' = 'i'; '..\evil.ps1' = 'x' }
        'フォルダの項目は例外にする'                              = [ordered]@{ 'andon.ps1' = 'a'; 'install.ps1' = 'i'; 'docs/' = '' }
        '大文字小文字だけが違う同じ名前の項目は例外にする'        = $sameName
    }
    $n = 0
    foreach ($case in $cases.Keys) {
        $n++
        $bytes = New-TestZip $cases[$case]
        Assert-Throws { Expand-UpdatePackage -Bytes $bytes -Sha256 (Get-TestSha256 $bytes) -WorkDir (Join-Path $work "case$n") } $case
    }
    Assert-Equal (Test-Path -LiteralPath (Join-Path $work 'evil.ps1')) $false '上のフォルダには何も書かない'

    Write-Host '== 更新の確認: 起動するコマンドを実際に動かす'
    # Puts a fake install.ps1 with a selectable exit code into a folder with spaces, and with ' and U+2019, which both count as single quotes
    $fakeDir = Join-Path $installTmp ("o'neil " + [char]0x2019 + 'dir')
    New-Item -ItemType Directory -Path $fakeDir -Force | Out-Null
    $fakeInstaller = Join-Path $fakeDir 'install.ps1'
    [IO.File]::WriteAllText($fakeInstaller, "[IO.File]::WriteAllText((Join-Path `$PSScriptRoot 'ran.txt'), [string]`$args.Count)`r`nexit [int]`$env:ANDON_TEST_EXIT`r`n", (New-Object Text.UTF8Encoding($true)))
    $savedExit = $env:ANDON_TEST_EXIT
    try {
        foreach ($code in @(0, 4)) {
            Remove-Item -LiteralPath (Join-Path $fakeDir 'ran.txt') -ErrorAction SilentlyContinue
            $env:ANDON_TEST_EXIT = [string]$code
            $c = Get-UpdateCommand -InstallScript $fakeInstaller
            $psi = New-Object Diagnostics.ProcessStartInfo $c.FilePath, $c.Arguments
            $psi.UseShellExecute = $false
            $psi.CreateNoWindow = $true
            # After a failure, it waits for the Enter key, so close the input to let it go on
            $psi.RedirectStandardInput = $true
            # Without redirecting the output, PowerShell writes its progress as XML, which would mix with the output of the tests
            $psi.RedirectStandardOutput = $true
            $psi.RedirectStandardError = $true
            $proc = [Diagnostics.Process]::Start($psi)
            try {
                $proc.StandardInput.Close()
                [void]$proc.StandardOutput.ReadToEndAsync()
                [void]$proc.StandardError.ReadToEndAsync()
                $exited = $proc.WaitForExit(30000)
                if (-not $exited) { $proc.Kill() }
                Assert-True $exited "終了コード $code の install.ps1 のあと、コンソールは閉じる"
                Assert-Equal $proc.ExitCode $code "install.ps1 の終了コード $code を返す"
            }
            finally { $proc.Dispose() }
            Assert-Equal ([IO.File]::ReadAllText((Join-Path $fakeDir 'ran.txt'))) '0' "引用符を含むパスの install.ps1 を、引数なしで実行する（終了コード $code）"
        }
    }
    finally { $env:ANDON_TEST_EXIT = $savedExit }

    function Start-TestProcess {
        <# Starts a process without a window, with its input and output connected. The input stays open, so Read-Host of PowerShell waits.
           With a pipe as input, whether pause of cmd.exe waits depends on what started it (from Windows PowerShell 5.1 it returns without waiting,
           and from PowerShell 7 it waits). After a double-click, the input is a console, so it waits.
           So for pause, this waits a little, sends Enter, and checks whether the output has the end of the message of pause (" . . .", ASCII in both Japanese and English) #>
        param([string]$FilePath, [string]$Arguments = '', [hashtable]$Environment = @{})
        $psi = New-Object Diagnostics.ProcessStartInfo $FilePath, $Arguments
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        foreach ($k in $Environment.Keys) { $psi.EnvironmentVariables[$k] = [string]$Environment[$k] }
        $proc = [Diagnostics.Process]::Start($psi)
        return [pscustomobject]@{
            Process = $proc
            Output  = $proc.StandardOutput.ReadToEndAsync()
            Error   = $proc.StandardError.ReadToEndAsync()
        }
    }
    function Stop-TestProcess {
        <# Sends Enter, closes the input, and waits until the process ends. Stops it if it does not. Returns whether it ended #>
        param($Started)
        try { $Started.Process.StandardInput.WriteLine(); $Started.Process.StandardInput.Close() } catch { }
        $exited = $Started.Process.WaitForExit(30000)
        if (-not $exited) { try { $Started.Process.Kill() } catch { } }
        return $exited
    }
    function Get-TestOutput {
        param($Started)
        if (-not $Started.Output.Wait(5000)) { return '' }
        return [string]$Started.Output.Result
    }

    Write-Host '== install.cmd: ダブルクリックの入口を実際に動かす'
    # Makes a fake install.ps1. When it runs, it writes the number of its arguments to ran.txt and exits with the exit code in ANDON_TEST_EXIT.
    # The name of the folder has characters that are special to cmd.exe, and characters whose second byte is \ in Shift-JIS (U+8868, U+30BD, U+80FD)
    $cmdSource = Join-Path $root 'install.cmd'
    $fakeScript = "[IO.File]::WriteAllText((Join-Path `$PSScriptRoot 'ran.txt'), [string]`$args.Count)`r`nexit [int]`$env:ANDON_TEST_EXIT`r`n"
    $cmdDirs = @('a b', 'a&b', '100%', 'andon-0.2.0 (1)', ([string][char]0x8868 + [char]0x30BD + [char]0x80FD),
        ("all a&b 100% (1) ^ ! o'neil ;,= " + [char]0x8868 + [char]0x30BD + [char]0x80FD))
    $n = 0
    foreach ($dirName in $cmdDirs) {
        $n++
        $dir = Join-Path $installTmp "cmd$n\$dirName"
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        Copy-Item -LiteralPath $cmdSource -Destination $dir
        [IO.File]::WriteAllText((Join-Path $dir 'install.ps1'), $fakeScript, (New-Object Text.UTF8Encoding($true)))
        $t = Start-TestProcess -FilePath (Join-Path $dir 'install.cmd') -Environment @{ ANDON_TEST_EXIT = '0' }
        try {
            $before = $t.Process.WaitForExit(30000)
            $exited = Stop-TestProcess $t
            Assert-True ($before -and $exited) "成功したら閉じる: $dirName"
            if ($exited) { Assert-Equal $t.Process.ExitCode 0 "成功したら終了コード 0: $dirName" }
            Assert-Equal ((Get-TestOutput $t).Contains(' . . .')) $false "成功したらキーを待たない（pause を通らない）: $dirName"
        }
        finally { $t.Process.Dispose() }
        $ran = Join-Path $dir 'ran.txt'
        Assert-True (Test-Path -LiteralPath $ran) "隣の install.ps1 を実行する: $dirName"
        if (Test-Path -LiteralPath $ran) { Assert-Equal ([IO.File]::ReadAllText($ran)) '0' "install.ps1 に引数を渡さない: $dirName" }
    }

    # After a failure: runs install.ps1, and then waits for a key with pause
    $dir = Join-Path $installTmp "cmd$n\$($cmdDirs[-1])"
    Remove-Item -LiteralPath (Join-Path $dir 'ran.txt') -ErrorAction SilentlyContinue
    $t = Start-TestProcess -FilePath (Join-Path $dir 'install.cmd') -Environment @{ ANDON_TEST_EXIT = '4' }
    try {
        $deadline = (Get-Date).AddSeconds(30)
        while (-not (Test-Path -LiteralPath (Join-Path $dir 'ran.txt')) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 100 }
        [void]$t.Process.WaitForExit(2000)
        Assert-True (Stop-TestProcess $t) 'install.ps1 が失敗したときも、キーを押せば閉じる'
        Assert-True (Test-Path -LiteralPath (Join-Path $dir 'ran.txt')) '失敗する install.ps1 も実行する'
        Assert-True ((Get-TestOutput $t).Contains(' . . .')) 'install.ps1 が失敗したら、pause でキーを待つ'
        Assert-Equal $t.Process.ExitCode 1 'install.ps1 が失敗したら終了コード 1'
    }
    finally { $t.Process.Dispose() }

    # When an app that opens zip files extracts only the opened install.cmd and runs it (there is no install.ps1 next to it).
    # File Explorer extracts everything before running a file in a zip, so it does not get into this situation
    $alone = Join-Path $installTmp 'cmd-alone'
    New-Item -ItemType Directory -Path $alone -Force | Out-Null
    Copy-Item -LiteralPath $cmdSource -Destination $alone
    $t = Start-TestProcess -FilePath (Join-Path $alone 'install.cmd')
    try {
        [void]$t.Process.WaitForExit(3000)
        Assert-True (Stop-TestProcess $t) 'install.ps1 がないときも、キーを押せば閉じる'
        $aloneOutput = Get-TestOutput $t
        Assert-True ($aloneOutput.Contains('install.ps1 was not found') -and $aloneOutput.Contains('Extract All')) '隣に install.ps1 がなければ、zip を展開するよう伝える'
        Assert-True ($aloneOutput.Contains(' . . .')) '隣に install.ps1 がなければ、pause でキーを待つ'
        Assert-Equal $t.Process.ExitCode 1 '隣に install.ps1 がなければ終了コード 1'
    }
    finally { $t.Process.Dispose() }

    # Opened from a 32-bit program (such as an archiver), it runs in the 32-bit cmd.exe. The 32-bit PowerShell cannot see
    # System32\conhost.exe and cannot install andon, so install.ps1 must run in the 64-bit PowerShell in this case too
    $wowCmd = Join-Path $env:SystemRoot 'SysWOW64\cmd.exe'
    if (-not [Environment]::Is64BitOperatingSystem -or -not (Test-Path -LiteralPath $wowCmd)) {
        Write-Host '[SKIP] 64 ビットの Windows でないので、32 ビットの cmd.exe から開く場合を確かめられない'
    }
    else {
        $wowDir = Join-Path $installTmp 'cmd-wow64\a b&c'
        New-Item -ItemType Directory -Path $wowDir -Force | Out-Null
        Copy-Item -LiteralPath $cmdSource -Destination $wowDir
        [IO.File]::WriteAllText((Join-Path $wowDir 'install.ps1'), "[IO.File]::WriteAllText((Join-Path `$PSScriptRoot 'ran.txt'), [string][Environment]::Is64BitProcess)`r`nexit 0`r`n", (New-Object Text.UTF8Encoding($true)))
        $t = Start-TestProcess -FilePath $wowCmd -Arguments ('/c ""' + (Join-Path $wowDir 'install.cmd') + '""')
        try {
            $before = $t.Process.WaitForExit(30000)
            Assert-True ($before -and (Stop-TestProcess $t)) '32 ビットの cmd.exe から開いても、成功したら閉じる'
            if ($before) { Assert-Equal $t.Process.ExitCode 0 '32 ビットの cmd.exe から開いても、成功したら終了コード 0' }
        }
        finally { $t.Process.Dispose() }
        $ran = Join-Path $wowDir 'ran.txt'
        $ranText = ''
        if (Test-Path -LiteralPath $ran) { $ranText = [IO.File]::ReadAllText($ran) }
        Assert-Equal $ranText 'True' '32 ビットの cmd.exe から開いても、install.ps1 は 64 ビットの PowerShell で動く'
    }

    Write-Host '== install.ps1: -PauseOnError'
    # Runs in a folder with only a copy of install.ps1. There is no andon.ps1 next to it, so it fails and ends before touching the real places.
    # To be safe, the installation folder (%LOCALAPPDATA%) also points to a folder for the tests
    $lonely = Join-Path $installTmp 'lonely'
    New-Item -ItemType Directory -Path (Join-Path $lonely 'localappdata') -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $root 'install.ps1') -Destination $lonely
    Copy-Item -LiteralPath (Join-Path $root 'andon-text.ps1') -Destination $lonely
    $ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $lonelyArgs = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f (Join-Path $lonely 'install.ps1')
    $lonelyEnv = @{ LOCALAPPDATA = (Join-Path $lonely 'localappdata') }
    $t = Start-TestProcess -FilePath $ps51 -Arguments $lonelyArgs -Environment $lonelyEnv
    try {
        $before = $t.Process.WaitForExit(30000)
        Assert-True ($before -and (Stop-TestProcess $t)) '-PauseOnError がなければ、失敗してもキーを待たずに閉じる'
        if ($before) { Assert-Equal $t.Process.ExitCode 1 '失敗したら終了コード 1' }
    }
    finally { $t.Process.Dispose() }
    # Without andon-text.ps1 too, the reason must be a sentence, not a key such as install.runAsFile. With a broken one, the error is shown as well
    $lonelyText = Join-Path $lonely 'andon-text.ps1'
    foreach ($broken in $false, $true) {
        Remove-Item -LiteralPath $lonelyText -Force -ErrorAction SilentlyContinue
        if ($broken) { [IO.File]::WriteAllText($lonelyText, "throw 'cannot be read here'") }
        $t = Start-TestProcess -FilePath $ps51 -Arguments $lonelyArgs -Environment $lonelyEnv
        try {
            $ended = $t.Process.WaitForExit(30000)
            $said = if ($ended -and (Stop-TestProcess $t)) { Get-TestOutput $t } else { '' }
            Assert-Equal "$($said.Contains('andon-text.ps1 was not found next to install.ps1'))|$($said -cmatch 'install\.[a-z]+[A-Z]')|$($said.Contains('cannot be read here'))" "True|False|$broken" "Installing without the texts gives the reason (unreadable file: $broken)"
        }
        finally { $t.Process.Dispose() }
    }
    Copy-Item -LiteralPath (Join-Path $root 'andon-text.ps1') -Destination $lonely -Force
    # Read-Host of PowerShell waits for a line even if the input is a pipe
    $t = Start-TestProcess -FilePath $ps51 -Arguments ($lonelyArgs + ' -PauseOnError') -Environment $lonelyEnv
    try {
        Assert-Equal $t.Process.WaitForExit(8000) $false '-PauseOnError を付けたら、失敗したときに Enter キーを待つ'
        Assert-True (Stop-TestProcess $t) 'Enter キーを押せば閉じる'
        Assert-Equal $t.Process.ExitCode 1 '-PauseOnError を付けても、失敗したら終了コード 1'
    }
    finally { $t.Process.Dispose() }

    Write-Host '== install.ps1: 32 ビットの PowerShell'
    # The 32-bit PowerShell of 64-bit Windows cannot see System32\conhost.exe, so it gives the reason and ends.
    # As above, runs in a folder without andon.ps1 (even if the check does not work, it fails and ends before touching the real places)
    $ps32 = Join-Path $env:SystemRoot 'SysWOW64\WindowsPowerShell\v1.0\powershell.exe'
    if (-not [Environment]::Is64BitOperatingSystem -or -not (Test-Path -LiteralPath $ps32)) {
        Write-Host '[SKIP] 64 ビットの Windows でないので、32 ビットの PowerShell の場合を確かめられない'
    }
    else {
        $t = Start-TestProcess -FilePath $ps32 -Arguments $lonelyArgs -Environment $lonelyEnv
        try {
            $before = $t.Process.WaitForExit(30000)
            Assert-True ($before -and (Stop-TestProcess $t)) '32 ビットの PowerShell なら、キーを待たずに閉じる'
            if ($before) { Assert-Equal $t.Process.ExitCode 1 '32 ビットの PowerShell なら、終了コード 1' }
            Assert-True ((Get-TestOutput $t) -match 'SysWOW64') '32 ビットの PowerShell なら、その場所を示して、インストールできない理由を出す'
        }
        finally { $t.Process.Dispose() }
    }
}
finally {
    if (Test-Path -LiteralPath $installTmp) { Remove-Item -LiteralPath $installTmp -Recurse -Force }
}

# ---------------------------------------------------------------------------
Write-Host '== Format-Elapsed'
Assert-Equal (Format-Elapsed ([TimeSpan]::FromSeconds(42))) '42秒' '1 分未満'
Assert-Equal (Format-Elapsed ([TimeSpan]::FromSeconds(125))) '2分' '1 時間未満'
Assert-Equal (Format-Elapsed ([TimeSpan]::FromSeconds(3725))) '1時間2分' '1 時間以上'

# ---------------------------------------------------------------------------
Write-Host '== Test-PathUnder'
Assert-Equal (Test-PathUnder -Path 'C:\a\app' -Root 'C:\a\app') $true '同じパス'
Assert-Equal (Test-PathUnder -Path 'C:\a\app\src' -Root 'C:\a\app') $true '配下のパス'
Assert-Equal (Test-PathUnder -Path 'C:\A\App' -Root 'c:\a\app\') $true '大文字小文字と末尾の区切りを無視する'
Assert-Equal (Test-PathUnder -Path 'C:\a\app-extra' -Root 'C:\a\app') $false '名前が前方一致するだけの別フォルダは含めない'

# ---------------------------------------------------------------------------
$tmp = [IO.Path]::GetFullPath((Join-Path ([IO.Path]::GetTempPath()) ('andon-test-' + [guid]::NewGuid().ToString('N'))))
try {
    Write-Host '== Get-SessionSignature'
    $sessions = Join-Path $tmp 'sessions'
    New-Item -ItemType Directory -Path $sessions -Force | Out-Null
    $jsonFile = Join-Path $sessions '100.json'
    [IO.File]::WriteAllText($jsonFile, '{}')
    [IO.File]::WriteAllText((Join-Path $sessions '100.0123abcd.key'), 'x')
    $sig1 = Get-SessionSignature -Path $sessions
    Assert-True ($sig1 -like '100.json:*') '*.json の名前と更新時刻を使う'
    Assert-True ($sig1 -notmatch '\.key') '*.key は対象にしない'
    [IO.File]::SetLastWriteTimeUtc($jsonFile, [datetime]::UtcNow.AddMinutes(1))
    Assert-True ((Get-SessionSignature -Path $sessions) -ne $sig1) '更新時刻が変わると署名も変わる'
    Assert-Equal (Get-SessionSignature -Path (Join-Path $tmp 'missing')) '' 'ディレクトリがなければ空'

    Write-Host '== Get-SessionFileStatus / Update-SessionState の shell（D-167〜D-169）'
    $utf8 = New-Object Text.UTF8Encoding($false)
    [IO.File]::WriteAllText((Join-Path $sessions '201.json'), '{"pid":201,"name":"セッション","status":"shell","updatedAt":1}', $utf8)
    [IO.File]::WriteAllText((Join-Path $sessions '202.json'), '{"pid":202,"status":"busy"}', $utf8)
    [IO.File]::WriteAllText((Join-Path $sessions '203.json'), '{"pid":203,"status":', $utf8)
    [IO.File]::WriteAllText((Join-Path $sessions '204.json'), '{"pid":204,"status":"Shell"}', $utf8)
    [IO.File]::WriteAllText((Join-Path $sessions '205.json'), '{"pid":205}', $utf8)
    [IO.File]::WriteAllText((Join-Path $sessions '206.json'), ('{"pid":206,"status":"shell","pad":"' + ('x' * 300000) + '"}'), $utf8)
    [IO.File]::WriteAllText((Join-Path $sessions '207.json'), '{"pid":207,"status":["shell"]}', $utf8)
    # Puts a readable record where it would be read if the form of the PID were not checked
    [IO.File]::WriteAllText((Join-Path $sessions '100.0123abcd.json'), '{"status":"shell"}', $utf8)
    [IO.File]::WriteAllText((Join-Path $tmp '201.json'), '{"status":"shell"}', $utf8)
    Assert-Equal (Get-SessionFileStatus -Path $sessions -ProcessId '201') 'shell' '記録の status を読む'
    Assert-Equal (Get-SessionFileStatus -Path $sessions -ProcessId '202') 'busy' 'shell 以外の値もそのまま返す'
    Assert-Equal (Get-SessionFileStatus -Path $sessions -ProcessId '203') $null '壊れた記録は $null'
    Assert-Equal (Get-SessionFileStatus -Path $sessions -ProcessId '205') $null 'status がなければ $null'
    Assert-Equal (Get-SessionFileStatus -Path $sessions -ProcessId '206') $null '大きすぎる記録は読まない'
    Assert-Equal (Get-SessionFileStatus -Path $sessions -ProcessId '207') $null 'status が文字列でなければ $null'
    Assert-Equal (Get-SessionFileStatus -Path $sessions -ProcessId '299') $null '記録がなければ $null'
    Assert-Equal (Get-SessionFileStatus -Path (Join-Path $tmp 'missing') -ProcessId '201') $null 'フォルダがなければ $null'
    Assert-Equal (Get-SessionFileStatus -Path $sessions -ProcessId '100.0123abcd') $null 'PID の形でなければ読まない（*.key の名前を作らない）'
    Assert-Equal (Get-SessionFileStatus -Path $sessions -ProcessId '..\201') $null 'PID に区切りを含めない'
    Assert-Equal (Get-SessionFileStatus -Path '' -ProcessId '201') $null 'フォルダを渡さなければ読まない'

    $script:State = @{}
    $ts = [datetime]'2026-01-02T00:00:00'
    $null = Update-SessionState -Sessions @((New-Session 201 'busy')) -Now $ts
    Assert-Equal $script:State['201'].Status 'busy' 'sessions フォルダを渡さなければ、記録を読まない'
    $script:State = @{}
    $null = Update-SessionState -Sessions @((New-Session 201 'busy'), (New-Session 202 'busy'), (New-Session 203 'busy'), (New-Session 204 'busy'), (New-Session 299 'busy')) -Now $ts -SessionsDir $sessions
    Assert-Equal $script:State['201'].Status 'shell' '起動したとき: --json が busy で記録が shell なら shell'
    Assert-Equal $script:State['201'].Unread $false '起動したときの shell は確認済み（シェル実行中）'
    Assert-Equal $script:State['202'].Status 'busy' '記録も busy なら busy のまま'
    Assert-Equal $script:State['203'].Status 'busy' '記録が読めなければ busy のまま（フェイルソフト）'
    Assert-Equal $script:State['204'].Status 'busy' '記録の値がちょうど shell でなければ使わない'
    Assert-Equal $script:State['299'].Status 'busy' '記録がなければ busy のまま'

    $script:State = @{}
    $null = Update-SessionState -Sessions @((New-Session 201 'idle'), (New-Session 202 'busy')) -Now $ts -SessionsDir $sessions
    Assert-Equal $script:State['201'].Status 'idle' '--json が busy でなければ記録は使わない'
    [IO.File]::WriteAllText((Join-Path $sessions '202.json'), '{"pid":202,"status":"shell"}', $utf8)
    $alert = Update-SessionState -Sessions @((New-Session 201 'idle'), (New-Session 202 'busy')) -Now $ts.AddSeconds(5) -SessionsDir $sessions
    Assert-Equal $alert $true 'busy から shell は通知する（D-168）'
    Assert-Equal $script:State['202'].Status 'shell' 'busy から shell になる'
    Assert-Equal (Get-StatusLabel $script:State['202']) '完了' 'busy から shell になったものは完了'
    Assert-Equal $script:State['202'].AlertAt $ts.AddSeconds(5) 'shell になった時刻で通知する'
    Assert-Equal (Get-AlertNotice -Entries @($script:State.Values) -Now $ts.AddSeconds(5)).Title '完了 · s202' '通知の題は完了'
    [IO.File]::WriteAllText((Join-Path $sessions '202.json'), '{"pid":202,"status":"idle"}', $utf8)
    $alert = Update-SessionState -Sessions @((New-Session 201 'idle'), (New-Session 202 'idle')) -Now $ts.AddSeconds(10) -SessionsDir $sessions
    Assert-Equal $alert $false '未確認の shell から idle（裏のシェルが止まった）は通知しない'
    Assert-Equal $script:State['202'].Unread $true '未確認の shell から idle は、完了のまま'
    Assert-Equal $script:State['202'].Since $ts.AddSeconds(5) '未確認の完了の経過は、完了したときから数える'
    $null = Update-SessionState -Sessions @((New-Session 201 'idle'), (New-Session 202 'busy')) -Now $ts.AddSeconds(15) -SessionsDir $sessions
    [IO.File]::WriteAllText((Join-Path $sessions '202.json'), '{"pid":202,"status":"shell"}', $utf8)
    $null = Update-SessionState -Sessions @((New-Session 201 'idle'), (New-Session 202 'busy')) -Now $ts.AddSeconds(20) -SessionsDir $sessions
    $script:State['202'].Unread = $false   # Seen
    Assert-Equal (Get-StatusLabel $script:State['202']) 'シェル実行中' '確認したあとはシェル実行中'
    [IO.File]::WriteAllText((Join-Path $sessions '202.json'), '{"pid":202,"status":"idle"}', $utf8)
    $alert = Update-SessionState -Sessions @((New-Session 201 'idle'), (New-Session 202 'idle')) -Now $ts.AddSeconds(25) -SessionsDir $sessions
    Assert-Equal $alert $false '確認した shell から idle は通知しない'
    Assert-Equal (Get-StatusLabel $script:State['202']) '待機' '確認した shell から idle は待機'
    Assert-Equal $script:State['202'].Since $ts.AddSeconds(25) '確認した shell から idle は、待機になった時刻から数える'
    [IO.File]::WriteAllText((Join-Path $sessions '202.json'), '{"pid":202,"status":"shell"}', $utf8)
    $alert = Update-SessionState -Sessions @((New-Session 201 'idle'), (New-Session 202 'busy')) -Now $ts.AddSeconds(30) -SessionsDir $sessions
    Assert-Equal $alert $false '待機から shell（ターンの外で裏のシェルが動き出した）は通知しない'
    Assert-Equal (Get-StatusLabel $script:State['202']) 'シェル実行中' '確認した待機から shell はシェル実行中'
    $null = Update-SessionState -Sessions @((New-Session 201 'idle'), (New-Session 202 'waiting' 'permission prompt')) -Now $ts.AddSeconds(35) -SessionsDir $sessions
    $alert = Update-SessionState -Sessions @((New-Session 201 'idle'), (New-Session 202 'busy')) -Now $ts.AddSeconds(40) -SessionsDir $sessions
    Assert-Equal $alert $false 'waiting から shell（手元で拒否）は通知しない'
    Assert-Equal $script:State['202'].Unread $false 'waiting から shell は未読にしない'
    [IO.File]::WriteAllText((Join-Path $sessions '202.json'), '{"pid":202,"status":"busy"}', $utf8)
    $null = Update-SessionState -Sessions @((New-Session 201 'idle'), (New-Session 202 'busy')) -Now $ts.AddSeconds(45) -SessionsDir $sessions
    Assert-Equal (Get-StatusLabel $script:State['202']) '実行中' '記録が busy に戻れば実行中'

    # The record cannot be read for a moment (for example, Claude Code is writing it). Counts the waits, and makes it readable at number $hold.ReleaseAt
    $hold = @{ Waits = 0; ReleaseAt = 2; Stream = $null }
    function Start-Sleep {
        param([int]$Milliseconds)
        $hold.Waits++
        if ($hold.Waits -eq $hold.ReleaseAt -and $hold.Stream) { $hold.Stream.Dispose(); $hold.Stream = $null }
    }
    try {
        $file202 = Join-Path $sessions '202.json'
        [IO.File]::WriteAllText($file202, '{"pid":202,"status":"shell"}', $utf8)
        $alert = Update-SessionState -Sessions @((New-Session 202 'busy')) -Now $ts.AddSeconds(50) -SessionsDir $sessions
        Assert-Equal "$alert|$(Get-StatusLabel $script:State['202'])" 'True|完了' '（準備）返事が終わって、裏のシェルだけが動いている'
        $hold.Stream = New-Object IO.FileStream($file202, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        $alert = Update-SessionState -Sessions @((New-Session 202 'busy')) -Now $ts.AddSeconds(55) -SessionsDir $sessions
        Assert-Equal "$alert|$($script:State['202'].Status)|$($hold.Waits)" 'False|shell|2' 'shell のセッションの記録が一瞬読めなければ、読み直す'
        $alert = Update-SessionState -Sessions @((New-Session 202 'busy')) -Now $ts.AddSeconds(56) -SessionsDir $sessions
        Assert-Equal "$alert|$($script:State['202'].AlertAt -eq $ts.AddSeconds(50))" 'False|True' '記録が一瞬読めなくても、同じ完了を知らせ直さない'
        # Can be read while it is being written, without getting in the way of the writer
        $hold.Waits = 0
        $hold.Stream = New-Object IO.FileStream($file202, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
        Assert-Equal (Get-SessionFileStatus -Path $sessions -ProcessId '202') 'shell' 'Claude Code が記録を開いていても読める（書き込みと置き換えを許して開く）'
        $hold.Stream.Dispose(); $hold.Stream = $null
        # If it can never be read, go by claude agents --json
        $hold.Waits = 0; $hold.ReleaseAt = 99
        $null = Update-SessionState -Sessions @((New-Session 202 'busy')) -Now $ts.AddSeconds(58) -SessionsDir $sessions
        $hold.Stream = New-Object IO.FileStream($file202, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        $null = Update-SessionState -Sessions @((New-Session 202 'busy')) -Now $ts.AddSeconds(60) -SessionsDir $sessions
        Assert-Equal "$($script:State['202'].Status)|$($hold.Waits)" 'busy|3' '3 回読み直しても読めなければ、claude agents --json に従う'
        $hold.Waits = 0
        $null = Update-SessionState -Sessions @((New-Session 202 'busy')) -Now $ts.AddSeconds(65) -SessionsDir $sessions
        Assert-Equal "$($script:State['202'].Status)|$($hold.Waits)" 'busy|0' '実行中のセッションの記録は、読めなくても読み直さない（画面を止めない）'
        $hold.Stream.Dispose(); $hold.Stream = $null
        # If it can be read and is not shell, go by it without waiting
        [IO.File]::WriteAllText($file202, '{"pid":202,"status":"shell"}', $utf8)
        $null = Update-SessionState -Sessions @((New-Session 202 'busy')) -Now $ts.AddSeconds(70) -SessionsDir $sessions
        [IO.File]::WriteAllText($file202, '{"pid":202,"status":"busy"}', $utf8)
        $hold.Waits = 0
        $null = Update-SessionState -Sessions @((New-Session 202 'busy')) -Now $ts.AddSeconds(75) -SessionsDir $sessions
        Assert-Equal "$($script:State['202'].Status)|$($hold.Waits)" 'busy|0' '記録が読めて shell でなければ、読み直さずに実行中へ戻す'
    }
    finally {
        Remove-Item -LiteralPath 'Function:\Start-Sleep' -Force
        if ($hold.Stream) { $hold.Stream.Dispose() }
    }
    $script:State = @{}
    Remove-Item -LiteralPath (Join-Path $sessions '100.0123abcd.json'), (Join-Path $tmp '201.json') -Force
    # Whether the GUI part (after the dot-source boundary) passes the sessions folder when it takes in the result of claude agents --json
    $stateCalls = @($andonAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Update-SessionState' }, $true))
    # The contents of the list are rewritten without removing rows (otherwise the scroll bar visibly moves). The scroll position is remembered before that and adjusted afterwards
    $listText = $andonAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Update-ListView' }, $true).Extent.Text
    $order = @('$list.TopItem.Tag', 'Set-ListRows', 'Update-VerticalColumn', 'Get-ListTopIndex', '$list.TopItem = ', 'Sync-HoverTip') | ForEach-Object { $listText.IndexOf($_) }
    Assert-True (($order -notcontains -1) -and (($order -join ',') -eq (($order | Sort-Object) -join ','))) 'スクロール位置は、一覧を書き換える前に覚え、書き換え終えてから合わせる'
    Assert-Equal ([regex]::Matches($listText, 'Items\.Clear|BeginUpdate|EndUpdate').Count) 0 '一覧を書き換えるとき、行を全部は消さない'
    # If a click cannot open a session, no error dialog appears. Open-Session is called only from Invoke-OpenSession, which notifies of the failure
    function Get-CallerNames {
        <# The names of the functions that contain something that matches $Match (without duplicates). "(outside functions)" outside of any function #>
        param([scriptblock]$Match)
        $names = @(foreach ($n in $andonAst.FindAll($Match, $true)) {
                $f = $n.Parent
                while ($f -and $f -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) { $f = $f.Parent }
                if ($f) { $f.Name } else { '（関数の外）' }
            })
        return (@($names | Sort-Object -Unique) -join ',')
    }
    Assert-Equal (Get-CallerNames { param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Open-Session' }) 'Invoke-OpenSession' 'Open-Session は、失敗を通知する Invoke-OpenSession からだけ呼ぶ'
    # The update in the tray menu and on the button at the bottom of the window always match
    Assert-Equal (Get-CallerNames { param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -match '^\$(miUpdate|btnUpdate)\.(Text|Enabled)$' }) 'Set-UpdateAction' 'アップデートの文と、選べるかを、メニューかボタンの片方だけで変えない'
    Assert-Equal (Get-CallerNames { param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Set-UpdateAction' }) 'Show-UpdateAvailable,Show-UpdateFailure,Start-AndonUpdate,Update-AndonLanguage' '見つけたとき、落とし始めたとき、失敗したとき、言語を変えたときに、メニューとボタンをまとめて変える'
    Assert-True ($stateCalls.Count -ge 1 -and @($stateCalls | Where-Object { $_.Extent.Text -notmatch '-SessionsDir\s+\$script:SessionsDir\b' }).Count -eq 0) 'Update-SessionState を呼ぶ所は、どれも sessions フォルダを渡す'

    Write-Host '== Resolve-VSCodeTarget'
    $ws = Join-Path $tmp 'ws'
    foreach ($d in 'repo-a\.git', 'repo-a\sub\deep', 'repo-a\.claude\worktrees\feature', 'repo-b\.git', 'repo-b\src',
        'repo-b2\.git', 'repo-c\.git', 'repo-c\sub', 'repo-c\a\b\c\d\e', 'repo d\.git', 'repo-f\.git', 'repo-g\.git') {
        New-Item -ItemType Directory -Path (Join-Path $ws $d) -Force | Out-Null
    }
    $absF = (Join-Path $ws 'repo-f') -replace '\\', '/'
    $wsA = Join-Path $ws 'repo-a\repo-a.code-workspace'
    $wsText = @"
{
	// multi-root (JSONC: comments and trailing commas)
	"folders": [
		{ "path": "." },
		{ "path": "../repo-b" },
		// { "path": "../repo-c" },
		/* { "path": "../repo-c" }, */
		{ "path": "$absF" },
		{ "path": "..\\repo-g" }, // a comment after a trailing comma
		/* { "path": "../repo-c" } */
	],
	"settings": {
		"example.url": "https://example.invalid/*keep*/",
		"example.nested": { "path": "../repo-c" },
	}
}
"@
    [IO.File]::WriteAllText($wsA, $wsText)
    Assert-Equal @(Get-WorkspaceFolders -Path $wsA).Count 4 'コメントと settings の中の path は folders として数えない'
    Assert-Equal (ConvertFrom-Jsonc $wsText).settings.'example.url' 'https://example.invalid/*keep*/' '文字列の中の // や /* */ は消さない'
    $wsBroken = Join-Path $tmp 'broken.code-workspace'
    [IO.File]::WriteAllText($wsBroken, '{ "folders": [ { "path": ')
    Assert-Equal @(Get-WorkspaceFolders -Path $wsBroken).Count 0 '読めない workspace は空として扱う'
    $wsD = Join-Path $ws 'repo d\d.code-workspace'
    [IO.File]::WriteAllText($wsD, '{ "folders": [ { "path": "." } ] }')

    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws 'repo-a')) $wsA 'フォルダ直下の workspace'
    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws 'repo-a\sub\deep')) $wsA 'サブフォルダから遡って見つける'
    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws 'repo-a\.claude\worktrees\feature')) $wsA 'Claude の worktree は元の repository として扱う'
    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws 'repo-b')) $wsA '隣の workspace の folders（相対パス）に含まれる'
    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws 'repo-b\src')) $wsA 'folders に含まれるフォルダの配下'
    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws 'repo-f')) $wsA 'folders の絶対パス（/ 区切り）'
    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws 'repo-g')) $wsA 'folders のエスケープされた \'
    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws 'repo-b2')) (Join-Path $ws 'repo-b2') '前方一致するだけの別フォルダは、そのフォルダを開く'
    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws 'repo-c')) (Join-Path $ws 'repo-c') 'workspace がなければフォルダを開く（コメントの中の folders は使わない）'
    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws 'repo d')) $wsD '空白を含むパス'
    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws 'repo-c\sub')) (Join-Path $ws 'repo-c') 'workspace がなければ、サブフォルダではなく repository の root を開く'
    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws 'repo-c\a\b\c\d\e')) (Join-Path $ws 'repo-c') '深い階層からも repository の root まで遡る'

    # A workspace in the parent folder, the preference for the nearest folder, and leaving out folders wider than the repository
    $ws2 = Join-Path $tmp 'ws2'
    foreach ($d in 'repo-p\.git', 'repo-q\.git', 'repo-q\src', 'repo-r\.git', 'tool\.git', 'aaa\.git') {
        New-Item -ItemType Directory -Path (Join-Path $ws2 $d) -Force | Out-Null
    }
    $wsAll = Join-Path $ws2 'all.code-workspace'
    [IO.File]::WriteAllText($wsAll, '{ "folders": [ { "path": "repo-p" }, { "path": "repo-q" } ] }')
    $wsTool = Join-Path $ws2 'tool\q.code-workspace'
    [IO.File]::WriteAllText($wsTool, '{ "folders": [ { "path": "." }, { "path": "../repo-q/src" } ] }')
    [IO.File]::WriteAllText((Join-Path $ws2 'aaa\broad.code-workspace'), '{ "folders": [ { "path": ".." } ] }')

    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws2 'repo-p')) $wsAll '親フォルダにある multi-root の workspace'
    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws2 'repo-q')) $wsAll 'repository を挙げている workspace'
    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws2 'repo-q\src')) $wsTool '作業フォルダに最も近いフォルダを挙げている workspace を優先する'
    Assert-PathEqual (Resolve-VSCodeTarget -Cwd (Join-Path $ws2 'repo-r')) (Join-Path $ws2 'repo-r') '親フォルダ全体（..）を挙げているだけの workspace は使わない'

    # Outside git, workspaces in folders above (such as downloaded files) are not used
    $outside = Join-Path $tmp 'dl\proj'
    New-Item -ItemType Directory -Path $outside -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $tmp 'dl\downloaded.code-workspace'), '{ "folders": [ { "path": "." } ] }')
    $tmpInRepo = $false
    for ($d = $tmp; $d; $d = Split-Path -Parent $d) {
        if (Test-Path -LiteralPath (Join-Path $d '.git')) { $tmpInRepo = $true; break }
    }
    if ($tmpInRepo) {
        Write-Host '[SKIP] 一時フォルダが git の repository の中にあるので、git の外の場合を確かめられない'
    }
    else {
        Assert-PathEqual (Resolve-VSCodeTarget -Cwd $outside) $outside 'git の外では上の階層の workspace を使わない'
    }

    Write-Host '== Find-CodeExe'
    $vsc = Join-Path $tmp 'vsc'
    New-Item -ItemType Directory -Path (Join-Path $vsc 'bin') -Force | Out-Null
    $fakeCmd = Join-Path $vsc 'bin\code.cmd'
    [IO.File]::WriteAllText($fakeCmd, '@echo off')
    Assert-Equal (Find-CodeExe -CodeCmd $fakeCmd) $null 'Code.exe がなければ $null（code.cmd を使う）'
    [IO.File]::WriteAllText((Join-Path $vsc 'Code.exe'), '')
    Assert-PathEqual (Find-CodeExe -CodeCmd $fakeCmd) (Join-Path $vsc 'Code.exe') 'bin\code.cmd の隣の Code.exe'

    Write-Host '== ConvertTo-ArgumentString'
    Assert-Equal (ConvertTo-ArgumentString 'C:\a b') '"C:\a b"' '空白を含むパスを引用する'
    Assert-Equal (ConvertTo-ArgumentString 'C:\') '"C:\\"' '閉じる " の直前の \ を重ねる'
    # Really passes it to a process, and checks that the argument it receives is the original path (without cmd.exe, %VAR% is not expanded either)
    $dump = Join-Path $tmp 'dump-args.ps1'
    $dumpOut = Join-Path $tmp 'args.txt'
    [IO.File]::WriteAllText($dump, '[IO.File]::WriteAllLines($args[0], [string[]]$args[1..($args.Count - 1)], (New-Object Text.UTF8Encoding($true)))', (New-Object Text.UTF8Encoding($true)))
    $values = @('C:\', 'C:\a b\', 'C:\x\v%USERNAME%v', 'C:\x\a&b', 'C:\x\日本語 フォルダ', '\\server\share\')
    $psi = New-Object Diagnostics.ProcessStartInfo 'powershell.exe'
    $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -File ' + ((@($dump, $dumpOut) + $values | ForEach-Object { ConvertTo-ArgumentString $_ }) -join ' ')
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $p = [Diagnostics.Process]::Start($psi)
    $p.WaitForExit()
    $p.Dispose()
    $got = @([IO.File]::ReadAllLines($dumpOut))
    Assert-Equal $got.Count $values.Count '引数の数が変わらない'
    for ($i = 0; $i -lt $values.Count; $i++) {
        Assert-Equal $got[$i] $values[$i] "引数がそのまま渡る: $($values[$i])"
    }

    Write-Host '== Stop-ProcessTree'
    # Like andon, with Process.StartTime from when it was started (the start times of children come from WMI, so if the two clocks did not
    # match, the descendants would no longer be stopped), and without it, looking up the start time of the running process
    foreach ($passStart in @($true, $false)) {
        $how = '起動時刻を渡さないとき'
        if ($passStart) { $how = '起動時刻を渡したとき' }
        $psi = New-Object Diagnostics.ProcessStartInfo 'cmd.exe', '/c powershell.exe -NoProfile -Command Start-Sleep -Seconds 60'
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $parentProc = [Diagnostics.Process]::Start($psi)
        $child = $null
        $deadline = (Get-Date).AddSeconds(10)
        while (-not $child -and (Get-Date) -lt $deadline) {
            $child = Get-CimInstance Win32_Process -Filter "ParentProcessId=$($parentProc.Id) AND Name='powershell.exe'" | Select-Object -First 1
            if (-not $child) { Start-Sleep -Milliseconds 200 }
        }
        Assert-True $child "子プロセスが起動した（$how）"
        if ($passStart) { Stop-ProcessTree -Id $parentProc.Id -StartTime $parentProc.StartTime }
        else { Stop-ProcessTree -Id $parentProc.Id }
        Assert-True ($parentProc.WaitForExit(5000)) "親プロセスを止める（$how）"
        if ($child) {
            $childGone = $false
            $deadline = (Get-Date).AddSeconds(5)
            while (-not $childGone -and (Get-Date) -lt $deadline) {
                $childGone = -not (Get-Process -Id $child.ProcessId -ErrorAction SilentlyContinue)
                if (-not $childGone) { Start-Sleep -Milliseconds 200 }
            }
            Assert-True $childGone "子孫のプロセスも止める（$how）"
        }
        $parentProc.Dispose()
    }

    Write-Host '== Get-ProcessDescendant（親の PID の使い回し）'
    $t0 = [datetime]'2026-01-01T12:00:00'
    $procs = @(
        [pscustomobject]@{ ProcessId = 100; ParentProcessId = 1; CreationDate = $t0 }                     # The one to stop
        [pscustomobject]@{ ProcessId = 200; ParentProcessId = 100; CreationDate = $t0.AddSeconds(1) }    # A child
        [pscustomobject]@{ ProcessId = 300; ParentProcessId = 200; CreationDate = $t0.AddSeconds(2) }    # A grandchild
        [pscustomobject]@{ ProcessId = 400; ParentProcessId = 100; CreationDate = $t0.AddSeconds(-10) }  # A child of a process that had the same PID before
        [pscustomobject]@{ ProcessId = 500; ParentProcessId = 400; CreationDate = $t0.AddSeconds(-5) }   # Its child
        [pscustomobject]@{ ProcessId = 600; ParentProcessId = 1; CreationDate = $t0.AddSeconds(3) }      # Unrelated
        [pscustomobject]@{ ProcessId = 700; ParentProcessId = 100; CreationDate = $null }                # The start time is unknown
    )
    $found = @(Get-ProcessDescendant -Processes $procs -Id 100 -StartTime $t0 | ForEach-Object { $_.ProcessId }) -join ','
    Assert-Equal $found '300,200' '子孫を深いものから返す。止める相手より前に起動した「子」とその子孫、起動時刻の分からないものは含めない'
    Assert-Equal @(Get-ProcessDescendant -Processes $procs -Id 100 -StartTime $t0.AddSeconds(5)).Count 0 '止める相手が「子」より後に起動していれば（PID の使い回し）、子孫はない'

    Write-Host '== Stop-ProcessTree: 親が終わったあとの子'
    # Makes a child that goes on running after its parent (cmd.exe) has ended. The ParentProcessId of the child stays the PID of the ended parent.
    # Until the Process of the parent is disposed, no other process reuses that PID (so the test does not stop an unrelated process)
    function Test-SameProcess {
        param($Cim)
        $now = Get-CimInstance Win32_Process -Filter "ProcessId=$($Cim.ProcessId)" -ErrorAction SilentlyContinue
        return [bool]($now -and $now.CreationDate -eq $Cim.CreationDate)
    }
    $psi = New-Object Diagnostics.ProcessStartInfo 'cmd.exe', '/c start "" /b powershell.exe -NoProfile -Command Start-Sleep -Seconds 60'
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $goneProc = [Diagnostics.Process]::Start($psi)
    $orphan = $null
    try {
        [void]$goneProc.WaitForExit(10000)
        $deadline = (Get-Date).AddSeconds(10)
        while (-not $orphan -and (Get-Date) -lt $deadline) {
            $orphan = Get-CimInstance Win32_Process -Filter "ParentProcessId=$($goneProc.Id) AND Name='powershell.exe'" | Select-Object -First 1
            if (-not $orphan) { Start-Sleep -Milliseconds 200 }
        }
        Assert-True ($goneProc.HasExited -and $orphan) '親が終わったあとも動き続ける子ができた'
        if ($orphan) {
            Stop-ProcessTree -Id $goneProc.Id
            Start-Sleep -Milliseconds 500
            Assert-True (Test-SameProcess $orphan) '止める相手がもう終わっていて、起動時刻が分からなければ、子孫は止めない'
            # The same as when a new process reuses the PID (the one to stop started after the child)
            Stop-ProcessTree -Id $goneProc.Id -StartTime (Get-Date)
            Start-Sleep -Milliseconds 500
            Assert-True (Test-SameProcess $orphan) '止める相手より前に起動した「子」は止めない（PID の使い回し）'
        }
    }
    finally {
        if ($orphan -and (Test-SameProcess $orphan)) { try { Stop-Process -Id $orphan.ProcessId -Force -ErrorAction Stop } catch { } }
        $goneProc.Dispose()
    }
    Assert-True ($andonText -match 'try \{ \$script:PollStartTime = \$script:PollProc\.StartTime \}') 'claude agents --json を起動したときに、その起動時刻を覚える'
    Assert-Equal ([regex]::Matches($andonText, 'Stop-ProcessTree -Id \$script:PollProc\.Id -StartTime \$script:PollStartTime').Count) 2 'claude agents --json を止めるとき（応答しないとき、andon を終了するとき）は、起動時刻を渡す'
}
finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
}

# ---------------------------------------------------------------------------
Write-Host '== .claude/hooks/auto-allow-git-tracked-edit.ps1'
$inWorkTree = $false
try {
    $null = & git -C $root rev-parse --is-inside-work-tree 2>$null
    $inWorkTree = ($LASTEXITCODE -eq 0)
}
catch { }
if (-not $inWorkTree) {
    Write-Host '[SKIP] git の作業ツリーではないので確かめられない'
}
else {
    $hook = Join-Path $root '.claude\hooks\auto-allow-git-tracked-edit.ps1'
    $hookTmp = Join-Path ([IO.Path]::GetTempPath()) ('andon-hook-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $hookTmp -Force | Out-Null
    $savedProjectDir = $env:CLAUDE_PROJECT_DIR
    function Invoke-EditHook {
        <# Passes JSON in UTF-8 (without a BOM) on standard input, as Claude Code does, and returns the output of the hook #>
        param([string]$Path, [string]$Root)
        # Process.StandardInput of Windows PowerShell 5.1 writes a BOM at the start, so pass it from a file
        $in = Join-Path $hookTmp 'in.json'
        $out = Join-Path $hookTmp 'out.txt'
        $json = '{"tool_name":"Edit","tool_input":{"file_path":' + (ConvertTo-Json $Path) + '}}'
        [IO.File]::WriteAllText($in, $json, (New-Object Text.UTF8Encoding($false)))
        $hookArgs = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $hook
        if ($Root) { $hookArgs += ' -Root "{0}"' -f $Root }
        Start-Process -FilePath 'powershell.exe' -ArgumentList $hookArgs `
            -RedirectStandardInput $in -RedirectStandardOutput $out -NoNewWindow -Wait
        return ([IO.File]::ReadAllText($out)).Trim()
    }
    try {
        $env:CLAUDE_PROJECT_DIR = $root
        Assert-True ((Invoke-EditHook (Join-Path $root 'andon.ps1')) -match '"permissionDecision":"allow"') '追跡済みのファイルは自動許可する'
        Assert-Equal (Invoke-EditHook (Join-Path $root '.claude\settings.json')) '' '.claude の下は追跡済みでも自動許可しない'
        Assert-Equal (Invoke-EditHook (Join-Path $root '.claude\hooks\auto-allow-git-tracked-edit.ps1')) '' 'hook 自身を自動許可しない'
        Assert-Equal (Invoke-EditHook (Join-Path $root '.github\workflows\test.yml')) '' '.github の下は追跡済みでも自動許可しない'
        Assert-Equal (Invoke-EditHook (Join-Path $root 'AGENTS.md')) '' 'AI への決まりを書いた AGENTS.md は自動許可しない'
        Assert-Equal (Invoke-EditHook (Join-Path $root 'CLAUDE.md')) '' 'AI への決まりを書いた CLAUDE.md は自動許可しない'
        Assert-True ((Invoke-EditHook (Join-Path $root 'README.md')) -match '"permissionDecision":"allow"') 'ほかの追跡済みの文書は自動許可する'
        Assert-Equal (Invoke-EditHook (Join-Path $root '[a]ndon.ps1')) '' 'パスの [ ] をワイルドカードとして扱わない'
        Assert-Equal (Invoke-EditHook (Join-Path $root 'untracked-new-file.ps1')) '' '未追跡のファイルは自動許可しない'

        # When this repository is inside another repository (the outer one) and the outer one is opened as the root.
        # The settings of the outer one call the hook twice, for the outer one and for this repository (-Root)
        $outer = Join-Path $hookTmp 'outer'
        New-Item -ItemType Directory -Path $outer -Force | Out-Null
        foreach ($n in @('notes.md', 'AGENTS.md')) { [IO.File]::WriteAllText((Join-Path $outer $n), 'x') }
        $null = & git -C $outer init -q 2>&1
        $null = & git -C $outer add -- notes.md AGENTS.md 2>&1
        $env:CLAUDE_PROJECT_DIR = $outer
        Assert-Equal (Invoke-EditHook (Join-Path $root 'andon.ps1')) '' '-Root がなければ、外側で追跡していないファイルは自動許可しない'
        Assert-True ((Invoke-EditHook (Join-Path $root 'andon.ps1') -Root $root) -match '"permissionDecision":"allow"') '-Root で指定したリポジトリで追跡済みなら自動許可する'
        Assert-Equal (Invoke-EditHook (Join-Path $root 'AGENTS.md') -Root $root) '' '-Root で指定しても、AGENTS.md は自動許可しない'
        Assert-Equal (Invoke-EditHook (Join-Path $root '.claude\settings.json') -Root $root) '' '-Root で指定しても、.claude の下は自動許可しない'
        Assert-True ((Invoke-EditHook (Join-Path $outer 'notes.md')) -match '"permissionDecision":"allow"') '外側で追跡済みのファイルは自動許可する'
        Assert-Equal (Invoke-EditHook (Join-Path $outer 'AGENTS.md')) '' '外側の AGENTS.md も自動許可しない'
        Assert-Equal (Invoke-EditHook (Join-Path $outer 'notes.md') -Root $root) '' '-Root で指定したリポジトリの外のファイルは自動許可しない'
    }
    finally {
        $env:CLAUDE_PROJECT_DIR = $savedProjectDir
        Remove-Item -LiteralPath $hookTmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# ---------------------------------------------------------------------------
Write-Host '== .claude/hooks/deny-secret-file-access.ps1'
$denyHook = Join-Path $root '.claude\hooks\deny-secret-file-access.ps1'
$denyTmp = Join-Path ([IO.Path]::GetTempPath()) ('andon-hook-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $denyTmp -Force | Out-Null
function Test-CommandDenied {
    <# Passes a shell command to the hook as JSON in UTF-8 (without a BOM), as Claude Code does, and returns whether it was stopped #>
    param([string]$Command)
    $in = Join-Path $denyTmp 'in.json'
    $out = Join-Path $denyTmp 'out.txt'
    $json = '{"tool_name":"PowerShell","tool_input":{"command":' + (ConvertTo-Json $Command) + '}}'
    [IO.File]::WriteAllText($in, $json, (New-Object Text.UTF8Encoding($false)))
    Start-Process -FilePath 'powershell.exe' -ArgumentList ('-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $denyHook) `
        -RedirectStandardInput $in -RedirectStandardOutput $out -NoNewWindow -Wait
    return ([IO.File]::ReadAllText($out)) -match '"permissionDecision":"deny"'
}
try {
    Assert-True (Test-CommandDenied 'Get-Content ~/.claude/sessions/1234.key') 'sessions の *.key を読むコマンドを止める'
    Assert-True (Test-CommandDenied 'cat server.pem') '*.pem を読むコマンドを止める'
    Assert-True (Test-CommandDenied 'cat $name.key') 'bash の $name.key（小文字）はファイル名として止める'
    Assert-True (Test-CommandDenied 'Get-Content .env') '.env を読むコマンドを止める'
    Assert-True (-not (Test-CommandDenied '$script:State.Values | % { $_.Key }')) '$_.Key はプロパティ参照なので止めない'
    Assert-True (-not (Test-CommandDenied "Select-String -Pattern '`$notice.Key' andon.ps1")) '$notice.Key を探すコマンドを止めない'
    Assert-True (-not (Test-CommandDenied '$script:State[''1''].Key')) '[ ] の後ろの .Key を止めない'
    Assert-True (-not (Test-CommandDenied '(Get-AlertNotice -Entries $e -Now $t).Key')) '( ) の後ろの .Key を止めない'
    Assert-True (-not (Test-CommandDenied '$_.Value.Key')) 'プロパティを続けた後ろの .Key を止めない'
    Assert-True (-not (Test-CommandDenied 'cat .env.example')) '.env.example は止めない'
    Assert-True (Test-CommandDenied 'cat secrets.json') 'secrets.json を読むコマンドを止める'
    Assert-True (Test-CommandDenied 'Get-Content config/secrets.yaml') 'フォルダの中の secrets.yaml を読むコマンドを止める'
    Assert-True (-not (Test-CommandDenied 'echo ${{ secrets.GITHUB_TOKEN }}')) 'GitHub Actions の式の secrets.* は止めない'
    Assert-True (Test-CommandDenied 'echo ${{ secrets.GITHUB_TOKEN }}; cat secrets.json') '式の外に secrets.json があれば止める'
}
finally {
    Remove-Item -LiteralPath $denyTmp -Recurse -Force -ErrorAction SilentlyContinue
}

# ---------------------------------------------------------------------------
Write-Host '== Codex の hook（andon-codex-hook.ps1）: イベントの当てはめ'
$t0 = [datetime]'2026-01-01T00:00:00'
Assert-Equal (Test-ClaudePollDue '' 'changed' $null $t0 $t0) $false 'Codex 単独では期限が来ても claude を起動しない'
Assert-True (Test-ClaudePollDue 'claude.exe' 'a' 'a' $t0 $t0) 'Claude があれば定期取得する'
Assert-True (Test-ClaudePollDue 'claude.exe' 'b' 'a' $t0 $t0.AddSeconds(1)) 'ファイルの変更で Claude を取得する'
Assert-Equal (Test-ClaudePollDue 'claude.exe' 'a' 'a' $t0 $t0.AddSeconds(1)) $false '変化がなければ期限まで待つ'
function New-HookPayload {
    param([string]$EventName, [string]$Session = 's1', [string]$Turn = 't1', [hashtable]$Extra = @{})
    $o = [ordered]@{ session_id = $Session; hook_event_name = $EventName; cwd = 'C:\work\c1'; turn_id = $Turn }
    foreach ($k in $Extra.Keys) { $o[$k] = $Extra[$k] }
    return [pscustomobject]$o
}
function Get-HookEventText {
    param($Payload)
    $e = ConvertFrom-AndonCodexHookEvent $Payload
    if (-not $e) { return 'null' }
    return '{0}|{1}|{2}|{3}|{4}' -f $e.Status, $e.WaitingFor, $e.Done, $e.Interrupted, $e.CreateOnly
}
Assert-Equal (Get-HookEventText (New-HookPayload 'SessionStart')) 'idle||False|False|True' 'SessionStart は、記録がなければ待機で作る'
Assert-Equal (Get-HookEventText (New-HookPayload 'UserPromptSubmit')) 'busy||False|False|False' 'UserPromptSubmit は実行中'
Assert-Equal (Get-HookEventText (New-HookPayload 'PermissionRequest')) 'waiting|permission prompt|False|False|False' 'PermissionRequest は許可待ち'
Assert-Equal (Get-HookEventText (New-HookPayload 'Stop')) 'idle||True|False|False' 'Stop は完了'
Assert-Equal (Get-HookEventText (New-HookPayload 'Stop' -Extra @{ agent_id = 'a1' })) 'null' 'サブエージェントの Stop（agent_id）は当てない'
Assert-Equal (Get-HookEventText (New-HookPayload 'Stop' -Extra @{ agent_type = 'worker' })) 'null' 'サブエージェントの Stop（agent_type）は当てない'
Assert-Equal (Get-HookEventText (New-HookPayload 'Interrupt')) 'idle||False|True|False' 'Interrupt は待機（既読）'
Assert-Equal (Get-HookEventText (New-HookPayload 'SessionEnd')) 'ended||False|False|False' 'SessionEnd は終了'
Assert-Equal (Get-HookEventText (New-HookPayload 'Stop' -Session "s1`n")) 'null' 'セッションの ID の末尾の改行は通さない'
Assert-Equal (Get-HookEventText (New-HookPayload 'PreToolUse')) 'null' '使わないイベントは当てない'
Assert-Equal (Get-HookEventText (New-HookPayload 'Stop' -Session '..\x')) 'null' 'ファイル名に使えないセッションの ID は当てない'
Assert-Equal (Get-HookEventText (New-HookPayload 'Stop' -Session '')) 'null' 'セッションの ID がなければ当てない'

$hostInfo = [pscustomobject]@{ Pid = 100; Start = 5; Kind = 'vscode' }
function New-HookEvent { param([string]$EventName, [string]$Turn = 't1') return ConvertFrom-AndonCodexHookEvent (New-HookPayload $EventName -Turn $Turn) }
$wait = Merge-AndonCodexState $null (New-HookEvent 'PermissionRequest') 10 $hostInfo
$model = New-HookEvent 'PreModelRequest'
Assert-Equal (Merge-AndonCodexState $wait $model 11 $null).Status 'busy' '同じターンの推論再開で許可要求を解除する'
Assert-Equal (Merge-AndonCodexState $wait $model 9 $null) $null '遅れて届いた古い推論では解除しない'
Assert-Equal (Merge-AndonCodexState $wait (New-HookEvent 'PreModelRequest' 'other') 11 $null) $null '別ターンの推論では解除しない'
Assert-Equal (Merge-AndonCodexState $null $model 11 $null) $null '推論だけでセッションを作らない'
Assert-Equal (Get-HookEventText (New-HookPayload 'PreModelRequest' -Extra @{ agent_id = 'child' })) 'null' '子の推論は無視する'
# A permission request of a subagent arrives with the ID of the parent session. It does not change the state of the parent, and only adds the thread ID of the subagent and the time (D-261)
Assert-Equal $wait.AgentAsks $null '親の許可要求は、サブエージェントのものとして書かない'
function New-ChildAsk { param([string]$Id = 'child', [string]$Turn = 'child-turn') return ConvertFrom-AndonCodexHookEvent (New-HookPayload 'PermissionRequest' -Turn $Turn -Extra @{ agent_id = $Id; agent_type = 'secret-type' }) }
function Format-Asks { param($Record) return @($Record.AgentAsks.PSObject.Properties | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ',' }
$childAsk = Merge-AndonCodexState $null (New-ChildAsk) 10 $hostInfo
Assert-Equal "$($childAsk.Status)|$($childAsk.At)|$($childAsk.HostPid)|$($childAsk.Cwd)|$(Format-Asks $childAsk)" 'busy|9|100|C:\work\c1|child=10' '記録がなければ、親は実行中だったことにして、サブエージェントの許可要求を足す'
Assert-True (-not (ConvertTo-Json $childAsk).Contains('secret-type')) 'サブエージェントの種類は書かない'
foreach ($c in @(@{ agent_type = 'worker' }, @{ agent_id = "bad id`n" }, @{ agent_id = '../x' }, @{ agent_id = 'a' * 129 })) {
    $r = Merge-AndonCodexState $null (ConvertFrom-AndonCodexHookEvent (New-HookPayload 'PermissionRequest' -Extra $c)) 10 $hostInfo
    Assert-Equal (Format-Asks $r) '-=10' 'サブエージェントの ID がないか、形が違えば、ID を書かずに、求めたことだけを残す'
}
# The turn ID in an event of a subagent differs from that of the parent. Unless the turn of the parent is kept, "Permission requested" does not go away when the parent goes on
$parentBusy = Merge-AndonCodexState $null (New-HookEvent 'UserPromptSubmit') 5 $hostInfo
$childAsk = Merge-AndonCodexState $parentBusy (New-ChildAsk) 10 $null
Assert-Equal "$($childAsk.Status)|$($childAsk.At)|$($childAsk.Turn)|$(Format-Asks $childAsk)" 'busy|5|t1|child=10' 'サブエージェントの許可要求で、親の状態、時刻、ターンの ID を変えない'
$parentNext = Merge-AndonCodexState $childAsk $model 11 $null
Assert-Equal "$($parentNext.Status)|$($parentNext.At)|$($parentNext.Turn)|$(Format-Asks $parentNext)" 'busy|11|t1|child=10' '親が進んでも、求めた時刻を残す（まだ待っているかは、andon がデーモンに尋ねる）'
Assert-Equal (Merge-AndonCodexState $childAsk (New-HookEvent 'PreModelRequest' 'child-turn') 11 $null) $null 'サブエージェントのターンの ID を、親のターンとみなさない'
Assert-Equal (Merge-AndonCodexState $null (New-ChildAsk) 10 $hostInfo).Turn '' '親のターンが分からなければ、サブエージェントのものを親のものとして書かない'
$second = Merge-AndonCodexState $parentNext (New-ChildAsk 'child2') 12 $null
Assert-Equal "$($second.At)|$(Format-Asks $second)" '11|child=10,child2=12' '並んで動くサブエージェントの許可要求を、どちらも残す'
Assert-Equal (Format-Asks (Merge-AndonCodexState $second (New-ChildAsk) 13 $null)) 'child2=12,child=13' '同じサブエージェントの次の要求は、時刻を新しくする'
Assert-Equal (Merge-AndonCodexState $second (New-ChildAsk 'child2') 11 $null) $null '遅れて届いた、同じサブエージェントの古い要求は書かない'
Assert-Equal "$((Merge-AndonCodexState $parentNext (New-ChildAsk 'child2') 8 $null).At)" '11' '親が進んだあとに遅れて届いた要求も足し、親の時刻は戻さない'
$many = $parentBusy
foreach ($i in 1..10) { $many = Merge-AndonCodexState $many (New-ChildAsk "c$i") (20 + $i) $null }
Assert-Equal (Format-Asks $many) (@(3..10 | ForEach-Object { "c$_=$(20 + $_)" }) -join ',') '残すのは、新しいものから 8 つまで'
Assert-Equal (Format-Asks (Merge-AndonCodexState $second (New-HookEvent 'UserPromptSubmit' 't2') 20 $null)) 'child=10,child2=12' '途中で送ったプロンプトでは消さない（サブエージェントは待ったままかもしれない）'
Assert-Equal (Format-Asks (Merge-AndonCodexState $second (New-HookEvent 'PermissionRequest') 20 $null)) 'child=10,child2=12' '親の許可要求でも消さない'
foreach ($name in 'Stop', 'Interrupt', 'SessionEnd') {
    $ended = Merge-AndonCodexState $second (New-HookEvent $name) 20 $null
    Assert-Equal $ended.AgentAsks $null "親が止まったら消す（$name）"
    if ($name -ne 'SessionEnd') {
        Assert-Equal (Merge-AndonCodexState $ended (New-ChildAsk) 19 $null) $null "止まる前の要求が遅れて届いても、書かない（$name）"
        $after = Merge-AndonCodexState $ended (New-ChildAsk) 21 $null
        Assert-Equal "$($after.Status)|$($after.Done)|$($after.At)|$(Format-Asks $after)" "idle|$($name -eq 'Stop')|20|child=21" "止まったあとの要求は、親の状態を変えずに足す（$name）"
    }
}
# From a record to a session of andon
$s = ConvertTo-CodexSession $second
Assert-Equal "$($s.Status)|$($s.At)|$($s.LastAt)|$($s.Asks['child'])|$($s.Asks['child2'])" 'busy|11|12|10|12' '記録の、サブエージェントの許可要求を読む'
$s = ConvertTo-CodexSession ([pscustomobject]@{ SessionId = 's1'; Status = 'waiting'; WaitingFor = 'permission prompt'; At = 1 })
Assert-Equal "$($s.Status)|$($s.WaitingFor)|$($s.Asks.Count)" 'waiting|permission prompt|0' 'サブエージェントの許可要求のない記録は、親のものだけを読む'
$s = ConvertTo-CodexSession ([pscustomobject]@{ SessionId = 's1'; Status = 'waiting'; WaitingFor = 'permission prompt'; At = 5; Agent = $true })
Assert-Equal "$($s.Status)|$($s.WaitingFor)|$($s.At)|$($s.Asks['-'])" 'busy||4|5' '前の版の hook の記録（印だけ）は、尋ねられない要求として読む'
$s = ConvertTo-CodexSession ([pscustomobject]@{ SessionId = 's1'; Status = 'busy'; At = 5; AgentAsks = [pscustomobject]@{ 'bad id' = 7; '-' = 6 } })
Assert-Equal "$($s.Asks.Count)|$($s.Asks['-'])" '1|7' '形の違う ID は、デーモンに渡さない'
$finished = Merge-AndonCodexState $wait (New-HookEvent 'Stop') 12 $null
Assert-Equal (Merge-AndonCodexState $finished $model 13 $null) $null '推論イベントで完了を取り消さない'
$st1 = Merge-AndonCodexState -Current $null -Event (New-HookEvent 'SessionStart') -At 10 -HostInfo $hostInfo
Assert-Equal "$($st1.Status)|$($st1.HostPid)|$($st1.HostStart)|$($st1.HostKind)|$($st1.Cwd)|$($st1.At)" 'idle|100|5|vscode|C:\work\c1|10' '最初のイベントで記録を作り、Codex のプロセスを書く'
$st2 = Merge-AndonCodexState -Current $st1 -Event (New-HookEvent 'UserPromptSubmit') -At 20 -HostInfo $null
Assert-Equal "$($st2.Status)|$($st2.HostPid)|$($st2.HostKind)" 'busy|100|vscode' '記録の Codex のプロセスを引き継ぐ'
Assert-Equal (Merge-AndonCodexState -Current $st2 -Event (New-HookEvent 'SessionStart') -At 30 -HostInfo $null) $null 'SessionStart は、記録があれば当てない（最初のプロンプトと順が入れ替わるため）'
Assert-Equal (Merge-AndonCodexState -Current $st2 -Event (New-HookEvent 'PermissionRequest') -At 15 -HostInfo $null) $null '記録より古いイベントは当てない'
$st3 = Merge-AndonCodexState -Current $st2 -Event (New-HookEvent 'Interrupt') -At 40 -HostInfo $null
Assert-Equal "$($st3.Status)|$($st3.Interrupted)|$($st3.Done)" 'idle|True|False' '中断は待機'
Assert-Equal (Merge-AndonCodexState -Current $st3 -Event (New-HookEvent 'Stop') -At 41 -HostInfo $null) $null '中断した同じターンの Stop は、完了にしない'
$st4 = Merge-AndonCodexState -Current $st3 -Event (New-HookEvent 'Stop' -Turn 't2') -At 50 -HostInfo $null
Assert-Equal "$($st4.Status)|$($st4.Done)|$($st4.Interrupted)|$($st4.Turn)" 'idle|True|False|t2' '別のターンの Stop は完了'
# The hook of SessionStart can start later and still write first
$late = Merge-AndonCodexState -Current $st1 -Event (New-HookEvent 'UserPromptSubmit') -At 5 -HostInfo $null
Assert-Equal "$($late.Status)|$($late.At)" 'busy|5' 'SessionStart だけの記録には、それより前に起動した hook のイベントも当てる'
Assert-Equal (Merge-AndonCodexState -Current $late -Event (New-HookEvent 'Stop') -At 4 -HostInfo $null) $null 'SessionStart のあとのイベントを当てた記録には、それより古いイベントを当てない'

# An end (SessionEnd) replaces the record with the ended mark. Events older than the mark do not bring the session back
$sec = [TimeSpan]::TicksPerSecond
function Get-MergeText {
    <# The state and the time (in seconds) of the record after applying $Events ("event@seconds", with the turn after "#") in order #>
    param([string[]]$Events)
    $cur = $null
    foreach ($x in $Events) {
        $name, $rest = $x -split '@'
        $at, $turn = $rest -split '#'
        if (-not $turn) { $turn = 't1' }
        $next = Merge-AndonCodexState -Current $cur -Event (New-HookEvent $name -Turn $turn) -At ([long](1000 * $sec) + [long]([double]$at * $sec)) -HostInfo $null
        if ($next) { $cur = $next }
    }
    if (-not $cur) { return 'null' }
    return '{0}@{1}' -f $cur.Status, (([long]$cur.At - 1000 * $sec) / $sec)
}
function Get-Orders {
    <# Outputs all orders of $Items (each order as a text separated by spaces) #>
    param([string[]]$Items)
    if ($Items.Count -le 1) { return $Items }
    for ($i = 0; $i -lt $Items.Count; $i++) {
        $rest = @(for ($j = 0; $j -lt $Items.Count; $j++) { if ($j -ne $i) { $Items[$j] } })
        foreach ($r in @(Get-Orders $rest)) { $Items[$i] + ' ' + $r }
    }
}
function Get-OrderResults {
    <# Lists the results of applying $Items in every order, without duplicates #>
    param([string[]]$Items)
    return (@(Get-Orders $Items | ForEach-Object { Get-MergeText ($_ -split ' ') } | Sort-Object -Unique) -join ',')
}
Assert-Equal @(Get-Orders @('a', 'b', 'c', 'd') | Sort-Object -Unique).Count 24 '（準備）4 つのイベントの並べ方は 24 通り'
$mark = Merge-AndonCodexState -Current $st2 -Event (New-HookEvent 'SessionEnd') -At 30 -HostInfo $hostInfo
Assert-Equal (@($mark.PSObject.Properties | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ',') 'SessionId=s1,Status=ended,At=30' '終了の印には、ID と時刻だけを残す'
$outOfOrder = @('UserPromptSubmit@10', 'PreModelRequest@30', 'PermissionRequest@20')
Assert-Equal (Get-MergeText $outOfOrder) 'busy@30' '実行中に推論が先に届いても古い許可要求に戻らない'
Assert-Equal (Get-MergeText ($outOfOrder + 'PermissionRequest@40')) 'waiting@40' '推論より新しい許可要求は残す'
Assert-Equal (Get-MergeText @('UserPromptSubmit@10', 'PreModelRequest@30#t2', 'PermissionRequest@20')) 'waiting@20' '別ターンの推論で許可要求を落とさない'
Assert-Equal (Get-MergeText @('SessionEnd@10')) 'ended@10' '記録がなくても、終了の印を書く'
Assert-Equal (Get-MergeText @('SessionEnd@10', 'UserPromptSubmit@5')) 'ended@10' '終了より古いイベントでは、セッションを戻さない'
Assert-Equal (Get-MergeText @('SessionEnd@10', 'UserPromptSubmit@10')) 'ended@10' '終了と同じ時刻のイベントでも、セッションを戻さない'
Assert-Equal (Get-MergeText @('UserPromptSubmit@10', 'SessionEnd@9.9')) 'busy@10' '古い終了では、新しい記録を消さない'
Assert-Equal (Get-MergeText @('SessionEnd@10', 'SessionEnd@9')) 'ended@10' '古い終了では、終了の印の時刻を戻さない'
Assert-Equal (Get-MergeText @('SessionEnd@10', 'SessionStart@10.1')) 'idle@10.1' '終了のあとの SessionStart は、記録を作る'
Assert-Equal (Get-MergeText @('SessionEnd@10', 'UserPromptSubmit@10.1')) 'busy@10.1' '終了のすぐあとに送ったプロンプトは、実行中にする'
foreach ($name in @('Stop', 'PermissionRequest', 'Interrupt')) {
    Assert-Equal (Get-MergeText @('SessionEnd@10', "$name@12")) 'ended@10' "終了から 2 秒以内の $name では、セッションを戻さない"
    Assert-Equal (Get-MergeText @("$name@12", 'SessionEnd@10')) 'ended@10' "$name の記録が 2 秒以内だけ新しいときは、終了にする"
    Assert-True ((Get-MergeText @('SessionEnd@10', "$name@12.1")) -like '*@12.1') "終了から 2 秒を過ぎた $name は当てる"
    Assert-True ((Get-MergeText @("$name@12.1", 'SessionEnd@10')) -like '*@12.1') "$name の記録が 2 秒より新しければ、古い終了で消さない"
}
# Hooks run in the background, so the result must be the same in every order
Assert-Equal (Get-OrderResults @('SessionStart@0.01', 'UserPromptSubmit@0', 'Stop@10', 'SessionEnd@10.005')) 'ended@10.005' '終了したセッションは、どの順で当てても終了'
Assert-Equal (Get-OrderResults @('UserPromptSubmit@0', 'Stop@10.005', 'SessionEnd@10')) 'ended@10' 'Stop の hook のほうがわずかに後に起動しても、どの順で当てても終了'
Assert-Equal (Get-OrderResults @('UserPromptSubmit@0', 'SessionEnd@10', 'SessionStart@11.01#t2', 'UserPromptSubmit@11#t2')) 'busy@11' '再開したセッションは、どの順で当てても実行中'
Assert-Equal (Get-OrderResults @('UserPromptSubmit@0', 'SessionEnd@10', 'UserPromptSubmit@11#t2', 'Stop@15#t2')) 'idle@15' '再開して完了したセッションは、どの順で当てても完了'
# A resumed session does not keep the previous Codex process (it runs in another one)
$again = Merge-AndonCodexState -Current $mark -Event (New-HookEvent 'UserPromptSubmit' -Turn 't9') -At 40 -HostInfo ([pscustomobject]@{ Pid = 200; Start = 6; Kind = 'terminal' })
Assert-Equal "$($again.Status)|$($again.HostPid)|$($again.HostStart)|$($again.HostKind)|$($again.Turn)|$($again.Cwd)" 'busy|200|6|terminal|t9|C:\work\c1' '再開したセッションには、調べ直した Codex のプロセスを書く'

function New-HostProc {
    param([int]$Id, [int]$Parent, [string]$Name, [int]$At, [string]$Cmd = '')
    return [pscustomobject]@{ ProcessId = $Id; ParentProcessId = $Parent; Name = $Name; CreationDate = $t0.AddSeconds($At); CommandLine = $Cmd }
}
$hostProcs = @(
    (New-HostProc 1 0 'Code.exe' 0 'Code.exe'),
    (New-HostProc 2 1 'codex.exe' 10 'codex.exe -c features.x=true app-server --analytics-default-enabled'),
    (New-HostProc 3 2 'pwsh.exe' 20), (New-HostProc 4 3 'powershell.exe' 21),
    (New-HostProc 11 0 'codex.exe' 5 'codex.exe app-server --listen unix:// --analytics-default-enabled --managed-daemon'),
    (New-HostProc 12 11 'pwsh.exe' 30), (New-HostProc 13 12 'powershell.exe' 31),
    (New-HostProc 21 0 'pwsh.exe' 1 'pwsh.exe'), (New-HostProc 22 21 'codex.exe' 40 'codex.exe -c approvals_reviewer=user'),
    (New-HostProc 23 22 'pwsh.exe' 41), (New-HostProc 24 23 'powershell.exe' 42),
    (New-HostProc 31 99 'powershell.exe' 60),
    (New-HostProc 41 42 'powershell.exe' 5), (New-HostProc 42 0 'codex.exe' 70 'codex.exe')
)
function Format-CodexHost { param($H) if (-not $H) { return 'null' } return '{0}|{1}' -f $H.Pid, $H.Kind }
Assert-Equal (Format-CodexHost (Find-AndonCodexHost -Processes $hostProcs -Id 4)) '2|vscode' 'VS Code の拡張機能の app-server（親が VS Code）は vscode'
Assert-Equal (Find-AndonCodexHost -Processes $hostProcs -Id 4).Start $t0.AddSeconds(10).ToUniversalTime().Ticks 'Codex のプロセスの起動時刻（UTC の Ticks）'
Assert-Equal (Format-CodexHost (Find-AndonCodexHost -Processes $hostProcs -Id 13)) '11|daemon' '共有のデーモンは daemon'
Assert-Equal (Format-CodexHost (Find-AndonCodexHost -Processes $hostProcs -Id 24)) '22|terminal' 'デーモンを使わない codex（-c で起動したものなど）は terminal'
Assert-Equal (Format-CodexHost (Find-AndonCodexHost -Processes $hostProcs -Id 31)) 'null' '親をたどれなければ見つからない'
Assert-Equal (Format-CodexHost (Find-AndonCodexHost -Processes $hostProcs -Id 41)) 'null' '子より後に起動した親（PID の使い回し）はたどらない'

# ---------------------------------------------------------------------------
Write-Host '== Codex の hook（andon-codex-hook.ps1）: hooks.json の入れ外し'
function Get-HooksField {
    <# The handlers in the groups of an event of the parsed hooks.json ($Root), or nothing (so that breaking it makes a FAIL instead of an exception) #>
    param($Root, [string]$EventName, [int]$Group = 0, [int]$Handler = 0, [string]$Field = 'command')
    try {
        $g = @($Root.hooks.$EventName)[$Group]
        if ($Field -eq 'matcher') { return [string]$g.matcher }
        return [string](@($g.hooks)[$Handler].$Field)
    }
    catch { return '' }
}
$hookCmd = Get-AndonCodexHookCommand -ScriptPath "C:\Users\O'Brien\andon\andon-codex-hook.ps1"
Assert-Equal $hookCmd "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File 'C:\Users\O''Brien\andon\andon-codex-hook.ps1'" 'パスは単一引用符で囲み、単一引用符は 2 つ重ねる'
$added = Add-AndonCodexHooks -Json '' -Command $hookCmd
$hj = ConvertFrom-Json $added
Assert-Equal (@($hj.hooks.PSObject.Properties.Name) -join ',') 'SessionStart,UserPromptSubmit,PermissionRequest,PreModelRequest,Stop,Interrupt,SessionEnd' '空の hooks.json に、7 つのイベントを足す'
Assert-Equal "$(Get-HooksField $hj 'Stop' -Field type)|$(Get-HooksField $hj 'Stop' -Field async)|$(Get-HooksField $hj 'Stop')" "command|True|$hookCmd" 'andon の hook は async（Codex は待たず、判断に関われない）'
Assert-Equal "$(Get-HooksField $hj 'SessionEnd' -Field timeout)|$(Get-HooksField $hj 'Stop' -Field timeout)" '3|30' 'SessionEnd の待ち時間は、上限の 3 秒'
Assert-True (Test-AndonCodexHooks $added) '足したら andon の hook がある'
$userHooks = '{"description":"mine","hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"python3 check.py","timeout":30}]}],"Stop":[{"hooks":[{"type":"command","command":"notify.cmd"}]}]}}'
Assert-Equal @(Get-MissingCodexHooks $added).Count 0 '全イベントの登録を確認する'
$hj.hooks.PSObject.Properties.Remove('PreModelRequest')
$partial = ConvertTo-AndonCodexHooksText $hj
Assert-Equal (@(Get-MissingCodexHooks $partial) -join ',') 'PreModelRequest' '旧設定の不足を特定する'
$fixed = Add-AndonCodexHooks $partial $hookCmd -MissingOnly
Assert-Equal @(Get-MissingCodexHooks $fixed).Count 0 '不足分を補う'
Assert-Equal (Add-AndonCodexHooks $fixed $hookCmd -MissingOnly) $fixed '再修復で設定を変えない'
Assert-Equal (Add-AndonCodexHooks '' $hookCmd -MissingOnly) '' '連携を外した後は修復で有効にしない'
$added = Add-AndonCodexHooks -Json $userHooks -Command $hookCmd
$hj = ConvertFrom-Json $added
Assert-Equal $hj.description 'mine' 'ほかの項目を残す'
Assert-Equal "$(Get-HooksField $hj 'PreToolUse' -Field matcher)|$(Get-HooksField $hj 'PreToolUse')|$(Get-HooksField $hj 'PreToolUse' -Field timeout)" 'Bash|python3 check.py|30' 'ほかのイベントの hook を残す'
Assert-Equal "$(@($hj.hooks.Stop).Count)|$(Get-HooksField $hj 'Stop')" '2|notify.cmd' '同じイベントのほかの hook は先頭のまま、andon の組を最後に足す（信頼を保つ）'
Assert-True (Test-AndonCodexHandler (@(@($hj.hooks.Stop)[1].hooks)[0])) '最後の組が andon の hook'
$again = Add-AndonCodexHooks -Json $added -Command ($hookCmd.Replace('andon\', 'andon2\'))
$hj = ConvertFrom-Json $again
Assert-Equal "$(@($hj.hooks.Stop).Count)|$((Get-HooksField $hj 'Stop' -Group 1).Contains('andon2'))" '2|True' 'もう一度足すと、andon の分を入れ直す（重ならない）'
$removed = Remove-AndonCodexHooks -Json $added
$hj = ConvertFrom-Json $removed
Assert-Equal (@($hj.hooks.PSObject.Properties.Name) -join ',') 'PreToolUse,Stop' 'andon の hook だけを消し、andon の分だけだったイベントは消す'
Assert-Equal "$(@($hj.hooks.Stop).Count)|$(Get-HooksField $hj 'Stop')" '1|notify.cmd' '消しても、ほかの hook は残す'
Assert-True (-not (Test-AndonCodexHooks $removed)) '消したら andon の hook はない'
$mixed = '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"a.cmd"},{"type":"command","command":"powershell.exe -File C:\\x\\andon-codex-hook.ps1"}]}]}}'
$hj = ConvertFrom-Json (Remove-AndonCodexHooks -Json $mixed)
Assert-Equal "$(@(@($hj.hooks.Stop)[0].hooks).Count)|$(Get-HooksField $hj 'Stop')" '1|a.cmd' '同じ組のほかの handler は残す'
Assert-Throws { Add-AndonCodexHooks -Json '{ broken' -Command $hookCmd } '読めない hooks.json には足さない（例外）'
Assert-Throws { Add-AndonCodexHooks -Json '[1,2]' -Command $hookCmd } 'オブジェクトでない hooks.json には足さない（例外）'
Assert-Throws { Add-AndonCodexHooks -Json '{"hooks":[1]}' -Command $hookCmd } 'hooks がオブジェクトでなければ足さない（例外）'
Assert-True (-not (Test-AndonCodexHooks '{ broken')) '読めなければ、andon の hook はないとみなす'

# Adding again, and hooks that move when andon's hook is removed (D-116). Codex remembers which hooks are trusted by their position in the event
$around = '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"first.cmd"}]},{"hooks":[{"type":"command","command":"powershell.exe -File C:\\old\\andon-codex-hook.ps1"}]},{"hooks":[{"type":"command","command":"after.cmd"}]}],"PostToolUse":[{"hooks":[{"type":"command","command":"powershell.exe -File C:\\old\\andon-codex-hook.ps1"}]},{"hooks":[{"type":"command","command":"tool.cmd"}]}]}}'
Assert-Equal ((Get-AndonCodexHooksShifted $around) -join ',') 'Stop,PostToolUse' 'andon の hook の後ろに、ほかの hook があるイベントを見つける'
$hj = ConvertFrom-Json (Add-AndonCodexHooks -Json $around -Command $hookCmd)
Assert-Equal "$(Get-HooksField $hj 'Stop' -Group 0)|$(Get-HooksField $hj 'Stop' -Group 1)|$(Get-HooksField $hj 'Stop' -Group 2)" "first.cmd|$hookCmd|after.cmd" '足し直すときは、andon の hook をその場で書き換え、前後の hook を動かさない'
Assert-Equal "$(@($hj.hooks.PostToolUse).Count)|$(Get-HooksField $hj 'PostToolUse')" '1|tool.cmd' 'andon が使わなくなったイベントに残った andon の hook は消す'
$dup = '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"x\\andon-codex-hook.ps1"}]},{"hooks":[{"type":"command","command":"y\\andon-codex-hook.ps1"}]}]}}'
$hj = ConvertFrom-Json (Add-AndonCodexHooks -Json $dup -Command $hookCmd)
Assert-Equal "$(@($hj.hooks.Stop).Count)|$(Get-HooksField $hj 'Stop')" "1|$hookCmd" 'andon の hook が 2 つあれば、最初の 1 つだけを残して書き換える'
Assert-Equal @(Get-AndonCodexHooksShifted (Add-AndonCodexHooks -Json $userHooks -Command $hookCmd)).Count 0 'andon の hook が最後なら、外しても詰まる hook はない'
$sameGroup = '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"x\\andon-codex-hook.ps1"},{"type":"command","command":"b.cmd"}]}]}}'
Assert-Equal ((Get-AndonCodexHooksShifted $sameGroup) -join ',') 'Stop' '同じ組の中で、andon の hook の後ろにほかの hook があっても見つける'
Assert-Equal @(Get-AndonCodexHooksShifted '{ broken').Count 0 '読めなければ、詰まる hook はないとみなす'

$hooksTmp = Join-Path ([IO.Path]::GetTempPath()) ('andon-hooks-' + [guid]::NewGuid().ToString('N'))
try {
    $hp = Join-Path $hooksTmp 'hooks.json'
    Set-AndonCodexHooks -Enabled $true -Path $hp -Command $hookCmd
    Assert-True (Test-AndonCodexHooks (Read-AndonCodexHooksFile -Path $hp)) 'hooks.json がなければ、作って足す'
    Assert-True (-not (Test-Path -LiteralPath "$hp.andon-backup")) 'もとの hooks.json がなければ、写しは作らない'
    [IO.File]::WriteAllText($hp, $partial)
    Set-AndonCodexHooks -Enabled $true -Path $hp -Command $hookCmd -MissingOnly
    Assert-Equal @(Get-MissingCodexHooks (Read-AndonCodexHooksFile $hp)).Count 0 '修復で不足分をファイルに追加する'
    Assert-Equal ([IO.File]::ReadAllText("$hp.andon-backup")) $partial '修復前の設定を保存する'
    [IO.File]::WriteAllText($hp, $userHooks)
    Set-AndonCodexHooks -Enabled $true -Path $hp -Command $hookCmd
    $backupText = ''
    if (Test-Path -LiteralPath "$hp.andon-backup") { $backupText = [IO.File]::ReadAllText("$hp.andon-backup") }
    Assert-Equal $backupText $userHooks '書き換える前に、写しを作る'
    $bytes = [IO.File]::ReadAllBytes($hp)
    Assert-True (-not ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB)) 'hooks.json は BOM なしで書く'
    Set-AndonCodexHooks -Enabled $false -Path $hp -Command ''
    $hj = ConvertFrom-Json (Read-AndonCodexHooksFile -Path $hp)
    Assert-Equal "$(Test-AndonCodexHooks (Read-AndonCodexHooksFile -Path $hp))|$($hj.description)" 'False|mine' '外すと、andon の hook だけを消す'
    [IO.File]::WriteAllText($hp, '{ broken')
    Assert-Throws { Set-AndonCodexHooks -Enabled $true -Path $hp -Command $hookCmd } '読めない hooks.json には足さない'
    Set-AndonCodexHooks -Enabled $false -Path $hp -Command ''
    Assert-Equal ([IO.File]::ReadAllText($hp)) '{ broken' '読めない hooks.json は書き換えない'
}
finally { Remove-Item -LiteralPath $hooksTmp -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host '== @( ) around a function that returns its list with "return ,"'
# Such a list stays one item in @( ), so a loop over it gets the list instead of the items
$listFunctions = @{}
$wrapped = New-Object System.Collections.Generic.List[string]
$scriptAsts = [ordered]@{}
foreach ($scriptName in 'andon.ps1', 'install.ps1', 'andon-codex-hook.ps1', 'andon-claude-hook.ps1', 'andon-device-bridge.ps1') {
    $scriptAsts[$scriptName] = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root $scriptName), [ref]$null, [ref]$null)
    foreach ($fn in $scriptAsts[$scriptName].FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
        if (@($fn.FindAll({ param($n) $n -is [System.Management.Automation.Language.ReturnStatementAst] -and $n.Pipeline -and $n.Pipeline.Extent.Text.StartsWith(',') }, $true)).Count) { $listFunctions[$fn.Name] = $true }
    }
}
foreach ($scriptName in $scriptAsts.Keys) {
    foreach ($array in $scriptAsts[$scriptName].FindAll({ param($n) $n -is [System.Management.Automation.Language.ArrayExpressionAst] }, $true)) {
        foreach ($statement in $array.SubExpression.Statements) {
            if ($statement -isnot [System.Management.Automation.Language.PipelineAst] -or $statement.PipelineElements.Count -ne 1) { continue }
            $command = $statement.PipelineElements[0]
            if ($command -is [System.Management.Automation.Language.CommandAst] -and $listFunctions.ContainsKey([string]$command.GetCommandName())) { $wrapped.Add("${scriptName}:$($command.Extent.StartLineNumber) $($command.GetCommandName())") }
        }
    }
}
Assert-True ($listFunctions.Count -ge 5) 'The functions that return their list with a comma are found'
Assert-Equal ($wrapped -join ' | ') '' 'None of them is called inside @( )'

Write-Host '== install.ps1: アンインストールで Codex の hook と記録を消す'
Assert-True ((Get-AndonPayload) -contains 'andon-codex-hook.ps1') '配るファイルに、Codex の hook のスクリプトを入れる'
$unTmp = Join-Path ([IO.Path]::GetTempPath()) ('andon-uninstall-codex-' + [guid]::NewGuid().ToString('N'))
try {
    $hp = Join-Path $unTmp 'codex\hooks.json'
    New-Item -ItemType Directory -Path (Split-Path -Parent $hp) -Force | Out-Null
    [IO.File]::WriteAllText($hp, $userHooks)
    Set-AndonCodexHooks -Enabled $true -Path $hp -Command $hookCmd
    $dataDir = Join-Path $unTmp 'andon'
    New-Item -ItemType Directory -Path (Join-Path $dataDir 'codex') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $dataDir 'codex\s1.json'), '{}')
    $lines = Remove-AndonCodexData -HookScript (Join-Path $root 'andon-codex-hook.ps1') -DataDir $dataDir -HooksPath $hp
    $hj = ConvertFrom-Json (Read-AndonCodexHooksFile -Path $hp)
    Assert-Equal "$(Test-AndonCodexHooks (Read-AndonCodexHooksFile -Path $hp))|$(Get-HooksField $hj 'PreToolUse')" 'False|python3 check.py' 'アンインストールで andon の hook だけを消し、ほかの hook は残す'
    Assert-Equal "$(Test-Path -LiteralPath $dataDir)|$(@($lines).Count)" 'False|2' 'アンインストールで記録のフォルダを消し、消したものを知らせる'
    $lines = Remove-AndonCodexData -HookScript (Join-Path $root 'andon-codex-hook.ps1') -DataDir $dataDir -HooksPath $hp
    Assert-Equal @($lines).Count 0 '消すものがなければ、何も知らせない'
    # The installer goes through the lines in this form. Uninstalling failed when there was nothing to remove, because the one "line" was an empty array (0.3.0 to 0.6.1)
    $loop = { param($Hooks, $Data) $n = 0; foreach ($line in @(Remove-AndonCodexData -HookScript (Join-Path $root 'andon-codex-hook.ps1') -DataDir $Data -HooksPath $Hooks)) { if ($line -isnot [string]) { return "not a line: $($line.GetType().Name)" }; $n++ }; return $n }
    Assert-Equal (& $loop (Join-Path $unTmp 'no-hooks.json') (Join-Path $unTmp 'no-data')) 0 'Uninstalling goes on when there is nothing to remove'
    [IO.File]::WriteAllText($hp, $userHooks)
    Set-AndonCodexHooks -Enabled $true -Path $hp -Command $hookCmd
    New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
    Assert-Equal (& $loop $hp $dataDir) 2 'Each thing that was removed is a line of its own'
    [IO.File]::WriteAllText($hp, $around)
    $lines = Remove-AndonCodexData -HookScript (Join-Path $root 'andon-codex-hook.ps1') -DataDir $dataDir -HooksPath $hp
    Assert-True (@($lines | Where-Object { $_.StartsWith('注意:') -and $_.Contains('Stop、PostToolUse') -and $_.Contains('/hooks') }).Count -eq 1) 'アンインストールで、後ろの hook が詰まるときは、信頼し直すよう知らせる'
    [IO.File]::WriteAllText($hp, '{ broken')
    $lines = Remove-AndonCodexData -HookScript (Join-Path $root 'andon-codex-hook.ps1') -DataDir $dataDir -HooksPath $hp
    Assert-Equal "$(@($lines).Count)|$([IO.File]::ReadAllText($hp))" '0|{ broken' '読めない hooks.json は書き換えない（andon の hook はないとみなす）'
    $lines = Remove-AndonCodexData -HookScript (Join-Path $unTmp 'missing.ps1') -DataDir $dataDir -HooksPath $hp
    Assert-Equal @($lines).Count 0 'hook のスクリプトがなければ、hooks.json に触れない'
}
finally { Remove-Item -LiteralPath $unTmp -Recurse -Force -ErrorAction SilentlyContinue }

# ---------------------------------------------------------------------------
Write-Host '== Codex の hook（andon-codex-hook.ps1）: 記録を書く'
# From here on, do not touch the mutex of the running andon and hooks (Remove-AndonCodexData above loads the hook script again and resets the name)
$script:AndonCodexLockName = 'Local\andon-codex-test-' + [guid]::NewGuid().ToString('N')
$stateTmp = Join-Path ([IO.Path]::GetTempPath()) ('andon-codex-' + [guid]::NewGuid().ToString('N'))
try {
    $lookups = @{ Count = 0 }
    $getProcs = { $lookups.Count++; $hostProcs }.GetNewClosure()
    Invoke-AndonCodexHook -Payload (New-HookPayload 'SessionStart') -StateDir $stateTmp -At 100 -GetProcesses $getProcs -SelfId 4
    $rec = Read-AndonCodexState -Path (Join-Path $stateTmp 's1.json')
    Assert-Equal "$($rec.Status)|$($rec.HostPid)|$($rec.HostKind)|$($lookups.Count)" 'idle|2|vscode|1' '最初のイベントで、Codex のプロセスを調べて記録を書く'
    Invoke-AndonCodexHook -Payload (New-HookPayload 'UserPromptSubmit') -StateDir $stateTmp -At 200 -GetProcesses $getProcs -SelfId 4 -IsAlive { $true }
    $rec = Read-AndonCodexState -Path (Join-Path $stateTmp 's1.json')
    Assert-Equal "$($rec.Status)|$($rec.HostPid)|$($lookups.Count)" 'busy|2|1' '2 回目からは、Codex のプロセスを調べない'
    $raw = [IO.File]::ReadAllText((Join-Path $stateTmp 's1.json'))
    Assert-True (-not $raw.Contains('prompt') -and -not $raw.Contains('transcript')) '記録に、プロンプトや会話の記録の場所を書かない'
    Invoke-AndonCodexHook -Payload (New-HookPayload 'PreToolUse') -StateDir $stateTmp -At 300 -GetProcesses $getProcs -SelfId 4
    Assert-Equal (Read-AndonCodexState -Path (Join-Path $stateTmp 's1.json')).At ([long]200) '使わないイベントでは書かない'
    Invoke-AndonCodexHook -Payload (New-HookPayload 'SessionEnd') -StateDir $stateTmp -At 400 -GetProcesses $getProcs -SelfId 4
    $raw = [string](Get-Content -LiteralPath (Join-Path $stateTmp 's1.json') -Raw -Encoding UTF8 -ErrorAction SilentlyContinue)
    Assert-Equal "$raw|$($lookups.Count)" '{"SessionId":"s1","Status":"ended","At":400}|1' 'SessionEnd で、記録を終了の印に置き換える。Codex のプロセスは調べない'
    Invoke-AndonCodexHook -Payload (New-HookPayload 'UserPromptSubmit' -Turn 't2') -StateDir $stateTmp -At 500 -GetProcesses $getProcs -SelfId 4
    $rec = Read-AndonCodexState -Path (Join-Path $stateTmp 's1.json')
    Assert-Equal "$($rec.Status)|$($rec.At)|$($rec.HostPid)|$($lookups.Count)" 'busy|500|2|2' '終了のあとに同じ ID で再開したら、Codex のプロセスを調べ直して記録を書く'
    $nowResume = [datetime]::new(1000, [DateTimeKind]::Utc).AddDays(2)
    foreach ($first in 'SessionStart', 'UserPromptSubmit') {
        $pathOld = Join-Path $stateTmp 'old.json'
        $old = Merge-AndonCodexState $null (ConvertFrom-AndonCodexHookEvent (New-HookPayload 'UserPromptSubmit' 'old')) 10 $hostInfo
        Write-AndonCodexState -Path $pathOld -State $old
        Invoke-AndonCodexHook (New-HookPayload $first 'old') $stateTmp $nowResume.Ticks { $hostProcs } 24 -IsAlive { $false }
        $resumed = Read-AndonCodexState $pathOld
        Assert-Equal "$($resumed.HostPid)|$($resumed.HostKind)" '22|terminal' "終了記録がなくても $first で再開先を調べる"
        $readBack = Read-CodexSessions $stateTmp $nowResume { param($id, $start) $id -eq 22 }
        Assert-True ($readBack.Key -contains 'codex:old') '再開した記録を生存確認で削除しない'
        Remove-Item -LiteralPath $pathOld
    }
    $freshDir = Join-Path $stateTmp 'fresh'
    Invoke-AndonCodexHook -Payload (New-HookPayload 'SessionEnd') -StateDir $freshDir -At 600 -GetProcesses $getProcs -SelfId 4
    Assert-Equal "$((Read-AndonCodexState -Path (Join-Path $freshDir 's1.json')).Status)|$($lookups.Count)" 'ended|2' '記録のフォルダも記録もまだなくても、Codex のプロセスを調べずに、終了の印を書く'
    Assert-Equal @(Get-ChildItem -LiteralPath $stateTmp -Filter '*.tmp').Count 0 '一時ファイルを残さない'

    # Runs it as a real child process (with JSON on standard input, as Codex does). It prints nothing, exits with 0, and writes the record
    $savedLocal = $env:LOCALAPPDATA
    $savedEncoding = $OutputEncoding
    try {
        $env:LOCALAPPDATA = $stateTmp
        # Windows PowerShell 5.1 sends ASCII to native commands, so use UTF-8 (Codex passes UTF-8)
        $OutputEncoding = New-Object System.Text.UTF8Encoding($false)
        $payloadJson = '{"session_id":"child-1","hook_event_name":"UserPromptSubmit","cwd":"C:\\work\\日本語","turn_id":"t9","prompt":"secret"}'
        $hookOut = $payloadJson | & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $root 'andon-codex-hook.ps1')
        $hookExit = $LASTEXITCODE
    }
    finally { $env:LOCALAPPDATA = $savedLocal; $OutputEncoding = $savedEncoding }
    $rec = Read-AndonCodexState -Path (Join-Path $stateTmp 'andon\codex\child-1.json')
    Assert-Equal "$hookExit|$(($hookOut -join '').Length)" '0|0' 'hook として動かすと、何も出力せず、終了コード 0'
    Assert-Equal "$($rec.Status)|$($rec.Cwd)" 'busy|C:\work\日本語' 'hook として動かすと、記録を書く（日本語の作業フォルダも読める）'
    Assert-True (-not ([IO.File]::ReadAllText((Join-Path $stateTmp 'andon\codex\child-1.json'))).Contains('secret')) 'hook として動かしても、プロンプトを書かない'
    $hookOut = '{ broken' | & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $root 'andon-codex-hook.ps1')
    Assert-Equal "$LASTEXITCODE|$(($hookOut -join '').Length)" '0|0' '読めない入力でも、何も出力せず、終了コード 0'
}
finally { Remove-Item -LiteralPath $stateTmp -Recurse -Force -ErrorAction SilentlyContinue }

# ---------------------------------------------------------------------------
Write-Host '== Codex の hook（andon-codex-hook.ps1）: 同時に動いたときと、記録が読まれているとき'
function Start-Aside {
    <# Runs $Script in another thread. Waits until Ready in $Shared (a synchronized hashtable) is set #>
    param([scriptblock]$Script, [hashtable]$Shared)
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($Script.ToString()).AddArgument($Shared)
    $handle = $ps.BeginInvoke()
    for ($i = 0; $i -lt 500 -and -not $Shared.Ready; $i++) { Start-Sleep -Milliseconds 10 }
    return [pscustomobject]@{ Ps = $ps; Handle = $handle }
}
function Stop-Aside { param($Aside) try { [void]$Aside.Ps.EndInvoke($Aside.Handle) } finally { $Aside.Ps.Dispose() } }
# Keeps the record open without sharing (like an older andon or hook, antivirus software and so on)
$holdRecord = {
    param($Shared)
    $fs = New-Object IO.FileStream($Shared.Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    $Shared.Ready = $true
    Start-Sleep -Milliseconds $Shared.Ms
    $fs.Dispose()
}
# Another hook holds the mutex
$holdLock = {
    param($Shared)
    $m = New-Object System.Threading.Mutex($false, $Shared.Name)
    if (-not $m.WaitOne(10000)) { return }
    $Shared.Ready = $true
    Start-Sleep -Milliseconds $Shared.Ms
    # While holding it, deletes the record (andon), or changes it to something unreadable or to $Shared.Text
    if ($Shared.Delete) { [IO.File]::Delete($Shared.Delete) }
    if ($Shared.Break) { [IO.File]::WriteAllText($Shared.Break, '{ broken') }
    if ($Shared.Text) { [IO.File]::WriteAllText($Shared.Path, $Shared.Text) }
    $Shared.Released = $true
    if (-not $Shared.Abandon) { $m.ReleaseMutex() }
    $m.Dispose()
}
$raceTmp = Join-Path ([IO.Path]::GetTempPath()) ('andon-codex-race-' + [guid]::NewGuid().ToString('N'))
$savedEap = $ErrorActionPreference
try {
    New-Item -ItemType Directory -Path $raceTmp -Force | Out-Null
    # The hook and andon do not change $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $racePath = Join-Path $raceTmp 's1.json'
    $raceNow = New-Object datetime(1, 1, 3, 0, 0, 0, [DateTimeKind]::Utc)   # Because the times of the records (At) are small numbers such as 100
    function Get-RaceText { $r = Read-AndonCodexState -Path $racePath; if (-not $r) { return 'null' } return "$($r.Status)|$($r.At)" }
    function Get-RaceTmpCount { return @(Get-ChildItem -LiteralPath $raceTmp -Filter '*.tmp').Count }

    # Another hook writes while the Codex process is being looked up
    Invoke-AndonCodexHook -Payload (New-HookPayload 'SessionStart') -StateDir $raceTmp -At 100 -SelfId 4 -GetProcesses {
        Invoke-AndonCodexHook -Payload (New-HookPayload 'UserPromptSubmit') -StateDir $raceTmp -At 200 -SelfId 4 -GetProcesses { $hostProcs }
        $hostProcs
    }
    Assert-Equal (Get-RaceText) 'busy|200' 'プロセスを探すあいだに別の hook が書いた新しい状態を、SessionStart で上書きしない'
    Remove-Item -LiteralPath $racePath -Force
    Invoke-AndonCodexHook -Payload (New-HookPayload 'UserPromptSubmit') -StateDir $raceTmp -At 100 -SelfId 4 -GetProcesses {
        Invoke-AndonCodexHook -Payload (New-HookPayload 'SessionStart') -StateDir $raceTmp -At 200 -SelfId 4 -GetProcesses { $hostProcs }
        $hostProcs
    }
    Assert-Equal (Get-RaceText) 'busy|100' 'プロセスを探すあいだに、後に起動した SessionStart が先に書いても、実行中にする'
    # The session ends while the first event is looking up the process
    Remove-Item -LiteralPath $racePath -Force
    Invoke-AndonCodexHook -Payload (New-HookPayload 'UserPromptSubmit') -StateDir $raceTmp -At 100 -SelfId 4 -GetProcesses {
        Invoke-AndonCodexHook -Payload (New-HookPayload 'SessionEnd') -StateDir $raceTmp -At 200 -GetProcesses { }
        $hostProcs
    }
    Assert-Equal (Get-RaceText) 'ended|200' '最初のイベントがプロセスを探すあいだにセッションが終わったら、実行中に戻さない'
    # The hook of the previous end writes late, after the session was resumed
    Invoke-AndonCodexHook -Payload (New-HookPayload 'UserPromptSubmit' -Turn 't2') -StateDir $raceTmp -At 400 -SelfId 4 -GetProcesses { $hostProcs }
    Invoke-AndonCodexHook -Payload (New-HookPayload 'SessionEnd') -StateDir $raceTmp -At 300 -GetProcesses { }
    Assert-Equal "$(Get-RaceText)|$((Read-AndonCodexState -Path $racePath).HostPid)" 'busy|400|2' '遅れて届いた終了では、再開したあとの記録を消さない'
    Remove-Item -LiteralPath $racePath -Force
    Invoke-AndonCodexHook -Payload (New-HookPayload 'UserPromptSubmit') -StateDir $raceTmp -At 100 -SelfId 4 -GetProcesses { $hostProcs }

    # Waits while another hook is writing
    $shared = [hashtable]::Synchronized(@{ Ready = $false; Released = $false; Name = $script:AndonCodexLockName; Ms = 400 })
    $aside = Start-Aside -Script $holdLock -Shared $shared
    Invoke-AndonCodexHook -Payload (New-HookPayload 'Stop') -StateDir $raceTmp -At 300 -GetProcesses { }
    Assert-Equal "$($shared.Ready)|$($shared.Released)|$(Get-RaceText)" 'True|True|idle|300' '別の hook が書き終わるのを待ってから書く'
    Stop-Aside $aside
    # Writes even if a hook that was stopped while writing (it ended without releasing the mutex) is left behind
    $shared = [hashtable]::Synchronized(@{ Ready = $false; Name = $script:AndonCodexLockName; Ms = 0; Abandon = $true })
    $keep = New-Object System.Threading.Mutex($false, $script:AndonCodexLockName)   # Keep the name, so that it can be seen that it ended without releasing it
    Stop-Aside (Start-Aside -Script $holdLock -Shared $shared)
    Invoke-AndonCodexHook -Payload (New-HookPayload 'UserPromptSubmit' -Turn 't2') -StateDir $raceTmp -At 400 -GetProcesses { }
    Assert-Equal (Get-RaceText) 'busy|400' 'ミューテックスを放さずに終わった hook があっても書く'
    # After writing, and after andon has read, another process can take it at once
    $tryLock = { param($Shared) $m = New-Object System.Threading.Mutex($false, $Shared.Name); $Shared.Got = $m.WaitOne(0); if ($Shared.Got) { $m.ReleaseMutex() }; $m.Dispose() }
    $shared = [hashtable]::Synchronized(@{ Ready = $true; Got = $null; Name = $script:AndonCodexLockName })
    Stop-Aside (Start-Aside -Script $tryLock -Shared $shared)
    Assert-Equal $shared.Got $true 'hook は、書いたらミューテックスを放す'
    $null = Read-CodexSessions -Dir $raceTmp -Now $raceNow -StaleHours 48 -IsAlive $null
    Stop-Aside (Start-Aside -Script $tryLock -Shared $shared)
    Assert-Equal $shared.Got $true 'andon は、読んだらミューテックスを放す'
    $keep.Dispose()
    # If it does not become free, stop waiting and write (better than losing the event)
    $shared = [hashtable]::Synchronized(@{ Ready = $false; Released = $false; Name = $script:AndonCodexLockName; Ms = 3000 })
    $aside = Start-Aside -Script $holdLock -Shared $shared
    Invoke-AndonCodexHook -Payload (New-HookPayload 'Stop' -Turn 't2') -StateDir $raceTmp -At 500 -GetProcesses { }
    Assert-Equal "$($shared.Released)|$(Get-RaceText)" 'False|idle|500' 'ミューテックスが空かなくても、決まった時間で待つのをやめて書く'
    # andon does not read while a hook is writing (it throws, keeps the current list, and reads again the next time)
    Assert-Throws { Read-CodexSessions -Dir $raceTmp -Now $raceNow -StaleHours 48 -IsAlive $null } '記録を書いている途中なら、andon は読まずに例外にする'
    Stop-Aside $aside
    Assert-Equal @(Read-CodexSessions -Dir $raceTmp -Now $raceNow -StaleHours 48 -IsAlive $null).Count 1 '書き終わったら読める'

    # Writes while it is being read
    $shared = [hashtable]::Synchronized(@{ Ready = $false; Path = $racePath; Ms = 200 })
    $aside = Start-Aside -Script $holdRecord -Shared $shared
    Invoke-AndonCodexHook -Payload (New-HookPayload 'UserPromptSubmit' -Turn 't3') -StateDir $raceTmp -At 600 -GetProcesses { }
    Stop-Aside $aside
    Assert-Equal "$(Get-RaceText)|$(Get-RaceTmpCount)" 'busy|600|0' '記録が一瞬読まれていても、イベントを失わず、一時ファイルを残さない'
    $fs = New-Object IO.FileStream($racePath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    $failed = $false
    try { Invoke-AndonCodexHook -Payload (New-HookPayload 'Stop' -Turn 't3') -StateDir $raceTmp -At 700 -GetProcesses { } }
    catch { $failed = $true }
    finally { $fs.Dispose() }
    Assert-Equal "$failed|$(Get-RaceText)|$(Get-RaceTmpCount)" 'True|busy|600|0' 'ずっと読まれていて書けなければ例外にし、一時ファイルを残さない'
    $fs = New-Object IO.FileStream($racePath, [IO.FileMode]::Open, [IO.FileAccess]::Write, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    try { Assert-Equal (Get-RaceText) 'busy|600' '記録を読むとき、ほかのプロセスの書き込みと置き換えを許す' }
    finally { $fs.Dispose() }
    $shared = [hashtable]::Synchronized(@{ Ready = $false; Path = $racePath; Ms = 200 })
    $aside = Start-Aside -Script $holdRecord -Shared $shared
    Invoke-AndonCodexHook -Payload (New-HookPayload 'SessionEnd') -StateDir $raceTmp -At 800 -GetProcesses { }
    Stop-Aside $aside
    Assert-Equal "$(Get-RaceText)|$(Get-RaceTmpCount)" 'ended|800|0' '記録が一瞬読まれていても、SessionEnd で終了の印にする'

    # The record disappears while waiting for the mutex (andon deleted the record of a session whose Codex process has ended)
    Invoke-AndonCodexHook -Payload (New-HookPayload 'UserPromptSubmit' -Turn 't4') -StateDir $raceTmp -At 900 -SelfId 4 -GetProcesses { $hostProcs }
    Assert-Equal "$(Get-RaceText)|$((Read-AndonCodexState -Path $racePath).HostPid)" 'busy|900|2' '（準備）Codex のプロセスが分かっている記録がある'
    $shared = [hashtable]::Synchronized(@{ Ready = $false; Released = $false; Name = $script:AndonCodexLockName; Ms = 300; Delete = $racePath })
    $aside = Start-Aside -Script $holdLock -Shared $shared
    Invoke-AndonCodexHook -Payload (New-HookPayload 'Stop' -Turn 't4') -StateDir $raceTmp -At 890 -SelfId 4 -GetProcesses { $hostProcs }
    Stop-Aside $aside
    Assert-Equal "$($shared.Released)|$(Get-RaceText)|$(Get-RaceTmpCount)" 'True|null|0' '待つあいだに消された記録を、作り直さない'
    # The first event of a session without a record is written. A record that became unreadable is written again
    Invoke-AndonCodexHook -Payload (New-HookPayload 'UserPromptSubmit' -Turn 't5') -StateDir $raceTmp -At 1000 -SelfId 4 -GetProcesses { $hostProcs }
    Assert-Equal (Get-RaceText) 'busy|1000' '消されたあとの新しいイベントは、記録を作る'
    $shared = [hashtable]::Synchronized(@{ Ready = $false; Released = $false; Name = $script:AndonCodexLockName; Ms = 300; Break = $racePath })
    $aside = Start-Aside -Script $holdLock -Shared $shared
    Invoke-AndonCodexHook -Payload (New-HookPayload 'Stop' -Turn 't5') -StateDir $raceTmp -At 1100 -SelfId 4 -GetProcesses { $hostProcs }
    Stop-Aside $aside
    Assert-Equal "$($shared.Released)|$(Get-RaceText)" 'True|idle|1100' '待つあいだに読めない中身になった記録は、書き直す'
    # While waiting for the mutex, the hook of SessionEnd writes the ended mark (an event that arrives at the same time as Codex is closed. #8)
    $shared = [hashtable]::Synchronized(@{ Ready = $false; Released = $false; Name = $script:AndonCodexLockName; Ms = 300; Path = $racePath; Text = '{"SessionId":"s1","Status":"ended","At":1200}' })
    $aside = Start-Aside -Script $holdLock -Shared $shared
    Invoke-AndonCodexHook -Payload (New-HookPayload 'Stop' -Turn 't5') -StateDir $raceTmp -At 1210 -SelfId 4 -GetProcesses { $hostProcs }
    Stop-Aside $aside
    Assert-Equal "$($shared.Released)|$(Get-RaceText)" 'True|ended|1200' '待つあいだにセッションが終わったら、同時に届いたイベントで戻さない'
    # Even if andon cleans up an old ended mark while waiting for the mutex, the first event after resuming is written
    $shared = [hashtable]::Synchronized(@{ Ready = $false; Released = $false; Name = $script:AndonCodexLockName; Ms = 300; Delete = $racePath })
    $aside = Start-Aside -Script $holdLock -Shared $shared
    Invoke-AndonCodexHook -Payload (New-HookPayload 'UserPromptSubmit' -Turn 't6') -StateDir $raceTmp -At 1300 -SelfId 4 -GetProcesses { $hostProcs }
    Stop-Aside $aside
    Assert-Equal "$($shared.Released)|$(Get-RaceText)|$((Read-AndonCodexState -Path $racePath).HostPid)" 'True|busy|1300|2' '待つあいだに終了の印が片付けられても、再開したセッションを書く'
    # While waiting for the mutex, the previous ended mark is written, and a newer event resumes the session. The previous Codex process is not kept,
    # and it has not been looked up, so 0 is written, and the next event looks it up
    $shared = [hashtable]::Synchronized(@{ Ready = $false; Released = $false; Name = $script:AndonCodexLockName; Ms = 300; Path = $racePath; Text = '{"SessionId":"s1","Status":"ended","At":1400}' })
    $aside = Start-Aside -Script $holdLock -Shared $shared
    Invoke-AndonCodexHook -Payload (New-HookPayload 'UserPromptSubmit' -Turn 't7') -StateDir $raceTmp -At 1500 -SelfId 4 -GetProcesses { $hostProcs } -IsAlive { $true }
    Stop-Aside $aside
    Assert-Equal "$($shared.Released)|$(Get-RaceText)|$((Read-AndonCodexState -Path $racePath).HostPid)" 'True|busy|1500|0' '待つあいだに前の終了が書かれても、再開したセッションを書き、前の Codex のプロセスを引き継がない'
    Invoke-AndonCodexHook -Payload (New-HookPayload 'Stop' -Turn 't7') -StateDir $raceTmp -At 1600 -SelfId 4 -GetProcesses { $hostProcs }
    Assert-Equal "$(Get-RaceText)|$((Read-AndonCodexState -Path $racePath).HostPid)" 'idle|1600|2' 'Codex のプロセスが分からない記録は、次のイベントで調べ直す'
    Remove-Item -LiteralPath $racePath -Force

    # andon cleans up temporary files of hooks that were stopped halfway. New ones stay, because they may still be in use
    foreach ($n in @('old', 'new')) { [IO.File]::WriteAllText((Join-Path $raceTmp "s9.json.$n.tmp"), '{}') }
    [IO.File]::SetLastWriteTimeUtc((Join-Path $raceTmp 's9.json.old.tmp'), [datetime]::UtcNow.AddHours(-2))
    $null = Read-CodexSessions -Dir $raceTmp -Now (Get-Date) -IsAlive $null
    Assert-Equal (@(Get-ChildItem -LiteralPath $raceTmp -Filter '*.tmp' -Name) -join ',') 's9.json.new.tmp' 'andon は、古い一時ファイルだけを消す'
}
finally {
    $ErrorActionPreference = $savedEap
    Remove-Item -LiteralPath $raceTmp -Recurse -Force -ErrorAction SilentlyContinue
}

# ---------------------------------------------------------------------------
Write-Host '== Codex のセッション（andon の一覧）'
Assert-Equal (Get-JsonValue $null 'a') $null 'Get-JsonValue は $null に $null を返す'
Assert-True (Test-CodexKey 'codex:abc') 'codex: で始まるキーは Codex のセッション'
Assert-True (-not (Test-CodexKey '1234')) 'PID のキーは Codex のセッションでない'
function New-CodexRecord {
    param([string]$Id, [string]$Status, [long]$At, [switch]$Done, [switch]$Interrupted, [string]$Kind = 'daemon', [int]$HostPid = 0, [string]$WaitingFor = '')
    return [pscustomobject]@{
        SessionId = $Id; Status = $Status; WaitingFor = $WaitingFor; Done = [bool]$Done; Interrupted = [bool]$Interrupted
        Turn = 't'; Cwd = "C:\work\$Id"; At = $At; HostPid = $HostPid; HostStart = 1; HostKind = $Kind
    }
}
function New-CodexSession { return ConvertTo-CodexSession (New-CodexRecord @args) }

$script:State = @{}
$resume = New-CodexSession 'resume' 'busy' 1 -Kind 'terminal' -HostPid 123
$null = Update-CodexState @($resume) $t0
$row = $script:State['codex:resume']
$row.Group = 'orca'
$null = Update-CodexState @($resume) $t0
Assert-Equal $row.Group 'orca' '同じホストならグループを維持する'
$resume.HostPid = 456
$null = Update-CodexState @($resume) $t0
Assert-Equal $row.Group $null '再開で PID が変わったら再判定する'
$row.Group = 'orca'
$resume.HostStart = 2
$null = Update-CodexState @($resume) $t0
Assert-Equal $row.Group $null '同じ PID でも起動時刻が変わったら再判定する'
$row.Group = 'orca'
$resume.HostKind = 'vscode'
$null = Update-CodexState @($resume) $t0
$null = Update-SessionGroups -State $script:State
Assert-Equal $row.Group 'local' '再開先が VS Code ならローカルに切り替える'
$peer = New-CodexSession 'other' 'busy' 1
$peer.Cwd = $resume.Cwd
function Get-TestVisible { return @($script:State.Values | Where-Object { Test-SessionVisible $_ }) }
$null = Update-CodexState @($resume, $peer) $t0
Update-CodexNames (Get-TestVisible)
Assert-Equal "$($script:State['codex:other'].Name)|$($row.Name)" 'resume #1|resume #2' '同じフォルダの行を ID 順に区別する'
Assert-True ((Get-HoverTipText $row $t0).Contains("起動元　VS Code`nセッション ID　resume")) '起動元と ID を示す'
$peer.Status = 'idle'
$peer.HostKind = 'vscode'
$peer.At = 2
$null = Update-CodexState @($resume, $peer) $t0
$script:State['codex:other'].Unread = $false
Update-CodexNames (Get-TestVisible)
Assert-Equal $row.Name '' '一覧に出さない待機中の VS Code のセッションは数えない'
$peer.Status = 'busy'
$peer.At = 3
$null = Update-CodexState @($resume, $peer) $t0
Update-CodexNames (Get-TestVisible)
Assert-Equal $row.Name 'resume #2' '一覧に出るようになったら、また番号を付ける'
$null = Update-CodexState @($resume) $t0
Update-CodexNames (Get-TestVisible)
Assert-Equal $row.Name '' '重複がなくなれば番号を外す'
$claudeRow = New-StateEntry -Key '7' -Status 'busy' -StartedAt $null -Now $t0
$claudeRow.Name = 'mine'
$claudeRow.Cwd = $resume.Cwd
Update-CodexNames @($claudeRow, $row)
Assert-Equal "$($claudeRow.Name)|$($row.Name)" 'mine|' 'Claude Code のセッションは数えず、名前も変えない'
Update-CodexNames @()
$script:State = @{}

Assert-Equal (ConvertTo-CodexSession (New-CodexRecord 'x' 'strange' 1)) $null '知らない状態の記録は読まない'
Assert-Equal (ConvertTo-CodexSession $null) $null '記録がなければ読まない'

$readTmp = Join-Path ([IO.Path]::GetTempPath()) ('andon-codex-read-' + [guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Path $readTmp -Force | Out-Null
    $nowR = [datetime]'2026-01-02T00:00:00'
    $fresh = $nowR.ToUniversalTime().AddMinutes(-5).Ticks
    $old = $nowR.ToUniversalTime().AddHours(-25).Ticks
    [IO.File]::WriteAllText((Join-Path $readTmp 'a.json'), (ConvertTo-Json (New-CodexRecord 'a' 'busy' $fresh -HostPid 5)))
    [IO.File]::WriteAllText((Join-Path $readTmp 'b.json'), (ConvertTo-Json (New-CodexRecord 'b' 'idle' $old -HostPid 5)))
    [IO.File]::WriteAllText((Join-Path $readTmp 'c.json'), (ConvertTo-Json (New-CodexRecord 'c' 'idle' $fresh -HostPid 7)))
    [IO.File]::WriteAllText((Join-Path $readTmp 'd.json'), '{ broken')
    [IO.File]::WriteAllText((Join-Path $readTmp 'e.json'), (ConvertTo-Json (New-CodexRecord 'e' 'idle' $fresh -HostPid 0)))
    foreach ($m in @(@('f', 4), @('g', 6))) {
        [IO.File]::WriteAllText((Join-Path $readTmp "$($m[0]).json"), ('{{"SessionId":"{0}","Status":"ended","At":{1}}}' -f $m[0], $nowR.ToUniversalTime().AddMinutes(-$m[1]).Ticks))
    }
    $terminal = New-CodexRecord 'long' 'busy' $old -HostPid 8 -Kind 'terminal'
    [IO.File]::WriteAllText((Join-Path $readTmp 'long.json'), (ConvertTo-Json $terminal))
    $report = Get-CodexDiagnostics (Join-Path $readTmp 'absent') $readTmp 3
    Assert-True ($report.Contains('0 / 7') -and $report.Contains('エラー　1') -and $report.Contains('セッション数　3')) '未登録と壊れた記録を診断する'
    Assert-True (Test-Path -LiteralPath (Join-Path $readTmp 'g.json')) '診断で終了の印を消さない'
    $read = Read-CodexSessions -Dir $readTmp -Now $nowR -IsAlive { param($HostPid, $HostStart) $HostPid -ne 7 }
    Assert-Equal "$(Test-Path (Join-Path $readTmp 'f.json'))|$(Test-Path (Join-Path $readTmp 'g.json'))" 'True|False' '終了の印は、5 分たったら消す'
    Assert-Equal (@($read | ForEach-Object { $_.Key } | Sort-Object) -join ',') 'codex:a,codex:e,codex:long' '生存中の専用ターミナルは残し、古い共有記録、Codex のプロセスが終わったもの、読めないもの、終了の印は除く'
    Assert-Equal "$(Test-Path (Join-Path $readTmp 'b.json'))|$(Test-Path (Join-Path $readTmp 'c.json'))|$(Test-Path (Join-Path $readTmp 'd.json'))" 'False|False|True' '古いものと終わったものの記録は消し、読めないものは残す'
    Assert-Equal (Read-CodexSessions -Dir (Join-Path $readTmp 'none') -Now $nowR -IsAlive $null).Count 0 'フォルダがなければ空'
}
finally { Remove-Item -LiteralPath $readTmp -Recurse -Force -ErrorAction SilentlyContinue }
Assert-True (Test-CodexHostAlive -HostPid $PID -HostStart ([Diagnostics.Process]::GetCurrentProcess().StartTime.ToUniversalTime().Ticks)) '動いているプロセスは生きている'
Assert-True (-not (Test-CodexHostAlive -HostPid $PID -HostStart 1)) '起動時刻が違えば、PID の使い回しとして終わったとみなす'

$script:State = @{}
$null = Update-SessionState -Sessions @((New-Session 1 'busy')) -Now $t0
$alert = Update-CodexState -Sessions @((New-CodexSession 'a' 'idle' 1), (New-CodexSession 'b' 'busy' 1)) -Now $t0
Assert-Equal $alert $false '初めて見た待機と実行中では知らせない'
Assert-Equal "$(Get-StatusLabel $script:State['codex:a'])|$(Get-StatusLabel $script:State['codex:b'])" '待機|実行中' 'Codex のセッションの待機と実行中'
Assert-Equal "$($script:State['codex:a'].Kind)|$($script:State['codex:a'].Sdk)" 'codex|False' 'Codex のセッションの Kind は codex。デーモンのセッションは隠さない'
Assert-Equal "$(Get-AgentLabel $script:State['codex:a'])|$(Get-AgentLabel $script:State['1'])" 'Codex|Claude' 'hook の記録から作ったセッションの印は Codex、claude agents --json のセッションは Claude'
Assert-Equal (Find-SessionWindow -Entry $script:State['codex:a'] -Processes @() -Windows @() -AppWindows @()) $null '共有のデーモンの Codex のセッションはウィンドウを探さない'
$null = Update-CodexState -Sessions @((New-CodexSession 'a' 'idle' 1), (New-CodexSession 'b' 'busy' 1), (New-CodexSession 't' 'busy' 1 -Kind 'terminal' -HostPid 84)) -Now $t0
Assert-Equal "$($script:State['codex:t'].HostPid)|$($script:State['codex:t'].HostStart)|$($script:State['codex:t'].HostKind)" '84|1|terminal' 'Codex のセッションに、Codex のプロセスと種類を覚える（ターミナルの中ならウィンドウを探す）'
Assert-Equal (Get-SessionWindowProcessId $script:State['codex:t']) 84 '記録から作った Codex のセッションも、ターミナルの中なら Codex のプロセスから探す'
$null = Update-CodexState -Sessions @((New-CodexSession 'a' 'idle' 1), (New-CodexSession 'b' 'busy' 1)) -Now $t0
$alert = Update-CodexState -Sessions @((New-CodexSession 'a' 'idle' 1), (New-CodexSession 'b' 'waiting' 2 -WaitingFor 'permission prompt')) -Now $t0.AddSeconds(5)
Assert-Equal "$alert|$(Get-StatusLabel $script:State['codex:b'])" 'True|許可要求' '許可要求を知らせる'
$alert = Update-CodexState -Sessions @((New-CodexSession 'a' 'idle' 1), (New-CodexSession 'b' 'idle' 3 -Done)) -Now $t0.AddSeconds(10)
Assert-Equal "$alert|$(Get-StatusLabel $script:State['codex:b'])" 'True|完了' '許可待ちのあとの Stop も完了（許可したあとにターンが終わった）'
$alert = Update-CodexState -Sessions @((New-CodexSession 'a' 'idle' 1), (New-CodexSession 'b' 'idle' 3 -Done)) -Now $t0.AddSeconds(15)
Assert-Equal "$alert|$($script:State['codex:b'].Unread)" 'False|True' '同じイベントでは、もう一度知らせない'
$null = Update-CodexState -Sessions @((New-CodexSession 'a' 'busy' 4), (New-CodexSession 'b' 'idle' 3 -Done)) -Now $t0.AddSeconds(20)
$alert = Update-CodexState -Sessions @((New-CodexSession 'a' 'idle' 5 -Interrupted), (New-CodexSession 'b' 'idle' 3 -Done)) -Now $t0.AddSeconds(25)
Assert-Equal "$alert|$(Get-StatusLabel $script:State['codex:a'])" 'False|待機' '中断は知らせず、既読の待機'
$null = Update-CodexState -Sessions @((New-CodexSession 'v' 'busy' 1 -Kind 'vscode')) -Now $t0.AddSeconds(30)
Assert-Equal "$($script:State['codex:v'].Sdk)|$(Test-SessionVisible $script:State['codex:v'])" 'True|True' 'VS Code の拡張機能のセッションは、実行中なら出す'
Assert-Equal $script:State.ContainsKey('codex:a') $false '一覧にない Codex のセッションは消す'
$null = Update-CodexState -Sessions @((New-CodexSession 'v' 'idle' 2 -Kind 'vscode' -Done)) -Now $t0.AddSeconds(35)
Assert-Equal (Test-SessionVisible $script:State['codex:v']) $true 'VS Code の拡張機能のセッションは、完了なら出す'
$script:State['codex:v'].Unread = $false
Assert-Equal (Test-SessionVisible $script:State['codex:v']) $false 'VS Code の拡張機能のセッションは、待機（確認済み）なら出さない'
Assert-Equal $script:State.ContainsKey('1') $true 'Codex の一覧は Claude のセッションを消さない'
$null = Update-SessionState -Sessions @((New-Session 2 'idle')) -Now $t0.AddSeconds(40)
Assert-Equal "$($script:State.ContainsKey('codex:v'))|$($script:State.ContainsKey('1'))" 'True|False' 'Claude の一覧は Codex のセッションを消さず、Claude のセッションは消す'
Assert-Equal (Clear-CodexState) $true 'Codex のセッションを消したら $true'
Assert-Equal "$($script:State.ContainsKey('codex:v'))|$($script:State.ContainsKey('2'))|$(Clear-CodexState)" 'False|True|False' 'Clear-CodexState は Codex のセッションだけを消す'

$script:State = @{}
$null = Update-SessionState -Sessions @((New-Session 1 'waiting' 'permission prompt')) -Now $t0
Assert-Equal (Get-AlertNotice -Entries @($script:State.Values) -Now $t0).Text 'Claude Code' 'Claude のセッションの通知の本文'
$script:State = @{}
$null = Update-CodexState -Sessions @((New-CodexSession 'a' 'waiting' 1 -WaitingFor 'permission prompt')) -Now $t0
$notice = Get-AlertNotice -Entries @($script:State.Values) -Now $t0
Assert-Equal "$($notice.Title)|$($notice.Text)|$($notice.Key)" '許可要求 · a|Codex|codex:a' 'Codex のセッションの待ちの通知（名前がなければフォルダの名前）'
$script:State['codex:a'].Unread = $false
$repeat = New-CodexSession 'a' 'waiting' 2 -WaitingFor 'permission prompt'
Assert-True (Update-CodexState @($repeat) $t0.AddSeconds(2)) '状態が同じでも次の許可要求を知らせる'
Assert-True ($script:State['codex:a'].Unread -and $script:State['codex:a'].Since -eq $t0.AddSeconds(2)) '未確認と経過を更新する'
Assert-Equal (Update-CodexState @($repeat) $t0.AddSeconds(3)) $false '同じ許可要求の再読は通知しない'
$null = Update-CodexState -Sessions @((New-CodexSession 'a' 'idle' 3 -Done)) -Now $t0.AddSeconds(5)
$notice = Get-AlertNotice -Entries @($script:State.Values) -Now $t0.AddSeconds(5)
Assert-Equal "$($notice.Title)|$($notice.Text)" '完了 · a|Codex' 'Codex のセッションの完了の通知'
$script:State = @{}

# ---------------------------------------------------------------------------
Write-Host '== WebSocket（Codex のデーモンとのやり取り）'
function Join-Bytes {
    param([object[]]$Parts)
    $ms = New-Object System.IO.MemoryStream
    foreach ($p in $Parts) { $ms.Write([byte[]]$p, 0, $p.Length) }
    return , $ms.ToArray()
}
function Get-AsciiBytes { param([string]$Text) return , [Text.Encoding]::ASCII.GetBytes($Text) }
function New-ServerFrame {
    <# A frame that arrives from the daemon (without a mask) #>
    param([string]$Text = '', [int]$Opcode = 1, [bool]$Fin = $true, [byte[]]$Bytes = $null)
    if ($null -eq $Bytes) { $Bytes = [Text.Encoding]::UTF8.GetBytes($Text) }
    $len = $Bytes.Length
    $f = New-Object System.Collections.Generic.List[byte]
    $b0 = $Opcode
    if ($Fin) { $b0 = $b0 -bor 0x80 }
    $f.Add([byte]$b0)
    if ($len -lt 126) { $f.Add([byte]$len) }
    elseif ($len -lt 65536) { $f.Add([byte]126); $f.Add([byte]($len -shr 8)); $f.Add([byte]($len -band 0xFF)) }
    else { $f.Add([byte]127); for ($i = 7; $i -ge 0; $i--) { $f.Add([byte](([long]$len -shr (8 * $i)) -band 0xFF)) } }
    $f.AddRange($Bytes)
    return , $f.ToArray()
}

$mask = [byte[]](1, 2, 3, 4)
foreach ($case in @(@(5, 5), @(125, 125), @(126, 126), @(65535, 126), @(65536, 127))) {
    $len = $case[0]
    $payload = New-Object byte[] $len
    for ($i = 0; $i -lt $len; $i++) { $payload[$i] = [byte]($i % 251) }
    $frame = New-WebSocketFrame -Payload $payload -Opcode 1 -Mask $mask
    Assert-Equal ($frame[1] -band 0x7F) $case[1] "$len バイト: 長さの書き方"
    Assert-True (($frame[1] -band 0x80) -ne 0) "$len バイト: クライアントのフレームはマスクの印を立てる"
    $d = Read-WebSocketFrame -Buffer $frame -Count $frame.Length
    Assert-Equal $d.Length $frame.Length "$len バイト: フレームを丸ごと読む"
    Assert-Equal ([Convert]::ToBase64String($d.Payload)) ([Convert]::ToBase64String($payload)) "$len バイト: マスクを外すと元に戻る"
}
$frame = New-WebSocketFrame -Payload ([byte[]](0, 0)) -Opcode 1 -Mask $mask
Assert-Equal "$($frame[6]),$($frame[7])" '1,2' '中身はマスクして送る'
Assert-Equal ($frame[0]) ([byte]0x81) 'FIN とテキストの種類'
$c0 = New-CodexClient -Version '1'
Send-CodexFrame -Client $c0 -Payload ([byte[]](0))
Send-CodexFrame -Client $c0 -Payload ([byte[]](0))
Assert-True (([Convert]::ToBase64String($c0.Outbox[0], 2, 4)) -ne ([Convert]::ToBase64String($c0.Outbox[1], 2, 4))) 'マスクはフレームごとに乱数で変える'

$frame = New-ServerFrame -Text 'hello'
Assert-Equal (Read-WebSocketFrame -Buffer $frame -Count 1) $null '1 バイトでは読まない'
Assert-Equal (Read-WebSocketFrame -Buffer $frame -Count ($frame.Length - 1)) $null '中身が揃うまでは読まない'
$big = New-ServerFrame -Bytes (New-Object byte[] 300)
Assert-Equal (Read-WebSocketFrame -Buffer $big -Count 3) $null '長さの続きが揃うまでは読まない'
Assert-Throws { Read-WebSocketFrame -Buffer $big -Count $big.Length -MaxLength 100 } '大きすぎるフレームは例外'
$two = Join-Bytes @((New-ServerFrame -Text 'a'), (New-ServerFrame -Text 'bc'))
$d1 = Read-WebSocketFrame -Buffer $two -Count $two.Length
Assert-Equal $d1.Length 3 '1 つ目のフレームの長さ'
$d2 = Read-WebSocketFrame -Buffer $two -Offset $d1.Length -Count ($two.Length - $d1.Length)
Assert-Equal ([Text.Encoding]::UTF8.GetString($d2.Payload)) 'bc' '続けて 2 つ目のフレームを読む'

$hsText = Get-WebSocketHandshake -Key 'dGVzdA=='
Assert-True ($hsText.StartsWith("GET / HTTP/1.1`r`n")) 'Upgrade の要求の 1 行目'
Assert-True ($hsText.Contains("`r`nUpgrade: websocket`r`n") -and $hsText.Contains("`r`nSec-WebSocket-Key: dGVzdA==`r`n")) 'Upgrade の要求の見出し'
Assert-True ($hsText.EndsWith("`r`n`r`n")) 'Upgrade の要求は空行で終わる'
$hs101 = Get-AsciiBytes "HTTP/1.1 101 Switching Protocols`r`nUpgrade: websocket`r`nConnection: Upgrade`r`n`r`n"
Assert-Equal (Read-WebSocketHandshake -Buffer $hs101 -Count ($hs101.Length - 1)) $null '見出しが揃うまでは読まない'
$h = Read-WebSocketHandshake -Buffer $hs101 -Count $hs101.Length
Assert-Equal $h.Ok $true '101 なら繋がった'
Assert-Equal $h.Length $hs101.Length '見出しの長さ'
$h = Read-WebSocketHandshake -Buffer (Get-AsciiBytes "HTTP/1.1 400 Bad Request`r`n`r`n") -Count 28
Assert-Equal $h.Ok $false '101 でなければ繋がっていない'
$h = Read-WebSocketHandshake -Buffer (Get-AsciiBytes "HTTP/1.1 1010 X`r`n`r`n") -Count 19
Assert-Equal $h.Ok $false '101 で始まる別の番号は、繋がっていない'

# ---------------------------------------------------------------------------
Write-Host '== Codex のデーモンとのやり取り'
function Send-ToClient {
    <# Passes it as bytes that arrived from the daemon, and handles the messages #>
    param($Client, [byte[]]$Bytes, [datetime]$Now)
    $msgs = Add-CodexBytes -Client $Client -Bytes $Bytes -Count $Bytes.Length -Now $Now
    $r = [pscustomobject]@{ Changed = $false; Alert = $false; Count = @($msgs).Count }
    foreach ($m in $msgs) {
        $x = Invoke-CodexMessage -Client $Client -Text $m -Now $Now
        if ($x.Changed) { $r.Changed = $true }
        if ($x.Alert) { $r.Alert = $true }
    }
    return $r
}
function Read-Outbox {
    <# Reads the frames that andon is about to send, and empties them #>
    param($Client)
    $list = foreach ($f in $Client.Outbox) {
        $d = Read-WebSocketFrame -Buffer $f -Count $f.Length
        [pscustomobject]@{ Opcode = $d.Opcode; Text = [Text.Encoding]::UTF8.GetString($d.Payload); Masked = (($f[1] -band 0x80) -ne 0) }
    }
    $Client.Outbox.Clear()
    return , @($list)
}
function Get-OutboxMethods { param($Out) return (@($Out | ForEach-Object { (ConvertFrom-Json $_.Text).method }) -join ',') }
function New-ThreadResult {
    param($Id, [string]$ThreadId, [string]$Type, [string[]]$Flags = @())
    $status = @{ type = $Type }
    if ($Type -eq 'active') { $status.activeFlags = $Flags }
    return ConvertTo-Json -Compress -Depth 6 @{ id = $Id; result = @{ thread = @{ id = $ThreadId; status = $status; name = "n-$ThreadId"; cwd = "C:\work\$ThreadId"; createdAt = 1 } } }
}

$script:State = @{}
$null = Update-SessionState -Sessions @((New-Session 1 'busy')) -Now $t0
$cli = New-CodexSession 't1' 'busy' 1 -Kind 'daemon'
$extension = New-CodexSession 't2' 'busy' 1 -Kind 'vscode'
$null = Update-CodexState @($cli,$extension) $t0
$script:UseDaemon = $false
$script:DaemonConnection = $null
Assert-Equal (Update-CodexDaemon $t0) $null '既定では共有デーモンに接続しない'
$client = New-CodexClient -Version '9.9.9'
# Passes the response to the Upgrade in two parts. The first frame is read even if it follows the headers directly
$r = Send-ToClient $client ([byte[]]$hs101[0..9]) $t0
Assert-Equal $client.Phase 'Handshake' '見出しが揃うまでは Upgrade の応答を待つ'
$r = Send-ToClient $client (Join-Bytes @(([byte[]]$hs101[10..($hs101.Length - 1)]), (New-ServerFrame -Text '{"method":"configWarning","params":{}}'))) $t0
Assert-Equal $client.Phase 'Initializing' '101 を受けたら initialize の答えを待つ'
Assert-Equal $r.Count 1 '見出しの直後のフレームも読む'
$out = Read-Outbox $client
Assert-Equal $out.Count 1 '送るのは initialize だけ'
Assert-True $out[0].Masked '送るフレームはマスクする'
$init = ConvertFrom-Json $out[0].Text
Assert-Equal $init.method 'initialize' 'Upgrade のあと initialize を送る'
Assert-Equal "$($init.params.clientInfo.name)|$($init.params.clientInfo.version)" 'andon|9.9.9' 'initialize に andon と版を書く'
$r = Send-ToClient $client (New-ServerFrame -Text ('{"id":' + $init.id + ',"result":{"userAgent":"x"}}')) $t0
Assert-Equal "$($client.Phase)|$($client.Ready)" 'Ready|True' 'initialize が通ったら Ready'
$out = Read-Outbox $client

Assert-Equal (Get-OutboxMethods $out) 'initialized,thread/read' '共有デーモンの対象だけを読む'
$stream = New-Object IO.MemoryStream
$testConn = [pscustomobject]@{ Client = $client; Input = $stream; Writer = $null }
Send-CodexFrame $client ([byte[]](65,66))
Send-CodexOutbox $testConn
$testConn.Writer.GetAwaiter().GetResult() | Out-Null
Assert-Equal (Read-WebSocketFrame -Buffer $stream.ToArray() -Count $stream.Length).Payload.Length 2 '非同期の送信でもフレームを保つ'
$stream.Dispose()
$req = ConvertFrom-Json $out[1].Text
Assert-Equal "$($req.params.threadId)|$($req.params.includeTurns)" 't1|False' '会話は要求しない'
$entry = $script:State['codex:t1']
$r = Invoke-CodexMessage $client (New-ThreadResult $req.id 't1' 'active' @('waitingOnUserInput')) $t0
Assert-Equal "$($r.Alert)|$(Get-StatusLabel $entry)" 'True|質問待ち' '質問待ちを通知する'
$null = Update-CodexState @($cli,$extension) $t0
Assert-Equal (Get-StatusLabel $entry) '質問待ち' '同一の hook 記録を再読しても補完を維持する'
foreach ($flag in 'waitingOnApproval','none') {
    $null = Invoke-CodexMessage $client '{"method":"thread/status/changed","params":{"threadId":"t1"}}' $t0
    Request-CodexRefresh $client $t0 -NewOnly
    $req = ConvertFrom-Json (Read-Outbox $client)[0].Text
    $flags = @()
    if ($flag -ne 'none') { $flags += $flag }
    $r = Invoke-CodexMessage $client (New-ThreadResult $req.id 't1' 'active' $flags) $t0
    if ($flag -eq 'none') { Assert-Equal $entry.Status 'busy' '許可後は実行中に戻る' }
    else { Assert-Equal (Get-StatusLabel $entry) '許可待ち' '許可待ちを区別する' }
}
Request-CodexRefresh $client $t0
$req = ConvertFrom-Json (Read-Outbox $client)[0].Text
$null = Invoke-CodexMessage $client (New-ThreadResult $req.id 't1' 'active' @('waitingOnApproval')) $t0
Disconnect-CodexDaemon
Assert-Equal $entry.Status 'busy' '切断時は hook の状態に戻す'
Request-CodexRefresh $client $t0
$req = ConvertFrom-Json (Read-Outbox $client)[0].Text
$null = Update-CodexState @((New-CodexSession 't1' 'idle' 2 -Done)) $t0
$null = Invoke-CodexMessage $client (New-ThreadResult $req.id 't1' 'active' @('waitingOnApproval')) $t0
Assert-Equal (Get-StatusLabel $entry) '完了' '遅れた応答で新しい完了を上書きしない'
Assert-True ($script:State.ContainsKey('1')) 'Claude の行には触れない'

# The same request arrives from both the hook and the shared daemon. Check both orders.
function Send-TestDaemonStatus {
    param($Client, [datetime]$Now, [string[]]$Flags = @())
    Request-CodexRefresh $Client $Now
    $request = ConvertFrom-Json (Read-Outbox $Client)[0].Text
    return Invoke-CodexMessage $Client (New-ThreadResult $request.id 't1' 'active' $Flags) $Now
}
function Send-TestApproval {
    param($Client, [datetime]$Now)
    return Send-TestDaemonStatus $Client $Now @('waitingOnApproval')
}
foreach ($daemonFirst in $true, $false) {
    $script:State = @{}
    $null = Update-CodexState @($cli) $t0
    $entry = $script:State['codex:t1']
    $permission = New-CodexSession 't1' 'waiting' 2 -WaitingFor 'permission prompt'
    if ($daemonFirst) {
        Assert-True (Send-TestApproval $client $t0).Alert 'デーモンで先に検出した許可要求を知らせる'
        $entry.Unread = $false
        Assert-Equal (Update-CodexState @($permission) $t0.AddSeconds(1)) $false '遅れて届いた同じ hook で再通知しない'
        Assert-Equal $entry.Unread $false '後着の hook で既読を戻さない'
        Assert-Equal (Get-StatusLabel $entry) '許可待ち' 'デーモンで確認できた表示を維持する'
    }
    else {
        Assert-True (Update-CodexState @($permission) $t0) 'hook が先でも通知する'
    }
    Assert-Equal (Send-TestApproval $client $t0.AddSeconds(2)).Alert $false '同じ待ちを再照会しても通知しない'
    $entry.Unread = $false
    Disconnect-CodexDaemon
    Assert-Equal "$($entry.Unread)|$(Get-StatusLabel $entry)" 'False|許可要求' '切断で表示だけを戻して既読を保つ'
    $null = Send-TestApproval $client $t0.AddSeconds(3)
    $permission.At = 3
    Assert-True (Update-CodexState @($permission) $t0.AddSeconds(4)) '同じターンで次の要求は通知する'
    Assert-True $entry.Unread '次の要求を未確認にする'
    $null = Send-TestApproval $client $t0.AddSeconds(5)
    Disconnect-CodexDaemon
    Assert-True $entry.Unread '確認していない要求は切断しても未確認のまま'
    $null = Update-CodexState @($cli) $t0
    $null = Send-TestApproval $client $t0.AddSeconds(6)
    $null = Update-CodexState @($permission) $t0.AddSeconds(7)
    $permission.At = 4
    Assert-True (Update-CodexState @($permission) $t0.AddSeconds(8)) '接続したままでも後着分を一度だけまとめる'
}

# Ignored and seen last during the same request (when the daemon confirms it, when it is read again, after losing the connection and reconnecting). With the next request, seen ends and ignored goes on (D-253, D-256)
foreach ($mute in 'ignored', 'seen') {
    foreach ($daemonFirst in $true, $false) {
        $script:State = @{}
        $null = Update-CodexState @($cli) $t0
        $entry = $script:State['codex:t1']
        $permission = New-CodexSession 't1' 'waiting' 2 -WaitingFor 'permission prompt'
        if ($daemonFirst) { $null = Send-TestApproval $client $t0 } else { $null = Update-CodexState @($permission) $t0 }
        if ($mute -eq 'ignored') { Set-EntryIgnored -Entry $entry -On $true } else { Set-EntrySeen -Entry $entry }
        $muted = { if ($mute -eq 'ignored') { Test-EntryIgnored $entry } else { Test-EntrySeen $entry } }
        $name = "${mute}（デーモンが先: $daemonFirst）"
        Assert-True (& $muted) "${name}: 待ちを無視・確認済みにできる"
        if ($daemonFirst) { $late = Update-CodexState @($permission) $t0.AddSeconds(1) } else { $late = (Send-TestApproval $client $t0.AddSeconds(1)).Alert }
        Assert-Equal "$late|$(& $muted)" 'False|True' "${name}: 同じ要求がもう一方から届いても、続く"
        Assert-Equal "$((Send-TestApproval $client $t0.AddSeconds(2)).Alert)|$(Update-CodexState @($permission) $t0.AddSeconds(2))|$(& $muted)" 'False|False|True' "${name}: 同じ要求を読み直しても、続く"
        Disconnect-CodexDaemon
        Assert-Equal "$(& $muted)|$(Test-EntryPending $entry)" 'True|False' "${name}: 切断で hook の表示に戻っても、続く"
        $null = Send-TestApproval $client $t0.AddSeconds(3)
        Assert-True (& $muted) "${name}: つなぎ直しても、続く"
        $permission.At = 3
        $next = Update-CodexState @($permission) $t0.AddSeconds(4)
        $expected = if ($mute -eq 'ignored') { 'True|False|4' } else { 'False|True|0' }
    }
}
Disconnect-CodexDaemon

$script:State = @{}

# Announced before the hook, and the connection is lost before the hook arrives. Another client reconnects.
foreach ($unread in $true, $false) {
    foreach ($reconnectFirst in $true, $false) {
        $script:State = @{}
        $null = Update-CodexState @($cli) $t0
        $entry = $script:State['codex:t1']
        Assert-True (Send-TestApproval $client $t0.AddSeconds(1)).Alert '切断前の最初の許可待ちを通知する'
        $entry.Unread = $unread
        Disconnect-CodexDaemon
        Assert-Equal $entry.Status 'busy' '切断中は hook の実行中表示に戻す'
        $nextClient = New-CodexClient '1'
        $nextClient.Phase = 'Ready'
        if ($reconnectFirst) {
            Assert-Equal (Send-TestApproval $nextClient $t0.AddSeconds(2)).Alert $false '再接続時に同じ許可待ちを通知しない'
            Assert-Equal $entry.Unread $unread '再接続前の確認状態を保つ'
            Disconnect-CodexDaemon
        }
        $permission = New-CodexSession 't1' 'waiting' 2 -WaitingFor 'permission prompt'
        Assert-Equal (Update-CodexState @($permission) $t0.AddSeconds(3)) $false '切断中に届いた同じ許可要求を通知しない'
        Assert-Equal (Get-StatusLabel $entry) '許可要求' '切断中は後着の hook を表示する'
        Assert-Equal (Send-TestApproval $nextClient $t0.AddSeconds(4)).Alert $false '後着の hook を再接続時に通知しない'
        Assert-Equal $entry.Unread $unread '後着の hook で既読・未読を変えない'
        Assert-Equal $entry.Since $t0.AddSeconds(1) '経過時間は初回の通知から数える'
        $permission.At = 3
        Assert-True (Update-CodexState @($permission) $t0.AddSeconds(5)) '次の許可要求は通知する'
    }
}
$script:State = @{}
$null = Update-CodexState @($cli) $t0
$null = Send-TestApproval $client $t0
Disconnect-CodexDaemon
Request-CodexRefresh $client $t0
$req = ConvertFrom-Json (Read-Outbox $client)[0].Text
$null = Invoke-CodexMessage $client (New-ThreadResult $req.id 't1' 'active' @()) $t0
Assert-True (Send-TestApproval $client $t0.AddSeconds(1)).Alert '再接続後に実行再開が確認できれば次の待ちは通知する'
$script:State = @{}

foreach ($unread in $true, $false) {
    $script:State = @{}
    $null = Update-CodexState @($cli) $t0
    $entry = $script:State['codex:t1']
    $question = @('waitingOnUserInput')
    Assert-True (Send-TestDaemonStatus $client $t0 $question).Alert '最初の質問を通知する'
    $entry.Unread = $unread
    foreach ($n in 1,2) {
        Disconnect-CodexDaemon
        $reconnected = New-CodexClient '1'
        $reconnected.Phase = 'Ready'
        $r = Send-TestDaemonStatus $reconnected $t0.AddSeconds($n) $question
        Assert-Equal $r.Alert $false '同じ質問は再接続しても通知しない'
        Assert-Equal $entry.Unread $unread '質問の確認状態を維持する'
        Assert-Equal $entry.Since $t0 '質問の経過を維持する'
        Assert-Equal (Get-StatusLabel $entry) '質問待ち' '再接続で質問待ちを表示する'
    }
    $null = Send-TestDaemonStatus $reconnected $t0.AddSeconds(3)
    Assert-True (Send-TestDaemonStatus $reconnected $t0.AddSeconds(4) $question).Alert '再開後の別の質問は通知する'
    Assert-True (Send-TestApproval $reconnected $t0.AddSeconds(5)).Alert '質問から許可待ちへの変化は通知する'
}
foreach ($disconnect in $true, $false) {
    $script:State = @{}
    $null = Update-CodexState @($cli) $t0
    $entry = $script:State['codex:t1']
    $null = Send-TestApproval $client $t0.AddSeconds(1)
    $entry.Unread = $false
    if ($disconnect) { Disconnect-CodexDaemon }
    $null = Send-TestDaemonStatus $client $t0.AddSeconds(3)
    $late = New-CodexSession 't1' 'waiting' ($t0.AddSeconds(1).ToUniversalTime().Ticks) -WaitingFor 'permission prompt'
    Assert-Equal (Update-CodexState @($late) $t0.AddSeconds(4)) $false '実行再開前の許可要求が遅れても通知しない'
    Assert-Equal (Update-CodexState @($late) $t0.AddSeconds(5)) $false '遅れた記録を再読しても通知しない'
    Assert-Equal "$($entry.Status)|$($entry.Unread)" 'busy|False' '古い要求で実行中から未確認に戻さない'
    $late.At = $t0.AddSeconds(6).ToUniversalTime().Ticks
    Assert-True (Update-CodexState @($late) $t0.AddSeconds(7)) '再開後の新しい許可要求は通知する'
}
$script:State = @{}

# Only a hook on the same host that started before the query counts as the request that was resolved.
foreach ($newHost in $true, $false) {
    $script:State = @{}
    $null = Update-CodexState @($cli) $t0
    $null = Send-TestApproval $client $t0.AddSeconds(1)
    Request-CodexRefresh $client $t0.AddSeconds(3)
    $req = ConvertFrom-Json (Read-Outbox $client)[0].Text
    $null = Invoke-CodexMessage $client (New-ThreadResult $req.id 't1' 'active' @()) $t0.AddSeconds(5)
    $next = New-CodexSession 't1' 'waiting' ($t0.AddSeconds(4).ToUniversalTime().Ticks) -WaitingFor 'permission prompt'
    if ($newHost) {
        $next.HostStart = 88
        $next.At = $t0.AddSeconds(2).ToUniversalTime().Ticks
    }
    Assert-True (Update-CodexState @($next) $t0.AddSeconds(6)) '照会中の新しい要求や再開先の要求は通知する'
}

# Hooks such as those of model calls need about 2 seconds from their start to writing the record. One that started before the wait arrives after it
function Get-TestTicks { param([datetime]$At) return $At.ToUniversalTime().Ticks }
foreach ($flag in 'waitingOnUserInput', 'waitingOnApproval') {
    foreach ($disconnect in $true, $false) {
        $script:State = @{}
        $null = Update-CodexState @($cli) $t0
        $entry = $script:State['codex:t1']
        Assert-True (Send-TestDaemonStatus $client $t0.AddSeconds(6) @($flag)).Alert "${flag}: 待ちを通知する"
        $entry.Unread = $false
        if ($disconnect) { Disconnect-CodexDaemon }
        $late = New-CodexSession 't1' 'busy' (Get-TestTicks $t0.AddSeconds(5))
        Assert-Equal (Update-CodexState @($late) $t0.AddSeconds(7)) $false "${flag}: 待ちより前の hook が遅れて届いても通知しない"
        if (-not $disconnect) { Assert-Equal $entry.Status 'waiting' "${flag}: 待ちより前の hook で、待ちを消さない" }
        Assert-Equal (Send-TestDaemonStatus $client $t0.AddSeconds(8) @($flag)).Alert $false "${flag}: 同じ待ちを 2 回通知しない"
        Assert-Equal "$($entry.Status)|$($entry.Unread)|$($entry.Since -eq $t0.AddSeconds(6))" 'waiting|False|True' "${flag}: 既読と経過を保つ"
        Disconnect-CodexDaemon
        Assert-Equal "$($entry.Status)|$($entry.Unread)" 'busy|False' "${flag}: 切れたら、遅れて届いた hook の実行中に戻す"
        $null = Send-TestDaemonStatus $client $t0.AddSeconds(9) @($flag)
        $late.At = Get-TestTicks $t0.AddSeconds(10)
        Assert-Equal (Update-CodexState @($late) $t0.AddSeconds(11)) $false "${flag}: 待ちのあとに進んだら、実行中に戻す（通知しない）"
        Assert-Equal $entry.Status 'busy' "${flag}: 待ちのあとの hook で、待ちを消す"
        Assert-True (Send-TestDaemonStatus $client $t0.AddSeconds(12) @($flag)).Alert "${flag}: 進んだあとの次の待ちは通知する"
    }
}
$script:State = @{}
$null = Update-CodexState @($cli) $t0
$entry = $script:State['codex:t1']
$null = Send-TestApproval $client $t0.AddSeconds(6)
$next = New-CodexSession 't1' 'busy' (Get-TestTicks $t0.AddSeconds(5))
$next.HostStart = 88
$null = Update-CodexState @($next) $t0.AddSeconds(7)
Assert-Equal $entry.Status 'busy' '別のプロセスで再開したら、前の待ちを残さない'

# The hook of a permission request that started before asking about the wait, and the busy hook right after it, arrive one after another after the answer of the daemon. It is the same wait, so it is announced only once
foreach ($hold in $true, $false) {
    foreach ($disconnect in $true, $false) {
        $name = "許可要求と busy が続けて遅れる（預かる: $hold、切断: $disconnect）"
        $script:State = @{}
        $null = Update-CodexState @($cli) $t0 -HoldApproval:$hold
        $entry = $script:State['codex:t1']
        Assert-True (Send-TestApproval $client $t0.AddSeconds(6)).Alert "${name}: 待ちを通知する"
        $entry.Unread = $false
        $ask = New-CodexSession 't1' 'waiting' (Get-TestTicks $t0.AddSeconds(4)) -WaitingFor 'permission prompt'
        Assert-Equal (Update-CodexState @($ask) $t0.AddSeconds(7) -HoldApproval:$hold) $false "${name}: 遅れた許可要求で通知しない"
        if ($disconnect) { Disconnect-CodexDaemon }
        $late = New-CodexSession 't1' 'busy' (Get-TestTicks $t0.AddSeconds(5))
        Assert-Equal (Update-CodexState @($late) $t0.AddSeconds(8) -HoldApproval:$hold) $false "${name}: 遅れた busy で通知しない"
        Assert-Equal "$($entry.Status)|$(Get-StatusLabel $entry)" $(if ($disconnect) { 'waiting|許可要求' } else { 'waiting|許可待ち' }) "${name}: 遅れた busy で待ちを消さない"
        Assert-Equal (Send-TestApproval $client $t0.AddSeconds(9)).Alert $false "${name}: 同じ待ちを 2 回通知しない"
        Assert-Equal "$($entry.Unread)|$($entry.Since -eq $t0.AddSeconds(6))" 'False|True' "${name}: 既読と経過を保つ"
        Disconnect-CodexDaemon
        Assert-Equal "$(Get-StatusLabel $entry)|$($entry.Unread)" '許可要求|False' "${name}: 切れても、待ちのまま残す"
        Assert-Equal (Send-TestApproval $client $t0.AddSeconds(10)).Alert $false "${name}: つなぎ直しても通知しない"
        $late.At = Get-TestTicks $t0.AddSeconds(11)
        Assert-Equal "$(Update-CodexState @($late) $t0.AddSeconds(12) -HoldApproval:$hold)|$($entry.Status)" 'False|busy' "${name}: 待ちのあとに進んだら、実行中に戻す"
        Assert-True (Send-TestApproval $client $t0.AddSeconds(13)).Alert "${name}: 進んだあとの次の待ちは通知する"
        $ask.At = Get-TestTicks $t0.AddSeconds(12)
        $null = Update-CodexState @($ask) $t0.AddSeconds(14) -HoldApproval:$hold
        $ask.At = Get-TestTicks $t0.AddSeconds(15)
        $told = @((Update-CodexState @($ask) $t0.AddSeconds(16) -HoldApproval:$hold), (Send-TestApproval $client $t0.AddSeconds(17)).Alert)
        Assert-Equal @($told | Where-Object { $_ }).Count 1 "${name}: 次の許可要求は 1 回通知する"
    }
}
# A second permission request in a row is announced even if a late busy arrives before it is confirmed
$script:State = @{}
$null = Update-CodexState @($cli) $t0 -HoldApproval
$entry = $script:State['codex:t1']
$null = Send-TestApproval $client $t0.AddSeconds(6)
foreach ($second in 3, 4) {
    $ask = New-CodexSession 't1' 'waiting' (Get-TestTicks $t0.AddSeconds($second)) -WaitingFor 'permission prompt'
    $null = Update-CodexState @($ask) $t0.AddSeconds(7) -HoldApproval
}
$late = New-CodexSession 't1' 'busy' (Get-TestTicks $t0.AddSeconds(5))
$null = Update-CodexState @($late) $t0.AddSeconds(8) -HoldApproval
Assert-Equal "$($entry.Status)|$((Send-TestApproval $client $t0.AddSeconds(9)).Alert)" 'waiting|True' '預かっている 2 件目の許可要求を、遅れた busy で落とさない'
# A busy hook that started after the wait. As long as the daemon does not report the end of the wait, the same wait goes on
function Send-TestStatusChanged {
    param($Client, [datetime]$Now, [string[]]$Flags = @())
    return Invoke-CodexMessage $Client (ConvertTo-Json -Compress -Depth 6 @{ method = 'thread/status/changed'; params = @{ threadId = 't1'; status = @{ type = 'active'; activeFlags = $Flags } } }) $Now
}
foreach ($flag in 'waitingOnUserInput', 'waitingOnApproval') {
    foreach ($asked in $true, $false) {
        foreach ($hookFirst in $true, $false) {
            if ($asked -and $flag -ne 'waitingOnApproval') { continue }
            $name = "${flag}（許可要求の hook: $asked、次の hook が先: $hookFirst）"
            $script:State = @{}
            $null = Update-CodexState @($cli) $t0 -HoldApproval
            $entry = $script:State['codex:t1']
            Assert-True (Send-TestDaemonStatus $client $t0.AddSeconds(6) @($flag)).Alert "${name}: 待ちを通知する"
            $entry.Unread = $false
            if ($asked) { $null = Update-CodexState @((New-CodexSession 't1' 'waiting' (Get-TestTicks $t0.AddSeconds(5)) -WaitingFor 'permission prompt')) $t0.AddSeconds(7) -HoldApproval }
            $null = Send-TestStatusChanged $client $t0.AddSeconds(7) @($flag)
            $busy = New-CodexSession 't1' 'busy' (Get-TestTicks $t0.AddSeconds(6.4))
            Assert-Equal "$(Update-CodexState @($busy) $t0.AddSeconds(8) -HoldApproval)|$($entry.Status)" 'False|waiting' "${name}: 待ちのあとに起動した hook でも、待ちを消さない"
            Assert-Equal "$((Send-TestDaemonStatus $client $t0.AddSeconds(9) @($flag)).Alert)|$($entry.Unread)|$($entry.Since -eq $t0.AddSeconds(6))" 'False|False|True' "${name}: 続いている待ちを 2 回通知しない"
            # The user answered and the wait ended, and the next wait started before the query
            $busy.At = Get-TestTicks $t0.AddSeconds(10)
            if ($hookFirst) { $null = Update-CodexState @($busy) $t0.AddSeconds(11) -HoldApproval }
            $null = Send-TestStatusChanged $client $t0.AddSeconds(11)
            $null = Send-TestStatusChanged $client $t0.AddSeconds(11) @($flag)
            if (-not $hookFirst) { $null = Update-CodexState @($busy) $t0.AddSeconds(11) -HoldApproval }
            Assert-True (Send-TestDaemonStatus $client $t0.AddSeconds(12) @($flag)).Alert "${name}: 終わったあとの次の待ちは通知する"
            $null = Send-TestStatusChanged $client $t0.AddSeconds(13)
            $r = Send-TestDaemonStatus $client $t0.AddSeconds(14)
            Assert-Equal "$($r.Alert)|$($entry.Status)" 'False|busy' "${name}: 待ちが終わったら、実行中に戻す"
        }
    }
}
# If the connection is lost while the wait goes on, go back to what the last hook said
$script:State = @{}
$null = Update-CodexState @($cli) $t0
$entry = $script:State['codex:t1']
$null = Send-TestApproval $client $t0.AddSeconds(6)
$null = Update-CodexState @((New-CodexSession 't1' 'busy' (Get-TestTicks $t0.AddSeconds(6.4)))) $t0.AddSeconds(8)
Disconnect-CodexDaemon
Assert-Equal $entry.Status 'busy' '待ちのあとに起動した hook が最後なら、切れたときは実行中に戻す'
$null = Send-TestApproval $client $t0.AddSeconds(9)
$null = Update-CodexState @((New-CodexSession 't1' 'busy' (Get-TestTicks $t0.AddSeconds(8.5)))) $t0.AddSeconds(10)
Assert-Equal $entry.Status 'busy' '切れているあいだに終わったかもしれないので、つなぎ直したあとの hook は当てる'
# It ended before the hook of the previous request was read, and the next permission request arrived
$script:State = @{}
$null = Update-CodexState @($cli) $t0 -HoldApproval
$entry = $script:State['codex:t1']
$null = Send-TestApproval $client $t0.AddSeconds(6)
$null = Send-TestStatusChanged $client $t0.AddSeconds(8)
$null = Send-TestStatusChanged $client $t0.AddSeconds(8) @('waitingOnApproval')
$null = Update-CodexState @((New-CodexSession 't1' 'waiting' (Get-TestTicks $t0.AddSeconds(8)) -WaitingFor 'permission prompt')) $t0.AddSeconds(9) -HoldApproval
Assert-True (Send-TestApproval $client $t0.AddSeconds(10)).Alert '待ちが終わったあとの許可要求は、前の要求の hook を読んでいなくても通知する'
# During the wait, the hooks of busy and of the next permission request arrive, and then the wait ends. The next permission request is not announced until the daemon confirms it
$script:State = @{}
$null = Update-CodexState @($cli) $t0 -HoldApproval
$entry = $script:State['codex:t1']
$null = Send-TestApproval $client $t0.AddSeconds(6)
$ask = New-CodexSession 't1' 'waiting' (Get-TestTicks $t0.AddSeconds(5)) -WaitingFor 'permission prompt'
$null = Update-CodexState @($ask) $t0.AddSeconds(7) -HoldApproval
$null = Update-CodexState @((New-CodexSession 't1' 'busy' (Get-TestTicks $t0.AddSeconds(6.4)))) $t0.AddSeconds(8) -HoldApproval
$ask.At = Get-TestTicks $t0.AddSeconds(8)
$null = Update-CodexState @($ask) $t0.AddSeconds(9) -HoldApproval
$null = Send-TestStatusChanged $client $t0.AddSeconds(9)
Assert-Equal (Resolve-CodexHolds $t0.AddSeconds(9)) $false '確かめている途中の許可要求を、前の待ちが終わったときに知らせない'
Assert-Equal "$((Send-TestDaemonStatus $client $t0.AddSeconds(10)).Alert)|$($entry.Status)" 'False|busy' '自動のレビューに回った許可要求なら、知らせずに実行中に戻す'
# A permission request that is shown only because of the hook goes back to running with the next hook, unlike a wait from the daemon
$script:State = @{}
$null = Update-CodexState @($cli) $t0
$entry = $script:State['codex:t1']
$null = Send-TestApproval $client $t0.AddSeconds(6)
foreach ($second in 5, 8) { $null = Update-CodexState @((New-CodexSession 't1' 'waiting' (Get-TestTicks $t0.AddSeconds($second)) -WaitingFor 'permission prompt')) $t0.AddSeconds(9) }
Assert-Equal (Get-StatusLabel $entry) '許可要求' '確かめていない次の許可要求は、hook のとおりに出す'
$null = Update-CodexState @((New-CodexSession 't1' 'busy' (Get-TestTicks $t0.AddSeconds(8.5)))) $t0.AddSeconds(10)
Assert-Equal $entry.Status 'busy' 'デーモンに確かめていない許可要求は、次の hook で実行中に戻す'
# Resumed in another process after the hook of the permission request had arrived too
$script:State = @{}
$null = Update-CodexState @($cli) $t0
$entry = $script:State['codex:t1']
$null = Send-TestApproval $client $t0.AddSeconds(6)
$null = Update-CodexState @((New-CodexSession 't1' 'waiting' (Get-TestTicks $t0.AddSeconds(4)) -WaitingFor 'permission prompt')) $t0.AddSeconds(7)
$null = Update-CodexState @($next) $t0.AddSeconds(8)
Assert-Equal $entry.Status 'busy' '許可要求の hook が届いていても、別のプロセスで再開したら、前の待ちを残さない'
# If the permission is given at once, the hooks of the previous model call and of the permission request arrive after it is resolved
$script:State = @{}
$null = Update-CodexState @($cli) $t0
$entry = $script:State['codex:t1']
$null = Send-TestApproval $client $t0.AddSeconds(6)
$null = Send-TestDaemonStatus $client $t0.AddSeconds(7)
$null = Update-CodexState @((New-CodexSession 't1' 'busy' (Get-TestTicks $t0.AddSeconds(5)))) $t0.AddSeconds(7)
$late = New-CodexSession 't1' 'waiting' (Get-TestTicks $t0.AddSeconds(6)) -WaitingFor 'permission prompt'
Assert-Equal (Update-CodexState @($late) $t0.AddSeconds(8)) $false '解けた許可要求は、前のモデル呼び出しの hook のあとに届いても通知しない'
Assert-Equal $entry.Status 'busy' '解けた許可要求で、実行中から戻さない'
$script:State = @{}

# When a turn ends with an error, such as a usage limit, Codex does not run the Stop hook. systemError of the shared daemon tells (D-242)
function Send-TestThreadType {
    param($Client, [datetime]$Now, [string]$Type)
    Request-CodexRefresh $Client $Now
    $request = ConvertFrom-Json (Read-Outbox $Client)[0].Text
    return Invoke-CodexMessage $Client (New-ThreadResult $request.id 't1' $Type) $Now
}
function New-TurnRecord {
    param([int]$Sec, [string]$Turn, [string]$Status = 'busy', [switch]$Done)
    $record = New-CodexRecord 't1' $Status (Get-TestTicks $t0.AddSeconds($Sec)) -Done:$Done
    $record.Turn = $Turn
    return ConvertTo-CodexSession $record
}
$script:State = @{}
$null = Update-CodexState @((New-TurnRecord 1 'a')) $t0.AddSeconds(3)
$entry = $script:State['codex:t1']
$r = Send-TestThreadType $client $t0.AddSeconds(4) 'systemError'
Assert-Equal "$($r.Changed)|$($r.Alert)|$($entry.Status)|$($entry.Unread)|$($entry.Since -eq $t0.AddSeconds(4))" 'True|True|error|True|True' 'エラーで止まったことを通知する'
Assert-Equal "$(Get-StatusLabel $entry)|$(Get-Rank $entry)|$(Get-AlertLevel @($entry))" 'エラー|0|waiting' 'エラーは待ちと同じ赤で、「エラー」と出す'
$notice = Get-AlertNotice -Entries @($entry) -Now $t0.AddSeconds(4)
Assert-Equal "$($notice.Title)|$($notice.Text)" 'エラー · t1|Codex' 'エラーの通知'
Assert-Equal @(Get-CodexDaemonEntries).Count 0 '止まったセッションは、もうデーモンに尋ねない'
$null = Clear-GroupUnread -Entries @($entry) -Group (Get-EntryGroup $entry)
Assert-Equal $entry.Unread $true '「表示しない」から戻しても、エラーは待ちと同じく未確認のまま'
$entry.Unread = $false
Assert-Equal (Get-Rank $entry) 0 '確認したあとも、次のプロンプトまで赤のまま'
Assert-Equal (Update-CodexState @((New-TurnRecord 1 'a')) $t0.AddSeconds(5)) $false '同じ記録を読み直しても通知しない'
Assert-Equal "$($entry.Status)|$($entry.Unread)" 'error|False' '同じ記録を読み直しても、エラーと既読を保つ'
Disconnect-CodexDaemon
Assert-Equal $entry.Status 'error' '切れても、終わったターンを実行中に戻さない'
Assert-Equal (Update-CodexState @((New-TurnRecord 2 'a')) $t0.AddSeconds(6)) $false 'エラーより前の hook が遅れて届いても通知しない'
Assert-Equal "$($entry.Status)|$($entry.Unread)" 'error|False' 'エラーより前の hook で、エラーを消さない'
# The next prompt is sent while still at the limit, and it stops again at once. The hook of the model call arrives after the error
$null = Update-CodexState @((New-TurnRecord 20 'b')) $t0.AddSeconds(22)
Assert-Equal "$($entry.Status)|$($entry.Unread)" 'busy|False' '次のプロンプトで実行中に戻す'
Assert-True (Send-TestThreadType $client $t0.AddSeconds(23) 'systemError').Alert '次のターンのエラーは、もう一度通知する'
Assert-Equal (Update-CodexState @((New-TurnRecord 21 'b')) $t0.AddSeconds(24)) $false '次のターンの遅れた hook でも通知しない'
Assert-Equal $entry.Status 'error' '次のターンの遅れた hook でも、エラーを消さない'
$asked = New-CodexSession 't1' 'waiting' (Get-TestTicks $t0.AddSeconds(22)) -WaitingFor 'permission prompt'
$asked.Turn = 'b'
Assert-Equal (Update-CodexState @($asked) $t0.AddSeconds(25)) $false 'エラーより前の許可要求の hook が遅れて届いても通知しない'
Assert-Equal "$($entry.Status)|$(Get-StatusLabel $entry)" 'error|エラー' 'エラーより前の許可要求の hook で、エラーを消さない'
# When it refuses to interrupt a turn in progress and so on, it is systemError although the turn goes on. Once it is known to have gone on, it is not used for that turn
$null = Update-CodexState @((New-TurnRecord 30 'b')) $t0.AddSeconds(32)
Assert-Equal $entry.Status 'busy' '同じターンが進んだら、エラーを取り消す'
$r = Send-TestThreadType $client $t0.AddSeconds(33) 'systemError'
Assert-Equal "$($r.Changed)|$($r.Alert)|$($entry.Status)" 'False|False|busy' '進んだターンの systemError は、繰り返し通知しない'
$null = Update-CodexState @((New-TurnRecord 34 'b')) $t0.AddSeconds(36)
Assert-Equal (Send-TestThreadType $client $t0.AddSeconds(37) 'systemError').Alert $false 'そのターンが続くあいだ、通知しない'
Assert-Equal (Update-CodexState @((New-TurnRecord 38 'b' 'idle' -Done)) $t0.AddSeconds(40)) $true 'そのターンの完了は通知する'
$null = Update-CodexState @((New-TurnRecord 50 'c')) $t0.AddSeconds(52)
Assert-True (Send-TestThreadType $client $t0.AddSeconds(53) 'systemError').Alert 'その次のターンのエラーは通知する'
Assert-Equal (Update-CodexState @((New-TurnRecord 51 'c' 'idle' -Done)) $t0.AddSeconds(54)) $true 'エラーのあとに完了が届いたら、完了にする'
Assert-Equal (Get-StatusLabel $entry) '完了' '完了の hook は、起動した時刻によらず使う'
# It stops while a wait is shown
$script:State = @{}
$null = Update-CodexState @((New-TurnRecord 1 'a')) $t0.AddSeconds(3)
$entry = $script:State['codex:t1']
$null = Send-TestApproval $client $t0.AddSeconds(4)
Assert-True (Send-TestThreadType $client $t0.AddSeconds(8) 'systemError').Alert '許可のあとのエラーを通知する'
Disconnect-CodexDaemon
Assert-Equal "$($entry.Status)|$($entry.HookSnapshot)|$($entry.DaemonWait)" 'error||' '補っていた待ちは残さない'
$stale = New-CodexSession 't1' 'waiting' (Get-TestTicks $t0.AddSeconds(3)) -WaitingFor 'permission prompt'
Assert-Equal (Update-CodexState @($stale) $t0.AddSeconds(9)) $false '解けた許可要求の hook が遅れて届いても通知しない'
Assert-Equal $entry.Status 'error' '解けた許可要求の hook で、エラーを消さない'
$moved = New-TurnRecord 5 'a'
$moved.HostStart = 88
$null = Update-CodexState @($moved) $t0.AddSeconds(10)
Assert-Equal $entry.Status 'busy' '再開先のプロセスの hook なら、時刻によらず実行中にする'
# Permission requests of subagents. In the daemon, the mark "waiting for permission" is on the thread of the subagent, so the state of the parent does not tell when it is resolved
function New-AskRecord {
    param([int]$Sec, [string]$Kind = 'daemon', [switch]$Agent)
    $record = New-CodexRecord 't1' 'waiting' (Get-TestTicks $t0.AddSeconds($Sec)) -WaitingFor 'permission prompt' -Kind $Kind
    $record.Turn = 'a'
    $record | Add-Member -NotePropertyName Agent -NotePropertyValue ([bool]$Agent)
    return ConvertTo-CodexSession $record
}
$script:State = @{}
$null = Update-CodexState @((New-TurnRecord 1 'a')) $t0
$entry = $script:State['codex:t1']
Assert-Equal (Update-CodexState @((New-AskRecord 2 -Agent)) $t0.AddSeconds(4)) $true 'サブエージェントの許可要求を知らせる'
$r = Send-TestDaemonStatus $client $t0.AddSeconds(5)
Assert-Equal "$($r.Alert)|$(Get-StatusLabel $entry)|$($entry.Unread)" 'False|許可要求|True' '親が待っていなくても、サブエージェントの許可要求を消さない'
$r = Send-TestDaemonStatus $client $t0.AddSeconds(6) @('waitingOnUserInput')
Assert-Equal "$($r.Alert)|$(Get-StatusLabel $entry)" 'True|質問待ち' 'サブエージェントの許可要求のあいだも、親の質問待ちを知らせる'
$r = Send-TestDaemonStatus $client $t0.AddSeconds(7)
Assert-Equal "$($r.Alert)|$(Get-StatusLabel $entry)" 'False|許可要求' '親の質問に答えたら、サブエージェントの許可要求に戻す'
Assert-Equal "$(Update-CodexState @((New-TurnRecord 8 'a')) $t0.AddSeconds(9))|$(Get-StatusLabel $entry)" 'False|実行中' '親が進んだら、実行中に戻す'
Assert-Equal "$((Send-TestDaemonStatus $client $t0.AddSeconds(10)).Changed)|$(Get-StatusLabel $entry)" 'False|実行中' '親が進んだあとは、ふだんどおりに扱う'
# While the parent's own wait for permission is shown, and when it arrives after that is resolved
$script:State = @{}
$null = Update-CodexState @((New-TurnRecord 1 'a')) $t0
$entry = $script:State['codex:t1']
$null = Send-TestApproval $client $t0.AddSeconds(3)
Assert-Equal (Update-CodexState @((New-AskRecord 2 -Agent)) $t0.AddSeconds(4)) $true '親の許可待ちとは別の要求なので、知らせる'
$null = Send-TestApproval $client $t0.AddSeconds(5)
$script:State = @{}
$null = Update-CodexState @((New-TurnRecord 1 'a')) $t0
$entry = $script:State['codex:t1']
$null = Send-TestApproval $client $t0.AddSeconds(3)
$null = Send-TestDaemonStatus $client $t0.AddSeconds(6)
Assert-Equal (Update-CodexState @((New-AskRecord 5 -Agent)) $t0.AddSeconds(7)) $true '親の許可待ちが解けても、サブエージェントの許可要求は解けたことにしない'
# Idle and not loaded are not errors
foreach ($type in 'idle', 'notLoaded') {
    $script:State = @{}
    $null = Update-CodexState @((New-TurnRecord 1 'a')) $t0
    $r = Send-TestThreadType $client $t0.AddSeconds(2) $type
    Assert-Equal "$($r.Alert)|$($script:State['codex:t1'].Status)" 'False|busy' "${type}: 完了は hook に任せる"
}
# Codex also runs the PermissionRequest hook for permissions that go to an automatic review. With the shared daemon on, ask it before announcing (D-244)
function Start-TestHold {
    # Goes on to where the hook of a permission request arrives for a running session and is held back
    $script:State = @{}
    $null = Update-CodexState @((New-TurnRecord 1 'a')) $t0
    $held = Update-CodexState @((New-AskRecord 2)) $t0.AddSeconds(4) -HoldApproval
    return "$held|$(Get-StatusLabel $script:State['codex:t1'])|$($script:State['codex:t1'].Unread)"
}
Assert-Equal (Start-TestHold) 'False|実行中|False' '確かめるまで、許可要求を知らせない'
$entry = $script:State['codex:t1']
Assert-Equal (Update-CodexState @((New-AskRecord 2)) $t0.AddSeconds(5) -HoldApproval) $false '預かっているあいだに同じ記録を読み直しても、知らせない'
Assert-Equal (Resolve-CodexHolds $t0.AddSeconds(8)) $false '5 秒たつまでは待つ'
$r = Send-TestApproval $client $t0.AddSeconds(8)
Assert-Equal "$($r.Alert)|$(Get-StatusLabel $entry)|$($entry.AlertAt -eq $t0.AddSeconds(8))" 'True|許可待ち|True' '本当に待っていれば、知らせる'
Assert-Equal (Resolve-CodexHolds $t0.AddSeconds(20)) $false '確かめたあとは、時間がたっても 2 回知らせない'
Assert-Equal (Get-StatusLabel $entry) '許可待ち' '確かめた許可待ちを保つ'
Disconnect-CodexDaemon
Assert-Equal "$(Get-StatusLabel $entry)|$(Resolve-CodexHolds $t0.AddSeconds(21))" '許可要求|False' '確かめたあとで切れたら、hook の許可要求に戻す（知らせない）'

$null = Start-TestHold
$entry = $script:State['codex:t1']
$r = Send-TestDaemonStatus $client $t0.AddSeconds(5)
Assert-Equal "$($r.Alert)|$(Get-StatusLabel $entry)" 'False|実行中' '自動のレビューなら、知らせない'
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(30))|$(Get-StatusLabel $entry)" 'False|実行中' '自動のレビューなら、時間がたっても知らせない'
Assert-Equal (Send-TestApproval $client $t0.AddSeconds(31)).Alert $true 'あとから本当の許可待ちになれば、知らせる'

$null = Start-TestHold
$null = Send-TestDaemonStatus $client $t0.AddSeconds(5)
Assert-Equal (Update-CodexState @((New-AskRecord 10)) $t0.AddSeconds(12) -HoldApproval) $false '次の許可要求も、確かめるまで知らせない'
Assert-Equal (Resolve-CodexHolds $t0.AddSeconds(17)) $true '次の許可要求も、答えがなければ知らせる'

$null = Start-TestHold
$entry = $script:State['codex:t1']
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(9))|$(Get-StatusLabel $entry)|$($entry.Unread)|$($entry.AlertAt -eq $t0.AddSeconds(9))" 'True|許可要求|True|True' '答えがなければ、hook のとおり知らせる'
Assert-Equal (Resolve-CodexHolds $t0.AddSeconds(10)) $false '答えがないときも、知らせるのは 1 回'

$null = Start-TestHold
$entry = $script:State['codex:t1']
Disconnect-CodexDaemon
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(5))|$(Get-StatusLabel $entry)|$($entry.Unread)" 'True|許可要求|True' '確かめる前に切れたら、すぐに知らせる'
$null = Start-TestHold
$null = Send-TestThreadType $client $t0.AddSeconds(5) 'notLoaded'
Assert-Equal (Resolve-CodexHolds $t0.AddSeconds(5)) $true '読めなければ、すぐに知らせる'
$null = Start-TestHold
Request-CodexRefresh $client $t0.AddSeconds(5)
$req = ConvertFrom-Json (Read-Outbox $client)[0].Text
$null = Invoke-CodexMessage $client (New-ThreadResult $req.id 't1' 'active' @('somethingNew')) $t0.AddSeconds(5)
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(6))|$(Resolve-CodexHolds $t0.AddSeconds(9))" 'False|True' '知らない待ちは、確かめたことにしない'

$null = Start-TestHold
$entry = $script:State['codex:t1']
$r = Send-TestThreadType $client $t0.AddSeconds(5) 'systemError'
Assert-Equal "$($r.Alert)|$(Resolve-CodexHolds $t0.AddSeconds(9))|$(Get-StatusLabel $entry)" 'True|False|エラー' '預かっているあいだにエラーで止まったら、エラーだけを知らせる'
$null = Start-TestHold
$entry = $script:State['codex:t1']
$null = Update-CodexState @((New-TurnRecord 5 'a')) $t0.AddSeconds(6) -HoldApproval
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(9))|$(Get-StatusLabel $entry)" 'False|実行中' '確かめる前に次へ進んだら、知らせない'
$null = Start-TestHold
$entry = $script:State['codex:t1']
Assert-Equal (Update-CodexState @((New-TurnRecord 5 'a' 'idle' -Done)) $t0.AddSeconds(6) -HoldApproval) $true '確かめる前に終わったら、完了を知らせる'
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(9))|$(Get-StatusLabel $entry)" 'False|完了' '完了のあとに、許可要求を知らせない'

$script:State = @{}
Assert-Equal (Update-CodexState @((New-AskRecord 2)) $t0.AddSeconds(4) -HoldApproval) $false '初めて見た許可要求も、確かめるまで知らせない'
Assert-Equal "$((Send-TestApproval $client $t0.AddSeconds(5)).Alert)|$(Get-StatusLabel $script:State['codex:t1'])" 'True|許可待ち' '初めて見た許可要求も、確かめたら知らせる'
$script:State = @{}
$null = Update-CodexState @((New-TurnRecord 1 'a')) $t0
$null = Send-TestApproval $client $t0.AddSeconds(3)
Assert-Equal "$(Update-CodexState @((New-AskRecord 2)) $t0.AddSeconds(4) -HoldApproval)|$(Resolve-CodexHolds $t0.AddSeconds(9))|$(Get-StatusLabel $script:State['codex:t1'])" 'False|False|許可待ち' 'デーモンが先に知らせた許可待ちは、預からない'
# If the connection is lost after the answer that it is not waiting, it is not announced
$null = Start-TestHold
$entry = $script:State['codex:t1']
$null = Send-TestDaemonStatus $client $t0.AddSeconds(5)
Disconnect-CodexDaemon
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(20))|$(Get-StatusLabel $entry)|$($null -eq $entry.HookSnapshot)" 'False|実行中|True' '待っていないと分かったあとで切れても、知らせない'
$null = Update-CodexState @((New-AskRecord 2)) $t0.AddSeconds(21) -HoldApproval
Assert-Equal "$($entry.WaitingFor)|$(Get-StatusLabel $entry)" '|実行中' '同じ記録を読み直しても、預かった状態を崩さない'
# If it really waits later, losing the connection goes back to the permission request of the hook
$null = Send-TestApproval $client $t0.AddSeconds(22)
Disconnect-CodexDaemon
Assert-Equal (Get-StatusLabel $entry) '許可要求' 'あとから確かめた許可待ちも、切れたら許可要求に戻す'
# If the turn has ended (idle), it is not waiting for the user. Finishing is left to the hook
$null = Start-TestHold
$null = Send-TestThreadType $client $t0.AddSeconds(5) 'idle'
Assert-Equal (Resolve-CodexHolds $t0.AddSeconds(20)) $false 'ターンが終わっていれば、許可要求を知らせない'
# The answer arrived after it was announced because there was none
$null = Start-TestHold
$entry = $script:State['codex:t1']
$null = Resolve-CodexHolds $t0.AddSeconds(9)
Assert-Equal "$((Send-TestApproval $client $t0.AddSeconds(10)).Alert)|$(Get-StatusLabel $entry)" 'False|許可待ち' '知らせたあとで確かめられても、2 回知らせない'
# The answer to a query that was sent before it was held back is not used
$script:State = @{}
$null = Update-CodexState @((New-TurnRecord 1 'a')) $t0
Request-CodexRefresh $client $t0.AddSeconds(3)
$req = ConvertFrom-Json (Read-Outbox $client)[0].Text
$null = Update-CodexState @((New-AskRecord 2)) $t0.AddSeconds(4) -HoldApproval
$null = Invoke-CodexMessage $client (New-ThreadResult $req.id 't1' 'active' @()) $t0.AddSeconds(5)
Assert-Equal (Resolve-CodexHolds $t0.AddSeconds(9)) $true '預かる前の照会の答えでは、待っていないことにしない'
# More requests in a row do not make the wait longer
$null = Start-TestHold
$null = Update-CodexState @((New-AskRecord 6)) $t0.AddSeconds(8) -HoldApproval
Assert-Equal (Resolve-CodexHolds $t0.AddSeconds(9)) $true '次の許可要求が続いても、5 秒を超えて預からない'
# If the wait is already shown, it stays until it is confirmed
$null = Update-CodexState @((New-AskRecord 12)) $t0.AddSeconds(14) -HoldApproval
$entry = $script:State['codex:t1']
Assert-Equal (Get-StatusLabel $entry) '許可要求' '出している許可要求を、確かめるあいだ消さない'
Assert-Equal "$((Send-TestApproval $client $t0.AddSeconds(15)).Alert)|$(Get-StatusLabel $entry)" 'True|許可待ち' '出しているときも、次の要求を確かめたら知らせる'
$null = Update-CodexState @((New-AskRecord 22)) $t0.AddSeconds(24) -HoldApproval
$r = Send-TestDaemonStatus $client $t0.AddSeconds(25)
Assert-Equal "$($r.Changed)|$($r.Alert)|$(Get-StatusLabel $entry)" 'True|False|実行中' '次の要求が自動のレビューなら、出していた許可待ちを消す'
# When it arrives while waiting for an answer
$script:State = @{}
$null = Update-CodexState @((New-TurnRecord 1 'a')) $t0
$entry = $script:State['codex:t1']
$null = Send-TestDaemonStatus $client $t0.AddSeconds(2) @('waitingOnUserInput')
$null = Update-CodexState @((New-AskRecord 3)) $t0.AddSeconds(5) -HoldApproval
Assert-Equal (Get-StatusLabel $entry) '質問待ち' '預かるあいだも、質問待ちを残す'
$r = Send-TestDaemonStatus $client $t0.AddSeconds(6) @('waitingOnUserInput')
Assert-Equal "$($r.Alert)|$(Resolve-CodexHolds $t0.AddSeconds(20))|$(Get-StatusLabel $entry)" 'False|False|質問待ち' '質問待ちのままなら、もう一度知らせない'
# A permission request of a subagent cannot be confirmed with the state of the parent
$script:State = @{}
$null = Update-CodexState @((New-TurnRecord 1 'a')) $t0
$entry = $script:State['codex:t1']
Assert-Equal (Update-CodexState @((New-AskRecord 2 -Agent)) $t0.AddSeconds(4) -HoldApproval) $true 'ID の分からないサブエージェントの許可要求は、預からずに知らせる'
$next = New-AskRecord 5
$next.Asks['-'] = Get-TestTicks $t0.AddSeconds(2)
$null = Update-CodexState @($next) $t0.AddSeconds(7) -HoldApproval
$r = Send-TestDaemonStatus $client $t0.AddSeconds(8)
Assert-Equal "$($r.Alert)|$(Resolve-CodexHolds $t0.AddSeconds(20))|$(Get-StatusLabel $entry)" 'False|False|許可要求' '親の要求が自動のレビューでも、サブエージェントの許可要求を消さない'
foreach ($kind in 'vscode', 'terminal') {
    $script:State = @{}
    Assert-Equal (Update-CodexState @((New-AskRecord 2 $kind)) $t0.AddSeconds(4) -HoldApproval) $true "${kind}: 確かめられないので、すぐに知らせる"
}
$script:State = @{}
Assert-Equal (Update-CodexState @((New-AskRecord 2)) $t0.AddSeconds(4)) $true '連携がオフなら、すぐに知らせる'
# Permission requests of subagents. The hook arrives with the ID of the parent session, but the mark "waiting for permission" is on the thread of the subagent.
# With the shared daemon on, ask about the thread of the subagent before announcing (D-261)
function New-ChildRecord {
    # A record in which the parent went on at $Parent seconds and the subagents in $Asks (thread ID -> seconds) asked for permission
    param([int]$Parent, [hashtable]$Asks = @{}, [string]$Status = 'busy', [switch]$Done, [string]$Kind = 'daemon', [string]$WaitingFor = '')
    $record = New-CodexRecord 't1' $Status (Get-TestTicks $t0.AddSeconds($Parent)) -Done:$Done -Kind $Kind -WaitingFor $WaitingFor
    $list = [ordered]@{}
    foreach ($id in $Asks.Keys) { $list[$id] = Get-TestTicks $t0.AddSeconds($Asks[$id]) }
    if ($list.Count) { $record | Add-Member -NotePropertyName AgentAsks -NotePropertyValue ([pscustomobject]$list) }
    return ConvertTo-CodexSession $record
}
function Send-TestThreads {
    # Asks the daemon, and answers for each thread ($Answers. Thread ID -> an array of marks, or a type other than active. error means that it cannot be read). The parent is running unless it is given
    param([int]$Sec, [hashtable]$Answers = @{}, $Client = $script:ChildClient)
    $now = $t0.AddSeconds($Sec)
    Request-CodexRefresh $Client $now
    $sum = [pscustomobject]@{ Alert = $false; Changed = $false; Asked = '' }
    $asked = @()
    foreach ($frame in (Read-Outbox $Client)) {
        $req = ConvertFrom-Json $frame.Text
        $tid = $req.params.threadId
        $asked += $tid
        $answer = $Answers[$tid]
        if ($answer -is [string] -and $answer -eq 'error') { $text = ConvertTo-Json -Compress @{ id = $req.id; error = @{ code = 1; message = 'x' } } }
        elseif ($answer -is [string]) { $text = New-ThreadResult $req.id $tid $answer }
        else { $text = New-ThreadResult $req.id $tid 'active' @($answer | Where-Object { $_ }) }
        $r = Invoke-CodexMessage $Client $text $now
        if ($r.Alert) { $sum.Alert = $true }
        if ($r.Changed) { $sum.Changed = $true }
    }
    $sum.Asked = @($asked | Sort-Object) -join ','
    return $sum
}
function Start-TestChild {
    # Goes on to where the permission request of a subagent (at 2 seconds) arrives for a running parent (at 4 seconds)
    param([switch]$NoHold)
    $script:State = @{}
    $script:ChildClient = New-CodexClient '1'
    $script:ChildClient.Phase = 'Ready'
    $null = Update-CodexState @((New-ChildRecord 1)) $t0
    $script:Child = $script:State['codex:t1']
    return Update-CodexState @((New-ChildRecord 1 @{ child = 2 })) $t0.AddSeconds(4) -HoldApproval:(-not $NoHold)
}
$waiting = @{ child = @('waitingOnApproval') }
Assert-Equal "$(Start-TestChild)|$(Get-StatusLabel $Child)|$($Child.Unread)" 'False|実行中|False' 'サブエージェントの許可要求も、確かめるまで知らせない'
Assert-Equal (Resolve-CodexHolds $t0.AddSeconds(8)) $false 'サブエージェントの分も、5 秒たつまで待つ'
$r = Send-TestThreads 8
Assert-Equal "$($r.Asked)|$($r.Alert)|$($r.Changed)|$(Get-StatusLabel $Child)" 'child,t1|False|False|実行中' 'サブエージェントのスレッドの ID でも尋ね、自動のレビューなら知らせない'
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(30))|$(Update-CodexState @((New-ChildRecord 1 @{ child = 2 })) $t0.AddSeconds(34) -HoldApproval)|$(Resolve-CodexHolds $t0.AddSeconds(60))" 'False|False|False' '確かめた要求は、時間がたっても、記録を読み直しても、知らせない'
$r = Send-TestThreads 61 $waiting
Assert-Equal "$($r.Alert)|$($r.Changed)|$(Get-StatusLabel $Child)" 'True|True|許可待ち' 'あとから本当の許可待ちになれば、知らせる'

# When it is really waiting
$null = Start-TestChild
$r = Send-TestThreads 5 $waiting
$notice = Get-AlertNotice -Entries @($Child) -Now $t0.AddSeconds(5)
Assert-Equal "$($r.Alert)|$(Get-StatusLabel $Child)|$($Child.Unread)|$($notice.Title)|$($notice.Text)" 'True|許可待ち|True|許可待ち · t1|Codex' 'サブエージェントが本当に待っていれば、親のセッションの許可待ちとして知らせる'
Assert-Equal "$((Send-TestThreads 6 $waiting).Alert)|$(Resolve-CodexHolds $t0.AddSeconds(20))|$($Child.Since -eq $t0.AddSeconds(5))" 'False|False|True' '同じ待ちは、1 回だけ知らせる'
Assert-Equal "$(Update-CodexState @((New-ChildRecord 7 @{ child = 2 })) $t0.AddSeconds(9) -HoldApproval)|$(Get-StatusLabel $Child)" 'False|許可待ち' '待っているあいだに親が進んでも、待ちを消さず、知らせ直さない'
$r = Send-TestThreads 10
Assert-Equal "$($r.Alert)|$($r.Changed)|$(Get-StatusLabel $Child)|$($Child.Unread)" 'False|True|実行中|False' '許可したら、親の状態に戻す'
# The daemon finds the next request before the hook
$r = Send-TestThreads 15 $waiting
Assert-Equal "$($r.Alert)|$(Update-CodexState @((New-ChildRecord 7 @{ child = 14 })) $t0.AddSeconds(16) -HoldApproval)|$((Send-TestThreads 17 $waiting).Alert)|$(Resolve-CodexHolds $t0.AddSeconds(30))" 'True|False|False|False' '次の要求は知らせ、同じ要求の hook があとから届いても、もう一度知らせない'

# More requests in a row do not make the wait longer
$null = Start-TestChild
$null = Update-CodexState @((New-ChildRecord 1 @{ child = 6 })) $t0.AddSeconds(8) -HoldApproval
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(8))|$(Resolve-CodexHolds $t0.AddSeconds(9))|$(Resolve-CodexHolds $t0.AddSeconds(13))" 'False|True|False' '同じサブエージェントの次の要求が続いても、5 秒を超えて預からない'

# Without an answer, after losing the connection, and when it cannot be read
$null = Start-TestChild
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(9))|$(Get-StatusLabel $Child)|$($Child.AlertAt -eq $t0.AddSeconds(9))|$(Resolve-CodexHolds $t0.AddSeconds(10))" 'True|許可要求|True|False' '答えがなければ、hook のとおりに 1 回だけ知らせる'
Assert-Equal "$((Send-TestThreads 11 $waiting).Alert)|$(Get-StatusLabel $Child)|$($Child.Since -eq $t0.AddSeconds(9))" 'False|許可待ち|True' '知らせたあとで確かめられても、2 回知らせない'
$null = Start-TestChild
$null = Resolve-CodexHolds $t0.AddSeconds(9)
Assert-Equal "$((Send-TestThreads 11).Changed)|$(Get-StatusLabel $Child)" 'True|実行中' '知らせたあとで待っていないと分かったら、消す'
$null = Start-TestChild
Disconnect-CodexDaemon
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(5))|$(Get-StatusLabel $Child)|$(Resolve-CodexHolds $t0.AddSeconds(6))" 'True|許可要求|False' '確かめる前に切れたら、すぐに 1 回だけ知らせる'
$null = Start-TestChild
$null = Send-TestThreads 5
Disconnect-CodexDaemon
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(20))|$(Get-StatusLabel $Child)" 'False|実行中' '待っていないと分かったあとで切れても、知らせない'
foreach ($type in 'error', 'systemError') {
    $null = Start-TestChild
    Assert-Equal "$((Send-TestThreads 5 @{ child = $type }).Alert)|$(Get-StatusLabel $Child)|$(Resolve-CodexHolds $t0.AddSeconds(20))" 'True|許可要求|False' "サブエージェントの状態を読めなければ、hook のとおりに 1 回だけ知らせる（$type）"
}
$null = Start-TestChild
Assert-Equal "$((Send-TestThreads 5 @{ child = @('somethingNew') }).Alert)|$(Resolve-CodexHolds $t0.AddSeconds(9))" 'False|True' '知らない印は、待っていないことにしない'
foreach ($type in 'idle', 'notLoaded') {
    $null = Start-TestChild
    Assert-Equal "$((Send-TestThreads 5 @{ child = $type }).Alert)|$(Resolve-CodexHolds $t0.AddSeconds(20))|$((Send-TestThreads 21 $waiting).Alert)" 'False|False|True' "止まっていれば知らせず、あとから待ちになれば知らせる（$type）"
}
# The connection is lost after it was confirmed, and is made again. Seen is kept too
foreach ($moved in $false, $true) {
    $null = Start-TestChild
    $null = Send-TestThreads 5 $waiting
    if ($moved) { $null = Update-CodexState @((New-ChildRecord 7 @{ child = 2 })) $t0.AddSeconds(8) -HoldApproval }
    Set-EntrySeen -Entry $Child
    $mark = Get-StatusLabel $Child
    Disconnect-CodexDaemon
    $off = "$(Get-StatusLabel $Child)|$(Resolve-CodexHolds $t0.AddSeconds(9))"
    $next = New-CodexClient '1'
    $next.Phase = 'Ready'
    $again = Send-TestThreads 40 $waiting $next
    $expected = if ($moved) { '実行中' } else { '許可要求（確認済み）' }
    Assert-Equal "$mark|$off|$($again.Alert)|$(Get-StatusLabel $Child)" "許可待ち（確認済み）|$expected|False|False|許可待ち（確認済み）" "確かめたあとで切れたら hook のとおりに戻し、つなぎ直しても知らせ直さない（親が進んだ: $moved）"
}
# Connected after it was announced without a connection
Assert-Equal "$(Start-TestChild -NoHold)|$(Get-StatusLabel $Child)|$((Send-TestThreads 6 $waiting).Alert)|$(Get-StatusLabel $Child)" 'True|許可要求|False|許可待ち' 'つなげないあいだに知らせた要求は、つながっても知らせ直さない'

# Two subagents
$null = Start-TestChild
$null = Send-TestThreads 5 $waiting
$both = @{ child = @('waitingOnApproval'); child2 = @('waitingOnApproval') }
$held = Update-CodexState @((New-ChildRecord 1 @{ child = 2; child2 = 6 })) $t0.AddSeconds(8) -HoldApproval
$r = Send-TestThreads 9 $both
Assert-Equal "$held|$($r.Asked)|$($r.Alert)|$($Child.Since -eq $t0.AddSeconds(9))|$((Send-TestThreads 10 $both).Alert)" 'False|child,child2,t1|True|True|False' '1 つが待っているあいだに、もう 1 つが待っても知らせる'
$r = Send-TestThreads 11 @{ child2 = @('waitingOnApproval') }
Assert-Equal "$($r.Alert)|$(Get-StatusLabel $Child)|$((Send-TestThreads 12).Changed)|$(Get-StatusLabel $Child)" 'False|許可待ち|True|実行中' '片方を許可しても、もう片方が待っていれば残す'

# When the parent has finished. The parent does not become running, and the connection does not stay open
$null = Start-TestChild
Assert-True (Update-CodexState @((New-ChildRecord 6 -Status 'idle' -Done)) $t0.AddSeconds(8) -HoldApproval) '確かめる前に親が終わったら、完了を知らせる'
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(20))|$(Get-StatusLabel $Child)|$(@(Get-CodexDaemonEntries).Count)" 'False|完了|0' '終わったあとに、前の許可要求を知らせない'
$null = Start-TestChild
$null = Send-TestThreads 5 $waiting
$ended = Update-CodexState @((New-ChildRecord 6 -Status 'idle' -Done)) $t0.AddSeconds(8) -HoldApproval
Assert-Equal "$ended|$(Get-StatusLabel $Child)|$($Child.AlertAt -eq $t0.AddSeconds(8))|$($Child.Unread)" 'True|完了|True|True' 'サブエージェントの待ちを出しているあいだに親が終わったら、完了を知らせる'
$null = Update-CodexState @((New-ChildRecord 6 @{ child = 21 } -Status 'idle' -Done)) $t0.AddSeconds(23) -HoldApproval
Assert-Equal "$(Get-StatusLabel $Child)|$($Child.Unread)|$(@(Get-CodexDaemonEntries).Count)" '完了|True|1' '親が終わったあとの許可要求を確かめるあいだ、完了のままにする'
$r = Send-TestThreads 24 $waiting
Assert-Equal "$($r.Asked)|$($r.Alert)|$(Get-StatusLabel $Child)" 'child|True|許可待ち' '親には尋ねず、サブエージェントの待ちを知らせる'
$null = Send-TestThreads 26
Assert-Equal "$(Get-StatusLabel $Child)|$($Child.Unread)|$($Child.Since -eq $t0.AddSeconds(8))|$(@(Get-CodexDaemonEntries).Count)" '完了|True|True|1' '許可したら、未確認の完了に戻し、サブエージェントが動いているあいだは追う'
$null = Send-TestThreads 28 @{ child = 'idle' }
Assert-Equal (@(Get-CodexDaemonEntries).Count) 0 'サブエージェントも止まったら、もうつながない'
$null = Update-CodexState @((New-ChildRecord 6 @{ child = 31 } -Status 'idle' -Done)) $t0.AddSeconds(33) -HoldApproval
$null = Send-TestThreads 34 $waiting
Set-EntrySeen -Entry $Child
$null = Send-TestThreads 36
Assert-Equal (Get-StatusLabel $Child) '待機' '待ちを開いて確かめたら、その下の完了も確認したことにする'
$null = Update-CodexState @((New-ChildRecord 6 @{ child = 41 } -Status 'idle' -Done)) $t0.AddSeconds(43) -HoldApproval
Disconnect-CodexDaemon
Assert-Equal (Resolve-CodexHolds $t0.AddSeconds(44)) $true '親が終わっていても、切れたら、確かめる前の許可要求を知らせる'

# Does not miss waits and errors of the parent (D-244)
$null = Start-TestChild
$null = Send-TestThreads 5 $waiting
$r = Send-TestThreads 6 @{ child = @('waitingOnApproval'); t1 = @('waitingOnUserInput') }
Assert-Equal "$($r.Alert)|$(Get-StatusLabel $Child)|$((Send-TestThreads 7 $waiting).Alert)|$(Get-StatusLabel $Child)" 'True|質問待ち|False|許可待ち' 'サブエージェントが待っているあいだも、親の質問待ちを知らせ、答えたらサブエージェントの待ちに戻す'
$r = Send-TestThreads 8 @{ child = @('waitingOnApproval'); t1 = 'systemError' }
Assert-Equal "$($r.Alert)|$(Get-StatusLabel $Child)" 'True|エラー' 'サブエージェントが待っているあいだも、親のエラーを知らせる'
$null = Start-TestChild
$null = Update-CodexState @((New-ChildRecord 5 @{ child = 2 } -Status 'waiting' -WaitingFor 'permission prompt')) $t0.AddSeconds(6) -HoldApproval
$null = Send-TestThreads 7 @{ t1 = 'error' }
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(8))|$(Get-StatusLabel $Child)" 'True|許可要求' 'サブエージェントが待っていなくても、親の許可要求を、確かめたことにしない'
$null = Start-TestChild
$null = Update-CodexState @((New-ChildRecord 5 @{ child = 2 } -Status 'waiting' -WaitingFor 'permission prompt')) $t0.AddSeconds(6) -HoldApproval
$null = Send-TestThreads 7 @{ child = @('somethingNew') }
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(9))|$(Get-StatusLabel $Child)|$(Resolve-CodexHolds $t0.AddSeconds(12))" 'True|許可要求|False' '親が待っていなくても、サブエージェントの許可要求を、確かめたことにしない'

$null = Start-TestChild
$null = Send-TestThreads 5 @{ t1 = @('waitingOnUserInput') }
$r = Send-TestThreads 6 @{ child = @('waitingOnApproval'); t1 = @('waitingOnUserInput') }
Assert-Equal "$($r.Alert)|$(Get-StatusLabel $Child)|$((Get-AlertNotice -Entries @($Child) -Now $t0.AddSeconds(6)).Title)" 'True|許可待ち|許可待ち · t1' '親が質問で待っているあいだに、サブエージェントが許可を求めたら、知らせる'
$null = Send-TestThreads 7 @{ t1 = @('waitingOnUserInput') }
Assert-Equal "$(Get-StatusLabel $Child)|$($Child.Since -eq $t0.AddSeconds(5))" '質問待ち|True' 'サブエージェントの許可が済んだら、親の質問待ちに戻す'

# The answer to a query that was sent before the request is not used. When a change of the state is announced, it asks again
$null = Start-TestChild
$null = Send-TestThreads 5
Request-CodexRefresh $ChildClient $t0.AddSeconds(6)
$old = @(foreach ($frame in (Read-Outbox $ChildClient)) { ConvertFrom-Json $frame.Text }) | Where-Object { $_.params.threadId -eq 'child' }
$null = Update-CodexState @((New-ChildRecord 1 @{ child = 7 })) $t0.AddSeconds(8) -HoldApproval
$null = Invoke-CodexMessage $ChildClient (New-ThreadResult $old.id 'child' 'active') $t0.AddSeconds(9)
Assert-Equal (Resolve-CodexHolds $t0.AddSeconds(13)) $true '求める前の照会の答えでは、待っていないことにしない'
$null = Start-TestChild
$null = Send-TestThreads 5
Request-CodexRefresh $ChildClient $t0.AddSeconds(6) -NewOnly
$quiet = (Read-Outbox $ChildClient).Count
$null = Invoke-CodexMessage $ChildClient '{"method":"thread/status/changed","params":{"threadId":"child"}}' $t0.AddSeconds(7)
Request-CodexRefresh $ChildClient $t0.AddSeconds(7) -NewOnly
Assert-Equal "$quiet|$((ConvertFrom-Json (Read-Outbox $ChildClient)[0].Text).params.threadId)" '0|child' 'サブエージェントの状態が変わったら、そのスレッドだけを尋ね直す'

# When andon was restarted (there are only the records)
$script:State = @{}
$held = Update-CodexState @((New-ChildRecord 1 @{ child = 2 })) $t0.AddSeconds(50) -HoldApproval
$Child = $script:State['codex:t1']
Assert-Equal "$held|$(Get-StatusLabel $Child)|$(Resolve-CodexHolds $t0.AddSeconds(55))|$(Get-StatusLabel $Child)" 'False|実行中|True|許可要求' '初めて見た許可要求も、確かめるまで知らせない'
$script:State = @{}
$null = Update-CodexState @((New-ChildRecord 5 @{ child = 2 })) $t0.AddSeconds(50) -HoldApproval
$Child = $script:State['codex:t1']
$script:ChildClient = New-CodexClient '1'
$ChildClient.Phase = 'Ready'
Assert-Equal "$(Resolve-CodexHolds $t0.AddSeconds(60))|$((Send-TestThreads 61 $waiting).Alert)" 'False|True' '求めたあとに親が進んでいれば、デーモンが待ちと答えたときだけ知らせる'

# When the shared daemon option is off, or it is not the shared daemon. Only the hook decides
foreach ($kind in 'daemon', 'vscode', 'terminal') {
    $script:State = @{}
    $hold = $kind -ne 'daemon'
    $null = Update-CodexState @((New-ChildRecord 1 -Kind $kind)) $t0 -HoldApproval:$hold
    $Child = $script:State['codex:t1']
    $first = Update-CodexState @((New-ChildRecord 1 @{ child = 2 } -Kind $kind)) $t0.AddSeconds(4) -HoldApproval:$hold
    Assert-Equal "$first|$(Get-StatusLabel $Child)|$(Update-CodexState @((New-ChildRecord 1 @{ child = 2 } -Kind $kind)) $t0.AddSeconds(5) -HoldApproval:$hold)" 'True|許可要求|False' "${kind}: 確かめられなければ、すぐに 1 回だけ知らせる"
    $second = Update-CodexState @((New-ChildRecord 1 @{ child = 6 } -Kind $kind)) $t0.AddSeconds(8) -HoldApproval:$hold
    Assert-Equal "$second|$($Child.Since -eq $t0.AddSeconds(8))" 'True|True' "${kind}: 次の要求も知らせる"
    $null = Update-CodexState @((New-ChildRecord 9 @{ child = 6 } -Kind $kind)) $t0.AddSeconds(10) -HoldApproval:$hold
    Assert-Equal "$(Get-StatusLabel $Child)|$($Child.Unread)" '実行中|False' "${kind}: 親が進んだら消す"
}
# Held back only if it is likely to be confirmed
$script:NextDaemonTry = [datetime]::MinValue
$script:UseDaemon = $false
Assert-Equal (Test-CodexHoldReady $t0) $false '連携がオフなら、預からない'
$script:UseDaemon = $true
Assert-Equal (Test-CodexHoldReady $t0) $true '連携がオンなら、預かる'
$script:NextDaemonTry = $t0.AddSeconds(20)
Assert-Equal (Test-CodexHoldReady $t0) $false 'つなぎ直すまで間があれば、預からない'
$script:UseDaemon = $false
$script:NextDaemonTry = [datetime]::MinValue
# How it is connected. Update-Codex is after the boundary, so load its text and run it with real record files
$holdDir = Join-Path ([IO.Path]::GetTempPath()) ('andon-hold-' + [guid]::NewGuid().ToString('N'))
try {
    $null = New-Item -ItemType Directory -Path $holdDir
    . ([scriptblock]::Create((Get-AndonFunctionText 'Update-Codex')))
    $FallbackSec = 30
    $script:CodexStateDir = $holdDir
    foreach ($on in $true, $false) {
        $script:UseDaemon = $on
        $script:NextDaemonTry = [datetime]::MinValue
        $script:CodexSignature = $null
        $script:NextCodexCheck = [datetime]::MinValue
        $script:State = @{}
        $wall = Get-Date
        $record = New-CodexRecord 't1' 'waiting' (Get-TestTicks $wall) -WaitingFor 'permission prompt'
        [IO.File]::WriteAllText((Join-Path $holdDir 't1.json'), (ConvertTo-Json $record), (New-Object Text.UTF8Encoding($false)))
        $r = Update-Codex -Now $wall
        Assert-Equal "$($r.Alert)|$(Get-StatusLabel $script:State['codex:t1'])" $(if ($on) { 'False|実行中' } else { 'True|許可要求' }) "Update-Codex は、連携の設定に合わせて預かる（$on）"
        # For subagents, check with records that the real hook wrote
        $record.At = Get-TestTicks $wall.AddHours(-25)
        $kept = foreach ($hours in 1, 25) {
            $record | Add-Member -Force -NotePropertyName AgentAsks -NotePropertyValue ([pscustomobject]@{ child = (Get-TestTicks $wall.AddHours(-$hours)) })
            [IO.File]::WriteAllText((Join-Path $holdDir 'old.json'), (ConvertTo-Json $record), (New-Object Text.UTF8Encoding($false)))
            @((Read-CodexSessions -Dir $holdDir -Now $wall) | Where-Object { $_.At -eq $record.At }).Count
        }
        Assert-Equal ($kept -join ',') '1,0' '親が 24 時間進んでいなくても、サブエージェントが許可を求めていれば、記録を残す'
        Remove-Item -LiteralPath (Join-Path $holdDir 't1.json')
        $script:CodexSignature = $null
        $script:NextDaemonTry = [datetime]::MinValue
        $script:State = @{}
        $hookProcesses = { @([pscustomobject]@{ ProcessId = $PID; ParentProcessId = 0; CreationDate = (Get-Process -Id $PID).StartTime; Name = 'codex.exe'; CommandLine = 'codex app-server --managed-daemon' }) }
        Invoke-AndonCodexHook (New-HookPayload 'UserPromptSubmit' 't1') $holdDir (Get-TestTicks $wall.AddSeconds(-3)) $hookProcesses
        Invoke-AndonCodexHook (New-HookPayload 'PermissionRequest' 't1' 'child-turn' @{ agent_id = '0199-child'; agent_type = 'worker' }) $holdDir (Get-TestTicks $wall.AddSeconds(-1)) $hookProcesses
        $r = Update-Codex -Now $wall
        $e = $script:State['codex:t1']
        Assert-Equal "$($e.HostKind)|$($r.Alert)|$(Get-StatusLabel $e)|$($e.Asks['0199-child'].At -eq (Get-TestTicks $wall.AddSeconds(-1)))" $(if ($on) { 'daemon|False|実行中|True' } else { 'daemon|True|許可要求|True' }) "hook が書いたサブエージェントの許可要求を、記録から読んで扱う（$on）"
    }
}
finally {
    Remove-Item -LiteralPath $holdDir -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item Function:\Update-Codex -ErrorAction SilentlyContinue
    $script:CodexStateDir = $null
}
$holdCall = @($andonAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Resolve-CodexHolds' }, $true))
Assert-Equal $holdCall.Count 1 'Resolve-CodexHolds を呼ぶのは、timer の 1 か所'
if ($holdCall.Count -eq 1) {
    $try = $holdCall[0].Parent
    while ($try -and $try -isnot [System.Management.Automation.Language.TryStatementAst]) { $try = $try.Parent }
    Assert-True ($try.Extent.Text -notmatch 'Update-CodexDaemon|Update-Codex |claude') '預かりの片付けは、ほかの失敗に巻き込まれない'
    $siblings = @($try.Parent.Statements)
    $at = [array]::IndexOf($siblings, $try)
    Assert-True ($at -gt 0 -and $siblings[$at - 1].Extent.Text -match 'Update-CodexDaemon') '預かりの片付けは、デーモンの答えを読んだすぐあとに行う'
    Assert-True (@($siblings[0..($at - 1)] | Where-Object { $_ -is [System.Management.Automation.Language.IfStatementAst] }).Count -eq 0) '預かりの片付けの前に、途中で戻る処理を置かない'
    Assert-True ($try.Extent.Text -match 'Invoke-Alert') '預かりの片付けで、知らせる'
}
$script:State = @{}
# Goes through the whole exchange with a real pipe. The FileStream of Windows PowerShell 5.1 can keep what was written without sending it,
# which a test with MemoryStream would not notice. Instead of the proxy, a script returns fixed answers
$pipeDir = Join-Path ([IO.Path]::GetTempPath()) ('andon-pipe-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $pipeDir
try {
    $fake = @(
        '$in = [Console]::OpenStandardInput(); $out = [Console]::OpenStandardOutput(); $b = New-Object byte[] 4096; $step = 0'
        'while (($n = $in.Read($b, 0, $b.Length)) -gt 0) {'
        '    $step++'
        '    $text = @("HTTP/1.1 101 OK`r`n`r`n", ''{"id":1,"result":{}}'', ''{"id":2,"result":{"thread":{"id":"t1","status":{"type":"systemError"}}}}'')[$step - 1]'
        '    $r = [Text.Encoding]::ASCII.GetBytes($text)'
        '    if ($step -gt 1) { $out.Write([byte[]](0x81, $r.Length), 0, 2) }'
        '    $out.Write($r, 0, $r.Length); $out.Flush()'
        '}'
    ) -join "`r`n"
    [IO.File]::WriteAllText((Join-Path $pipeDir 'fake.ps1'), $fake, [Text.Encoding]::ASCII)
    [IO.File]::WriteAllText((Join-Path $pipeDir 'codex.cmd'),
        "@powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"%~dp0fake.ps1`"`r`n", [Text.Encoding]::ASCII)
    $script:State = @{}
    $null = Update-CodexState @((New-TurnRecord 1 'a')) $t0
    $conn = Start-CodexConnection -CodexExe (Join-Path $pipeDir 'codex.cmd') -Version '9.9.9' -Now (Get-Date)
    try {
        $closed = $false
        $until = (Get-Date).AddSeconds(30)
        while ((Get-Date) -lt $until -and -not $closed -and $script:State['codex:t1'].Status -ne 'error') {
            $closed = (Receive-CodexConnection -Connection $conn -Now (Get-Date) -TimeoutSec 25).Closed
            Start-Sleep -Milliseconds 50
        }
        Assert-Equal "$($conn.Client.Phase)|$($script:State['codex:t1'].Status)" 'Ready|error' '本物のパイプで、接続から状態の取得まで通る'
    }
    finally { Stop-CodexConnection -Connection $conn }
}
finally { Remove-Item -LiteralPath $pipeDir -Recurse -Force -ErrorAction SilentlyContinue }
# An unknown state "error" of Claude Code and Orca is not announced, as before
$script:State = @{}
Assert-Equal (Update-SessionState -Sessions @((New-Session 1 'error')) -Now $t0) $false 'Claude の知らない状態は通知しない'
Assert-Equal "$(Get-Rank $script:State['1'])|$(Get-StatusLabel $script:State['1'])" '3|error' 'Claude の知らない状態は、そのまま出す'
$orca = New-StateEntry -Key 'orca:x' -Status 'error' -StartedAt $null -Now $t0
$orca.Kind = 'orca'
$orca.Agent = 'codex'
Assert-Equal "$(Get-Rank $orca)|$(Get-StatusLabel $orca)" '3|error' 'Orca の Codex の知らない状態も、そのまま出す'
Assert-Equal (ConvertTo-CodexSession (New-CodexRecord 't1' 'busy' 1)).Turn 't' '記録のターンの ID を読む'
$script:State = @{}

Write-Host '== Orca のリモートのセッション（D-141、D-143、D-145、D-147）'
# The values are made up. Do not write real server IDs, panes, paths or names
$envA = '11111111-2222-3333-4444-555555555555'
$envB = 'env-b'
function New-OrcaAgent {
    param([string]$Pane, [string]$State, [string]$Type = 'claude', [long]$At = 1000, [switch]$Interrupted, [string]$Parent = $null, [string]$Program = '')
    $programStatus = $null
    if ($Program) { $programStatus = [ordered]@{ state = $Program; message = 'secret status text' } }
    return [ordered]@{
        programStatus = $programStatus
        paneKey = $Pane; parentPaneKey = $Parent; state = $State; agentType = $Type; prompt = 'secret prompt text'
        lastAssistantMessage = 'secret reply text'; toolName = 'Bash'; toolInput = 'secret command'; interrupted = [bool]$Interrupted
        stateStartedAt = $At; updatedAt = $At + 5
    }
}
function New-OrcaWorktree { param([string]$Name, [string]$Path, [object[]]$Agents = @(), $Repo = $null) return [ordered]@{ repo = $Repo; displayName = $Name; path = $Path; status = 'active'; agents = @($Agents) } }
function ConvertTo-OrcaPsJson { param([object[]]$Worktrees, [bool]$Ok = $true, [bool]$Truncated = $false) return (ConvertTo-Json -Depth 8 ([ordered]@{ id = 'x'; ok = $Ok; result = [ordered]@{ worktrees = @($Worktrees); totalCount = @($Worktrees).Count; truncated = $Truncated } })) }
function Format-OrcaSession { param($S) return '{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}|{8}' -f $S.Key, $S.Status, $S.Done, $S.Name, $S.Cwd, $S.Agent, $S.At, $S.Active, $S.WaitingFor }

Assert-Equal "$(Test-OrcaKey 'orca:e:p')|$(Test-OrcaKey 'codex:a')|$(Test-OrcaKey '123')" 'True|False|False' 'Orca のリモートのセッションは、キーが orca: で始まる'
Assert-Equal "$(Test-OrcaId $envA)|$(Test-OrcaId 'tab-1:leaf_2')|$(Test-OrcaId 'term_a.b')" 'True|True|True' 'ID は、英数字と _ . : - だけ'
Assert-Equal "$(Test-OrcaId '')|$(Test-OrcaId '-x')|$(Test-OrcaId 'a b')|$(Test-OrcaId 'a"b')|$(Test-OrcaId 'a;b')|$(Test-OrcaId ('a' * 129))|$(Test-OrcaId "a`nb")" 'False|False|False|False|False|False|False' '空、記号で始まるもの、空白や引用符や ; や改行を含むもの、長すぎるものは、ID として使わない'
Assert-Equal (ConvertTo-OrcaText "  a`r`nb`tc  ") 'a  b c' '名前やパスは、制御文字を空白にして 1 行にする'
Assert-Equal "$((ConvertTo-OrcaText ('x' * 300) -Max 10).Length)|$(ConvertTo-OrcaText $null)|$(ConvertTo-OrcaText 12)" '10||' '長い文字は切り、文字でないものは空にする'

Assert-Throws { ConvertFrom-OrcaResult '' } '出力が空なら例外'
Assert-Throws { ConvertFrom-OrcaResult 'connection refused' } 'JSON でなければ例外'
Assert-Throws { ConvertFrom-OrcaResult '{"ok":false,"error":{"code":"runtime_unavailable"}}' } 'ok でなければ例外'
Assert-Equal (ConvertFrom-OrcaResult "warning`n{`"ok`":true,`"result`":{`"n`":3}}").n 3 'JSON の前に行が混ざっても読む'

$envJson = ConvertTo-Json -Depth 6 ([ordered]@{ ok = $true; result = [ordered]@{ environments = @(
                [ordered]@{ id = $envA; name = " Work Laptop`n"; endpoints = @(@{ endpoint = 'ws://example.invalid' }) }
                [ordered]@{ id = 'bad id'; name = 'x' }
                [ordered]@{ id = $envB; name = '' }
                [ordered]@{ id = 5; name = 'n' }
            ) } })
$envs = ConvertFrom-OrcaEnvironmentList $envJson
Assert-Equal (@($envs | ForEach-Object { "$($_.Id)=$($_.Name)" }) -join ',') "$envA=Work Laptop,env-b=env-b" 'ペアリング先の一覧は、ID の形が合うものだけ。名前は 1 行にし、なければ ID'
Assert-Equal (@($envs[0].PSObject.Properties.Name) -join ',') 'Id,Name' 'ペアリング先の一覧からは、ID と名前だけを取り出す（繋ぎ先は持たない）'
Assert-Equal (ConvertFrom-OrcaEnvironmentList '{"ok":true,"result":{"environments":[]}}').Count 0 'ペアリング先がなければ空'
Assert-Throws { ConvertFrom-OrcaEnvironmentList '{"ok":false}' } 'ペアリング先の一覧が失敗なら例外'

$psJson = ConvertTo-OrcaPsJson @(
    (New-OrcaWorktree 'proj-a' '/home/user/proj-a' @(
            (New-OrcaAgent 'tab1:leaf1' 'working' -At 1000)
            (New-OrcaAgent 'tab1:leaf2' 'done' -Type 'codex' -At 2000)
            (New-OrcaAgent 'tab1:leaf3' 'done' -At 3000 -Interrupted)
            (New-OrcaAgent 'tab1:leaf4' 'working' -Parent 'tab1:leaf1')
            (New-OrcaAgent 'tab1:leaf5' 'working' -Type 'gemini')
            (New-OrcaAgent 'tab 1:leaf6' 'working')
            (New-OrcaAgent 'tab1:leaf1' 'done')
        ))
    (New-OrcaWorktree "proj-b`nx" '/home/user/proj-b' @(
            (New-OrcaAgent 'tab2:leaf1' 'idle' -At 4000)
            (New-OrcaAgent 'tab2:leaf2' 'blocked' -At 5000)
            (New-OrcaAgent 'tab2:leaf3' 'Weird State!' -At 6000)
            (New-OrcaAgent 'tab2:leaf4' 'waiting' -At 7000 -Program 'blocked')
            (New-OrcaAgent 'tab2:leaf5' 'busy' -At 8000)
            (New-OrcaAgent 'tab2:leaf6' 'waiting' -At 9000 -Program 'working')
            (New-OrcaAgent 'tab2:leaf7' 'waiting' -At 9500)
            (New-OrcaAgent 'tab2:leaf8' 'shell' -At 9800)
        ))
    (New-OrcaWorktree 'empty' '/home/user/empty')
)
$remote = ConvertTo-OrcaRemoteSessions -Json $psJson -EnvId $envA
Assert-Equal (@($remote | ForEach-Object { Format-OrcaSession $_ }) -join "`n") (@(
        "orca:${envA}:tab1:leaf1|busy|False|proj-a (1)|/home/user/proj-a|claude|1000|True|"
        "orca:${envA}:tab1:leaf2|idle|True|proj-a (2)|/home/user/proj-a|codex|2000|False|"
        "orca:${envA}:tab1:leaf3|idle|False|proj-a (3)|/home/user/proj-a|claude|3000|False|"
        "orca:${envA}:tab2:leaf1|idle|False|proj-b x (1)|/home/user/proj-b|claude|4000|False|"
        "orca:${envA}:tab2:leaf2|blocked|False|proj-b x (2)|/home/user/proj-b|claude|5000|False|"
        "orca:${envA}:tab2:leaf4|waiting|False|proj-b x (3)|/home/user/proj-b|claude|7000|True|permission prompt"
        "orca:${envA}:tab2:leaf6|waiting|False|proj-b x (4)|/home/user/proj-b|claude|9000|True|"
        "orca:${envA}:tab2:leaf7|waiting|False|proj-b x (5)|/home/user/proj-b|claude|9500|True|"
    ) -join "`n") 'working は実行中、waiting は待ち（Orca が止まっていると見ていれば許可待ち）、done は完了、中断した done と idle は待機。知らない状態はそのまま出す。子の区画、ほかのエージェント、形の違う区画、重なり、形の違う状態、andon の状態の名前（busy、shell）は出さない'
Assert-Equal (@($remote[0].PSObject.Properties.Name) -join ',') 'Key,Status,WaitingFor,Done,Name,Cwd,Agent,PaneKey,At,Active' 'プロンプト、返事、ツールの入力は取り出さない'
Assert-True (-not ((ConvertTo-Json -Depth 5 $remote) -match 'secret')) '取り出したものに、プロンプトや返事の文字が入っていない'
Assert-Equal (ConvertTo-OrcaRemoteSessions -Json (ConvertTo-OrcaPsJson @()) -EnvId $envA).Count 0 'workspace がなければ空'
$named = ConvertTo-OrcaRemoteSessions -EnvId $envA -Json (ConvertTo-OrcaPsJson @(
        (New-OrcaWorktree 'main' '/home/user/proj-a' @((New-OrcaAgent 'n:1' 'working')) -Repo "proj-a`n")
        (New-OrcaWorktree '' '/home/user/proj-b' @((New-OrcaAgent 'n:2' 'working')) -Repo 'proj-b')
        (New-OrcaWorktree 'feature' '/home/user/proj-c' @((New-OrcaAgent 'n:3' 'working')) -Repo 7)
        (New-OrcaWorktree '' '/home/user/proj-d' @((New-OrcaAgent 'n:4' 'working')))
    ))
Assert-Equal (@($named | ForEach-Object { $_.Name }) -join '|') 'proj-a : main|proj-b|feature|' '名前は「プロジェクトの名前 : workspace の名前」。片方しかなければ、ある方だけ。文字でないプロジェクトの名前は使わない（D-151）'
$numbered = ConvertTo-OrcaRemoteSessions -EnvId $envA -Json (ConvertTo-OrcaPsJson @(
        (New-OrcaWorktree 'main' '/home/user/proj-a' @((New-OrcaAgent 'tabB:leaf1' 'working'), (New-OrcaAgent 'tabA:leaf2' 'done'), (New-OrcaAgent 'taba:leaf1' 'working' -Type 'gemini'), (New-OrcaAgent 'tabA:leaf1' 'working' -Type 'codex')) -Repo 'proj-a')
        (New-OrcaWorktree 'main' '/home/user/proj-b' @((New-OrcaAgent 'tabC:leaf1' 'working')) -Repo 'proj-b')
        (New-OrcaWorktree '' '/home/user/proj-c' @((New-OrcaAgent 'tabD:leaf2' 'working'), (New-OrcaAgent 'tabD:leaf1' 'working')))
    ))
Assert-Equal (@($numbered | ForEach-Object { "$($_.PaneKey)=$($_.Name)" }) -join '|') 'tabB:leaf1=proj-a : main (3)|tabA:leaf2=proj-a : main (2)|tabA:leaf1=proj-a : main (1)|tabC:leaf1=proj-b : main|tabD:leaf2=(2)|tabD:leaf1=(1)' '同じ workspace に 2 つ以上あれば、区画の ID の順に番号を付ける。出さない行は数えない。1 つだけなら付けない（D-152）'
$numberedAgain = ConvertTo-OrcaRemoteSessions -EnvId $envA -Json (ConvertTo-OrcaPsJson @(
        (New-OrcaWorktree 'main' '/home/user/proj-a' @((New-OrcaAgent 'tabA:leaf1' 'done' -Type 'codex'), (New-OrcaAgent 'tabA:leaf2' 'working'), (New-OrcaAgent 'tabB:leaf1' 'done')) -Repo 'proj-a')
    ))
Assert-Equal (@($numberedAgain | ForEach-Object { "$($_.PaneKey)=$($_.Name)" }) -join '|') 'tabA:leaf1=proj-a : main (1)|tabA:leaf2=proj-a : main (2)|tabB:leaf1=proj-a : main (3)' '番号は、行の並びや状態が変わっても、区画ごとに同じ'
Assert-Throws { ConvertTo-OrcaRemoteSessions -Json (ConvertTo-OrcaPsJson @() -Truncated $true) -EnvId $envA } '一覧が切れていれば例外（切れた分を、終わったものとして消さない）'
Assert-Throws { ConvertTo-OrcaRemoteSessions -Json (ConvertTo-OrcaPsJson @() -Ok $false) -EnvId $envA } 'ok でなければ例外'
Assert-Throws { ConvertTo-OrcaRemoteSessions -Json $psJson -EnvId 'bad id' } 'ペアリング先の ID の形が違えば例外'
$noAt = ConvertTo-OrcaRemoteSessions -Json '{"ok":true,"result":{"worktrees":[{"displayName":5,"path":null,"agents":[{"paneKey":"t:l","state":"working","agentType":"claude","stateStartedAt":"abc"},{"paneKey":"t:m","state":5,"agentType":"claude"},null]},null]}}' -EnvId $envB
Assert-Equal (@($noAt | ForEach-Object { Format-OrcaSession $_ }) -join "`n") 'orca:env-b:t:l|busy|False|||claude|0|True|' '名前、パス、時刻が思った型でなくても読む。状態が文字でない行は出さない'

Write-Host '== Orca のリモートのセッションの取り込み（Update-OrcaRemoteState）'
function New-RemoteSession {
    param([string]$Pane, [string]$Status, [long]$At, [switch]$Done, [string]$Agent = 'claude', [string]$Env = $envA)
    return [pscustomobject]@{ Key = "orca:${Env}:$Pane"; Status = $Status; WaitingFor = ''; Done = [bool]$Done; Name = "n-$Pane"; Cwd = "/home/user/$Pane"
        Agent = $Agent; PaneKey = $Pane; At = $At; Active = ($Status -eq 'busy' -or $Status -eq 'waiting') }
}
$script:State = @{}
$null = Update-SessionState -Sessions @((New-Session 1 'busy')) -Now $t0
$null = Update-CodexState -Sessions @((New-CodexSession 'c' 'busy' 1)) -Now $t0
$alert = Update-OrcaRemoteState -Sessions @((New-RemoteSession 'a:1' 'busy' 10), (New-RemoteSession 'a:2' 'idle' 20 -Done), (New-RemoteSession 'a:3' 'blocked' 30)) -EnvId $envA -EnvName 'Work Laptop' -Now $t0
$ka1 = "orca:${envA}:a:1"; $ka2 = "orca:${envA}:a:2"; $ka3 = "orca:${envA}:a:3"
Assert-Equal $alert $false '初めて見た実行中・完了・知らない状態は、知らせない'
$e = $script:State[$ka1]
Assert-Equal "$($e.Kind)|$($e.Sdk)|$($e.Agent)|$($e.Name)|$($e.Cwd)|$($e.Remote.EnvId)|$($e.Remote.EnvName)|$($e.Remote.PaneKey)" "orca|False|claude|n-a:1|/home/user/a:1|$envA|Work Laptop|a:1" 'リモートのセッションの項目'
Assert-Equal "$(Get-StatusLabel $script:State[$ka1])|$(Get-StatusLabel $script:State[$ka2])|$(Get-StatusLabel $script:State[$ka3])|$(Get-Rank $script:State[$ka3])" '実行中|待機|blocked|3' '初めて見た完了は既読（待機）。知らない状態は、そのまま出し、並びは待機と同じ'
Assert-Equal (Get-SessionWindowProcessId $script:State[$ka1]) 0 'リモートのセッションは、この PC のウィンドウを探さない'
Assert-Equal (Find-SessionWindow -Entry $script:State[$ka1] -Processes $sessionProcs -Windows $sessionWins -AppWindows $sessionApps) $null 'リモートのセッションのウィンドウは、見つからない'
Assert-Equal (Get-EntryFolder $script:State[$ka1]) 'Work Laptop: /home/user/a:1' '「フォルダ」には、ペアリング先の名前を前に付ける'
Assert-Equal (Get-EntryFolder $script:State['1']) $script:State['1'].Cwd 'リモートでないセッションの「フォルダ」は、作業フォルダのまま'
Assert-Equal (Test-SessionVisible $script:State[$ka2]) $true 'リモートのセッションは、待機でも一覧に出す'

$t1 = $t0.AddSeconds(10)
$alert = Update-OrcaRemoteState -Sessions @((New-RemoteSession 'a:1' 'idle' 11 -Done), (New-RemoteSession 'a:2' 'idle' 20 -Done), (New-RemoteSession 'a:3' 'blocked' 30)) -EnvId $envA -EnvName 'Work Laptop' -Now $t1
Assert-Equal "$alert|$(Get-StatusLabel $script:State[$ka1])|$($script:State[$ka1].AlertAt -eq $t1)|$(Get-StatusLabel $script:State[$ka2])" 'True|完了|True|待機' '実行中から完了になったら知らせる。変わっていない完了は、知らせない'
$notice = Get-AlertNotice -Entries @($script:State.Values) -Now $t1
Assert-Equal "$($notice.Title)|$($notice.Text -like 'Claude Code · *')|$($notice.Key)" "完了 · n-a:1|True|$ka1" 'リモートのセッションの完了の通知'
$script:State[$ka1].Unread = $false
$t2 = $t0.AddSeconds(70)
$alert = Update-OrcaRemoteState -Sessions @((New-RemoteSession 'a:1' 'idle' 11 -Done), (New-RemoteSession 'a:2' 'idle' 25 -Done -Agent 'codex')) -EnvId $envA -EnvName 'Work Laptop' -Now $t2
Assert-Equal "$alert|$(Get-StatusLabel $script:State[$ka1])|$(Get-StatusLabel $script:State[$ka2])|$($script:State.ContainsKey($ka3))" 'True|待機|完了|False' '実行中を見ないまま次の完了になったら（時刻が変わった）、知らせる。既読にした完了は、変わらなければ既読のまま。一覧にないものは消す'
$notice = Get-AlertNotice -Entries @($script:State.Values) -Now $t2
Assert-Equal "$($notice.Title)|$($notice.Text -like 'Codex · *')" '完了 · n-a:2|True' 'リモートの Codex の通知'
Assert-Equal "$(Get-SessionAgent $script:State[$ka2])|$(Get-SessionAgent $script:State[$ka1])" 'codex|claude' 'リモートのセッションのエージェントの種類'
Assert-Equal "$(Get-AgentLabel $script:State[$ka2])|$(Get-AgentLabel $script:State[$ka1])" 'Codex|Claude' 'リモートのセッションの印は、Orca が返すエージェントの種類（agentType）で決める'
$t3 = $t0.AddSeconds(80)
$alert = Update-OrcaRemoteState -Sessions @((New-RemoteSession 'a:1' 'busy' 40), (New-RemoteSession 'a:2' 'idle' 26)) -EnvId $envA -EnvName 'Work Laptop' -Now $t3
Assert-Equal "$alert|$(Get-StatusLabel $script:State[$ka1])|$(Get-StatusLabel $script:State[$ka2])" 'False|実行中|完了' '完了でない待機（中断など）に時刻だけ変わっても、知らせず、未確認の完了はそのまま'
$alert = Update-OrcaRemoteState -Sessions @((New-RemoteSession 'a:1' 'idle' 41)) -EnvId $envA -EnvName 'Work Laptop' -Now $t3.AddSeconds(10)
Assert-Equal "$alert|$(Get-StatusLabel $script:State[$ka1])" 'False|待機' '実行中から、完了でない待機（中断）になっても、知らせない'
$alert = Update-OrcaRemoteState -Sessions @((New-RemoteSession 'b:1' 'waiting' 1 -Env $envB), (New-RemoteSession 'x:1' 'busy' 1 -Env 'other')) -EnvId $envB -EnvName 'B' -Now $t3
Assert-Equal "$alert|$($script:State.ContainsKey("orca:env-b:b:1"))|$($script:State.ContainsKey('orca:other:x:1'))|$($script:State.ContainsKey($ka1))" 'True|True|False|True' '初めて見た待ちは知らせる。ほかのペアリング先のキーは取り込まず、ほかのペアリング先のセッションは消さない'
$null = Update-SessionState -Sessions @((New-Session 2 'idle')) -Now $t3
$null = Update-CodexState -Sessions @() -Now $t3
Assert-Equal "$($script:State.ContainsKey($ka1))|$($script:State.ContainsKey('1'))|$($script:State.ContainsKey('codex:c'))" 'True|False|False' 'Claude と Codex の一覧は、リモートのセッションを消さない'
$null = Update-OrcaRemoteState -Sessions @() -EnvId $envA -EnvName 'Work Laptop' -Now $t3
Assert-Equal "$($script:State.ContainsKey($ka1))|$($script:State.ContainsKey('2'))|$($script:State.ContainsKey('orca:env-b:b:1'))" 'False|True|True' 'リモートの一覧は、そのペアリング先のセッションだけを消す'
$null = Update-OrcaRemoteState -Sessions @((New-RemoteSession 'a:1' 'busy' 1)) -EnvId $envA -EnvName 'Work Laptop' -Now $t3
Assert-Equal "$(Clear-OrcaRemoteState -EnvId $envB)|$($script:State.ContainsKey('orca:env-b:b:1'))|$($script:State.ContainsKey($ka1))" 'True|False|True' 'ペアリング先を指定して消す'
Assert-Equal "$(Clear-OrcaRemoteState)|$($script:State.ContainsKey($ka1))|$($script:State.ContainsKey('2'))|$(Clear-OrcaRemoteState)" 'True|False|True|False' 'リモートのセッションを全部消す。ほかは消さない'

Write-Host '== Orca のリモートのセッションの通知と、取りに行く間隔'
$script:State = @{}
$null = Update-SessionState -Sessions @((New-Session 1 'waiting')) -Now $t0
$null = Update-OrcaRemoteState -Sessions @((New-RemoteSession 'a:1' 'waiting' 1)) -EnvId $envA -EnvName 'Work Laptop' -Now $t0
$quiet = Get-QuietKeys -Entries @($script:State.Values) -LocalMode 2 -OrcaMode 1
Assert-Equal (@($quiet.Keys) -join ',') $ka1 'リモートのセッションは、見分ける前でも Orca のセッション（「表示するだけ」で、通知から外す）'
Assert-Equal (Get-AlertNotice -Entries @($script:State.Values) -Now $t0 -Quiet $quiet).Title '待ち · s1' 'Orca を「表示するだけ」にしていれば、リモートのセッションを通知に載せない'
Assert-Equal (Update-SessionGroups -State $script:State -Processes @()) $true 'リモートのセッションのグループも、一覧を作るときに覚える'
Assert-Equal "$($script:State[$ka1].Group)|$($script:State['1'].Group)" 'orca|unknown' 'リモートは orca。プロセスが一覧にないセッションは unknown'
$script:State = @{}

Assert-Equal "$(Get-OrcaRemoteInterval -Sessions @((New-RemoteSession 'a:1' 'idle' 1 -Done), (New-RemoteSession 'a:2' 'busy' 1)))|$(Get-OrcaRemoteInterval -Sessions @((New-RemoteSession 'a:1' 'waiting' 1)))" '10|10' '実行中か待ちのセッションがあれば、10 秒ごと'
Assert-Equal "$(Get-OrcaRemoteInterval -Sessions @((New-RemoteSession 'a:1' 'idle' 1 -Done), (New-RemoteSession 'a:3' 'blocked' 1)))|$(Get-OrcaRemoteInterval -Sessions @())|$(Get-OrcaRemoteInterval -Sessions $null)" '60|60|60' '完了や待機だけ、または 1 つもなければ、60 秒ごと'
Assert-Equal (Get-OrcaRemoteInterval -Sessions @((New-RemoteSession 'a:2' 'busy' 1)) -Failed) 60 '読めなかったあとは、60 秒あける'

function Get-TestStep { param([int]$Selected = 1, [bool]$OrcaRunning = $true, [bool]$Running = $false, [bool]$Completed = $false, $Started = $null, $Next = $null) return Get-OrcaRemoteStep -Now $t0 -Selected $Selected -OrcaRunning $OrcaRunning -Running $Running -Completed $Completed -Started $Started -Next $Next }
Assert-Equal "$(Get-TestStep -Selected 0)|$(Get-TestStep -Selected 0 -Running $true -Completed $true)" 'clear|clear' 'ペアリング先を選んでいなければ、読まない'
Assert-Equal "$(Get-TestStep -OrcaRunning $false)|$(Get-TestStep -OrcaRunning $false -Running $true)" 'clear|clear' 'Orca が動いていなければ、読まない（動かしている CLI も止める）'
Assert-Equal "$(Get-TestStep)|$(Get-TestStep -Next $t0)|$(Get-TestStep -Next $t0.AddSeconds(-1))" 'start|start|start' '次に読む時刻になったら（決まっていなければすぐ）、CLI を起動する'
Assert-Equal (Get-TestStep -Next $t0.AddSeconds(1)) 'none' '次に読む時刻の前は、何もしない'
Assert-Equal "$(Get-TestStep -Running $true -Started $t0.AddSeconds(-5))|$(Get-TestStep -Running $true -Started $t0.AddSeconds(-15))" 'wait|wait' 'CLI が返るまで待つ（15 秒まで）'
Assert-Equal (Get-TestStep -Running $true -Started $t0.AddSeconds(-16)) 'timeout' '15 秒を過ぎても返らなければ、止める'
Assert-Equal "$(Get-TestStep -Running $true -Completed $true -Started $t0.AddSeconds(-1))|$(Get-TestStep -Running $true -Completed $true -Started $t0.AddSeconds(-60))" 'collect|collect' 'CLI が返ったら、取り込む'

$paneTerms = @(
    [pscustomobject]@{ handle = 'term_1'; tabId = 'tab1'; leafId = 'leaf1' }
    [pscustomobject]@{ handle = 'term_2'; tabId = 'tab1'; leafId = 'leaf2' }
    [pscustomobject]@{ handle = 'term_3'; tabId = 'dup'; leafId = 'x' }
    [pscustomobject]@{ handle = 'term_4'; tabId = 'dup'; leafId = 'x' }
    [pscustomobject]@{ handle = 'bad handle'; tabId = 'tab9'; leafId = 'leaf9' }
    [pscustomobject]@{ handle = 'term_5'; tabId = $null; leafId = 'leaf1' }
    $null
)
Assert-Equal "$(Select-OrcaTerminalByPane -Terminals $paneTerms -PaneKey 'tab1:leaf2')|$(Select-OrcaTerminalByPane -Terminals $paneTerms -PaneKey 'tab1:leaf1')" 'term_2|term_1' '区画（tabId:leafId）が同じターミナルの handle を選ぶ'
Assert-Equal "$($null -eq (Select-OrcaTerminalByPane -Terminals $paneTerms -PaneKey 'dup:x'))|$($null -eq (Select-OrcaTerminalByPane -Terminals $paneTerms -PaneKey 'tab9:leaf9'))|$($null -eq (Select-OrcaTerminalByPane -Terminals $paneTerms -PaneKey 'none:none'))|$($null -eq (Select-OrcaTerminalByPane -Terminals $paneTerms -PaneKey ''))|$($null -eq (Select-OrcaTerminalByPane -Terminals $paneTerms -PaneKey 'TAB1:leaf1'))" 'True|True|True|True|True' '2 つ以上ある、handle の形が違う、ない、区画が空、大文字・小文字が違うときは、選ばない'

Assert-Equal ((ConvertFrom-OrcaRemoteSetting "$envA; env-b ;bad id;;$envA") -join ',') "$envA,env-b" '覚えたペアリング先の ID は、形の合うものだけ。重なりは除く'
Assert-Equal "$((ConvertFrom-OrcaRemoteSetting $null).Count)|$((ConvertFrom-OrcaRemoteSetting 5).Count)|$((ConvertFrom-OrcaRemoteSetting '').Count)|$((ConvertFrom-OrcaRemoteSetting ((1..20 | ForEach-Object { "e$_" }) -join ';')).Count)" '0|0|0|16' '文字でない、空なら 0 個。16 個まで'

# ---------------------------------------------------------------------------
# The tests of external devices (devices/ and andon-device-bridge.ps1). They run in another process, so that names do not collide.
# Child processes have a time limit, and after that they are stopped with their descendants. The tests never start themselves again
# (a child with the environment variable ANDON_TEST_CHILD does not start children)
function Invoke-TestChild {
    <# Runs a child process and returns @{ Exit; Output }. After TimeoutSec, stops it with its descendants, and Exit is -1 #>
    param([string]$FilePath, [string[]]$ArgumentList, [int]$TimeoutSec = 300)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = ($ArgumentList | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' '
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['ANDON_TEST_CHILD'] = '1'
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEndAsync()
    $err = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($TimeoutSec * 1000)) {
        try { Stop-ProcessTree -Id $p.Id -StartTime $p.StartTime } catch { }
        try { $p.Kill() } catch { }
        return @{ Exit = -1; Output = "（$TimeoutSec 秒で終わらなかったので止めた）" }
    }
    $p.WaitForExit()
    return @{ Exit = $p.ExitCode; Output = ($out.Result + $err.Result) }
}

Write-Host '== デバイス表示: ブリッジ（tests/Test-DeviceBridge.ps1）'
$savedPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
if ($env:ANDON_TEST_CHILD) {
    Assert-True $false 'テストの子のプロセスの中で、さらにテストを起動しようとした（起動しない）'
}
else {
$shellExe = (Get-Process -Id $PID).Path
$bridge = Invoke-TestChild $shellExe @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'Test-DeviceBridge.ps1')) 120
if ($bridge.Exit -ne 0) { $bridge.Output -split "`r?`n" | ForEach-Object { Write-Host "       $_" } }
Assert-Equal $bridge.Exit 0 'ブリッジのテストが通る'

Write-Host '== デバイス表示: 端末のプログラム（devices/tests/test_model.py）'
# Skipped if there is no Python on this PC. In CI (GITHUB_ACTIONS), it is a failure (it is not skipped silently).
# python.exe in Windows can be a link that opens the Microsoft Store when Python is not installed, so run it and check the version
$python = $null
foreach ($name in 'python', 'py') {
    $cmd = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) { continue }
    $probe = Invoke-TestChild $cmd.Source @('-c', 'import sys; print(sys.version_info[0])') 30
    if ($probe.Exit -eq 0 -and "$($probe.Output)".Trim() -eq '3') { $python = $cmd.Source; break }
}
if ($python) {
    $py = Invoke-TestChild $python @('-I', (Join-Path $root 'devices\tests\test_model.py')) 300
    if ($py.Exit -ne 0) { $py.Output -split "`r?`n" | ForEach-Object { Write-Host "       $_" } }
    Assert-Equal $py.Exit 0 '端末のプログラムのテストが通る'
}
elseif ($env:GITHUB_ACTIONS -eq 'true') {
    Assert-True $false '端末のプログラムのテスト: CI に Python 3 が無い'
}
else {
    Write-Host '[SKIP] Python 3 が無いので、端末のプログラムのテストを飛ばす' -ForegroundColor Yellow
}
}
$ErrorActionPreference = $savedPreference

# ---------------------------------------------------------------------------
Write-Host '== Claude Code の hook（andon-claude-hook.ps1）: settings.json を、文字のまま書き換える'
. (Join-Path $root 'andon-claude-hook.ps1')
$chScript = 'C:\Users\placeholder\日本語\andon\andon-claude-hook.ps1'
$chPs = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
# Settings with hooks of other apps, empty arrays and objects, an array with one element, Japanese, text in the form of a date, and text with quotes and brackets
$chUser = @'
{
  "model": "x",
  "note": "日本語 <a> & 'b' 2026-01-02T03:04:05Z",
  "tricky": "a\\\"}]{[ ,: andon",
  "empty": [],
  "none": {},
  "one": [1],
  "hooks": {
    "PostCompact": [
      {
        "hooks": [
          { "type": "command", "command": "other-app post" }
        ]
      }
    ],
    "Stop": [
      { "matcher": "", "hooks": [ { "type": "command", "command": "other-app stop", "timeout": 5 } ] }
    ]
  },
  "last": 1.50
}
'@ -replace "`r`n", "`n"
$chAdded = Add-AndonClaudeHooks -Json $chUser -ScriptPath $chScript -PowerShellPath $chPs
Assert-True ((Remove-AndonClaudeHooks $chAdded) -ceq $chUser) '足して外すと、settings.json は 1 文字も変わらない'
Assert-True ($chAdded -cne $chUser -and -not $chAdded.Contains("`r")) '足すと変わる。改行は、元の LF に合わせる'
$chJson = ConvertFrom-Json $chAdded
$chPre = @($chJson.hooks.PreCompact)
$chPost = @($chJson.hooks.PostCompact)
Assert-Equal "$($chPre.Count)|$($chPost.Count)|$(@($chPost[0].hooks)[0].command)" '1|2|other-app post' 'PreCompact は作り、PostCompact は、ほかの hook の後ろに組を足す'
foreach ($h in @(@($chPre[0].hooks)[0], @($chPost[1].hooks)[0])) {
    Assert-Equal "$($h.type)|$($h.command)|$($h.args -join ' ')|$($h.timeout)" "command|$chPs|-NoProfile -NonInteractive -ExecutionPolicy Bypass -File $chScript|10" 'hook は、Windows PowerShell をシェルを挟まずに動かす（command と args）'
}
Assert-Equal "$(@($chJson.hooks.Stop)[0].hooks[0].command)|$(@($chJson.one).Count)|$($chJson.model)" 'other-app stop|1|x' 'ほかの設定は、足したあとも読める'
Assert-True ((Add-AndonClaudeHooks -Json $chAdded -ScriptPath $chScript -PowerShellPath $chPs) -ceq $chAdded) '足してあるものに足しても、変わらない'
Assert-Equal "$(Test-AndonClaudeHooks $chAdded)|$(Test-AndonClaudeHooks $chAdded -ScriptPath $chScript)|$(Test-AndonClaudeHooks $chAdded -ScriptPath 'C:\other\andon-claude-hook.ps1')|$(Test-AndonClaudeHooks $chUser)|$(Test-AndonClaudeHooksAny $chUser)" 'True|True|False|False|False' 'andon の hook があるかを、パスも含めて見分ける（文字列の中の andon という文字は数えない）'
$chMoved = Add-AndonClaudeHooks -Json $chAdded -ScriptPath 'C:\other\andon-claude-hook.ps1' -PowerShellPath $chPs
Assert-Equal "$(@(Find-AndonClaudeHandlers $chMoved).Count)|$(Test-AndonClaudeHooks $chMoved -ScriptPath $chScript)|$(Test-AndonClaudeHooks $chMoved -ScriptPath 'C:\other\andon-claude-hook.ps1')" '2|False|True' 'パスが変わったら、前の hook を外して足し直す（2 つずつにならない）'
Assert-True ((Remove-AndonClaudeHooks $chMoved) -ceq $chUser) '足し直したあとに外しても、元のとおりに戻る'
$chCrlf = $chUser.Replace("`n", "`r`n")
$chAddedCrlf = Add-AndonClaudeHooks -Json $chCrlf -ScriptPath $chScript -PowerShellPath $chPs
Assert-True (-not [regex]::IsMatch($chAddedCrlf, "(?<!`r)`n") -and (Remove-AndonClaudeHooks $chAddedCrlf) -ceq $chCrlf) '改行が CRLF の設定でも、CRLF で足し、外すと元のとおりに戻る'
$chEmpty = Add-AndonClaudeHooks -Json '' -ScriptPath $chScript -PowerShellPath $chPs
Assert-Equal "$(Test-AndonClaudeHooks $chEmpty -ScriptPath $chScript)|$(@((ConvertFrom-Json $chEmpty).hooks.PreCompact).Count)" 'True|1' '空の設定には、hooks だけの設定を作る'
$chLine = Add-AndonClaudeHooks -Json '{"a":1}' -ScriptPath $chScript -PowerShellPath $chPs
Assert-Equal "$((ConvertFrom-Json $chLine).a)|$(Test-AndonClaudeHooks $chLine)" '1|True' 'hooks のない 1 行の設定にも足せる'
Assert-Equal (Remove-AndonClaudeHooks $chLine) "{`"a`":1,`n  `"hooks`": {}}" 'hooks のなかった設定から外すと、andon が作った空の hooks だけが残る（ほかの文字は変わらない）'
# When andon's hook is in the same group as another hook, and when it is at the start of a group
$chShared = '{"hooks":{"PreCompact":[{"hooks":[{"command":"a"},{"command":"x andon-claude-hook.ps1"},{"command":"b"}]}]}}'
Assert-Equal (Remove-AndonClaudeHooks $chShared) '{"hooks":{"PreCompact":[{"hooks":[{"command":"a"},{"command":"b"}]}]}}' '同じ組にほかの hook があれば、andon の hook だけを外す'
$chFirst = '{"hooks":{"PreCompact":[{"hooks":[{"args":["andon-claude-hook.ps1"]}]}, {"hooks":[{"command":"b"}]}],"Stop":[]}}'
Assert-Equal (Remove-AndonClaudeHooks $chFirst) '{"hooks":{"PreCompact":[{"hooks":[{"command":"b"}]}],"Stop":[]}}' '組の先頭にあれば、その組だけを外す'
$chOnly = '{"hooks":{"PreCompact":[{"hooks":[{"args":["ANDON-CLAUDE-HOOK.PS1"]}]}],"Stop":[]},"z":1}'
Assert-Equal "$(Remove-AndonClaudeHooks $chOnly)|$(Test-AndonClaudeHooks $chOnly)|$(Test-AndonClaudeHooksAny $chOnly)" '{"hooks":{"Stop":[]},"z":1}|False|True' 'andon の hook だけのイベントは、イベントごと外す。片方のイベントにしかなければ、足してあるとはみなさない'
foreach ($bad in '{ broken', '[1]', '{"a":1} x', '{"hooks":[]}', '{"hooks":{"PreCompact":{}}}', '{"a":01x}', '{"a":"b}', '{"a":[1,]}', '{"a":1,}', '{"a" 1}', '{"a":1]', '{"a":[1}}', '{"a":1}}', '{,"a":1}', '{"a"::1}') {
    Assert-Throws { Add-AndonClaudeHooks -Json $bad -ScriptPath $chScript -PowerShellPath $chPs } "読めない設定や、形の違う設定には足さない: $bad"
}
Assert-Throws { Remove-AndonClaudeHooks '{ broken' } '読めない設定からは外さない（例外）'
Assert-Equal (ConvertTo-AndonJsonString "a`"b\c`n日本語") '"a\"b\\c\u000a日本語"' 'JSON の文字列にするとき、引用符と \ と制御文字だけを書き換える'

$chTmp = Join-Path ([IO.Path]::GetTempPath()) ('andon-claude-settings-' + [guid]::NewGuid().ToString('N'))
try {
    $chPath = Join-Path $chTmp 'claude\settings.json'
    New-Item -ItemType Directory -Path (Split-Path -Parent $chPath) -Force | Out-Null
    $chUtf8 = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllText($chPath, $chUser, $chUtf8)
    Set-AndonClaudeHooks -Enabled $true -Path $chPath -ScriptPath $chScript -PowerShellPath $chPs
    $chBytes = [IO.File]::ReadAllBytes($chPath)
    Assert-Equal "$([IO.File]::ReadAllText($chPath) -ceq $chAdded)|$([IO.File]::ReadAllText("$chPath.andon-backup") -ceq $chUser)|$($chBytes[0])" 'True|True|123' 'settings.json に足し、前の中身を写しに残す。BOM は付けない'
    Assert-Equal @(Get-ChildItem -LiteralPath (Split-Path -Parent $chPath) -Filter '*.andon-tmp').Count 0 '一時ファイルを残さない'
    [IO.File]::WriteAllText("$chPath.andon-backup", 'keep')
    Set-AndonClaudeHooks -Enabled $true -Path $chPath -ScriptPath $chScript -PowerShellPath $chPs
    Assert-Equal ([IO.File]::ReadAllText("$chPath.andon-backup")) 'keep' '足してあれば、書かない（写しも作り直さない）'
    Set-AndonClaudeHooks -Enabled $false -Path $chPath
    Assert-True ([IO.File]::ReadAllText($chPath) -ceq $chUser) '外すと、settings.json は元のとおりに戻る'
    Set-AndonClaudeHooks -Enabled $false -Path $chPath
    Assert-True ([IO.File]::ReadAllText($chPath) -ceq $chUser) '足していなければ、外しても変わらない'
    [IO.File]::WriteAllText($chPath, '{ broken andon-claude-hook.ps1')
    Assert-Throws { Set-AndonClaudeHooks -Enabled $true -Path $chPath -ScriptPath $chScript -PowerShellPath $chPs } '読めない settings.json には足さない（例外）'
    Assert-Equal ([IO.File]::ReadAllText($chPath)) '{ broken andon-claude-hook.ps1' '読めない settings.json は書き換えない'
    $chLines = Remove-AndonClaudeData -HookScript (Join-Path $root 'andon-claude-hook.ps1') -SettingsPath $chPath
    Assert-True (@($chLines).Count -eq 1 -and @($chLines)[0].StartsWith('注意:') -and [IO.File]::ReadAllText($chPath) -ceq '{ broken andon-claude-hook.ps1') 'アンインストールで、読めない settings.json は書き換えず、手で消すよう知らせる'
    $chNew = Join-Path $chTmp 'new\settings.json'
    Set-AndonClaudeHooks -Enabled $true -Path $chNew -ScriptPath $chScript -PowerShellPath $chPs
    Assert-Equal "$(Test-AndonClaudeHooks ([IO.File]::ReadAllText($chNew)) -ScriptPath $chScript)|$(Test-Path -LiteralPath "$chNew.andon-backup")" 'True|False' 'settings.json がなければ作る（写しは作らない）'
    Set-AndonClaudeHooks -Enabled $false -Path (Join-Path $chTmp 'none\settings.json')
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $chTmp 'none'))) 'settings.json がなければ、外すときは何も作らない'

    Assert-True ((Get-AndonPayload) -contains 'andon-claude-hook.ps1') '配るファイルに、Claude Code の hook のスクリプトを入れる'
    [IO.File]::WriteAllText($chPath, $chAdded, $chUtf8)
    $chLines = Remove-AndonClaudeData -HookScript (Join-Path $root 'andon-claude-hook.ps1') -SettingsPath $chPath
    Assert-Equal "$(@($chLines).Count)|$([IO.File]::ReadAllText($chPath) -ceq $chUser)" '1|True' 'アンインストールで andon の hook だけを外し、消したことを知らせる'
    $chLines = Remove-AndonClaudeData -HookScript (Join-Path $root 'andon-claude-hook.ps1') -SettingsPath $chPath
    Assert-Equal @($chLines).Count 0 '外すものがなければ、何も知らせない'
    [IO.File]::WriteAllText($chPath, '{ broken')
    $chLines = Remove-AndonClaudeData -HookScript (Join-Path $root 'andon-claude-hook.ps1') -SettingsPath $chPath
    Assert-Equal "$(@($chLines).Count)|$([IO.File]::ReadAllText($chPath))" '0|{ broken' 'andon の hook の名前がなければ、読めない settings.json でも何も知らせない'
    $chLines = Remove-AndonClaudeData -HookScript (Join-Path $chTmp 'missing.ps1') -SettingsPath $chPath
    Assert-Equal @($chLines).Count 0 'hook のスクリプトがなければ、settings.json に触れない'

    # -----------------------------------------------------------------------
    Write-Host '== Claude Code の hook（andon-claude-hook.ps1）: 記録を書く'
    $chState = Join-Path $chTmp 'state'
    Assert-True ($null -eq (ConvertFrom-AndonClaudeHookEvent ([pscustomobject]@{ session_id = '..\x'; hook_event_name = 'PreCompact' }))) 'ファイル名に使えないセッションの ID は当てない'
    Assert-True ($null -eq (ConvertFrom-AndonClaudeHookEvent ([pscustomobject]@{ session_id = 's1'; hook_event_name = 'Stop' }))) '使わないイベントは当てない'
    Assert-Equal (ConvertFrom-AndonClaudeHookEvent ([pscustomobject]@{ session_id = 's1'; hook_event_name = 'PreCompact'; trigger = 'weird text' })).Trigger '' 'きっかけは、manual と auto だけを書く'
    $chPayload = [pscustomobject]@{ session_id = 's1'; hook_event_name = 'PreCompact'; trigger = 'auto'; transcript_path = 'C:\secret\t.jsonl'; cwd = 'C:\secret'; custom_instructions = 'secret' }
    Invoke-AndonClaudeHook -Payload $chPayload -StateDir $chState -At 100
    Assert-Equal ([IO.File]::ReadAllText((Join-Path $chState 's1.json'))) '{"SessionId":"s1","Pre":100,"Post":0,"Trigger":"auto"}' '圧縮の前の時刻を書く。会話の記録の場所、作業フォルダ、指示は書かない'
    $chPayload.hook_event_name = 'PostCompact'
    Invoke-AndonClaudeHook -Payload $chPayload -StateDir $chState -At 200
    Assert-Equal ([IO.File]::ReadAllText((Join-Path $chState 's1.json'))) '{"SessionId":"s1","Pre":100,"Post":200,"Trigger":"auto"}' '圧縮の後の時刻を、同じ記録に足す'
    $chPayload.hook_event_name = 'Stop'
    Invoke-AndonClaudeHook -Payload $chPayload -StateDir $chState -At 300
    Assert-Equal (Read-AndonClaudeCompaction -Path (Join-Path $chState 's1.json')).Post ([long]200) '使わないイベントでは書かない'
    [IO.File]::WriteAllText((Join-Path $chState 'broken.json'), '{ broken')
    [IO.File]::WriteAllText((Join-Path $chState 'old.json'), '{"SessionId":"old","Pre":1,"Post":2}')
    $chNow = [datetime]::Now
    [IO.File]::SetLastWriteTimeUtc((Join-Path $chState 'old.json'), $chNow.ToUniversalTime().AddHours(-25))
    $chTable = Read-AndonClaudeCompactions -Dir $chState -Now $chNow
    Assert-Equal "$(($chTable.Keys | Sort-Object) -join ',')|$($chTable['s1'].Pre)|$($chTable['s1'].Post)|$(Test-Path -LiteralPath (Join-Path $chState 'old.json'))" 's1|100|200|False' '記録を読む。読めない記録は飛ばし、24 時間より前の記録は消す'
    Assert-Equal (Read-AndonClaudeCompactions -Dir (Join-Path $chTmp 'nothing') -Now $chNow).Count 0 '記録のフォルダがなければ、空の表'
    Assert-Equal @(Get-ChildItem -LiteralPath $chState -Filter '*.tmp').Count 0 '一時ファイルを残さない'

    # Runs it as a real child process (with JSON on standard input, as Claude Code does). It prints nothing, exits with 0, and writes the record
    $savedLocal = $env:LOCALAPPDATA
    $savedEncoding = $OutputEncoding
    try {
        $env:LOCALAPPDATA = $chTmp
        $OutputEncoding = New-Object System.Text.UTF8Encoding($false)
        $payloadJson = '{"session_id":"child-1","hook_event_name":"PreCompact","trigger":"manual","cwd":"C:\\work\\日本語","transcript_path":"C:\\secret","custom_instructions":"secret"}'
        $hookOut = $payloadJson | & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $root 'andon-claude-hook.ps1')
        $hookExit = $LASTEXITCODE
        $brokenOut = '{ broken' | & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $root 'andon-claude-hook.ps1')
        $brokenExit = $LASTEXITCODE
    }
    finally { $env:LOCALAPPDATA = $savedLocal; $OutputEncoding = $savedEncoding }
    $chRaw = [IO.File]::ReadAllText((Join-Path $chTmp 'andon\claude\child-1.json'))
    Assert-Equal "$hookExit|$(($hookOut -join '').Length)" '0|0' 'hook として動かすと、何も出力せず、終了コード 0（圧縮を止めない）'
    Assert-True ($chRaw -match '^\{"SessionId":"child-1","Pre":[0-9]{18},"Post":0,"Trigger":"manual"\}\z') 'hook として動かすと、圧縮の前の時刻だけを書く'
    Assert-Equal "$brokenExit|$(($brokenOut -join '').Length)" '0|0' '読めない入力でも、何も出力せず、終了コード 0'
}
finally { Remove-Item -LiteralPath $chTmp -Recurse -Force -ErrorAction SilentlyContinue }

# ---------------------------------------------------------------------------
Write-Host '== Update-SessionState: 会話の圧縮だけの実行中は、完了にしない（D-258）'
$c0 = Get-Date '2026-05-01T10:00:00'
function Step-Compact {
    <# Takes in session 1 (with the ID sid-1) as $Status at $At seconds. $Pre and $Post are the times of the record of a compaction (in seconds. No record without them).
       Returns "whether to announce something new|state|unread|start of the elapsed time (seconds)" #>
    param([double]$At, [string]$Status, $Pre = $null, $Post = $null, [string]$RecordId = 'sid-1')
    $table = @{}
    if ($null -ne $Pre) {
        $postTicks = [long]0
        if ($null -ne $Post) { $postTicks = Get-TestTicks $c0.AddSeconds($Post) }
        $table[$RecordId] = [pscustomobject]@{ SessionId = $RecordId; Pre = (Get-TestTicks $c0.AddSeconds($Pre)); Post = $postTicks }
    }
    $s = New-Session 1 $Status
    $s | Add-Member -NotePropertyName sessionId -NotePropertyValue 'sid-1'
    $alert = Update-SessionState -Sessions @($s) -Now $c0.AddSeconds($At) -Compactions $table
    $e = $script:State['1']
    $since = 'null'
    if ($null -ne $e.Since) { $since = [int]($e.Since - $c0).TotalSeconds }
    return "$alert|$($e.Status)|$($e.Unread)|$since"
}
$script:State = @{}
[void](Step-Compact 0 'idle')
Assert-Equal (Step-Compact 10 'busy' -Pre 9) 'False|idle|False|null' '待機のセッションが圧縮で実行中になっても、待機のまま見せる'
Assert-Equal (Step-Compact 40 'busy' -Pre 9) 'False|idle|False|null' '圧縮のあいだは、待機のまま'
Assert-Equal (Step-Compact 42 'idle' -Pre 9 -Post 41) 'False|idle|False|null' '圧縮が終わって待機に戻っても、完了として知らせない'
Assert-Equal (Step-Compact 100 'busy' -Pre 9 -Post 41) 'False|busy|False|100' '前の圧縮の記録が残っていても、次の実行中は実行中として出す'
Assert-Equal (Step-Compact 120 'idle' -Pre 9 -Post 41) 'True|idle|True|120' '前の圧縮の記録が残っていても、次の完了は知らせる'
Assert-Equal (Step-Compact 200 'busy' -Pre 199) 'False|idle|True|120' '未読の完了が圧縮されても、完了のまま見せる（経過も前から数える）'
Assert-Equal (Step-Compact 232 'idle' -Pre 199 -Post 231) 'False|idle|True|120' '未読の完了は、圧縮のあとも未読のまま。もう一度は知らせない'

$script:State = @{}
[void](Step-Compact 0 'idle')
Assert-Equal (Step-Compact 10 'busy') 'False|busy|False|10' '記録がまだなければ、実行中として出す'
Assert-Equal (Step-Compact 12 'busy' -Pre 9) 'False|idle|False|null' '記録があとから届いたら、前の状態に戻す'
Assert-Equal (Step-Compact 42 'idle' -Pre 9 -Post 41) 'False|idle|False|null' 'あとから届いた記録でも、完了にしない'
$script:State = @{}
[void](Step-Compact 0 'idle')
[void](Step-Compact 10 'busy')
Assert-Equal (Step-Compact 42 'idle' -Pre 9 -Post 41) 'False|idle|False|null' '記録が、待機に戻ったときに初めて読めても、完了にしない'

$script:State = @{}
[void](Step-Compact 0 'idle')
[void](Step-Compact 10 'busy')
[void](Step-Compact 20 'idle')
Assert-Equal (Step-Compact 30 'busy') 'False|busy|False|30' '未読の完了のセッションが実行中になる（記録はまだない）'
Assert-Equal (Step-Compact 32 'busy' -Pre 29) 'False|idle|True|20' '記録があとから届いたら、未読の完了に戻す（経過も前から数える）'
Assert-Equal (Step-Compact 62 'idle' -Pre 29 -Post 61) 'False|idle|True|20' '未読の完了に戻したあと、圧縮が終わっても、もう一度は知らせない'
$script:State = @{}
[void](Step-Compact 0 'idle')
[void](Step-Compact 50 'idle' -Pre 9)
Assert-Equal (Step-Compact 60 'busy' -Pre 9) 'False|busy|False|60' '最後に待機と分かった時より 5 秒より前の圧縮の記録は、後の記録がなくても当てない'
$script:State = @{}
[void](Step-Compact 0 'idle')
[void](Step-Compact 10 'busy')
[void](Step-Compact 20 'idle')
[void](Step-Compact 30 'busy' -Pre 29)
Set-EntrySeen -Entry $script:State['1']
Assert-Equal (Step-Compact 40 'busy' -Pre 29) 'False|idle|False|20' '圧縮のあいだに既読にした完了を、次の取り直しで未読に戻さない'
Assert-Equal (Step-Compact 62 'idle' -Pre 29 -Post 61) 'False|idle|False|20' '圧縮のあいだに既読にした完了は、圧縮が終わっても既読のまま'

# When in doubt, announce it
$script:State = @{}
[void](Step-Compact 0 'idle')
Assert-Equal (Step-Compact 10 'busy' -Pre 10) 'False|idle|False|null' 'プロンプトを送ってすぐ圧縮が始まったターンも、圧縮のあいだは待機のまま見える'
Assert-Equal (Step-Compact 30 'busy' -Pre 10 -Post 20) 'False|busy|False|30' '圧縮の終わりから 5 秒より後も実行中なら、利用者のターンとして実行中にする'
Assert-Equal (Step-Compact 60 'idle' -Pre 10 -Post 20) 'True|idle|True|60' 'そのターンの完了は知らせる'
$script:State = @{}
[void](Step-Compact 0 'idle')
[void](Step-Compact 10 'busy' -Pre 10)
Assert-Equal (Step-Compact 60 'idle' -Pre 10 -Post 20) 'True|idle|True|60' '圧縮の終わりから 5 秒より後に待機に戻ったら、あいだを見ていなくても、完了として知らせる'
$script:State = @{}
[void](Step-Compact 0 'idle')
[void](Step-Compact 10 'busy' -Pre 9)
Assert-Equal (Step-Compact 25 'idle' -Pre 9 -Post 20) 'False|idle|False|null' '圧縮の終わりからちょうど 5 秒までは、完了にしない'
$script:State = @{}
[void](Step-Compact 0 'idle')
[void](Step-Compact 10 'busy' -Pre 9)
Assert-Equal (Step-Compact 42 'idle' -Pre 9) 'True|idle|True|42' '圧縮の後の記録がなければ、完了として知らせる'
$script:State = @{}
[void](Step-Compact 0 'idle')
[void](Step-Compact 10 'busy' -Pre 9 -Post 5)
Assert-Equal (Step-Compact 42 'idle' -Pre 9 -Post 5) 'True|idle|True|42' '圧縮の後の記録が、前の圧縮のものなら、完了として知らせる'
$script:State = @{}
[void](Step-Compact 0 'idle')
[void](Step-Compact 22 'busy' -Pre 21 -Post 20)
Assert-Equal (Step-Compact 24 'idle' -Pre 21 -Post 20) 'True|idle|True|24' '前の圧縮の終わりから 5 秒以内でも、今の圧縮の後の記録がなければ、完了として知らせる'
$script:State = @{}
[void](Step-Compact 0 'idle')
Assert-Equal (Step-Compact 10 'busy') 'False|busy|False|10' 'ターンが始まる'
Assert-Equal (Step-Compact 100 'busy' -Pre 90) 'False|busy|False|10' 'ターンの途中の圧縮は、実行中のまま'
Assert-Equal (Step-Compact 130 'idle' -Pre 90 -Post 129) 'True|idle|True|130' 'ターンの途中で圧縮があっても、完了は知らせる'
$script:State = @{}
[void](Step-Compact 0 'idle')
[void](Step-Compact 10 'busy' -Pre 9)
Assert-Equal (Step-Compact 129 'busy' -Pre 9) 'False|idle|False|null' '圧縮の後の記録がなくても、2 分までは待機のまま'
Assert-Equal (Step-Compact 130 'busy' -Pre 9) 'False|busy|False|130' '2 分たっても実行中なら、実行中にする'
Assert-Equal (Step-Compact 160 'idle' -Pre 9) 'True|idle|True|160' 'そのあとの完了は知らせる'
$script:State = @{}
[void](Step-Compact 0 'idle')
[void](Step-Compact 50 'idle' -Pre 9 -Post 41)
Assert-Equal (Step-Compact 60 'busy' -Pre 9 -Post 41) 'False|busy|False|60' '最後に待機と分かった時より 5 秒より前の圧縮の記録は、当てない'
$script:State = @{}
[void](Step-Compact 0 'idle')
Assert-Equal (Step-Compact 10 'busy' -Pre 13) 'False|busy|False|10' '実行中と分かった時より 2 秒より後の圧縮の記録は、当てない'
$script:State = @{}
[void](Step-Compact 0 'idle')
[void](Step-Compact 10 'busy' -Pre 9 -Post 41 -RecordId 'sid-2')
Assert-Equal (Step-Compact 42 'idle' -Pre 9 -Post 41 -RecordId 'sid-2') 'True|idle|True|42' 'ほかのセッションの記録は、当てない'
$script:State = @{}
$compactSession = New-Session 1 'idle'
[void](Update-SessionState -Sessions @($compactSession) -Now $c0)
$compactSession.status = 'busy'
[void](Update-SessionState -Sessions @($compactSession) -Now $c0.AddSeconds(10))
$compactSession.status = 'idle'
Assert-Equal "$(Update-SessionState -Sessions @($compactSession) -Now $c0.AddSeconds(42))|$($script:State['1'].Unread)" 'True|True' '記録を渡さなければ（hook を足していなければ）、これまでどおり完了として知らせる'

# Sessions with only background shells, and waiting sessions
$script:State = @{}
[void](Step-Compact 0 'shell')
Assert-Equal (Step-Compact 10 'busy' -Pre 9) 'False|shell|False|null' 'shell のセッションが圧縮されても、shell のまま見せる'
Assert-Equal (Step-Compact 42 'shell' -Pre 9 -Post 41) 'False|shell|False|null' 'shell に戻っても、完了として知らせない'
[void](Step-Compact 50 'busy' -Pre 49)
Assert-Equal (Step-Compact 82 'idle' -Pre 49 -Post 81) 'False|idle|False|82' '圧縮のあいだに裏のシェルが止まっていたら、知らせずに待機にする'
$script:State = @{}
[void](Step-Compact 0 'waiting')
Assert-Equal (Step-Compact 10 'busy' -Pre 9) 'False|busy|False|10' '待ちから実行中になったときは、圧縮の記録があっても実行中にする（利用者が答えた）'
Assert-Equal (Step-Compact 42 'idle' -Pre 9 -Post 41) 'True|idle|True|42' '待ちから始まった実行中の完了は知らせる'
$script:State = @{}

Assert-True ((Get-AndonFunctionText 'Set-ClaudeCompactHookEnabled') -match '(?s)if \(-not \(Confirm-AndonAction -Text \(Get-AndonText ''claude\.compactAsk''.+?\{ return \}.+Set-AndonClaudeHooks -Enabled \$true') 'メニューで選んだとき、何を書くかを示して確かめてから、settings.json に足す'
Assert-True ((Get-AndonText 'claude.compactAsk' -Language 'ja') -match 'PreCompact.+PostCompact' -and (Get-AndonText 'claude.compactAsk' -Language 'en') -match 'PreCompact.+PostCompact') '確かめる画面に、足す hook を 2 つとも書く'
$andonText = [IO.File]::ReadAllText((Join-Path $root 'andon.ps1'))
Assert-True ($andonText.Contains('-SessionsDir $script:SessionsDir -Compactions $compactions')) 'timer は、圧縮の記録を Update-SessionState に渡す'
Assert-True ($andonText.Contains('$miCompact.Add_Click({') -and $andonText.Contains('$miCompact.Visible = $script:ClaudeHookLoaded')) 'トレイのメニューに項目があり、hook のスクリプトを読めたときだけ出す'

# ---------------------------------------------------------------------------
Write-Host '== レビューで直した分（2026-12-21）'
$rvTmp = Join-Path ([IO.Path]::GetTempPath()) ('andon-review-' + [guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Path $rvTmp -Force | Out-Null
    $rvPath = Join-Path $rvTmp 'settings.json'
    $rvBytes = [byte[]](@(0xEF, 0xBB, 0xBF) + [Text.Encoding]::UTF8.GetBytes($chUser))
    [IO.File]::WriteAllBytes($rvPath, $rvBytes)
    Set-AndonClaudeHooks -Enabled $true -Path $rvPath -ScriptPath $chScript -PowerShellPath $chPs
    $rvAfter = [IO.File]::ReadAllBytes($rvPath)
    $rvBackup = [Convert]::ToBase64String([IO.File]::ReadAllBytes("$rvPath.andon-backup")) -ceq [Convert]::ToBase64String($rvBytes)
    Assert-Equal "$(Test-AndonUtf8Bom $rvAfter)|$($rvAfter[3])|$rvBackup|$(Test-AndonClaudeHooks (Read-AndonClaudeSettingsFile -Path $rvPath) -ScriptPath $chScript)" 'True|123|True|True' 'BOM 付きの settings.json は、BOM を 1 つ付けたまま書く。写しは、バイトのまま'
    Set-AndonClaudeHooks -Enabled $false -Path $rvPath
    Assert-True ([Convert]::ToBase64String([IO.File]::ReadAllBytes($rvPath)) -ceq [Convert]::ToBase64String($rvBytes)) 'BOM 付きの settings.json も、外すと 1 バイトも変わらない'
    $rvBad = [byte[]]([Text.Encoding]::UTF8.GetBytes('{"a":"') + @(0xFF) + [Text.Encoding]::UTF8.GetBytes('"}'))
    [IO.File]::WriteAllBytes($rvPath, $rvBad)
    Assert-Throws { Set-AndonClaudeHooks -Enabled $true -Path $rvPath -ScriptPath $chScript -PowerShellPath $chPs } 'UTF-8 として読めないバイトのある settings.json には足さない（例外）'
    Assert-True ([Convert]::ToBase64String([IO.File]::ReadAllBytes($rvPath)) -ceq [Convert]::ToBase64String($rvBad)) 'UTF-8 として読めないバイトのある settings.json は、書き換えない'
}
finally { Remove-Item -LiteralPath $rvTmp -Recurse -Force -ErrorAction SilentlyContinue }
$rvOther = '{"hooks":{"Stop":[{"hooks":[{"command":"echo see andon-claude-hook.ps1 docs"}]}],"PreCompact":[{"hooks":[{"command":"x","description":"not andon-claude-hook.ps1"}]}]}}'
Assert-Equal "$(Test-AndonClaudeHooksAny $rvOther)|$((Remove-AndonClaudeHooks $rvOther) -ceq $rvOther)" 'False|True' 'ほかのイベントの hook と、説明に名前を含むだけの hook は、andon の hook とみなさず、外さない'
$rvOtherAdded = Add-AndonClaudeHooks -Json $rvOther -ScriptPath $chScript -PowerShellPath $chPs
Assert-Equal "$(@(Find-AndonClaudeHandlers $rvOtherAdded).Count)|$((Remove-AndonClaudeHooks $rvOtherAdded) -ceq $rvOther)" '2|True' '名前を含むほかの hook があっても、足して外すと元のとおりに戻る'

$script:State = @{}
[void](Step-Compact 0 'idle')
[void](Step-Compact 1 'busy' -Pre 0.5)
Assert-Equal (Step-Compact 4 'idle' -Pre 0.5 -Post 3) 'False|idle|False|null' '短い圧縮が終わる'
Assert-Equal (Step-Compact 6 'busy' -Pre 0.5 -Post 3) 'False|busy|False|6' '圧縮のすぐあとに送ったプロンプトの実行中に、終わった圧縮の記録を当てない'
Assert-Equal (Step-Compact 8 'idle' -Pre 0.5 -Post 3) 'True|idle|True|8' '圧縮のすぐあとの短いターンの完了は知らせる'

$script:State = @{}
[void](Update-OrcaRemoteState -Sessions @((New-RemoteSession 'r:1' 'waiting' 1)) -EnvId $envA -EnvName 'Work Laptop' -Now $c0)
$rvKey = "orca:${envA}:r:1"
Set-EntrySeen -Entry $script:State[$rvKey]
[void](Update-OrcaRemoteState -Sessions @((New-RemoteSession 'r:1' 'waiting' 1)) -EnvId $envA -EnvName 'Work Laptop' -Now $c0.AddSeconds(10))
Assert-Equal (Test-EntrySeen $script:State[$rvKey]) $true 'リモートの同じ待ちは、取り直しても確認済みのまま'
[void](Update-OrcaRemoteState -Sessions @((New-RemoteSession 'r:1' 'waiting' 2)) -EnvId $envA -EnvName 'Work Laptop' -Now $c0.AddSeconds(20))
Assert-Equal "$(Test-EntrySeen $script:State[$rvKey])|$(Test-EntryPending $script:State[$rvKey])" 'False|True' 'リモートの待ちの時刻が変わったら（答えて、同じ待ちにもう一度なった）、確認済みを持ち越さない'
$script:State = @{}

$rvIgnored = New-GroupEntry 'g9' 'orca' 'idle' $true
$rvIgnored | Add-Member -NotePropertyName Ignored -NotePropertyValue $true
Assert-Equal "$(Clear-GroupUnread -Entries @($rvIgnored) -Group 'orca')|$($rvIgnored.Unread)" 'False|True' '「表示しない」から戻しても、無視した行の完了は既読にしない'
Assert-True ((Get-AndonFunctionText 'Set-AllRead') -match 'Test-EntryAsking \$e\) -and \(Get-EntryMode -Entry \$e -LocalMode \$script:LocalMode -OrcaMode \$script:OrcaMode\) -le 0\) \{ continue \}') '「すべて既読」は、「表示しない」で隠している待ちを確認済みにしない'
Assert-True ((Get-AndonText 'claude.compactAsk' -Language 'ja').Contains('圧縮のきっかけ') -and (Get-AndonText 'claude.compactAsk' -Language 'en').Contains('whether it was manual or automatic')) '確かめる画面に、きっかけも書くと示す'
# ---------------------------------------------------------------------------
Write-Host '== リミット（D-259、D-260）: 答えを読む'
# The values are made up. The real claude and codex are not started
$lmUtc = [datetime]::SpecifyKind([datetime]'2026-01-05T03:30:00', [DateTimeKind]::Utc)
$lmLocal = $lmUtc.ToLocalTime()
$lmEpoch = ([DateTimeOffset]$lmUtc).ToUnixTimeSeconds()
Assert-Equal (ConvertTo-LimitTime $lmEpoch) $lmLocal 'リセットの時刻: epoch の秒（Codex）を、この PC の時刻にする'
Assert-Equal (ConvertTo-LimitTime '2026-01-05T03:30:00.000000+00:00') $lmLocal 'リセットの時刻: ISO 8601 の文字（Claude）'
Assert-Equal (ConvertTo-LimitTime (Get-JsonValue (ConvertFrom-Json '{"t":"2026-01-05T03:30:00+00:00"}') 't')) $lmLocal 'リセットの時刻: ConvertFrom-Json を通した値（PowerShell 7 は日付にする）'
foreach ($bad in $null, '', 'soon', 0, -1, $true, [long]::MaxValue) { Assert-Equal (ConvertTo-LimitTime $bad) $null "リセットの時刻: 読めない値は `$null（$bad）" }

function New-ClaudeLimitLine {
    param([string]$Limits, [string]$Id = 'andon-limits', [string]$Subtype = 'success', [string]$Available = 'true')
    return '{"type":"control_response","response":{"subtype":"' + $Subtype + '","request_id":"' + $Id + '","response":{"subscription_type":"x","rate_limits_available":' + $Available + ',"rate_limits":{"limits":' + $Limits + '}}}}'
}
function Format-LimitWindows { param($Windows) return (@($Windows | ForEach-Object { "$($_.Label)/$($_.Title)/$($_.Used)/$(if ($_.ResetsAt) { $_.ResetsAt.ToString('MMddHHmm') })" }) -join ' ') }
$lmAt = $lmLocal.ToString('MMddHHmm')
$lmClaude = '[{"kind":"session","percent":9,"resets_at":"2026-01-05T03:30:00+00:00","scope":null},{"kind":"weekly_all","percent":71.5,"resets_at":null},' +
'{"kind":"weekly_scoped","percent":130,"resets_at":"2026-01-05T03:30:00+00:00","scope":{"model":{"display_name":"Model A"}}},' +
'{"kind":"new_kind","percent":1},{"kind":"no_number","percent":"12"},{"percent":3},null]'
$r = Read-LimitAnswer -Agent 'claude' -Line (New-ClaudeLimitLine $lmClaude)
Assert-Equal "$($r.Ok)|$(Format-LimitWindows $r.Windows)" "True|5h/5 時間/9/$lmAt 7d/週/71.5/ Model A/週（Model A）/100/$lmAt new_kind/new_kind/1/ ?/?/3/" 'Claude: 5 時間、週、モデル別、知らない種類の枠を読む。使用率は 0〜100 に収め、数でなければ使わない'
Assert-Equal (Format-LimitWindows (Read-LimitAnswer 'claude' (New-ClaudeLimitLine '[{"kind":"session","percent":0}]')).Windows) '5h/5 時間/0/' 'Claude: 枠が 1 つでも、使用率が 0 でも読む'
Assert-Equal (Format-LimitWindows (Read-LimitAnswer 'claude' (New-ClaudeLimitLine '[{"kind":"weekly_scoped","percent":1,"scope":{"model":{"display_name":"a\nb"}}}]')).Windows) 'a b/週（a b）/1/' 'Claude: モデルの名前の改行は、空白にする'
foreach ($c in @(
        @{ Line = '{"type":"system","subtype":"init"}'; Text = 'ほかの種類の行' }, @{ Line = (New-ClaudeLimitLine $lmClaude -Id 'other'); Text = 'ほかの要求の答え' },
        @{ Line = 'not json'; Text = 'JSON でない行' }, @{ Line = ''; Text = '空の行' }, @{ Line = '[]'; Text = '配列' })) {
    Assert-Equal (Read-LimitAnswer -Agent 'claude' -Line $c.Line) $null "Claude: $($c.Text)は、答えとみなさない"
}
foreach ($c in @(
        @{ Line = (New-ClaudeLimitLine $lmClaude -Subtype 'error'); Text = 'エラーの答え' }, @{ Line = (New-ClaudeLimitLine 'null'); Text = '枠の並びがない答え' },
        @{ Line = (New-ClaudeLimitLine '[]'); Text = '枠の並びが空の答え' }, @{ Line = (New-ClaudeLimitLine '[{"name":"x"}]'); Text = '1 つも読めない答え' })) {
    $r = Read-LimitAnswer -Agent 'claude' -Line $c.Line
    Assert-Equal "$($null -ne $r)|$($r.Ok)|$(@($r.Windows).Count)" 'True|False|0' "Claude: $($c.Text)は、取れなかったことにする"
}
$r = Read-LimitAnswer -Agent 'claude' -Line (New-ClaudeLimitLine 'null' -Available 'false')
Assert-Equal "$($r.Ok)|$(@($r.Windows).Count)" 'True|0' 'Claude: 枠がない使い方（API キーなど）は、枠なしとして取れたことにする'

$lmFlat = '"five_hour":{"utilization":4,"resets_at":"2026-01-05T03:30:00+00:00"},"seven_day":{"utilization":5,"resets_at":null},"model_scoped":[{"display_name":"Model A","utilization":6,"resets_at":null},{"utilization":7}]'
$lmStale = @(
    (New-ClaudeLimitLine '[{"kind":"session","percent":1}]'), (New-ClaudeLimitLine '[]').Replace('"limits":[]', '"limits":[],"seven_day":{"utilization":5}'),
    (New-ClaudeLimitLine 'null').Replace('"limits":null', $lmFlat), (New-ClaudeLimitLine 'null').Replace('"limits":null', "`"limits`":null,$lmFlat") | ForEach-Object { (Read-LimitAnswer 'claude' $_).Stale }) -join ','
Assert-Equal $lmStale 'False,False,True,True' 'Claude: 枠の並びがない答えは、claude が前に取っておいた古い値とみなす'
$r = Read-LimitAnswer 'claude' (New-ClaudeLimitLine 'null').Replace('"limits":null', $lmFlat)
Assert-Equal "$($r.Ok)|$(Format-LimitWindows $r.Windows)" "True|5h/5 時間/4/$lmAt 7d/週/5/ Model A/週（Model A）/6/" 'Claude: 枠の並び（limits）が入っていなければ、five_hour、seven_day、model_scoped から読む'
Assert-Equal (Format-LimitWindows (Read-LimitAnswer 'claude' (New-ClaudeLimitLine '[]').Replace('"limits":[]', '"limits":[],"five_hour":null,"seven_day":{"utilization":5}')).Windows) '7d/週/5/' 'Claude: 枠の並びが空のときも同じ。値のない枠は出さない'
Assert-Equal (Format-LimitWindows (Read-LimitAnswer 'claude' (New-ClaudeLimitLine '[{"kind":"session","percent":1}]').Replace('"limits":', "$lmFlat,`"limits`":")).Windows) '5h/5 時間/1/' 'Claude: 枠の並びがあれば、そちらだけを使う'

function New-CodexLimitLine { param([string]$RateLimits) return '{"id":2,"result":{"accountId":"x","rateLimits":' + $RateLimits + '}}' }
$r = Read-LimitAnswer -Agent 'codex' -Line (New-CodexLimitLine "{`"primary`":{`"usedPercent`":2,`"windowDurationMins`":300,`"resetsAt`":$lmEpoch},`"secondary`":{`"usedPercent`":95,`"windowDurationMins`":10080,`"resetsAt`":null}}")
Assert-Equal "$($r.Ok)|$(Format-LimitWindows $r.Windows)" "True|5h/5 時間/2/$lmAt 7d/週/95/" 'Codex: 枠の長さから、5 時間と週を見分ける'
foreach ($c in @(@{ M = 43200; T = '30d/30 日/1/' }, @{ M = 120; T = '2h/2 時間/1/' }, @{ M = 45; T = '45m/45 分/1/' }, @{ M = 'null'; T = '?/長さの分からない枠/1/' })) {
    Assert-Equal (Format-LimitWindows (Read-LimitAnswer 'codex' (New-CodexLimitLine "{`"primary`":{`"usedPercent`":1,`"windowDurationMins`":$($c.M)},`"secondary`":null}")).Windows) $c.T "Codex: 枠の長さが $($c.M) 分"
}
Assert-Equal (Read-LimitAnswer 'codex' '{"id":1,"result":{"userAgent":"x"}}') $null 'Codex: initialize の答えは、リミットの答えとみなさない'
Assert-Equal (Read-LimitAnswer 'codex' '{"method":"configWarning","params":{}}') $null 'Codex: 知らせは、答えとみなさない'
Assert-Equal (Read-LimitAnswer 'codex' '{"id":2,"error":{"code":-1,"message":"x"}}').Ok $false 'Codex: エラー（ログインしていないなど）は、取れなかったことにする'

Write-Host '== リミット: 聞き方と、一覧から除くセッション'
$lmReq = Get-LimitRequest -Agent 'claude' -SessionId 'abc'
Assert-True ($lmReq.Arguments.Contains('--session-id abc ') -and $lmReq.Arguments.Contains('--no-session-persistence') -and $lmReq.Arguments.Contains('--strict-mcp-config') -and $lmReq.Arguments.EndsWith('--setting-sources ""')) 'Claude: andon が決めた ID で、会話を保存せず、利用者の設定と MCP サーバーを読まずに起動する'
Assert-Equal (ConvertFrom-Json $lmReq.Text).request.subtype 'get_usage' 'Claude: 書くのは get_usage の 1 行だけ（プロンプトは送らない）'
Assert-Equal @($lmReq.Text.TrimEnd("`n").Split("`n")).Count 1 'Claude: 書くのは 1 行'
$lmReq = Get-LimitRequest -Agent 'codex' -Version '9.9.9'
$lmLines = @($lmReq.Text.TrimEnd("`n").Split("`n") | ForEach-Object { ConvertFrom-Json $_ })
Assert-Equal "$($lmReq.Arguments)|$(@($lmLines | ForEach-Object { $_.method }) -join ',')|$($lmLines[0].params.clientInfo.name) $($lmLines[0].params.clientInfo.version)" 'app-server|initialize,initialized,account/rateLimits/read|andon 9.9.9' 'Codex: 共有デーモンにつながず（proxy を付けない）、initialize のあとにリミットだけを聞く'

$lmSessions = @([pscustomobject]@{ pid = 1; sessionId = 'own' }, [pscustomobject]@{ pid = 2; sessionId = 'user' }, [pscustomobject]@{ pid = 3 })
Assert-Equal (@(Select-ForeignSession $lmSessions @('own', 'old') | ForEach-Object { $_ } | ForEach-Object { $_.pid }) -join ',') '2,3' 'andon が起動した claude だけを、一覧から除く（ID のないセッションは残す）'
Assert-Equal @(Select-ForeignSession $lmSessions @() | ForEach-Object { $_ }).Count 3 'リミットを聞いていなければ、何も除かない'
Assert-Equal (Select-ForeignSession @() @('own')).Count 0 'セッションが 0 件でも動く'
$script:State = @{}
[void](Update-SessionState -Sessions (Select-ForeignSession (ConvertFrom-SessionJson '[{"pid":7,"sessionId":"own","kind":"interactive","status":"busy","cwd":"C:\\work"}]') @('own')) -Now $t0)
$lmAlert = Update-SessionState -Sessions (Select-ForeignSession (ConvertFrom-SessionJson '[{"pid":7,"sessionId":"own","kind":"interactive","status":"idle","cwd":"C:\\work"}]') @('own')) -Now $t0.AddSeconds(1)
Assert-Equal "$($script:State.Count)|$([bool]$lmAlert)" '0|False' 'andon が起動した claude は、一覧に出ず、完了としても知らせない'
Assert-True ($andonText.Contains('Update-SessionState -Sessions (Select-ForeignSession (ConvertFrom-SessionJson $json) $script:LimitSessionIds)')) '一覧を取り直すときに、除いてから渡す'

Write-Host '== リミット: 表示と、次に聞く時刻'
Assert-Equal (@(0, 70, 70.5, 90, 90.5, 100 | ForEach-Object { Get-LimitLevel $_ }) -join ',') '0,0,1,1,2,2' '残りが 30% を切ったら黄、10% を切ったら赤'
$lmNow = [datetime]'2026-01-05T10:00:00'
function New-TestWindow { param([string]$Label, [string]$Title, [double]$Used, $ResetsAt) return [pscustomobject]@{ Label = $Label; Title = $Title; Used = $Used; ResetsAt = $ResetsAt } }
function Format-LimitSegments { param($State, $Now = $lmNow) return (@(Get-LimitSegments -State $State -Now $Now | ForEach-Object { $_ } | ForEach-Object { "$(if ($null -eq $_.Used) { $_.Text } else { "$($_.Label) $([Math]::Round($_.Used))%" })/$($_.Level)$(if ($_.Rest) { "[$($_.Rest)]" })" }) -join ' ') }
$lm = New-LimitState -Agent 'claude' -Label 'Claude' -Exe 'x'
Assert-Equal (Format-LimitSegments $lm) '取得中…/0' 'まだ聞いていなければ、取得中'
Set-LimitResult -State $lm -Failed -Now $lmNow
Assert-Equal "$(Format-LimitSegments $lm)|$(($lm.Next - $lmNow).TotalSeconds)" '取得できません/0|300' '一度も取れていなければ、取得できないと出し、5 分後に聞き直す'
Assert-Equal (@(1..5 | ForEach-Object { Set-LimitResult -State $lm -Failed -Now $lmNow; ($lm.Next - $lmNow).TotalSeconds }) -join ',') '600,1200,1800,1800,1800' '続けて取れなければ、間をあける（30 分まで）'
$lmWindows = @((New-TestWindow '5h' '5 時間' 9.4 $lmNow.AddMinutes(150)), (New-TestWindow '7d' '週' 95 $lmNow.AddDays(2)))
Set-LimitResult -State $lm -Windows $lmWindows -Now $lmNow
Assert-Equal "$(Format-LimitSegments $lm)|$($lm.Failures)|$(($lm.Next - $lmNow).TotalSeconds)" '5h 9%/0[2h30m] 7d 95%/2[2d0h]|0|300' '取れたら、使用率、色の段階、リセットまでの残り時間を出し、5 分後に聞く'
Assert-Equal (Format-LimitSegments $lm $lmNow.AddMinutes(151)) '5h 9%/0 7d 95%/2[1d21h]' '時間がたつと残り時間が減り、リセットの時刻を過ぎた枠には出さない'
Assert-Equal (@('5.22:10:00', '1.00:00:00', '23:59:59', '01:00:00', '00:59:59', '00:00:20' | ForEach-Object { "$(Format-LimitRest ([TimeSpan]$_)) $(Format-LimitRest ([TimeSpan]$_) -Short)" }) -join ',') '5日22時間 5d 22h,1日0時間 1d 0h,23時間59分 23h 59m,1時間0分 1h 0m,59分 59m,1分 1m' '残り時間の書き方'
# Old values (when the server refused claude, and it answered with values it had read earlier)
$lmOld = New-LimitState -Agent 'claude' -Label 'Claude' -Exe 'x'
$lmOldWindows = @((New-TestWindow '5h' '5 時間' 1 $lmNow.AddHours(4)), (New-TestWindow 'Model A' '週（Model A）' 13 $lmNow.AddDays(2)))
Set-LimitResult -State $lmOld -Windows $lmOldWindows -Stale -Now $lmNow
Assert-Equal (Format-LimitSegments $lmOld) '5h 1%/0[4h0m] Model A 13%/0 （前の値）/0' '初めから古い値なら、いつの値か分からないと添える'
Assert-True ((Get-LimitTipText -State $lmOld -Now $lmNow).EndsWith("）`nいまの値は取れず、Claude Code が前に取った値を出しています。10:05 にもう一度試します")) '古い値のときは、そのことと、次に試す時刻を出す（取得した時刻は出さない）'
Set-LimitResult -State $lmOld -Windows ($lmOldWindows + (New-TestWindow 'x' 'x' 3 $null)) -Now $lmNow
Assert-Equal (Format-LimitSegments $lmOld) '5h 1%/0[4h0m] Model A 13%/0 x 3%/0' '新しい値が取れたら、添えない'
Set-LimitResult -State $lmOld -Windows $lmOldWindows -Stale -Now $lmNow.AddMinutes(5)
Assert-Equal "$(Format-LimitSegments $lmOld $lmNow.AddMinutes(5))|$(($lmOld.Next - $lmNow).TotalMinutes)" '5h 1%/0[3h55m] Model A 13%/0 x 3%/0 （10:00 時点）/0|10' '覚えている値と同じ古い値なら、取れた時刻を添えて、5 分後に聞き直す'
Assert-True ((Get-LimitTipText -State $lmOld -Now $lmNow.AddMinutes(5)).Contains("`n10:00 に取得`nいまの値は取れず、")) '取れた時刻が分かるなら、それも出す'
$lmNewer = @((New-TestWindow '5h' '5 時間' 6 $lmNow.AddHours(4)), (New-TestWindow 'Model A' '週（Model A）' 13 $lmNow.AddDays(2)))
Set-LimitResult -State $lmOld -Windows $lmNewer -Stale -Now $lmNow.AddMinutes(10)
Assert-Equal (Format-LimitSegments $lmOld $lmNow.AddMinutes(10)) '5h 6%/0[3h50m] Model A 13%/0 （前の値）/0' '覚えている値と違えば、ほかの claude が取った、もっと新しい値なので入れ替える'
Set-LimitResult -State $lmOld -Failed -Now $lmNow.AddMinutes(15)
Assert-Equal (Format-LimitSegments $lmOld $lmNow.AddMinutes(15)) '5h 6%/0[3h45m] Model A 13%/0 （前の値）/0' 'そのあと取れなくなっても、いつの値か分からないまま出す'
$lmSameReset = @((New-TestWindow '5h' '5 時間' 6 $lmNow.AddHours(9)))
Assert-Equal "$(Test-LimitWindowsKnown -Windows $lmSameReset -Known $lmNewer)|$(Test-LimitWindowsKnown -Windows @((New-TestWindow '5h' '5 時間' 6 $null)) -Known $lmNewer)" 'False|False' '使用率が同じでも、リセットの時刻が違えば、違う値とみなす'
$lmModel = New-LimitState -Agent 'claude' -Label 'Claude' -Exe 'x'
Set-LimitResult -State $lmModel -Windows @((New-TestWindow 'Model A' '週（Model A）' 13 $lmNow.AddDays(2)), (New-TestWindow '7d' '週' 1 $null)) -Now $lmNow
Assert-Equal (Format-LimitSegments $lmModel) 'Model A 13%/0 7d 1%/0' 'モデル別の枠と、リセットの時刻が分からない枠には、残り時間を出さない'
Assert-Equal (Get-LimitTipText -State $lm -Now $lmNow) "Claude のリミット（使用率）`n5 時間: 9%（12:30 にリセット、あと 2時間30分）`n週: 95%（1/7 10:00 にリセット、あと 2日0時間）`n10:00 に取得" 'マウスを乗せると、リセットの時刻と、いつの値かを出す'
Set-LimitResult -State $lm -Failed -Now $lmNow.AddMinutes(5)
Assert-Equal (Format-LimitSegments $lm $lmNow.AddMinutes(5)) '5h 9%/0[2h25m] 7d 95%/2[1d23h] （10:00 時点）/0' '取れなくなったら、最後の値に、いつの値かを添える'
Assert-True ((Get-LimitTipText -State $lm -Now $lmNow.AddMinutes(5)).EndsWith("`n10:00 に取得`n取得できませんでした。10:10 にもう一度試します")) '取れなくなったことと、次に試す時刻を出す'
Set-LimitResult -State $lm -Windows @() -Now $lmNow
Assert-Equal "$(Format-LimitSegments $lm)|$((Get-LimitTipText -State $lm -Now $lmNow).Contains('枠がありません'))" 'リミットなし/0|True' '枠がなければ、そう出す'
Set-LimitResult -State $lm -Windows @((New-TestWindow '5h' '5 時間' 95 $lmNow.AddSeconds(60)), (New-TestWindow '7d' '週' 1 $lmNow.AddSeconds(-5))) -Now $lmNow
Assert-Equal ($lm.Next - $lmNow).TotalSeconds 70 '5 分より前に枠がリセットされるなら、そのすぐあとに聞く（過ぎた時刻は見ない）'
Assert-Equal (Get-LimitTipText -State $null -Now $lmNow) '' '行がなければ、何も出さない'

Write-Host '== リミット: 本物のパイプで、起動から片付けまで（偽の claude と codex）'
$lmDir = Join-Path ([IO.Path]::GetTempPath()) ('andon-limit-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $lmDir
try {
    # Returns fixed lines for each line it reads. codex exits before answering when its standard input is closed (as seen with the real one)
    [IO.File]::WriteAllText((Join-Path $lmDir 'claude.ps1'), (@(
                '$line = [Console]::In.ReadLine()'
                'if ($line -cnotmatch "^\{.*get_usage") { [Console]::Out.WriteLine("bad first line"); exit 1 }'
                '[Console]::Out.WriteLine(''{"type":"system"}'')'
                "[Console]::Out.WriteLine('$(New-ClaudeLimitLine '[{"kind":"session","percent":42}]')')"
                '$null = [Console]::In.ReadToEnd()'
            ) -join "`r`n"), [Text.Encoding]::ASCII)
    [IO.File]::WriteAllText((Join-Path $lmDir 'old.ps1'), (@(
                '$null = [Console]::In.ReadLine()'
                "[Console]::Out.WriteLine('$((New-ClaudeLimitLine 'null').Replace('"limits":null', $lmFlat).Replace('"2026-01-05T03:30:00+00:00"', 'null'))')"
                '$null = [Console]::In.ReadToEnd()'
            ) -join "`r`n"), [Text.Encoding]::ASCII)
    [IO.File]::WriteAllText((Join-Path $lmDir 'codex.ps1'), (@(
                '$in = New-Object IO.StreamReader([Console]::OpenStandardInput())'   # ReadLineAsync of [Console]::In would wait
                'for ($i = 0; $i -lt 3; $i++) { $null = $in.ReadLine() }'
                '[Console]::Out.WriteLine(''{"id":1,"result":{}}'')'
                '$rest = $in.ReadLineAsync()'
                'if ($rest.Wait(300)) { exit 0 }'
                "[Console]::Out.WriteLine('$(New-CodexLimitLine '{"primary":{"usedPercent":7,"windowDurationMins":300}}')')"
                '$null = $rest.Wait(20000)'
            ) -join "`r`n"), [Text.Encoding]::ASCII)
    [IO.File]::WriteAllText((Join-Path $lmDir 'quit.ps1'), '$null = [Console]::In.ReadLine(); exit 3', [Text.Encoding]::ASCII)
    [IO.File]::WriteAllText((Join-Path $lmDir 'hang.ps1'), 'Start-Sleep -Seconds 60', [Text.Encoding]::ASCII)
    foreach ($name in 'claude', 'old', 'codex', 'quit', 'hang') {
        [IO.File]::WriteAllText((Join-Path $lmDir "$name.cmd"), "@powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"%~dp0$name.ps1`"`r`n", [Text.Encoding]::ASCII)
    }
    $lmStart = { param($State) Start-LimitPoll -Agent $State.Agent -Exe $State.Exe -Now (Get-Date) -Version '9.9.9' }
    $script:LimitSessionIds = @('a', 'b', 'c', 'd')
    $lmCases = @(
        @{ Agent = 'claude'; Exe = 'claude.cmd'; Expected = '5h 42%/0'; Text = 'Claude: 起動から値を取るまで通る' }
        @{ Agent = 'claude'; Exe = 'old.cmd'; Expected = '5h 4%/0 7d 5%/0 Model A 6%/0 （前の値）/0'; Text = 'Claude: 古い値で答えたら、古い値として出す' }
        @{ Agent = 'codex'; Exe = 'codex.cmd'; Expected = '5h 7%/0'; Text = 'Codex: 答えを受け取るまで標準入力を閉じず、値を取るまで通る' }
        @{ Agent = 'claude'; Exe = 'quit.cmd'; Expected = '取得できません/0'; Text = '答える前に終わったら、取れなかったことにする' }
    )
    # Run them side by side, so that the waits overlap
    foreach ($c in $lmCases) { $c.State = New-LimitState -Agent $c.Agent -Label 'x' -Exe (Join-Path $lmDir $c.Exe) }
    Assert-Equal "$(Update-LimitState -State $lmCases[0].State -Now (Get-Date) -Wanted $false -Start $lmStart)|$($null -eq $lmCases[0].State.Poll)" 'False|True' '隠しているあいだは、新しくは聞かない'
    foreach ($c in $lmCases) { [void](Update-LimitState -State $c.State -Now (Get-Date) -Wanted $true -Start $lmStart); $c.Process = $c.State.Poll.Process; $c.Id = $c.Process.Id; $c.Changed = $false }
    Assert-Equal "$($script:LimitSessionIds.Count)|$($script:LimitSessionIds -contains 'd')|$($script:LimitSessionIds -contains 'a')" '4|False|True' 'claude を起動するたびに ID を覚え、古いものから忘れる（codex では覚えない）'
    $until = (Get-Date).AddSeconds(30)
    while ((Get-Date) -lt $until -and @($lmCases | Where-Object { $_.State.Poll }).Count -gt 0) {
        foreach ($c in $lmCases) { if ($c.State.Poll -and (Update-LimitState -State $c.State -Now (Get-Date) -Wanted $false -Start $lmStart)) { $c.Changed = $true } }
        Start-Sleep -Milliseconds 50
    }
    foreach ($c in $lmCases) {
        Assert-Equal "$($c.Changed)|$(Format-LimitSegments $c.State)|$($null -eq $c.State.Poll)|$($null -eq (Get-Process -Id $c.Id -ErrorAction SilentlyContinue))" "True|$($c.Expected)|True|True" "$($c.Text)（プロセスは残らない）"
    }
    # A process that does not answer. The time goes on with the time that is passed
    $lm = New-LimitState -Agent 'codex' -Label 'x' -Exe (Join-Path $lmDir 'hang.cmd')
    [void](Update-LimitState -State $lm -Now (Get-Date) -Wanted $true -Start $lmStart)
    $lmId = $lm.Poll.Process.Id
    $lmChild = $null
    $until = (Get-Date).AddSeconds(15)
    while (-not $lmChild -and (Get-Date) -lt $until) {
        $lmChild = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$lmId and Name='powershell.exe'") | Select-Object -First 1
        if (-not $lmChild) { Start-Sleep -Milliseconds 100 }
    }
    Assert-Equal "$(Update-LimitState -State $lm -Now (Get-Date) -Wanted $true -Start $lmStart)|$($null -ne $lmChild)" 'False|True' '答えを待っているあいだは、何も変えない'
    $lmChanged = Update-LimitState -State $lm -Now (Get-Date).AddSeconds(21) -Wanted $true -Start $lmStart
    $until = (Get-Date).AddSeconds(5)
    while ((Get-Date) -lt $until -and (Get-Process -Id @($lmId, $lmChild.ProcessId) -ErrorAction SilentlyContinue)) { Start-Sleep -Milliseconds 50 }
    Assert-Equal "$lmChanged|$(Format-LimitSegments $lm)|$($null -eq $lm.Poll)|$(@(Get-Process -Id @($lmId, $lmChild.ProcessId) -ErrorAction SilentlyContinue).Count)" 'True|取得できません/0|True|0' '20 秒答えなければ、子孫ごと止めて、取れなかったことにする'
    $lm = New-LimitState -Agent 'codex' -Label 'x' -Exe (Join-Path $lmDir 'missing.exe')
    Assert-Equal "$(Update-LimitState -State $lm -Now (Get-Date) -Wanted $true -Start $lmStart)|$($lm.Failures)" 'True|1' '起動できなければ、取れなかったことにする'
}
finally {
    $script:LimitSessionIds = @()
    Remove-Item -LiteralPath $lmDir -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host '== リミット: 下端の行の並べ方（D-270）'
# A limit is "width of the name,whether it has a time" or "note:width of the text". Gap 6, usage 30, time 40, bar 32 to 90
function New-TestLimitRow { param([int]$Name, [string]$Items) return [pscustomobject]@{ NameWidth = $Name; Items = @($Items -split ' ' | ForEach-Object { if ($_ -like 'note:*') { [pscustomobject]@{ Label = 0; Timed = $false; Note = [int]$_.Substring(5) } } else { $v = $_ -split ','; [pscustomobject]@{ Label = [int]$v[0]; Timed = $v[1] -eq 't'; Note = 0 } } }) } }
function Get-TestLimitLayout { param([object[]]$Rows, [int]$Width, [switch]$Vertical) return Select-LimitLayout -Rows $Rows -Width $Width -Gap 6 -Percent 30 -Time 40 -StackLabel 30 -MinBar 32 -MaxBar 90 -Vertical:$Vertical }
$lmRowA = New-TestLimitRow 40 '20,t 20,t 30,n'
$lmRowB = New-TestLimitRow 36 '20,t 20,t'
$lmBoth = @($lmRowA, $lmRowB)
# The width needed besides the bars. The line of Claude is 40+6+90+12+90+12+60=310, and that of Codex 36+6+90+12+90=234.
# On one line, 6+310+24+234+6=580 and 5 bars. On one line each, 6+310+6=322 of the longest line and 3 bars
Assert-Equal (@(1030, 1029, 740, 739, 418, 417 | ForEach-Object { $r = Get-TestLimitLayout $lmBoth $_; "$($r.Kind)/$($r.Lines)/$($r.Rows[0].Cells[0].Bar)" }) -join ' ') 'line/1/90 line/1/89 line/1/32 rows/2/90 rows/2/32 stack/5/259' '入る幅なら 1 行、入らなければ 1 行ずつ、それも入らなければ枠ごとに 1 行。バーは幅に合わせて伸ばす'
Assert-Equal (Get-TestLimitLayout $lmBoth 2000 -Vertical).Kind 'stack' '縦表示では、広くても枠ごとに 1 行'
Assert-Equal (Get-TestLimitLayout @($lmRowB) 418).Kind 'line' 'Claude か Codex のどちらかだけなら、その行が入るかで決める'
# The places to draw are within the width and do not overlap
foreach ($w in 200, 300, 417, 418, 600, 739, 740, 900, 1500) {
    $r = Get-TestLimitLayout $lmBoth $w
    $bad = @(foreach ($row in $r.Rows) {
            $x = $row.NameX + $row.NameWidth
            foreach ($cell in $row.Cells) {
                if ($r.Kind -eq 'stack') { $x = $row.NameX + $row.NameWidth }
                $right = $cell.PercentX + 30
                if ($cell.TimeX -ge 0) { if ($cell.TimeX -lt $right) { "時間 $($cell.TimeX)" }; $right = $cell.TimeX + 40 }
                if ($cell.X -lt $x -or $cell.BarX -lt $cell.X + $cell.Label -or $cell.PercentX -lt $cell.BarX + $cell.Bar -or $right -gt $w - 6) { "枠 $($cell.X)-$right" }
                $x = $right
            }
        })
    Assert-Equal ($bad -join ' ') '' "幅 $w（$($r.Kind)）で、枠が重ならず、右へはみ出さない"
}
$r = Get-TestLimitLayout @($lmRowA, (New-TestLimitRow 36 '34,n 20,t')) 600
Assert-Equal "$($r.Kind)|$($r.Rows[0].Cells[1].X -eq $r.Rows[1].Cells[1].X)|$($r.Rows[0].Cells[0].BarX -eq $r.Rows[1].Cells[0].BarX)" 'rows|True|True' '枠の名前の長さや残り時間の有無が違っても、縦に揃える'
$r = Get-TestLimitLayout $lmBoth 600
Assert-Equal "$($r.Rows[0].Cells[1].X -eq $r.Rows[1].Cells[1].X)|$($r.Rows[0].Cells[1].PercentX -eq $r.Rows[1].Cells[1].PercentX)|$($r.Rows[0].Cells[2].TimeX)" 'True|True|-1' '1 行ずつのときは、Claude と Codex の枠を縦に揃え、モデル別の枠には残り時間の場所を取らない'
$r = Get-TestLimitLayout $lmBoth 900
Assert-Equal "$($r.Rows[0].Width -eq $r.Rows[1].X)|$($r.Rows[1].X -lt $r.Rows[1].NameX)|$($r.Rows[1].X + $r.Rows[1].Width)" 'True|True|900' '1 行のときは、横の範囲を Claude と Codex で分ける'
Assert-Equal (@(100, 200 | ForEach-Object { (Get-TestLimitLayout $lmBoth $_).Rows[0].Cells[0].TimeX }) -join ',') '-1,154' '枠ごとに 1 行でも入らない幅では、残り時間を省く'
$lmRowNote = New-TestLimitRow 40 '20,t 20,t 30,n note:100'
Assert-Equal (@(530, 529 | ForEach-Object { $r = Get-TestLimitLayout @($lmRowNote) $_; "$($r.Kind)/$($r.Lines)" }) -join ' ') 'line/1 stack/4' 'いつの値かの文も、入る幅で決め、途中で切らない'
$r = Get-TestLimitLayout @((New-TestLimitRow 40 'note:50'), (New-TestLimitRow 36 'note:50')) 300
Assert-Equal "$($r.Kind)|$($r.Rows[0].Cells[0].Note)|$($r.Rows[1].Cells[0].X -gt $r.Rows[0].Cells[0].X + 50)" 'line|50|True' '取得中でも、入る幅なら 1 行に並べる'

Write-Host '== アップデートするかを尋ねる画面'
$dialogNames = 'ConvertTo-ThemeColor', 'Set-ThemeColors', 'Set-ThemeButton', 'Set-DialogTheme', 'New-AndonDialog'
$form = New-Object System.Windows.Forms.Form
try {
    foreach ($fn in $dialogNames) { . ([scriptblock]::Create((Get-AndonFunctionText $fn))) }
    $form.Font = New-Object System.Drawing.Font('Yu Gothic UI', 9)
    $script:Palette = Get-ThemePalette -Theme 'Light'
    foreach ($scale in 1, 1.5) {
        # Nothing is shown on the screen. Only the result of the arrangement is checked
        $dlg = New-AndonDialog -Title (Get-AndonText 'update.title') -Text (Get-UpdatePrompt -Version '9.8.7' -CurrentVersion '9.8.6') -Yes (Get-AndonText 'update.yes') -No (Get-AndonText 'update.no')
        try {
            [void]$dlg.Handle
            $dlg.PerformLayout()
            $dlgLayout = $dlg.Controls[0]
            $dlgText = $dlgLayout.Controls[0]
            $dlgButtons = $dlgLayout.Controls[1]
            $dlgLeft = $dlgLayout.Left + $dlgText.Left
            $dlgTop = $dlgLayout.Top + $dlgText.Top
            $dlgRight = $dlg.ClientSize.Width - ($dlgLayout.Left + $dlgText.Right)
            $dlgButtonRight = $dlg.ClientSize.Width - ($dlgLayout.Left + $dlgButtons.Left + ($dlgButtons.Controls | ForEach-Object { $_.Right } | Measure-Object -Maximum).Maximum)
            $dlgBottom = $dlg.ClientSize.Height - ($dlgLayout.Top + $dlgButtons.Top + ($dlgButtons.Controls | ForEach-Object { $_.Bottom } | Measure-Object -Maximum).Maximum)
            Assert-Equal "$dlgLeft,$dlgTop" "$([int](20 * $scale)),$([int](18 * $scale))" "アップデートの画面の文は、左と上に余白を空ける（倍率 $scale）"
            Assert-True ($dlgRight -ge $dlgLeft -and $dlgButtonRight -eq $dlgLeft -and $dlgBottom -ge [int](14 * $scale)) "右と下にも余白を空け、ボタンの右端は文の左端と同じだけ空ける（倍率 $scale。右 $dlgRight、ボタンの右 $dlgButtonRight、下 $dlgBottom）"
            Assert-Equal "$($dlg.AcceptButton.Text)|$($dlg.CancelButton.Text)" 'アップデートする|しない' 'Enter でアップデートする、Esc でしない'
            Assert-Equal "$($dlg.ActiveControl.Text)|$($dlg.TopMost)|$($dlgText.UseMnemonic)" 'アップデートする|True|False' '初めに選んでおくボタンも同じ。手前に出し、文の & はそのまま出す'
        }
        finally { $dlg.Dispose() }
    }
    # -DefaultNo: both Enter and Esc mean "No". With one button, both Enter and Esc close it
    $scale = 1
    $dlg = New-AndonDialog -Title 'andon' -Text 'x' -Yes (Get-AndonText 'dialog.yes') -No (Get-AndonText 'dialog.no') -DefaultNo
    try { Assert-Equal "$($dlg.AcceptButton.DialogResult)|$($dlg.CancelButton.DialogResult)|$($dlg.ActiveControl.DialogResult)" 'No|No|No' '外と通信する設定などは、初めから選ばれているのを「いいえ」にする' }
    finally { $dlg.Dispose() }
    $dlg = New-AndonDialog -Title 'andon' -Text 'x' -Yes (Get-AndonText 'dialog.ok')
    try { Assert-Equal "$($dlg.Controls[0].Controls[1].Controls.Count)|$($dlg.AcceptButton.Text)|$($dlg.CancelButton.Text)" '1|OK|OK' '知らせるだけの画面のボタンは 1 つ' }
    finally { $dlg.Dispose() }
}
finally {
    $form.Dispose()
    Remove-Variable form, scale -ErrorAction SilentlyContinue
    foreach ($fn in $dialogNames) { Remove-Item "Function:\$fn" -ErrorAction SilentlyContinue }
}

Write-Host '== 縦表示の集計'
$approvalEntry = @{ Status = 'waiting'; WaitingFor = 'approval' }
$summaryEntries = @(
    $approvalEntry
    @{ Kind = 'codex'; Status = 'waiting'; WaitingFor = 'permission prompt' }
    @{ Status = 'waiting'; WaitingFor = 'input needed' }
    @{ Status = 'busy' }
    @{ Status = 'idle'; Unread = $true; Ignored = $true }
    @{ Status = 'idle'; Unread = $true }
    @{ Status = 'shell'; Unread = $true }
)
$counts = Get-ActionSummary $summaryEntries
Assert-Equal "$($counts.Approval),$($counts.Done)" '2,2' '許可待ちと未読の完了だけを別々に数える'
foreach ($entry in $summaryEntries) { Set-EntrySeen $entry }
$counts = Get-ActionSummary $summaryEntries
Assert-Equal "$($counts.Approval),$($counts.Done)" '0,0' '確認済みの許可待ちと既読の完了は数えない'

Write-Host '== リミット: 下端の行を描く、つなぎ込み'
$limitPanel = New-Object System.Windows.Forms.Panel
try {
    foreach ($fn in 'ConvertTo-ThemeColor', 'Get-LimitKeyAt', 'Update-LimitLayout', 'Show-LimitRows', 'Get-AccentColor') { . ([scriptblock]::Create((Get-AndonFunctionText $fn))) }
    $scale = 1
    $script:Vertical = $false
    $miRemaining = @{ Checked = $false }
    $script:LimitPadding = 3
    $script:LimitLine = 20
    $script:LimitTextFlags = [System.Windows.Forms.TextFormatFlags]'SingleLine, NoPrefix, VerticalCenter'
    $a = New-LimitState -Agent 'claude' -Label 'Claude' -Exe 'x'
    $b = New-LimitState -Agent 'codex' -Label 'Codex' -Exe 'x'
    $script:LimitStates = @($a, $b)
    # Draws the lines of the limits as an image, and returns the color at $Part from the left of the bar of a limit
    function Get-TestBarColor {
        param([int]$Row, [int]$Cell, [double]$Part)
        $bmp = New-Object System.Drawing.Bitmap($limitPanel.Width, $limitPanel.Height)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        try {
            $g.Clear([System.Drawing.Color]::White)
            Show-LimitRows -Graphics $g
            $c = $script:LimitLayout.Rows[$Row].Cells[$Cell]
            return $bmp.GetPixel($c.BarX + [int]($c.Bar * $Part), 3 + 20 * $c.Line + 10).ToArgb()
        }
        finally { $g.Dispose(); $bmp.Dispose() }
    }
    Set-LimitResult -State $a -Windows @((New-TestWindow '5h' '5 時間' 95 $null), (New-TestWindow '7d' '週' 75 $null)) -Now $lmNow
    Set-LimitResult -State $b -Windows @((New-TestWindow '5h' '5 時間' 40 $null)) -Now $lmNow
    foreach ($theme in 'Light', 'Dark') {
        $script:Palette = Get-ThemePalette -Theme $theme
        foreach ($c in @(@{ Width = 1000; Kind = 'line'; Height = 26 }, @{ Width = 420; Kind = 'rows'; Height = 46 }, @{ Width = 200; Kind = 'stack'; Height = 66 })) {
            $limitPanel.Width = $c.Width
            Update-LimitLayout -Width $c.Width
            Assert-Equal "$($script:LimitLayout.Kind)|$($limitPanel.Height)" "$($c.Kind)|$($c.Height)" "${theme}: 幅 $($c.Width) の並べ方と、行の高さ"
            $track = $(if ($theme -eq 'Dark') { [Drawing.Color]::DimGray } else { [Drawing.Color]::LightGray }).ToArgb()
            $got = @((Get-TestBarColor 0 0 0.5), (Get-TestBarColor 0 1 0.5), (Get-TestBarColor 1 0 0.2), (Get-TestBarColor 1 0 0.7)) -join ','
            $want = @((Get-AccentColor 'approval').ToArgb(), (Get-AccentColor 'done').ToArgb(), (Get-AccentColor 'codex').ToArgb(), $track) -join ','
            Assert-Equal $got $want "${theme}: 幅 $($c.Width) で、残りの少ない枠のバーを赤と黄に、ほかは Codex の色にし、残りは溝の色にする"
        }
    }
    # Showing what is left also works in the table layout
    $limitPanel.Width = 1000
    Update-LimitLayout -Width 1000
    $usedPixel = Get-TestBarColor 1 0 0.5
    $miRemaining.Checked = $true
    Assert-True ((Get-TestBarColor 1 0 0.5) -ne $usedPixel) '横並びでも、残量で表示にすると、40% の枠のバーが 60% まで伸びる'
    $miRemaining.Checked = $false
    # When they can no longer be read, they become gray, and the time of the values comes last
    $b.Failures = 1
    Update-LimitLayout -Width 1000
    $cells = $script:LimitLayout.Rows[1].Cells
    Assert-Equal "$((Get-TestBarColor 1 0 0.2) -eq (Get-AccentColor 'idle').ToArgb())|$($cells.Count)|$($cells[1].Note -gt 0)|$($script:LimitLayout.Rows[1].Segments[1].Text -match '^（.+ 時点）\z')" 'True|2|True|True' '取れなくなった値のバーは灰色にし、いつの値かを添える'
    $b.Failures = 0
    # The arrangement does not change when the number of digits of the time or the usage changes
    $kinds = @(foreach ($c in @(@{ Used = 1; At = (Get-Date).AddMinutes(5.5) }, @{ Used = 100; At = (Get-Date).AddMinutes(1439.5) })) {
            Set-LimitResult -State $a -Windows @((New-TestWindow '5h' '5 時間' $c.Used $c.At)) -Now $lmNow
            (@(150..700 | Where-Object { $_ % 5 -eq 0 } | ForEach-Object { Update-LimitLayout -Width $_; "$($script:LimitLayout.Kind)$($script:LimitLayout.Rows[0].Cells[0].Bar)" }) -join ',')
        })
    Assert-Equal $kinds[0] $kinds[1] '桁が変わっても、どの幅でも並べ方とバーの長さが変わらない'
    Assert-True ($kinds[0] -match 'stack' -and $kinds[0] -match 'rows' -and $kinds[0] -match 'line') '（上の確かめは、3 つの並べ方を全部通っている）'
    $lmBefore = $script:LimitLayout
    Update-LimitLayout -Width 0
    Assert-True ([object]::ReferenceEquals($script:LimitLayout, $lmBefore)) '最小化して幅が 0 になっても、並べ方を変えない'
    # Decides from the position of the mouse which line it is on
    $limitPanel.Width = 1000
    Update-LimitLayout -Width 1000
    $split = $script:LimitLayout.Rows[1].X
    $keys = @(@(10, 2), @(10, 3), @(($split - 1), 12), @($split, 12), @(999, 22), @(999, 23), @(-1, 10) | ForEach-Object { [string](Get-LimitKeyAt (New-Object System.Drawing.Point($_[0], $_[1]))) }) -join ','
    Assert-Equal "$($script:LimitLayout.Kind)|$keys" 'line|,#limit:claude,#limit:claude,#limit:codex,#limit:codex,,' '1 行のときは、横の場所で Claude か Codex かを決める'
    $limitPanel.Width = 300
    Update-LimitLayout -Width 300
    $keys = @(2, 3, 22, 23, 42, 43 | ForEach-Object { [string](Get-LimitKeyAt (New-Object System.Drawing.Point(290, $_))) }) -join ','
    Assert-Equal "$($script:LimitLayout.Kind)|$keys" 'rows|,#limit:claude,#limit:claude,#limit:codex,#limit:codex,' '1 行ずつのときは、縦の場所で決める'

    $script:Vertical = $true
    $limitPanel.Width = 273
    Set-LimitResult -State $a -Windows @((New-TestWindow '5h' '5 時間' 6 $null), (New-TestWindow '7d' '週' 20 $null), (New-TestWindow 'Fable' 'Fable' 14 $null)) -Now $lmNow
    Update-LimitLayout -Width 273
    Assert-Equal $limitPanel.Height 86 '縦表示はモデル別も含めて枠ごとに 1 行、上下に 3px'
    Assert-Equal (Get-LimitKeyAt ([Drawing.Point]::new(10, 62))) '#limit:claude' 'モデル別の最終行も Claude'
    Assert-Equal (Get-LimitKeyAt ([Drawing.Point]::new(10, 63))) '#limit:codex' '次の行から Codex'
    Assert-True ((Get-LimitTipText $a $lmNow -Remaining).Contains('5 時間: 94%')) '残量表示では詳細も残量にする'
    $usedPixel = Get-TestBarColor 0 0 0.5
    $miRemaining.Checked = $true
    Assert-True ($usedPixel -ne (Get-TestBarColor 0 0 0.5)) '6% と残量 94% でバー中央の色が変わる'
    # When they can no longer be read, the time of the values is shown on a line below the limits
    $a.Failures = 1
    Update-LimitLayout -Width 273
    $staleRow = $script:LimitLayout.Rows[0]
    Assert-Equal "$($staleRow.Cells.Count)|$($staleRow.Segments[2].Label)|$($staleRow.Segments[3].Text -match '^（.+ 時点）\z')|$($staleRow.Cells[3].Line)|$($limitPanel.Height)" '4|Fable|True|3|106' '縦表示では、いつの値かを、モデル別の枠の下の行に出す'
    Assert-Equal (Get-LimitKeyAt ([Drawing.Point]::new(10, 82))) '#limit:claude' 'いつの値かの行も Claude'
    $a.Failures = 0

    # Draws rows of the vertical list with white and with black (high contrast) as the background of idle. In the window, an exception while drawing is swallowed and the row disappears
    foreach ($fn in 'Show-StatusBadge', 'Show-VerticalItem') { . ([scriptblock]::Create((Get-AndonFunctionText $fn))) }
    $script:Palette = Get-ThemePalette -Theme 'Light'
    $script:VerticalLine = 17; $script:VerticalPadding = 3; $script:VerticalGap = 8; $script:VerticalHot = 0
    $boldFont = New-Object System.Drawing.Font($limitPanel.Font, [System.Drawing.FontStyle]::Bold)
    $script:State = @{ '1' = [pscustomobject]@{ Key = '1'; Status = 'idle'; Unread = $false } }
    $cells = @('待機', '3分', 'proj', 'proj', 'Claude' | ForEach-Object { [pscustomobject]@{ Text = $_ } })
    $row = [pscustomobject]@{ Tag = '1'; Text = '待機'; Font = $limitPanel.Font; Selected = $false; SubItems = $cells }
    foreach ($ground in 'White', 'Black') {
        $lvV = [pscustomobject]@{ BackColor = [Drawing.Color]::$ground; ForeColor = [Drawing.Color]::Gray; Focused = $false; Font = $limitPanel.Font; ClientSize = [Drawing.Size]::new(273, 57) }
        $bmp = [Drawing.Bitmap]::new(273, 57)
        $g = [Drawing.Graphics]::FromImage($bmp)
        $drawn = ''
        try {
            $g.Clear([Drawing.Color]::Magenta)
            Show-VerticalItem -DrawArgs ([pscustomobject]@{ Item = $row; Graphics = $g; ItemIndex = 0; Bounds = [Drawing.Rectangle]::new(0, 0, 273, 57) })
            $p = $bmp.GetPixel(1, 1)
            $drawn = "$($p.R),$($p.G),$($p.B)"
        }
        catch { $drawn = $_.Exception.Message }
        finally { $g.Dispose(); $bmp.Dispose() }
        Assert-Equal $drawn $(if ($ground -eq 'White') { '241,241,241' } else { '0,0,0' }) "マウスを乗せた待機の行を描ける（地色が $ground）"
    }
    # The rows of waits and errors have the same red as in the table layout. After they are seen, a light red, not the color of idle (D-268)
    foreach ($theme in 'Light', 'Dark') {
        $script:Palette = Get-ThemePalette -Theme $theme
        $lvV = [pscustomobject]@{ BackColor = [Drawing.Color]::White; ForeColor = [Drawing.Color]::Gray; Focused = $false; Font = $limitPanel.Font; ClientSize = [Drawing.Size]::new(273, 57) }
        foreach ($case in @(@('許可待ち', 'interactive', 'waiting', 'permission prompt'), @('質問待ち', 'interactive', 'waiting', 'input needed'), @('待ち', 'interactive', 'waiting', ''), @('エラー', 'codex', 'error', ''))) {
            $colors = @()
            foreach ($seen in $false, $true) {
                $asking = [pscustomobject]@{ Key = '1'; Kind = $case[1]; Status = $case[2]; WaitingFor = $case[3]; Unread = $true; Since = $t0; Seen = $null; Ignored = $false }
                if ($seen) { Set-EntrySeen $asking }
                $script:State = @{ '1' = $asking }
                foreach ($hot in -1, 0) {
                    $script:VerticalHot = $hot
                    $bmp = [Drawing.Bitmap]::new(273, 57)
                    $g = [Drawing.Graphics]::FromImage($bmp)
                    try {
                        Show-VerticalItem -DrawArgs ([pscustomobject]@{ Item = $row; Graphics = $g; ItemIndex = 0; Bounds = [Drawing.Rectangle]::new(0, 0, 273, 57) })
                        $p = $bmp.GetPixel(1, 1)
                        $colors += "$($p.R),$($p.G),$($p.B)"
                    }
                    finally { $g.Dispose(); $bmp.Dispose() }
                }
            }
            $ask = $script:Palette.Rows[0]
            $askSeen = $script:Palette.Rows['seen']
            $expected = (($ask.Back -join ','), ($ask.Hover -join ','), ($askSeen.Back -join ','), ($askSeen.Hover -join ',')) -join '|'
            Assert-Equal ($colors -join '|') $expected "縦の一覧の $($case[0]) は、確認前もあとも、横の一覧と同じ赤（$theme）"
        }
    }
    $boldFont.Dispose()
}
finally {
    $script:Vertical = $false
    foreach ($fn in 'Get-AccentColor', 'Show-StatusBadge', 'Show-VerticalItem', 'Get-TestBarColor') { Remove-Item "Function:\$fn" -ErrorAction SilentlyContinue }
    $limitPanel.Dispose()
    foreach ($fn in 'ConvertTo-ThemeColor', 'Get-LimitKeyAt', 'Update-LimitLayout', 'Show-LimitRows') { Remove-Item "Function:\$fn" -ErrorAction SilentlyContinue }
    $script:LimitStates = @()
    $script:LimitLayout = $null
}
$lmCall = @($andonAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Update-LimitState' }, $true))
Assert-Equal $lmCall.Count 1 'リミットを進めるのは、timer の 1 か所'
$lmTick = $andonText.IndexOf('$changed = Update-LimitState')
$lmPoll = $andonText.IndexOf('            if ($script:PollTask) {')
Assert-True ($lmTick -gt 0 -and $lmPoll -gt $lmTick) 'リミットは、途中で戻る claude agents --json の処理より前に進める'
Assert-True ($andonText.Contains('-Remaining:$miRemaining.Checked') -and $andonText.Contains('$miRemaining.Enabled = $script:LimitsShown')) '残量で表示は、横並びでも選べて、マウスを乗せた窓にも効く'
Assert-True ((Get-AndonFunctionText 'Update-ListView').Contains('Update-LimitLayout -Width $form.ClientSize.Width')) '一覧を作り直すたびに、残り時間も描き直す'
Assert-True ($andonText -match '(?s)\$form\.Add_Layout\(\{.{0,400}?Update-LimitLayout -Width \$width.{0,200}?if \(-not \$lvV\.Visible') '幅が変わったら、子を並べる前に、並べ方と高さを決める'
Assert-True ($andonText.Contains('-Wanted $form.Visible -Start {')) '聞くのは、ウィンドウを出しているあいだだけ'
Assert-True ((Get-AndonFunctionText 'Start-LimitPoll') -match '(?s)LimitSessionIds = .*Start-RedirectedProcess') 'claude の ID は、起動する前に覚える'
Assert-True ($andonText -match '(?s)\$form\.Add_FormClosed\(\{.*?Stop-Limits.*?ReleaseMutex') '終了するときに、聞いている途中のプロセスを片付ける'
Assert-True ($andonText -match '(?s)\$miLimits\.Add_Click\(\{.*?if \(-not \(Confirm-AndonAction -Text \(Get-AndonText ''limit\.ask''\)\)\) \{ return \}.*?LimitsShown = \$enabled' -and (Get-AndonText 'limit.ask') -match '(?s)Anthropic.*OpenAI') '出す前に、何を動かし、どこへ通信するかを示して確かめる'

Write-Host '== andon-text.ps1: the table of texts'
$textBad = @(foreach ($id in $script:AndonTexts.Keys) {
        $pair = @($script:AndonTexts[$id])
        if ($pair.Count -ne 2 -or -not $pair[0] -or -not $pair[1]) { "${id}: not a pair"; continue }
        $holes = @($pair | ForEach-Object { @([regex]::Matches($_, '\{\d+\}') | ForEach-Object { $_.Value } | Sort-Object -Unique) -join ',' })
        if ($holes[0] -cne $holes[1]) { "${id}: $($holes -join ' / ')" }
        if ($pair[1] -match '[\u3000-\u9fff\uff00-\uffef]' -and $id -cne 'menu.language') { "${id}: Japanese in the English text" }
        foreach ($t in $pair) { try { [void][string]::Format($t, 'a', 'b', 'c') } catch { "${id}: $($_.Exception.Message)" } }
    })
Assert-Equal ($textBad -join ' | ') '' 'Every text has Japanese and English with the same placeholders'
$textRoots = (@($script:AndonTexts.Keys | ForEach-Object { ($_ -split '\.')[0] } | Sort-Object -Unique) -join '|')
# The status codes are put together with 'status.' (Get-StateLabel)
$usedIds = @{}
foreach ($code in 'permission', 'request', 'question', 'waiting', 'error', 'done', 'busy', 'shell', 'idle', 'idleServer', 'idleShell') { $usedIds["status.$code"] = $true }
$codeJapanese = New-Object System.Collections.Generic.List[string]
foreach ($scriptName in 'andon.ps1', 'install.ps1', 'andon-claude-hook.ps1', 'andon-codex-hook.ps1', 'andon-device-bridge.ps1') {
    $scriptAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root $scriptName), [ref]$null, [ref]$null)
    foreach ($s in $scriptAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] -or $n -is [System.Management.Automation.Language.ExpandableStringExpressionAst] }, $true)) {
        if ([string]$s.StringConstantType -match 'HereString') { continue }   # the C# code has Japanese comments, but shows no text
        if ($s.Value -cmatch "^($textRoots)\.[a-z][A-Za-z0-9]*$" -and $s.Value -notmatch '\.(ps1|cmd|exe|json)$') { $usedIds[$s.Value] = $true }
        if ($s.Value -match '[\u3040-\u30ff\u4e00-\u9fff]') { $codeJapanese.Add("${scriptName}: $($s.Value)") }
    }
}
Assert-Equal (@($usedIds.Keys | Where-Object { -not $script:AndonTexts.ContainsKey($_) } | Sort-Object) -join ',') '' 'Every key that the scripts use is in the table'
Assert-Equal (@($script:AndonTexts.Keys | Where-Object { -not $usedIds.ContainsKey($_) } | Sort-Object) -join ',') '' 'Every key in the table is used'
$codeJapanese.Sort([StringComparer]::Ordinal)
Assert-Equal ($codeJapanese -join ' | ') (@('andon.ps1: 日本語', 'andon.ps1: 漢Ag', 'andon.ps1: 漢Ag',
        'install.ps1: andon-text.ps1 が見つかりません。zip を「すべて展開」してから、もう一度実行してください。') -join ' | ') 'No other Japanese text is written directly in the scripts'
Assert-Equal ([regex]::Matches($andonText, '\[System\.Windows\.Forms\.MessageBox\]').Count) 0 'andon does not use MessageBox: its buttons follow the language of Windows, not of andon'
# Messages that name a menu item or a button use the name on the screen
foreach ($quote in @(@('install.logonDisabled', 'menu.logon'), @('install.logonOff', 'menu.logon'), @('install.notStopped', 'menu.exit'))) {
    foreach ($lang in 'ja', 'en') {
        Assert-True ((Get-AndonText $quote[0] -Language $lang).Contains((Get-AndonText $quote[1] -Language $lang))) "$($quote[0]) uses the name on the screen ($lang)"
    }
}
foreach ($id in 'notice.logonOnFailed', 'notice.logonOffFailed') { Assert-True ((Get-AndonText $id -Language 'en').Contains((Get-AndonText 'menu.logon' -Language 'en'))) "$id uses the name on the screen" }
foreach ($lang in 'ja', 'en') { Assert-True ((Get-AndonText 'update.noticeText' '9.8.7' $lang).Contains((Get-AndonText 'update.menu' '9.8.7' $lang))) "The update notification uses the name on the button ($lang)" }

Write-Host '== andon-text.ps1: which language'
$languageCases = @(@('System', 'ja-JP'), @('System', 'ja'), @('System', 'en-US'), @('System', 'de-DE'), @('System', ''), @('Japanese', 'en-US'), @('English', 'ja-JP'), @('other', 'ja-JP'), @($null, 'fr-FR'))
Assert-Equal (@($languageCases | ForEach-Object { Resolve-AndonLanguage -Choice $_[0] -WindowsLanguage $_[1] }) -join ',') 'ja,ja,en,en,en,ja,en,ja,en' 'Japanese on a Japanese Windows, English on any other. The choice in the menu wins'
Assert-True ((Get-WindowsUILanguage) -match '^[a-z]{2,3}(-|$)') 'The display language of Windows can be read'
Assert-Equal "$(Get-AndonText 'no such text')|$(Get-AndonText 'status.busy' -Language 'en')|$(Get-AndonText 'status.busy' -Language 'ja')" 'no such text|Running|実行中' 'An unknown name returns the name'
Assert-Equal "$(Get-AndonText 'window.countDone' 1234567 'en')|$(Get-AndonText 'notice.openFailed' 'unused' 'ja')|$(Get-AndonText 'window.error' 'a {0} b' 'en')" 'Finished 1234567|セッションを開けませんでした|Error: a {0} b' 'Values are filled in as they are'

Write-Host '== English texts'
$englishEntry = {
    param([hashtable]$With)
    $h = @{ Key = '1'; Kind = 'interactive'; Status = 'idle'; WaitingFor = ''; Unread = $false; Ignored = $false; ShellIdle = $false; Server = $null; Seen = $null }
    foreach ($k in $With.Keys) { $h[$k] = $With[$k] }
    [pscustomobject]$h
}
$englishCases = @(
    @(@{ Status = 'waiting'; WaitingFor = 'permission prompt' }, 'Needs permission', '許可待ち'),
    @(@{ Kind = 'codex'; Status = 'waiting'; WaitingFor = 'permission prompt' }, 'Permission requested', '許可要求'),
    @(@{ Status = 'waiting'; WaitingFor = 'input needed' }, 'Needs answer', '質問待ち'),
    @(@{ Status = 'waiting'; WaitingFor = 'dialog open' }, 'Waiting (dialog open)', '待ち（dialog open）'),
    @(@{ Status = 'waiting' }, 'Waiting', '待ち'), @(@{ Unread = $true }, 'Finished', '完了'), @(@{}, 'Idle', '待機'), @(@{ Status = 'busy' }, 'Running', '実行中'),
    @(@{ Status = 'shell' }, 'Shell running', 'シェル実行中'), @(@{ Status = 'shell'; Unread = $true }, 'Finished', '完了'),
    @(@{ Status = 'shell'; ShellIdle = $true; Server = $true }, 'Idle (server)', '待機（サーバー）'), @(@{ Status = 'shell'; ShellIdle = $true }, 'Idle (shell)', '待機（シェル）'),
    @(@{ Ignored = $true }, 'Ignored (idle)', '無視（待機）'), @(@{ Status = 'waiting'; WaitingFor = 'approval'; Ignored = $true }, 'Ignored (needs permission)', '無視（許可待ち）'),
    @(@{ Kind = 'codex'; Status = 'error' }, 'Error', 'エラー'), @(@{ Status = 'odd' }, 'odd', 'odd'))
foreach ($c in $englishCases) {
    $e = & $englishEntry $c[0]
    Assert-Equal "$(Get-StatusLabel $e 'en')|$(Get-StatusLabel $e 'ja')" "$($c[1])|$($c[2])" "Status: $($c[1])"
}
$e = & $englishEntry @{ Status = 'waiting'; WaitingFor = 'input needed' }
Set-EntrySeen $e
Assert-Equal "$(Get-StatusLabel $e 'en')|$(Get-StatusLabel $e 'ja')" 'Needs answer (seen)|質問待ち（確認済み）' 'Status: looked at'
Assert-Equal "$(Get-StatusColumnWidth 'ja')|$((Get-DefaultClientSize -Vertical $false -Language 'ja').Width)|$((Get-DefaultClientSize -Vertical $true -Language 'en').Width)" '80|640|300' 'The Japanese widths stay as they were'
$columnFont = New-Object System.Drawing.Font('Yu Gothic UI', 12, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)   # 9 pt at 96 dpi
try {
    if ($columnFont.Name -ceq 'Yu Gothic UI') {
        $measure = { param($Text, $Font) [System.Windows.Forms.TextRenderer]::MeasureText($Text, $Font).Width }
        $columnStates = foreach ($c in $englishCases) {
            if ($c[1] -ceq 'odd') { continue }
            foreach ($how in 'new', 'seen', 'ignored') {
                $e = & $englishEntry $c[0]
                if ($how -ceq 'seen') { Set-EntrySeen $e }
                if ($how -ceq 'ignored') { $e.Ignored = $true }
                Get-StatusLabel $e 'en'
            }
        }
        Assert-True (@($columnStates) -ccontains 'Ignored (permission requested)') 'The longest status is among the ones to measure'
        $widest = (@($columnStates) | ForEach-Object { & $measure $_ $columnFont } | Measure-Object -Maximum).Maximum
        Assert-True ($widest + 6 -le (Get-StatusColumnWidth 'en')) "Every English status fits in the column ($widest px)"
        Assert-True ((& $measure (Get-AndonText 'window.noClaude' -Language 'en') $columnFont) -le (& $measure (Get-AndonText 'window.refreshed' '00:00:00' 'en') $columnFont)) 'Without Claude Code, the text at the top is not longer than the time that is usually there'
        $counterFont = New-Object System.Drawing.Font('Yu Gothic UI', (11 * 96 / 72), [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
        try {
            $cut = foreach ($language in 'ja', 'en') {
                $left = & $measure (Get-AndonText 'window.countPermission' 12 $language) $counterFont
                $right = & $measure (Get-AndonText 'window.countDone' 12 $language) $counterFont
                foreach ($width in 235, 250, 260, 300) { $split = Get-CounterSplit -Width $width -Left $left -Right ($right + 1); if ($split -lt $left -or $width - $split - 1 -lt $right) { "$language $width" } }
            }
            Assert-Equal (@($cut) -join ',') '' 'The numbers above the vertical list fit in a narrow window too'
        }
        finally { $counterFont.Dispose() }
    }
    else { Write-Host '[SKIP] Yu Gothic UI is not installed' }
}
finally { $columnFont.Dispose() }
Assert-Equal "$(Get-CounterSplit -Width 300 -Left 77 -Right 52)|$(Get-CounterSplit -Width 250 -Left 148 -Right 85)|$(Get-CounterSplit -Width 200 -Left 148 -Right 85)" '165|148|115' 'The left number gets 55%, more if it needs more, and only what the right one can spare'
Assert-True ($andonText -match '\$summaryPanel\.Add_Resize\(\{ Update-CounterLayout \}\)' -and (Get-AndonFunctionText 'Update-ListView') -match '(?s)window\.countDone.{0,80}?Update-CounterLayout') 'The space is divided again when the width or the numbers change'
$enNow = [datetime]'2026-01-02T03:04:05'
$script:AndonLanguage = 'en'
try {
    Assert-Equal (@(5, 65, 3725 | ForEach-Object { Format-Elapsed ([TimeSpan]::FromSeconds($_)) }) -join ',') '5s,1m,1h 2m' 'Elapsed time'
    Assert-Equal "$(Format-LimitRest ([TimeSpan]::FromMinutes(59)))|$(Format-LimitRest ([TimeSpan]::FromMinutes(150)))|$(Format-LimitRest ([TimeSpan]::FromHours(50)))|$(Format-LimitTime $enNow.AddDays(3) $enNow)" '59m|2h 30m|2d 2h|Jan 5 03:04' 'Time until a reset. The name of the month does not depend on the culture of this PC'
    Assert-Equal (Get-UpdatePrompt -Version '9.8.7' -CurrentVersion '9.8.6').Replace("`r`n", "`n") "andon v9.8.7 is available. You have v9.8.6.`n`nUpdating closes andon, installs the new version, and starts andon again." 'The question before an update'
    $command = Get-UpdateCommand -InstallScript "C:\a'b\install.ps1"
    $commandText = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String(($command.Arguments -split ' ')[-1]))
    $commandErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($commandText, [ref]$null, [ref]$commandErrors)
    Assert-Equal "$(@($commandErrors).Count)|$($commandText.Contains("'Couldn''t update andon. Press Enter to close'"))" '0|True' 'The apostrophe in the English text does not break the update command'
    try { ConvertFrom-SessionJson ''; $message = '' } catch { $message = $_.Exception.Message }
    Assert-Equal $message 'claude agents --json returned nothing' 'The text of an error'
    $states = @([pscustomobject]@{ Windows = @((New-LimitWindow -Label '5h' -TitleKey 'limit.fiveHours' -Used 1 -ResetsAt $null),
                (New-LimitWindow -Label 'Opus' -TitleKey 'limit.weekOf' -TitleValue 'Opus' -Used 1 -ResetsAt $null), (New-LimitWindow -Label 'x' -Title 'x' -Used 1 -ResetsAt $null)) })
    $before = @($states[0].Windows | ForEach-Object { $_.Title }) -join ','
    $script:AndonLanguage = 'ja'
    Update-LimitTitles $states
    Assert-Equal "$before|$(@($states[0].Windows | ForEach-Object { $_.Title }) -join ',')" '5-hour,Weekly (Opus),x|5 時間,週（Opus）,x' 'The titles of the limits follow a change of language'
}
finally { $script:AndonLanguage = 'ja' }

Write-Host '== The language in the tray menu'
$langFunctions = 'Set-FixedText', 'New-TextMenuItem', 'Set-StatusLine', 'Update-ActionWidths', 'Update-AndonLanguage'
$form = New-Object System.Windows.Forms.Form
$lv = New-Object System.Windows.Forms.ListView
$langChanged = @{ List = 0; Update = '' }
try {
    foreach ($fn in $langFunctions) { . ([scriptblock]::Create((Get-AndonFunctionText $fn))) }
    function Update-ListView { $langChanged.List++ }
    function Hide-HoverTip { throw 'not open' }
    function Set-UpdateAction { param([string]$Key, [string]$Version, [bool]$Enabled) $langChanged.Update = "$Key $Version $Enabled" }
    $scale = 1
    $script:TextTargets = New-Object System.Collections.ArrayList
    $script:LimitStates = @()
    $script:UpdateAction = @('update.menu', '9.8.7')
    $miUpdate = [pscustomobject]@{ Enabled = $true }
    $lblStatus = New-Object System.Windows.Forms.Label
    $chkTop = New-Object System.Windows.Forms.CheckBox
    $btnRead = New-Object System.Windows.Forms.Button
    Set-FixedText $chkTop 'window.alwaysOnTop'
    Set-FixedText $btnRead 'window.markAllRead'
    Set-FixedText $lv.Columns.Add('', 80) 'column.status'
    $langMenu = New-TextMenuItem 'menu.view'
    Set-StatusLine 'window.refreshed' '01:02:03'
    $langLine = { "$($chkTop.Text)|$($btnRead.Text)|$($lv.Columns[0].Text)|$($langMenu.Text)|$($lblStatus.Text)|$($lv.Columns[0].Width)" }
    $langSeen = @(& $langLine)
    $script:WindowsLanguage = 'ja-JP'
    foreach ($choice in 'System', 'English', 'English', 'System') {
        $script:LanguageChoice = $choice
        Update-AndonLanguage
        $langSeen += & $langLine
    }
    $langJa = '常に手前|すべて既読|状態|表示|更新 01:02:03|80'
    $langEn = "$(Get-AndonText 'window.alwaysOnTop' -Language 'en')|$(Get-AndonText 'window.markAllRead' -Language 'en')|Status|View|Checked 01:02:03|180"
    Assert-Equal ($langSeen -join ' ') (@($langJa, $langJa, $langEn, $langEn, $langJa) -join ' ') 'Choosing a language changes the texts at once, and back'
    Assert-Equal "$($langChanged.List)|$($langChanged.Update)" '2|update.menu 9.8.7 True' 'The list and the update button are written again only when the language changes'
}
finally {
    $script:AndonLanguage = 'ja'
    $script:UpdateAction = $null
    $form.Dispose(); $lv.Dispose()
    foreach ($fn in $langFunctions + 'Update-ListView', 'Hide-HoverTip', 'Set-UpdateAction') { Remove-Item "Function:\$fn" -ErrorAction SilentlyContinue }
    Remove-Variable form, lv, scale, miUpdate, lblStatus, chkTop, btnRead -ErrorAction SilentlyContinue
}
$langAt = @('$script:Settings = Read-AndonSettings', '$script:AndonLanguage = Resolve-AndonLanguage -Choice $script:LanguageChoice', '$defaultSize = Get-DefaultClientSize', '$miUpdate = $trayMenu.Items.Add') | ForEach-Object { $andonText.IndexOf($_) }
Assert-True ($langAt[0] -ge 0 -and $langAt[1] -gt $langAt[0] -and $langAt[2] -gt $langAt[1] -and $langAt[3] -gt $langAt[1]) 'The language is decided after reading the settings and before the size of the window and the menu'
Assert-True ($andonText -match '(?s)foreach \(\$mi in \$miLanguageItems\) \{\s+\$mi\.Add_Click\(\{.*?Language = \[array\]::IndexOf\(\$script:AndonLanguageChoices, \$script:LanguageChoice\).*?Update-AndonLanguage') 'Choosing a language saves it and applies it'
Assert-Equal ([regex]::Matches($andonText, 'ToolStripMenuItem\(''(日本語|English)''\)').Count) 2 'The names of the languages are written in the languages themselves'
$langKey = 'HKCU:\Software\andon-test-' + [guid]::NewGuid().ToString('N')
try {
    Assert-Equal "$((Read-AndonSettings -Key $langKey).Language)" '' 'No choice yet'
    $got = @(foreach ($value in 0, 1, 2, 3, -1) { Write-AndonSettings -Key $langKey -Values ([ordered]@{ Language = $value }); "[$((Read-AndonSettings -Key $langKey).Language)]" }) -join ''
    Assert-Equal $got '[System][Japanese][English][][]' 'The choice is kept as a number, and an unknown number is ignored'
}
finally { if (Test-Path -LiteralPath $langKey) { Remove-Item -LiteralPath $langKey -Recurse -Force } }

Write-Host '== Without andon-text.ps1, and in the hooks'
$noText = Join-Path ([IO.Path]::GetTempPath()) ('andon-notext-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $noText)
try {
    foreach ($name in @(Get-AndonPayload | Where-Object { $_ -ne 'andon-text.ps1' })) { Copy-Item -LiteralPath (Join-Path $root $name) -Destination $noText }
    $shellExe = (Get-Process -Id $PID).Path
    $probe = {
        param([string]$Body)
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("[Console]::OutputEncoding = [Text.Encoding]::UTF8`n" + $Body))
        $ErrorActionPreference = 'Continue'   # in 5.1, an error in the child must fail one check, not stop the tests
        (@(& $shellExe -NoProfile -NonInteractive -ExecutionPolicy Bypass -OutputFormat Text -EncodedCommand $encoded 2>$null) -join '|').Trim()
    }
    Assert-Equal (& $probe ". '$noText\andon.ps1'`n""`$(`$script:TextLoaded),`$(Get-AndonText 'window.refreshed' '01:02'),`$(Get-AndonText 'menu.exit')""") 'False,window.refreshed 01:02,menu.exit' 'andon can still be loaded, and shows the keys'
    Assert-Equal (& $probe ". '$noText\andon.ps1'`n""`$(Format-LimitTime -At ([datetime]'2026-01-05T11:00:00') -Now ([datetime]'2026-01-02')),`$(Get-AndonText 'list.separator')|""") 'Jan 5 11:00,, |' 'Dates and lists are still readable without the table'
    # The questions before turning something on say what will happen. Without the texts they cannot, so the answer is no. The update still asks, because it brings the file back
    $confirmText = Get-AndonFunctionText 'Confirm-AndonAction'
    $confirmBody = "`$shown = @()`nfunction Show-AndonMessage { param(`$Text) `$script:shown += `$Text }`nfunction New-AndonDialog { throw 'asked' }`n$confirmText`n"
    Assert-Equal (& $probe ". '$noText\andon.ps1'`n$confirmBody""`$(Confirm-AndonAction -Text 'x'),`$(`$shown.Count),`$(try { Confirm-AndonAction -Text 'x' -WithoutText } catch { `$_.Exception.Message })""") 'False,1,asked' 'Nothing is turned on without its explanation'
    Assert-Equal (& $probe ". '$root\andon.ps1'`n$confirmBody""`$(try { Confirm-AndonAction -Text 'x' } catch { `$_.Exception.Message }),`$(`$shown.Count)""") 'asked,0' 'With the texts, the question is asked'
    Assert-Equal ([regex]::Matches($andonText, '-WithoutText\b').Count) 1 'Only the update asks without the texts'
    Assert-Equal (& $probe ". '$noText\install.ps1'`n""`$(`$script:InstallTextLoaded),`$(Get-AndonText 'install.note')""") 'False,install.note' 'The installer can still be loaded, so that andon can be uninstalled'
    Assert-Equal (& $probe ". '$noText\andon-claude-hook.ps1'`n. '$noText\andon-codex-hook.ps1'`n""`$(Get-AndonClaudeHookText 'hook.eventNotArray' 'x'),`$(Get-AndonCodexHookText 'hook.rootNotObject' 'y')""") 'hook.eventNotArray x,hook.rootNotObject y' 'The hooks work without the table of texts'
    # The installer explains Constrained Language Mode, so the table must load there. PowerShell 7 allows more types in this mode, so 5.1 is the stricter check
    Assert-Equal (& $probe "`$ExecutionContext.SessionState.LanguageMode = 'ConstrainedLanguage'`n. '$root\andon-text.ps1'`n""`$(Get-AndonText 'install.note' -Language 'en'),`$(Get-AndonText 'install.notFound' 'x' 'en'),`$(`$ExecutionContext.SessionState.LanguageMode)""") 'Note:,Not found: x,ConstrainedLanguage' 'The table works in Constrained Language Mode'
}
finally { Remove-Item -LiteralPath $noText -Recurse -Force }
Assert-Equal "$(Get-AndonClaudeHookText 'hook.eventNotArray' 'x')|$(Get-AndonCodexHookText 'hook.rootNotObject' 'hooks.json')" 'settings.json の hooks の x が、配列ではありません|hooks.json の形が、オブジェクトではありません' 'In andon, the errors of the hooks come from the table'
$hookTexts = @('andon-claude-hook.ps1', 'andon-codex-hook.ps1' | ForEach-Object { Get-Content -LiteralPath (Join-Path $root $_) -Raw -Encoding UTF8 }) -join "`n"
Assert-Equal ([regex]::Matches($hookTexts, '(?m)^\s*\. .*andon-text').Count) 0 'The hooks do not load andon-text.ps1'
Assert-True ($installText -match '(?s)if \(-not \$script:InstallTextLoaded\) \{.{0,600}?Exit-Install 1') 'The installer does not install andon without its texts'
Assert-True ($installText.IndexOf('if (-not $script:InstallTextLoaded) {') -gt $installText.IndexOf("Get-AndonText 'install.uninstalled'")) 'Uninstalling comes before that check'

# ---------------------------------------------------------------------------
$passed = $script:Count - $script:Failures
Write-Host ''
Write-Host "$passed / $($script:Count) passed"
if ($script:Failures -gt 0) { exit 1 }
exit 0
