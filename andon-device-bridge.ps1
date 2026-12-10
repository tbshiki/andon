<#
.SYNOPSIS
andon のデバイス表示用ブリッジ。state.json を読み、USB シリアルで CoreS3 へ送る。

.DESCRIPTION
andon が %LOCALAPPDATA%\andon\device\state.json に書いた状態を、改行区切りの JSON で
COM ポートへ送る。2 秒ごとにハートビートも送る。ネットワークは使わない。
送る前に {"t":"who"} で名乗りを求め、{"t":"hello","device":"<名前>"} と答えた端末にだけ送る
（protocol.md）。ほかの目的で挿した ESP32 のボードに、セッションの名前やフォルダを送らないため。
USB を抜くと送信は止まり、繋ぎ直すとポートを探し直して再開する。
state.json が無いあいだ（andon の書き出しがオフ、または andon 終了後）と、形が違うあいだは何も送らない
（端末は 6 秒で接続待ちになる）。状態は、変わったときのほか、30 秒ごとにも送り直す。
すでに動いていれば、何もせずに終了コード 2 で終わる。

.PARAMETER Port
使う COM ポート（例: COM5）。省略すると Espressif の USB（VID_303A）から探す。
指定しても、名乗らない機器には送らない。

.PARAMETER PollMs
state.json の変化を見る間隔（ミリ秒）。
#>
[CmdletBinding()]
param(
    [string]$Port = '',
    [ValidateRange(100, 5000)]
    [int]$PollMs = 500
)

$ErrorActionPreference = 'Stop'

$script:StatePath = Join-Path $env:LOCALAPPDATA 'andon\device\state.json'
$script:LogPath = Join-Path $env:LOCALAPPDATA 'andon\device\bridge.log'

function Write-BridgeLog {
    param([string]$Text)
    try {
        $dir = [IO.Path]::GetDirectoryName($script:LogPath)
        [void][IO.Directory]::CreateDirectory($dir)
        $info = New-Object IO.FileInfo $script:LogPath
        if ($info.Exists -and $info.Length -gt 1048576) { [IO.File]::WriteAllText($script:LogPath, '') }
        $line = '{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Text
        [IO.File]::AppendAllText($script:LogPath, $line + "`r`n", [Text.Encoding]::UTF8)
    }
    catch { }
}

# 名乗りを待つ長さ（起動の途中の端末は最初の問いを取りこぼすので、そのあいだ 1 秒ごとに問い直す）
$script:HelloTimeoutMs = 8000
# 名乗らなかったポートは、USB から外れる（ポートの一覧から消える）まで開かない。ほかの目的の ESP32 のボードを
# esptool や mpremote で使うときに、ポートを取り合わないため。抜き差しや電源の入れ直しではポートが一度消えるので、
# 端末はすぐ試し直される。消えたのを見逃したとき（名乗る前に断ったときなど）のために、この秒数ごとに 1 回だけ試し直す
$script:RetrySilentSeconds = 300
# 開けなかったポート（ほかのプログラムが使っている、挿した直後など）は、名乗らなかったのとは分けて、早めに試し直す
$script:RetryOpenFailedSeconds = 15
# 状態が変わらなくても送り直す間隔。端末が状態の行を取りこぼしたり、端末だけが起動し直したりしても、戻るように
$script:ResendSeconds = 30
# 端末が受ける 1 行の上限（protocol.md）
$script:MaxLineBytes = 16384

function Select-PortToTry {
    <# 試すポートを返す。Rejected は ポート -> 試し直してよくなる時刻（秒。Now と同じ時計）。
       いまは無いポート（Present に無い）は、Rejected から消し、試すものからも除く #>
    param([string[]]$Candidates, [hashtable]$Rejected, [string[]]$Present, [double]$Now)
    foreach ($key in @($Rejected.Keys)) {
        if ($Present -notcontains $key) { $Rejected.Remove($key) }
    }
    return @($Candidates | Where-Object {
        $_ -and ($Present -contains $_) -and -not ($Rejected.ContainsKey($_) -and $Now -lt $Rejected[$_])
    })
}

function Read-DeviceState {
    <# state.json を読み、送ってよいかを確かめる。返すのは @{ Status; Json; Bytes }。
       Status: ok（送ってよい）、missing（無い）、busy（andon が置き換えている途中などで読めない。この回は飛ばす）、
       invalid（JSON のオブジェクトでない、または生の制御文字がある）、toolarge（端末の 1 行の上限を超える）。
       生の改行は行を分け、生の 0x03 は端末の MicroPython を止める（Ctrl+C）ので、送らない #>
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return @{ Status = 'missing' } }
    try { $json = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) }
    catch [IO.FileNotFoundException] { return @{ Status = 'missing' } }
    catch [IO.DirectoryNotFoundException] { return @{ Status = 'missing' } }
    catch { return @{ Status = 'busy' } }
    $json = $json.Trim()
    $bytes = [Text.Encoding]::UTF8.GetByteCount($json)
    if (-not $json -or $json -match '[\x00-\x1f]') { return @{ Status = 'invalid'; Bytes = $bytes } }
    try { $doc = ConvertFrom-Json -InputObject $json -ErrorAction Stop } catch { return @{ Status = 'invalid'; Bytes = $bytes } }
    if ($null -eq $doc -or $doc.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
        return @{ Status = 'invalid'; Bytes = $bytes }
    }
    # 送る行は {"t":"state","state":<中身>} と改行
    if ($bytes + 23 -gt $script:MaxLineBytes) { return @{ Status = 'toolarge'; Bytes = $bytes } }
    return @{ Status = 'ok'; Json = $json; Bytes = $bytes }
}

