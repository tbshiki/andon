<#
Tests the functions of the bridge to external devices (andon-device-bridge.ps1) without a COM port. Called from tests/Test-Andon.ps1. Runs in both Windows PowerShell 5.1 and PowerShell 7.
  Example: powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-DeviceBridge.ps1
  Example: pwsh -NoProfile -File .\tests\Test-DeviceBridge.ps1
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\andon-device-bridge.ps1')

# The log and the state file are in a temporary folder (the real %LOCALAPPDATA%\andon\device is not touched)
$work = Join-Path ([IO.Path]::GetTempPath()) ('andon-bridge-test-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$script:LogPath = Join-Path $work 'bridge.log'
$script:StatePath = Join-Path $work 'state.json'
$utf8 = New-Object System.Text.UTF8Encoding($false)
function Get-Log { if (Test-Path -LiteralPath $script:LogPath) { [IO.File]::ReadAllText($script:LogPath, [Text.Encoding]::UTF8) } else { '' } }
function Get-SentLine { param($Fake) @((($Fake.Sent -join '') -split "`n") | Where-Object { $_ }) }
function Reset-Stop { $script:StopReason = ''; $script:StopEvent = $null; $script:Parent = $null }

$script:failed = 0
function Assert-Equal {
    param($Actual, $Expected, [string]$Name)
    if ($Actual -eq $Expected) { Write-Host "[OK]   $Name" }
    else { Write-Host "[FAIL] $Name : '$Actual' (期待 '$Expected')"; $script:failed++ }
}

function Assert-True {
    param($Condition, [string]$Name)
    Assert-Equal ([bool]$Condition) $true $Name
}

function New-FakeSerial {
    <# A fake port that has only Send-Line and ReadExisting. Each call of ReadExisting returns the next one of Replies #>
    param([string[]]$Replies = @())
    $fake = New-Object PSObject -Property @{
        Encoding = [Text.Encoding]::UTF8; NewLine = "`n"
        Sent = New-Object System.Collections.Generic.List[string]
        Replies = [System.Collections.Generic.Queue[string]]::new([string[]]$Replies)
    }
    $fake | Add-Member ScriptMethod Write { param($bytes, $offset, $count) $this.Sent.Add([Text.Encoding]::UTF8.GetString($bytes, $offset, $count)) }
    $fake | Add-Member ScriptMethod ReadExisting { if ($this.Replies.Count) { $this.Replies.Dequeue() } else { '' } }
    return $fake
}

# Finding the line in which a device identifies itself
Assert-Equal (Get-HelloDevice '{"t":"hello","device":"cores3","proto":1}') 'cores3' '名乗りの行'
Assert-Equal (Get-HelloDevice "uiflow V2.5.5`r`nWiFi initialized`r`n{`"t`":`"hello`",`"device`":`"cores3`"}`r`n") 'cores3' '起動の表示のあとの名乗り'
Assert-Equal (Get-HelloDevice '{"t":"who"}') $null '問いの行は名乗りではない'
Assert-Equal (Get-HelloDevice '{"t":"state","device":"cores3"}') $null '名乗りでない行の device は見ない'
Assert-Equal (Get-HelloDevice '{"t":"hello","device":"cores3"') $null '途中までの行'
Assert-Equal (Get-HelloDevice '{"t":"hello"}') $null '名前が無い'
Assert-Equal (Get-HelloDevice '{"t":"hello","device":"a b"}') $null '名前に空白'
Assert-Equal (Get-HelloDevice '{"t":"hello","device":"-x"}') $null '名前の先頭が記号'
Assert-Equal (Get-HelloDevice ('{"t":"hello","device":"' + ('a' * 33) + '"}')) $null '名前が 33 文字'
Assert-Equal (Get-HelloDevice '{"t":"hello","device":5}') $null '名前が文字列でない'
Assert-Equal (Get-HelloDevice '') $null '空'

# Waiting for a device to identify itself (with a small StepMs, to go fast)
$fake = New-FakeSerial @('', '', '{"t":"hel', 'lo","device":"cores3"}' + "`n")
Assert-Equal (Wait-DeviceHello $fake -TimeoutMs 2000 -StepMs 1) 'cores3' '分かれて届いた名乗り'
Assert-Equal ($fake.Sent -join '') ('{"t":"who"}' + "`n") '最初に問いを 1 回送る'

$fake = New-FakeSerial @()
Assert-Equal (Wait-DeviceHello $fake -TimeoutMs 2500 -StepMs 100) $null '答えなければ諦める'
Assert-Equal ([regex]::Matches(($fake.Sent -join ''), '"who"').Count) 3 '1 秒ごとに問い直す（2.5 秒で 3 回）'

# A device that is still booting: even if writing the question times out, it is asked again while waiting
function New-FailingSerial {
    <# A fake port that throws Exception for the first FailCount writes, and identifies itself at the questions after that #>
    param([int]$FailCount, [Exception]$Exception)
    $fake = New-FakeSerial @()
    $fake | Add-Member NoteProperty FailLeft $FailCount
    $fake | Add-Member NoteProperty Failure $Exception
    $fake | Add-Member ScriptMethod Write -Force {
        param($bytes, $offset, $count)
        if ($this.FailLeft -gt 0) { $this.FailLeft--; throw $this.Failure }
        $this.Sent.Add([Text.Encoding]::UTF8.GetString($bytes, $offset, $count))
        $this.Replies.Enqueue('{"t":"hello","device":"cores3"}' + "`n")
    }
    return $fake
}
$fake = New-FailingSerial 1 (New-Object System.TimeoutException 'write timeout')
Assert-Equal (Wait-DeviceHello $fake -TimeoutMs 3000 -StepMs 10) 'cores3' '問いの書き込みが時間切れになっても、問い直して名乗りを受ける'
$fake = New-FailingSerial 99 (New-Object System.TimeoutException 'write timeout')
Assert-Equal (Wait-DeviceHello $fake -TimeoutMs 300 -StepMs 10) $null '書き込みがずっと時間切れなら、答えがないのと同じに諦める'
$fake = New-FailingSerial 99 (New-Object System.IO.IOException 'device removed')
$threw = ''
try { $null = Wait-DeviceHello $fake -TimeoutMs 300 -StepMs 10 } catch { $threw = $_.Exception.GetBaseException().Message }
Assert-Equal $threw 'device removed' 'ほかの失敗（USB が切れたなど）は、例外のまま返す'

# When to try a port again that did not identify itself or could not be opened (Rejected is the time when it may be tried again)
$rejected = @{ 'COM6' = 310.0 }
Assert-Equal ((Select-PortToTry @('COM6', 'COM7') $rejected @('COM6', 'COM7') 20) -join ',') 'COM7' '断ったポートは、挿さっているあいだ開かない'
Assert-Equal ((Select-PortToTry @('COM6') $rejected @('COM6') 309) -join ',') '' '時刻になるまでは開かない'
Assert-Equal ((Select-PortToTry @('COM6') $rejected @('COM6') 310) -join ',') 'COM6' '時刻になったら試し直す'
Assert-Equal ((Select-PortToTry @('COM6') $rejected @() 20).Count) 0 '外れているあいだは試さない（-Port で指定したポートが無いときも）'
Assert-Equal $rejected.ContainsKey('COM6') $false '外れたポートは、断った記録を消す'
Assert-Equal ((Select-PortToTry @('COM6') $rejected @('COM6') 21) -join ',') 'COM6' '挿し直したら、すぐ試す'
Assert-Equal ((Select-PortToTry @('') @{} @('COM6') 0) -join ',') '' '空の名前は試さない'

# Reading state.json
$dir = Join-Path $work 'read'
[void][IO.Directory]::CreateDirectory($dir)
try {
    $path = Join-Path $dir 'state.json'
    Assert-Equal (Read-DeviceState $path).Status 'missing' '無いファイル'
    $cases = @(
        @('{"now":1,"rows":[{"name":"日本語"}]}', 'ok', '読める状態'),
        @("{`"now`":1}`r`n", 'ok', '末尾の改行は落として送る'),
        @('{"now":1', 'invalid', '途中で切れた JSON'),
        @('[1]', 'invalid', 'オブジェクトでない（配列）'),
        @('123', 'invalid', 'オブジェクトでない（数）'),
        @('"x"', 'invalid', 'オブジェクトでない（文字列）'),
        @("{`"name`":`"a`nb`"}", 'invalid', '生の改行（行が分かれる）'),
        @("{`"name`":`"a$([char]3)b`"}", 'invalid', '生の 0x03（端末が止まる）'),
        @('', 'invalid', '空')
    )
    foreach ($c in $cases) {
        [IO.File]::WriteAllText($path, $c[0], $utf8)
        Assert-Equal (Read-DeviceState $path).Status $c[1] $c[2]
    }
    [IO.File]::WriteAllText($path, "{`"now`":1}`r`n", $utf8)
    Assert-Equal (Read-DeviceState $path).Json '{"now":1}' '送る中身から改行を落とす'
    [IO.File]::WriteAllText($path, ('{"name":"' + ('あ' * 5500) + '"}'), $utf8)
    Assert-Equal (Read-DeviceState $path).Status 'toolarge' '端末の 1 行の上限を超える'
    # Skips this round while andon is replacing it (it cannot be opened)
    [IO.File]::WriteAllText($path, '{"now":1}', $utf8)
    $lock = [IO.File]::Open($path, 'Open', 'ReadWrite', 'None')
    try { Assert-Equal (Read-DeviceState $path).Status 'busy' 'ほかが開いていて読めない' }
    finally { $lock.Dispose() }
}
finally {
    Remove-Item -LiteralPath $dir -Recurse -Force
}

# Whether to send the state
Assert-Equal (Test-StateDue '{"name":"Fix UI"}' '{"name":"fix ui"}' 1) $true '大文字と小文字だけの違いも送る'
Assert-Equal (Test-StateDue '{"a":1}' '{"a":1}' 29.9) $false '同じ中身は、30 秒たつまで送らない'
Assert-Equal (Test-StateDue '{"a":1}' '{"a":1}' 30) $true '30 秒たったら送り直す'
Assert-Equal (Test-StateDue '{"a":1}' '' 0) $true '繋ぎ直したあと（前に送ったものが空）は送る'

# Whether to look with WMI again
Assert-Equal (Test-PortScanDue @('COM3', 'COM6') @('COM6', 'COM3') 10) $false 'ポートの一覧が同じなら、探し直さない（並びは問わない）'
Assert-Equal (Test-PortScanDue @('COM3', 'COM6') @('COM3') 1) $true 'ポートが増えたら、すぐ探し直す'
Assert-Equal (Test-PortScanDue @('COM3') @('COM3', 'COM6') 1) $true 'ポートが減っても、すぐ探し直す'
Assert-Equal (Test-PortScanDue @('COM3') @('COM3') 60) $true '同じでも、60 秒たったら探し直す'
Assert-Equal (Test-PortScanDue @() @() 1) $false 'ポートが無いままなら、探し直さない'

# The signal to stop, and the end of andon
Reset-Stop
$sw = [Diagnostics.Stopwatch]::StartNew()
Assert-Equal (Wait-Bridge 300) $false '止めるものが無ければ、待ち切る'
Assert-True ($sw.ElapsedMilliseconds -ge 250) '待ち切るまで、ほぼ指定の時間がかかる'
$script:StopEvent = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::ManualReset)
$script:StopEvent.Set() | Out-Null
$sw.Restart()
Assert-Equal (Wait-Bridge 5000) $true '止める合図を受けたら、待つのをやめる'
Assert-True ($sw.ElapsedMilliseconds -lt 1000) '止める合図からすぐ戻る'
Assert-Equal $script:StopReason 'told to stop' '止めた理由を残す'
Assert-Equal (Test-BridgeStop) $true '一度止めると決めたら、そのまま'
$script:StopEvent.Dispose()
Reset-Stop
# The signal is set during the wait (with a mark that is set after 0.3 seconds. No other thread or process is used)
$cts = New-Object System.Threading.CancellationTokenSource
$cts.CancelAfter(300)
$script:StopEvent = $cts.Token.WaitHandle
$sw.Restart()
Assert-Equal (Wait-Bridge 5000) $true '待っている最中に止める合図が立ったら、待つのをやめる'
Assert-True ($sw.ElapsedMilliseconds -lt 2000) '待っている最中の合図で、すぐ戻る'
$cts.Dispose()
Reset-Stop
$script:Parent = [pscustomobject]@{ HasExited = $true }
Assert-Equal (Wait-Bridge 5000) $true 'andon が終了していたら、待たない'
Assert-Equal $script:StopReason 'andon has exited' 'andon の終了を理由に残す'
Reset-Stop
$script:Parent = [pscustomobject]@{ HasExited = $false }
Assert-Equal (Test-BridgeStop) $false 'andon が動いていれば、止めない'
Reset-Stop

# The signal to stop also works while waiting for a device to identify itself
$cts = New-Object System.Threading.CancellationTokenSource
$cts.CancelAfter(300)
$script:StopEvent = $cts.Token.WaitHandle
$fake = New-FakeSerial @()
$sw.Restart()
Assert-Equal (Wait-DeviceHello $fake -TimeoutMs 8000) $null '名乗りを待つあいだに止める合図を受けたら、諦める'
Assert-True ($sw.ElapsedMilliseconds -lt 2000) '名乗りの待ち（8 秒）を待たずに戻る'
$cts.Dispose()
Reset-Stop

# Connecting (Open is replaced with something that returns a fake port)
$savedHello = $script:HelloTimeoutMs
$script:HelloTimeoutMs = 300
$opened = New-Object System.Collections.Generic.List[string]
$answers = { param($Name) $opened.Add($Name); New-FakeSerial @('{"t":"hello","device":"cores3"}' + "`n") }
$silent = { param($Name) $opened.Add($Name); New-FakeSerial @() }
$broken = { param($Name) $opened.Add($Name); throw 'access denied' }
$rejected = @{}
$got = Connect-BridgeDevice @('COM6') $rejected @('COM6') 100 -Open $answers
Assert-True ($null -ne $got) '名乗った端末のポートを返す'
Assert-True ((Get-Log) -match 'Connected: COM6 \(cores3\)') '繋いだことと端末の名前をログに書く'
$got = Connect-BridgeDevice @('COM7') $rejected @('COM7') 100 -Open $silent
Assert-Equal $got $null '名乗らなければ返さない'
Assert-Equal $rejected['COM7'] 400.0 '名乗らなかったポートは、5 分は試さない'
Assert-Equal ([regex]::Matches((Get-Log), 'did not identify itself: COM7').Count) 1 '名乗らなかったことをログに書く'
$opened.Clear()
$null = Connect-BridgeDevice @('COM7') $rejected @('COM7') 200 -Open $silent
Assert-Equal $opened.Count 0 '5 分のあいだは開かない'
$null = Connect-BridgeDevice @('COM7') $rejected @('COM7') 400 -Open $silent
Assert-Equal ([regex]::Matches((Get-Log), 'did not identify itself: COM7').Count) 1 '5 分後に試し直して、また名乗らなくても、ログは増やさない'
$null = Connect-BridgeDevice @('COM8') $rejected @('COM8') 100 -Open $broken
Assert-Equal $rejected['COM8'] 115.0 '開けなかったポートは、15 秒で試し直す'
Assert-True ((Get-Log) -match 'Cannot open: COM8') '開けなかったことをログに書く'
$cutOff = { param($Name) New-FailingSerial 99 (New-Object System.IO.IOException 'device removed') }
Assert-Equal (Connect-BridgeDevice @('COM10') $rejected @('COM10') 100 -Open $cutOff) $null '名乗りを待つあいだに USB が切れたら、返さない'
Assert-Equal $rejected['COM10'] 115.0 '名乗りを待つあいだの失敗は、名乗らないのとは分けて、15 秒で試し直す'
Assert-True ((Get-Log) -match 'Failed while waiting for the device to identify itself: COM10 device removed') '失敗の理由をログに書く'
Assert-True ((Get-Log) -notmatch 'did not identify itself: COM10') '失敗を、名乗らなかったことにしない'
$opened.Clear()
$script:StopReason = 'told to stop'
Assert-Equal (Connect-BridgeDevice @('COM9') @{} @('COM9') 0 -Open $answers) $null '止めると決めたあとは、繋がない'
Assert-Equal $opened.Count 0 '止めると決めたあとは、ポートを開かない'
Reset-Stop
$script:HelloTimeoutMs = $savedHello

# What one round sends
function Write-State { param([string]$Text) [IO.File]::WriteAllText($script:StatePath, $Text, $utf8) }
$fake = New-FakeSerial @()
$ctx = New-BridgeContext
Write-State '{"now":1,"rows":[{"name":"fix ui"}]}'
Invoke-BridgeTick $fake $ctx $script:StatePath 0
$lines = @(Get-SentLine $fake)
Assert-Equal $lines.Count 2 '繋いだら、ハートビートと状態を送る'
Assert-True ($lines[0] -cmatch '\A\{"t":"hb","now":\d{10}\}\z') '先にハートビート（時刻は UTC の Unix 秒）'
Assert-Equal $lines[1] '{"t":"state","state":{"now":1,"rows":[{"name":"fix ui"}]}}' '次に状態'
$fake.Sent.Clear()
Invoke-BridgeTick $fake $ctx $script:StatePath 0.5
Assert-Equal $fake.Sent.Count 0 '変わらなければ、すぐには何も送らない'
Invoke-BridgeTick $fake $ctx $script:StatePath 2.1
$lines = @(Get-SentLine $fake)
Assert-Equal "$($lines.Count)|$($lines[0] -cmatch '"t":"hb"')" '1|True' '2 秒たったら、ハートビートだけ送る'
$fake.Sent.Clear()
Write-State '{"now":1,"rows":[{"name":"Fix UI"}]}'
Invoke-BridgeTick $fake $ctx $script:StatePath 2.5
Assert-Equal ((Get-SentLine $fake) -join '') '{"t":"state","state":{"now":1,"rows":[{"name":"Fix UI"}]}}' '大文字と小文字だけ変わっても送る'
$fake.Sent.Clear()
Invoke-BridgeTick $fake $ctx $script:StatePath 32.5
Assert-Equal (@(Get-SentLine $fake | Where-Object { $_ -cmatch '"t":"state"' }).Count) 1 '変わらなくても、30 秒たったら送り直す'
$fake.Sent.Clear()
$lock = [IO.File]::Open($script:StatePath, 'Open', 'ReadWrite', 'None')
try { Invoke-BridgeTick $fake $ctx $script:StatePath 35 }
finally { $lock.Dispose() }
$lines = @(Get-SentLine $fake)
Assert-Equal "$($lines.Count)|$($lines[0] -cmatch '"t":"hb"')" '1|True' 'andon が置き換えている途中で読めなくても、ハートビートは続ける（繋ぎ直さない）'
$fake.Sent.Clear()
Write-State '{"now":1,"rows":[{"name":"secret-session"'
Invoke-BridgeTick $fake $ctx $script:StatePath 40
Assert-Equal $fake.Sent.Count 0 '形が違えば、ハートビートも送らない（端末は接続待ちになる）'
Assert-True ((Get-Log) -match 'Not sending, because state.json has an unexpected form') '形が違うことをログに書く'
Assert-True ((Get-Log) -notmatch 'secret-session') 'ログに state.json の中身を書かない'
Invoke-BridgeTick $fake $ctx $script:StatePath 45
Assert-Equal ([regex]::Matches((Get-Log), 'state.json has an unexpected form').Count) 1 '同じ誤りは、ログに 1 回だけ書く'
Remove-Item -LiteralPath $script:StatePath
Invoke-BridgeTick $fake $ctx $script:StatePath 50
Assert-Equal "$($fake.Sent.Count)|$($ctx.StateOk)" '0|False' 'state.json が無ければ、何も送らない'
Write-State '{"now":2}'
Invoke-BridgeTick $fake $ctx $script:StatePath 51
Assert-Equal (Get-SentLine $fake).Count 2 'state.json が戻ったら、ハートビートと状態を送る'

Remove-Item -LiteralPath $work -Recurse -Force

if ($script:failed) { Write-Host "Failed: $script:failed"; exit 1 }
Write-Host 'Failed: 0'
