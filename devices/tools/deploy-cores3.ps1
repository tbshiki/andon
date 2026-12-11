<#
.SYNOPSIS
CoreS3（UIFlow2）に、andon の表示のファイルを写して、CoreS3 を起動し直す。

.DESCRIPTION
mpremote（pip install mpremote）を python -m mpremote で呼んで、/flash/ に次を写す: main.py、config.py、screen.py、ja_font.py、
andon_model.py（devices/common/ から）、ja16.bin、ja24.bin。
andon のブリッジが同じ COM ポートを開いていると写せないので、先に、andon のトレイのメニューの「外部デバイスに表示する」を
外す。

.PARAMETER Port
CoreS3 の COM ポート（例: COM5）。

.PARAMETER Demo
付けると /flash/demo を置き、作り物の行を出す。付けないと /flash/demo を消す。

.PARAMETER SkipFonts
フォント（ja16.bin、ja24.bin。合わせて 380KB ほど）を写さない。2 回目からはこれで速くなる。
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

# pip で入れた mpremote は、PATH に入らないことがあるので、python -m で呼ぶ
function Invoke-Mpremote {
    param([string[]]$Arguments)
    & python -m mpremote connect $Port @Arguments
    if ($LASTEXITCODE -ne 0) { throw ('mpremote が失敗しました: ' + ($Arguments -join ' ')) }
}

# 失敗してよい呼び出し。Windows PowerShell 5.1 は、ErrorActionPreference が Stop のとき、
# ネイティブのコマンドが標準エラーに書くだけで止まる（2>$null でも）。ここだけ Continue にする
function Invoke-MpremoteQuiet {
    param([string[]]$Arguments)
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & python -m mpremote connect $Port @Arguments 2>&1 | Out-Null }
    finally { $ErrorActionPreference = $saved }
}

foreach ($file in $files) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw ('ファイルがありません: ' + $file) }
    $name = Split-Path -Leaf $file
    Write-Host ('写す: ' + $name)
    Invoke-Mpremote @('fs', 'cp', $file, (':/flash/' + $name))
}

if ($Demo) {
    $flag = Join-Path ([IO.Path]::GetTempPath()) 'andon-demo'
    [IO.File]::WriteAllText($flag, '')
    Invoke-Mpremote @('fs', 'cp', $flag, ':/flash/demo')
    Remove-Item -LiteralPath $flag
    Write-Host 'デモの印を置いた'
}
else {
    Invoke-MpremoteQuiet @('fs', 'rm', ':/flash/demo')  # ふつうは無いので、失敗してよい
}

Write-Host '起動し直す'
# 起動し直すと USB が一度切れるので、mpremote が失敗を返すことがある。ここでは失敗を見ない
Invoke-MpremoteQuiet @('exec', 'import machine; machine.reset()')
Write-Host '済み。数秒で CoreS3 が起動し直す'