function Test-StateDue {
    <# 状態を送るか。中身が変わったとき（大文字と小文字だけの違いも）と、前に送ってから ResendSeconds たったとき #>
    param([string]$Json, [string]$LastSent, [double]$SinceSentSeconds, [double]$ResendSeconds = $script:ResendSeconds)
    return ($Json -cne $LastSent) -or ($SinceSentSeconds -ge $ResendSeconds)
}

function Find-DevicePort {
    <# Espressif（ESP32）の USB シリアルの COM ポートを、すべて返す。無ければ空 #>
    $ports = @()
    try {
        $devices = Get-CimInstance Win32_PnPEntity -ErrorAction Stop |
            Where-Object { $_.DeviceID -like 'USB\VID_303A*' -and $_.Name -match '\(COM(\d+)\)' }
        foreach ($d in $devices) {
            if ($d.Name -match '\(COM(\d+)\)') { $ports += ('COM' + $Matches[1]) }
        }
    }
    catch { }
    return $ports
}

function Get-HelloDevice {
    <# 端末から届いた文字（何行でもよい）から名乗りの行を探し、端末の名前を返す。無ければ $null。
       名乗りの行は {"t":"hello","device":"<名前>"}。JSON でない行（起動の表示など）と、途中までの行は飛ばす #>
    param([string]$Text)
    foreach ($line in ($Text -split "`r?`n")) {
        $t = $line.Trim()
        if (-not $t.StartsWith('{')) { continue }
        try { $doc = $t | ConvertFrom-Json -ErrorAction Stop } catch { continue }
        $name = $doc.device
        if ($doc.t -eq 'hello' -and $name -is [string] -and $name -match '^[A-Za-z0-9][A-Za-z0-9._-]{0,31}$') { return $name }
    }
    return $null
}

function Wait-DeviceHello {
    <# 開いたポートに名乗りを求め、答えた端末の名前を返す。TimeoutMs のあいだに答えなければ $null #>
    param($Serial, [int]$TimeoutMs = $script:HelloTimeoutMs, [int]$StepMs = 100)
    $received = ''
    $elapsed = 0
    $nextAsk = 0
    while ($elapsed -lt $TimeoutMs) {
        if ($elapsed -ge $nextAsk) {
            Send-Line $Serial '{"t":"who"}'
            $nextAsk = $elapsed + 1000
        }
        $received += $Serial.ReadExisting()
        $name = Get-HelloDevice $received
        if ($name) { return $name }
        if ($received.Length -gt 65536) { $received = $received.Substring($received.Length - 4096) }
        Start-Sleep -Milliseconds $StepMs
        $elapsed += $StepMs
    }
    return $null
}

function Open-DevicePort {
    param([string]$Name)
    $serial = New-Object System.IO.Ports.SerialPort $Name, 115200, 'None', 8, 'One'
    $serial.Encoding = [Text.Encoding]::UTF8
    $serial.NewLine = "`n"
    $serial.DtrEnable = $true
    $serial.RtsEnable = $false
    $serial.WriteTimeout = 2000
    $serial.Open()
    return $serial
}

function Send-Line {
    <# 1 行を送る。CoreS3 の USB シリアルの受け口は 256 バイトほどしか溜められないので、
       状態（数百バイト）を一度に送ると、画面を描いているあいだに溢れて、行が壊れる。
       32 バイトずつに分け、20 ミリ秒ずつ間を空けて送る #>
    param($Serial, [string]$Line)
    $bytes = $Serial.Encoding.GetBytes($Line + $Serial.NewLine)
    for ($i = 0; $i -lt $bytes.Length; $i += 32) {
        $Serial.Write($bytes, $i, [Math]::Min(32, $bytes.Length - $i))
        if ($i + 32 -lt $bytes.Length) { Start-Sleep -Milliseconds 20 }
    }
}

# テストからドットソースで読むときは、ここまで（関数だけを読む）
if ($MyInvocation.InvocationName -eq '.') { return }

