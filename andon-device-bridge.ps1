<#
.SYNOPSIS
The bridge for andon's external devices. Reads state.json and sends it to a device (such as a CoreS3) over USB serial.

.DESCRIPTION
Sends the state that andon wrote to %LOCALAPPDATA%\andon\device\state.json to a COM port, as JSON separated by newlines.
Also sends a heartbeat every 2 seconds. Does not use the network.
Before sending, it asks the device to identify itself with {"t":"who"}, and sends only to a device that answers
{"t":"hello","device":"<name>"} (devices/protocol.md), so that the names and folders of the sessions do not reach an ESP32 board
that is plugged in for another purpose.
When the USB cable is unplugged, sending stops. After it is plugged in again, the bridge looks for the port and goes on.
While there is no state.json (the option in andon is off, or andon has exited), or while it has an unexpected form, nothing is sent
(after 6 seconds, the device shows that it is waiting for a connection). The state is sent when it changes, and again every 30 seconds.

andon runs this bridge with -ParentPid while "Show on a USB device" is checked in its tray menu.
The bridge exits when andon exits (or crashes), and when it is told to stop (a named event).
If another bridge is running and has not exited after 10 seconds, it exits with code 2.

.PARAMETER Port
The COM port to use (for example, COM5). Without it, the bridge looks for a USB device by Espressif (VID_303A).
Even with it, nothing is sent to a device that does not identify itself.

.PARAMETER PollMs
How often to look for changes in state.json, in milliseconds.

.PARAMETER ParentPid
The ID of andon's process. The bridge exits when this process ends. 0 to ignore it (when started by hand).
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
# The mutex that prevents a second bridge, and the event that andon sets to stop this one. Both exist only within the same logon session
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

# How long to wait for a device to identify itself (a device that is still booting misses the first question, so ask again every second)
$script:HelloTimeoutMs = 8000
# A port that did not identify itself is not opened again until it is gone from USB (from the list of ports), so that the bridge does not
# compete for the port when someone uses an ESP32 board for another purpose with esptool or mpremote. The port disappears for a moment when
# the board is plugged in again or powered on again, so a device gets another try soon. In case that was missed (for example, if it was turned down earlier), try once in this many seconds
$script:RetrySilentSeconds = 300
# A port that could not be opened (another program uses it, or it was just plugged in) is not the same as one that did not identify itself. Try it again sooner
$script:RetryOpenFailedSeconds = 15
# How often to send the state again even if it did not change, so that a device recovers after it missed a line or restarted on its own
$script:ResendSeconds = 30
# The longest line that a device accepts (devices/protocol.md)
$script:MaxLineBytes = 16384
# How often to look for Espressif devices with WMI. When the list of COM ports changes, look at once (WMI takes about 0.5 seconds each time)
$script:PortScanSeconds = 60

# What decides whether to stop. The main flow fills these in (the tests do not)
$script:StopEvent = $null    # The named event that andon sets to stop the bridge
$script:Parent = $null       # andon's process (for HasExited)
$script:StopReason = ''      # Why the bridge decided to stop (empty while it goes on)

function Test-BridgeStop {
    <# $true if it is time to stop. Keeps the reason in $script:StopReason #>
    if ($script:StopReason) { return $true }
    if ($script:StopEvent -and $script:StopEvent.WaitOne(0)) { $script:StopReason = 'told to stop'; return $true }
    if ($script:Parent -and $script:Parent.HasExited) { $script:StopReason = 'andon has exited'; return $true }
    return $false
}

function Wait-Bridge {
    <# Waits for Milliseconds, and checks every 0.25 seconds whether it was told to stop or andon has exited. Returns $true if it is time to stop #>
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
    <# Returns the ports to try. Rejected maps a port to the time (in seconds, on the same clock as Now) when it may be tried again.
       Ports that are gone now (not in Present) are removed from Rejected and are not tried #>
    param([string[]]$Candidates, [hashtable]$Rejected, [string[]]$Present, [double]$Now)
    foreach ($key in @($Rejected.Keys)) {
        if ($Present -notcontains $key) { $Rejected.Remove($key) }
    }
    return @($Candidates | Where-Object {
        $_ -and ($Present -contains $_) -and -not ($Rejected.ContainsKey($_) -and $Now -lt $Rejected[$_])
    })
}

function Test-PortScanDue {
    <# Whether to look with WMI again: at once if the list of COM ports (only the names, which is cheap) differs from the last look, otherwise every ScanSeconds #>
    param([string[]]$Present, [string[]]$LastPresent, [double]$SinceScan, [double]$ScanSeconds = $script:PortScanSeconds)
    $now = (@($Present) | Sort-Object) -join ','
    $last = (@($LastPresent) | Sort-Object) -join ','
    return ($now -cne $last) -or ($SinceScan -ge $ScanSeconds)
}

function Read-DeviceState {
    <# Reads state.json and checks whether it may be sent. Returns @{ Status; Json; Bytes }.
       Status: ok (may be sent), missing (no file), busy (cannot be read, for example while andon replaces it; skip this time),
       invalid (not a JSON object, or it has raw control characters), toolarge (longer than a line that a device accepts).
       A raw newline would split the line, and a raw 0x03 would stop MicroPython on the device (Ctrl+C), so these are not sent #>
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
    # The line is {"t":"state","state":<contents>} and a newline
    if ($bytes + 23 -gt $script:MaxLineBytes) { return @{ Status = 'toolarge'; Bytes = $bytes } }
    return @{ Status = 'ok'; Json = $json; Bytes = $bytes }
}

function Test-StateDue {
    <# Whether to send the state: when it changed (also if only the case changed), and when ResendSeconds have passed since the last time #>
    param([string]$Json, [string]$LastSent, [double]$SinceSentSeconds, [double]$ResendSeconds = $script:ResendSeconds)
    return ($Json -cne $LastSent) -or ($SinceSentSeconds -ge $ResendSeconds)
}

