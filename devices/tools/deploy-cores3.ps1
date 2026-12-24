<#
.SYNOPSIS
Copies the files of andon's display to a CoreS3 (UIFlow2) and restarts the CoreS3.

.DESCRIPTION
Calls mpremote (pip install mpremote) as python -m mpremote and copies these to /flash/: main.py, config.py, screen.py, ja_font.py,
andon_model.py (from devices/common/), ja16.bin, ja24.bin.
This does not work while andon's bridge has the same COM port open, so first uncheck "Show on a USB device" in andon's
tray menu.

.PARAMETER Port
The COM port of the CoreS3 (for example, COM5).

.PARAMETER Demo
Creates /flash/demo, which shows made-up rows. Without it, /flash/demo is deleted.

.PARAMETER SkipFonts
Does not copy the fonts (ja16.bin and ja24.bin, about 380 KB together). Makes it faster from the second time on.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^COM\d+$')]
    [string]$Port,
    [switch]$Demo,
    [switch]$SkipFonts
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot   # devices\
$device = Join-Path $root 'cores3'

$files = @(
    (Join-Path $device 'main.py'),
    (Join-Path $device 'config.py'),
    (Join-Path $device 'screen.py'),
    (Join-Path $device 'ja_font.py'),
    (Join-Path $root 'common\andon_model.py')
)
if (-not $SkipFonts) {
    $files += @((Join-Path $device 'fonts\ja16.bin'), (Join-Path $device 'fonts\ja24.bin'))
}

# mpremote installed with pip may not be on PATH, so call it with python -m
function Invoke-Mpremote {
    param([string[]]$Arguments)
    & python -m mpremote connect $Port @Arguments
    if ($LASTEXITCODE -ne 0) { throw ('mpremote failed: ' + ($Arguments -join ' ')) }
}

# A call that may fail. With ErrorActionPreference set to Stop, Windows PowerShell 5.1 stops
# when a native command only writes to standard error (even with 2>$null). Use Continue only here
function Invoke-MpremoteQuiet {
    param([string[]]$Arguments)
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & python -m mpremote connect $Port @Arguments 2>&1 | Out-Null }
    finally { $ErrorActionPreference = $saved }
}

foreach ($file in $files) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw ('File not found: ' + $file) }
    $name = Split-Path -Leaf $file
    Write-Host ('Copying: ' + $name)
    Invoke-Mpremote @('fs', 'cp', $file, (':/flash/' + $name))
}

if ($Demo) {
    $flag = Join-Path ([IO.Path]::GetTempPath()) 'andon-demo'
    [IO.File]::WriteAllText($flag, '')
    Invoke-Mpremote @('fs', 'cp', $flag, ':/flash/demo')
    Remove-Item -LiteralPath $flag
    Write-Host 'Created the demo file'
}
else {
    Invoke-MpremoteQuiet @('fs', 'rm', ':/flash/demo')  # It usually does not exist, so this may fail
}

Write-Host 'Restarting'
# Restarting disconnects USB for a moment, so mpremote may report a failure. Ignore it here
Invoke-MpremoteQuiet @('exec', 'import machine; machine.reset()')
Write-Host 'Done. The CoreS3 restarts in a few seconds'