# 二重起動を防ぐ
$mutex = New-Object System.Threading.Mutex($false, 'Local\andon-bridge')
try { $owned = $mutex.WaitOne(0) }
catch [System.Threading.AbandonedMutexException] { $owned = $true }   # 前のブリッジが強制終了された
if (-not $owned) {
    Write-Host 'andon-bridge はすでに動いています。'
    $mutex.Dispose()
    exit 2
}

Write-BridgeLog '起動'
# 間隔は PC の時計ではなく経過で測る（夏時間の切り替えや時計の手直しで、時刻が戻っても止まらないように）
$clock = [Diagnostics.Stopwatch]::StartNew()
$serial = $null
$lastSent = ''
$lastSentAt = -1e9
$lastHeartbeat = -1e9
$stateOk = $false
$lastProblem = ''
$rejected = @{}   # 名乗らなかった・開けなかったポート -> 試し直してよくなる時刻（$clock の秒）

try {
    while ($true) {
        try {
            # 繋がっていなければ、探して開き、名乗った端末にだけ繋ぐ
            if ($null -eq $serial -or -not $serial.IsOpen) {
                $serial = $null
                $candidates = @($Port)
                if (-not $Port) { $candidates = @(Find-DevicePort) }
                $present = @([System.IO.Ports.SerialPort]::GetPortNames())
                foreach ($name in (Select-PortToTry $candidates $rejected $present $clock.Elapsed.TotalSeconds)) {
                    $s = $null
                    $known = $rejected.ContainsKey($name)   # 前にも断った（ログは 1 回だけ書く）
                    try {
                        $s = Open-DevicePort $name
                    }
                    catch {
                        if (-not $known) { Write-BridgeLog ('開けない: ' + $name + ' ' + $_.Exception.Message) }
                        $rejected[$name] = $clock.Elapsed.TotalSeconds + $script:RetryOpenFailedSeconds
                        continue
                    }
                    $device = $null
                    try { $device = Wait-DeviceHello $s } catch { }
                    if ($device) {
                        $serial = $s
                        $rejected.Remove($name)
                        Write-BridgeLog ('接続: ' + $name + '（' + $device + '）')
                        break
                    }
                    if (-not $known) { Write-BridgeLog ('名乗らないので送らない: ' + $name) }
                    $rejected[$name] = $clock.Elapsed.TotalSeconds + $script:RetrySilentSeconds
                    try { $s.Close(); $s.Dispose() } catch { }
                }
                if (-not $serial) { Start-Sleep -Seconds 3; continue }
                # 繋ぎ直したら、ハートビート（時計）と今の状態をすぐ送る
                $lastSent = ''
                $lastHeartbeat = -1e9
            }

            # 端末から届いたもの（名乗りの残りなど）は読み捨てる
            $null = $serial.ReadExisting()

            $now = $clock.Elapsed.TotalSeconds
            $state = Read-DeviceState $script:StatePath
            switch ($state.Status) {
                'ok' { $stateOk = $true; $lastProblem = '' }
                'busy' { }   # この回は飛ばす。前の判断のまま
                'missing' { $stateOk = $false; $lastSent = ''; $lastProblem = '' }
                default {
                    # 形が違う・大きすぎる。中身はセッションの名前やフォルダを含むので、ログには書かない
                    $stateOk = $false
                    $lastSent = ''
                    $problem = $state.Status + ' ' + $state.Bytes
                    if ($problem -ne $lastProblem) {
                        if ($state.Status -eq 'toolarge') { Write-BridgeLog ('state.json が大きすぎるので送らない（' + $state.Bytes + ' バイト）') }
                        else { Write-BridgeLog ('state.json の形が違うので送らない（' + $state.Bytes + ' バイト）') }
                        $lastProblem = $problem
                    }
                }
            }

            # 送ってよい状態があるあいだだけ、ハートビートを先に、状態をそのあとに送る。
            # 無いあいだは何も送らず、端末は 6 秒で接続待ちになる
            if ($stateOk) {
                if ($now - $lastHeartbeat -ge 2) {
                    Send-Line $serial ('{"t":"hb","now":' + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + '}')
                    $lastHeartbeat = $now
                }
                if ($state.Status -eq 'ok' -and (Test-StateDue $state.Json $lastSent ($now - $lastSentAt))) {
                    Send-Line $serial ('{"t":"state","state":' + $state.Json + '}')
                    $lastSent = $state.Json
                    $lastSentAt = $now
                }
            }
        }
        catch {
            # ここに来るのはポートの操作の失敗（USB を抜いたなど）。閉じて、探し直す
            Write-BridgeLog ('送信で失敗: ' + $_.Exception.Message)
            try { if ($serial) { $serial.Close() } } catch { }
            try { if ($serial) { $serial.Dispose() } } catch { }
            $serial = $null
            Start-Sleep -Seconds 2
        }
        Start-Sleep -Milliseconds $PollMs
    }
}
finally {
    try { if ($serial) { $serial.Close() } } catch { }
    Write-BridgeLog '終了'
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