function Find-DevicePort {
    <# Returns all COM ports of USB serial devices by Espressif (ESP32), or nothing #>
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
    <# Looks for the line in which a device identifies itself in the text that arrived (any number of lines), and returns the name of the device, or $null.
       The line is {"t":"hello","device":"<name>"}. Skips lines that are not JSON (such as boot messages) and incomplete lines #>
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
    <# Asks the device on an open port to identify itself, and returns its name, or $null if it does not answer within TimeoutMs (or if it is time to stop).
       A timeout while writing counts as no answer, and the question is repeated (a device that is still booting can appear on USB before it accepts data).
       Other failures, such as a lost USB connection, are thrown #>
    param($Serial, [int]$TimeoutMs = $script:HelloTimeoutMs, [int]$StepMs = 100)
    $received = ''
    $clock = [Diagnostics.Stopwatch]::StartNew()   # Writing can block until it times out, so measure the elapsed time instead of counting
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
    <# Sends one line. The USB serial input of the CoreS3 holds only about 256 bytes, so a state (hundreds of bytes) sent at once would
       overflow while the device draws the screen, and the line would break.
       Sends 32 bytes at a time, 20 milliseconds apart #>
    param($Serial, [string]$Line)
    $bytes = $Serial.Encoding.GetBytes($Line + $Serial.NewLine)
    for ($i = 0; $i -lt $bytes.Length; $i += 32) {
        $Serial.Write($bytes, $i, [Math]::Min(32, $bytes.Length - $i))
        if ($i + 32 -lt $bytes.Length) { Start-Sleep -Milliseconds 20 }
    }
}

function Connect-BridgeDevice {
    <# Opens the ports in Candidates that may be tried, one after another, and returns the port of a device that identified itself, or $null.
       Updates Rejected (port -> when it may be tried again): RetrySilentSeconds if it did not identify itself, RetryOpenFailedSeconds if it could
       not be opened or failed while waiting. Logs only the first time that a port is turned down. The tests replace Open #>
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
        if (Test-BridgeStop) { return $null }   # Told to stop while waiting. This does not count as turning the port down
        if ($failure) {
            # The USB connection was lost, or similar. The device did not refuse to identify itself, so try again sooner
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
    <# Remembers the state that was sent. Made again after reconnecting, so that a heartbeat and the current state are sent at once #>
    return @{ LastSent = ''; LastSentAt = -1e9; LastHeartbeat = -1e9; StateOk = $false; LastProblem = '' }
}

function Invoke-BridgeTick {
    <# One round: discards what arrived from the device, reads state.json, and sends a heartbeat and the state if they are due.
       Only while there is a state that may be sent: first the heartbeat, then the state. Without one, nothing is sent, and after
       6 seconds the device shows that it is waiting for a connection. Failures of the port are thrown (the caller closes it and looks again) #>
    param($Serial, [hashtable]$Context, [string]$StatePath, [double]$Now)
    $null = $Serial.ReadExisting()
    $state = Read-DeviceState $StatePath
    switch ($state.Status) {
        'ok' { $Context.StateOk = $true; $Context.LastProblem = '' }
        'busy' { }   # Skip this round, and keep the previous result
        'missing' { $Context.StateOk = $false; $Context.LastSent = ''; $Context.LastProblem = '' }
        default {
            # An unexpected form, or too large. The contents include the names and folders of the sessions, so they are not logged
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

# When the tests dot-source this file, stop here (functions only)
if ($MyInvocation.InvocationName -eq '.') { return }

# Prevent a second bridge. When andon restarts or is updated, wait a little for the previous bridge to exit
$mutex = New-Object System.Threading.Mutex($false, $script:MutexName)
try { $owned = $mutex.WaitOne(10000) }
catch [System.Threading.AbandonedMutexException] { $owned = $true }   # The previous bridge was killed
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
# The signal to stop: andon opens the event with this name and sets it. Clear a signal that is left from before.
# The event stays set (one that resets when it is seen could be lost if it is seen and discarded somewhere, and the bridge would not stop).
# It is cleared here after the previous bridge has seen it and released the mutex, so this does not change how the previous bridge stops
$script:StopEvent = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::ManualReset, $script:StopEventName)
[void]$script:StopEvent.Reset()

Write-BridgeLog 'Started'
# Measure intervals by elapsed time, not by the clock of the PC (which can go back for daylight saving time or a correction)
$clock = [Diagnostics.Stopwatch]::StartNew()
$serial = $null
$context = New-BridgeContext
$rejected = @{}        # Port that did not identify itself or could not be opened -> when it may be tried again (in seconds of $clock)
$candidates = @()      # The Espressif ports found with WMI
$lastPresent = $null   # The list of COM ports when WMI was last used
$lastScan = -1e9

try {
    while (-not (Test-BridgeStop)) {
        try {
            # If not connected, look for a port, open it, and connect only to a device that identifies itself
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
                # When a device restarts, its port is gone from the list for about 1.5 seconds. Look often enough not to miss that, so that a port that was turned down gets another try
                if (-not $serial) { [void](Wait-Bridge 1000); continue }
                $context = New-BridgeContext
            }
            Invoke-BridgeTick $serial $context $script:StatePath $clock.Elapsed.TotalSeconds
        }
        catch {
            # Only failures of the port (such as an unplugged cable) get here. Close it and look again
            Write-BridgeLog ('Failed to send: ' + $_.Exception.Message)
            Close-DevicePort $serial
            $serial = $null
            $lastPresent = $null   # If it was unplugged, the list of ports changes. Look again at once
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
