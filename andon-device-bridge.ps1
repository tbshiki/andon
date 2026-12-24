<#
.SYNOPSIS
andon のデバイス表示のブリッジ。state.json を読み、USB シリアルで端末（CoreS3 など）へ送る。

.DESCRIPTION
andon が %LOCALAPPDATA%\andon\device\state.json に書いた状態を、改行区切りの JSON で
COM ポートへ送る。2 秒ごとにハートビートも送る。ネットワークは使わない。
送る前に {"t":"who"} で名乗りを求め、{"t":"hello","device":"<名前>"} と答えた端末にだけ送る
（devices/protocol.md）。ほかの目的で挿した ESP32 のボードに、セッションの名前やフォルダを送らないため。
USB を抜くと送信は止まり、繋ぎ直すとポートを探し直して再開する。
state.json が無いあいだ（andon の書き出しがオフ、または andon 終了後）と、形が違うあいだは何も送らない
（端末は 6 秒で接続待ちになる）。状態は、変わったときのほか、30 秒ごとにも送り直す。

andon は、トレイのメニューの「外部デバイスに表示する」がオンのあいだ、このブリッジを -ParentPid 付きで動かす。
ブリッジは、andon が終了したとき（落ちたときも）と、止める合図（名前付きのイベント）を受けたときに終了する。
ほかのブリッジが動いていれば、10 秒待っても終わらなければ、終了コード 2 で終わる。

.PARAMETER Port
使う COM ポート（例: COM5）。省略すると Espressif の USB（VID_303A）から探す。
指定しても、名乗らない機器には送らない。

.PARAMETER PollMs
state.json の変化を見る間隔（ミリ秒）。

.PARAMETER ParentPid
andon のプロセスの番号。このプロセスが終わったら、ブリッジも終了する。0 なら見ない（手で起動したとき）。
#>
[CmdletBinding()]
param(
    [string]$Port = '',
    [ValidateRange(100, 5000)]
    [int]$PollMs = 500,
    [int]$ParentPid = 0
)

$ErrorActionPreference = 'Stop'

$script:StatePath = Join-Path $env:LOCALAPPDATA 'andon\device\state.json'
$script:LogPath = Join-Path $env:LOCALAPPDATA 'andon\device\bridge.log'
# 二重起動を防ぐミューテックスと、andon が止めるときに送る合図。どちらも同じログオンのセッションの中だけ
$script:MutexName = 'Local\andon-bridge'
$script:StopEventName = 'Local\andon-device-bridge-stop'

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
# 端末が受ける 1 行の上限（devices/protocol.md）
$script:MaxLineBytes = 16384
# Espressif の機器を WMI で探し直す間隔。COM ポートの一覧が変わったときは、すぐ探す（WMI は 1 回 0.5 秒ほどかかる）
$script:PortScanSeconds = 60

# 止めるかの判断に使うもの。メインの流れで入れる（テストでは入れない）
$script:StopEvent = $null    # andon が止めるときに Set する、名前付きのイベント
$script:Parent = $null       # andon のプロセス（HasExited を見る）
$script:StopReason = ''      # 止めると決めた理由（空なら、まだ止めない）

function Test-BridgeStop {
    <# 止めるときなら $true。理由を $script:StopReason に残す #>
    if ($script:StopReason) { return $true }
    if ($script:StopEvent -and $script:StopEvent.WaitOne(0)) { $script:StopReason = 'told to stop'; return $true }
    if ($script:Parent -and $script:Parent.HasExited) { $script:StopReason = 'andon has exited'; return $true }
    return $false
}

function Wait-Bridge {
    <# Milliseconds だけ待つ。そのあいだも、止める合図と andon の終了を 0.25 秒ごとに見る。止めるなら $true を返す #>
    param([int]$Milliseconds)
    $left = $Milliseconds
    while ($true) {
        if (Test-BridgeStop) { return $true }
        if ($left -le 0) { return $false }
        $step = [Math]::Min(250, $left)
        if ($script:StopEvent) {
            if ($script:StopEvent.WaitOne($step)) { $script:StopReason = 'told to stop'; return $true }
        }
        else {
            Start-Sleep -Milliseconds $step
        }
        $left -= $step
    }
}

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

function Test-PortScanDue {
    <# WMI で探し直すか。COM ポートの一覧（名前だけ。安く取れる）が前に探したときと違えばすぐ、同じなら ScanSeconds ごと #>
    param([string[]]$Present, [string[]]$LastPresent, [double]$SinceScan, [double]$ScanSeconds = $script:PortScanSeconds)
    $now = (@($Present) | Sort-Object) -join ','
    $last = (@($LastPresent) | Sort-Object) -join ','
    return ($now -cne $last) -or ($SinceScan -ge $ScanSeconds)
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
        $devices = Get-CimInstance Win32_PnPEntity -Filter "DeviceID LIKE 'USB\\VID_303A%'" -OperationTimeoutSec 10 -ErrorAction Stop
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
        if ($doc.t -ceq 'hello' -and $name -is [string] -and $name -cmatch '\A[A-Za-z0-9][A-Za-z0-9._-]{0,31}\z') { return $name }
    }
    return $null
}

