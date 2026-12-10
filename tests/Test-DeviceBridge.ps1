<#
デバイス表示のブリッジ（andon-device-bridge.ps1）の関数のテスト（COM ポートは使わない）。tests/Test-Andon.ps1 から呼ぶ。Windows PowerShell 5.1 と PowerShell 7 の両方で動かす。
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-DeviceBridge.ps1
  pwsh -NoProfile -File .\tests\Test-DeviceBridge.ps1
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\andon-device-bridge.ps1')

$script:failed = 0
function Assert-Equal {
    param($Actual, $Expected, [string]$Name)
    if ($Actual -eq $Expected) { Write-Host "[OK]   $Name" }
    else { Write-Host "[FAIL] $Name : '$Actual' (期待 '$Expected')"; $script:failed++ }
}

function New-FakeSerial {
    <# Send-Line と ReadExisting だけを持つ、偽のポート。Replies は、ReadExisting を呼ぶたびに 1 つずつ返す #>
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

# 名乗りの行を探す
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

# 名乗りを待つ（StepMs を小さくして速く回す）
$fake = New-FakeSerial @('', '', '{"t":"hel', 'lo","device":"cores3"}' + "`n")
Assert-Equal (Wait-DeviceHello $fake -TimeoutMs 2000 -StepMs 1) 'cores3' '分かれて届いた名乗り'
Assert-Equal ($fake.Sent -join '') ('{"t":"who"}' + "`n") '最初に問いを 1 回送る'

$fake = New-FakeSerial @()
Assert-Equal (Wait-DeviceHello $fake -TimeoutMs 2500 -StepMs 100) $null '答えなければ諦める'
Assert-Equal ([regex]::Matches(($fake.Sent -join ''), '"who"').Count) 3 '1 秒ごとに問い直す（2.5 秒で 3 回）'

# 名乗らなかった・開けなかったポートを、いつ試し直すか（Rejected は 試し直してよくなる時刻）
$rejected = @{ 'COM6' = 310.0 }
Assert-Equal ((Select-PortToTry @('COM6', 'COM7') $rejected @('COM6', 'COM7') 20) -join ',') 'COM7' '断ったポートは、挿さっているあいだ開かない'
Assert-Equal ((Select-PortToTry @('COM6') $rejected @('COM6') 309) -join ',') '' '時刻になるまでは開かない'
Assert-Equal ((Select-PortToTry @('COM6') $rejected @('COM6') 310) -join ',') 'COM6' '時刻になったら試し直す'
Assert-Equal ((Select-PortToTry @('COM6') $rejected @() 20).Count) 0 '外れているあいだは試さない（-Port で指定したポートが無いときも）'
Assert-Equal $rejected.ContainsKey('COM6') $false '外れたポートは、断った記録を消す'
Assert-Equal ((Select-PortToTry @('COM6') $rejected @('COM6') 21) -join ',') 'COM6' '挿し直したら、すぐ試す'
Assert-Equal ((Select-PortToTry @('') @{} @('COM6') 0) -join ',') '' '空の名前は試さない'

# state.json を読む
$dir = Join-Path ([IO.Path]::GetTempPath()) ('andon-bridge-test-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
try {
    $path = Join-Path $dir 'state.json'
    $utf8 = New-Object System.Text.UTF8Encoding($false)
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
    # andon が置き換えている途中（開けない）は、この回を飛ばす
    [IO.File]::WriteAllText($path, '{"now":1}', $utf8)
    $lock = [IO.File]::Open($path, 'Open', 'ReadWrite', 'None')
    try { Assert-Equal (Read-DeviceState $path).Status 'busy' 'ほかが開いていて読めない' }
    finally { $lock.Dispose() }
}
finally {
    Remove-Item -LiteralPath $dir -Recurse -Force
}

# 状態を送るか
Assert-Equal (Test-StateDue '{"name":"Fix UI"}' '{"name":"fix ui"}' 1) $true '大文字と小文字だけの違いも送る'
Assert-Equal (Test-StateDue '{"a":1}' '{"a":1}' 29.9) $false '同じ中身は、30 秒たつまで送らない'
Assert-Equal (Test-StateDue '{"a":1}' '{"a":1}' 30) $true '30 秒たったら送り直す'
Assert-Equal (Test-StateDue '{"a":1}' '' 0) $true '繋ぎ直したあと（前に送ったものが空）は送る'

if ($script:failed) { Write-Host "Failed: $script:failed"; exit 1 }
Write-Host 'Failed: 0'