function Wait-DeviceHello {
    <# 開いたポートに名乗りを求め、答えた端末の名前を返す。TimeoutMs のあいだに答えなければ（止めるときも）$null。
       書き込みの時間切れは、答えがないのと同じに扱い、問い直す（起動の途中の端末は、USB に出てきても、まだ受け取らないことがある）。
       ほかの失敗（USB が切れたなど）は、例外のまま返す #>
    param($Serial, [int]$TimeoutMs = $script:HelloTimeoutMs, [int]$StepMs = 100)
    $received = ''
    $clock = [Diagnostics.Stopwatch]::StartNew()   # 書き込みが時間切れまで待つことがあるので、回数ではなく経過で測る
    $nextAsk = 0
    while ($clock.ElapsedMilliseconds -lt $TimeoutMs) {
        if ($clock.ElapsedMilliseconds -ge $nextAsk) {
            $nextAsk = $clock.ElapsedMilliseconds + 1000
            try { Send-Line $Serial '{"t":"who"}' }
            catch { if ($_.Exception.GetBaseException() -isnot [TimeoutException]) { throw } }
        }
        $received += $Serial.ReadExisting()
        $name = Get-HelloDevice $received
        if ($name) { return $name }
        if ($received.Length -gt 65536) { $received = $received.Substring($received.Length - 4096) }
        if (Wait-Bridge $StepMs) { return $null }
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

function Close-DevicePort {
    param($Serial)
    try { if ($Serial) { $Serial.Close() } } catch { }
    try { if ($Serial) { $Serial.Dispose() } } catch { }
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

function Connect-BridgeDevice {
    <# Candidates のうち試してよいポートを順に開き、名乗った端末のポートを返す。無ければ $null。
       Rejected（ポート -> 試し直してよくなる時刻）を更新する。名乗らなければ RetrySilentSeconds、
       開けないか、名乗りを待つあいだに失敗すれば RetryOpenFailedSeconds。ログは、断ったのが初めてのときだけ書く。Open はテストで差し替える #>
    param([string[]]$Candidates, [hashtable]$Rejected, [string[]]$Present, [double]$Now,
          [scriptblock]$Open = { param($Name) Open-DevicePort $Name })
    foreach ($name in (Select-PortToTry $Candidates $Rejected $Present $Now)) {
        if (Test-BridgeStop) { return $null }
        $known = $Rejected.ContainsKey($name)
        $s = $null
        try {
            $s = & $Open $name
        }
        catch {
            if (-not $known) { Write-BridgeLog ('Cannot open: ' + $name + ' ' + $_.Exception.Message) }
            $Rejected[$name] = $Now + $script:RetryOpenFailedSeconds
            continue
        }
        $device = $null
        $failure = ''
        try { $device = Wait-DeviceHello $s } catch { $failure = $_.Exception.GetBaseException().Message }
        if ($device) {
            $Rejected.Remove($name)
            Write-BridgeLog ('Connected: ' + $name + ' (' + $device + ')')
            return $s
        }
        Close-DevicePort $s
        if (Test-BridgeStop) { return $null }   # 待っているあいだに止めると決めた。断ったことにはしない
        if ($failure) {
            # USB が切れたなど。端末が名乗らないのとは違うので、早めに試し直す
            if (-not $known) { Write-BridgeLog ('Failed while waiting for the device to identify itself: ' + $name + ' ' + $failure) }
            $Rejected[$name] = $Now + $script:RetryOpenFailedSeconds
            continue
        }
        if (-not $known) { Write-BridgeLog ('Not sending, because the device did not identify itself: ' + $name) }
        $Rejected[$name] = $Now + $script:RetrySilentSeconds
    }
    return $null
}

function New-BridgeContext {
    <# 送った状態を覚えておくもの。繋ぎ直したら作り直す（ハートビートと今の状態を、すぐ送る） #>
    return @{ LastSent = ''; LastSentAt = -1e9; LastHeartbeat = -1e9; StateOk = $false; LastProblem = '' }
}

function Invoke-BridgeTick {
    <# 1 回分: 端末から届いたものを読み捨て、state.json を読み、要るならハートビートと状態を送る。
       送ってよい状態があるあいだだけ、ハートビートを先に、状態をそのあとに送る。無いあいだは何も送らず、
       端末は 6 秒で接続待ちになる。ポートの操作の失敗は例外のまま返す（呼ぶ側が閉じて探し直す） #>
    param($Serial, [hashtable]$Context, [string]$StatePath, [double]$Now)
    $null = $Serial.ReadExisting()
    $state = Read-DeviceState $StatePath
    switch ($state.Status) {
        'ok' { $Context.StateOk = $true; $Context.LastProblem = '' }
        'busy' { }   # この回は飛ばす。前の判断のまま
        'missing' { $Context.StateOk = $false; $Context.LastSent = ''; $Context.LastProblem = '' }
        default {
            # 形が違う・大きすぎる。中身はセッションの名前やフォルダを含むので、ログには書かない
            $Context.StateOk = $false
            $Context.LastSent = ''
            $problem = $state.Status + ' ' + $state.Bytes
            if ($problem -ne $Context.LastProblem) {
                if ($state.Status -eq 'toolarge') { Write-BridgeLog ('Not sending, because state.json is too large (' + $state.Bytes + ' bytes)') }
                else { Write-BridgeLog ('Not sending, because state.json has an unexpected form (' + $state.Bytes + ' bytes)') }
                $Context.LastProblem = $problem
            }
        }
    }
    if (-not $Context.StateOk) { return }
    if ($Now - $Context.LastHeartbeat -ge 2) {
        Send-Line $Serial ('{"t":"hb","now":' + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + '}')
        $Context.LastHeartbeat = $Now
    }
    if ($state.Status -eq 'ok' -and (Test-StateDue $state.Json $Context.LastSent ($Now - $Context.LastSentAt))) {
        Send-Line $Serial ('{"t":"state","state":' + $state.Json + '}')
        $Context.LastSent = $state.Json
        $Context.LastSentAt = $Now
    }
}

# テストからドットソースで読むときは、ここまで（関数だけを読む）
if ($MyInvocation.InvocationName -eq '.') { return }

# 二重起動を防ぐ。andon を起動し直したときやアップデートのときは、前のブリッジが終わるまで少し待つ
$mutex = New-Object System.Threading.Mutex($false, $script:MutexName)
try { $owned = $mutex.WaitOne(10000) }
catch [System.Threading.AbandonedMutexException] { $owned = $true }   # 前のブリッジが強制終了された
if (-not $owned) {
    Write-BridgeLog 'Exiting, because another bridge is running'
    Write-Host 'Another andon bridge is already running.'
    $mutex.Dispose()
    exit 2
}

if ($ParentPid -gt 0) {
    try { $script:Parent = [Diagnostics.Process]::GetProcessById($ParentPid) }
    catch {
        Write-BridgeLog ('Exiting, because andon (PID ' + $ParentPid + ') was not found')
        $mutex.ReleaseMutex()
        $mutex.Dispose()
        exit 3
    }
}
# 止める合図。andon は、この名前のイベントを開いて Set する。前の合図が残っていれば消す。
# 立てたら立ったままの形にする（一度見たら消える形だと、どこかで見て捨てたときに、止まらなくなる）。
# 前のブリッジが合図を見てミューテックスを放したあとに、ここで消すので、前のブリッジの止め方は変わらない
$script:StopEvent = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::ManualReset, $script:StopEventName)
[void]$script:StopEvent.Reset()

Write-BridgeLog 'Started'
# 間隔は PC の時計ではなく経過で測る（夏時間の切り替えや時計の手直しで、時刻が戻っても止まらないように）
$clock = [Diagnostics.Stopwatch]::StartNew()
$serial = $null
$context = New-BridgeContext
$rejected = @{}        # 名乗らなかった・開けなかったポート -> 試し直してよくなる時刻（$clock の秒）
$candidates = @()      # WMI で見つけた Espressif のポート
$lastPresent = $null   # 前に WMI で探したときの COM ポートの一覧
$lastScan = -1e9

try {
    while (-not (Test-BridgeStop)) {
        try {
            # 繋がっていなければ、探して開き、名乗った端末にだけ繋ぐ
            if ($null -eq $serial -or -not $serial.IsOpen) {
                Close-DevicePort $serial
                $serial = $null
                $present = @([System.IO.Ports.SerialPort]::GetPortNames())
                if ($Port) {
                    $candidates = @($Port)
                }
                elseif ($null -eq $lastPresent -or (Test-PortScanDue $present $lastPresent ($clock.Elapsed.TotalSeconds - $lastScan))) {
                    $candidates = @(Find-DevicePort)
                    $lastPresent = $present
                    $lastScan = $clock.Elapsed.TotalSeconds
                }
                $serial = Connect-BridgeDevice $candidates $rejected $present $clock.Elapsed.TotalSeconds
                # 端末を起動し直すと、ポートは 1.5 秒ほど一覧から消える。断ったポートを試し直せるよう、それを見逃さない間隔で見る
                if (-not $serial) { [void](Wait-Bridge 1000); continue }
                $context = New-BridgeContext
            }
            Invoke-BridgeTick $serial $context $script:StatePath $clock.Elapsed.TotalSeconds
        }
        catch {
            # ここに来るのはポートの操作の失敗（USB を抜いたなど）。閉じて、探し直す
            Write-BridgeLog ('Failed to send: ' + $_.Exception.Message)
            Close-DevicePort $serial
            $serial = $null
            $lastPresent = $null   # 抜いたなら一覧が変わる。すぐ探し直す
            [void](Wait-Bridge 2000)
        }
        [void](Wait-Bridge $PollMs)
    }
}
finally {
    Close-DevicePort $serial
    if ($script:StopReason) { Write-BridgeLog ('Exited (' + $script:StopReason + ')') } else { Write-BridgeLog 'Exited' }
    try { $script:StopEvent.Dispose() } catch { }
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
