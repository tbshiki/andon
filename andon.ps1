#Requires -Version 5.1
<#
.SYNOPSIS
    Claude Code の対話セッションを一覧し、許可待ち・質問待ち・完了を目立たせる小さなウィンドウ。

.DESCRIPTION
    状態の正本は公式の `claude agents --json`（status: busy / waiting / idle）である。
    Claude Code は状態が変わるたびに `<設定ディレクトリ>/sessions/<pid>.json` を書き換えるので、
    その名前と更新時刻だけを見て、変化があったときに `claude agents --json` を呼ぶ。
    中身は、`claude agents --json` が busy と返したセッションのファイルの status だけを読む。ターンが終わって裏のシェル
    （dev サーバーなど）だけが動いているとき、Claude Code はそこに shell と書くが、`claude agents --json` は busy と返すため
    （Claude Code 2.1.332 で見た動き。文書にはない）。ちょうど shell のときだけ使い、読めなければ busy のままにする。
    ほかの値は使わない。同じ場所にある *.key には触れない。

    Codex（OpenAI の Codex CLI）のセッションも出す。Codex の状態は、Codex の hooks で受け取る。トレイのメニューの
    「Claude の圧縮を「完了」にしない」で、Claude Code の settings.json に andon の hook（andon-claude-hook.ps1）を足したり
    消したりする（ほかの設定は変えない）。hook は、会話の圧縮の前と後の時刻を %LOCALAPPDATA%\andon\claude に書き、andon は、
    待機のセッションが圧縮のあいだだけ実行中になっても、完了として知らせない。
    「Codex の状態を出す」で、~/.codex/hooks.json に andon の hook（andon-codex-hook.ps1）を足したり消したりする
    （ほかの hook は変えない）。hook は、セッションごとの状態を %LOCALAPPDATA%\andon\codex に書き、andon は、そのフォルダの
    ファイル名と更新時刻を見て、変わったら読む。andon は Codex のプロセスにも、Codex のサーバー（デーモン）にも繋がない。
    Codex のセッションは、クリックで作業フォルダを VS Code で開く。ただし、Codex のプロセスがターミナルの中の codex.exe なら
    （共有のデーモンや VS Code の拡張機能で動いていなければ）、Claude のセッションと同じく、そのウィンドウを探して前面に出す。
    VS Code の拡張機能のセッションは、待機なら出さない。

    - waiting（許可待ち・質問待ち）と Codex のエラーを赤、busy から idle か shell に変わった未確認のもの（完了）を黄で上に並べる。
      busy（実行中）の行は薄い緑にする。shell は、確認したあとは、実行中より白っぽい緑で「シェル実行中」と出す（並びは実行中と同じ）。
    - shell のセッションで、裏のシェルの全部の下に TCP で待ち受けるプロセス（dev サーバー）があれば、確認したあとは「待機（サーバー）」として
      待機と同じに出す。トレイのメニューの「dev サーバーは待機として出す」で切り替え（既定はオン。HKCU に覚える）、行の右クリックの
      「待機として出す」で、そのセッションだけ逆にする（そのセッションが終わるか、andon を終了するまで覚える。dev サーバーでなければ
      「待機（シェル）」）。
      見分けに使うプロセスの一覧と、待ち受けるポートの持ち主は、shell のセッションがあるときだけ、Windows の API で読む。
    - VS Code の拡張機能のパネルなど、SDK から動かしているセッションは、待機中（確認済み）なら出さない。
      拡張機能は、パネルを閉じても claude を終了させず、待機中のまま残すため。
    - タスクバーには出さず、通知領域（タスクトレイ）のアイコンの色で状態を示す。
      待ちかエラーがあれば赤、完了があれば黄、全部が実行中なら緑、それ以外（実行中と待機が混ざる、0 件など）は灰。
      × で閉じるとトレイに隠れる。終了はトレイの右クリックのメニューから行う。
    - トレイのメニューの「ログオン時に起動」で、スタートアップのショートカットを作ったり消したりする。
      インストールした andon だけで出す。チェックは、ショートカットがあり、タスク マネージャーで無効にしていないこと。
    - ウィンドウの位置と大きさ、「常に手前」を HKCU\Software\tbshiki\andon に覚え、次に起動したときに戻す。
      動かし終えたとき、大きさを変え終えたとき、「常に手前」を切り替えたとき、終わるときに保存する。
      覚えた位置が画面の外なら、一番近い画面に収める。読めなければ既定（主画面の右下）。
    - トレイのメニューの「テーマ」で、ライト・ダーク・Windows に合わせる（既定）を選ぶ。選んだものも同じ場所に覚える。
      Windows に合わせるときは、Windows のアプリ モードが変わったら、すぐに塗り直す。ライトは、これまでと同じ見た目。
    - 一覧には、セッションが Claude Code か Codex かの印（「Claude」「Codex」）を付ける。横の一覧は「セッション」の列の名前の前に
      （「Claude · 名前」。名前がなければ印だけ）、縦表示は中の段の右端に出す。Orca のリモートのセッションは、Orca が返すエージェントの
      種類で決める。通知は変えない（題で分かる）。
    - Claude Code が自動で付けた「claude-a1」のような名前（英数字のない、日本語だけなどのフォルダで動かしたときに付く）は、一覧と通知で、
      作業フォルダの名前に置き換えて出す。
    - 初めは縦表示で、1 件を 3 段（上の段に状態と経過、中の段にセッション名と印、下の段にフォルダ）で出す。フォルダが入りきらなければ、
      途中を「…」で省略して最後のフォルダ名を残す。トレイのメニューの「横並び」で、列に分けた横の一覧に切り替える。選んだものも同じ場所に覚える。
      切り替えても、ウィンドウの位置と大きさは変えない。
    - 一覧の行（横の一覧でも、縦表示でも）にマウスを乗せて止めると、その行の中身（状態と経過、印とセッション名、フォルダ）を、
      省略せずに小さな窓で出す。マウスを行から外すか、クリックすると消す。乗せたままでも、10 秒で消す。窓は、出しても前面のウィンドウを変えず、マウスを受けない。
    - 新しい待ちや完了が出たとき、このウィンドウが前面になければ Windows の通知を出す。
      セッションは 2 つのグループに分け、トレイのメニューの「ターミナルのセッション」と「Orca のセッション」で、それぞれ
      「表示して通知する」「表示するだけ（通知しない）」「表示しない」を選ぶ。選んだものも同じ場所に覚える。
      Orca のセッションは、Orca の区画のセッションとリモートのセッション。ターミナルのセッションは、それ以外の全部
      （VS Code の中のセッション、拡張機能のパネル、VS Code の外のターミナル、background のセッション）。
      Orca の区画のセッションかは、セッションのプロセスから親へたどり、VS Code より先に Orca.exe に着くかで、セッションごとに 1 回見分ける。
      Orca が自分で通知するので、Orca のセッションは既定では「表示するだけ」（点滅と一覧は変えない）。0.3.2 の「Orca のセッションも通知する」を
      選んでいたら、「表示して通知する」を引き継ぐ。「表示しない」にしたグループのセッションは、一覧、件数、アイコンの色、点滅、通知の
      どれにも出さない。見分けられないセッションは、表示して通知する。
      通知をクリックすると、そのセッションを開く。送り元は、プロセスにアプリ ID（tbshiki.andon）を付け、
      その表示名を HKCU に登録して「andon」と表示させる。
      ID はプロセス全体に付くので、andon のためだけに起動した PowerShell で動かしたときだけ付ける。
    - ウィンドウを表示していれば、タイトルバーも点滅させる。点滅は、andon を前面に出したときのほか、
      きっかけになったセッションのウィンドウを前面に出したときや、そのセッションが待ちでも完了でもなくなったときに止める。
      VS Code のウィンドウは題名のフォルダ名や workspace 名で、VS Code の外のターミナルのウィンドウはウィンドウそのもので見分ける。
    - 知らせているセッションのウィンドウを、利用者が自分で前面に出してキーかマウスを操作したら、確認済みにする（完了は待機に戻す）。
      見るのは、前面のウィンドウと、最後に操作した時刻だけ。確認した待ち・エラーは、並びはそのまま、薄い赤で「許可待ち（確認済み）」
      のように出し、アイコンの色と件数に数えない。行や通知から開いたとき、既読にしたときも同じ。
    - 行の右クリックの「無視する」で、そのセッションを無視にできる。戻すか、セッションが終わるまで、一覧の一番下に灰色で
      「無視（待機）」「無視（許可待ち）」のように出し、アイコンの色、件数、点滅、通知、外部デバイスの色と件数に数えない。
    - トレイのメニューの「Claude と Codex のリミットを出す」（既定はオフ。同じ場所に覚える）で、5 時間や週の使用率を、ウィンドウの下端に
      バーと数字で出す。横並びでは、入る幅なら 1 行、入らなければ Claude と Codex で 1 行ずつ。縦表示と狭い幅では、枠ごとに 1 行。ウィンドウを出しているあいだ、5 分ごとに、claude（get_usage）と codex（app-server の account/rateLimits/read）を短く
      起動して、標準入力から聞く。プロンプトは送らず、ログイン情報は読まない。残りが 30% を切った枠は黄、10% を切った枠は赤にする。
      5 時間と週の枠には、リセットまでの残り時間を添える。マウスを乗せると、リセットの時刻を出す。起動した claude は、一覧から除く（andon が決めたセッションの ID で見分ける）。
      取れなければ、最後の値に時刻を添えて、間をあけて聞き直す。
    - 行をクリックすると、そのセッションを開く。VS Code の外のターミナル（Windows Terminal、cmd や PowerShell のウィンドウ）で
      動いていれば、そのウィンドウを前面に出す（最小化していれば元に戻す）。どのウィンドウかは、セッションのプロセスから親へたどり、
      コンソールを映しているウィンドウで決める。VS Code の中（統合ターミナル、拡張機能のパネル）のセッションと、ウィンドウが
      分からないセッション（background のセッションを含む）は、cwd を含む *.code-workspace（なければ repository の root）を
      VS Code で開く。既に開いているウィンドウがあれば、そのウィンドウが前面に出る。ターミナルのタブまでは選ばない。
    - Orca の区画（ターミナル）で動いているセッションは、Orca のウィンドウを前面に出す。区画のコンソールは映しているウィンドウが
      分からないので、さらに親へたどり、ウィンドウを持つ Orca.exe で決める。Orca がコンソールを持たせずに動かすセッション
      （チャットの形のエージェント）も、親へたどって着いた、ウィンドウを持つ Orca.exe で決める。そのうえで、Orca の CLI（その Orca.exe と同じフォルダの
      resources\bin\orca.exe）でターミナルの一覧を裏で取り、作業フォルダを含む worktree に同じ種類のエージェント（Claude か Codex）の
      ターミナルが 1 つだけなら、そのタブに切り替える。見分けられなければ、ウィンドウを前面に出すだけにする。
    - トレイのメニューの「Orca のリモートを出す」で選んだペアリング先（ペアリングした Orca サーバー）のセッションも出す。
      この PC で Orca のウィンドウが出ているあいだだけ、Orca の CLI（orca worktree ps --environment <ID> --json）を裏で動かして読む
      （実行中か待ちがあれば 10 秒ごと、なければ 60 秒ごと）。CLI は、この PC からペアリング先へ通信する。出力のうち使うのは、
      状態、エージェントの種類、区画、workspace の名前、パス、状態が変わった時刻だけ。クリックで、Orca のウィンドウを前面に出し、
      そのタブに切り替える。選んだペアリング先の ID も、同じ場所に覚える。
    - VS Code（code.cmd）が見つからなくても起動する。そのときは、VS Code のウィンドウもそのまま前面に出し、
      ウィンドウが分からないセッションは、クリックで既読にするだけにする。VS Code を探すのは起動したときだけ。
    - install.ps1 がアップデートや削除の前に終わらせられるよう、名前付きのイベント（Local\andon-exit）の合図を受けたら終わる。
    - 起動して少し後と、その後 1 日 1 回、GitHub の Release（releases/latest）に新しい版があるかを確かめる。
      あれば、トレイのメニューに「アップデート（v<版>）」を出し、起動ごとに 1 回だけ通知する。自動では入れ替えない。
      通知のクリックとトレイの「アップデート」は、どちらもアップデートするかを尋ねる画面を出す。「アップデートする」を選んだときだけ
      zip を落とし、Release が示す sha256 と照らして展開し、新しい版の install.ps1 を見えるコンソールで起動して終わる。-NoUpdateCheck を付けたときと、andon.ps1 の隣に .git があるとき
      （clone で開発しているとき）は確かめない。

.PARAMETER FallbackSec
    更新時刻に変化がなくても `claude agents --json` を呼ぶ間隔（秒）。
    Codex の hook の記録を、変化がなくても読み直す間隔にも使う（Codex のプロセスが終わったセッションを消すため）。

.PARAMETER ScanMs
    sessions/*.json の名前と更新時刻を見る間隔（ミリ秒）。長くすると、状態の変化に気付くのが遅れる。
    経過時間の表示は 5 秒ごとに更新するので、それより長くはできない。

.PARAMETER NoUpdateCheck
    新しい版があるかを確かめない（GitHub に通信しない）。

.EXAMPLE
    Start-Process conhost.exe '--headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\andon.ps1'
#>
[CmdletBinding()]
param(
    [ValidateRange(5, 600)]
    [int]$FallbackSec = 30,

    [ValidateRange(200, 5000)]
    [int]$ScanMs = 1000,

    [switch]$NoUpdateCheck
)

# 版（MAJOR.MINOR.PATCH）。Release の tag（v<版>）と同じにする。install.ps1 はこの行から版を読む
$script:AndonVersion = '0.6.1'
# 新しい版を確かめる GitHub のリポジトリ
$script:AndonRepository = 'tbshiki/andon'

# ---------------------------------------------------------------------------
# 状態の管理（GUI に依存しない部分。ドットソースして単体で確かめられる）
# ---------------------------------------------------------------------------

# The text to show, in Japanese and English (andon-text.ps1). Without the file, andon still runs and shows the keys
$script:TextLoaded = $false
try {
    . (Join-Path $PSScriptRoot 'andon-text.ps1')
    $script:TextLoaded = $true
}
catch {
    $script:AndonLanguage = 'en'
    $script:AndonLanguageChoices = @('System', 'Japanese', 'English')
    function Get-AndonText { param([string]$Key, [object[]]$Values = @(), [string]$Language) return (@($Key) + @($Values)) -join ' ' }
    function Get-WindowsUILanguage { return '' }
    function Resolve-AndonLanguage { return 'en' }
}

$script:State = @{}        # pid -> エントリ
$script:DeviceStateLast = $null   # デバイス表示用に最後に書いた状態（now を除く）。同じなら書き直さない（Export-AndonDeviceState）
$script:DeviceStateMaxBytes = 16384 - 23   # 書く状態の大きさの上限。端末が受ける 1 行の上限（devices/protocol.md）から、ブリッジが包む {"t":"state","state":…} と改行の分を引く
$script:DeviceStateLeft = $false   # デバイス表示用の状態ファイルを、消せずに残したか。真のあいだ、一覧を作るたびに消し直す（Remove-AndonDeviceState）

function Get-JsonValue {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($p) { return $p.Value }
    return $null
}

function ConvertFrom-SessionJson {
    param([string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { throw (Get-AndonText 'error.outputEmpty' 'claude agents --json') }
    # 前後に通知などの行が混ざっても読めるよう、行頭の [ と行末の ] の組を順に試し、JSON として読めるものを使う
    $starts = @([regex]::Matches($Json, '(?m)^[ \t]*\[') | ForEach-Object { $_.Index + $_.Length - 1 })
    $ends = @([regex]::Matches($Json, '\][ \t]*\r?$', 'Multiline') | ForEach-Object { $_.Index })
    [array]::Reverse($ends)
    foreach ($start in $starts) {
        foreach ($end in $ends) {
            if ($end -lt $start) { break }
            try { $parsed = ConvertFrom-Json -InputObject $Json.Substring($start, $end - $start + 1) -ErrorAction Stop }
            catch { continue }
            # Windows PowerShell 5.1 は配列を 1 つのオブジェクトとして返すので、ここで展開する
            return , @(foreach ($x in $parsed) { $x })
        }
    }
    throw (Get-AndonText 'error.outputNotArray' 'claude agents --json')
}

function New-StateEntry {
    <# 一覧に初めて出たセッション。起動時点で idle のものは、いつ終わったか分からないので既読として扱う #>
    param([string]$Key, [string]$Status, $StartedAt, [datetime]$Now)
    $entry = [pscustomobject]@{
        Key = $Key; Status = $Status; Since = $null; Unread = ($Status -eq 'waiting')
        Name = ''; Cwd = ''; Kind = ''; WaitingFor = ''; AlertAt = $null
        Sdk = $null   # 拡張機能のパネルなど、ターミナルではなく SDK から動かしているか。$null は未判定
        StartedAt = $StartedAt
        HookSnapshot = $null; DaemonWait = $null; ResolvedApprovalAt = [long]0
        # 最後に知らせたデーモンの待ちの、照会を始めた時刻（UTC の Ticks）。許可要求の hook が届いて DaemonWait を消したあとも残す。
        # WaitMoved は、そのあとデーモンが待ちの終わりを知らせてきたか（切れて分からなくなったときも $true）。
        # どちらも、続いている待ちに届いた hook を見分けるのに使う（Update-CodexState）
        WaitAskedAt = [long]0; WaitMoved = $true
        # 知らせる前に預かっている、Codex の許可要求。Until まで待つ。Answered は、利用者を待っていないと分かったか（D-244）
        ApprovalHold = $null
        # Codex のセッションの、最後に当てたイベントのターンと、エラーで止まったと分かった照会を始めた時刻（UTC の Ticks）、
        # エラーのあとも進んだので systemError を使わないターン（Invoke-CodexMessage。D-242）
        CodexTurn = ''; ErrorAskedAt = [long]0; ErrorSkipTurn = ''
        CodexAt = $null   # Codex のセッションの、最後に当てたイベントの時刻（Update-CodexState）
        CodexMovedAt = [long]0   # Codex のセッションの親が、最後に進んだか終わった時刻（許可要求を除いた、最後のイベントの時刻）
        # Codex のサブエージェントの許可要求（スレッドの ID -> New-CodexAsk）と、それを待っているときに親の状態に重ねる表示（Update-CodexAskWait。D-261）
        Asks = @{}; AskWait = $null
        # Codex のセッションの、Codex のプロセス（PID と起動時刻（UTC の Ticks））と、その種類（terminal、daemon、vscode）
        HostPid = 0; HostStart = [long]0; HostKind = ''
        # Orca のリモート（ペアリング先）のセッションの、エージェントの種類（claude か codex）と、ペアリング先（EnvId、EnvName）と
        # 区画（PaneKey）。Update-OrcaRemoteState が入れる。それ以外のセッションは、空と $null
        Agent = ''; Remote = $null
        # セッションのグループ（orca か local。見分けられなければ unknown）。$null は未判定（Update-SessionGroups。D-156）
        Group = $null
        # shell のセッションの、裏のシェルの下に TCP で待ち受けるプロセス（dev サーバー）があるか（Update-ServerShells。$null は未判定）と、
        # 行の右クリックで選んだ「待機として出す」（$null は選んでいない）、その 2 つとトレイのメニューから決めた、確認したあと待機として
        # 出すか（Update-ShellIdle）。D-171、D-172
        Server = $null; ShellOverride = $null; ShellIdle = $false
        # 行の右クリックで「無視する」にしたか（Ignored。戻すか、セッションが終わるまで続く。D-256）と、開くかウィンドウを見るかして
        # 確認した待ち・エラー（Seen。そのときの状態の印（Get-EntryMark）を覚え、状態が変わったら効かなくなる。空は、していない。D-253）
        Ignored = $false; Seen = ''
        # 最後に、実行中でないと分かった時刻（IdleSeenAt）と、待機か shell から実行中になる前の控え（BusyFrom。Update-SessionState）。
        # その実行中が会話の圧縮だけだったと分かったら、控えに戻す（D-258）。CompactUsed は、終わったと分かった圧縮の前の時刻（同じ記録を、次の実行中に当てない）
        IdleSeenAt = $null; BusyFrom = $null; CompactUsed = [long]0
    }
    if ($entry.Unread) { $entry.AlertAt = $Now }
    return $entry
}

function Set-EntryStatus {
    <# セッションの状態を変える。新しく待ち・完了（busy から idle か shell）になったら $true。
       shell は、ターンが終わって裏のシェルだけが動いている状態（Get-SessionFileStatus。D-167） #>
    param($Entry, [string]$Status, [datetime]$Now)
    if ($Entry.Status -eq $Status) { return $false }
    $prev = $Entry.Status
    $Entry.Status = $Status
    if ($Status -eq 'waiting' -or (($Status -eq 'idle' -or $Status -eq 'shell') -and $prev -eq 'busy')) {
        $Entry.Since = $Now
        $Entry.Unread = $true
        $Entry.AlertAt = $Now
        return $true
    }
    # shell と idle のあいだは、ターンが終わったまま、裏のシェルが止まったか動き出しただけで、誰も応答していない。
    # 未確認の完了は、完了のまま残す（経過も、完了したときから数える）
    if (($prev -eq 'shell' -and $Status -eq 'idle') -or ($prev -eq 'idle' -and $Status -eq 'shell')) {
        if (-not $Entry.Unread) { $Entry.Since = $Now }
        return $false
    }
    $Entry.Since = $Now
    $Entry.Unread = $false   # busy に戻った = 誰かが応答した。waiting -> idle は手元で拒否した場合
    return $false
}

function Test-CompactionStart {
    <# 会話の圧縮の記録（$Record。Pre と Post は UTC の Ticks。andon-claude-hook.ps1 が書く）が、$From（実行中になる前の控え）の
       実行中の始まりに当たるか。圧縮の前の時刻が、最後に実行中でないと分かった時刻（取り直しにかかる分として 5 秒まで前）から、
       実行中と分かった時刻（2 秒まで後）のあいだにあること。ターンの途中で起きた圧縮と、前の圧縮の記録は当たらない #>
    param($Record, $From)
    if (-not $Record -or -not $From -or $null -eq $From.IdleSeenAt) { return $false }
    $pre = [long]$Record.Pre
    if ($pre -le 0 -or $pre -le [long]$From.Used) { return $false }
    return $pre -ge $From.IdleSeenAt.ToUniversalTime().AddSeconds(-5).Ticks -and $pre -le $From.BusySeenAt.ToUniversalTime().AddSeconds(2).Ticks
}

function Test-CompactionHold {
    <# 実行中のセッションを、圧縮の途中として、前の状態のまま見せるか。圧縮の後の記録がまだなければ、圧縮の前から 2 分まで（見た圧縮は 35 秒ほど。後の記録が届かないまま利用者のターンが続いているときに、待機のまま見せ続けない）。
       後の記録があれば、そこから 5 秒まで（それより長く実行中なら、利用者のターンが続いている） #>
    param($Record, $From, [datetime]$Now)
    if (-not (Test-CompactionStart $Record $From)) { return $false }
    $ticks = $Now.ToUniversalTime().Ticks
    if ([long]$Record.Post -ge [long]$Record.Pre) { return $ticks -le [long]$Record.Post + 5 * [TimeSpan]::TicksPerSecond }
    return $ticks -le [long]$Record.Pre + 120 * [TimeSpan]::TicksPerSecond
}

function Test-CompactionDone {
    <# 実行中でなくなったセッションの、その実行中が、圧縮だけだったか。圧縮の後の記録があり、そこから 5 秒以内に実行中で
       なくなったときだけ $true。言い切れないとき（後の記録がない、5 秒より後）は $false にして、完了として知らせる（D-258） #>
    param($Record, $From, [datetime]$Now)
    if (-not (Test-CompactionStart $Record $From)) { return $false }
    if ([long]$Record.Post -lt [long]$Record.Pre) { return $false }
    return $Now.ToUniversalTime().Ticks -le [long]$Record.Post + 5 * [TimeSpan]::TicksPerSecond
}

function Restore-EntryBusyFrom {
    <# 実行中になる前の控え（BusyFrom）の状態に戻す。未読の完了は、未読のまま、経過も前から数える #>
    param($Entry)
    $from = $Entry.BusyFrom
    if (-not $from) { return }
    $Entry.Status = $from.Status; $Entry.Since = $from.Since; $Entry.Unread = $from.Unread; $Entry.AlertAt = $from.AlertAt
}

function Get-SessionFileStatus {
    <# Claude Code の sessions/<pid>.json の status。読めなければ $null。
       ターンが終わって裏のシェル（dev サーバーなど）だけが動いているとき、Claude Code はここに shell と書くが、
       claude agents --json は busy と返す（Claude Code 2.1.332 で見た動き。文書にはない。D-167）。
       中身のうち status だけを使う。ファイルの名前は PID から作るので、同じ場所の *.key には触れない #>
    param([string]$Path, [string]$ProcessId)
    if (-not $Path -or $ProcessId -notmatch '^[1-9][0-9]{0,9}\z') { return $null }
    $file = Join-Path $Path ($ProcessId + '.json')
    try {
        $info = New-Object IO.FileInfo $file
        if (-not $info.Exists -or $info.Length -gt 262144) { return $null }   # Claude Code の記録は数百バイト
        # Claude Code が書いている途中でも、邪魔をせずに読めるよう、書き込みと置き換えを許して開く
        $stream = New-Object IO.FileStream($file, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
        try { $text = (New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8)).ReadToEnd() }
        finally { $stream.Dispose() }
        $record = ConvertFrom-Json -InputObject $text -ErrorAction Stop
        # Get-JsonValue を通すと、要素が 1 つの配列が戻り値で展開されて文字列に見えるので、ここで型を見る
        $p = $record.PSObject.Properties['status']
        if ($p -and $p.Value -is [string]) { return $p.Value }
    }
    catch { }
    return $null
}

function Get-CwdLeaf {
    <# 作業フォルダ $Cwd の最後のフォルダの名前。末尾の区切りは無視する。ドライブの直下など、取れなければ空 #>
    param([string]$Cwd)
    if (-not $Cwd) { return '' }
    $leaf = ''
    try { $leaf = [IO.Path]::GetFileName($Cwd.TrimEnd('\', '/')) }
    catch { }   # パスに使えない文字があれば、取れないものとする
    if (-not $leaf) { return '' }
    return $leaf
}

function Get-SessionName {
    <# claude agents --json の name から、一覧と通知に出すセッション名を作る。ふつうは name のまま。
       Claude Code が自動で付けた「claude-」と 16 進の 2 文字だけの名前（claude-a1 など）は、作業フォルダの名前にする。
       Claude Code は名前を作業フォルダの名前の英数字から作り、英数字がない（日本語だけの）フォルダでは claude を使うため
       （Claude Code の出力を見比べて推し量った決まり）。「claude-」で始まるだけの名前（利用者が付けた claude-review など）は変えない。
       フォルダの名前が取れなければ name のまま #>
    param([string]$Name, [string]$Cwd)
    if ($Name -cnotmatch '^claude-[0-9a-f]{2}\z') { return $Name }
    $leaf = Get-CwdLeaf $Cwd
    if (-not $leaf) { return $Name }
    return $leaf
}

function Update-SessionState {
    <# claude agents --json の一覧を取り込み、新しく「待ち」か「完了」になったセッションがあれば $true を返す。
       Codex のセッション（キーが codex: で始まるもの）は Update-CodexState が、Orca のリモートのセッション（キーが orca: で
       始まるもの）は Update-OrcaRemoteState が扱うので、ここでは消さない。
       $SessionsDir（Claude Code の sessions フォルダ）を渡すと、busy のセッションは、そのファイルの status が
       ちょうど shell なら shell にする（Get-SessionFileStatus。D-167）。
       shell だったセッションのファイルが一瞬読めないだけで busy に戻すと、次に読めたときに、同じ完了をもう一度知らせてしまう。
       そのため、shell だったセッションだけ、20 ミリ秒おきに 3 回まで読み直す。それでも読めなければ busy のままにする（D-235）。
       $Compactions（セッションの ID から、会話の圧縮の記録を引く表。Read-AndonClaudeCompactions）を渡すと、待機か shell の
       セッションが圧縮のあいだだけ busy になったときに、前の状態のまま見せ、完了として知らせない（D-258） #>
    param([object[]]$Sessions, [datetime]$Now, [string]$SessionsDir = '', [hashtable]$Compactions = $null)
    $alert = $false
    $alive = @{}
    foreach ($s in $Sessions) {
        $procId = Get-JsonValue $s 'pid'
        if (-not $procId) { continue }   # プロセスが終わった background セッションは扱わない
        $key = [string]$procId
        $alive[$key] = $true
        $status = Get-JsonValue $s 'status'
        if (-not $status) { $status = 'unknown' }
        $startedAt = Get-JsonValue $s 'startedAt'

        $entry = $script:State[$key]
        # 終わったセッションの PID を新しいセッションが使い回したときは、前の状態を引き継がない
        if ($entry -and $null -ne $startedAt -and $null -ne $entry.StartedAt -and $entry.StartedAt -ne $startedAt) {
            $entry = $null
        }
        if ($status -ceq 'busy' -and $SessionsDir) {
            $fileStatus = Get-SessionFileStatus -Path $SessionsDir -ProcessId $key
            if ($entry -and $entry.Status -ceq 'shell') {
                for ($i = 0; $i -lt 3 -and $null -eq $fileStatus; $i++) {
                    Start-Sleep -Milliseconds 20
                    $fileStatus = Get-SessionFileStatus -Path $SessionsDir -ProcessId $key
                }
            }
            if ($fileStatus -ceq 'shell') { $status = 'shell' }
        }
        $raw = $status
        if ($entry) {
            $record = $null
            $sessionId = [string](Get-JsonValue $s 'sessionId')
            if ($Compactions -and $sessionId -and $Compactions.ContainsKey($sessionId)) { $record = $Compactions[$sessionId] }
            if ($raw -ceq 'busy') {
                if (-not $entry.BusyFrom -and ($entry.Status -ceq 'idle' -or $entry.Status -ceq 'shell')) {
                    $entry.BusyFrom = [pscustomobject]@{
                        Status = $entry.Status; Since = $entry.Since; Unread = $entry.Unread; AlertAt = $entry.AlertAt
                        IdleSeenAt = $entry.IdleSeenAt; BusySeenAt = $Now; Used = $entry.CompactUsed
                    }
                }
                # 圧縮の途中なら、前の状態のまま見せる。記録が、実行中と分かったあとに届いたときは、ここで前の状態に戻す。
                # 前の状態のまま見せているあいだに既読にしたものを、未読に戻さないよう、戻すのは実行中にしていたときだけ
                if ($entry.BusyFrom -and (Test-CompactionHold $record $entry.BusyFrom $Now)) {
                    if ($entry.Status -ceq 'busy') { Restore-EntryBusyFrom $entry }
                    $status = $entry.Status
                }
            }
            else {
                if ($entry.BusyFrom -and ($raw -ceq 'idle' -or $raw -ceq 'shell')) {
                    if (Test-CompactionDone $record $entry.BusyFrom $Now) {
                        if ($entry.Status -ceq 'busy') { Restore-EntryBusyFrom $entry }
                    }
                    # 前の状態のまま見せていたが、圧縮だけだったと言い切れない。実行中だったことにして、下で完了として知らせる
                    elseif ($entry.Status -cne 'busy') { $entry.Status = 'busy' }
                }
                $entry.BusyFrom = $null
                # 終わった圧縮の記録は、使い済みにする（圧縮のすぐあとに送ったプロンプトの実行中に、同じ記録を当てない）
                if ($record -and [long]$record.Post -ge [long]$record.Pre) { $entry.CompactUsed = [long]$record.Pre }
            }
        }
        if (-not $entry) {
            $entry = New-StateEntry -Key $key -Status $status -StartedAt $startedAt -Now $Now
            $script:State[$key] = $entry
            if ($entry.Unread) { $alert = $true }
        }
        elseif (Set-EntryStatus -Entry $entry -Status $status -Now $Now) { $alert = $true }
        if ($raw -cne 'busy') { $entry.IdleSeenAt = $Now }
        $entry.Cwd = [string](Get-JsonValue $s 'cwd')
        $entry.Name = Get-SessionName -Name ([string](Get-JsonValue $s 'name')) -Cwd $entry.Cwd
        $entry.Kind = [string](Get-JsonValue $s 'kind')
        $entry.WaitingFor = [string](Get-JsonValue $s 'waitingFor')
        if ($null -ne $startedAt) { $entry.StartedAt = $startedAt }
    }
    foreach ($k in @($script:State.Keys)) {
        if (-not (Test-CodexKey $k) -and -not (Test-OrcaKey $k) -and -not $alive.ContainsKey($k)) { $script:State.Remove($k) }
    }
    return $alert
}

function Test-EntryError {
    <# エラーで止まった Codex のセッションか（共有デーモンで分かる。D-102、D-242）。Claude Code と Orca が返す知らない状態の error とは分ける #>
    param($Entry)
    return $Entry.Kind -eq 'codex' -and $Entry.Status -eq 'error'
}

function Test-EntryAsking {
    <# 利用者の手を待っているセッションか（待ちか、エラーで止まった Codex）。一覧では赤で出す #>
    param($Entry)
    return $Entry.Status -eq 'waiting' -or (Test-EntryError $Entry)
}

function Get-EntryMark {
    <# 今の状態の印（状態、待っている理由、その状態になった時刻）。確認済みは、この印を覚え、印が変わったら
       効かなくなる（次に状態が変わるまで。D-253）。答えて同じ待ちにもう一度なったときも、時刻が違うので効かない。
       Codex の共有デーモンにつなぎ直して同じ待ちを戻したときは、時刻も戻るので、効いたまま。
       Codex の同じ許可要求は、hook からは permission prompt、共有デーモンからは approval と届くので、同じ理由として扱う
       （デーモンが確かめたときや、切れて hook の表示に戻ったときに、確認済みを終わらせない） #>
    param($Entry)
    $since = ''
    if ($Entry.Since) { $since = [string]([datetime]$Entry.Since).Ticks }
    $reason = [string]$Entry.WaitingFor
    if ($reason -eq 'approval') { $reason = 'permission prompt' }
    return '{0}|{1}|{2}' -f $Entry.Status, $reason, $since
}

function Test-EntryIgnored {
    <# 行の右クリックで「無視する」にしたセッションか（D-252、D-256）。一覧の一番下に灰色で出し、アイコンの色、件数、点滅、通知に
       数えない。状態が変わっても続き、戻すか、セッションが終わるまで知らせない #>
    param($Entry)
    return [bool]$Entry.Ignored
}

function Test-EntrySeen {
    <# 確認した待ち・エラーか（行や通知から開いた、そのウィンドウを前面に出して操作した、既読にした。D-253）。
       並びは待ちのまま、薄い赤で出し、アイコンの色、件数、点滅に数えない。無視した行は、無視として扱う #>
    param($Entry)
    if (-not $Entry.Seen -or -not (Test-EntryAsking $Entry) -or (Test-EntryIgnored $Entry)) { return $false }
    return [string]$Entry.Seen -ceq (Get-EntryMark $Entry)
}

function Test-EntryPending {
    <# まだ知らせているセッションか（待ち・エラー・完了のうち、無視も確認もしていないもの）。アイコンの色、「待ち N 件」、点滅に数える #>
    param($Entry)
    if ((Get-Rank $Entry) -gt 1) { return $false }
    return -not (Test-EntrySeen $Entry)
}

function Set-EntrySeen {
    <# セッションを確認済みにする。完了は待機に戻し、待ち・エラーは確認済みとして出す（D-253） #>
    param($Entry)
    $Entry.Unread = $false
    if (Test-EntryAsking $Entry) { $Entry.Seen = Get-EntryMark $Entry }
}

function Set-EntryIgnored {
    <# セッションを無視にする（$On が偽なら戻す）。どの状態のセッションでもできる（D-256）。
       無視しているあいだに起きた完了は、既読にしない。戻したときに、完了として出る（通知は出さない） #>
    param($Entry, [bool]$On)
    $Entry.Ignored = $On
}

function Get-Rank {
    <# 並び順。0: 待ち・エラー、1: 完了、2: 実行中、3: 待機、4: 無視したセッション（一番下。D-252） #>
    param($Entry)
    if (Test-EntryIgnored $Entry) { return 4 }
    return Get-StateRank $Entry
}

function Get-StateRank {
    <# セッションの状態そのものの並び順（0〜3。無視を見る前。Get-Rank） #>
    param($Entry)
    if (Test-EntryAsking $Entry) { return 0 }
    if (($Entry.Status -eq 'idle' -or $Entry.Status -eq 'shell') -and $Entry.Unread) { return 1 }
    # 確認したあとも裏のシェルが動いていれば、実行中と同じに並べ、トレイでも実行中と数える（D-169）。行の色は Get-RowStyle。
    # 待機として出すもの（dev サーバーなど。ShellIdle。D-171、D-172）は、待機と同じ
    if ($Entry.Status -eq 'busy' -or ($Entry.Status -eq 'shell' -and -not $Entry.ShellIdle)) { return 2 }
    return 3
}

function Get-StatusLabel {
    <# 一覧と通知に出す状態の文字。無視した行は「無視（許可待ち）」「無視（待機）」、確認した待ちは「許可待ち（確認済み）」のように、
       本当の状態も出す #>
    param($Entry, [string]$Language = $script:AndonLanguage)
    $label = Get-StateLabel $Entry $Language
    if (Test-EntryIgnored $Entry) {
        # "Ignored (idle)", not "Ignored (Idle)"
        if ($Language -ceq 'en' -and $label) { $label = $label.Substring(0, 1).ToLowerInvariant() + $label.Substring(1) }
        return Get-AndonText 'status.ignored' $label $Language
    }
    if (Test-EntrySeen $Entry) { return Get-AndonText 'status.seen' $label $Language }
    return $label
}

function Get-ActionSummary {
    param($Entries)
    $approval = 0
    $done = 0
    foreach ($entry in $Entries) {
        if (-not (Test-EntryPending $entry)) { continue }
        if ((Get-Rank $entry) -eq 1) { $done++ }
        elseif ($entry.Status -eq 'waiting' -and $entry.WaitingFor -in 'approval', 'permission prompt') { $approval++ }
    }
    return [pscustomobject]@{ Approval = $approval; Done = $done }
}

function Get-StateCode {
    <# The status of the session itself, as the last part of a status.* key in andon-text.ps1. '' if andon does not know the status.
       External devices also get this code (devices/protocol.md) #>
    param($Entry)
    switch ($Entry.Status) {
        'waiting' {
            if ($Entry.Kind -eq 'codex' -and $Entry.WaitingFor -eq 'permission prompt') { return 'request' }
            if ($Entry.WaitingFor -in 'approval', 'permission prompt') { return 'permission' }
            if ($Entry.WaitingFor -eq 'input needed') { return 'question' }
            return 'waiting'
        }
        'idle' { if ($Entry.Unread) { return 'done' } else { return 'idle' } }
        'shell' {
            if ($Entry.Unread) { return 'done' }
            if ($Entry.ShellIdle) { if ($Entry.Server -eq $true) { return 'idleServer' } else { return 'idleShell' } }
            return 'shell'
        }
        'busy' { return 'busy' }
        default {
            if (Test-EntryError $Entry) { return 'error' }
            return ''
        }
    }
}

function Get-StateLabel {
    <# セッションの状態そのものの文字（無視と確認済みを添える前。Get-StatusLabel） #>
    param($Entry, [string]$Language = $script:AndonLanguage)
    $code = Get-StateCode $Entry
    if (-not $code) { return [string]$Entry.Status }
    if ($code -ceq 'waiting' -and $Entry.WaitingFor) { return Get-AndonText 'status.waitingFor' $Entry.WaitingFor $Language }
    return Get-AndonText "status.$code" -Language $Language
}

function Test-SdkCommandLine {
    <# プロセスの起動引数から、ターミナルではなく SDK（VS Code の拡張機能のパネルなど）が動かしているセッションかを判定する。
       claude agents --json はどちらも kind: interactive として返すので、起動引数で区別する #>
    param([string]$CommandLine)
    if (-not $CommandLine) { return $false }
    return [regex]::IsMatch($CommandLine, '(?:^|\s)--input-format(?:=|\s+)"?stream-json\b')
}

function Get-ProcessCommandLine {
    <# プロセスの起動引数。取れなければ $null #>
    param([int]$Id)
    try {
        $p = Get-CimInstance Win32_Process -Filter "ProcessId=$Id" -ErrorAction Stop
        if ($p) { return [string]$p.CommandLine }
    }
    catch { }
    return $null
}

function Test-SessionVisible {
    <# 一覧に出すセッションか。グループの設定（$LocalMode、$OrcaMode。Get-EntryMode）が「表示しない」なら出さない（D-158）。
       拡張機能のパネルのセッションは、パネルを閉じても待機中のまま残るので、待機中（確認済み）なら一覧に出さない #>
    param($Entry, [int]$LocalMode = 2, [int]$OrcaMode = 2)
    if ((Get-EntryMode -Entry $Entry -LocalMode $LocalMode -OrcaMode $OrcaMode) -le 0) { return $false }
    return -not ($Entry.Sdk -and (Get-StateRank $Entry) -eq 3)   # 無視にしていても、待機なら出さない
}

function Get-AlertLevel {
    <# トレイのアイコンの色を決める。待ちかエラーがあれば waiting、完了があれば done、全部が実行中なら busy、それ以外は none。
       実行中と待機が混ざるとき、セッションが 0 件のときは none。$Entries には一覧に出すものだけを渡す
       （一覧に出さない拡張機能のパネルの待機は、緑を止めない） #>
    param([object[]]$Entries)
    # 無視した行と、確認した待ち・エラーは、ないものとして決める（緑も止めない。D-252、D-253）
    $ranks = @(foreach ($e in $Entries) { if (-not (Test-EntryIgnored $e) -and -not (Test-EntrySeen $e)) { Get-Rank $e } })
    if ($ranks -contains 0) { return 'waiting' }
    if ($ranks -contains 1) { return 'done' }
    if ($ranks.Count -gt 0 -and @($ranks | Where-Object { $_ -ne 2 }).Count -eq 0) { return 'busy' }
    return 'none'
}

function Limit-NoticeText {
    <# 通知の文を $Max 文字までに縮める。縮めたら、末尾を「…」にする。絵文字など、2 つの char で 1 文字のものは途中で切らない #>
    param([string]$Text, [int]$Max)
    if ($Text.Length -le $Max) { return $Text }
    $keep = $Max - 1
    if ([char]::IsHighSurrogate($Text[$keep - 1])) { $keep-- }
    return $Text.Substring(0, $keep) + '…'
}

function Get-NoticeHeadline {
    <# 通知に出す、1 件のセッションの状態と名前（「許可待ち · api-refactor」）。状態は一覧と同じ言葉にする。
       名前がなければ、一覧と同じくフォルダの名前。改行は、行が増えないように空白にする #>
    param($Entry)
    $name = Get-VerticalName -Name $Entry.Name -Cwd $Entry.Cwd
    if (-not $name) { $name = [string]$Entry.Key }
    return '{0} · {1}' -f (Get-StatusLabel $Entry), ($name -replace '\s+', ' ').Trim()
}

function Get-NoticeTool {
    <# 通知に出す、セッションの種類 #>
    param($Entry)
    if ((Get-SessionAgent $Entry) -eq 'codex') { return 'Codex' }
    return 'Claude Code'
}

function Get-AlertNotice {
    <# 時刻 $Now に新しく待ち・完了になったセッションから、通知の題・本文と、クリックで開くセッションを作る。なければ $null。
       題は、クリックで開く先頭のセッションの状態と名前。本文は、1 件なら種類とフォルダの名前（題の名前と同じなら種類だけ）、
       2 件以上なら残りのセッションを $MaxLines 件まで並べる（D-267）。
       $Quiet（キー -> $true）にあるセッションは、通知に載せない（グループの設定が「表示するだけ」のもの。Get-QuietKeys。D-156） #>
    param([object[]]$Entries, [datetime]$Now, [int]$MaxLines = 3, [hashtable]$Quiet = $null)
    $hits = @($Entries | Where-Object { $_.AlertAt -eq $Now -and (Get-Rank $_) -le 1 -and -not ($Quiet -and $Quiet.ContainsKey([string]$_.Key)) } |
            Sort-Object @{ Expression = { Get-Rank $_ } }, @{ Expression = { $_.Key } })
    if ($hits.Count -eq 0) { return $null }
    $first = $hits[0]
    $rest = @($hits | Select-Object -Skip 1)
    $more = ''
    if ($rest.Count -eq 0) {
        $folder = Get-CwdLeaf $first.Cwd
        if ($folder -eq (Get-VerticalName -Name $first.Name -Cwd $first.Cwd)) { $folder = '' }
        $text = Get-HorizontalName -Name $folder -Label (Get-NoticeTool $first)
    }
    else {
        $more = Get-AndonText 'notice.more' $rest.Count
        $lines = @(foreach ($e in ($rest | Select-Object -First $MaxLines)) {
                Get-AndonText 'notice.line' (Limit-NoticeText (Get-NoticeHeadline $e) 60), (Get-NoticeTool $e)
            })
        if ($rest.Count -gt $MaxLines) { $lines += '…' }
        $text = $lines -join "`n"
    }
    # Windows の通知は、題が 63 文字、本文が 255 文字まで。題は、名前のほうを縮めて「ほか N 件」を残す
    return [pscustomobject]@{
        Title = (Limit-NoticeText (Get-NoticeHeadline $first) (63 - $more.Length)) + $more
        Text  = Limit-NoticeText $text 250
        Key   = $first.Key
    }
}

function Get-PendingFlashKeys {
    <# 点滅のきっかけになったセッション（キー -> ウィンドウの見分け方。Get-FlashMark）のうち、まだ点滅を続ける理由があるもの。
       終わったもの、待ちでも完了でもなくなったもの、そのセッションのウィンドウが前面にあるものは外す。
       VS Code の外のターミナルのセッション（Window あり）は前面のウィンドウ（$ForegroundWindow）で、それ以外は前面の
       VS Code のウィンドウの題名（$ForegroundTitle。前面が VS Code でなければ空）で見分ける。
       グループの設定（$LocalMode、$OrcaMode）を「表示しない」にしたセッションも外す（D-161 の 4） #>
    param([hashtable]$FlashKeys, [hashtable]$State, [string]$ForegroundTitle, [long]$ForegroundWindow = 0, [int]$LocalMode = 2, [int]$OrcaMode = 2)
    $keep = @{}
    foreach ($k in @($FlashKeys.Keys)) {
        $e = $State[$k]
        if (-not $e -or -not (Test-EntryPending $e)) { continue }
        if ((Get-EntryMode -Entry $e -LocalMode $LocalMode -OrcaMode $OrcaMode) -le 0) { continue }
        $mark = $FlashKeys[$k]
        if (Test-FlashMarkForeground -Mark $mark -ForegroundTitle $ForegroundTitle -ForegroundWindow $ForegroundWindow) { continue }
        $keep[$k] = $mark
    }
    return $keep
}

function Test-FlashMarkForeground {
    <# セッションのウィンドウ（$Mark。Get-FlashMark）が、前面にあるか。VS Code の外のターミナルのセッション（Window あり）は
       前面のウィンドウで、それ以外は前面の VS Code のウィンドウの題名で見分ける #>
    param($Mark, [string]$ForegroundTitle, [long]$ForegroundWindow = 0)
    if (-not $Mark) { return $false }
    if ($Mark.Window) { return $ForegroundWindow -ne 0 -and [long]$Mark.Window -eq $ForegroundWindow }
    return Test-VSCodeWindowTitle -Title $ForegroundTitle -RootName $Mark.RootName
}

function Get-SeenKeys {
    <# まだ知らせているセッション（$Marks。キー -> ウィンドウの見分け方）のうち、利用者が見たとみなすもののキー。
       そのセッションのウィンドウが前面にあり、知らせたあとにキーかマウスの操作（$LastInput。最後に操作した時刻）があったもの。
       席を外しているあいだに終わったものは、ウィンドウが前面にあっても、戻って操作するまで残す（D-253）。
       同じウィンドウのセッションは、どれも見たとみなす（見分けられるのはウィンドウまで）。
       グループの設定を「表示しない」にしたセッションは、見たことにしない #>
    param([hashtable]$Marks, [hashtable]$State, [string]$ForegroundTitle, [long]$ForegroundWindow = 0, $LastInput = $null,
        [int]$LocalMode = 2, [int]$OrcaMode = 2)
    $keys = @()
    if ($null -eq $LastInput) { return $keys }
    foreach ($k in @($Marks.Keys)) {
        $e = $State[$k]
        if (-not $e -or -not (Test-EntryPending $e)) { continue }
        if ((Get-EntryMode -Entry $e -LocalMode $LocalMode -OrcaMode $OrcaMode) -le 0) { continue }
        $at = $e.AlertAt
        if (-not $at) { $at = $e.Since }
        if (-not $at -or [datetime]$LastInput -le [datetime]$at) { continue }
        if (Test-FlashMarkForeground -Mark $Marks[$k] -ForegroundTitle $ForegroundTitle -ForegroundWindow $ForegroundWindow) { $keys += [string]$k }
    }
    return $keys
}

function Format-Elapsed {
    param([TimeSpan]$Span)
    if ($Span.TotalSeconds -lt 60) { return Get-AndonText 'time.seconds' ([int][Math]::Floor($Span.TotalSeconds)) }
    if ($Span.TotalMinutes -lt 60) { return Get-AndonText 'time.minutes' ([int][Math]::Floor($Span.TotalMinutes)) }
    return Get-AndonText 'time.hoursMinutes' ([int][Math]::Floor($Span.TotalHours)), $Span.Minutes
}

function Get-ClaudeConfigDir {
    if ($env:CLAUDE_CONFIG_DIR) { return $env:CLAUDE_CONFIG_DIR }
    return Join-Path $env:USERPROFILE '.claude'
}

function Test-ClaudePollDue {
    param([string]$ClaudeExe, [string]$Signature, $Previous, [datetime]$Now, [datetime]$NextPoll)
    return [bool]$ClaudeExe -and ($Signature -ne $Previous -or $Now -ge $NextPoll)
}

function Get-SessionSignature {
    <# sessions/*.json の名前と更新時刻だけで作る署名。中身は読まない。*.key は対象にしない #>
    param([string]$Path)
    if (-not [IO.Directory]::Exists($Path)) { return '' }
    $parts = foreach ($f in [IO.Directory]::GetFiles($Path, '*.json')) {
        '{0}:{1}' -f [IO.Path]::GetFileName($f), [IO.File]::GetLastWriteTimeUtc($f).Ticks
    }
    return ($parts | Sort-Object) -join '|'
}

# ---------------------------------------------------------------------------
# dev サーバーの見分け（D-171、D-172）。返事が終わって裏のシェルだけが動いている（shell の）セッションで、
# 裏のシェルの全部の下に TCP で待ち受けるプロセスがあれば、dev サーバー（だけが動いている）とみなす（D-173）
# ---------------------------------------------------------------------------

# Claude Code が裏のシェルとして動かすもの（Bash のツールと、PowerShell のツールのうち cmd.exe を挟まないもの）。
# cmd.exe は、下で PowerShell が動いているとき（PowerShell のツール）だけ数える（D-173）
$script:ShellProcessNames = @('bash.exe', 'sh.exe', 'pwsh.exe', 'powershell.exe')
$script:PowerShellProcessNames = @('pwsh.exe', 'powershell.exe')

function New-ProcessIndex {
    <# $Processes（ProcessId、ParentProcessId、Name、CreationDate を持つもの）を、PID からプロセス（ById）と、
       親の PID から子の一覧（Children）に引けるようにする #>
    param([object[]]$Processes)
    $byId = @{}
    $children = @{}
    foreach ($p in $Processes) {
        if ($null -eq $p) { continue }
        $id = [int]$p.ProcessId
        $byId[$id] = $p
        $parent = [int]$p.ParentProcessId
        if ($parent -eq $id) { continue }
        if (-not $children.ContainsKey($parent)) { $children[$parent] = New-Object System.Collections.ArrayList }
        [void]$children[$parent].Add($p)
    }
    return [pscustomobject]@{ ById = $byId; Children = $children }
}

function Get-ChildProcess {
    <# $Parent の子のうち、$Parent より後に起動したもの。親より前に起動したものは子として扱わない（PID の使い回し。
       Get-ProcessDescendant と同じ）。起動時刻が分からないものも扱わない #>
    param($Index, $Parent)
    $id = [int]$Parent.ProcessId
    if ($null -eq $Parent.CreationDate -or -not $Index.Children.ContainsKey($id)) { return @() }
    return @($Index.Children[$id] | Where-Object { $null -ne $_.CreationDate -and $_.CreationDate -ge $Parent.CreationDate })
}

function Get-BackgroundShell {
    <# セッションのプロセス $Session の直下の、Claude Code の裏のシェル。bash.exe などと、下で pwsh.exe か powershell.exe が動いている
       cmd.exe（PowerShell のツール）。下で node などが動いている cmd.exe（cmd /c npx で起動した MCP サーバーなど）は含めない（D-173） #>
    param($Index, $Session)
    $result = @()
    foreach ($c in @(Get-ChildProcess -Index $Index -Parent $Session)) {
        $name = [string]$c.Name
        if ($script:ShellProcessNames -contains $name) { $result += $c; continue }
        if ($name -ieq 'cmd.exe' -and
            @(Get-ChildProcess -Index $Index -Parent $c | Where-Object { $script:PowerShellProcessNames -contains [string]$_.Name }).Count -gt 0) {
            $result += $c
        }
    }
    return $result   # 呼ぶ側で @() に包む
}

function Test-ProcessTreeListening {
    <# $Root とその子孫に、$Listening（PID -> $true）があるか #>
    param($Index, $Root, [hashtable]$Listening)
    $queue = New-Object System.Collections.Queue
    $queue.Enqueue($Root)
    $seen = @{}
    while ($queue.Count -gt 0) {
        $p = $queue.Dequeue()
        $id = [int]$p.ProcessId
        if ($seen.ContainsKey($id)) { continue }
        $seen[$id] = $true
        if ($Listening.ContainsKey($id)) { return $true }
        foreach ($c in @(Get-ChildProcess -Index $Index -Parent $p)) { $queue.Enqueue($c) }
    }
    return $false
}

function Test-ServerShell {
    <# セッションのプロセス $SessionId の裏のシェル（Get-BackgroundShell）が 1 つ以上あり、その全部の下に、$Listening（PID -> $true。
       TCP で待ち受けるポートの持ち主）があれば $true（dev サーバーだけが動いている。D-173）。ビルドなど、待ち受けないシェルも動いていれば $false。
       $Index（New-ProcessIndex）を渡さなければ、$Processes から作る #>
    param([object[]]$Processes, [hashtable]$Listening, [int]$SessionId, $Index = $null)
    if ($null -eq $Index) { $Index = New-ProcessIndex -Processes $Processes }
    $self = $Index.ById[$SessionId]
    if ($null -eq $self -or $null -eq $self.CreationDate) { return $false }
    $shells = @(Get-BackgroundShell -Index $Index -Session $self)
    if ($shells.Count -eq 0) { return $false }
    foreach ($shell in $shells) {
        if (-not (Test-ProcessTreeListening -Index $Index -Root $shell -Listening $Listening)) { return $false }
    }
    return $true
}

function Get-ShellIdleChoice {
    <# shell のセッションを、確認したあと待機として出すか。行の右クリックで選んでいれば（ShellOverride）それ、なければ、
       トレイのメニュー（$AutoIdle）がオンで、dev サーバーがある（Server）とき #>
    param($Entry, [bool]$AutoIdle)
    if ($null -ne $Entry.ShellOverride) { return [bool]$Entry.ShellOverride }
    return ($AutoIdle -and $Entry.Server -eq $true)
}

function Update-ShellIdle {
    <# セッションごとに、確認したあと待機として出すか（ShellIdle）を決め直す。shell でないセッションは $false #>
    param([object[]]$Entries, [bool]$AutoIdle)
    foreach ($e in $Entries) {
        if ($null -eq $e) { continue }
        $e.ShellIdle = ($e.Status -eq 'shell' -and (Get-ShellIdleChoice -Entry $e -AutoIdle $AutoIdle))
    }
}

function Update-ServerShells {
    <# shell のセッションごとに、dev サーバーがあるか（Test-ServerShell）を見て Server に入れる。shell でないセッションは $null にする。
       shell のセッションがなければ、何も調べない（$GetProcesses と $GetListening を呼ばない）。調べられなければ、前の値のまま #>
    param([object[]]$Entries, [scriptblock]$GetProcesses, [scriptblock]$GetListening)
    $shells = @()
    foreach ($e in $Entries) {
        if ($null -eq $e) { continue }
        if ($e.Status -eq 'shell' -and [string]$e.Key -match '^[1-9][0-9]{0,9}\z') { $shells += $e }
        elseif ($e.Status -ne 'shell') { $e.Server = $null }
    }
    if ($shells.Count -eq 0) { return }
    try {
        $procs = @(& $GetProcesses)
        $listening = @{}
        foreach ($id in @(& $GetListening)) { $listening[[int]$id] = $true }
    }
    catch { return }
    $index = New-ProcessIndex -Processes $procs   # 1 回の取り込みで 1 回だけ作る
    foreach ($e in $shells) { $e.Server = Test-ServerShell -Processes $procs -Listening $listening -SessionId ([int]$e.Key) -Index $index }
}

function Initialize-ShellProbeType {
    <# プロセスの一覧と、TCP で待ち受けるポートの持ち主を取る型（AndonShellProbe）を定義する。Get-NetTCPConnection と Win32_Process は
       それぞれ 0.3 秒以上かかり、状態の取り込み（画面の処理と同じ流れ）が固まるので、Windows の API を直に呼ぶ。
       Windows PowerShell 5.1 は C# 5 でコンパイルするので、それより新しい書き方を使わない #>
    if ('AndonShellProbe' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class AndonProcessInfo {
    public int ProcessId;
    public int ParentProcessId;
    public string Name;
    public DateTime? CreationDate;
}
public static class AndonShellProbe {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct ProcessEntry {
        public uint dwSize; public uint cntUsage; public uint th32ProcessID; public IntPtr th32DefaultHeapID; public uint th32ModuleID;
        public uint cntThreads; public uint th32ParentProcessID; public int pcPriClassBase; public uint dwFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string szExeFile;
    }
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr CreateToolhelp32Snapshot(uint flags, uint pid);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool Process32FirstW(IntPtr snapshot, ref ProcessEntry entry);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool Process32NextW(IntPtr snapshot, ref ProcessEntry entry);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll")] static extern bool GetProcessTimes(IntPtr process, out long creation, out long exit, out long kernel, out long user);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    [DllImport("iphlpapi.dll")] static extern uint GetExtendedTcpTable(IntPtr table, ref int size, bool order, int family, int tableClass, uint reserved);

    // プロセスの PID、親の PID、名前、起動時刻（開けないプロセスは null）
    public static List<AndonProcessInfo> GetProcesses() {
        List<AndonProcessInfo> list = new List<AndonProcessInfo>();
        IntPtr snapshot = CreateToolhelp32Snapshot(2, 0);   // TH32CS_SNAPPROCESS
        if (snapshot == IntPtr.Zero || snapshot == new IntPtr(-1)) throw new InvalidOperationException("CreateToolhelp32Snapshot");
        try {
            ProcessEntry entry = new ProcessEntry();
            entry.dwSize = (uint)Marshal.SizeOf(typeof(ProcessEntry));
            if (!Process32FirstW(snapshot, ref entry)) return list;
            do {
                AndonProcessInfo p = new AndonProcessInfo();
                p.ProcessId = (int)entry.th32ProcessID;
                p.ParentProcessId = (int)entry.th32ParentProcessID;
                p.Name = entry.szExeFile;
                IntPtr h = OpenProcess(0x1000, false, entry.th32ProcessID);   // PROCESS_QUERY_LIMITED_INFORMATION
                if (h != IntPtr.Zero) {
                    long creation, exit, kernel, user;
                    if (GetProcessTimes(h, out creation, out exit, out kernel, out user) && creation > 0) p.CreationDate = DateTime.FromFileTime(creation);
                    CloseHandle(h);
                }
                list.Add(p);
            } while (Process32NextW(snapshot, ref entry));
        }
        finally { CloseHandle(snapshot); }
        return list;
    }

    // TCP で待ち受けている（LISTEN の）ポートの持ち主の PID。IPv4 と IPv6
    public static int[] GetListeningProcessIds() {
        Dictionary<int, bool> ids = new Dictionary<int, bool>();
        Collect(ids, 2, 24, 20);    // AF_INET: MIB_TCPROW_OWNER_PID（6 つの DWORD。最後が PID）
        Collect(ids, 23, 56, 52);   // AF_INET6: MIB_TCP6ROW_OWNER_PID（56 バイト。最後が PID）
        int[] result = new int[ids.Count];
        ids.Keys.CopyTo(result, 0);
        return result;
    }

    static void Collect(Dictionary<int, bool> ids, int family, int rowSize, int pidOffset) {
        int size = 0;
        GetExtendedTcpTable(IntPtr.Zero, ref size, false, family, 3, 0);   // TCP_TABLE_OWNER_PID_LISTENER
        for (int attempt = 0; attempt < 4; attempt++) {
            if (size < 4) size = 4;
            IntPtr buffer = Marshal.AllocHGlobal(size);
            try {
                uint result = GetExtendedTcpTable(buffer, ref size, false, family, 3, 0);
                if (result == 122) continue;   // ERROR_INSUFFICIENT_BUFFER。size が新しい大きさになる
                if (result != 0) throw new InvalidOperationException("GetExtendedTcpTable " + result);
                int count = Marshal.ReadInt32(buffer);
                for (int i = 0; i < count; i++) {
                    int pid = Marshal.ReadInt32(buffer, 4 + i * rowSize + pidOffset);
                    if (pid > 4) ids[pid] = true;   // 0（Idle）と 4（System）は除く
                }
                return;
            }
            finally { Marshal.FreeHGlobal(buffer); }
        }
        throw new InvalidOperationException("GetExtendedTcpTable: buffer");
    }
}
'@
}

# ---------------------------------------------------------------------------
# VS Code のウィンドウの特定
# ---------------------------------------------------------------------------

function Test-PathUnder {
    param([string]$Path, [string]$Root)
    $p = $Path.TrimEnd('\')
    $r = $Root.TrimEnd('\')
    return ($p -ieq $r) -or $p.StartsWith($r + '\', [StringComparison]::OrdinalIgnoreCase)
}

function ConvertFrom-Jsonc {
    <# JSONC（コメントと末尾のカンマを許す JSON。*.code-workspace の形式）を読む。文字列の中は変えない #>
    param([string]$Text)
    $keepStrings = {
        param($m)
        if ($m.Value.StartsWith('"')) { return $m.Value }
        return ''
    }
    # コメントを先に消す。カンマの後にコメントが続くと、末尾のカンマと判定できないため
    $json = [regex]::Replace($Text, '"(?:[^"\\]|\\.)*"|//[^\r\n]*|/\*[\s\S]*?\*/', $keepStrings)
    $json = [regex]::Replace($json, '"(?:[^"\\]|\\.)*"|,(?=\s*[\]}])', $keepStrings)
    return ConvertFrom-Json -InputObject $json -ErrorAction Stop
}

function Get-WorkspaceFolders {
    <# *.code-workspace の folders[].path を絶対パスで返す。読めなければ空 #>
    param([string]$Path)
    $dir = Split-Path -Parent $Path
    $text = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    if (-not $text) { return @() }
    try { $workspace = ConvertFrom-Jsonc $text } catch { return @() }
    $result = @()
    foreach ($folder in @(Get-JsonValue $workspace 'folders')) {
        if ($null -eq $folder) { continue }
        $p = Get-JsonValue $folder 'path'   # リモートの uri だけを持つものは扱わない
        if (-not $p) { continue }
        try { $result += [IO.Path]::GetFullPath([IO.Path]::Combine($dir, [string]$p)) } catch { }
    }
    return $result
}

function Get-WorkspaceFile {
    <# フォルダの直下にある *.code-workspace を名前順に返す #>
    param([string]$Dir)
    return @(Get-ChildItem -LiteralPath $Dir -Filter '*.code-workspace' -File -ErrorAction SilentlyContinue |
            Sort-Object Name)
}

function Resolve-VSCodeTarget {
    <# セッションの作業フォルダから、`code` で開く対象（*.code-workspace かフォルダ）を決める #>
    param([string]$Cwd)
    # Claude が作る worktree（<repo>\.claude\worktrees\<name>）は元の repository として扱う
    $base = $Cwd -replace '\\\.claude\\worktrees\\.*$', ''

    # repository の root。git の外なら作業フォルダそのもの。
    # これより上の階層にある workspace は、無関係な物（ダウンロードした物など）を開かないよう、手順 1 では使わない
    $top = $base
    $dir = $base
    while ($dir) {
        if (Test-Path -LiteralPath (Join-Path $dir '.git')) { $top = $dir; break }
        $dir = Split-Path -Parent $dir
    }

    # 1) 作業フォルダから repository の root まで遡り、*.code-workspace があれば最も近いものを使う
    $dir = $base
    while ($dir) {
        $ws = Get-WorkspaceFile -Dir $dir | Select-Object -First 1
        if ($ws) { return $ws.FullName }
        if ($dir -ieq $top) { break }
        $dir = Split-Path -Parent $dir
    }

    # 2) repository の親フォルダと、その隣のフォルダにある *.code-workspace のうち、folders に repository
    #    （または作業フォルダを含む、その中のフォルダ）を挙げているものを使う（multi-root）。
    #    親フォルダ全体（".." など）のように repository より広いフォルダは数えない。隣の repository の workspace が
    #    すべての兄弟フォルダを取ってしまわないようにするため。複数あれば、作業フォルダに最も近いフォルダを挙げているもの
    $parent = Split-Path -Parent $top
    if ($parent) {
        $candidates = @(Get-WorkspaceFile -Dir $parent) +
            @(Get-ChildItem -LiteralPath $parent -Directory -ErrorAction SilentlyContinue | Sort-Object Name |
                ForEach-Object { Get-WorkspaceFile -Dir $_.FullName })
        $best = $null
        $bestLength = -1
        foreach ($ws in $candidates) {
            foreach ($folder in (Get-WorkspaceFolders -Path $ws.FullName)) {
                if ((Test-PathUnder -Path $base -Root $folder) -and (Test-PathUnder -Path $folder -Root $top)) {
                    $length = $folder.TrimEnd('\').Length
                    if ($length -gt $bestLength) { $best = $ws.FullName; $bestLength = $length }
                }
            }
        }
        if ($best) { return $best }
    }

    # 3) 見つからなければ repository の root（git の外なら作業フォルダ）を開く。
    #    サブフォルダを開くと、root を開いている既存のウィンドウではなく新しいウィンドウになるため
    return $top
}

function Find-VSCodeTarget {
    <# クリックのたびに決め直す（後から作った workspace もすぐ反映される） #>
    param([string]$Cwd)
    if (-not $Cwd) { return $null }
    return Resolve-VSCodeTarget -Cwd $Cwd
}

function Get-ListTopIndex {
    <# 一覧の中身を変えたあと、一番上に見せる行の番号。変える前に一番上に見えていたセッション（$TopKey）を、一番上に保つ。
       そのセッションが消えていれば、同じ行数の位置（$TopIndex。届かなければ最後の行）。
       先頭を見ていたときは先頭のままにする。上に増えた行（新しい待ちなど）が見えるように（D-235） #>
    param([string[]]$Keys, [string]$TopKey, [int]$TopIndex)
    if ($TopIndex -le 0 -or -not $Keys) { return 0 }
    $i = [Array]::IndexOf($Keys, $TopKey)
    if ($i -ge 0) { return $i }
    return [Math]::Min($TopIndex, $Keys.Count - 1)
}

function Set-ListRows {
    <# 一覧（ListView）の行を、$Rows（上から順の Key、Texts、Back、Fore、Bold）に合わせる。Back と Fore は、Empty なら一覧の色。
       行を消して入れ直すと、スクロールバーのつまみが先頭へ動いて戻るのが見えるので、今ある行を使い、変わったところだけを書き換える。
       数が違えば、末尾で足すか消す（D-237）。$SelectedKey の行があれば、その行を選んでおく #>
    param($List, [object[]]$Rows, [string]$SelectedKey, $BoldFont)
    $selected = -1
    for ($i = 0; $i -lt $Rows.Count; $i++) {
        $row = $Rows[$i]
        $isNew = $i -ge $List.Items.Count
        if ($isNew) { $item = New-Object System.Windows.Forms.ListViewItem(, [string[]]$row.Texts) }
        else {
            $item = $List.Items[$i]
            for ($j = 0; $j -lt $row.Texts.Count; $j++) {
                if ($item.SubItems[$j].Text -cne $row.Texts[$j]) { $item.SubItems[$j].Text = $row.Texts[$j] }
            }
        }
        $item.Tag = $row.Key
        $shown = $row.Back
        if ($shown.IsEmpty) { $shown = $List.BackColor }
        if ($item.BackColor.ToArgb() -ne $shown.ToArgb()) { $item.BackColor = $row.Back }
        $shown = $row.Fore
        if ($shown.IsEmpty) { $shown = $List.ForeColor }
        if ($item.ForeColor.ToArgb() -ne $shown.ToArgb()) { $item.ForeColor = $row.Fore }
        if ([object]::ReferenceEquals($item.Font, $BoldFont) -ne $row.Bold) {
            if ($row.Bold) { $item.Font = $BoldFont } else { $item.Font = $null }   # $null なら一覧の字
        }
        if ($isNew) { [void]$List.Items.Add($item) }
        if ($SelectedKey -and $row.Key -ceq $SelectedKey) { $selected = $i }
    }
    while ($List.Items.Count -gt $Rows.Count) { $List.Items.RemoveAt($List.Items.Count - 1) }
    $current = -1
    if ($List.SelectedIndices.Count -gt 0) { $current = $List.SelectedIndices[0] }
    if ($current -ne $selected) {
        $List.SelectedIndices.Clear()
        if ($selected -ge 0) { $List.Items[$selected].Selected = $true; $List.Items[$selected].Focused = $true }
    }
}

function Get-VSCodeRootName {
    <# VS Code がウィンドウの題名に出す、開いているものの名前。workspace はファイル名から拡張子を除いたもの、
       フォルダはフォルダ名。ドライブの直下（C:\）は C:（VS Code は c: と出す）。分からなければ $null #>
    param([string]$Target)
    if (-not $Target) { return $null }
    $folder = $Target.TrimEnd('\')
    if ($Target -imatch '\.code-workspace$') { $name = [IO.Path]::GetFileNameWithoutExtension($Target) }
    elseif ($folder -match '^[A-Za-z]:\z') { $name = $folder }   # Split-Path -Leaf は、そのドライブの今のフォルダの名前を返す
    else { $name = Split-Path -Leaf $folder }
    if (-not $name) { return $null }
    return $name
}

function Test-VSCodeWindowTitle {
    <# VS Code のウィンドウの題名に、開いているものの名前（Get-VSCodeRootName）が入っているか。
       題名は既定で「ファイル - 名前 - Visual Studio Code」で、workspace は「名前 (Workspace)」と出る。
       名前とアプリの名前のほかにも何かあるときは、先頭（エディタで開いているファイル）は見ない。
       名前に「 - 」が入っていれば、題名も、同じ数だけ続けて比べる #>
    param([string]$Title, [string]$RootName)
    if (-not $Title -or -not $RootName) { return $false }
    $parts = @($Title -split ' - ' | ForEach-Object { $_.Trim() })
    $nameParts = @($RootName -split ' - ' | ForEach-Object { $_.Trim() })
    $name = $nameParts -join ' - '
    $first = 0
    if ($parts.Count -ge $nameParts.Count + 2) { $first = 1 }
    for ($i = $first; $i + $nameParts.Count -le $parts.Count; $i++) {
        $p = $parts[$i..($i + $nameParts.Count - 1)] -join ' - '
        if ($p -ieq $name -or $p.StartsWith($name + ' (', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Find-CodeCmd {
    $cmd = Get-Command code.cmd -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    foreach ($candidate in @(
            (Join-Path $env:LOCALAPPDATA 'Programs\Microsoft VS Code\bin\code.cmd'),
            (Join-Path $env:ProgramFiles 'Microsoft VS Code\bin\code.cmd'))) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return $null
}

function Find-CodeExe {
    <# code.cmd（<VS Code>\bin\code.cmd）の隣の Code.exe を返す。なければ $null #>
    param([string]$CodeCmd)
    if (-not $CodeCmd) { return $null }
    $exe = Join-Path (Split-Path -Parent (Split-Path -Parent $CodeCmd)) 'Code.exe'
    if (Test-Path -LiteralPath $exe -PathType Leaf) { return $exe }
    return $null
}

function ConvertTo-ArgumentString {
    <# 1 つの引数を、CommandLineToArgvW の規則で元に戻る形に引用する。
       Windows のパスは " を含まないので、閉じる " の直前の \ を重ねるだけでよい（"C:\" は C:" になってしまう） #>
    param([string]$Value)
    return '"' + ($Value -replace '(\\+)$', '$1$1') + '"'
}

function Start-VSCode {
    <# VS Code に workspace かフォルダを開かせる。開いているウィンドウがあれば、VS Code がそれを前面に出す #>
    param([string]$Target, [string]$CodeExe, [string]$CodeCmd)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.UseShellExecute = $false
    $psi.WorkingDirectory = $env:USERPROFILE
    $psi.Arguments = ConvertTo-ArgumentString $Target
    if ($CodeExe) {
        # code.cmd は cmd.exe を通るので、パスの %VAR% が展開されてしまう。Code.exe に直接渡す
        $psi.FileName = $CodeExe
        # 引き継ぐと Code.exe が Node として動き、パスをスクリプトとして実行しようとする
        $psi.EnvironmentVariables.Remove('ELECTRON_RUN_AS_NODE')
    }
    else {
        $psi.FileName = $CodeCmd
        $psi.CreateNoWindow = $true
    }
    $p = [Diagnostics.Process]::Start($psi)
    if ($p) { $p.Dispose() }
}

# ---------------------------------------------------------------------------
# セッションを映しているウィンドウの特定（VS Code の外のターミナル）
# ---------------------------------------------------------------------------

function Find-SessionConsoleWindow {
    <# セッション（PID $Id）を映しているウィンドウを、プロセスの一覧（ProcessId、ParentProcessId、CreationDate、Name）と、
       コンソールのウィンドウの一覧（Get-ConsoleWindowList）から探す。見つからなければ $null。
       セッションから親へたどり、最初にコンソールのウィンドウを持つプロセスで決める。Windows は、コンソールのウィンドウを、
       そのコンソールを作ったプロセス（シェルなど）のものとして返すため。
       - ConsoleWindowClass（conhost が自分で描くコンソール）は、そのウィンドウ
       - PseudoConsoleWindow（Windows Terminal や VS Code のターミナルが持つ、隠れたウィンドウ）は、その持ち主（映しているウィンドウ）
       見えていないウィンドウと、持ち主のない PseudoConsoleWindow は、映しているウィンドウが分からないので $null（それより上はたどらない）。
       ただし、Orca の区画（ターミナル）は、持ち主のない PseudoConsoleWindow を持つ。そのときは、さらに親へたどり、先祖に
       見えるウィンドウを持つ Orca（$AppWindows にあるもの）がいれば、その Orca のウィンドウにする（Find-OrcaWindow。D-131）。
       たどる途中で VS Code（$CodeProcessName）に着いたら、VS Code が動かしているセッション（拡張機能のパネルなど）なので $null。
       親は、子より前に起動したものだけをたどる（終わった親の PID が使い回されていても、無関係なプロセスをたどらない）。
       見つかれば、Handle（前面に出すウィンドウ）と、そのウィンドウが VS Code のものか（IsCode）と、Orca のウィンドウなら
       その Orca.exe のパス（OrcaPath。Orca の CLI を探すのに使う。Orca でなければ $null）を返す。
       親のプロセスでは決めない。VS Code のターミナルから別のウィンドウ（Windows Terminal など）で開いたシェルは、親をたどると
       VS Code に着くが、映しているのはそのウィンドウのため #>
    param([object[]]$Processes, [object[]]$Windows, [int]$Id, [string]$CodeProcessName = 'Code', [object[]]$AppWindows = @())
    $byId = @{}
    foreach ($p in $Processes) { if ($null -ne $p) { $byId[[int]$p.ProcessId] = $p } }
    $cur = $byId[$Id]
    for ($depth = 0; $cur -and $depth -lt 32; $depth++) {
        $curId = [int]$cur.ProcessId
        if ($depth -gt 0 -and [IO.Path]::GetFileNameWithoutExtension([string]$cur.Name) -ieq $CodeProcessName) { return $null }
        foreach ($w in $Windows) {
            if ($null -eq $w -or [int]$w.ProcessId -ne $curId) { continue }
            if ($w.ClassName -eq 'ConsoleWindowClass') {
                if (-not $w.Visible) { return $null }
                return [pscustomobject]@{ Handle = [long]$w.Handle; IsCode = $false; OrcaPath = $null }
            }
            if ($w.ClassName -eq 'PseudoConsoleWindow') {
                if (-not [long]$w.OwnerHandle -or -not $w.OwnerVisible) {
                    return Find-OrcaWindow -ById $byId -Start $cur -AppWindows $AppWindows -CodeProcessName $CodeProcessName
                }
                $owner = $byId[[int]$w.OwnerProcessId]
                $isCode = [bool]($owner -and [IO.Path]::GetFileNameWithoutExtension([string]$owner.Name) -ieq $CodeProcessName)
                # 持ち主が Orca のウィンドウなら（Orca が区画のコンソールに持ち主を付けるようになったとき）、タブも選べるようにする
                $orcaPath = $null
                if ($owner -and [IO.Path]::GetFileNameWithoutExtension([string]$owner.Name) -ieq $script:OrcaProcessName) {
                    foreach ($a in $AppWindows) {
                        if ($a -and [int]$a.ProcessId -eq [int]$owner.ProcessId) { $orcaPath = [string]$a.Path; break }
                    }
                }
                return [pscustomobject]@{ Handle = [long]$w.OwnerHandle; IsCode = $isCode; OrcaPath = $orcaPath }
            }
        }
        # Orca がコンソールを持たせずに起動したセッション（Orca がチャットの形で動かすエージェントなど）は、コンソールのウィンドウより
        # 先に Orca に着く。見えるウィンドウを持つ Orca（$AppWindows にあるもの）なら、そのウィンドウにする（D-165）。
        # 区画を動かす Orca（daemon-host）はウィンドウを持たないので、その親（Orca の本体）まで、たどり続ける
        if ($depth -gt 0 -and [IO.Path]::GetFileNameWithoutExtension([string]$cur.Name) -ieq $script:OrcaProcessName) {
            foreach ($a in $AppWindows) {
                if ($a -and [int]$a.ProcessId -eq $curId -and [long]$a.Handle) {
                    return [pscustomobject]@{ Handle = [long]$a.Handle; IsCode = $false; OrcaPath = [string]$a.Path }
                }
            }
        }
        $parent = $byId[[int]$cur.ParentProcessId]
        if (-not (Test-ParentProcess -Child $cur -Parent $parent)) { return $null }
        $cur = $parent
    }
    return $null
}

function Test-ParentProcess {
    <# $Parent が $Child の親としてたどってよいプロセスか。子より後に起動した「親」は、終わった親の PID の使い回しなので、たどらない #>
    param($Child, $Parent)
    return [bool]($Parent -and [int]$Parent.ProcessId -ne [int]$Child.ProcessId -and $null -ne $Child.CreationDate -and
        $null -ne $Parent.CreationDate -and $Parent.CreationDate -le $Child.CreationDate)
}

$script:OrcaProcessName = 'Orca'   # Orca のプロセス名（Orca.exe）

function Find-OrcaWindow {
    <# Orca の区画で動いているセッションの、Orca のウィンドウを探す（D-131）。$Start（持ち主のない PseudoConsoleWindow を持つ
       プロセス）から親へたどり、見えるウィンドウを持つ Orca のプロセス（$AppWindows にあるもの）に着けば、そのウィンドウを返す。
       区画を動かす Orca（daemon-host）はウィンドウを持たないので、その親（Orca の本体）まで、たどり続ける。
       Orca に着かなければ、映しているウィンドウが分からないので $null。たどる途中で VS Code に着いても $null。
       $ById は ProcessId -> プロセス。$AppWindows は Get-OrcaWindowList の形（ProcessId、Handle、Path） #>
    param([hashtable]$ById, $Start, [object[]]$AppWindows, [string]$CodeProcessName = 'Code')
    $cur = $Start
    for ($depth = 0; $cur -and $depth -lt 32; $depth++) {
        $name = [IO.Path]::GetFileNameWithoutExtension([string]$cur.Name)
        if ($depth -gt 0 -and $name -ieq $CodeProcessName) { return $null }
        if ($name -ieq $script:OrcaProcessName) {
            foreach ($a in $AppWindows) {
                if ($a -and [int]$a.ProcessId -eq [int]$cur.ProcessId -and [long]$a.Handle) {
                    return [pscustomobject]@{ Handle = [long]$a.Handle; IsCode = $false; OrcaPath = [string]$a.Path }
                }
            }
        }
        $parent = $ById[[int]$cur.ParentProcessId]
        if (-not (Test-ParentProcess -Child $cur -Parent $parent)) { return $null }
        $cur = $parent
    }
    return $null
}

function Initialize-SessionWindowType {
    <# コンソールのウィンドウを数え、ウィンドウを前面に出す型（AndonSessionWindow）を定義する。
       AndonNative と別の型にするのは、AndonAppId と同じ理由（同じセッションに前の版の型が残っていると、定義し直せない）。
       Windows PowerShell 5.1 は C# 5 でコンパイルするので、それより新しい書き方を使わない #>
    if ('AndonSessionWindow' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public class AndonConsoleWindow {
    public long Handle;
    public string ClassName;
    public int ProcessId;
    public bool Visible;
    public long OwnerHandle;
    public int OwnerProcessId;
    public bool OwnerVisible;
}
public static class AndonSessionWindow {
    delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumWindowsProc callback, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr hWnd, StringBuilder name, int max);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr hWnd, uint cmd);
    [DllImport("user32.dll")] static extern bool IsWindow(IntPtr hWnd);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr hWnd, int cmd);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr hWnd);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool AttachThreadInput(uint attach, uint attachTo, bool on);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();

    // コンソールのウィンドウ。ConsoleWindowClass は conhost が自分で描くコンソール、PseudoConsoleWindow は Windows Terminal や
    // VS Code のターミナルが持つ隠れたウィンドウ（持ち主が、映しているウィンドウ）。どちらも、コンソールを作ったプロセスのものとして返る
    public static List<AndonConsoleWindow> GetConsoleWindows() {
        List<AndonConsoleWindow> list = new List<AndonConsoleWindow>();
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            StringBuilder sb = new StringBuilder(256);
            GetClassName(h, sb, sb.Capacity);
            string cls = sb.ToString();
            if (cls != "ConsoleWindowClass" && cls != "PseudoConsoleWindow") return true;
            uint pid;
            GetWindowThreadProcessId(h, out pid);
            IntPtr owner = GetWindow(h, 4);   // GW_OWNER
            uint ownerPid = 0;
            if (owner != IntPtr.Zero) GetWindowThreadProcessId(owner, out ownerPid);
            AndonConsoleWindow w = new AndonConsoleWindow();
            w.Handle = h.ToInt64();
            w.ClassName = cls;
            w.ProcessId = (int)pid;
            w.Visible = IsWindowVisible(h);
            w.OwnerHandle = owner.ToInt64();
            w.OwnerProcessId = (int)ownerPid;
            w.OwnerVisible = owner != IntPtr.Zero && IsWindowVisible(owner);
            list.Add(w);
            return true;
        }, IntPtr.Zero);
        return list;
    }

    // ウィンドウを前面に出す。最小化していれば元に戻す。andon が前面にないとき（通知のクリックなど）は Windows が断ることがあるので、
    // 前面のウィンドウの入力に一時的につないでから、もう一度試す。前面に出せたら true
    public static bool Show(long handle) {
        IntPtr h = new IntPtr(handle);
        if (!IsWindow(h)) return false;
        if (IsIconic(h)) ShowWindow(h, 9);   // SW_RESTORE
        if (SetForegroundWindow(h) && GetForegroundWindow() == h) return true;
        IntPtr fg = GetForegroundWindow();
        uint unused;
        uint fgThread = fg == IntPtr.Zero ? 0u : GetWindowThreadProcessId(fg, out unused);
        uint self = GetCurrentThreadId();
        bool attached = fgThread != 0u && fgThread != self && AttachThreadInput(self, fgThread, true);
        try {
            BringWindowToTop(h);
            SetForegroundWindow(h);
        }
        finally {
            if (attached) AttachThreadInput(self, fgThread, false);
        }
        return GetForegroundWindow() == h;
    }
}
'@
}

function Get-ConsoleWindowList {
    <# コンソールのウィンドウ（ConsoleWindowClass と PseudoConsoleWindow）の一覧。Find-SessionConsoleWindow に渡す。
       1 件だけのときに配列でなくならないよう、呼ぶ側は @() で囲む #>
    Initialize-SessionWindowType
    return @([AndonSessionWindow]::GetConsoleWindows())
}

function Get-OrcaWindowList {
    <# Orca のプロセスのうち、見えるウィンドウ（MainWindowHandle）を持つものの一覧（ProcessId、Handle、Path）。
       Find-SessionConsoleWindow に渡す。Orca が動いていなければ空。1 件だけのときに配列でなくならないよう、呼ぶ側は @() で囲む。
       実行ファイルのパスが読めなければ、Path は $null（ウィンドウは前面に出せるが、CLI が見つからないのでタブは選ばない） #>
    $result = @()
    foreach ($p in @(Get-Process -Name $script:OrcaProcessName -ErrorAction SilentlyContinue)) {
        try {
            $h = $p.MainWindowHandle.ToInt64()
            if ($h -ne 0) {
                $path = $null
                try { $path = [string]$p.Path } catch { }
                $result += [pscustomobject]@{ ProcessId = [int]$p.Id; Handle = [long]$h; Path = $path }
            }
        }
        catch { }
        finally { $p.Dispose() }
    }
    return $result
}

function Get-SessionWindowProcessId {
    <# ウィンドウを探す起点のプロセス（Find-SessionConsoleWindow の $Id）。探さないセッションは 0。
       - Claude のセッションは、セッションのプロセス。background のセッション（claude agents --json の kind が interactive でないもの）は、
         起動したターミナルで動いていないので探さない（README のとおり、作業フォルダを VS Code で開く）。kind が分からなければ、
         対話のセッションとして探す
       - Codex のセッションは、Codex のプロセスがターミナルの中の codex.exe（HostKind が terminal）のときだけ、そのプロセス（D-127）。
         共有のデーモン（daemon）と VS Code の拡張機能（vscode）は、どのターミナルで動いているかが分からないので探さない
       - Orca のリモートのセッション（Kind が orca）は、この PC にプロセスがないので探さない #>
    param($Entry)
    if ($Entry.Kind -eq 'codex') {
        if ($Entry.HostKind -eq 'terminal' -and [int]$Entry.HostPid -gt 0) { return [int]$Entry.HostPid }
        return 0
    }
    if ($Entry.Kind -and $Entry.Kind -ne 'interactive') { return 0 }
    return [int]$Entry.Key
}

function Find-SessionWindow {
    <# 今のプロセスとウィンドウから、セッションを映しているウィンドウを探す（Find-SessionConsoleWindow）。見つからなければ $null。
       $Processes、$Windows、$AppWindows を渡せば、それを使う（点滅を始めるときに、何件かをまとめて調べるため）。
       どのセッションで探すかは Get-SessionWindowProcessId。Codex のプロセスは、起動時刻が記録と違えば（PID の使い回し）探さない #>
    param($Entry, [string]$CodeProcessName = 'Code', [object[]]$Processes = $null, [object[]]$Windows = $null, [object[]]$AppWindows = $null)
    $id = Get-SessionWindowProcessId $Entry
    if ($id -le 0) { return $null }
    if ($null -eq $Processes) {
        $Processes = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, CreationDate, Name -ErrorAction Stop)
    }
    if ($Entry.Kind -eq 'codex' -and [long]$Entry.HostStart -gt 0) {
        $self = @($Processes | Where-Object { $null -ne $_ -and [int]$_.ProcessId -eq $id }) | Select-Object -First 1
        if (-not $self -or $null -eq $self.CreationDate) { return $null }
        $start = ([datetime]$self.CreationDate).ToUniversalTime().Ticks
        if ([Math]::Abs($start - [long]$Entry.HostStart) -ge [TimeSpan]::TicksPerSecond) { return $null }
    }
    if ($null -eq $Windows) { $Windows = @(Get-ConsoleWindowList) }
    if ($null -eq $AppWindows) { $AppWindows = @(Get-OrcaWindowList) }
    return Find-SessionConsoleWindow -Processes $Processes -Windows $Windows -Id $id -CodeProcessName $CodeProcessName -AppWindows $AppWindows
}

# ---------------------------------------------------------------------------
# セッションのグループ（D-156〜D-162）。orca は Orca の区画のセッションとリモートのセッション、local はそれ以外のこの PC のセッション
# （メニューの名前は「ターミナルのセッション」）。グループごとに、表示して通知する（2）、表示するだけ（1）、表示しない（0）を選ぶ
# ---------------------------------------------------------------------------

$script:ModeNotify = 2   # 表示して通知する
$script:ModeShow = 1     # 表示するだけ（通知しない。点滅はさせる。D-137）
$script:ModeHide = 0     # 表示しない（一覧、件数、アイコンの色、点滅、通知のどれにも出さない。D-158）

function Test-OrcaAncestor {
    <# プロセス $Id から親へたどり、VS Code（$CodeProcessName）より先に Orca（Orca.exe。区画を動かす daemon-host も同じ名前）に
       着けば $true、着かなければ $false。$Id が一覧になければ $null（見分けられない）。ウィンドウは見ないので、Orca のウィンドウが
       見えなくても見分けられる。親は、子より前に起動したものだけをたどる（Test-ParentProcess）。$ById は ProcessId -> プロセス #>
    param([hashtable]$ById, [int]$Id, [string]$CodeProcessName = 'Code')
    $cur = $ById[$Id]
    if (-not $cur) { return $null }
    for ($depth = 0; $cur -and $depth -lt 32; $depth++) {
        if ($depth -gt 0) {
            $name = [IO.Path]::GetFileNameWithoutExtension([string]$cur.Name)
            if ($name -ieq $script:OrcaProcessName) { return $true }
            if ($name -ieq $CodeProcessName) { return $false }
        }
        $parent = $ById[[int]$cur.ParentProcessId]
        if (-not (Test-ParentProcess -Child $cur -Parent $parent)) { return $false }
        $cur = $parent
    }
    return $false
}

function Get-SessionGroup {
    <# セッションのグループ。orca か local。見分けられなければ unknown（表示して通知する。D-160）。
       - リモートのセッション（キーが orca: で始まる）は orca
       - Codex のセッションは、Codex のプロセスがターミナルの中の codex.exe（HostKind が terminal）なら、そのプロセスからたどる。
         共有のデーモン（daemon）と VS Code の拡張機能（vscode）で動くものは local。HostKind が分からなければ unknown
       - Claude のセッションは、セッションのプロセスからたどる（background のセッションも）
       $ById が $null なら、プロセスを見ずに決められるものだけを決め、ほかは $null（未判定）を返す #>
    param($Entry, [hashtable]$ById = $null, [string]$CodeProcessName = 'Code')
    if (Test-OrcaKey ([string]$Entry.Key)) { return 'orca' }
    $id = 0
    if ($Entry.Kind -eq 'codex') {
        if ($Entry.HostKind -eq 'daemon' -or $Entry.HostKind -eq 'vscode') { return 'local' }
        if ($Entry.HostKind -ne 'terminal' -or [int]$Entry.HostPid -le 0) { return 'unknown' }
        $id = [int]$Entry.HostPid
    }
    elseif (-not [int]::TryParse([string]$Entry.Key, [ref]$id) -or $id -le 0) { return 'unknown' }
    if ($null -eq $ById) { return $null }
    if ($Entry.Kind -eq 'codex' -and [long]$Entry.HostStart -gt 0) {
        # 起動時刻が記録と違えば、PID の使い回し（Find-SessionWindow と同じ）
        $self = $ById[$id]
        if (-not $self -or $null -eq $self.CreationDate) { return 'unknown' }
        $start = ([datetime]$self.CreationDate).ToUniversalTime().Ticks
        if ([Math]::Abs($start - [long]$Entry.HostStart) -ge [TimeSpan]::TicksPerSecond) { return 'unknown' }
    }
    $orca = Test-OrcaAncestor -ById $ById -Id $id -CodeProcessName $CodeProcessName
    if ($null -eq $orca) { return 'unknown' }
    if ($orca) { return 'orca' }
    return 'local'
}

function Update-SessionGroups {
    <# まだ見分けていないセッション（Group が $null）のグループを決めて覚える（Get-SessionGroup）。Codex は再開先が変わると
       Update-CodexState が未判定に戻す。プロセスの一覧（約 0.2 秒かかる）は、たどるものがあるときだけ 1 回取る。$Processes を渡せば
       それを使う（テスト用）。取れなければ、たどるものは未判定のまま残し、次の回に取り直す（それまでは表示して通知する。D-160）。
       グループを決めたものがあれば $true #>
    param([hashtable]$State, [string]$CodeProcessName = 'Code', [object[]]$Processes = $null)
    $todo = @(foreach ($e in @($State.Values)) { if ($null -ne $e -and $null -eq $e.Group) { $e } })
    if ($todo.Count -eq 0) { return $false }
    $changed = $false
    $walk = @()
    foreach ($e in $todo) {
        $g = Get-SessionGroup -Entry $e
        if ($null -eq $g) { $walk += $e } else { $e.Group = $g; $changed = $true }
    }
    if ($walk.Count -eq 0) { return $changed }
    if ($null -eq $Processes) {
        try { $Processes = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, CreationDate, Name -ErrorAction Stop) }
        catch { return $changed }
    }
    $byId = @{}
    foreach ($p in $Processes) { if ($null -ne $p) { $byId[[int]$p.ProcessId] = $p } }
    foreach ($e in $walk) {
        $e.Group = Get-SessionGroup -Entry $e -ById $byId -CodeProcessName $CodeProcessName
        $changed = $true
    }
    return $changed
}

function Get-EntryGroup {
    <# 設定を当てるグループ（orca か local）。リモートのセッションは、見分ける前でも orca。まだ見分けていないものと、
       見分けられなかったもの（unknown）は空 #>
    param($Entry)
    if (Test-OrcaKey ([string]$Entry.Key)) { return 'orca' }
    if ($Entry.Group -eq 'orca' -or $Entry.Group -eq 'local') { return [string]$Entry.Group }
    return ''
}

function Get-EntryMode {
    <# セッションの扱い（$script:ModeNotify、ModeShow、ModeHide）。グループの設定（$LocalMode、$OrcaMode）で決める。
       まだ見分けていないものと、見分けられなかったものは、表示して通知する（D-160） #>
    param($Entry, [int]$LocalMode = 2, [int]$OrcaMode = 2)
    switch (Get-EntryGroup $Entry) {
        'orca' { return $OrcaMode }
        'local' { return $LocalMode }
    }
    return $script:ModeNotify
}

function Get-QuietKeys {
    <# 通知に載せないセッション（キー -> $true）。グループの設定が「表示して通知する」でないもの。Get-AlertNotice の $Quiet に渡す #>
    param([object[]]$Entries, [int]$LocalMode = 2, [int]$OrcaMode = 2)
    $keys = @{}
    foreach ($e in @($Entries)) {
        if ($null -ne $e -and (Get-EntryMode -Entry $e -LocalMode $LocalMode -OrcaMode $OrcaMode) -lt $script:ModeNotify) { $keys[[string]$e.Key] = $true }
    }
    return $keys
}

function Clear-GroupUnread {
    <# 「表示しない」から戻したグループ（$Group）の、隠していたあいだに完了したセッションを既読にする（待機として出す。D-161 の 5）。
       待ちとエラーは今の状態なので、そのまま（赤く出す）。無視した行も、そのまま（戻したときに完了として出す）。既読にしたものがあれば $true #>
    param([object[]]$Entries, [string]$Group)
    $changed = $false
    foreach ($e in @($Entries)) {
        if ($null -eq $e -or (Get-EntryGroup $e) -ne $Group -or (Test-EntryAsking $e) -or (Test-EntryIgnored $e) -or -not $e.Unread) { continue }
        $e.Unread = $false
        $changed = $true
    }
    return $changed
}

function Get-SessionModes {
    <# 設定（Read-AndonSettings の結果）から、グループの扱いを決める。ターミナルのセッション（LocalSessions）は、覚えていなければ
       表示して通知する（これまでと同じ）。Orca のセッション（OrcaSessions）は、覚えていなければ 0.3.2 の「Orca のセッションも
       通知する」（OrcaNotify）から引き継ぐ。選んでいれば表示して通知する、そうでなければ表示するだけ（D-140、D-161 の 2） #>
    param($Settings)
    $local = $script:ModeNotify
    $orca = $script:ModeShow
    if ($null -ne $Settings.LocalSessions) { $local = [int]$Settings.LocalSessions }
    if ($null -ne $Settings.OrcaSessions) { $orca = [int]$Settings.OrcaSessions }
    elseif ($Settings.OrcaNotify -eq $true) { $orca = $script:ModeNotify }
    return [pscustomobject]@{ Local = $local; Orca = $orca }
}

function Get-SessionAgent {
    <# Orca がターミナルに付けるエージェントの種類（orca terminal list --json の agentIdentity）のうち、このセッションのもの。
       一覧の印（Get-AgentLabel）も、これで決める #>
    param($Entry)
    if ($Entry.Kind -eq 'codex' -or $Entry.Agent -eq 'codex') { return 'codex' }
    return 'claude'
}

function Get-AgentLabel {
    <# 一覧に付ける、セッションが Claude Code か Codex かの印（D-175、D-176）。Codex なら Codex、それ以外は Claude #>
    param($Entry)
    if ((Get-SessionAgent $Entry) -eq 'codex') { return 'Codex' }
    return 'Claude'
}

function Get-HorizontalName {
    <# 横の一覧の「セッション」の列の文。印（Get-AgentLabel）を名前の前に付ける（「Claude · 名前」。D-179 の 2）。
       名前がなければ（空白だけも）、印だけ #>
    param([string]$Name, [string]$Label)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $Label }
    return '{0} · {1}' -f $Label, $Name
}

function ConvertFrom-OrcaTerminalList {
    <# orca terminal list --json の出力から、ターミナルの一覧（result.terminals）を返す。ok でなければ、読めなければ例外。
       一覧が切れていれば（result.truncated）も例外。同じ worktree の 2 つ目が切れて 1 つに見え、別のタブを選ぶおそれがあるため #>
    param([string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { throw (Get-AndonText 'error.outputEmpty' 'orca terminal list --json') }
    $start = $Json.IndexOf('{')
    $end = $Json.LastIndexOf('}')
    if ($start -lt 0 -or $end -lt $start) { throw (Get-AndonText 'error.outputNotJson' 'orca terminal list --json') }
    $o = ConvertFrom-Json -InputObject $Json.Substring($start, $end - $start + 1) -ErrorAction Stop
    if ((Get-JsonValue $o 'ok') -ne $true) { throw (Get-AndonText 'error.commandFailed' 'orca terminal list --json') }
    $result = Get-JsonValue $o 'result'
    if ((Get-JsonValue $result 'truncated') -eq $true) { throw (Get-AndonText 'error.listTruncated' 'orca terminal list --json') }
    return , @(foreach ($t in @(Get-JsonValue $result 'terminals')) { if ($null -ne $t) { $t } })
}

function Select-OrcaTerminal {
    <# Orca のターミナルの一覧（ConvertFrom-OrcaTerminalList）から、セッションのタブを選ぶ（D-124、D-131）。
       エージェントの種類（agentIdentity）が $Agent で、セッションの作業フォルダ $Cwd を含む worktree にあるもののうち、
       最も深い worktree のものが 1 つだけなら、その handle。なければ、2 つ以上あって見分けられなければ $null。
       handle は CLI の引数に渡すので、英数字で始まり、英数字と _ . : - だけのものに限る（ほかの形なら $null）。
       Orca はパスを C:/… の形で返すので、/ を \ にし、大文字・小文字を区別せずに比べる #>
    param([object[]]$Terminals, [string]$Cwd, [string]$Agent)
    if (-not $Cwd -or -not $Agent) { return $null }
    $path = $Cwd.Replace('/', '\')
    $best = @()
    $bestLength = -1
    foreach ($t in $Terminals) {
        if ($null -eq $t) { continue }
        if ([string](Get-JsonValue $t 'agentIdentity') -ine $Agent) { continue }
        if ((Get-JsonValue $t 'orphaned') -eq $true) { continue }
        $handle = [string](Get-JsonValue $t 'handle')
        $root = [string](Get-JsonValue $t 'worktreePath')
        if (-not $handle -or -not $root) { continue }
        $root = $root.Replace('/', '\')
        if (-not (Test-PathUnder -Path $path -Root $root)) { continue }
        $length = $root.TrimEnd('\').Length
        if ($length -gt $bestLength) { $best = @($handle); $bestLength = $length }
        elseif ($length -eq $bestLength) { $best += $handle }
    }
    # 形の違う handle も数えてから確かめる（除いてから数えると、残ったもう 1 つを選んでしまうため）
    if ($best.Count -eq 1 -and $best[0] -cmatch '^[A-Za-z0-9][A-Za-z0-9_.:-]*\z') { return $best[0] }
    return $null
}

function Get-OrcaCliPath {
    <# Orca の CLI（orca.exe）のパス。ウィンドウを持つ Orca.exe と同じフォルダの resources\bin\orca.exe（D-131）。
       PATH は見ない（別の orca を起動しないため）。なければ $null #>
    param([string]$OrcaPath)
    if (-not $OrcaPath) { return $null }
    $dir = Split-Path -Parent $OrcaPath
    if (-not $dir) { return $null }
    $cli = Join-Path $dir 'resources\bin\orca.exe'
    if (Test-Path -LiteralPath $cli -PathType Leaf) { return $cli }
    return $null
}

function New-OrcaCliStartInfo {
    <# Orca の CLI を、ウィンドウを出さずに起動する情報。andon を Orca の区画から起動したときに、区画の環境変数（ORCA_ で始まるもの。
       今の区画や、繋ぐ先の Orca を示す）が CLI に渡らないよう、消してから渡す。$Capture なら標準出力を受け取る #>
    param([string]$Cli, [string[]]$Arguments, [switch]$Capture)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Cli
    $psi.Arguments = (@($Arguments | ForEach-Object { ConvertTo-ArgumentString $_ }) -join ' ')
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $env:USERPROFILE
    foreach ($name in @($psi.EnvironmentVariables.Keys)) {
        if ([string]$name -like 'ORCA_*') { $psi.EnvironmentVariables.Remove([string]$name) }
    }
    if ($Capture) {
        $psi.RedirectStandardOutput = $true
        $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    }
    return $psi
}

function Get-FlashMark {
    <# 点滅を止めるときの、セッションのウィンドウの見分け方。VS Code の外のターミナルで動いていれば、そのウィンドウ（Window）。
       そうでなければ、VS Code のウィンドウの題名に出る名前（RootName）。$SessionWindow は Find-SessionWindow の結果 #>
    param($Entry, $SessionWindow)
    if ($SessionWindow -and -not $SessionWindow.IsCode) {
        return [pscustomobject]@{ RootName = $null; Window = [long]$SessionWindow.Handle }
    }
    # Orca のリモートのセッションは、この PC にフォルダがない。Orca のウィンドウが分からなければ、ウィンドウでは見分けない
    if (Test-OrcaKey ([string]$Entry.Key)) { return [pscustomobject]@{ RootName = $null; Window = [long]0 } }
    return [pscustomobject]@{ RootName = (Get-VSCodeRootName (Find-VSCodeTarget -Cwd $Entry.Cwd)); Window = [long]0 }
}

function Test-DedicatedProcess {
    <# プロセスの起動引数に、このスクリプト（andon.ps1）があるか。README の起動方法やスタートアップのショートカットのように、
       andon のためだけに起動した PowerShell なら $true。対話で使っているシェルで直接動かしたときは $false #>
    param([string[]]$Arguments, [string]$ScriptName)
    if (-not $ScriptName) { return $false }
    $pattern = '(^|[\\/])' + [regex]::Escape($ScriptName) + '$'
    foreach ($a in $Arguments) {
        if ($a -and [regex]::IsMatch($a.Trim('"', "'"), $pattern, 'IgnoreCase')) { return $true }
    }
    return $false
}

function Register-AppUserModelId {
    <# アプリ ID に、通知の送り元として出す表示名とアイコン（PNG）を登録する（HKCU なので管理者の権限は要らない）。表示名を登録できたら $true。
       登録しないと、Windows は ID の文字列をそのまま送り元に出し、アイコンは Windows の既定の絵になる #>
    param([string]$Id, [string]$DisplayName, [string]$IconPath, [string]$Root = 'HKCU:\Software\Classes\AppUserModelId')
    try {
        $key = Join-Path $Root $Id
        if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force -ErrorAction Stop | Out-Null }
        Set-ItemProperty -LiteralPath $key -Name DisplayName -Value $DisplayName -ErrorAction Stop
    }
    catch { return $false }
    # アイコンは、登録できなくても既定の絵になるだけなので続ける。画像がなければ、前に登録した場所を残さない
    try {
        if ($IconPath -and [IO.File]::Exists($IconPath)) { Set-ItemProperty -LiteralPath $key -Name IconUri -Value $IconPath -ErrorAction Stop }
        else { Remove-ItemProperty -LiteralPath $key -Name IconUri -ErrorAction Stop }
    }
    catch { }
    return $true
}

function Get-ProcessDescendant {
    <# $Processes（ProcessId、ParentProcessId、CreationDate を持つもの。Win32_Process の一覧）から、$Id のプロセスの子孫を、
       止める順（深いものから）に返す。$StartTime は $Id のプロセスの起動時刻。
       親より前に起動したプロセスは、子として扱わない。Windows は親が終わっても子の ParentProcessId を書き換えないので、
       親の PID が使い回されると、無関係なプロセスが子に見えるため。起動時刻が分からないものも扱わない #>
    param([object[]]$Processes, [int]$Id, [datetime]$StartTime)
    $result = @()
    foreach ($p in $Processes) {
        if ($null -eq $p -or [int]$p.ParentProcessId -ne $Id -or [int]$p.ProcessId -eq $Id) { continue }
        if ($null -eq $p.CreationDate -or $p.CreationDate -lt $StartTime) { continue }
        $result += @(Get-ProcessDescendant -Processes $Processes -Id ([int]$p.ProcessId) -StartTime $p.CreationDate)
        $result += $p
    }
    return $result
}

function Stop-ProcessTree {
    <# プロセスと、その子孫のプロセスを止める。claude が .cmd の場合、cmd.exe だけを止めると node が残るため。
       $StartTime は $Id のプロセスの起動時刻（Process.StartTime）。渡さなければ、いま動いているそのプロセスの起動時刻を使う。
       どちらも分からなければ（もう終わっていれば）、子孫は止めない。子孫を起動時刻で見分けられず、無関係なプロセスを止めうるため #>
    param([int]$Id, $StartTime = $null)
    $all = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
    if ($null -eq $StartTime) {
        $self = @($all | Where-Object { [int]$_.ProcessId -eq $Id })
        if ($self.Count -gt 0) { $StartTime = $self[0].CreationDate }
    }
    if ($null -ne $StartTime) {
        foreach ($p in @(Get-ProcessDescendant -Processes $all -Id $Id -StartTime ([datetime]$StartTime))) {
            try { (Get-Process -Id ([int]$p.ProcessId) -ErrorAction Stop).Kill() } catch { }
        }
    }
    try { (Get-Process -Id $Id -ErrorAction Stop).Kill() } catch { }
}

# ---------------------------------------------------------------------------
# アップデートの確認（GitHub の Release）
# ---------------------------------------------------------------------------

function Test-NewerVersion {
    <# $Version が $Current より新しい版か。どちらかが MAJOR.MINOR.PATCH の形でなければ $false #>
    param([string]$Version, [string]$Current)
    if ($Version -notmatch '^\d+\.\d+\.\d+\z' -or $Current -notmatch '^\d+\.\d+\.\d+\z') { return $false }
    try { return ([version]$Version) -gt ([version]$Current) }
    catch { return $false }   # 数が大きすぎて版として読めない
}

function Get-UpdateInfo {
    <# releases/latest の応答（ConvertFrom-Json したもの）から、入れられる新しい版を返す。なければ $null。
       - 公開済み（下書きでも pre-release でもない）で、immutable（公開したあとは asset と tag を変えられない）の Release だけを使う
       - tag は v<MAJOR.MINOR.PATCH> で、$CurrentVersion より新しいもの
       - zip は andon-<版>.zip。落とす場所は、このリポジトリのその tag の Release に限る。sha256 の digest がないものは使わない #>
    param($Release, [string]$CurrentVersion, [string]$Repository = $script:AndonRepository)
    if ($null -eq $Release) { return $null }
    foreach ($flag in @(@('draft', $false), @('prerelease', $false), @('immutable', $true))) {
        $value = Get-JsonValue $Release $flag[0]
        if ($value -isnot [bool] -or $value -ne $flag[1]) { return $null }
    }
    $tag = [string](Get-JsonValue $Release 'tag_name')
    $m = [regex]::Match($tag, '^v(\d+\.\d+\.\d+)\z')
    if (-not $m.Success) { return $null }
    $version = $m.Groups[1].Value
    if (-not (Test-NewerVersion -Version $version -Current $CurrentVersion)) { return $null }

    $name = "andon-$version.zip"
    $url = "https://github.com/$Repository/releases/download/$tag/$name"
    $asset = $null
    foreach ($a in @(Get-JsonValue $Release 'assets')) {
        if ($null -ne $a -and [string](Get-JsonValue $a 'name') -ceq $name) { $asset = $a; break }
    }
    if (-not $asset) { return $null }
    if ([string](Get-JsonValue $asset 'browser_download_url') -cne $url) { return $null }
    $d = [regex]::Match([string](Get-JsonValue $asset 'digest'), '^sha256:([0-9a-fA-F]{64})\z')
    if (-not $d.Success) { return $null }
    return [pscustomobject]@{
        Version = $version
        ZipUrl  = $url
        Sha256  = $d.Groups[1].Value.ToLowerInvariant()
    }
}

function Get-UpdatePrompt {
    <# アップデートするかを尋ねる画面の文。通知のクリックとトレイの「アップデート」の両方で、同じ画面を出す #>
    param([string]$Version, [string]$CurrentVersion)
    return (@(
            (Get-AndonText 'update.available' $Version, $CurrentVersion)
            ''
            (Get-AndonText 'update.explain')
        ) -join "`r`n")
}

function Test-UpdateCheckEnabled {
    <# 新しい版を確かめるか。-NoUpdateCheck を付けたとき（$Disabled）と、andon.ps1 の隣に .git があるとき
       （clone で開発しているとき）は確かめない。worktree では .git がファイルなので、種類は問わない #>
    param([string]$ScriptDir, [bool]$Disabled)
    if ($Disabled -or -not $ScriptDir) { return $false }
    return -not (Test-Path -LiteralPath (Join-Path $ScriptDir '.git'))
}

function New-UpdateWorkDir {
    <# アップデートの zip を展開するフォルダ（<一時フォルダ>\andon-update-<版>-<乱数>）を作る。
       前のアップデートで残ったフォルダ（andon-update-*）は、消せれば消す #>
    param([string]$Version, [string]$TempDir = [IO.Path]::GetTempPath())
    foreach ($old in @(Get-ChildItem -LiteralPath $TempDir -Directory -Filter 'andon-update-*' -ErrorAction SilentlyContinue)) {
        try { Remove-Item -LiteralPath $old.FullName -Recurse -Force -ErrorAction Stop } catch { }
    }
    $dir = Join-Path $TempDir ('andon-update-{0}-{1}' -f $Version, [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    return $dir
}

function Expand-UpdatePackage {
    <# 落とした zip（$Bytes）を確かめて $WorkDir に展開し、展開した install.ps1 のパスを返す。確かめられなければ例外。
       - sha256 が、Release が示す digest（$Sha256）と同じか
       - 直下に andon.ps1 と install.ps1 があるか。フォルダやパスを含む項目（展開で別の場所に書かせるもの）は拒む
       配るファイルの一覧（install.ps1 の Get-AndonPayload）とは照らさない。配るファイルを足した版も入れられるようにするため。
       余分なファイルがあっても、新しい版の install.ps1 は自分の一覧にあるファイルしか置かない #>
    param([byte[]]$Bytes, [string]$Sha256, [string]$WorkDir, [long]$MaxBytes = 16MB)
    if (-not $Bytes -or $Bytes.Length -eq 0) { throw (Get-AndonText 'update.zipEmpty') }
    if ($Bytes.Length -gt $MaxBytes) { throw (Get-AndonText 'update.zipTooLarge') }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $actual = -join ($sha.ComputeHash($Bytes) | ForEach-Object { $_.ToString('x2') }) }
    finally { $sha.Dispose() }
    if (-not $Sha256 -or $actual -ne $Sha256.ToLowerInvariant()) { throw (Get-AndonText 'update.zipHash') }

    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $stream = New-Object IO.MemoryStream(, $Bytes)
    try {
        $zip = New-Object IO.Compression.ZipArchive($stream, [IO.Compression.ZipArchiveMode]::Read)
        try {
            $entries = @{}   # 名前の大文字小文字を区別しない（Windows のファイル名と同じ）
            $total = 0
            foreach ($e in $zip.Entries) {
                if ($e.FullName -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*\z') { throw (Get-AndonText 'update.zipBadEntry' $e.FullName) }
                if ($entries.ContainsKey($e.FullName)) { throw (Get-AndonText 'update.zipDuplicate' $e.FullName) }
                $entries[$e.FullName] = $e
                $total += $e.Length
            }
            if ($total -gt $MaxBytes) { throw (Get-AndonText 'update.zipExpanded') }
            foreach ($required in @('andon.ps1', 'install.ps1')) {
                if (-not $entries.ContainsKey($required)) { throw (Get-AndonText 'update.zipMissing' $required) }
            }
            if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
            foreach ($e in $entries.Values) {
                [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $WorkDir $e.FullName), $false)
            }
        }
        finally { $zip.Dispose() }
    }
    finally { $stream.Dispose() }
    return Join-Path $WorkDir 'install.ps1'
}

function Get-UpdateCommand {
    <# 展開した新しい版の install.ps1 を、見えるコンソールで実行するコマンド。andon はこれを起動して終わる。
       - 引数は付けない。どの版の install.ps1 も、引数なしで実行すればアップデートになる（ショートカットの引数とスタートアップは引き継ぐ）
       - install.ps1 が失敗したら（終了コードが 0 でなければ）、理由を読めるよう、Enter キーを押すまで閉じない。
         成功したら、結果を読めるよう少し待ってから閉じる
       - パスの引用を誤らないよう、-EncodedCommand で渡す。単一引用符の中では、U+2018 や U+2019 なども ' として扱われるので重ねる #>
    param([string]$InstallScript, [string]$SystemRoot = $env:SystemRoot)
    $quoted = $InstallScript -replace '([''\u2018\u2019\u201A\u201B])', '$1$1'
    $title = (Get-AndonText 'update.title') -replace '([''\u2018\u2019\u201A\u201B])', '$1$1'
    $failed = (Get-AndonText 'update.consoleFailed') -replace '([''\u2018\u2019\u201A\u201B])', '$1$1'
    $command = @"
`$Host.UI.RawUI.WindowTitle = '$title'
try { & '$quoted'; `$code = `$LASTEXITCODE } catch { Write-Host (`$_.Exception.Message) -ForegroundColor Red; `$code = 1 }
if (`$null -eq `$code) { `$code = 0 }
if (`$code -ne 0) { [void](Read-Host '$failed') } else { Start-Sleep -Seconds 3 }
exit `$code
"@
    return [pscustomobject]@{
        FilePath  = Join-Path $SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        Arguments = '-NoProfile -ExecutionPolicy Bypass -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    }
}

# ---------------------------------------------------------------------------
# ログオン時に起動（トレイのメニュー）。スタートアップのショートカットがあるかないかを、そのまま設定として使う。
# 関数の名前は install.ps1 と重ねない（テストは andon.ps1 と install.ps1 を同じスコープにドットソースする）
# ---------------------------------------------------------------------------

function Get-LogonStartupLayout {
    <# インストール先、スタートメニューとスタートアップのショートカット、タスク マネージャーの「スタートアップ アプリ」での
       有効・無効を Windows が記録するキー。install.ps1 の Get-AndonLayout と同じ場所 #>
    return [pscustomobject]@{
        InstallDir  = Join-Path $env:LOCALAPPDATA 'Programs\andon'
        StartMenu   = Join-Path ([Environment]::GetFolderPath('Programs')) 'andon.lnk'
        Startup     = Join-Path ([Environment]::GetFolderPath('Startup')) 'andon.lnk'
        ApprovedKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'
    }
}

function Test-LogonStartupAvailable {
    <# トレイのメニューに「ログオン時に起動」を出すか。インストール先の andon.ps1 を動かしていて、
       写す元のスタートメニューのショートカットがあるときだけ出す。clone から動かしているときは出さない #>
    param([string]$ScriptDir, [string]$InstallDir, [string]$StartMenu)
    if (-not $ScriptDir -or -not $InstallDir -or -not $StartMenu) { return $false }
    try {
        if ([IO.Path]::GetFullPath($ScriptDir).TrimEnd('\') -ine [IO.Path]::GetFullPath($InstallDir).TrimEnd('\')) { return $false }
    }
    catch { return $false }
    return (Test-LogonStartupShortcut -Path $StartMenu)
}

function Test-LogonStartupShortcut {
    <# andon.ps1 を起動するショートカットか。同じ名前でも、別のものを起動するショートカットは andon のものとして扱わない #>
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    $shell = New-Object -ComObject WScript.Shell
    try { $arguments = [string]$shell.CreateShortcut($Path).Arguments }
    finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell) }
    return [bool]($arguments -match '(?i)[\\/"\s]andon\.ps1')
}

function Test-LogonStartupDisabled {
    <# タスク マネージャーで andon.lnk を無効にした記録があるか。先頭のバイトの下位のビットが 1 なら無効
       （02 が有効、03 が無効。install.ps1 の Test-StartupDisabled と同じ見方） #>
    param([string]$ApprovedKey)
    if (-not $ApprovedKey -or -not (Test-Path -LiteralPath $ApprovedKey)) { return $false }
    $value = (Get-Item -LiteralPath $ApprovedKey).GetValue('andon.lnk')
    return [bool]($value -is [byte[]] -and $value.Length -gt 0 -and ($value[0] -band 1))
}

function Get-LogonStartup {
    <# 「ログオン時に起動」のチェック。スタートアップに andon のショートカットがあり、タスク マネージャーで無効にしていなければ $true #>
    param([string]$Startup, [string]$ApprovedKey)
    if (-not (Test-LogonStartupShortcut -Path $Startup)) { return $false }
    return -not (Test-LogonStartupDisabled -ApprovedKey $ApprovedKey)
}

function Set-LogonStartup {
    <# 「ログオン時に起動」を変える。
       - 入れるとき: スタートメニューのショートカットをスタートアップに写す（andon のものがあれば残す）。
         install.ps1 が作るものと中身が同じになり、リンク先の末尾に付けた引数（-ScanMs など）も揃う
       - 外すとき: スタートアップの andon のショートカットを消す
       どちらでも、Windows が残しているタスク マネージャーの有効・無効の記録を消す。ショートカットを消しても記録は残り、
       入れ直したときに前の「無効」がまた効いてしまうため。記録がなければ、Windows は有効として扱う。
       変えられなければ例外にする（呼ぶ側が知らせる）。andon は $ErrorActionPreference を変えていないので、-ErrorAction Stop を付ける #>
    param([bool]$Enabled, [string]$StartMenu, [string]$Startup, [string]$ApprovedKey)
    if ($Enabled) {
        if (-not (Test-LogonStartupShortcut -Path $Startup)) {
            if (-not (Test-LogonStartupShortcut -Path $StartMenu)) { throw (Get-AndonText 'error.noShortcut' $StartMenu) }
            $dir = Split-Path -Parent $Startup
            if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null }
            Copy-Item -LiteralPath $StartMenu -Destination $Startup -Force -ErrorAction Stop
        }
    }
    elseif (Test-LogonStartupShortcut -Path $Startup) {
        Remove-Item -LiteralPath $Startup -Force -ErrorAction Stop
    }
    # andon のものでない andon.lnk が残っているなら、記録はそのショートカットのものなので触れない
    if ((Test-Path -LiteralPath $Startup -PathType Leaf) -and -not (Test-LogonStartupShortcut -Path $Startup)) { return }
    if ($ApprovedKey -and (Test-Path -LiteralPath $ApprovedKey) -and ((Get-Item -LiteralPath $ApprovedKey).GetValueNames() -contains 'andon.lnk')) {
        Remove-ItemProperty -LiteralPath $ApprovedKey -Name 'andon.lnk' -ErrorAction Stop
    }
}

# ---------------------------------------------------------------------------
# 設定（レジストリの HKCU\Software\tbshiki\andon に、値ごとに DWORD で置く）。ウィンドウの位置と大きさ、「常に手前」、テーマ、縦表示、
# セッションのグループの扱い（LocalSessions、OrcaSessions）。0.3.2 の Orca のセッションも通知するか（OrcaNotify）は、引き継ぐために読む。
# 読めなくても、ありえない値でも、既定で動き続ける。関数の名前は install.ps1 と重ねない
# ---------------------------------------------------------------------------

function Get-AndonSettingsKey {
    <# 設定を置くキー。install.ps1 の Remove-AndonRegistry は、アンインストールでこのキーを消す #>
    return 'HKCU:\Software\tbshiki\andon'
}

function Read-AndonSettings {
    <# 覚えた設定を読む。値がない、DWORD でない、ありえない値なら、その組（位置、大きさ、常に手前、テーマ、縦表示、Orca の通知、
       グループの扱い、dev サーバーの扱い）を $null にし、既定を使わせる。
       位置はマイナスもありうる（主画面の左や上の画面）。小さすぎる大きさは、戻すと操作しにくいので使わない。
       キーが読めなくても失敗しない #>
    param([string]$Key, [int]$MinWidth = 160, [int]$MinHeight = 80, [int]$Limit = 100000)
    $raw = @{}
    $remoteText = $null
    try {
        if ($Key -and (Test-Path -LiteralPath $Key)) {
            $item = Get-Item -LiteralPath $Key
            $names = $item.GetValueNames()
            # 選んだ Orca のペアリング先だけは、文字の値（ID を ; で区切ったもの）
            if ($names -contains 'OrcaRemote' -and $item.GetValueKind('OrcaRemote') -eq [Microsoft.Win32.RegistryValueKind]::String) {
                $remoteText = [string]$item.GetValue('OrcaRemote')
            }
            foreach ($name in 'Left', 'Top', 'Width', 'Height', 'TopMost', 'Theme', 'Vertical', 'OrcaNotify', 'LocalSessions', 'OrcaSessions', 'ServerIdle', 'DeviceExport', 'UseDaemon', 'Limits', 'Language') {
                if ($names -notcontains $name) { continue }
                if ($item.GetValueKind($name) -ne [Microsoft.Win32.RegistryValueKind]::DWord) { continue }
                $raw[$name] = [int]$item.GetValue($name)
            }
        }
    }
    catch { $raw = @{}; $remoteText = $null }
    $s = [pscustomobject]@{
        Left = $null; Top = $null; Width = $null; Height = $null; TopMost = $null; Theme = $null; Vertical = $null; OrcaNotify = $null; OrcaRemote = @()
        LocalSessions = $null; OrcaSessions = $null; ServerIdle = $null; DeviceExport = $null; UseDaemon = $false; Limits = $false; Language = $null
    }
    $s.OrcaRemote = ConvertFrom-OrcaRemoteSetting $remoteText   # 配列で返る（@() で包むと、配列の配列になる）
    if ($raw.ContainsKey('Left') -and $raw.ContainsKey('Top') -and
        [Math]::Abs($raw['Left']) -le $Limit -and [Math]::Abs($raw['Top']) -le $Limit) {
        $s.Left = $raw['Left']; $s.Top = $raw['Top']
    }
    if ($raw.ContainsKey('Width') -and $raw.ContainsKey('Height') -and
        $raw['Width'] -ge $MinWidth -and $raw['Height'] -ge $MinHeight -and $raw['Width'] -le $Limit -and $raw['Height'] -le $Limit) {
        $s.Width = $raw['Width']; $s.Height = $raw['Height']
    }
    if ($raw.ContainsKey('TopMost') -and ($raw['TopMost'] -eq 0 -or $raw['TopMost'] -eq 1)) { $s.TopMost = ($raw['TopMost'] -eq 1) }
    if ($raw.ContainsKey('Theme') -and $raw['Theme'] -ge 0 -and $raw['Theme'] -lt $script:ThemeChoices.Count) { $s.Theme = $script:ThemeChoices[$raw['Theme']] }
    if ($raw.ContainsKey('Language') -and $raw['Language'] -ge 0 -and $raw['Language'] -lt $script:AndonLanguageChoices.Count) { $s.Language = $script:AndonLanguageChoices[$raw['Language']] }
    if ($raw.ContainsKey('Vertical') -and ($raw['Vertical'] -eq 0 -or $raw['Vertical'] -eq 1)) { $s.Vertical = ($raw['Vertical'] -eq 1) }
    if ($raw.ContainsKey('OrcaNotify') -and ($raw['OrcaNotify'] -eq 0 -or $raw['OrcaNotify'] -eq 1)) { $s.OrcaNotify = ($raw['OrcaNotify'] -eq 1) }
    # 「dev サーバーは待機として出す」（D-172。既定はオン）
    if ($raw.ContainsKey('ServerIdle') -and ($raw['ServerIdle'] -eq 0 -or $raw['ServerIdle'] -eq 1)) { $s.ServerIdle = ($raw['ServerIdle'] -eq 1) }
    if ($raw.ContainsKey('UseDaemon')) { $s.UseDaemon = $raw['UseDaemon'] -eq 1 }
    # 「Claude と Codex のリミットを出す」（既定はオフ。D-260）
    if ($raw.ContainsKey('Limits')) { $s.Limits = $raw['Limits'] -eq 1 }
    # 「外部デバイスに表示する」（既定はオフ）
    if ($raw.ContainsKey('DeviceExport') -and ($raw['DeviceExport'] -eq 0 -or $raw['DeviceExport'] -eq 1)) { $s.DeviceExport = ($raw['DeviceExport'] -eq 1) }
    # グループの扱いは 0（表示しない）、1（表示するだけ）、2（表示して通知する）
    foreach ($name in 'LocalSessions', 'OrcaSessions') {
        if ($raw.ContainsKey($name) -and $raw[$name] -ge 0 -and $raw[$name] -le 2) { $s.$name = $raw[$name] }
    }
    return $s
}

# ---------------------------------------------------------------------------
# テーマ（Windows に合わせる・ライト・ダーク）。設定の Theme には、$script:ThemeChoices の番号を書く。
# 色は R, G, B の配列で持ち、GUI の部分で Color に直す。ライトのウィンドウの色は $null（Windows の既定のまま。これまでと同じ見た目）
# ---------------------------------------------------------------------------

$script:ThemeChoices = @('System', 'Light', 'Dark')   # 0: Windows に合わせる（既定）、1: ライト、2: ダーク

function Get-SystemAppsTheme {
    <# Windows の「アプリ モード」。AppsUseLightTheme が 0 なら Dark、それ以外（1、値がない、読めない）は Light #>
    param([string]$Key)
    try {
        if ($Key -and (Test-Path -LiteralPath $Key)) {
            $item = Get-Item -LiteralPath $Key
            if ($item.GetValueNames() -contains 'AppsUseLightTheme' -and
                $item.GetValueKind('AppsUseLightTheme') -eq [Microsoft.Win32.RegistryValueKind]::DWord -and
                [int]$item.GetValue('AppsUseLightTheme') -eq 0) { return 'Dark' }
        }
    }
    catch { }
    return 'Light'
}

function Resolve-AndonTheme {
    <# 選んだテーマ（System、Light、Dark。それ以外と $null は System）と、Windows のアプリ モードから、使う色の組（Light か Dark）を決める #>
    param([string]$Choice, [string]$SystemTheme)
    if ($Choice -eq 'Light' -or $Choice -eq 'Dark') { return $Choice }
    if ($SystemTheme -eq 'Dark') { return 'Dark' }
    return 'Light'
}

function Set-MenuRenderer {
    <# メニューを描くものを入れる。$null なら、Windows の既定の描き方に戻す。
       既定に戻すときに RenderMode へ ManagerRenderMode を入れると、前に入れたものがメニューの中に残る。次に同じものを入れても
       「前と同じ」として何も起きず、ダークに戻したのに、メニューだけ明るいままになる。$null を入れれば、中に残らない #>
    param($Menu, $Renderer)
    $Menu.Renderer = $Renderer
}

function Get-ThemePalette {
    <# 色の組。Rows は、並び順（Get-Rank）ごとの行の背景（Back）、字（Fore）、太字（Bold）と、縦表示でマウスを乗せたときの背景（Hover。
       ライトは少し暗く、ダークは少し明るく。D-77）。RowLine は、縦表示の行の区切りの線。Tip、TipText、TipBorder は、マウスを乗せた行の
       中身を出す小さな窓の地、字、枠（どちらのテーマでも色を持つ）。$null の色は既定のまま #>
    param([string]$Theme)
    if ($Theme -eq 'Dark') {
        return [pscustomobject]@{
            Name = 'Dark'
            Back = @(32, 32, 32); Text = @(235, 235, 235); SubText = @(160, 160, 160)
            List = @(25, 25, 25); ListText = @(235, 235, 235); RowLine = @(55, 55, 55)
            Header = @(43, 43, 43); HeaderText = @(235, 235, 235); HeaderLine = @(70, 70, 70)
            Button = @(55, 55, 55); ButtonHover = @(70, 70, 70); ButtonBorder = @(90, 90, 90)
            Menu = @(43, 43, 43); MenuText = @(235, 235, 235); MenuDisabled = @(130, 130, 130); MenuSelected = @(65, 65, 65); MenuBorder = @(70, 70, 70)
            Tip = @(43, 43, 43); TipText = @(235, 235, 235); TipBorder = @(100, 100, 100)
            # Hover は、背景に白を 12% 重ねた色。待機は、灰色の字が読める（コントラスト比 4.5 以上の）明るさに留める
            Rows = @{
                0 = [pscustomobject]@{ Back = @(110, 38, 38); Fore = @(255, 255, 255); Bold = $true; Hover = @(127, 64, 64) }    # 待ち: 暗い赤
                1 = [pscustomobject]@{ Back = @(105, 85, 20); Fore = @(255, 255, 255); Bold = $true; Hover = @(123, 105, 48) }   # 完了: 暗い黄
                2 = [pscustomobject]@{ Back = @(30, 64, 38); Fore = @(235, 235, 235); Bold = $false; Hover = @(56, 86, 64) }     # 実行中: 暗い緑
                3 = [pscustomobject]@{ Back = @(25, 25, 25); Fore = @(140, 140, 140); Bold = $false; Hover = @(37, 37, 37) }     # 待機
                # 無視したセッション: 待機と同じ灰色（D-252）。確認した待ち・エラー: 待ちの暗い赤を地の色に半分寄せた色で、太字にしない（D-253）
                ignored = [pscustomobject]@{ Back = @(25, 25, 25); Fore = @(140, 140, 140); Bold = $false; Hover = @(37, 37, 37) }
                seen = [pscustomobject]@{ Back = @(68, 32, 32); Fore = @(235, 235, 235); Bold = $false; Hover = @(90, 59, 59) }
                # シェル実行中（確認した shell）: 実行中の暗い緑に白を 15% 混ぜた色（D-170）
                shell = [pscustomobject]@{ Back = @(64, 93, 71); Fore = @(235, 235, 235); Bold = $false; Hover = @(87, 112, 93) }
            }
        }
    }
    return [pscustomobject]@{
        Name = 'Light'
        Back = $null; Text = $null; SubText = @(105, 105, 105)   # 状態の表示は DimGray（これまでと同じ）
        List = $null; ListText = $null; RowLine = @(225, 225, 225)
        Header = $null; HeaderText = $null; HeaderLine = $null
        Button = $null; ButtonHover = $null; ButtonBorder = $null
        Menu = $null; MenuText = $null; MenuDisabled = $null; MenuSelected = $null; MenuBorder = $null
        Tip = @(255, 255, 255); TipText = @(40, 40, 40); TipBorder = @(118, 118, 118)
        # Hover は、背景（待機は白）に黒を 7% 重ねた色
        Rows = @{
            0 = [pscustomobject]@{ Back = @(255, 210, 210); Fore = $null; Bold = $true; Hover = @(237, 195, 195) }
            1 = [pscustomobject]@{ Back = @(255, 240, 180); Fore = $null; Bold = $true; Hover = @(237, 223, 167) }
            2 = [pscustomobject]@{ Back = @(228, 248, 230); Fore = $null; Bold = $false; Hover = @(212, 230, 214) }
            3 = [pscustomobject]@{ Back = $null; Fore = @(128, 128, 128); Bold = $false; Hover = @(237, 237, 237) }      # Gray
            # 無視したセッション: 待機と同じ灰色（D-252）。確認した待ち・エラー: 待ちの薄い赤に白を 55% 混ぜた色で、太字にしない（D-253）
            ignored = [pscustomobject]@{ Back = $null; Fore = @(128, 128, 128); Bold = $false; Hover = @(237, 237, 237) }
            seen = [pscustomobject]@{ Back = @(255, 235, 235); Fore = $null; Bold = $false; Hover = @(237, 219, 219) }
            # シェル実行中（確認した shell）: 実行中の薄い緑に白を 40% 混ぜた色（D-170）
            shell = [pscustomobject]@{ Back = @(239, 251, 240); Fore = $null; Bold = $false; Hover = @(222, 233, 223) }
        }
    }
}

function Get-RowStyle {
    <# 行の色（Get-ThemePalette の Rows の 1 つ）。並び順（Get-Rank）ごとの色で、確認した shell（シェル実行中）だけは、
       並びは実行中と同じまま、実行中より白っぽい色にする（D-170） #>
    param($Palette, $Entry)
    if (Test-EntryIgnored $Entry) { return $Palette.Rows['ignored'] }
    if (Test-EntrySeen $Entry) { return $Palette.Rows['seen'] }
    if ($Entry.Status -eq 'shell' -and -not $Entry.Unread -and -not $Entry.ShellIdle) { return $Palette.Rows['shell'] }
    return $Palette.Rows[(Get-Rank $Entry)]
}

function Get-ContrastRatio {
    <# 2 つの色（R, G, B）のコントラスト比（WCAG 2）。読みやすさを確かめるのに使う #>
    param([int[]]$Fore, [int[]]$Back)
    $lum = {
        param([int[]]$c)
        $v = foreach ($x in $c) {
            $s = $x / 255.0
            if ($s -le 0.03928) { $s / 12.92 } else { [Math]::Pow(($s + 0.055) / 1.055, 2.4) }
        }
        0.2126 * $v[0] + 0.7152 * $v[1] + 0.0722 * $v[2]
    }
    $a = & $lum $Fore
    $b = & $lum $Back
    return ([Math]::Max($a, $b) + 0.05) / ([Math]::Min($a, $b) + 0.05)
}

function Write-AndonSettings {
    <# 設定を書く。$Values は名前 -> 整数で、DWORD で書く。キーがなければ作る #>
    param([string]$Key, [System.Collections.IDictionary]$Values)
    if (-not $Key) { throw (Get-AndonText 'error.settingsKey') }
    if (-not (Test-Path -LiteralPath $Key)) { New-Item -Path $Key -Force | Out-Null }
    foreach ($name in $Values.Keys) {
        New-ItemProperty -LiteralPath $Key -Name $name -PropertyType DWord -Value ([int]$Values[$name]) -Force | Out-Null
    }
}

function Write-AndonSettingText {
    <# 設定を文字の値で書く（選んだ Orca のペアリング先の ID の並び）。キーがなければ作る #>
    param([string]$Key, [string]$Name, [string]$Value)
    if (-not $Key) { throw (Get-AndonText 'error.settingsKey') }
    if (-not (Test-Path -LiteralPath $Key)) { New-Item -Path $Key -Force | Out-Null }
    New-ItemProperty -LiteralPath $Key -Name $Name -PropertyType String -Value $Value -Force | Out-Null
}

function Test-VerticalLayout {
    <# 縦表示で始めるか。$Saved は Read-AndonSettings の結果。前に選んだものがあればそれに従い、なければ縦表示（D-269） #>
    param($Saved)
    return $null -eq $Saved -or $Saved.Vertical -ne $false
}

function Get-StatusColumnWidth {
    <# The width of the Status column in the table layout, at 96 dpi. English labels are longer #>
    param([string]$Language = $script:AndonLanguage)
    if ($Language -ceq 'en') { return 160 }
    return 80
}

function Get-DefaultClientSize {
    <# 大きさを覚えていないときの、ウィンドウの中身の大きさ（96 dpi での値）。縦表示は細長く、横並びは列が入る幅にする（D-269） #>
    param([bool]$Vertical, [string]$Language = $script:AndonLanguage)
    if ($Vertical) { return [pscustomobject]@{ Width = 300; Height = 420 } }
    return [pscustomobject]@{ Width = 560 + (Get-StatusColumnWidth $Language); Height = 230 }
}

function Get-WindowPlacement {
    <# ウィンドウの位置と大きさを決める。$Screens は画面の作業領域（タスクバーを除いた範囲。Left、Top、Width、Height を持つもの）で、
       先頭が主画面。$Saved は Read-AndonSettings の結果。
       - 位置を覚えていなければ、主画面の右下（端から $Margin）に置く
       - 位置を覚えていれば、重なりの一番大きい画面（どの画面とも重ならなければ、中心が一番近い画面）の中に収まるよう動かす
       - 大きさは覚えたもの（なければ $DefaultWidth × $DefaultHeight）。画面より大きければ縮める #>
    param($Saved, [object[]]$Screens, [int]$DefaultWidth, [int]$DefaultHeight, [int]$Margin = 8)
    $w = $DefaultWidth
    $h = $DefaultHeight
    if ($null -ne $Saved -and $null -ne $Saved.Width -and $null -ne $Saved.Height) { $w = [int]$Saved.Width; $h = [int]$Saved.Height }
    $hasPosition = $null -ne $Saved -and $null -ne $Saved.Left -and $null -ne $Saved.Top
    # 整数にそろえる（文字列のままだと、+ が連結になって計算が狂う）
    $left = 0
    $top = 0
    if ($hasPosition) { $left = [int]$Saved.Left; $top = [int]$Saved.Top }
    $screen = $Screens[0]
    if ($hasPosition) {
        $best = $null
        $bestArea = 0
        foreach ($s in $Screens) {
            $overlapX = [Math]::Min($left + $w, $s.Left + $s.Width) - [Math]::Max($left, $s.Left)
            $overlapY = [Math]::Min($top + $h, $s.Top + $s.Height) - [Math]::Max($top, $s.Top)
            if ($overlapX -gt 0 -and $overlapY -gt 0 -and [double]$overlapX * $overlapY -gt $bestArea) {
                $best = $s
                $bestArea = [double]$overlapX * $overlapY
            }
        }
        if (-not $best) {
            $bestDistance = [double]::MaxValue
            foreach ($s in $Screens) {
                $dx = ($left + $w / 2.0) - ($s.Left + $s.Width / 2.0)
                $dy = ($top + $h / 2.0) - ($s.Top + $s.Height / 2.0)
                if ($dx * $dx + $dy * $dy -lt $bestDistance) { $best = $s; $bestDistance = $dx * $dx + $dy * $dy }
            }
        }
        $screen = $best
    }
    $w = [Math]::Min($w, $screen.Width)
    $h = [Math]::Min($h, $screen.Height)
    if ($hasPosition) {
        $x = [Math]::Min([Math]::Max($left, $screen.Left), $screen.Left + $screen.Width - $w)
        $y = [Math]::Min([Math]::Max($top, $screen.Top), $screen.Top + $screen.Height - $h)
    }
    else {
        $x = [Math]::Max($screen.Left, $screen.Left + $screen.Width - $w - $Margin)
        $y = [Math]::Max($screen.Top, $screen.Top + $screen.Height - $h - $Margin)
    }
    return [pscustomobject]@{ Left = [int]$x; Top = [int]$y; Width = [int]$w; Height = [int]$h }
}

# ---------------------------------------------------------------------------
# 縦表示（トレイのメニューの「縦表示」。D-35、D-74〜D-79）。1 件を 3 段で出す。上の段に状態（左）と経過（右端）、
# 中の段にセッション名（左）と Claude Code か Codex かの印（右端。D-175）、下の段にフォルダ。設定の Vertical に 1（縦）か 0（横）を書く。行は GUI の部分で描く（Show-VerticalItem）
# ---------------------------------------------------------------------------

function Get-VerticalName {
    <# 縦表示の中の段の文。セッション名。名前がなければ、フォルダの名前（cwd の最後のフォルダ。通知の題と同じ決め方）。
       ドライブの直下などで、フォルダの名前が取れなければ cwd のまま。下の段には、どちらのときも cwd を出す #>
    param([string]$Name, [string]$Cwd)
    if (-not [string]::IsNullOrWhiteSpace($Name)) { return $Name }
    if (-not $Cwd) { return '' }
    $leaf = Get-CwdLeaf $Cwd
    if (-not $leaf) { return $Cwd }   # 取れなければ（パスに使えない文字があるときも）、cwd のまま出す
    return $leaf
}

function Get-VerticalRowHeight {
    <# 縦表示の 1 件の高さ。3 段の字（1 段の高さ $LineHeight）と、上下の余白 #>
    param([int]$LineHeight, [int]$Padding)
    return 3 * $LineHeight + 2 * $Padding
}

function Get-VerticalItemLayout {
    <# 縦表示の 1 件の中で、字を置く場所（Left、Top、Width、Height）。$Left、$Top、$Width は、行の場所と幅。
       上の段は、状態を左に、経過を右端に置く（経過は、上の段の幅いっぱいの場所に右寄せで描く）。状態は、経過の幅（$ElapsedWidth）と
       間（$Gap）の分だけ狭めて、重ならないようにする。中の段は、セッション名を左に、Claude Code か Codex かの印を右端に置く
       （印は、中の段の幅いっぱいの場所に右寄せで描く。D-175、D-179 の 1）。セッション名は、印の幅（$AgentWidth）と間の分だけ狭める。
       下の段はフォルダ。幅が足りなければ 0 で止める #>
    param([int]$Left, [int]$Top, [int]$Width, [int]$LineHeight, [int]$Padding, [int]$ElapsedWidth, [int]$Gap, [int]$AgentWidth = 0)
    $x = $Left + $Padding
    $w = [Math]::Max(0, $Width - 2 * $Padding)
    $y = $Top + $Padding
    $statusWidth = $w
    if ($ElapsedWidth -gt 0) { $statusWidth = [Math]::Max(0, $w - $ElapsedWidth - $Gap) }
    $nameWidth = $w
    if ($AgentWidth -gt 0) { $nameWidth = [Math]::Max(0, $w - $AgentWidth - $Gap) }
    return [pscustomobject]@{
        Status  = [pscustomobject]@{ Left = $x; Top = $y; Width = $statusWidth; Height = $LineHeight }
        Elapsed = [pscustomobject]@{ Left = $x; Top = $y; Width = $w; Height = $LineHeight }
        Name    = [pscustomobject]@{ Left = $x; Top = $y + $LineHeight; Width = $nameWidth; Height = $LineHeight }
        Agent   = [pscustomobject]@{ Left = $x; Top = $y + $LineHeight; Width = $w; Height = $LineHeight }
        Folder  = [pscustomobject]@{ Left = $x; Top = $y + 2 * $LineHeight; Width = $w; Height = $LineHeight }
    }
}

# ---------------------------------------------------------------------------
# マウスを乗せた行の中身を出す小さな窓。一覧の行にマウスを乗せて止めると、その行の中身を、省略せずに出す
# （縦表示の下の段のフォルダは、入りきらなければ途中を省略するので、全体を読めるようにする）。
# Windows Forms の ToolTip は使わない。一覧（ListView）に SetToolTip で付けた文字を変えると、ToolTip が自分の窓を壊し、
# そのあとは何も出なくなる（.NET Framework 4.8 と .NET 10 で見た動き）。行ごとに文字を変えるので、andon が自分の窓を出す。
# 窓の型はここで定義し、窓を出す・消すのは GUI の部分で行う（Show-HoverTip）
# ---------------------------------------------------------------------------

function Format-HoverTime {
    # startedAt は数値の秒・ミリ秒と ISO 日時に対応する。不明な値から時刻を推測しない。
    param($Value, [datetime]$Now)
    if ($null -eq $Value) { return }
    if ($Value -is [datetime]) {
        $at = $Value
        if ($at.Kind -eq 'Utc') { $at = $at.ToLocalTime() }
    }
    elseif ([string]$Value -match '^[0-9]{13}\z') { $at = [DateTimeOffset]::FromUnixTimeMilliseconds([long]$Value).LocalDateTime }
    elseif ([string]$Value -match '^[0-9]{10}\z') { $at = [DateTimeOffset]::FromUnixTimeSeconds([long]$Value).LocalDateTime }
    elseif ([string]$Value -match '^[0-9]{4}-[0-9]{2}-[0-9]{2}T') { $at = ConvertTo-LimitTime $Value }
    else { return }
    if (-not $at -or $at -gt $Now) { return }
    if ($at.Date -eq $Now.Date) { return $at.ToString('HH:mm:ss') }
    return $at.ToString((Get-AndonText 'time.fullFormat'), [Globalization.CultureInfo]::InvariantCulture)
}

function Get-HoverTipText {
    <# 通常の更新で得た行の値だけを使う。ホバー時にファイル、プロセス、外部サービスを調べない。 #>
    param($Entry, [datetime]$Now)
    if ($null -eq $Entry) { return '' }
    $first = Get-StatusLabel $Entry
    if (Test-EntryPending $Entry) { $first += Get-AndonText 'hover.unseen' }
    $since = Format-HoverTime $Entry.Since $Now
    if ($since) { $first += ' · ' + (Format-Elapsed ($Now - $Entry.Since)) }
    $lines = @($first, (Get-HorizontalName -Name $Entry.Name -Label (Get-AgentLabel $Entry)))
    if ($Entry.Status -eq 'shell') {
        if ($Entry.Server -eq $true) { $lines += Get-AndonText 'hover.serverOnly' }
        else { $lines += Get-AndonText 'hover.shellRunning' }
    }
    if ($Entry.AskWait.Under) { $lines += Get-AndonText 'hover.askSubagent' }
    if ($since) { $lines += Get-AndonText 'hover.since' $since }
    $started = Format-HoverTime $Entry.StartedAt $Now
    if ($started) { $lines += Get-AndonText 'hover.started' $started }

    $source = if ($Entry.Remote) { Get-AndonText 'hover.sourceOrcaRemote' }
    elseif ($Entry.Group -eq 'orca') { 'Orca' }
    elseif ($Entry.Kind -eq 'codex') {
        switch ($Entry.HostKind) {
            'terminal' { Get-AndonText 'hover.sourceTerminal' }
            'vscode' { 'VS Code' }
            'daemon' { Get-AndonText 'hover.sourceDaemon' }
        }
    }
    elseif ($Entry.Sdk) { 'SDK' }
    if ($source) { $lines += Get-AndonText 'hover.source' $source }
    if ($Entry.Kind -eq 'codex' -and (Test-CodexKey ([string]$Entry.Key))) {
        $id = $Entry.Key.Substring($script:CodexKeyPrefix.Length)
        if ($id) { $lines += Get-AndonText 'hover.sessionId' $id.Substring([Math]::Max(0, $id.Length - 8)) }
    }
    if ($Entry.Remote.EnvName) { $lines += Get-AndonText 'hover.server' $Entry.Remote.EnvName }
    if (-not [string]::IsNullOrWhiteSpace($Entry.Cwd)) { $lines += $Entry.Cwd }
    return ($lines -join "`n")
}

function Get-HoverTipLocation {
    <# 窓を置く場所（左上の Left、Top）。カーソル（$CursorX、$CursorY）の下に、左端をカーソルに揃えて置く
       （$Below だけ下。カーソルの絵に重ならないように）。画面の作業領域（$Area の Left、Top、Width、Height）の右にはみ出すなら、
       はみ出さない所まで左へ寄せる。下にはみ出すなら、カーソルの上（$Above だけ上）に置く。andon は画面の右下に置くことが多いので、
       どちらもよく起きる。それでも入りきらなければ、作業領域の左と上に揃える #>
    param([int]$CursorX, [int]$CursorY, [int]$Width, [int]$Height, $Area, [int]$Below, [int]$Above)
    $x = $CursorX
    $y = $CursorY + $Below
    if ($x + $Width -gt $Area.Left + $Area.Width) { $x = $Area.Left + $Area.Width - $Width }
    if ($y + $Height -gt $Area.Top + $Area.Height) { $y = $CursorY - $Above - $Height }
    if ($x -lt $Area.Left) { $x = $Area.Left }
    if ($y -lt $Area.Top) { $y = $Area.Top }
    return [pscustomobject]@{ Left = [int]$x; Top = [int]$y }
}

function Get-FormsTypeReferences {
    <# Windows Forms の型を継ぐ型を Add-Type で組み立てるときに、参照するアセンブリ。PowerShell 7（.NET）では、Windows Forms の型が
       別のアセンブリに分かれているので、それも加える。まだ読み込まれていなければ、名前で読み込む（Windows PowerShell 5.1 には
       ないものなので、読み込めなければ飛ばす） #>
    $refs = @([System.Windows.Forms.Form].Assembly.Location, [System.Drawing.Color].Assembly.Location, [System.Drawing.Graphics].Assembly.Location,
        [System.ComponentModel.Component].Assembly.Location)
    foreach ($n in 'System.Windows.Forms.Primitives', 'System.Drawing.Primitives', 'System.ComponentModel.Primitives', 'System.Runtime', 'netstandard', 'System.Private.Windows.Core') {
        $a = [AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -eq $n } | Select-Object -First 1
        if (-not $a) { try { $a = [Reflection.Assembly]::Load($n) } catch { $a = $null } }
        if ($a -and $a.Location) { $refs += $a.Location }
    }
    return @($refs | Sort-Object -Unique)
}

function Initialize-HoverTipType {
    <# マウスを乗せた行の中身を出す窓の型（AndonTipWindow）を定義する。ふつうのフォームと違うのは 3 つ。
       出しても前面のウィンドウを変えない（andon は、ほかのウィンドウで作業しながら見るので、フォーカスを取らない）。
       ほかのウィンドウの手前に出て、Alt+Tab とタスクバーに出ない。マウスを受けない（窓がカーソルの下に来ても、マウスは下の一覧に
       そのまま届く。受けると、一覧からマウスが外れたことになって窓が消え、また出るのを繰り返す）。
       RaiseWithoutActivation は、窓を「常に手前」のウィンドウの中の一番上へ上げる。andon も「常に手前」なので、andon を
       クリックしたあとは andon のほうが上になり、フォーカスを取らずに出した窓は andon の下に隠れる。出すたびに呼ぶ。
       Windows PowerShell 5.1 は C# 5 でコンパイルするので、それより新しい書き方を使わない #>
    if ('AndonTipWindow' -as [type]) { return }
    Add-Type -ReferencedAssemblies (Get-FormsTypeReferences) -ErrorAction Stop -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public class AndonTipWindow : Form {
    [DllImport("user32.dll")]
    private static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
    public AndonTipWindow() {
        // 画面の外で描いてから一度に出す（文字を差し替えるときに、ちらつかない）
        SetStyle(ControlStyles.OptimizedDoubleBuffer | ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint, true);
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
        get {
            CreateParams cp = base.CreateParams;
            // WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST
            cp.ExStyle |= 0x08000000 | 0x00000080 | 0x00000008;
            return cp;
        }
    }
    protected override void WndProc(ref Message m) {
        // WM_NCHITTEST には HTTRANSPARENT を返す（Windows のツールチップと同じ）
        if (m.Msg == 0x0084) { m.Result = new IntPtr(-1); return; }
        base.WndProc(ref m);
    }
    public void RaiseWithoutActivation() {
        // まだ窓を作っていなければ、何もしない（作るときに、一番上に出る）
        if (!IsHandleCreated) { return; }
        // HWND_TOPMOST。SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE（場所と大きさは変えず、フォーカスも取らない）
        SetWindowPos(Handle, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010);
    }
}
'@
}

# ---------------------------------------------------------------------------
# Codex のセッション（D-109〜D-115）。Codex の hooks で動く andon-codex-hook.ps1 が、セッションごとの状態を
# %LOCALAPPDATA%\andon\codex\<セッションの ID>.json に書く。andon は、そのフォルダのファイル名と更新時刻を見て、
# 変わったら読む（andon の hook が書いたファイルなので、中身を読む）。Codex のセッションのキーは codex:<セッションの ID>。
# ふつうのターミナルの codex は共有のデーモンの中で動くので、ウィンドウは探さず、作業フォルダを VS Code で開く。
# Codex のプロセスがターミナルの中の codex.exe（HostKind が terminal。Orca の区画の Codex など）なら、Claude と同じく
# そのプロセスからウィンドウを探す（Get-SessionWindowProcessId。D-127）
# ---------------------------------------------------------------------------

$script:CodexKeyPrefix = 'codex:'

# hooks.json を扱う関数と、記録の場所は、hook のスクリプトにある。読めなければ Codex のセッションを出さない
$script:CodexHookScript = Join-Path $PSScriptRoot 'andon-codex-hook.ps1'
$script:CodexHookLoaded = $false
if (Test-Path -LiteralPath $script:CodexHookScript -PathType Leaf) {
    try {
        . $script:CodexHookScript
        $script:CodexHookLoaded = $true
    }
    catch { $script:CodexHookLoaded = $false }
}

function Find-CodexCommand {
    <# PATH の codex。npm で入れたときは codex.cmd（同じ場所にある拡張子のない codex は、Windows では起動できない）。なければ $null #>
    $c = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue |
        Where-Object { @('.exe', '.cmd', '.bat') -contains [IO.Path]::GetExtension($_.Source).ToLowerInvariant() } |
        Select-Object -First 1
    if ($c) { return $c.Source }
    return $null
}

function Get-WebSocketHandshake {
    <# WebSocket を始める HTTP の要求（Upgrade）。$Key は 16 バイトの乱数の base64 #>
    param([string]$Key)
    return "GET / HTTP/1.1`r`nHost: localhost`r`nUpgrade: websocket`r`nConnection: Upgrade`r`n" +
    "Sec-WebSocket-Key: $Key`r`nSec-WebSocket-Version: 13`r`n`r`n"
}

function Read-WebSocketHandshake {
    <# 受け取ったバイト（$Buffer の先頭から $Count バイト）から、Upgrade の応答の見出しを読む。見出しが揃っていなければ $null。
       揃っていれば、101（Switching Protocols）か（Ok）と、見出しのバイト数（Length）。見出しの後ろは、もう最初のフレームでありうる #>
    param([byte[]]$Buffer, [int]$Count)
    for ($i = 3; $i -lt $Count; $i++) {
        if ($Buffer[$i - 3] -eq 13 -and $Buffer[$i - 2] -eq 10 -and $Buffer[$i - 1] -eq 13 -and $Buffer[$i] -eq 10) {
            $head = [Text.Encoding]::ASCII.GetString($Buffer, 0, $i + 1)
            $first = ($head -split "`r`n")[0]
            return [pscustomobject]@{ Ok = ($first -match '^HTTP/1\.[01] 101(\s|$)'); Length = $i + 1 }
        }
    }
    return $null
}

function New-WebSocketFrame {
    <# クライアントから送るフレーム（FIN あり）。クライアントのフレームは、4 バイトの $Mask でマスクしなければならない #>
    param([byte[]]$Payload, [int]$Opcode = 1, [byte[]]$Mask)
    if ($null -eq $Payload) { $Payload = New-Object byte[] 0 }
    $len = $Payload.Length
    $head = New-Object System.Collections.Generic.List[byte]
    $head.Add([byte](0x80 -bor $Opcode))
    if ($len -lt 126) { $head.Add([byte](0x80 -bor $len)) }
    elseif ($len -lt 65536) {
        $head.Add([byte]0xFE)
        $head.Add([byte](($len -shr 8) -band 0xFF))
        $head.Add([byte]($len -band 0xFF))
    }
    else {
        $head.Add([byte]0xFF)
        for ($i = 7; $i -ge 0; $i--) { $head.Add([byte](([long]$len -shr (8 * $i)) -band 0xFF)) }
    }
    $head.AddRange($Mask)
    $frame = New-Object byte[] ($head.Count + $len)
    $head.CopyTo($frame, 0)
    $o = $head.Count
    for ($i = 0; $i -lt $len; $i++) { $frame[$o + $i] = [byte]($Payload[$i] -bxor $Mask[$i % 4]) }
    return , $frame
}

function Read-WebSocketFrame {
    <# 受け取ったバイト（$Buffer の $Offset から $Count バイト）から、フレームを 1 つ読む。揃っていなければ $null。
       揃っていれば、Fin、Opcode、Payload（マスクがあれば外したもの）と、使ったバイト数（Length） #>
    param([byte[]]$Buffer, [int]$Offset = 0, [int]$Count, [int]$MaxLength = 16MB)
    if ($Count -lt 2) { return $null }
    $b0 = $Buffer[$Offset]
    $b1 = $Buffer[$Offset + 1]
    $len = [long]($b1 -band 0x7F)
    $pos = 2
    if ($len -eq 126) {
        if ($Count -lt 4) { return $null }
        $len = ([long]$Buffer[$Offset + 2] -shl 8) -bor $Buffer[$Offset + 3]
        $pos = 4
    }
    elseif ($len -eq 127) {
        if ($Count -lt 10) { return $null }
        $len = [long]0
        for ($i = 0; $i -lt 8; $i++) { $len = ($len -shl 8) -bor $Buffer[$Offset + 2 + $i] }
        $pos = 10
    }
    if ($len -lt 0 -or $len -gt $MaxLength) { throw (Get-AndonText 'error.frameTooLarge' $len) }
    $mask = $null
    if (($b1 -band 0x80) -ne 0) {
        if ($Count -lt $pos + 4) { return $null }
        $mask = New-Object byte[] 4
        [Array]::Copy($Buffer, $Offset + $pos, $mask, 0, 4)
        $pos += 4
    }
    if ($Count -lt $pos + $len) { return $null }
    $payload = New-Object byte[] $len
    [Array]::Copy($Buffer, $Offset + $pos, $payload, 0, $len)
    if ($mask) { for ($i = 0; $i -lt $len; $i++) { $payload[$i] = [byte]($payload[$i] -bxor $mask[$i % 4]) } }
    return [pscustomobject]@{ Fin = (($b0 -band 0x80) -ne 0); Opcode = [int]($b0 -band 0x0F); Payload = $payload; Length = [int]($pos + $len) }
}

function New-CodexClient {
    <# デーモンとのやり取りの状態。Phase は Handshake（Upgrade の応答待ち）-> Initializing（initialize の応答待ち）-> Ready。
       切れたら Closed。Ready は、一度でも initialize が通ったか（切れたときに、セッションを残して繋ぎ直すかを決める）。
       Outbox は、送るフレーム（Send-CodexOutbox が書く） #>
    param([string]$Version)
    $rng = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
    $key = New-Object byte[] 16
    $rng.GetBytes($key)
    return [pscustomobject]@{
        Key = [Convert]::ToBase64String($key); Version = $Version; Phase = 'Handshake'; Ready = $false
        Rx = New-Object byte[] 65536; RxCount = 0; Fragment = New-Object System.IO.MemoryStream
        NextId = 1; Pending = @{}; Seen = @{}
        Outbox = New-Object System.Collections.ArrayList; Rng = $rng
    }
}

function Send-CodexFrame {
    param($Client, [byte[]]$Payload, [int]$Opcode = 1)
    $mask = New-Object byte[] 4
    $Client.Rng.GetBytes($mask)
    [void]$Client.Outbox.Add((New-WebSocketFrame -Payload $Payload -Opcode $Opcode -Mask $mask))
}

function Send-CodexRequest {
    <# 要求を送る（Outbox に積む）。答えが来るまで Pending に覚える（10 秒答えがなければ切る。Test-CodexStalled）。
       $ThreadId は尋ねるスレッド、$EntryKey は、その答えを当てるセッション（サブエージェントのスレッドなら、親のセッション） #>
    param($Client, [string]$Method, [hashtable]$Params, [datetime]$Now, [string]$ThreadId = '', [string]$EntryKey = '')
    $id = $Client.NextId
    $Client.NextId++
    $json = ConvertTo-Json -InputObject @{ id = $id; method = $Method; params = $Params } -Compress -Depth 6
    $Client.Pending[[string]$id] = [pscustomobject]@{ Method = $Method; ThreadId = $ThreadId; EntryKey = $EntryKey; SentAt = $Now }
    Send-CodexFrame -Client $Client -Payload ([Text.Encoding]::UTF8.GetBytes($json))
}

function Test-CodexStalled {
    <# $TimeoutSec より前に送った要求に、まだ答えがないか（デーモンが入れ替わると、接続は閉じる知らせのないまま止まる） #>
    param($Client, [datetime]$Now, [int]$TimeoutSec = 10)
    foreach ($p in $Client.Pending.Values) {
        if (($Now - $p.SentAt).TotalSeconds -gt $TimeoutSec) { return $true }
    }
    return $false
}

function Add-CodexBytes {
    <# proxy から読んだバイトを足し、揃ったテキストのメッセージを返す。Upgrade の応答が揃ったら initialize を送る。
       ping には pong を返す。close を受けたか、Upgrade の応答が 101 でなければ、Phase を Closed にする #>
    param($Client, [byte[]]$Bytes, [int]$Count, [datetime]$Now)
    if ($Client.Phase -eq 'Handshake' -and $Client.RxCount -gt 65536) { throw (Get-AndonText 'error.upgradeTooLong') }
    if ($Client.RxCount + $Count -gt $Client.Rx.Length) {
        $grown = New-Object byte[] ([Math]::Max($Client.Rx.Length * 2, $Client.RxCount + $Count))
        [Array]::Copy($Client.Rx, $grown, $Client.RxCount)
        $Client.Rx = $grown
    }
    [Array]::Copy($Bytes, 0, $Client.Rx, $Client.RxCount, $Count)
    $Client.RxCount += $Count
    $messages = New-Object System.Collections.ArrayList
    $pos = 0
    if ($Client.Phase -eq 'Handshake') {
        $h = Read-WebSocketHandshake -Buffer $Client.Rx -Count $Client.RxCount
        if (-not $h) { return , $messages.ToArray() }
        if (-not $h.Ok) { $Client.Phase = 'Closed'; return , $messages.ToArray() }
        $pos = $h.Length
        $Client.Phase = 'Initializing'
        Send-CodexRequest -Client $Client -Method 'initialize' -Now $Now -Params @{
            clientInfo = @{ name = 'andon'; title = 'andon'; version = $Client.Version }
        }
    }
    while ($Client.Phase -ne 'Closed') {
        $f = Read-WebSocketFrame -Buffer $Client.Rx -Offset $pos -Count ($Client.RxCount - $pos)
        if (-not $f) { break }
        $pos += $f.Length
        if ($f.Opcode -eq 8) { $Client.Phase = 'Closed' }
        elseif ($f.Opcode -eq 9) { Send-CodexFrame -Client $Client -Payload $f.Payload -Opcode 10 }
        elseif ($f.Opcode -le 2) {
            # 0 は続きのフレーム。FIN のフレームまでつないで、1 つのメッセージにする
            if ($Client.Fragment.Length + $f.Payload.Length -gt 16MB) { throw (Get-AndonText 'error.messageTooLarge') }
            $Client.Fragment.Write($f.Payload, 0, $f.Payload.Length)
            if ($f.Fin) {
                [void]$messages.Add([Text.Encoding]::UTF8.GetString($Client.Fragment.ToArray()))
                $Client.Fragment.SetLength(0)
            }
        }
    }
    $rest = $Client.RxCount - $pos
    if ($pos -gt 0 -and $rest -gt 0) { [Array]::Copy($Client.Rx, $pos, $Client.Rx, 0, $rest) }
    $Client.RxCount = $rest
    return , $messages.ToArray()
}


function Get-CodexParentStatus {
    <# セッションの親の状態。サブエージェントの待ちを重ねて出しているときは、その下の状態 #>
    param($Entry)
    if ($Entry.AskWait -and $Entry.AskWait.Under) { return $Entry.AskWait.Under.Status }
    return $Entry.Status
}

function Test-CodexAsksOpen {
    <# デーモンに尋ね続けるサブエージェントの許可要求があるか。待っていないと分かり、そのスレッドも止まっていれば、もう尋ねない
       （親が終わっているのに、つないだままにしないため） #>
    param($Entry)
    foreach ($id in $Entry.Asks.Keys) {
        if ((Test-AndonCodexThreadId $id) -and ($Entry.Asks[$id].Answer -ne 'clear' -or $Entry.Asks[$id].Live)) { return $true }
    }
    return $false
}

function Get-CodexDaemonEntries {
    # hook で観測済みの共有デーモンの実行中・待ちと、答えを追っているサブエージェントの許可要求があるものだけを補う。完了は hook に任せる。
    # エラーで止まったものは、次の hook まで尋ねない。
    foreach ($entry in $script:State.Values) {
        if ($entry.Kind -ne 'codex' -or $entry.HostKind -ne 'daemon') { continue }
        if ((Get-CodexParentStatus $entry) -in @('busy','waiting') -or (Test-CodexAsksOpen $entry)) { $entry }
    }
}

function Request-CodexRefresh {
    param($Client, [datetime]$Now, [switch]$NewOnly)
    if ($Client.Phase -ne 'Ready') { return }
    foreach ($entry in Get-CodexDaemonEntries) {
        $threads = [ordered]@{}   # 尋ねるスレッドの ID -> そのスレッドの、最後のイベントの時刻
        if ((Get-CodexParentStatus $entry) -in @('busy','waiting')) { $threads[$entry.Key.Substring($script:CodexKeyPrefix.Length)] = $entry.CodexAt }
        # サブエージェントのスレッドには、そのスレッドの ID で尋ねる。「許可を待っている」の印は、許可を求めたスレッドに付く（D-261）
        foreach ($id in $entry.Asks.Keys) {
            if ((Test-AndonCodexThreadId $id) -and -not $threads.Contains($id)) { $threads[$id] = $entry.Asks[$id].At }
        }
        foreach ($tid in $threads.Keys) {
            if ($NewOnly -and $Client.Seen[$tid] -eq $threads[$tid]) { continue }
            if ($Client.Pending.Values.ThreadId -contains $tid) { continue }
            $Client.Seen[$tid] = $threads[$tid]
            Send-CodexRequest $Client 'thread/read' @{ threadId = $tid; includeTurns = $false } $Now $tid $entry.Key
        }
    }
}

function New-CodexAsk {
    <# サブエージェントの許可要求 1 つ。At は求めた時刻（hook の記録）、Until は、デーモンの答えがないときに hook のとおりに出す時刻。
       Answer は、デーモンの答え（waiting: 利用者を待っている、clear: 待っていない、空: 分からない）。Live は、スレッドが動いているか。
       Shown は、待ちとして出しているか、Told は、この要求を知らせたか #>
    return @{ At = [long]0; Until = [datetime]::MinValue; Answer = ''; Live = $true; Shown = $false; Told = $false }
}

function Update-CodexAsks {
    <# hook の記録にあるサブエージェントの許可要求（$Session.Asks）を取り込む。要求かどうかは、1 件ごとの時刻で見分ける（記録の At は親のもの）。
       $Hold なら、デーモンの答えを $script:CodexHoldSec 秒まで待つ。先にデーモンが待ちと答えていれば、同じ要求とみなす #>
    param($Entry, $Session, [datetime]$Now, [bool]$Hold)
    foreach ($id in @($Entry.Asks.Keys)) { if (-not $Session.Asks.Contains($id)) { $Entry.Asks.Remove($id) } }
    foreach ($id in $Session.Asks.Keys) {
        if (-not $Entry.Asks[$id]) { $Entry.Asks[$id] = New-CodexAsk }
        $ask = $Entry.Asks[$id]
        if ($ask.At -eq $Session.Asks[$id]) { continue }
        # 続けて届いても、待つ時間を延ばさない
        $held = $ask.At -and -not $ask.Answer -and -not $ask.Told
        $ask.At = $Session.Asks[$id]
        $ask.Live = $true
        if ($ask.Answer -eq 'waiting') { continue }
        if (-not $held) { $ask.Until = if ($Hold -and (Test-AndonCodexThreadId $id)) { $Now.AddSeconds($script:CodexHoldSec) } else { $Now } }
        $ask.Answer = ''
        $ask.Told = $false
    }
}

function Hide-CodexAskWait {
    <# 重ねているサブエージェントの待ちを外し、親の状態に戻す。親の状態を読み書きする前に呼ぶ（終わったら Show-CodexAskWait で重ね直す） #>
    param($Entry)
    $wait = $Entry.AskWait
    if (-not $wait -or -not $wait.Under) { return }
    # 重ねているあいだにウィンドウを見たら、その下の完了なども確認したことにする
    if ($wait.Unread -and -not $Entry.Unread) { $wait.Under.Unread = $false }
    $wait.Unread = $Entry.Unread
    foreach ($name in $wait.Under.Keys) { $Entry.$name = $wait.Under[$name] }
    $wait.Under = $null
}

function Show-CodexAskWait {
    <# 待っているサブエージェントがあれば、親の状態に重ねて出す。親も待っていれば（エラーも）、あとから始まったほうを出す #>
    param($Entry)
    $wait = $Entry.AskWait
    $shown = @($Entry.Asks.Values | Where-Object { $_.Shown })
    if (-not $wait -or $wait.Under -or -not $shown.Count) { return }
    if ((Test-EntryAsking $Entry) -and $Entry.Since -ge $wait.Since) { return }
    $wait.Under = @{}
    foreach ($name in 'Status','WaitingFor','Since','AlertAt','Unread') { $wait.Under[$name] = $Entry.$name }
    $Entry.Status = 'waiting'
    $Entry.WaitingFor = if (@($shown | Where-Object { $_.Answer -eq 'waiting' }).Count) { 'approval' } else { 'permission prompt' }
    $Entry.Since = $wait.Since
    $Entry.AlertAt = $wait.AlertAt
    $Entry.Unread = $wait.Unread
}

function Update-CodexAskWait {
    <# サブエージェントの許可要求ごとに、待ちとして出すかを決め直して、重ねる。新しく知らせるものがあれば $true。
       デーモンの答えがあれば、それに従う。なければ hook のとおりに、許可を求めてから親が進んでいなければ、待ちとみなす #>
    param($Entry, [datetime]$Now)
    Hide-CodexAskWait $Entry
    $alert = $false
    foreach ($ask in $Entry.Asks.Values) {
        $due = $ask.Answer -eq 'waiting' -or $Now -ge $ask.Until
        if ($ask.Answer -eq 'clear' -or (-not $ask.Answer -and $ask.At -le $Entry.CodexMovedAt)) { $ask.Shown = $false }
        elseif ($due) { $ask.Shown = $true }
        if ($ask.Shown -and $due -and -not $ask.Told) {
            $ask.Told = $true
            $alert = $true
        }
    }
    # 要求ごとに、経過と通知をやり直す。知らせた待ちをもう一度出すとき（つなぎ直したときなど）は、時刻と既読を保つ
    if ($alert) { $Entry.AskWait = @{ Since = $Now; AlertAt = $Now; Unread = $true; Under = $null } }
    Show-CodexAskWait $Entry
    return $alert
}

function Set-CodexAskAnswer {
    <# サブエージェントのスレッドの状態の答え（$Message）を当てる。戻り値は Invoke-CodexMessage と同じ #>
    param($Entry, $Ask, [string]$ThreadId, $Message, [datetime]$Now)
    $thread = $Message.result.thread
    $type = if (-not $Message.error -and $thread.id -ceq $ThreadId) { [string]$thread.status.type } else { '' }
    $flags = $thread.status.activeFlags
    if ($type -ceq 'active' -and $flags -contains 'waitingOnApproval') {
        $Ask.Answer = 'waiting'
        $Ask.Live = $true
    }
    elseif ($type -ceq 'idle' -or $type -ceq 'notLoaded' -or ($type -ceq 'active' -and $null -ne $flags -and -not $flags.Count)) {
        # あとから本当に待つことがあるので、記録は残し、状態が変わったら尋ね直す
        $Ask.Answer = 'clear'
        $Ask.Live = $type -ceq 'active'
        $Ask.Told = $false
    }
    elseif ($type -cne 'active') { Reset-CodexAskAnswer $Ask }   # 読めない。systemError は、続いているターンでも返るので、当てにしない
    $before = '{0}|{1}|{2}' -f $Entry.Status, $Entry.WaitingFor, $Entry.Since
    $alert = Update-CodexAskWait $Entry $Now
    return [pscustomobject]@{ Changed = $before -cne ('{0}|{1}|{2}' -f $Entry.Status, $Entry.WaitingFor, $Entry.Since); Alert = $alert }
}

function Reset-CodexAskAnswer {
    <# 切れたか、読めなくなった。hook のとおりに扱う。待っていないと分かった要求は、そのまま #>
    param($Ask)
    if ($Ask.Answer -eq 'clear') { return }
    $Ask.Answer = ''
    $Ask.Until = [datetime]::MinValue
}

function Restore-CodexHookStatus {
    param($Entry)
    # 確かめる前に切れたか、読めなかった許可要求は、hook のとおりに出す（Resolve-CodexHolds）
    if ($Entry.ApprovalHold -and -not $Entry.ApprovalHold.Answered) { $Entry.ApprovalHold.Until = [datetime]::MinValue }
    if (-not $Entry.HookSnapshot) { return }
    # 補完中に確認された要求を、切断や照会エラーで未確認に戻さない。
    if (-not $Entry.Unread) { $Entry.HookSnapshot.Unread = $false }
    # 切断は許可待ちの終了を意味しない。後着の hook と照合する情報は残す。
    if ($Entry.DaemonWait) { $Entry.DaemonWait.Unread = $Entry.Unread }
    foreach ($name in $Entry.HookSnapshot.Keys) { $Entry.$name = $Entry.HookSnapshot[$name] }
    $Entry.HookSnapshot = $null
}

function Restore-CodexWait {
    param($Entry)
    $Entry.Status = 'waiting'
    $Entry.Since = $Entry.DaemonWait.Since
    $Entry.AlertAt = $Entry.DaemonWait.AlertAt
    $Entry.Unread = $Entry.DaemonWait.Unread
}

# 許可要求の hook が届いてから、デーモンの答えを待つ時間（秒）。過ぎたら、hook のとおりに知らせる（D-244）
$script:CodexHoldSec = 5

function Test-CodexHoldReady {
    <# 共有デーモンに、すぐに確かめられる見込みがあるか。なければ、許可要求を預からずに知らせる #>
    param([datetime]$Now)
    return [bool]($script:UseDaemon -and ($script:DaemonConnection -or $Now -ge $script:NextDaemonTry))
}

function Resolve-CodexHolds {
    <# 預かっている許可要求のうち、確かめられなかったもの（時間が過ぎた、切れた、読めない）を、hook のとおりに出す。
       知らせるものがあれば $true。知らせないより、余分に知らせるほうを選ぶ #>
    param([datetime]$Now)
    $alert = $false
    foreach ($entry in $script:State.Values) {
        if ($entry.Asks.Count -and (Update-CodexAskWait $entry $Now)) { $alert = $true }
        $hold = $entry.ApprovalHold
        if (-not $hold -or $hold.Answered -or $Now -lt $hold.Until) { continue }
        Hide-CodexAskWait $entry
        $entry.ApprovalHold = $null
        $entry.HookSnapshot = $null
        $entry.DaemonWait = $null
        $entry.Status = 'waiting'
        $entry.WaitingFor = 'permission prompt'
        $entry.Since = $Now
        $entry.AlertAt = $Now
        $entry.Unread = $true
        $alert = $true
        Show-CodexAskWait $entry
    }
    return $alert
}

function Invoke-CodexMessage {
    param($Client, [string]$Text, [datetime]$Now)
    $r = [pscustomobject]@{ Changed = $false; Alert = $false }
    $m = ConvertFrom-Json -InputObject $Text -ErrorAction Stop
    # サーバーからの要求には応答しない。状態変更の通知が来たら最新の状態を読み直す。
    if ($m.method) {
        if ($null -eq $m.id -and $m.method -eq 'thread/status/changed') {
            $Client.Seen.Remove([string]$m.params.threadId)
            $entry = $script:State[$script:CodexKeyPrefix + [string]$m.params.threadId]
            $flags = $m.params.status.activeFlags
            if ($entry -and $flags -notcontains 'waitingOnApproval' -and $flags -notcontains 'waitingOnUserInput') {
                # 待ちが終わった（状態が読めないときも、そうみなす）。待ちのあいだに届いて当てなかった busy の hook を、ここで当てる。
                # 当てないと、すぐに次の待ちが始まったときに、同じ待ちとみなして知らせ損ねる
                $entry.WaitMoved = $true
                Hide-CodexAskWait $entry
                if ($entry.Status -eq 'waiting' -and $entry.HookSnapshot.Status -eq 'busy' -and -not $entry.ApprovalHold) {
                    Restore-CodexHookStatus $entry
                    $entry.DaemonWait = $null
                    $r.Changed = $true
                }
                Show-CodexAskWait $entry
            }
        }
        return $r
    }
    $id = [string]$m.id
    $req = $Client.Pending[$id]
    if (-not $req) { return $r }
    $Client.Pending.Remove($id)
    if ($req.Method -eq 'initialize') {
        if ($m.error -or -not $m.result) { $Client.Phase = 'Closed'; return $r }
        Send-CodexFrame $Client ([Text.Encoding]::UTF8.GetBytes('{"method":"initialized"}'))
        $Client.Phase = 'Ready'
        $Client.Ready = $true
        Request-CodexRefresh $Client $Now
        return $r
    }
    $tid = $req.ThreadId
    $entry = $script:State[$req.EntryKey]
    if (-not $entry -or $entry.HostKind -ne 'daemon') { return $r }
    if ($entry.Key -cne $script:CodexKeyPrefix + $tid) {
        $ask = $entry.Asks[$tid]
        if (-not $ask -or $ask.At -ne $Client.Seen[$tid]) { return $r }
        return Set-CodexAskAnswer $entry $ask $tid $m $Now
    }
    if ($entry.CodexAt -ne $Client.Seen[$tid]) { return $r }
    Hide-CodexAskWait $entry
    try { return Set-CodexThreadAnswer $entry $req $m $Now }
    finally { Show-CodexAskWait $entry }
}

function Set-CodexThreadAnswer {
    <# セッションの親のスレッドの状態の答え（$M）を当てる。$Req は、送った照会（Pending のもの）。戻り値は Invoke-CodexMessage と同じ #>
    param($Entry, $Req, $M, [datetime]$Now)
    $r = [pscustomobject]@{ Changed = $false; Alert = $false }
    $tid = $req.ThreadId
    $thread = $m.result.thread
    $failed = -not $m.error -and $thread.id -ceq $tid -and $thread.status.type -ceq 'systemError'
    if ($failed -and $entry.ErrorSkipTurn -and $entry.ErrorSkipTurn -ceq $entry.CodexTurn) { $failed = $false }
    if (-not $failed -and ($m.error -or $thread.id -cne $tid -or $thread.status.type -ne 'active')) {
        # ターンが終わっていれば、利用者を待っていない
        if ($entry.ApprovalHold -and -not $m.error -and $thread.id -ceq $tid -and $thread.status.type -ceq 'idle') { $entry.ApprovalHold.Answered = $true }
        $r.Changed = $null -ne $entry.HookSnapshot
        Restore-CodexHookStatus $entry
        return $r
    }
    $flags = $thread.status.activeFlags
    $reason = ''
    if ($failed) { $reason = 'error' }
    elseif ($flags -contains 'waitingOnApproval') { $reason = 'approval' }
    elseif ($flags -contains 'waitingOnUserInput') { $reason = 'input needed' }
    elseif ($null -eq $flags -or $flags.Count) { return $r }
    # 復元した表示が既に busy でも、待ちが解けたことを記録する。
    if ($entry.DaemonWait -and $entry.DaemonWait.Reason -ne $reason) {
        if ($entry.DaemonWait.Reason -eq 'approval') {
            # hook の At はプロセスの起動時刻（UTC）。応答待ちの間に出た新しい要求を
            # 捨てないよう、応答を受けた時刻ではなく照会を始めた時刻で区切る。
            $entry.ResolvedApprovalAt = $req.SentAt.ToUniversalTime().Ticks
        }
        $entry.DaemonWait = $null
    }
    if ($failed) {
        # 利用上限などのエラーでターンが終わると、Codex は Stop の hook を動かさない。ターンは終わっているので、待ちと違って、
        # 切れても hook の状態（実行中）に戻さず、次の hook まで残す（D-242）
        $entry.HookSnapshot = $null
        $entry.ApprovalHold = $null
        $entry.ErrorAskedAt = $req.SentAt.ToUniversalTime().Ticks
        $entry.Status = 'error'
        $entry.WaitingFor = ''
        $entry.Since = $Now
        $entry.AlertAt = $Now
        $entry.Unread = $true
        $r.Changed = $true
        $r.Alert = $true
        return $r
    }
    # 預かっていた許可要求に、答えが出た。Codex は、自動のレビューに回す許可でも hook を動かすので、待っていなければ知らせない（D-244）
    if ($entry.ApprovalHold) {
        if ($reason -eq 'approval') {
            # 下で、新しい待ちとして知らせる。切れたときは、hook の許可要求に戻す
            $entry.ApprovalHold = $null
            $entry.HookSnapshot = @{ Status = 'waiting'; WaitingFor = 'permission prompt'; Since = $Now; AlertAt = $Now; Unread = $true }
            $entry.Status = 'busy'
            $entry.WaitingFor = ''
        }
        else {
            # あとから本当に待つことがあるので（ほかの hook が終わるのを待っているなど）、預かった記録は残す
            $entry.ApprovalHold.Answered = $true
            if (-not $reason) {
                $r.Changed = $entry.Status -ne 'busy'
                [void](Set-EntryStatus -Entry $entry -Status 'busy' -Now $Now)
                $entry.WaitingFor = ''
                $entry.HookSnapshot = $null
                return $r
            }
        }
    }
    $status = if ($reason) { 'waiting' } else { 'busy' }
    if ($entry.Status -eq $status -and $entry.WaitingFor -eq $reason) { return $r }
    if (-not $entry.HookSnapshot) {
        $entry.HookSnapshot = @{}
        foreach ($name in 'Status','WaitingFor','Since','AlertAt','Unread') { $entry.HookSnapshot[$name] = $entry.$name }
    }
    if ($entry.DaemonWait) {
        Restore-CodexWait $entry
        $entry.WaitingFor = $reason
        $r.Changed = $true
        return $r
    }
    $r.Alert = Set-EntryStatus $entry $status $Now
    if ($reason -and $entry.WaitingFor -ne $reason -and -not ($reason -eq 'approval' -and $entry.WaitingFor -eq 'permission prompt')) {
        $entry.Since = $Now
        $entry.AlertAt = $Now
        $entry.Unread = $true
        $r.Alert = $true
    }
    # デーモンが通知した待ちを記憶し、再接続で同じ待ちなら既読と経過を戻す
    if ($reason -and $r.Alert) {
        $entry.DaemonWait = @{ Reason = $reason; Since = $entry.Since; AlertAt = $entry.AlertAt; Unread = $entry.Unread }
        $entry.WaitAskedAt = $req.SentAt.ToUniversalTime().Ticks
        $entry.WaitMoved = $false
    }
    $entry.WaitingFor = $reason
    $r.Changed = $true
    return $r
}

function Start-RedirectedProcess {
    <# 標準入出力をつないで、ウィンドウを出さずに起動する。
       .NET Framework は、子の標準入力の先頭に、Console.InputEncoding の BOM を書く。BOM が付くと、相手は 1 行目を読めない。
       BOM のある符号化のときだけ、起動するあいだ BOM なしの UTF-8 にする #>
    param([string]$Exe, [string]$Arguments)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = $Arguments
    $psi.WorkingDirectory = $env:USERPROFILE
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $saved = $null
    try {
        if ([Console]::InputEncoding.GetPreamble().Length -gt 0) {
            $saved = [Console]::InputEncoding
            [Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)
        }
    }
    catch { $saved = $null }
    try { return [Diagnostics.Process]::Start($psi) }
    finally { if ($saved) { try { [Console]::InputEncoding = $saved } catch { } } }
}

function Start-CodexConnection {
    <# codex app-server proxy を起動し、Upgrade の要求を送る。起動できなければ例外 #>
    param([string]$CodexExe, [string]$Version, [datetime]$Now)
    $proc = Start-RedirectedProcess -Exe $CodexExe -Arguments 'app-server proxy'
    $startTime = $null
    try { $startTime = $proc.StartTime } catch { }
    [void]$proc.StandardError.ReadToEndAsync()   # 読まずにおくと、proxy の書き込みが詰まりうる
    $conn = [pscustomobject]@{
        Process = $proc; StartTime = $startTime; Input = $proc.StandardInput.BaseStream; Output = $proc.StandardOutput.BaseStream
        Buffer = New-Object byte[] 65536; ReadTask = $null; Writer = $null; Client = (New-CodexClient -Version $Version)
        StartedAt = $Now; NextHeartbeat = $null   # Receive-CodexConnection が決める
    }
    try {
        # .NET Framework の標準入力の FileStream は、書いたものを Flush するまで溜める。Flush は、proxy が読まないあいだ画面を止めるので、
        # 溜めない FileStream（バッファが 1 バイト）で同じパイプに書き、WriteAsync だけで届くようにする（Send-CodexOutbox）
        $conn.Input = New-Object IO.FileStream($proc.StandardInput.BaseStream.SafeFileHandle, [IO.FileAccess]::Write, 1, $false)
        $conn.ReadTask = $conn.Output.ReadAsync($conn.Buffer, 0, $conn.Buffer.Length)
        $hs = [Text.Encoding]::ASCII.GetBytes((Get-WebSocketHandshake -Key $conn.Client.Key))
        $conn.Input.Write($hs, 0, $hs.Length)
        $conn.Input.Flush()
    }
    catch {
        Stop-CodexConnection -Connection $conn
        throw
    }
    return $conn
}

function Send-CodexOutbox {
    param($Connection)
    $out = $Connection.Client.Outbox
    if ($Connection.Writer) {
        if (-not $Connection.Writer.IsCompleted) { return }
        if ($Connection.Writer.IsFaulted -or $Connection.Writer.IsCanceled) { throw (Get-AndonText 'error.proxySend') }
    }
    if ($out.Count -eq 0) { return }
    $buffer = New-Object IO.MemoryStream
    try {
        foreach ($f in $out) { $buffer.Write($f, 0, $f.Length) }
        $Connection.Writer = $Connection.Input.WriteAsync($buffer.ToArray(), 0, [int]$buffer.Length)
        $out.Clear()
    }
    finally { $buffer.Dispose() }
}

function Receive-CodexConnection {
    <# 読み終えたバイトを扱い、溜まったフレームを送る。待たない（timer から呼ぶ）。一覧が変わったら Changed、新しく待ち・エラー・
       完了になったセッションがあれば Alert。切れたら Closed（proxy が終わった、close を受けた、応答が $TimeoutSec 秒ない、送れない）。
       $HeartbeatSec ごとに取り直す（知らせを取りこぼしても、ここで合う。応答がなければ切れたと分かる） #>
    param($Connection, [datetime]$Now, [int]$TimeoutSec = 10, [int]$HeartbeatSec = 30)
    $r = [pscustomobject]@{ Changed = $false; Alert = $false; Closed = $false }
    $c = $Connection
    $client = $c.Client
    try {
        $chunks = 0
        while ($c.ReadTask -and $c.ReadTask.IsCompleted -and $client.Phase -ne 'Closed' -and $chunks -lt 8) {
            $chunks++
            $n = 0
            try { $n = $c.ReadTask.Result } catch { $n = 0 }
            if ($n -le 0) { $client.Phase = 'Closed'; break }   # proxy が終わった（デーモンがない、入れ替わったなど）
            $messages = Add-CodexBytes -Client $client -Bytes $c.Buffer -Count $n -Now $Now
            $c.ReadTask = $c.Output.ReadAsync($c.Buffer, 0, $c.Buffer.Length)
            foreach ($m in $messages) {
                $x = Invoke-CodexMessage -Client $client -Text $m -Now $Now
                if ($x.Changed) { $r.Changed = $true }
                if ($x.Alert) { $r.Alert = $true }
            }
        }
        if ($null -eq $c.NextHeartbeat) { $c.NextHeartbeat = $Now.AddSeconds($HeartbeatSec) }
        if ($client.Phase -eq 'Ready' -and $Now -ge $c.NextHeartbeat) {
            $c.NextHeartbeat = $Now.AddSeconds($HeartbeatSec)
            Request-CodexRefresh -Client $client -Now $Now
        }
        else { Request-CodexRefresh $client $Now -NewOnly }
        # Upgrade か initialize に答えない、または送った要求に答えない
        if ($client.Phase -ne 'Ready' -and ($Now - $c.StartedAt).TotalSeconds -gt $TimeoutSec) { $client.Phase = 'Closed' }
        if (Test-CodexStalled -Client $client -Now $Now -TimeoutSec $TimeoutSec) { $client.Phase = 'Closed' }
        if ($client.Phase -ne 'Closed') { Send-CodexOutbox -Connection $c }
    }
    catch { $client.Phase = 'Closed' }
    $r.Closed = ($client.Phase -eq 'Closed')
    return $r
}

function Stop-CodexConnection {
    <# proxy を止める。codex.cmd から起動すると cmd、node、codex.exe と続くので、子孫ごと止める #>
    param($Connection)
    if (-not $Connection) { return }
    $p = $Connection.Process
    try { if (-not $p.HasExited) { Stop-ProcessTree -Id $p.Id -StartTime $Connection.StartTime } } catch { }
    try { $p.Dispose() } catch { }
    try { $Connection.Client.Rng.Dispose() } catch { }
    try { $Connection.Client.Fragment.Dispose() } catch { }
}


function Disconnect-CodexDaemon {
    Stop-CodexConnection $script:DaemonConnection
    $script:DaemonConnection = $null
    foreach ($entry in @(Get-CodexDaemonEntries)) {
        Hide-CodexAskWait $entry
        Restore-CodexHookStatus $entry
        $entry.WaitMoved = $true   # 切れているあいだに終わっても、分からない
        # 待ちと確かめたものは、hook から見ても待ちなら「許可要求」に戻す。答えのないものは、Resolve-CodexHolds が知らせる
        foreach ($ask in $entry.Asks.Values) {
            Reset-CodexAskAnswer $ask
            if ($ask.At -le $entry.CodexMovedAt) { $ask.Shown = $false }
        }
        Show-CodexAskWait $entry
    }
}

function Update-CodexDaemon {
    param([datetime]$Now)
    if (-not $script:UseDaemon -or -not @(Get-CodexDaemonEntries).Count) {
        if ($script:DaemonConnection) { Disconnect-CodexDaemon }
        return
    }
    if (-not $script:DaemonConnection) {
        if ($Now -lt $script:NextDaemonTry) { return }
        # 別のデーモンに先に接続しないよう、hook が観測したプロセスの存在を確認する。
        $observed = $false
        foreach ($e in Get-CodexDaemonEntries) {
            if ($e.HostPid -gt 0 -and $e.HostStart -gt 0 -and (Test-CodexHostAlive $e.HostPid $e.HostStart)) {
                $observed = $true
                break
            }
        }
        if (-not $observed) { return }
        $exe = Find-CodexCommand
        if (-not $exe) { $script:NextDaemonTry = $Now.AddSeconds(30); return }
        $script:DaemonConnection = Start-CodexConnection $exe $script:AndonVersion $Now
    }
    $result = Receive-CodexConnection $script:DaemonConnection $Now
    if ($result.Closed) {
        Disconnect-CodexDaemon
        $script:NextDaemonTry = $Now.AddSeconds(30)
        $result.Changed = $true
        $result.Alert = $false
    }
    return $result
}

function Test-CodexKey {
    param([string]$Key)
    return $Key.StartsWith($script:CodexKeyPrefix, [StringComparison]::Ordinal)
}

function ConvertTo-CodexSession {
    <# hook が書いた記録を、Update-CodexState に渡す形にする。読めないもの、知らない状態のものは $null #>
    param($State)
    $id = [string](Get-JsonValue $State 'SessionId')
    $status = [string](Get-JsonValue $State 'Status')
    if (-not $id -or @('busy', 'waiting', 'idle') -notcontains $status) { return $null }
    $at = [long](Get-JsonValue $State 'At')
    $waitingFor = [string](Get-JsonValue $State 'WaitingFor')
    # サブエージェントの許可要求（スレッドの ID -> 求めた時刻）。ID の形が違うものは、デーモンに尋ねられない要求（-）にする
    $asks = @{}
    $lastAt = $at
    $list = Get-JsonValue $State 'AgentAsks'
    if ($list) {
        foreach ($p in $list.PSObject.Properties) {
            $name = if (Test-AndonCodexThreadId $p.Name) { $p.Name } else { '-' }
            if ([long]$p.Value -gt [long]$asks[$name]) { $asks[$name] = [long]$p.Value }
            if ([long]$p.Value -gt $lastAt) { $lastAt = [long]$p.Value }
        }
    }
    # 0.4.2 までの hook の記録。サブエージェントの許可要求を、親の状態に印（Agent）を付けて書いていた
    if ($status -eq 'waiting' -and [bool](Get-JsonValue $State 'Agent')) {
        $asks['-'] = $at
        $at--
        $status = 'busy'
        $waitingFor = ''
    }
    return [pscustomobject]@{
        Key = $script:CodexKeyPrefix + $id; Status = $status; WaitingFor = $waitingFor
        Done = [bool](Get-JsonValue $State 'Done'); Interrupted = [bool](Get-JsonValue $State 'Interrupted')
        Cwd = [string](Get-JsonValue $State 'Cwd'); At = $at; LastAt = $lastAt; Asks = $asks
        Turn = [string](Get-JsonValue $State 'Turn')
        HostPid = [int](Get-JsonValue $State 'HostPid'); HostStart = [long](Get-JsonValue $State 'HostStart')
        HostKind = [string](Get-JsonValue $State 'HostKind')
    }
}

function Get-CodexDiagnostics {
    # 記録や設定を変更せず、会話・コマンド・パスを表示しない。
    param([string]$Path, [string]$Dir, [int]$Count)
    $total = $script:AndonCodexHookEvents.Count
    try {
        $missing = @(Get-MissingCodexHooks (Read-AndonCodexHooksFile $Path))
        $lines = @(Get-AndonText 'codex.checkHooks' ($total - $missing.Count), $total)
        if ($missing.Count) { $lines += Get-AndonText 'codex.checkMissing' ($missing -join (Get-AndonText 'list.separator')) }
    }
    catch { $lines = @(Get-AndonText 'codex.checkUnreadable') }
    $errors = 0
    $last = $null
    if ([IO.Directory]::Exists($Dir)) {
        try {
            $files = [IO.Directory]::GetFiles($Dir, '*.json')
            $lines += Get-AndonText 'codex.checkFolder'
            foreach ($file in $files) {
                try {
                    $record = ConvertFrom-Json -InputObject (Read-AndonCodexText $file) -ErrorAction Stop
                    if ($record.Status -ne 'ended' -and -not (ConvertTo-CodexSession $record)) { $errors++; continue }
                    if ([long]$record.At -le 0) { $errors++; continue }
                    $time = [datetime]::new([long]$record.At, [DateTimeKind]::Utc).ToLocalTime()
                    if ($null -eq $last -or $time -gt $last) { $last = $time }
                }
                catch { $errors++ }
            }
        }
        catch { $lines += Get-AndonText 'codex.checkFolderUnreadable' }
    }
    else { $lines += Get-AndonText 'codex.checkFolderMissing' }
    $when = if ($last) { $last.ToString('yyyy-MM-dd HH:mm:ss') } else { Get-AndonText 'codex.checkNone' }
    $lines += (Get-AndonText 'codex.checkLatest' $when), (Get-AndonText 'codex.checkCount' $Count),
    (Get-AndonText 'codex.checkErrors' $errors), (Get-AndonText 'codex.checkTrust')
    return ($lines -join "`n")
}

function Read-CodexSessions {
    <# 記録のフォルダから、Codex のセッションを読む。専用のターミナルで生存を確認できず最後のイベントから $StaleHours 時間たったものと、Codex のプロセスが
       なくなったもの（$IsAlive が $false を返すもの）は、記録を消して除く（SessionEnd が来ないまま終わったときのため）。
       $IsAlive は、Codex のプロセスの PID と起動時刻（UTC の Ticks）を受け取る。読めない記録は、消さずに飛ばす。
       終了の印（hook が SessionEnd で書く ended。遅れて届いたイベントでセッションを戻さないためのもの。D-231）は、一覧に出さず、
       $EndedMinutes 分たったら消す（hook の時間の上限は 30 秒なので、それより遅れて書く hook はない）。
       hook が記録を書いている途中なら、例外にする（呼ぶ側は、今の一覧のまま、次の回に読み直す）。置き換えの途中の記録は一瞬見えないので、
       そのまま読むと、セッションが消えてから出直したことになり、完了の通知が出ない #>
    param([string]$Dir, [datetime]$Now, [scriptblock]$IsAlive, [int]$StaleHours = 24, [int]$EndedMinutes = 5)
    $result = @()
    if (-not [IO.Directory]::Exists($Dir)) { return , $result }
    $limit = $Now.ToUniversalTime().AddHours(-$StaleHours).Ticks
    $endedLimit = $Now.ToUniversalTime().AddMinutes(-$EndedMinutes).Ticks
    $lock = Enter-AndonCodexLock -WaitMs 100
    try {
        if ($lock.Busy) { throw (Get-AndonText 'error.codexHookBusy') }
        foreach ($f in [IO.Directory]::GetFiles($Dir, '*.json')) {
            $s = $null
            $dead = $false
            try {
                $record = ConvertFrom-Json -InputObject (Read-AndonCodexText -Path $f) -ErrorAction Stop
                if ([string](Get-JsonValue $record 'Status') -eq 'ended') { $dead = [long](Get-JsonValue $record 'At') -lt $endedLimit }
                else {
                    $s = ConvertTo-CodexSession $record
                    # 共有プロセスは個々のセッションが終了しても残るため、期限を延長しない。
                    if ($s) {
                        $dedicated = $s.HostKind -eq 'terminal' -and $s.HostPid -gt 0 -and $s.HostStart -gt 0 -and $IsAlive
                        $dead = $s.LastAt -lt $limit -and -not $dedicated
                    }
                }
            }
            catch { $s = $null; $dead = $false }
            if (-not $s -and -not $dead) { continue }
            if (-not $dead -and $s.HostPid -gt 0 -and $IsAlive) { $dead = -not (& $IsAlive $s.HostPid $s.HostStart) }
            if ($dead) {
                try { [IO.File]::Delete($f) } catch { }
                continue
            }
            $result += $s
        }
        # 途中で止められた hook の一時ファイルを片付ける（新しいものは、書いている途中かもしれない）
        $tmpLimit = $Now.ToUniversalTime().AddHours(-1)
        foreach ($f in [IO.Directory]::GetFiles($Dir, '*.tmp')) {
            try { if ([IO.File]::GetLastWriteTimeUtc($f) -lt $tmpLimit) { [IO.File]::Delete($f) } } catch { }
        }
    }
    finally { Exit-AndonCodexLock $lock }
    return , $result
}

function Update-CodexState {
    <# Codex のセッションの一覧（ConvertTo-CodexSession の形）を取り込み、新しく待ち・完了になったものがあれば $true を返す。
       一覧にない Codex のセッションは消す。Claude のセッションには触れない。
       完了（Stop）は、前の状態によらず未確認にする（PostToolUse を使わないので、許可したあとのターンの終わりも、待ちから
       待機に見えるため）。中断（Interrupt）は既読にする（手元で止めたので）。VS Code の拡張機能のセッションは、
       待機なら一覧に出さない（Sdk。D-112）。$HoldApproval なら、共有デーモンの許可要求は、知らせずに預かる。デーモンの答え
       （Invoke-CodexMessage）か、時間切れ（Resolve-CodexHolds）で知らせる。サブエージェントの許可要求は、親の状態と分けて持ち、
       表示にだけ重ねる（Update-CodexAsks。D-261） #>
    param([object[]]$Sessions, [datetime]$Now, [switch]$HoldApproval)
    $alert = $false
    $alive = @{}
    foreach ($s in $Sessions) { if ($s -and $script:State[$s.Key]) { Hide-CodexAskWait $script:State[$s.Key] } }
    foreach ($s in $Sessions) {
        if (-not $s) { continue }
        $alive[$s.Key] = $true
        $entry = $script:State[$s.Key]
        $sameHostApproval = $entry -and $s.At -gt $entry.CodexAt -and $s.Status -eq 'waiting' -and
            $s.WaitingFor -eq 'permission prompt' -and $s.HostKind -eq 'daemon' -and
            $s.HostPid -eq $entry.HostPid -and $s.HostStart -eq $entry.HostStart
        # 待ちかエラーより前に起動した hook が、遅れて届いた（hook は、起動してから書くまでに 2 秒ほどかかる）。エラーでは、ターンが
        # 終わっているので、許可要求も古い
        $askedAt = [long]0
        $lateStatus = @('busy')
        if ($entry -and (Test-EntryError $entry)) { $askedAt = $entry.ErrorAskedAt; $lateStatus = @('busy', 'waiting') }
        elseif ($entry -and ($entry.DaemonWait -or $entry.Status -eq 'waiting')) { $askedAt = $entry.WaitAskedAt }
        # デーモンが待ちの終わりを知らせてこなければ、待ちのあとに起動した hook（並行して動いている道具など）でも、待ちは続いている。
        # 時刻だけでは見分けられない（尋ねてから答えを読むまでに 1 秒ほどかかり、そのあいだにも hook が起動する）
        $waitGoesOn = $entry -and $entry.Status -eq 'waiting' -and $entry.HookSnapshot -and -not $entry.WaitMoved -and $s.Status -eq 'busy'
        $lateHook = $entry -and $lateStatus -contains $s.Status -and $s.At -gt $entry.CodexAt -and ($s.At -le $askedAt -or $waitGoesOn) -and
            $s.HostPid -eq $entry.HostPid -and $s.HostStart -eq $entry.HostStart
        # 前の待ちが終わったあとの許可要求は、まだ hook の届いていない前の要求の分ではない
        if ($sameHostApproval -and $entry.WaitMoved -and $s.At -gt $entry.WaitAskedAt -and $entry.DaemonWait.Reason -eq 'approval') { $entry.DaemonWait = $null }
        # 解消済みの要求は再読しても表示に当てない。セッション自体は alive に残す。
        if ($sameHostApproval -and $s.At -le $entry.ResolvedApprovalAt) { continue }
        $hold = $null
        if ($HoldApproval -and $s.Status -eq 'waiting' -and $s.WaitingFor -eq 'permission prompt' -and $s.HostKind -eq 'daemon') {
            $hold = @{ Until = $Now.AddSeconds($script:CodexHoldSec); Answered = $false }
            # 続けて届いても、待つ時間を延ばさない
            if ($entry.ApprovalHold -and -not $entry.ApprovalHold.Answered) { $hold.Until = $entry.ApprovalHold.Until }
        }
        # 遅れた hook では、確かめている途中の要求を落とさない
        if ($entry -and $entry.CodexAt -ne $s.At -and -not $lateHook) { $entry.ApprovalHold = $null }
        if (-not $entry) {
            $status = if ($hold) { 'busy' } else { $s.Status }
            $entry = New-StateEntry -Key $s.Key -Status $status -StartedAt $null -Now $Now
            $entry.ApprovalHold = $hold
            $entry.Kind = 'codex'   # ウィンドウは、Codex のプロセスがターミナルの中にあるときだけ探す（Get-SessionWindowProcessId）
            $script:State[$s.Key] = $entry
            if ($entry.Unread) { $alert = $true }
        }
        elseif ($entry.DaemonWait.Reason -eq 'approval' -and $sameHostApproval) {
            # 接続中なら復元先だけを更新。切断中なら通知せずに hook の表示に移る。
            if ($entry.HookSnapshot) {
                $entry.HookSnapshot = @{
                    Status = $s.Status; WaitingFor = $s.WaitingFor; Since = $entry.Since
                    AlertAt = $entry.AlertAt; Unread = $entry.Unread
                }
            }
            else { Restore-CodexWait $entry }
            $entry.DaemonWait = $null
        }
        elseif ($lateHook) {
            # 待ちもエラーも続いているので、消さない（消すと、次の照会で同じものをもう一度通知し、既読も戻る）。待ちは、切れたときに
            # 戻す先だけを、実行中にする。許可要求の hook も届いていて（DaemonWait がない）、尋ねる前に起動した hook なら、戻す先も変えない
            if ((Test-EntryError $entry) -or (-not $entry.DaemonWait -and $s.At -le $entry.WaitAskedAt)) { }
            elseif ($entry.HookSnapshot) {
                if ($entry.HookSnapshot.Status -ne 'busy') { $entry.HookSnapshot.Since = $Now }
                $entry.HookSnapshot.Status = 'busy'
                $entry.HookSnapshot.WaitingFor = ''
                $entry.HookSnapshot.Unread = $false
            }
            else { [void](Set-EntryStatus -Entry $entry -Status 'busy' -Now $Now) }
        }
        elseif ($hold -and $entry.CodexAt -ne $s.At) {
            # もう待ちを出しているなら、確かめるまで消さない
            if (-not $sameHostApproval -or $entry.Status -ne 'waiting') {
                Restore-CodexHookStatus $entry
                $entry.DaemonWait = $null
                [void](Set-EntryStatus -Entry $entry -Status 'busy' -Now $Now)
                $entry.WaitingFor = ''
            }
            $entry.ApprovalHold = $hold
        }
        elseif ($entry.CodexAt -ne $s.At) {
            Restore-CodexHookStatus $entry
            $entry.DaemonWait = $null
            # デーモンは、ターンを止めないエラー（進行中のターンへの割り込みを断ったなど）でも systemError を返し、次のターンまで変えない。
            # 同じターンが進んだら、止まっていなかったと分かるので、そのターンでは使わない（使うと、モデル呼び出しのたびに通知する）
            if ((Test-EntryError $entry) -and $s.Status -eq 'busy' -and $s.Turn -ceq $entry.CodexTurn) { $entry.ErrorSkipTurn = $s.Turn }
            $changed = $false
            if ($s.Done -or $s.Status -eq 'waiting') {
                # 許可要求は同じターンに続けて届く。新しい要求ごとに経過と通知をリセットする。
                if ($s.Status -eq 'waiting' -or $entry.Status -ne $s.Status) { $entry.Status = $s.Status; $entry.Since = $Now }
                $entry.Unread = $true
                $entry.AlertAt = $Now
                $changed = $true
            }
            elseif (Set-EntryStatus -Entry $entry -Status $s.Status -Now $Now) { $changed = $true }
            if ($s.Interrupted) {
                $entry.Unread = $false
                $entry.AlertAt = $null
                $changed = $false
            }
            if ($changed) { $alert = $true }
        }
        # 解けた時刻より前の記録なら、残しておく（そのあとに、解けた許可要求の hook が届くことがある）
        if ($s.At -gt $entry.ResolvedApprovalAt) { $entry.ResolvedApprovalAt = [long]0 }
        $entry.CodexAt = $s.At
        $entry.CodexTurn = $s.Turn
        if ($s.Status -ne 'waiting') { $entry.CodexMovedAt = $s.At }
        $entry.Cwd = $s.Cwd
        if (-not $entry.HookSnapshot -and -not $entry.ApprovalHold -and -not ($lateHook -and $entry.Status -eq 'waiting')) { $entry.WaitingFor = $s.WaitingFor }
        $entry.Sdk = ($s.HostKind -eq 'vscode')
        # 同じセッション ID でも再開先のプロセスが違えば、所属を調べ直す。
        if ($entry.HostPid -ne $s.HostPid -or $entry.HostStart -ne $s.HostStart -or $entry.HostKind -ne $s.HostKind) {
            $entry.Group = $null
        }
        $entry.HostPid = $s.HostPid
        $entry.HostStart = $s.HostStart
        $entry.HostKind = $s.HostKind
    }
    foreach ($s in $Sessions) {
        if (-not $s) { continue }
        Update-CodexAsks $script:State[$s.Key] $s $Now ($HoldApproval -and $s.HostKind -eq 'daemon')
        if (Update-CodexAskWait $script:State[$s.Key] $Now) { $alert = $true }
    }
    foreach ($k in @($script:State.Keys)) {
        if ((Test-CodexKey $k) -and -not $alive.ContainsKey($k)) { $script:State.Remove($k) }
    }
    return $alert
}

function Update-CodexNames {
    <# 一覧に出す Codex のセッションの名前を決める。$Entries は、一覧に出すものだけ（Test-SessionVisible で絞ったもの）。
       同じフォルダに 2 つ以上あれば、ID 順の番号を添える（「app #2」）。1 つだけなら空のまま（フォルダの名前で出る）。
       出していないもの（待機中の VS Code のセッションなど）は数えない（数えると、1 行しか見えないのに番号が付く）。
       確認しただけで一覧から消えるものがあるので、一覧を描くときと、通知を出すときに、そのつど決め直す #>
    param([object[]]$Entries)
    $rows = @($Entries | Where-Object { $_ -and $_.Kind -eq 'codex' } | Sort-Object { [string]$_.Key })
    $totals = @{}
    $numbers = @{}
    foreach ($row in $rows) { $totals[[string]$row.Cwd]++ }
    foreach ($row in $rows) {
        $row.Name = ''
        $cwd = [string]$row.Cwd
        if ($totals[$cwd] -gt 1) {
            $numbers[$cwd]++
            $row.Name = '{0} #{1}' -f (Get-CwdLeaf $cwd), $numbers[$cwd]
        }
    }
}

function Clear-CodexState {
    <# Codex のセッションを全部消す（andon の hook を外したとき）。消したものがあれば $true #>
    $removed = $false
    foreach ($k in @($script:State.Keys)) {
        if (Test-CodexKey $k) { $script:State.Remove($k); $removed = $true }
    }
    return $removed
}

# ---------------------------------------------------------------------------
# Orca のリモート（ペアリングした Orca サーバー）のセッション（D-141、D-143、D-145、D-147）。
# 利用者がトレイのメニューで選んだペアリング先だけを、Orca の CLI（orca worktree ps --environment <ID> --json）で読む。
# CLI は、この PC からペアリング先へ通信する。この PC で Orca が動いているときだけ読み、andon からは Orca を起動しない。
# 出力にはプロンプトや返事の文字も入るが、使うのは、状態、エージェントの種類、区画、プロジェクトと workspace の名前、パス、状態が変わった時刻だけ。
# ほかは捨て、保存しない。CLI が返す文字は信用せず、ID の形と長さを確かめてから使う。
# セッションのキーは orca:<ペアリング先の ID>:<区画（paneKey）>。この PC にプロセスがないので、ウィンドウは探さない
# ---------------------------------------------------------------------------

$script:OrcaKeyPrefix = 'orca:'

function Test-OrcaKey {
    param([string]$Key)
    return $Key.StartsWith($script:OrcaKeyPrefix, [StringComparison]::Ordinal)
}

function Test-OrcaId {
    <# Orca の CLI が返す ID（ペアリング先の ID、区画の paneKey、ターミナルの handle）の形。CLI の引数やキーに使うので、
       英数字で始まり、英数字と _ . : - だけの、128 文字までのものに限る #>
    param([string]$Value)
    return $Value -cmatch '^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}\z'
}

function ConvertTo-OrcaText {
    <# Orca の CLI が返す文字（名前、パス）を、一覧に出せる 1 行にする。制御文字を空白にし、前後の空白を除き、$Max 文字で切る #>
    param($Value, [int]$Max = 200)
    if ($null -eq $Value -or $Value -isnot [string]) { return '' }
    $text = ([regex]::Replace([string]$Value, '[\x00-\x1F\x7F]', ' ')).Trim()
    if ($text.Length -gt $Max) { $text = $text.Substring(0, $Max) }
    return $text
}

function ConvertFrom-OrcaResult {
    <# Orca の CLI の --json の出力から、result を返す。空、JSON でない、ok でなければ例外。$What は例外に書くコマンドの名前 #>
    param([string]$Json, [string]$What = 'orca')
    if ([string]::IsNullOrWhiteSpace($Json)) { throw (Get-AndonText 'error.outputEmpty' $What) }
    $start = $Json.IndexOf('{')
    $end = $Json.LastIndexOf('}')
    if ($start -lt 0 -or $end -lt $start) { throw (Get-AndonText 'error.outputNotJson' $What) }
    $o = ConvertFrom-Json -InputObject $Json.Substring($start, $end - $start + 1) -ErrorAction Stop
    if ((Get-JsonValue $o 'ok') -ne $true) { throw (Get-AndonText 'error.commandFailed' $What) }
    return (Get-JsonValue $o 'result')
}

function ConvertFrom-OrcaEnvironmentList {
    <# orca environment list --json の出力から、ペアリング先の一覧（Id、Name）を返す。ID の形が違うものは除く。
       名前がなければ ID を名前にする。読めなければ例外 #>
    param([string]$Json)
    $result = ConvertFrom-OrcaResult -Json $Json -What 'orca environment list --json'
    $list = @()
    foreach ($e in @(Get-JsonValue $result 'environments')) {
        if ($null -eq $e) { continue }
        $id = Get-JsonValue $e 'id'
        if ($id -isnot [string] -or -not (Test-OrcaId $id)) { continue }
        $name = ConvertTo-OrcaText (Get-JsonValue $e 'name') -Max 60
        if (-not $name) { $name = $id }
        $list += [pscustomobject]@{ Id = $id; Name = $name }
    }
    return , $list
}

function ConvertTo-OrcaRemoteSessions {
    <# orca worktree ps --environment <ID> --json の出力から、ペアリング先 $EnvId のセッションの一覧を作る。読めなければ例外。
       一覧が切れていれば（result.truncated）も例外（切れた分のセッションを、終わったものとして消さないため）。
       - エージェントの種類（agentType）が claude か codex の行だけを使う。ほかのエージェントは出さない
       - ほかの区画から起動された行（parentPaneKey があるもの）は出さない
       - 区画（paneKey）の形が違う行は出さない
       - 名前は「プロジェクトの名前 : workspace の名前」。同じ workspace に 2 つ以上あれば、区画の ID の順の番号を付ける
       - 状態（state）は、working を実行中（busy）、waiting を待ち（waiting）、done を完了（idle で Done）、idle を待機（idle）にする。
         待ちのうち、Orca が止まっていると見ているもの（programStatus.state が blocked。許可を求める画面で確かめた）は、許可待ち。
         中断した done（interrupted）は、完了にしない（手元で止めたので）。
         知らない状態は、英小文字と - だけのものを、そのまま状態にする（一覧には出すが、知らせない。Get-Rank は 3）
       - At は、状態が変わった時刻（stateStartedAt。ペアリング先の時計）。変わったかを見るためだけに使い、経過には使わない
       - Active は、実行中か待ちか（取りに行く間隔を決める。Get-OrcaRemoteInterval） #>
    param([string]$Json, [string]$EnvId)
    if (-not (Test-OrcaId $EnvId)) { throw (Get-AndonText 'error.orcaId') }
    $result = ConvertFrom-OrcaResult -Json $Json -What 'orca worktree ps --json'
    if ((Get-JsonValue $result 'truncated') -eq $true) { throw (Get-AndonText 'error.listTruncated' 'orca worktree ps --json') }
    $sessions = @()
    $seen = @{}
    foreach ($w in @(Get-JsonValue $result 'worktrees')) {
        if ($null -eq $w) { continue }
        # 名前は「プロジェクトの名前 : workspace の名前」（workspace の名前は main などで、それだけでは見分けにくいため。D-151）。
        # 片方しかなければ、ある方だけ
        $project = ConvertTo-OrcaText (Get-JsonValue $w 'repo') -Max 60
        $name = ConvertTo-OrcaText (Get-JsonValue $w 'displayName') -Max 100
        if ($project -and $name) { $name = '{0} : {1}' -f $project, $name }
        elseif ($project) { $name = $project }
        $path = ConvertTo-OrcaText (Get-JsonValue $w 'path') -Max 260
        $inWorkspace = @()   # この workspace のセッション。2 つ以上あれば、名前に番号を付ける
        foreach ($a in @(Get-JsonValue $w 'agents')) {
            if ($null -eq $a) { continue }
            $agent = Get-JsonValue $a 'agentType'
            if ($agent -isnot [string] -or @('claude', 'codex') -cnotcontains $agent) { continue }
            if (Get-JsonValue $a 'parentPaneKey') { continue }
            $pane = Get-JsonValue $a 'paneKey'
            if ($pane -isnot [string] -or -not (Test-OrcaId $pane)) { continue }
            $key = $script:OrcaKeyPrefix + $EnvId + ':' + $pane
            if ($seen.ContainsKey($key)) { continue }
            $state = Get-JsonValue $a 'state'
            if ($state -isnot [string]) { continue }
            $status = $null
            $done = $false
            $waitingFor = ''
            switch -CaseSensitive ($state) {
                'working' { $status = 'busy' }
                'waiting' {
                    $status = 'waiting'
                    if ((Get-JsonValue (Get-JsonValue $a 'programStatus') 'state') -ceq 'blocked') { $waitingFor = 'permission prompt' }
                }
                'done' { $status = 'idle'; $done = ((Get-JsonValue $a 'interrupted') -ne $true) }
                'idle' { $status = 'idle' }
                # andon が自分の意味で使う状態の名前（busy、shell）は、知らない状態として出さない
                default { if ($state -cmatch '^[a-z][a-z-]{0,23}\z' -and @('busy', 'shell') -cnotcontains $state) { $status = $state } }
            }
            if (-not $status) { continue }
            $at = [long]0
            $started = Get-JsonValue $a 'stateStartedAt'
            if ($started -is [int] -or $started -is [long] -or $started -is [double] -or $started -is [decimal]) {
                try { $at = [long]$started } catch { $at = [long]0 }
            }
            $seen[$key] = $true
            $inWorkspace += [pscustomobject]@{
                Key = $key; Status = $status; WaitingFor = $waitingFor; Done = $done; Name = $name; Cwd = $path
                Agent = $agent; PaneKey = $pane; At = $at; Active = ($status -eq 'busy' -or $status -eq 'waiting')
            }
        }
        # 同じ workspace に 2 つ以上あれば、区画の ID の順に (1)、(2)… を付ける（D-152）。区画の ID は変わらないので、
        # セッションが増えたり減ったりしなければ、番号は変わらない
        if ($inWorkspace.Count -ge 2) {
            $panes = [string[]]@($inWorkspace | ForEach-Object { $_.PaneKey })
            [Array]::Sort($panes, [StringComparer]::Ordinal)
            foreach ($s in $inWorkspace) {
                $number = '({0})' -f ([Array]::IndexOf($panes, [string]$s.PaneKey) + 1)
                if ($s.Name) { $s.Name = '{0} {1}' -f $s.Name, $number } else { $s.Name = $number }
            }
        }
        $sessions += $inWorkspace
    }
    return , $sessions
}

function Update-OrcaRemoteState {
    <# ペアリング先 $EnvId のセッションの一覧（ConvertTo-OrcaRemoteSessions の形）を取り込み、新しく待ち・完了になったものが
       あれば $true を返す。一覧にない、そのペアリング先のセッションは消す。ほかのセッションには触れない。
       完了（Done）は、状態が変わった時刻（At）が前と違えば、前の状態によらず未確認にする（取りに行く間隔が長いあいだに、
       実行中を見ないまま次の完了になることがあるため。D-147）。初めて見たときに完了しているものは、いつ終わったか
       分からないので既読にする（New-StateEntry） #>
    param([object[]]$Sessions, [string]$EnvId, [string]$EnvName, [datetime]$Now)
    $alert = $false
    $alive = @{}
    $prefix = $script:OrcaKeyPrefix + $EnvId + ':'
    foreach ($s in $Sessions) {
        if (-not $s -or -not ([string]$s.Key).StartsWith($prefix, [StringComparison]::Ordinal)) { continue }
        $alive[$s.Key] = $true
        $entry = $script:State[$s.Key]
        if (-not $entry) {
            $entry = New-StateEntry -Key $s.Key -Status $s.Status -StartedAt $null -Now $Now
            $entry.Kind = 'orca'    # この PC にプロセスがないので、ウィンドウは探さない（Get-SessionWindowProcessId）
            $entry.Sdk = $false     # 起動引数は調べない
            $script:State[$s.Key] = $entry
            if ($entry.Unread) { $alert = $true }
        }
        elseif ($s.Done -and $entry.CodexAt -ne $s.At) {
            if ($entry.Status -ne $s.Status) { $entry.Status = $s.Status; $entry.Since = $Now }
            $entry.Unread = $true
            $entry.AlertAt = $Now
            $alert = $true
        }
        elseif ($entry.Status -eq 'waiting' -and $s.Status -eq 'waiting' -and $entry.CodexAt -ne $s.At) {
            # 取りに行く間隔が長いあいだに、答えて、同じ待ちにもう一度なった。前の待ちの確認済みを、次の待ちに持ち越さない
            $entry.Seen = ''
        }
        elseif (Set-EntryStatus -Entry $entry -Status $s.Status -Now $Now) {
            # 完了でない idle（中断した done など）に変わったときは、知らせない
            if ($s.Status -eq 'idle' -and -not $s.Done) { $entry.Unread = $false; $entry.AlertAt = $null }
            else { $alert = $true }
        }
        $entry.CodexAt = $s.At   # 状態が変わった時刻（ペアリング先の時計）。Codex のセッションと同じ項目に置く
        $entry.Name = $s.Name
        $entry.Cwd = $s.Cwd
        $entry.WaitingFor = $s.WaitingFor
        $entry.Agent = $s.Agent
        $entry.Remote = [pscustomobject]@{ EnvId = $EnvId; EnvName = $EnvName; PaneKey = $s.PaneKey }
    }
    foreach ($k in @($script:State.Keys)) {
        if (([string]$k).StartsWith($prefix, [StringComparison]::Ordinal) -and -not $alive.ContainsKey($k)) { $script:State.Remove($k) }
    }
    return $alert
}

function Clear-OrcaRemoteState {
    <# Orca のリモートのセッションを消す（ペアリング先の選択を外したとき、Orca が動いていないとき、続けて読めなかったとき）。
       $EnvId を渡せば、そのペアリング先のものだけ。消したものがあれば $true #>
    param([string]$EnvId = '')
    $prefix = $script:OrcaKeyPrefix
    if ($EnvId) { $prefix = $script:OrcaKeyPrefix + $EnvId + ':' }
    $removed = $false
    foreach ($k in @($script:State.Keys)) {
        if (([string]$k).StartsWith($prefix, [StringComparison]::Ordinal)) { $script:State.Remove($k); $removed = $true }
    }
    return $removed
}

function Get-OrcaRemoteInterval {
    <# 次にペアリング先を読むまでの秒数（D-147）。実行中か待ちのセッションが 1 つでもあれば $ActiveSec、なければ $IdleSec。
       完了や待機の行は、Orca に残り続けるので、数えない。読めなかったとき（$Failed）は $IdleSec #>
    param([object[]]$Sessions, [switch]$Failed, [int]$ActiveSec = 10, [int]$IdleSec = 60)
    if ($Failed) { return $IdleSec }
    foreach ($s in @($Sessions)) { if ($s -and $s.Active) { return $ActiveSec } }
    return $IdleSec
}

function Get-OrcaRemoteStep {
    <# ペアリング先を読む処理が、今の回にすることを決める。
       - clear: 選んだペアリング先がない、または Orca が動いていない。動かしている CLI を止め、リモートのセッションを消す
       - wait: CLI が動いていて、まだ返っていない
       - timeout: CLI が $TimeoutSec たっても返らない。止めて、読めなかったものとして扱う
       - collect: CLI が返った。出力を取り込む
       - start: 次に読む時刻（$Next）になった。CLI を起動する
       - none: 何もしない #>
    param([datetime]$Now, [int]$Selected, [bool]$OrcaRunning, [bool]$Running, [bool]$Completed, $Started, $Next, [int]$TimeoutSec = 15)
    if ($Selected -le 0 -or -not $OrcaRunning) { return 'clear' }
    if ($Running) {
        if ($Completed) { return 'collect' }
        if ($Started -is [datetime] -and ($Now - $Started).TotalSeconds -gt $TimeoutSec) { return 'timeout' }
        return 'wait'
    }
    if ($Next -isnot [datetime] -or $Now -ge $Next) { return 'start' }
    return 'none'
}

function Get-OrcaRemoteDue {
    <# 選んだペアリング先（$Ids）のうち、次に読むもの（ID と、読む時刻）。読む時刻が決まっていないもの（$Next にないもの）が
       あれば、それを先に（時刻は $null）。なければ、時刻が一番早いもの。選んだものがなければ $null #>
    param([string[]]$Ids, [hashtable]$Next)
    $best = $null
    foreach ($id in @($Ids)) {
        if (-not $id) { continue }
        if (-not $Next -or $Next[$id] -isnot [datetime]) { return [pscustomobject]@{ Id = $id; At = $null } }
        if ($null -eq $best -or $Next[$id] -lt $best.At) { $best = [pscustomobject]@{ Id = $id; At = $Next[$id] } }
    }
    return $best
}

function Select-OrcaTerminalByPane {
    <# Orca のターミナルの一覧（ConvertFrom-OrcaTerminalList）から、区画（paneKey。<tabId>:<leafId>）のターミナルの handle を選ぶ。
       1 つだけならその handle。なければ、2 つ以上あれば、handle の形が違えば $null #>
    param([object[]]$Terminals, [string]$PaneKey)
    if (-not $PaneKey) { return $null }
    $hits = @()
    foreach ($t in $Terminals) {
        if ($null -eq $t) { continue }
        $tab = Get-JsonValue $t 'tabId'
        $leaf = Get-JsonValue $t 'leafId'
        if ($tab -isnot [string] -or $leaf -isnot [string] -or -not $tab -or -not $leaf) { continue }
        if (($tab + ':' + $leaf) -cne $PaneKey) { continue }
        $hits += [string](Get-JsonValue $t 'handle')
    }
    if ($hits.Count -eq 1 -and (Test-OrcaId $hits[0])) { return $hits[0] }
    return $null
}

function Get-EntryFolder {
    <# 一覧の「フォルダ」に出す文字。Orca のリモートのセッションは、ペアリング先の名前を前に付ける（D-145）。それ以外は作業フォルダ #>
    param($Entry)
    if ($Entry.Remote -and $Entry.Remote.EnvName) { return ('{0}: {1}' -f $Entry.Remote.EnvName, $Entry.Cwd) }
    return [string]$Entry.Cwd
}

function Get-DeviceStateModel {
    <# デバイス表示（USB で繋いだ小型画面など、andon の外の表示）に出す状態の写し。
       Update-ListView が画面用に作った表示対象の並び（Test-SessionVisible で絞り、Get-Rank と Since で
       並べたもの）をそのまま使うので、一覧やトレイのアイコンと食い違わない。
       行の色は style（Get-RowStyle と同じ決め方。並び順 0〜3 と、確認した shell）で渡し、色そのものは
       表示する側が持つ。経過は表示する側が数えるので、Since は Unix 秒で出す（書き出しを、状態が
       変わったときだけにするため）。書くのは状態・名前・フォルダ・時刻だけで、プロンプトや返事の
       文字は含まない #>
    param([object[]]$Entries, [datetime]$Now)
    $rows = @(foreach ($e in $Entries) {
        $style = Get-Rank $e
        $rank = $style
        if ($e.Status -eq 'shell' -and -not $e.Unread -and -not $e.ShellIdle) { $style = 'shell' }
        # 無視したセッションと、確認した待ち・エラーは、知らせていないので、rank は待機と同じ 3 にする（端末は rank で点滅と音を決める）。
        # 色は style で分ける（知らない style を、端末は待機の色で出す。devices/protocol.md）
        if (Test-EntryIgnored $e) { $style = 'ignored'; $rank = 3 }
        elseif (Test-EntrySeen $e) { $style = 'seen'; $rank = 3 }
        [ordered]@{
            key    = [string]$e.Key
            rank   = $rank
            style  = $style
            # label stays Japanese: device programs written before 0.7.0 decide by it. Newer ones use status and text (devices/protocol.md)
            label  = Get-StatusLabel $e 'ja'
            status = Get-StateCode $e
            agent  = Get-AgentLabel $e
            name   = Get-VerticalName -Name $e.Name -Cwd $e.Cwd
            folder = Get-EntryFolder $e
            since  = if ($e.Since) { [long]([DateTimeOffset]$e.Since).ToUnixTimeSeconds() } else { $null }
            unread = [bool]$e.Unread
        }
    })
    # The text in andon's language. Left out when it is the same as label, because the bridge sends only about 1 KB per second
    if ($script:AndonLanguage -cne 'ja') {
        for ($i = 0; $i -lt $rows.Count; $i++) { $rows[$i]['text'] = Get-StatusLabel @($Entries)[$i] }
    }
    return [ordered]@{
        v       = 1
        lang    = $script:AndonLanguage
        now     = [long]([DateTimeOffset]$Now).ToUnixTimeSeconds()
        alert   = Get-AlertLevel $Entries
        pending = @($Entries | Where-Object { Test-EntryPending $_ }).Count
        rows    = $rows
    }
}

function Limit-DeviceStateRows {
    <# 状態（Get-DeviceStateModel）の JSON が $MaxBytes を超えるなら、収まるまで後ろの行を除く。超えると、ブリッジは送らず、
       端末は古い表示のまま残るため。並びは待ち・完了が先なので、除くのは見てほしい順の低い行。全体の状態（alert）と件数（pending）は、
       除いた行も数えたまま #>
    param($Model, [int]$MaxBytes = $script:DeviceStateMaxBytes)
    $utf8 = [Text.Encoding]::UTF8
    $size = $utf8.GetByteCount(($Model | ConvertTo-Json -Depth 5 -Compress))
    if ($size -le $MaxBytes) { return }
    $rows = @($Model.rows)
    $count = $rows.Count
    while ($size -gt $MaxBytes -and $count -gt 0) {
        $count--
        $size -= $utf8.GetByteCount(($rows[$count] | ConvertTo-Json -Depth 5 -Compress)) + 1   # 1 は区切りのカンマ
    }
    $Model.rows = @($rows | Select-Object -First $count)
}

function Get-AndonDeviceStatePath {
    <# デバイス表示用の状態ファイル。Codex の記録（%LOCALAPPDATA%\andon\codex）と同じ置き場所の流儀 #>
    return Join-Path $env:LOCALAPPDATA 'andon\device\state.json'
}

function Export-AndonDeviceState {
    <# デバイス表示用の状態を、BOM なしの UTF-8 の JSON で書く。中身が前と同じなら書かない（now は毎回変わるので、比べるときは外す）。
       一時ファイルに書いてから置き換えるので、読む側が途中の内容を読むことはない。
       読む側がファイルを開いていて置き換えられなかったときは、書いたことにしない。次に呼ばれたときに、もう一度書く。
       失敗しても andon は動き続ける。$Path はテストで書く先を変えるため #>
    param([object[]]$Entries, [datetime]$Now, [string]$Path = (Get-AndonDeviceStatePath))
    try {
        $model = Get-DeviceStateModel -Entries $Entries -Now $Now
        Limit-DeviceStateRows -Model $model
        $json = $model | ConvertTo-Json -Depth 5 -Compress
        $model.Remove('now')
        $compare = $model | ConvertTo-Json -Depth 5 -Compress
        # 名前やフォルダの、大文字と小文字だけの違いも、変わったものとして書く
        if ($compare -ceq $script:DeviceStateLast) { return }
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
        $tmp = $Path + '.tmp'
        # [Text.Encoding]::UTF8 は BOM を付ける。BOM があると、JSON として読めない読み手がある
        [IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
        # andon は $ErrorActionPreference を変えていないので、-ErrorAction Stop で、置き換えられなかったときを catch に入れる
        Move-Item -LiteralPath $tmp -Destination $Path -Force -ErrorAction Stop
        $script:DeviceStateLast = $compare
    }
    catch { }
}

function Remove-AndonDeviceState {
    <# デバイス表示用の状態ファイルと、その一時ファイルを消す。起動したとき、書き出しをオフにしたとき、andon を終了するときに呼ぶ。
       読む側は、ファイルが無いあいだ表示を止める。
       読む側がファイルを開いていて消せなかったら、$script:DeviceStateLeft を真にする。真のあいだ、一覧を作るたびに呼び直す（Update-ListView）。
       終了するときに消せなかった分は、次に起動したときに消す。$Path はテストで書く先を変えるため #>
    param([string]$Path = (Get-AndonDeviceStatePath))
    $left = $false
    foreach ($file in $Path, ($Path + '.tmp')) {
        try {
            if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force -ErrorAction Stop }
        }
        catch { }
        # 消せたかは、例外があったかではなく、ファイルが残っているかで決める
        try { if (Test-Path -LiteralPath $file) { $left = $true } } catch { $left = $true }
    }
    $script:DeviceStateLeft = $left
    $script:DeviceStateLast = $null
}

# 外部デバイスへの表示のブリッジ（andon-device-bridge.ps1）。状態ファイルを読み、USB シリアルで端末へ送る別のプロセス。
# andon は、トレイのメニューの「外部デバイスに表示する」がオンのあいだ動かし、終わったら間を空けて起動し直す
$script:DeviceBridgeStopSec = 5   # 合図を送ってから、プロセスを止めるまで

function New-DeviceBridgeStartInfo {
    <# ブリッジを、ウィンドウを出さずに起動する情報。ブリッジは -ParentPid のプロセス（andon）が終わると自分で終わる。
       andon を PowerShell 7 で動かしていても Windows PowerShell 5.1 で動かす。7 のモジュールのパスを 5.1 に引き継がない
       （install.ps1 の Start-Andon と同じ理由）。作業フォルダは、消したり置き換えたりするインストール先にしない #>
    param([string]$ScriptPath, [int]$ParentPid)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File ' + (ConvertTo-ArgumentString $ScriptPath) + " -ParentPid $ParentPid"
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $env:USERPROFILE
    $psi.EnvironmentVariables.Remove('PSModulePath')
    return $psi
}

function New-DeviceBridgeState {
    <# ブリッジの様子。Process は動かしているプロセス、StopAt は止める合図を送った時刻（送っていなければ $null）、
       NextStart はそれより前には起動し直さない時刻、Failures は続けて落ちた回数 #>
    return @{ Process = $null; StartedAt = [datetime]::MinValue; StopAt = $null; NextStart = [datetime]::MinValue; Failures = 0 }
}

function Get-DeviceBridgeRetryDelay {
    <# ブリッジを起動し直すまでの秒数。続けて落ちるほど長くする（5、10、20 秒…、5 分まで）。
       終了コード 2 は、ほかのブリッジ（手で動かしたものなど）が動いているので、60 秒より短くしない #>
    param([int]$Failures, $ExitCode = $null)
    $delay = [Math]::Min(300, 5 * [Math]::Pow(2, [Math]::Min(10, [Math]::Max(0, $Failures - 1))))
    if ($ExitCode -eq 2) { $delay = [Math]::Max(60, $delay) }
    return [int]$delay
}

function Send-DeviceBridgeStop {
    <# ブリッジに、終わるよう合図する。合図を受けるブリッジがなければ（起動の途中など）$false #>
    param([string]$EventName = 'Local\andon-device-bridge-stop')
    $e = $null
    try {
        if (-not [System.Threading.EventWaitHandle]::TryOpenExisting($EventName, [ref]$e)) { return $false }
        return $e.Set()
    }
    catch { return $false }
    finally { if ($e) { $e.Dispose() } }
}

function Update-DeviceBridge {
    <# ブリッジを、$Wanted（外部デバイスに表示するか）に合わせる。timer から繰り返し呼ぶ。待たない。
       - 動かすとき: 動いていなければ起動する。落ちたら、間を空けて起動し直す
       - 止めるとき: 合図を送り、$script:DeviceBridgeStopSec たっても終わらなければ、プロセスを止める
       $Bridge は New-DeviceBridgeState の結果。$Start はプロセスを起動して返し、$Signal は合図を送る（テストで差し替える） #>
    param([hashtable]$Bridge, [bool]$Wanted, [datetime]$Now, [scriptblock]$Start, [scriptblock]$Signal = { [void](Send-DeviceBridgeStop) })
    if ($Bridge.Process -and $Bridge.Process.HasExited) {
        $exitCode = $null
        try { $exitCode = $Bridge.Process.ExitCode } catch { }
        try { $Bridge.Process.Dispose() } catch { }
        $Bridge.Process = $null
        if ($null -ne $Bridge.StopAt) {
            # andon が止めた
            $Bridge.StopAt = $null
            $Bridge.Failures = 0
            $Bridge.NextStart = [datetime]::MinValue
        }
        else {
            if (($Now - $Bridge.StartedAt).TotalSeconds -ge 60) { $Bridge.Failures = 0 }   # しばらく動いていた
            $Bridge.Failures++
            $Bridge.NextStart = $Now.AddSeconds((Get-DeviceBridgeRetryDelay -Failures $Bridge.Failures -ExitCode $exitCode))
        }
    }
    if ($Bridge.Process) {
        if (-not $Wanted -and $null -eq $Bridge.StopAt) {
            $Bridge.StopAt = $Now
            try { & $Signal } catch { }
        }
        # 止める途中でオンに戻したときも、いったん終わるのを待ってから起動し直す
        elseif ($null -ne $Bridge.StopAt -and ($Now - $Bridge.StopAt).TotalSeconds -ge $script:DeviceBridgeStopSec) {
            try { $Bridge.Process.Kill() } catch { }
        }
        return
    }
    if (-not $Wanted) {
        # オフにしてオンにし直したら、待たずに起動する
        $Bridge.Failures = 0
        $Bridge.NextStart = [datetime]::MinValue
        return
    }
    if ($Now -lt $Bridge.NextStart) { return }
    try {
        $Bridge.Process = & $Start
        $Bridge.StartedAt = $Now
    }
    catch {
        $Bridge.Process = $null
        $Bridge.Failures++
        $Bridge.NextStart = $Now.AddSeconds((Get-DeviceBridgeRetryDelay -Failures $Bridge.Failures))
    }
}

function Stop-DeviceBridge {
    <# andon を終了するときに、ブリッジを止めて待つ。$WaitMs で終わらなければ、プロセスを止める。
       andon のプロセスが終わればブリッジは自分で終わるが、対話で使っているシェルで動かした andon では、シェルが残るため #>
    param([hashtable]$Bridge, [int]$WaitMs = 2000, [scriptblock]$Signal = { [void](Send-DeviceBridgeStop) })
    if (-not $Bridge -or -not $Bridge.Process) { return }
    try {
        if (-not $Bridge.Process.HasExited) {
            try { & $Signal } catch { }
            if (-not $Bridge.Process.WaitForExit($WaitMs)) { $Bridge.Process.Kill() }
        }
    }
    catch { }
    try { $Bridge.Process.Dispose() } catch { }
    $Bridge.Process = $null
}

function ConvertFrom-OrcaRemoteSetting {
    <# 設定に覚えた、選んだペアリング先の ID の並び（; 区切り）を、ID の配列にする。形の違うものと重なりは除く。16 個まで #>
    param($Value)
    $ids = @()
    if ($Value -isnot [string]) { return , $ids }
    foreach ($part in $Value.Split(';')) {
        $id = $part.Trim()
        if ((Test-OrcaId $id) -and $ids -cnotcontains $id -and $ids.Count -lt 16) { $ids += $id }
    }
    return , $ids
}

# ---------------------------------------------------------------------------
# リミット（5 時間や週の、使える量の枠。トレイのメニューの「Claude と Codex のリミットを出す」。D-259、D-260）。
# 公式の claude と codex を 5 分ごとに短く起動し、標準入力から聞いて、使用率とリセットの時刻だけを受け取る。プロンプトは送らない。
# ログイン情報は、andon では読まない（claude と codex が自分のものを使う）。
# claude の get_usage は、公式の文書に見当たらない聞き方なので、取れなくなっても、セッションの一覧には影響させない（フェイルソフト）
# ---------------------------------------------------------------------------

$script:LimitIntervalSec = 300     # 取りに行く間隔
$script:LimitRetryMaxSec = 1800    # 続けて取れないときに、あける間隔の上限
$script:LimitTimeoutSec = 20       # 答えを待つ上限
$script:LimitCloseSec = 5          # 答えを受け取ってから、プロセスが自分で終わるのを待つ上限
$script:LimitKeyPrefix = '#limit:' # マウスを乗せた行のキー（Get-HoverKey）。セッションのキーと重ならない形
$script:LimitSessionIds = @()      # リミットを聞くために起動した claude のセッションの ID（新しいものから 4 つ）。一覧から除く

function New-LimitState {
    <# リミットを聞く相手（claude か codex）ごとの様子。Windows は最後に取れた枠、At は取れた時刻（いつの値か分からなければ $null）、
       Stale は claude が前に取った値で答えたか（Read-LimitAnswer）、Failures は続けて取れなかった回数、
       Next はそれより前には聞かない時刻、Poll は聞いている途中のプロセス #>
    param([string]$Agent, [string]$Label, [string]$Exe)
    return [pscustomobject]@{
        Agent = $Agent; Label = $Label; Exe = $Exe; Windows = @(); At = $null; Stale = $false; Failures = 0; Next = [datetime]::MinValue; Poll = $null
    }
}

function ConvertTo-LimitTime {
    <# リセットの時刻を、この PC の時刻にする。epoch の秒（Codex）、ISO 8601 の文字（Claude。Windows PowerShell 5.1）、
       PowerShell 7 の ConvertFrom-Json が日付にしたもの、のどれか。読めなければ $null #>
    param($Value)
    if ($null -eq $Value -or $Value -is [bool]) { return $null }
    try {
        if ($Value -is [datetime]) { return $Value.ToLocalTime() }
        if ($Value -is [string]) {
            $parsed = [DateTimeOffset]::MinValue
            if (-not [DateTimeOffset]::TryParse($Value, [Globalization.CultureInfo]::InvariantCulture,
                    [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$parsed)) { return $null }
            return $parsed.LocalDateTime
        }
        if ($Value -isnot [ValueType] -or [long]$Value -le 0) { return $null }
        return [DateTimeOffset]::FromUnixTimeSeconds([long]$Value).LocalDateTime
    }
    catch { return $null }
}

function New-LimitWindow {
    <# 枠 1 つ。Label は下端に出す短い名前、Title はマウスを乗せたときの名前、Used は使用率（0〜100）。使用率が数でなければ $null #>
    param([string]$Label, [string]$Title, $Used, $ResetsAt, [string]$TitleKey = '', $TitleValue = $null)
    if ($null -eq $Used -or $Used -isnot [ValueType] -or $Used -is [bool] -or $Used -is [datetime]) { return $null }
    # TitleKey and TitleValue are kept so that the title can follow a change of language (Update-LimitTitles)
    if ($TitleKey) { $Title = Get-AndonText $TitleKey $TitleValue }
    return [pscustomobject]@{
        Label = $Label; Title = $Title; TitleKey = $TitleKey; TitleValue = $TitleValue; Used = [Math]::Max(0.0, [Math]::Min(100.0, [double]$Used)); ResetsAt = (ConvertTo-LimitTime $ResetsAt)
    }
}

function Update-LimitTitles {
    <# Writes the titles of the limits again, in the current language #>
    param([object[]]$States)
    foreach ($s in $States) {
        foreach ($w in $s.Windows) { if ($w.TitleKey) { $w.Title = Get-AndonText $w.TitleKey $w.TitleValue } }
    }
}

function ConvertFrom-ClaudeLimits {
    <# claude の get_usage の答えの rate_limits を、枠の配列にする。limits（枠の並び）を使い、知らない種類の枠も、名前を付けて残す。
       claude が前に取った値で答えたときは、limits が入らない（Read-LimitAnswer）。そのときは、five_hour、seven_day、model_scoped から作る #>
    param($RateLimits)
    $windows = @()
    foreach ($l in @(Get-JsonValue $RateLimits 'limits')) {
        if ($null -eq $l) { continue }
        $kind = ConvertTo-OrcaText (Get-JsonValue $l 'kind') 20
        $model = ConvertTo-OrcaText (Get-JsonValue (Get-JsonValue (Get-JsonValue $l 'scope') 'model') 'display_name') 20
        $titleKey = ''
        switch -CaseSensitive ($kind) {
            'session' { $label = '5h'; $titleKey = 'limit.fiveHours' }
            'weekly_all' { $label = '7d'; $titleKey = 'limit.week' }
            default {
                $label = $model
                if (-not $label) { $label = $kind }
                if (-not $label) { $label = '?' }
                if ($kind -ceq 'weekly_scoped') { $titleKey = 'limit.weekOf' }
            }
        }
        $w = New-LimitWindow -Label $label -Title $label -TitleKey $titleKey -TitleValue $label -Used (Get-JsonValue $l 'percent') -ResetsAt (Get-JsonValue $l 'resets_at')
        if ($w) { $windows += $w }
    }
    if ($windows.Count -gt 0) { return , $windows }
    $rows = @(
        [pscustomobject]@{ Label = '5h'; TitleKey = 'limit.fiveHours'; Value = (Get-JsonValue $RateLimits 'five_hour') }
        [pscustomobject]@{ Label = '7d'; TitleKey = 'limit.week'; Value = (Get-JsonValue $RateLimits 'seven_day') }
        foreach ($m in @(Get-JsonValue $RateLimits 'model_scoped')) {
            $model = ConvertTo-OrcaText (Get-JsonValue $m 'display_name') 20
            if ($model) { [pscustomobject]@{ Label = $model; TitleKey = 'limit.weekOf'; Value = $m } }
        }
    )
    foreach ($row in $rows) {
        $w = New-LimitWindow -Label $row.Label -TitleKey $row.TitleKey -TitleValue $row.Label -Used (Get-JsonValue $row.Value 'utilization') -ResetsAt (Get-JsonValue $row.Value 'resets_at')
        if ($w) { $windows += $w }
    }
    return , $windows
}

function ConvertFrom-CodexLimits {
    <# codex の account/rateLimits/read の答えの rateLimits を、枠の配列にする。枠の名前は、枠の長さ（分）から決める #>
    param($RateLimits)
    $windows = @()
    foreach ($name in 'primary', 'secondary') {
        $l = Get-JsonValue $RateLimits $name
        if ($null -eq $l) { continue }
        $minutes = 0
        try { $minutes = [int](Get-JsonValue $l 'windowDurationMins') } catch { $minutes = 0 }
        $length = $null
        if ($minutes -eq 10080) { $label = '7d'; $titleKey = 'limit.week' }
        elseif ($minutes -le 0) { $label = '?'; $titleKey = 'limit.unknownLength' }
        elseif ($minutes % 1440 -eq 0) { $length = $minutes / 1440; $label = "${length}d"; $titleKey = 'limit.days' }
        elseif ($minutes % 60 -eq 0) { $length = $minutes / 60; $label = "${length}h"; $titleKey = 'limit.hours' }
        else { $length = $minutes; $label = "${minutes}m"; $titleKey = 'limit.minutes' }
        $w = New-LimitWindow -Label $label -TitleKey $titleKey -TitleValue $length -Used (Get-JsonValue $l 'usedPercent') -ResetsAt (Get-JsonValue $l 'resetsAt')
        if ($w) { $windows += $w }
    }
    return , $windows
}

function Read-LimitAnswer {
    <# 標準出力の 1 行を見る。聞いたことの答えでなければ $null。答えなら、取れたか（Ok）と枠（Windows）と、古い値か（Stale）。
       claude は、サーバーが「回数が多すぎる」（429）と断ると、そのことを知らせずに、前に取っておいた値で答える（何十分も前の値のことがある）。
       そのときの答えには limits がない（2.1.354 で見た動き）ので、limits がなければ古い値とみなす。
       ほかの値（契約の種類、アカウントの ID など）は使わない #>
    param([string]$Agent, [string]$Line)
    if ([string]::IsNullOrWhiteSpace($Line)) { return $null }
    try { $o = ConvertFrom-Json -InputObject $Line -ErrorAction Stop } catch { return $null }
    $failed = [pscustomobject]@{ Ok = $false; Windows = @(); Stale = $false }
    $stale = $false
    if ($Agent -eq 'claude') {
        if ((Get-JsonValue $o 'type') -cne 'control_response') { return $null }
        $response = Get-JsonValue $o 'response'
        if ((Get-JsonValue $response 'request_id') -cne 'andon-limits') { return $null }
        if ((Get-JsonValue $response 'subtype') -cne 'success') { return $failed }
        $body = Get-JsonValue $response 'response'
        # API キーで使っているときなど、枠がない
        if ((Get-JsonValue $body 'rate_limits_available') -eq $false) { return [pscustomobject]@{ Ok = $true; Windows = @(); Stale = $false } }
        $limits = Get-JsonValue $body 'rate_limits'
        $windows = ConvertFrom-ClaudeLimits $limits
        # 空の並び（[]）は、新しい答えとみなす。Get-JsonValue は空の配列を $null にするので、ここでは項目を直接見る
        if ($null -ne $limits) { $list = $limits.PSObject.Properties['limits']; $stale = -not $list -or $null -eq $list.Value }
    }
    else {
        if ([string](Get-JsonValue $o 'id') -cne '2') { return $null }
        $limits = Get-JsonValue (Get-JsonValue $o 'result') 'rateLimits'
        if ($null -eq $limits) { return $failed }
        $windows = ConvertFrom-CodexLimits $limits
    }
    # 枠はあるのに 1 つも読めないのは、形が変わったとき
    if ($windows.Count -eq 0) { return $failed }
    return [pscustomobject]@{ Ok = $true; Windows = $windows; Stale = $stale }
}

function Get-LimitRequest {
    <# 起動の引数（Arguments）と、標準入力に書く行（Text）。
       claude: 会話を保存せず、利用者の設定（hook、プラグインなど）と MCP サーバーを読み込ませない。セッションの ID を andon が決めるのは、
       動いているあいだ claude agents --json に出るので、一覧から除くため（Select-ForeignSession） #>
    param([string]$Agent, [string]$SessionId = '', [string]$Version = '')
    if ($Agent -eq 'claude') {
        return [pscustomobject]@{
            Arguments = '-p --input-format stream-json --output-format stream-json --verbose --strict-mcp-config --no-session-persistence ' +
            "--session-id $SessionId --setting-sources `"`""
            Text = '{"type":"control_request","request_id":"andon-limits","request":{"subtype":"get_usage","skip_behaviors":true}}' + "`n"
        }
    }
    $lines = @(
        (ConvertTo-Json -Compress -Depth 5 -InputObject ([ordered]@{ id = 1; method = 'initialize'; params = [ordered]@{ clientInfo = [ordered]@{ name = 'andon'; title = 'andon'; version = $Version } } }))
        '{"method":"initialized"}'
        '{"id":2,"method":"account/rateLimits/read","params":{"excludeResetCreditDetails":true}}'
    )
    return [pscustomobject]@{ Arguments = 'app-server'; Text = ($lines -join "`n") + "`n" }
}

function Start-LimitPoll {
    <# リミットを聞くプロセスを起動し、聞く行を書く。標準入力は、答えを受け取るまで閉じない（codex は、閉じると答える前に終わる）。
       起動できなければ例外 #>
    param([string]$Agent, [string]$Exe, [datetime]$Now, [string]$Version = '')
    $sessionId = ''
    if ($Agent -eq 'claude') {
        $sessionId = [guid]::NewGuid().ToString()
        # 起動する前に覚える（起動してすぐの一覧にも出るため）
        $script:LimitSessionIds = @(@($sessionId) + $script:LimitSessionIds | Select-Object -First 4)
    }
    $request = Get-LimitRequest -Agent $Agent -SessionId $sessionId -Version $Version
    $proc = Start-RedirectedProcess -Exe $Exe -Arguments $request.Arguments
    $startTime = $null
    try { $startTime = $proc.StartTime } catch { }
    $poll = [pscustomobject]@{
        Agent = $Agent; Process = $proc; StartTime = $startTime; StartedAt = $Now; ClosingAt = $null; ReadTask = $null
    }
    try {
        [void]$proc.StandardError.ReadToEndAsync()   # 読まずにおくと、相手の書き込みが詰まりうる
        $poll.ReadTask = $proc.StandardOutput.ReadLineAsync()
        $bytes = [Text.Encoding]::UTF8.GetBytes($request.Text)
        $proc.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $proc.StandardInput.BaseStream.Flush()
    }
    catch {
        Stop-LimitPoll -Poll $poll
        throw
    }
    return $poll
}

function Receive-LimitPoll {
    <# 届いた行を見る。待たない（timer から呼ぶ）。Phase は、running（まだ）、answered（取れた）、failed（答えが取れないと言ったか、
       答える前に終わった）、timeout（$TimeoutSec 秒たった）。Stale は、取れたが古い値か #>
    param($Poll, [datetime]$Now, [int]$TimeoutSec = $script:LimitTimeoutSec)
    $lines = 0
    while ($Poll.ReadTask.IsCompleted -and $lines -lt 50) {
        $lines++
        $line = $null
        try { $line = $Poll.ReadTask.Result } catch { $line = $null }
        if ($null -eq $line) { return [pscustomobject]@{ Phase = 'failed'; Windows = @(); Stale = $false } }
        $answer = Read-LimitAnswer -Agent $Poll.Agent -Line $line
        if ($answer) {
            $phase = 'failed'
            if ($answer.Ok) { $phase = 'answered' }
            return [pscustomobject]@{ Phase = $phase; Windows = $answer.Windows; Stale = $answer.Stale }
        }
        $Poll.ReadTask = $Poll.Process.StandardOutput.ReadLineAsync()
    }
    $phase = 'running'
    if (($Now - $Poll.StartedAt).TotalSeconds -gt $TimeoutSec) { $phase = 'timeout' }
    return [pscustomobject]@{ Phase = $phase; Windows = @(); Stale = $false }
}

function Close-LimitPoll {
    <# 標準入力を閉じて、プロセスが自分で終わるのを待ち始める（待つのは Update-LimitState） #>
    param($Poll, [datetime]$Now)
    $Poll.ClosingAt = $Now
    try { $Poll.Process.StandardInput.Close() } catch { }
    try { [void]$Poll.Process.StandardOutput.ReadToEndAsync() } catch { }   # 残りの出力で詰まらないようにする
}

function Stop-LimitPoll {
    <# プロセスを片付ける。まだ動いていれば、子孫ごと止める（codex.cmd から起動すると cmd、node、codex.exe と続くため） #>
    param($Poll)
    if (-not $Poll) { return }
    try { if (-not $Poll.Process.HasExited) { Stop-ProcessTree -Id $Poll.Process.Id -StartTime $Poll.StartTime } } catch { }
    try { $Poll.Process.Dispose() } catch { }
}

function Test-LimitWindowsKnown {
    <# $Windows の枠が、どれも $Known の中に、同じ使用率と同じリセットの時刻であるか #>
    param([object[]]$Windows, [object[]]$Known)
    foreach ($w in $Windows) {
        $same = @($Known | Where-Object {
                $_.Label -ceq $w.Label -and [Math]::Round($_.Used) -eq [Math]::Round($w.Used) -and
                ($null -eq $_.ResetsAt) -eq ($null -eq $w.ResetsAt) -and
                ($null -eq $w.ResetsAt -or [Math]::Abs(($_.ResetsAt - $w.ResetsAt).TotalSeconds) -lt 60)
            })
        if ($same.Count -eq 0) { return $false }
    }
    return $true
}

function Set-LimitResult {
    <# 聞いた結果を覚え、次に聞く時刻を決める。取れたら 5 分後（それより前に枠がリセットされるなら、その 10 秒後）。
       取れなければ、前の値を残し、続けて取れないほど間をあける（5、10、20、30 分）。
       古い値（-Stale）なら、いつ取れた値かを残す。claude は、andon が最後に取れた値か、それより新しい値（ほかの claude が取ったもの）を
       返すので、覚えている値と違えば入れ替え、いつの値かは分からないことにする。聞き直すのは 5 分後
       （claude は、断られてから 5 分は、聞いてもサーバーに問い合わせない） #>
    param($State, [object[]]$Windows = @(), [switch]$Failed, [switch]$Stale, [datetime]$Now)
    if ($Failed) {
        $State.Failures++
        $wait = [Math]::Min($script:LimitRetryMaxSec, $script:LimitIntervalSec * [Math]::Pow(2, [Math]::Min(10, $State.Failures - 1)))
        $State.Next = $Now.AddSeconds($wait)
        return
    }
    $State.Failures = 0
    $State.Stale = [bool]$Stale
    if (-not $Stale) {
        $State.Windows = @($Windows)
        $State.At = $Now
    }
    elseif (-not (Test-LimitWindowsKnown -Windows $Windows -Known $State.Windows)) {
        $State.Windows = @($Windows)
        $State.At = $null
    }
    $next = $Now.AddSeconds($script:LimitIntervalSec)
    foreach ($w in $State.Windows) {
        if ($null -eq $w.ResetsAt -or $w.ResetsAt -le $Now) { continue }
        $after = $w.ResetsAt.AddSeconds(10)
        if ($after -lt $next) { $next = $after }
    }
    $State.Next = $next
}

function Update-LimitState {
    <# リミットの問い合わせを 1 歩進める。待たない（timer から呼ぶ）。$Wanted が偽なら（andon を隠しているとき）、新しくは聞かない。
       $Start は、聞くプロセスを起動して返す（Start-LimitPoll）。下端の表示が変わるなら $true #>
    param($State, [datetime]$Now, [bool]$Wanted, [scriptblock]$Start)
    $poll = $State.Poll
    if ($poll -and $poll.ClosingAt) {
        $exited = $true
        try { $exited = $poll.Process.HasExited } catch { }
        if ($exited -or ($Now - $poll.ClosingAt).TotalSeconds -gt $script:LimitCloseSec) {
            $State.Poll = $null
            Stop-LimitPoll -Poll $poll
        }
        return $false
    }
    if ($poll) {
        $r = Receive-LimitPoll -Poll $poll -Now $Now
        if ($r.Phase -eq 'running') { return $false }
        if ($r.Phase -eq 'timeout') { $State.Poll = $null; Stop-LimitPoll -Poll $poll }
        else { Close-LimitPoll -Poll $poll -Now $Now }
        Set-LimitResult -State $State -Windows $r.Windows -Failed:($r.Phase -ne 'answered') -Stale:$r.Stale -Now $Now
        return $true
    }
    if (-not $Wanted -or $Now -lt $State.Next) { return $false }
    try { $State.Poll = & $Start $State }
    catch {
        Set-LimitResult -State $State -Failed -Now $Now
        return $true
    }
    return $false
}

function Select-ForeignSession {
    <# claude agents --json の一覧から、andon がリミットを聞くために起動した claude を除く。動いているあいだ、待機のセッションとして
       出るため（Claude Code 2.1.354 で見た動き）。PID ではなく、andon が決めたセッションの ID で見分ける（claude が .cmd のとき、
       起動したプロセスとセッションのプロセスが違うため） #>
    param([object[]]$Sessions, [string[]]$OwnIds)
    return , @($Sessions | Where-Object { -not $OwnIds -or $OwnIds -notcontains [string](Get-JsonValue $_ 'sessionId') })
}

function Get-LimitLevel {
    <# 枠の色の段階。残りが 10% を切ったら 2（赤）、30% を切ったら 1（黄）、ほかは 0 #>
    param([double]$Used)
    if ($Used -gt 90) { return 2 }
    if ($Used -gt 70) { return 1 }
    return 0
}

function Format-LimitTime {
    <# 時刻。今日なら 12:30、ほかの日なら 12/28 11:00 #>
    param([datetime]$At, [datetime]$Now)
    if ($At.Date -eq $Now.Date) { return $At.ToString('HH:mm') }
    return $At.ToString((Get-AndonText 'time.dateFormat'), [Globalization.CultureInfo]::InvariantCulture)
}

function Format-LimitRest {
    <# リセットまでの残り時間。5日22時間、4時間32分、27分。-Short なら、下端の行に出す短い形（5d 22h、4h 32m、27m）。1 分より短ければ 1 分とする #>
    param([TimeSpan]$Span, [switch]$Short)
    $days = [int][Math]::Floor($Span.TotalDays)
    if ($days -gt 0) { $values = $days, $Span.Hours; $key = 'time.daysHours'; $units = 'd', 'h' }
    elseif ($Span.Hours -gt 0) { $values = $Span.Hours, $Span.Minutes; $key = 'time.hoursMinutes'; $units = 'h', 'm' }
    else {
        $minutes = [Math]::Max(1, $Span.Minutes)
        if ($Short) { return "${minutes}m" }
        return Get-AndonText 'time.minutes' $minutes
    }
    if ($Short) { return "$($values[0])$($units[0]) $($values[1])$($units[1])" }
    return Get-AndonText $key $values
}

function Get-LimitSegments {
    <# 下端のリミットの行に、名前（Claude、Codex）の右へ並べる枠。枠の名前（Label）、使用率（Used）、色の段階（Level）、リセットまでの残り時間（Rest）。
       残り時間は、長さで決まる枠（5h、7d など。Timed）だけに出す。モデル別の枠は、週の枠と同じころにリセットされるので出さない。
       枠がないときの説明と、取れなくなったときや古い値のときの、いつの値かは、使用率のない文（Text。Used は $null）として最後に並べる #>
    param($State, [datetime]$Now)
    $segments = @(foreach ($w in $State.Windows) {
            $rest = ''
            $timed = $w.Label -cmatch '^\d+[mhd]\z'
            if ($timed -and $w.ResetsAt -and $w.ResetsAt -gt $Now) { $rest = (Format-LimitRest ($w.ResetsAt - $Now) -Short) -replace ' ', '' }
            [pscustomobject]@{ Label = $w.Label; Used = $w.Used; Level = (Get-LimitLevel $w.Used); Rest = $rest; Timed = $timed; Text = '' }
        })
    $text = ''
    if ($segments.Count -eq 0) {
        $text = Get-AndonText 'limit.loading'
        if ($State.Failures -gt 0) { $text = Get-AndonText 'limit.unavailable' }
        elseif ($State.At) { $text = Get-AndonText 'limit.none' }
    }
    elseif ($State.Failures -gt 0 -or $State.Stale) {
        $text = Get-AndonText 'limit.old'
        if ($State.At) { $text = Get-AndonText 'limit.asOf' (Format-LimitTime $State.At $Now) }
    }
    if ($text) { $segments += [pscustomobject]@{ Label = ''; Used = $null; Level = 0; Rest = ''; Timed = $false; Text = $text } }
    return , $segments
}

function Select-LimitLayout {
    <# 下端のリミットの並べ方を、幅で選ぶ（D-270）。Kind は次のどれか。
       - line: 1 行。Claude と Codex を横に並べる
       - rows: Claude と Codex で 1 行ずつ。枠の左端を揃える
       - stack: 枠ごとに 1 行。縦表示（$Vertical）は、いつもこれ
       line と rows は、どの枠のバーも $MinBar 以上で描ける幅のときに選び、バーは $MaxBar まで伸ばす。
       $Rows は、Claude と Codex ごとの、名前の幅（NameWidth）と枠（Items）。枠は、枠の名前の幅（Label）、残り時間のある枠か（Timed）、
       使用率のない文なら、その幅（Note）。$Percent と $Time は、使用率と残り時間の桁が一番多いときの幅。実際の幅で選ぶと、
       桁が変わるたびに行の数が変わり、一覧の高さが動く。
       返す Rows は、使う行（Line から Lines 行）、マウスの当たる横の範囲（X、Width）、名前の左端（NameX）、枠の場所（Cells）。
       Cells の TimeX は、残り時間を出さないなら -1 #>
    param([object[]]$Rows, [int]$Width, [int]$Gap, [int]$Percent, [int]$Time, [int]$StackLabel, [int]$MinBar, [int]$MaxBar, [switch]$Vertical)
    $names = ($Rows | Measure-Object NameWidth -Maximum).Maximum
    $space = 2 * $Gap
    foreach ($kind in 'line', 'rows') {
        if ($Vertical) { break }
        # 枠の名前の幅と、残り時間の場所。1 行ずつのときは、上下の同じ順番の枠で揃える
        $plan = @(foreach ($row in $Rows) {
                $columns = @(for ($i = 0; $i -lt $row.Items.Count; $i++) {
                        $same = @($row.Items[$i])
                        if ($kind -eq 'rows' -and -not $row.Items[$i].Note) { $same = @($Rows | Where-Object { $_.Items.Count -gt $i -and -not $_.Items[$i].Note } | ForEach-Object { $_.Items[$i] }) }
                        $timed = @($same | Where-Object { $_.Timed }).Count -gt 0
                        $label = ($same | Measure-Object Label -Maximum).Maximum
                        $fixed = $row.Items[$i].Note
                        if (-not $fixed) { $fixed = $label + $Percent; if ($timed) { $fixed += $Time } }
                        [pscustomobject]@{ Label = $label; Timed = $timed; Fixed = $fixed; Note = $row.Items[$i].Note }
                    })
                $name = $names
                if ($kind -eq 'line') { $name = $row.NameWidth }
                [pscustomobject]@{
                    Name = $name; Columns = $columns; Bars = @($columns | Where-Object { -not $_.Note }).Count
                    Fixed = $name + $Gap + ($columns | Measure-Object Fixed -Sum).Sum + $space * ($columns.Count - 1)
                }
            })
        # 行ごとの、バーのほかに要る幅と、バーの数。一番きつい行で、バーの長さを決める
        $needs = $plan
        if ($kind -eq 'line') {
            $needs = @([pscustomobject]@{ Fixed = ($plan | Measure-Object Fixed -Sum).Sum + 2 * $space * ($plan.Count - 1); Bars = ($plan | Measure-Object Bars -Sum).Sum })
        }
        $bar = $MaxBar
        foreach ($need in $needs) {
            $left = $Width - 2 * $Gap - $need.Fixed
            if ($need.Bars -gt 0) { $bar = [Math]::Min($bar, [int][Math]::Floor($left / $need.Bars)) }
            elseif ($left -lt 0) { $bar = -1 }
        }
        if ($bar -lt $MinBar) { continue }
        $x = $Gap
        $line = 0
        $result = @(foreach ($p in $plan) {
                $nameX = $x
                $x += $p.Name + $Gap
                $cells = @(foreach ($c in $p.Columns) {
                        if ($c.Note) { $cell = [pscustomobject]@{ Line = $line; X = $x; Label = 0; BarX = 0; Bar = 0; PercentX = 0; TimeX = -1; Note = $c.Note } }
                        else {
                            $barX = $x + $c.Label
                            $cell = [pscustomobject]@{ Line = $line; X = $x; Label = $c.Label; BarX = $barX; Bar = $bar; PercentX = $barX + $bar; TimeX = -1; Note = 0 }
                            if ($c.Timed) { $cell.TimeX = $barX + $bar + $Percent }
                            $x += $bar
                        }
                        $x += $c.Fixed + $space
                        $cell
                    })
                [pscustomobject]@{ Line = $line; Lines = 1; X = 0; Width = $Width; NameX = $nameX; NameWidth = $p.Name; Cells = $cells }
                if ($kind -eq 'line') { $x += $space } else { $x = $Gap; $line++ }
            })
        if ($kind -eq 'line') {
            $line = 1
            for ($i = 1; $i -lt $result.Count; $i++) {
                $result[$i].X = $result[$i].NameX - $space
                $result[$i - 1].Width = $result[$i].X - $result[$i - 1].X
                $result[$i].Width = $Width - $result[$i].X
            }
        }
        return [pscustomobject]@{ Kind = $kind; Lines = $line; Rows = $result }
    }
    # 枠ごとに 1 行。残り時間は、入る幅のときだけ出す
    $x = 2 * $Gap + $names
    $barX = $x + $StackLabel
    $end = $Width - $Gap - $Percent
    $withTime = $end - $barX -ge $Time
    if ($withTime) { $end -= $Time }
    $line = 0
    $result = @(foreach ($row in $Rows) {
            $first = $line
            $cells = @(foreach ($item in $row.Items) {
                    if ($item.Note) { $cell = [pscustomobject]@{ Line = $line; X = $x; Label = 0; BarX = 0; Bar = 0; PercentX = 0; TimeX = -1; Note = $Width - $Gap - $x } }
                    else {
                        $cell = [pscustomobject]@{ Line = $line; X = $x; Label = [Math]::Min($StackLabel, $end - $x); BarX = $barX; Bar = $end - $barX; PercentX = $end; TimeX = -1; Note = 0 }
                        if ($withTime) { $cell.TimeX = $end + $Percent }
                    }
                    $line++
                    $cell
                })
            [pscustomobject]@{ Line = $first; Lines = $line - $first; X = 0; Width = $Width; NameX = $Gap; NameWidth = $names; Cells = $cells }
        })
    return [pscustomobject]@{ Kind = 'stack'; Lines = $line; Rows = $result }
}

function Get-LimitTipText {
    <# 下端の行にマウスを乗せたときに出す文。枠ごとの使用率とリセットの時刻と、いつの値か #>
    param($State, [datetime]$Now, [switch]$Remaining)
    if ($null -eq $State) { return '' }
    $mode = if ($Remaining) { 'limit.remaining' } else { 'limit.used' }
    $lines = @(Get-AndonText 'limit.title' $State.Label, (Get-AndonText $mode))
    foreach ($w in $State.Windows) {
        $value = [Math]::Round($w.Used)
        if ($Remaining) { $value = 100 - $value }
        $line = "$($w.Title): $value%"
        if ($w.ResetsAt) {
            $at = Format-LimitTime $w.ResetsAt $Now
            if ($w.ResetsAt -gt $Now) { $line += Get-AndonText 'limit.resetIn' $at, (Format-LimitRest ($w.ResetsAt - $Now)) }
            else { $line += Get-AndonText 'limit.reset' $at }
        }
        $lines += $line
    }
    if ($State.At) {
        if (@($State.Windows).Count -eq 0) { $lines += Get-AndonText 'limit.noWindows' }
        $lines += Get-AndonText 'limit.fetched' (Format-LimitTime $State.At $Now)
    }
    if ($State.Failures -gt 0) { $lines += Get-AndonText 'limit.failed' (Format-LimitTime $State.Next $Now) }
    elseif ($State.Stale) { $lines += Get-AndonText 'limit.stale' (Format-LimitTime $State.Next $Now) }
    elseif (-not $State.At) { $lines += Get-AndonText 'limit.fetching' }
    return ($lines -join "`n")
}

# ドットソースされたときは関数の定義だけで止める
if ($MyInvocation.InvocationName -eq '.') { return }

# ---------------------------------------------------------------------------
# 起動
# ---------------------------------------------------------------------------

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

$createdNew = $false
$script:Mutex = New-Object System.Threading.Mutex($true, 'Local\andon', [ref]$createdNew)
if (-not $createdNew) { return }   # 二重起動しない

# install.ps1 が、ファイルを置き換える前や消す前に andon を終わらせるための合図。timer で見る。
# 作れなくても、install.ps1 がプロセスを止めるだけなので続ける
$script:ExitEvent = $null
try { $script:ExitEvent = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::AutoReset, 'Local\andon-exit') }
catch { }

$script:ClaudeExe = (Get-Command claude -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
$script:CodeCmd = Find-CodeCmd
# VS Code（code.cmd）は、なくても起動する。クリックで VS Code を開けないだけ（ターミナルのウィンドウは前面に出せる）
$script:CodeExe = Find-CodeExe -CodeCmd $script:CodeCmd
$script:SessionsDir = Join-Path (Get-ClaudeConfigDir) 'sessions'
# Codex の hook が書く記録のフォルダ。hook のスクリプトがなければ、Codex のセッションを出さない
$script:CodexStateDir = $null
if ($script:CodexHookLoaded) { $script:CodexStateDir = Get-AndonCodexStateDir }

# 会話の圧縮の記録（D-258）。Claude Code の settings.json を扱う関数と、記録の場所は、hook のスクリプトにある。
# 読めなければ、トレイのメニューの項目を出さず、記録も読まない（圧縮は、これまでどおり完了として知らせる）
$script:ClaudeHookScript = Join-Path $PSScriptRoot 'andon-claude-hook.ps1'
$script:ClaudeHookLoaded = $false
$script:ClaudeStateDir = $null
if (Test-Path -LiteralPath $script:ClaudeHookScript -PathType Leaf) {
    try {
        . $script:ClaudeHookScript
        $script:ClaudeStateDir = Get-AndonClaudeStateDir
        $script:ClaudeHookLoaded = $true
    }
    catch { $script:ClaudeHookLoaded = $false; $script:ClaudeStateDir = $null }
}

# 通知の送り元を、PowerShell ではなく andon と表示させる。Windows はトレイの通知の送り元を、プロセスのアプリ ID
# （AppUserModelID）から決める。ID は、andon のウィンドウを作る前に付けなければならない。
# 上のメッセージボックスを出したときは、そのまま終わるので ID は要らない。
# 付けられなくても、送り元が PowerShell のままになるだけなので続ける。
# ID はプロセス全体に付き、外せない。対話で使っているシェルで直接動かしたときは、andon を終えたあともシェルに残るので付けない。
# ID は、ほかのアプリと通知の設定が混ざらないよう tbshiki.andon にし、送り元に andon と出るよう表示名とアイコンを登録する。
# 登録できなければ、ID の文字列がそのまま送り元に出るので、ID を andon にする。
# AndonNative とは別の型にする。同じセッションで前の版の andon を動かしていると、前の版の AndonNative が残っていて、
# 定義し直せないため
if (Test-DedicatedProcess -Arguments ([Environment]::GetCommandLineArgs()) -ScriptName ([IO.Path]::GetFileName($PSCommandPath))) {
    $appId = 'andon'
    if (Register-AppUserModelId -Id 'tbshiki.andon' -DisplayName 'andon' -IconPath (Join-Path $PSScriptRoot 'andon.png')) { $appId = 'tbshiki.andon' }
    try {
        if (-not ('AndonAppId' -as [type])) {
            Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
public static class AndonAppId {
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);
}
'@
        }
        [void][AndonAppId]::SetCurrentProcessExplicitAppUserModelID($appId)
    }
    catch { }
}

if (-not ('AndonNative' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AndonNative {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [StructLayout(LayoutKind.Sequential)]
    public struct FLASHWINFO { public uint cbSize; public IntPtr hwnd; public uint dwFlags; public uint uCount; public uint dwTimeout; }
    [DllImport("user32.dll")] static extern bool FlashWindowEx(ref FLASHWINFO pwfi);
    // FLASHW_ALL | FLASHW_TIMERNOFG: ウィンドウが前面に来るまで点滅させる（タスクバーには出していないので、タイトルバーだけ）
    public static void Flash(IntPtr hwnd) {
        FLASHWINFO f = new FLASHWINFO();
        f.cbSize = (uint)Marshal.SizeOf(typeof(FLASHWINFO));
        f.hwnd = hwnd; f.dwFlags = 3 | 12; f.uCount = 0; f.dwTimeout = 0;
        FlashWindowEx(ref f);
    }
}
'@
}

# 点滅を止めるときに、前面のウィンドウを調べる。AndonNative と別の型にするのは、AndonAppId と同じ理由
if (-not ('AndonWindow' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class AndonWindow {
    [StructLayout(LayoutKind.Sequential)]
    struct FLASHWINFO { public uint cbSize; public IntPtr hwnd; public uint dwFlags; public uint uCount; public uint dwTimeout; }
    [DllImport("user32.dll")] static extern bool FlashWindowEx(ref FLASHWINFO pwfi);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int max);
    // FLASHW_STOP: 点滅を止めて、元の表示に戻す
    public static void StopFlash(IntPtr hwnd) {
        FLASHWINFO f = new FLASHWINFO();
        f.cbSize = (uint)Marshal.SizeOf(typeof(FLASHWINFO));
        f.hwnd = hwnd; f.dwFlags = 0; f.uCount = 0; f.dwTimeout = 0;
        FlashWindowEx(ref f);
    }
    [StructLayout(LayoutKind.Sequential)]
    struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
    [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO info);
    // 最後にキーかマウスを操作してからのミリ秒。分からなければ -1。分かるのは時刻だけで、何を操作したかは分からない
    public static long GetIdleMilliseconds() {
        LASTINPUTINFO i = new LASTINPUTINFO();
        i.cbSize = (uint)Marshal.SizeOf(typeof(LASTINPUTINFO));
        if (!GetLastInputInfo(ref i)) return -1;
        return (long)unchecked((uint)Environment.TickCount - i.dwTime);
    }
    public static uint GetProcessId(IntPtr hWnd) { uint pid; GetWindowThreadProcessId(hWnd, out pid); return pid; }
    public static string GetTitle(IntPtr hWnd) {
        StringBuilder sb = new StringBuilder(1024);
        GetWindowText(hWnd, sb, sb.Capacity);
        return sb.ToString();
    }
}
'@
}

# セッションを映しているターミナルのウィンドウを探し、前面に出す型。起動したときに定義しておく（初めてクリックしたときに待たせない）。
# 定義できなければ、ウィンドウが分からないセッションとして扱う（VS Code で開く）
try { Initialize-SessionWindowType } catch { }

# ダークのとき、タイトルバーと、一覧のスクロールバー・見出しを暗くする。AndonNative と別の型にするのは、AndonAppId と同じ理由
if (-not ('AndonThemeNative' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AndonThemeNative {
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);
    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] static extern int SetWindowTheme(IntPtr hwnd, string appName, string idList);
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
    // DWMWA_USE_IMMERSIVE_DARK_MODE は、Windows 10 20H1 から 20、それより前は 19
    public static void SetDarkTitleBar(IntPtr hwnd, bool dark) {
        int value = dark ? 1 : 0;
        if (DwmSetWindowAttribute(hwnd, 20, ref value, 4) != 0) DwmSetWindowAttribute(hwnd, 19, ref value, 4);
        // 枠を描き直させる（SWP_NOSIZE | SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED）
        SetWindowPos(hwnd, IntPtr.Zero, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0004 | 0x0010 | 0x0020);
    }
    // theme が null なら、既定の見た目に戻す
    public static void SetTheme(IntPtr hwnd, string theme) { SetWindowTheme(hwnd, theme, null); }
    // 一覧（ListView）の見出しのウィンドウ（LVM_GETHEADER）
    public static IntPtr GetListViewHeader(IntPtr listView) { return SendMessage(listView, 0x101F, IntPtr.Zero, IntPtr.Zero); }
}
'@
}

function Sync-DeviceBridge {
    <# ブリッジを、「外部デバイスに表示する」に合わせる #>
    Update-DeviceBridge -Bridge $script:DeviceBridge -Wanted $script:DeviceExport -Now (Get-Date) -Start {
        $path = Join-Path $script:ScriptDir 'andon-device-bridge.ps1'
        [Diagnostics.Process]::Start((New-DeviceBridgeStartInfo -ScriptPath $path -ParentPid $PID))
    }
}

function Start-Poll {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:ClaudeExe
    $psi.Arguments = 'agents --json'
    $psi.WorkingDirectory = $env:USERPROFILE
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $script:PollProc = [Diagnostics.Process]::Start($psi)
    # 止めるときに、子孫を起動時刻で見分ける（Stop-ProcessTree）。取れなければ、止めるときに調べる
    $script:PollStartTime = $null
    try { $script:PollStartTime = $script:PollProc.StartTime } catch { }
    $script:PollTask = $script:PollProc.StandardOutput.ReadToEndAsync()
    [void]$script:PollProc.StandardError.ReadToEndAsync()
    $script:PollStarted = Get-Date
}

function Open-OrcaRemoteSession {
    <# Orca のリモートのセッションを開く。この PC の Orca のウィンドウを前面に出し、Orca の CLI でそのタブに切り替える（D-145）。
       Orca が動いていなければ、既読にするだけ（この PC にフォルダがないので、VS Code では開かない） #>
    param($Entry)
    $app = $null
    try { $app = @(Get-OrcaWindowList) | Select-Object -First 1 } catch { $app = $null }
    if ($app) {
        try { [void][AndonSessionWindow]::Show([long]$app.Handle) } catch { }
        if ($Entry.Remote) {
            try { Start-OrcaTabSwitch -OrcaPath $app.Path -Agent (Get-SessionAgent $Entry) -Environment $Entry.Remote.EnvId -PaneKey $Entry.Remote.PaneKey }
            catch { Stop-OrcaTabSwitch }
        }
    }
    Set-EntrySeen -Entry $Entry
}

function Open-Session {
    <# セッションを開く。VS Code の外のターミナルで動いていれば、そのウィンドウを前面に出す。Orca の区画で動いていれば、Orca の
       ウィンドウを前面に出し、Orca の CLI でそのタブに切り替える（D-124。Start-OrcaTabSwitch）。VS Code の中のセッションと、
       ウィンドウが分からないセッションは、作業フォルダを VS Code で開く。VS Code が見つからなければ、VS Code のウィンドウも
       そのまま前面に出し、ウィンドウが分からなければ既読にするだけ #>
    param($Entry)
    if (Test-OrcaKey ([string]$Entry.Key)) { Open-OrcaRemoteSession -Entry $Entry; return }
    $window = $null
    try { $window = Find-SessionWindow -Entry $Entry -CodeProcessName $script:CodeProcessName } catch { }
    if ($window -and (-not $window.IsCode -or -not $script:CodeCmd)) {
        try { [void][AndonSessionWindow]::Show([long]$window.Handle) } catch { }
        if ($window.OrcaPath) {
            try { Start-OrcaTabSwitch -OrcaPath $window.OrcaPath -Cwd $Entry.Cwd -Agent (Get-SessionAgent $Entry) } catch { Stop-OrcaTabSwitch }
        }
        Set-EntrySeen -Entry $Entry
        return
    }
    if (-not $script:CodeCmd) {
        Set-EntrySeen -Entry $Entry
        return
    }
    $target = Find-VSCodeTarget -Cwd $Entry.Cwd
    if (-not $target) { return }
    Start-VSCode -Target $target -CodeExe $script:CodeExe -CodeCmd $script:CodeCmd
    Set-EntrySeen -Entry $Entry
}

function Invoke-OpenSession {
    <# 行か通知のクリックで、セッションを開く。開けなければ（VS Code を起動できないときなど）、通知で知らせる。
       イベントの中の例外をそのまま出すと、Windows Forms がエラーの画面を出してしまう #>
    param($Entry)
    try { Open-Session -Entry $Entry }
    catch {
        $script:NoticeKey = $null   # この通知のクリックでは、何も開かない
        $script:NoticeUpdate = $false
        $tray.ShowBalloonTip(10000, (Get-AndonText 'notice.openFailed'), $_.Exception.GetBaseException().Message, [System.Windows.Forms.ToolTipIcon]::Warning)
    }
}

# Orca のタブの切り替え（D-124、D-131）。andon の画面を止めないよう、Orca の CLI は裏で動かし、$script:OrcaTimer で受け取る
$script:OrcaSwitch = $null       # 動かしている CLI（Proc、Task、Started、Cwd、Agent、Cli、Phase）
$script:OrcaTimeoutSec = 5       # CLI がこれより長くかかったら、止めてやめる

function Stop-OrcaTabSwitch {
    <# 動かしている Orca の CLI を止める（時間切れのときと、前のクリックの分が残っているうちに次をクリックしたとき）。
       CLI（起動用の orca.exe）が起動した子のプロセスも止める #>
    $s = $script:OrcaSwitch
    $script:OrcaSwitch = $null
    if (-not $s) { return }
    try { if (-not $s.Proc.HasExited) { Stop-ProcessTree -Id $s.Proc.Id -StartTime $s.StartTime } } catch { }
    try { $s.Proc.Dispose() } catch { }
}

function New-OrcaSwitchState {
    <# 動かし始めた Orca の CLI（$script:OrcaSwitch に置くもの） #>
    param($Proc, $Task, [datetime]$Started, [string]$Cwd, [string]$Agent, [string]$Cli, [string]$Phase, [string]$Environment = '', [string]$PaneKey = '')
    $startTime = $null
    try { $startTime = $Proc.StartTime } catch { }
    return [pscustomobject]@{
        Proc = $Proc; StartTime = $startTime; Task = $Task; Started = $Started
        Cwd = $Cwd; Agent = $Agent; Cli = $Cli; Phase = $Phase; Environment = $Environment; PaneKey = $PaneKey
    }
}

function Start-OrcaTabSwitch {
    <# Orca の CLI で、ターミナルの一覧（orca terminal list --json）を裏で取り始める。受け取ったら（Update-OrcaTabSwitch）、
       セッションのタブが 1 つに決まれば、orca terminal switch で切り替える。CLI が見つからなければ何もしない（ウィンドウを
       前面に出すだけ）。
       リモートのセッションは、ペアリング先の ID（$Environment）と区画（$PaneKey）を渡す。一覧も切り替えも、そのペアリング先に
       向けて行い（--environment）、タブは区画で選ぶ（Select-OrcaTerminalByPane） #>
    param([string]$OrcaPath, [string]$Cwd, [string]$Agent, [string]$Environment = '', [string]$PaneKey = '')
    Stop-OrcaTabSwitch
    $cli = Get-OrcaCliPath -OrcaPath $OrcaPath
    if (-not $cli) { return }
    $arguments = @('terminal', 'list', '--json')
    if ($Environment) {
        if (-not (Test-OrcaId $Environment) -or -not (Test-OrcaId $PaneKey)) { return }
        $arguments = @('terminal', 'list', '--environment', $Environment, '--json')
    }
    elseif (-not $Cwd) { return }
    $p = [Diagnostics.Process]::Start((New-OrcaCliStartInfo -Cli $cli -Arguments $arguments -Capture))
    if (-not $p) { return }
    $script:OrcaSwitch = New-OrcaSwitchState -Proc $p -Task $p.StandardOutput.ReadToEndAsync() -Started (Get-Date) `
        -Cwd $Cwd -Agent $Agent -Cli $cli -Phase 'list' -Environment $Environment -PaneKey $PaneKey
    $script:OrcaTimer.Start()
}

function Update-OrcaTabSwitch {
    <# $script:OrcaTimer から呼ぶ。一覧を受け取ったらタブを選んで切り替え、切り替えの CLI が終わるのを待つ。
       $script:OrcaTimeoutSec を過ぎたら止める。失敗したら、何もしない（ウィンドウはもう前面に出してある） #>
    param([datetime]$Now)
    $s = $script:OrcaSwitch
    if (-not $s) { $script:OrcaTimer.Stop(); return }
    if ($s.Phase -eq 'list') {
        if (-not $s.Task.IsCompleted) {
            if (($Now - $s.Started).TotalSeconds -gt $script:OrcaTimeoutSec) { Stop-OrcaTabSwitch }
            return
        }
        $handle = $null
        try {
            $terminals = ConvertFrom-OrcaTerminalList $s.Task.Result
            if ($s.Environment) { $handle = Select-OrcaTerminalByPane -Terminals $terminals -PaneKey $s.PaneKey }
            else { $handle = Select-OrcaTerminal -Terminals $terminals -Cwd $s.Cwd -Agent $s.Agent }
        }
        catch { $handle = $null }
        # 出力を読み終えたので、CLI はもう終わるところ。少し待ってから片付ける（終わっていなければ、子のプロセスごと止める）
        try { [void]$s.Proc.WaitForExit(1000) } catch { }
        Stop-OrcaTabSwitch
        if (-not $handle) { $script:OrcaTimer.Stop(); return }
        $arguments = @('terminal', 'switch', '--terminal', $handle, '--json')
        if ($s.Environment) { $arguments = @('terminal', 'switch', '--terminal', $handle, '--environment', $s.Environment, '--json') }
        $p = [Diagnostics.Process]::Start((New-OrcaCliStartInfo -Cli $s.Cli -Arguments $arguments))
        if (-not $p) { $script:OrcaTimer.Stop(); return }
        $script:OrcaSwitch = New-OrcaSwitchState -Proc $p -Task $null -Started $Now -Cwd $s.Cwd -Agent $s.Agent -Cli $s.Cli -Phase 'switch' `
            -Environment $s.Environment -PaneKey $s.PaneKey
        return
    }
    if ($s.Proc.HasExited -or ($Now - $s.Started).TotalSeconds -gt $script:OrcaTimeoutSec) {
        Stop-OrcaTabSwitch
        $script:OrcaTimer.Stop()
    }
}

# Orca のリモート（ペアリング先）のセッション（D-141、D-145、D-147、D-149）。Orca の CLI は裏で動かし、状態を見る timer で受け取る
$script:OrcaRemoteIds = @()        # 選んだペアリング先の ID（設定の OrcaRemote）。下で設定から入れる
$script:OrcaRemoteNames = @{}      # ペアリング先の ID -> 名前（orca environment list --json）。「フォルダ」の前に付ける
$script:OrcaRemoteNamesAt = $null  # ペアリング先の名前を、最後に取りに行った時刻
$script:OrcaRemotePoll = $null     # 動かしている CLI（Proc、StartTime、Task、Started、Phase（envs か ps）、EnvId）
$script:OrcaRemoteNext = @{}       # ペアリング先の ID -> 次に読む時刻
$script:OrcaRemoteFails = @{}      # ペアリング先の ID -> 続けて読めなかった回数
$script:OrcaRemoteApps = @()       # 見えるウィンドウを持つ Orca（Get-OrcaWindowList）。10 秒ごとと、読む前に調べ直す
$script:OrcaRemoteAppsAt = $null
$script:OrcaRemoteFailLimit = 3    # 続けてこの回数読めなければ、そのペアリング先のセッションを消す
$script:OrcaRemoteLimit = 500      # 1 回に読む workspace の数（--limit）。これより多くて一覧が切れたら、読めなかったものとして扱う

function Stop-OrcaRemotePoll {
    <# ペアリング先を読んでいる CLI を片付ける。まだ動いていれば、少し待ってから、子のプロセスごと止める #>
    $poll = $script:OrcaRemotePoll
    $script:OrcaRemotePoll = $null
    if (-not $poll) { return }
    try {
        if (-not $poll.Proc.HasExited -and -not $poll.Proc.WaitForExit(200)) { Stop-ProcessTree -Id $poll.Proc.Id -StartTime $poll.StartTime }
    }
    catch { }
    try { $poll.Proc.Dispose() } catch { }
}

function Start-OrcaRemotePoll {
    <# Orca の CLI を裏で起動する。$Phase が envs ならペアリング先の一覧（この PC の中だけで済む）、ps ならペアリング先 $EnvId の
       セッションの一覧（ペアリング先へ通信する）。起動できなければ $false #>
    param([string]$Phase, [string]$EnvId = '')
    $app = @($script:OrcaRemoteApps) | Select-Object -First 1
    if (-not $app) { return $false }
    $cli = Get-OrcaCliPath -OrcaPath $app.Path
    if (-not $cli) { return $false }
    $arguments = @('environment', 'list', '--json')
    if ($Phase -eq 'ps') {
        if (-not (Test-OrcaId $EnvId)) { return $false }
        $arguments = @('worktree', 'ps', '--environment', $EnvId, '--limit', [string]$script:OrcaRemoteLimit, '--json')
    }
    $p = [Diagnostics.Process]::Start((New-OrcaCliStartInfo -Cli $cli -Arguments $arguments -Capture))
    if (-not $p) { return $false }
    $startTime = $null
    try { $startTime = $p.StartTime } catch { }
    $script:OrcaRemotePoll = [pscustomobject]@{
        Proc = $p; StartTime = $startTime; Task = $p.StandardOutput.ReadToEndAsync(); Started = (Get-Date); Phase = $Phase; EnvId = $EnvId
    }
    return $true
}

function Set-OrcaRemoteFailed {
    <# ペアリング先 $EnvId を読めなかった。60 秒あけ、続けて $script:OrcaRemoteFailLimit 回読めなければ、そのセッションを消す。
       消したものがあれば $true #>
    param([string]$EnvId, [datetime]$Now)
    $script:OrcaRemoteFails[$EnvId] = [int]$script:OrcaRemoteFails[$EnvId] + 1
    $script:OrcaRemoteNext[$EnvId] = $Now.AddSeconds((Get-OrcaRemoteInterval -Failed))
    if ($script:OrcaRemoteFails[$EnvId] -ge $script:OrcaRemoteFailLimit) { return (Clear-OrcaRemoteState -EnvId $EnvId) }
    return $false
}

function Update-OrcaRemote {
    <# 選んだペアリング先のセッションを、間隔をあけて読む（Get-OrcaRemoteStep）。timer から呼ぶ。
       戻り値は、一覧が変わったか（Changed）と、新しく待ち・完了になったセッションがあるか（Alert） #>
    param([datetime]$Now)
    $r = [pscustomobject]@{ Changed = $false; Alert = $false }
    $ids = @($script:OrcaRemoteIds)
    # Orca のセッションを「表示しない」にしたら、リモートも読まない（選んだペアリング先は覚えたまま。D-157、D-161 の 6）
    if ($script:OrcaMode -eq $script:ModeHide) { $ids = @() }
    if ($ids.Count -eq 0 -and -not $script:OrcaRemotePoll) {
        if (Clear-OrcaRemoteState) { $r.Changed = $true }
        return $r
    }
    $due = Get-OrcaRemoteDue -Ids $ids -Next $script:OrcaRemoteNext
    $dueNow = $due -and ($due.At -isnot [datetime] -or $Now -ge $due.At)
    # Orca が動いているかは、10 秒ごとと、読む前に調べる（動いていないと分かっているあいだは、10 秒ごとだけ）
    if ($script:OrcaRemoteAppsAt -isnot [datetime] -or ($Now - $script:OrcaRemoteAppsAt).TotalSeconds -ge 10 -or
        ($dueNow -and -not $script:OrcaRemotePoll -and @($script:OrcaRemoteApps).Count -gt 0)) {
        try { $script:OrcaRemoteApps = @(Get-OrcaWindowList) } catch { $script:OrcaRemoteApps = @() }
        $script:OrcaRemoteAppsAt = $Now
    }
    $poll = $script:OrcaRemotePoll
    $next = $null
    if ($due) { $next = $due.At }
    $started = $null
    $completed = $false
    if ($poll) { $started = $poll.Started; $completed = [bool]$poll.Task.IsCompleted }
    $step = Get-OrcaRemoteStep -Now $Now -Selected $ids.Count -OrcaRunning (@($script:OrcaRemoteApps).Count -gt 0) -Running ([bool]$poll) `
        -Completed $completed -Started $started -Next $next
    switch ($step) {
        'clear' {
            Stop-OrcaRemotePoll
            if (Clear-OrcaRemoteState) { $r.Changed = $true }
            # Orca が動き出したら、すぐ読む
            $script:OrcaRemoteNext = @{}
            $script:OrcaRemoteFails = @{}
        }
        'timeout' {
            $envId = $poll.EnvId
            $phase = $poll.Phase
            Stop-OrcaRemotePoll
            if ($phase -eq 'ps' -and $envId) { if (Set-OrcaRemoteFailed -EnvId $envId -Now $Now) { $r.Changed = $true } }
        }
        'collect' {
            $envId = $poll.EnvId
            $phase = $poll.Phase
            $json = $null
            try { $json = $poll.Task.Result } catch { $json = $null }
            Stop-OrcaRemotePoll
            if ($phase -eq 'envs') {
                # 読めなければ、名前は ID のままにして、60 秒後に取り直す
                try {
                    $names = @{}
                    $list = ConvertFrom-OrcaEnvironmentList $json
                    foreach ($e in $list) { $names[$e.Id] = $e.Name }
                    $script:OrcaRemoteNames = $names
                }
                catch { }
            }
            elseif ($ids -cnotcontains $envId) {
                # 読んでいるあいだに、選択を外した
                if (Clear-OrcaRemoteState -EnvId $envId) { $r.Changed = $true }
            }
            else {
                $sessions = $null
                try { $sessions = ConvertTo-OrcaRemoteSessions -Json $json -EnvId $envId } catch { $sessions = $null }
                if ($null -eq $sessions) {
                    if (Set-OrcaRemoteFailed -EnvId $envId -Now $Now) { $r.Changed = $true }
                }
                else {
                    $name = [string]$script:OrcaRemoteNames[$envId]
                    if (-not $name) { $name = $envId }
                    $script:OrcaRemoteFails[$envId] = 0
                    $script:OrcaRemoteNext[$envId] = $Now.AddSeconds((Get-OrcaRemoteInterval -Sessions $sessions))
                    if (Update-OrcaRemoteState -Sessions $sessions -EnvId $envId -EnvName $name -Now $Now) { $r.Alert = $true }
                    $r.Changed = $true
                }
            }
        }
        'start' {
            # 名前を知らないペアリング先があれば、先に一覧を取る（60 秒に 1 回まで）
            $unnamed = @($ids | Where-Object { -not $script:OrcaRemoteNames.ContainsKey($_) }).Count -gt 0
            if ($unnamed -and ($script:OrcaRemoteNamesAt -isnot [datetime] -or ($Now - $script:OrcaRemoteNamesAt).TotalSeconds -ge 60)) {
                $script:OrcaRemoteNamesAt = $Now
                if (Start-OrcaRemotePoll -Phase 'envs') { return $r }
            }
            if (-not (Start-OrcaRemotePoll -Phase 'ps' -EnvId $due.Id)) {
                if (Set-OrcaRemoteFailed -EnvId $due.Id -Now $Now) { $r.Changed = $true }
            }
        }
    }
    return $r
}

function Get-OrcaEnvironments {
    <# ペアリング先の一覧（Id、Name）を、Orca の CLI（orca environment list --json）で取る。メニューを開いたときに呼ぶ。
       この PC の中だけで済む（ペアリング先へは通信しない）。$TimeoutMs で返らなければ止める。Orca が動いていない、
       読めないときは $null #>
    param([int]$TimeoutMs = 3000)
    $app = $null
    try { $app = @(Get-OrcaWindowList) | Select-Object -First 1 } catch { $app = $null }
    if (-not $app) { return $null }
    $cli = Get-OrcaCliPath -OrcaPath $app.Path
    if (-not $cli) { return $null }
    $p = $null
    try {
        $p = [Diagnostics.Process]::Start((New-OrcaCliStartInfo -Cli $cli -Arguments @('environment', 'list', '--json') -Capture))
        if (-not $p) { return $null }
        $startTime = $null
        try { $startTime = $p.StartTime } catch { }
        $task = $p.StandardOutput.ReadToEndAsync()
        if (-not $task.Wait($TimeoutMs)) {
            try { Stop-ProcessTree -Id $p.Id -StartTime $startTime } catch { }
            return $null
        }
        $list = ConvertFrom-OrcaEnvironmentList $task.Result
        return , $list
    }
    catch { return $null }
    finally { if ($p) { try { $p.Dispose() } catch { } } }
}

function Set-OrcaRemoteSelected {
    <# ペアリング先 $EnvId を選ぶ・外す。設定に覚え、外したときはそのセッションを消す。選んだときは、すぐ読む #>
    param([string]$EnvId, [string]$EnvName, [bool]$Selected)
    if (-not (Test-OrcaId $EnvId)) { return }
    $ids = @($script:OrcaRemoteIds | Where-Object { $_ -cne $EnvId })
    if ($Selected) { $ids += $EnvId }
    $script:OrcaRemoteIds = ConvertFrom-OrcaRemoteSetting ($ids -join ';')
    try { Write-AndonSettingText -Key $script:SettingsKey -Name 'OrcaRemote' -Value ($script:OrcaRemoteIds -join ';') }
    catch { }   # 覚えられなくても、今の andon では切り替える
    $script:OrcaRemoteNext.Remove($EnvId)
    $script:OrcaRemoteFails.Remove($EnvId)
    if ($Selected) {
        if ($EnvName) { $script:OrcaRemoteNames[$EnvId] = $EnvName }
    }
    elseif (Clear-OrcaRemoteState -EnvId $EnvId) { Update-ListView }
}

# Codex のセッション（D-109〜D-115）
$script:CodexSignature = $null        # 記録のフォルダの、ファイル名と更新時刻（Get-SessionSignature）
$script:NextCodexCheck = Get-Date     # 変化がなくても読み直す時刻（Codex のプロセスが終わったセッションを消すため）

function Update-Codex {
    <# Codex の記録のフォルダが変わったか、-FallbackSec たったら読み直す。timer から呼ぶ。
       戻り値は、読み直したか（Changed）と、新しく待ち・完了になったセッションがあるか（Alert） #>
    param([datetime]$Now)
    $r = [pscustomobject]@{ Changed = $false; Alert = $false }
    if (-not $script:CodexStateDir) { return $r }
    $sig = Get-SessionSignature -Path $script:CodexStateDir
    if ($sig -eq $script:CodexSignature -and $Now -lt $script:NextCodexCheck) { return $r }
    $sessions = Read-CodexSessions -Dir $script:CodexStateDir -Now $Now -IsAlive {
        param($HostPid, $HostStart)
        Test-CodexHostAlive -HostPid $HostPid -HostStart $HostStart
    }
    # 読むあいだに消した記録があれば、署名は次の回に変わり、もう一度読む（害はない）
    $script:CodexSignature = $sig
    $script:NextCodexCheck = $Now.AddSeconds($FallbackSec)
    $r.Alert = Update-CodexState -Sessions $sessions -Now $Now -HoldApproval:(Test-CodexHoldReady $Now)
    $r.Changed = $true
    return $r
}

function Get-CodexHooksPath { return Join-Path (Get-AndonCodexHome) 'hooks.json' }

function Set-CodexHooksEnabled {
    <# トレイのメニューの「Codex の状態を出す」。~/.codex/hooks.json に andon の hook を足す（$Enabled）か、消す（D-110）。
       足したら、hook を信頼することと、VS Code を起動し直すことを案内する。消したら、hook が書いた記録と、一覧の Codex の
       セッションも消す。hooks.json を読めないときなどは、例外 #>
    param([bool]$Enabled, [switch]$MissingOnly)
    # 外すと、andon の hook の後ろにあるほかの hook（ほかのアプリのもの）が前に詰まり、Codex で信頼し直しになる（D-116）。
    # そのときは、外す前に確かめる
    $shifted = @()
    if (-not $Enabled) {
        $shifted = @(Get-AndonCodexHooksShifted (Read-AndonCodexHooksFile -Path (Get-CodexHooksPath)))
        if ($shifted.Count -gt 0) {
            $ask = Get-AndonText 'codex.shiftedAsk' ($shifted -join (Get-AndonText 'list.separator'))
            if (-not (Confirm-AndonAction -Text $ask -DefaultNo)) { return }
        }
    }
    Set-AndonCodexHooks -Enabled $Enabled -Path (Get-CodexHooksPath) -Command (Get-AndonCodexHookCommand -ScriptPath $script:CodexHookScript) -MissingOnly:$MissingOnly
    if ($Enabled) {
        Show-AndonMessage -Text (Get-AndonText 'codex.added' (Get-CodexHooksPath))
        return
    }
    if ($script:CodexStateDir -and [IO.Directory]::Exists($script:CodexStateDir)) {
        foreach ($f in [IO.Directory]::GetFiles($script:CodexStateDir, '*.json')) { try { [IO.File]::Delete($f) } catch { } }
    }
    if (Clear-CodexState) { Update-ListView }
    if ($shifted.Count -gt 0) {
        Show-AndonMessage -Text (Get-AndonText 'codex.removedShifted' ($shifted -join (Get-AndonText 'list.separator')))
    }
}

function Get-ClaudeSettingsPath { return Join-Path (Get-AndonClaudeHome) 'settings.json' }

function Set-ClaudeCompactHookEnabled {
    <# トレイのメニューの「Claude の圧縮を「完了」にしない」。Claude Code の settings.json に andon の hook（会話の圧縮の前と後に
       動くもの）を足す（$Enabled）か、消す（D-257、D-258）。足す前に、何を書くかを示して確かめる。消したら、hook が書いた記録も消す。
       settings.json を読めないときなどは、例外 #>
    param([bool]$Enabled)
    $path = Get-ClaudeSettingsPath
    if ($Enabled) {
        if (-not (Confirm-AndonAction -Text (Get-AndonText 'claude.compactAsk' $path, $script:ClaudeStateDir))) { return }
        Set-AndonClaudeHooks -Enabled $true -Path $path -ScriptPath $script:ClaudeHookScript
        return
    }
    Set-AndonClaudeHooks -Enabled $false -Path $path
    if ($script:ClaudeStateDir -and [IO.Directory]::Exists($script:ClaudeStateDir)) {
        foreach ($f in [IO.Directory]::GetFiles($script:ClaudeStateDir, '*.json')) { try { [IO.File]::Delete($f) } catch { } }
    }
}

function Invoke-Alert {
    <# 時刻 $Now に新しく待ち・完了になったセッションを、点滅と通知で知らせる。andon が前面にあれば知らせない。
       Claude と Codex が同じ回に知らせたときは、後の通知が前の通知を置き換え、両方のセッションを載せる。
       グループの設定（$script:LocalMode、$script:OrcaMode）が「表示しない」のセッションは、点滅も通知もしない。「表示するだけ」のセッションは、
       点滅はさせ、通知に載せない（D-137、D-156、D-158）。グループは、一覧を作るときに見分けている（Update-SessionGroups） #>
    param([datetime]$Now)
    if ($form.ContainsFocus) { return }
    try { [void](Update-SessionGroups -State $script:State -CodeProcessName $script:CodeProcessName) } catch { }
    $visible = @($script:State.Values | Where-Object { Test-SessionVisible $_ -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode })
    $hits = @($visible | Where-Object { $_.AlertAt -eq $Now -and (Get-Rank $_) -le 1 })
    if ($hits.Count -eq 0) { return }
    # ウィンドウは、点滅させるとき（andon を表示しているとき）だけ調べる
    if ($form.Visible) {
        $windows = $null
        try { $windows = Get-AlertWindows -Hits $hits } catch { $windows = $null }
        Start-Flash -Hits $hits -Windows $windows
    }
    Update-CodexNames -Entries $visible
    $quiet = Get-QuietKeys -Entries $hits -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode
    $notice = Get-AlertNotice -Entries $hits -Now $Now -Quiet $quiet
    if ($notice) {
        # 通知をクリックしたら、このセッションを開く。覚えるのは最新の 1 件分でよい。
        # Windows は同じアイコンの通知を新しいもので置き換え、通知センターにも最新の 1 件しか残さないため
        $script:NoticeKey = $notice.Key
        $script:NoticeUpdate = $false
        $tray.ShowBalloonTip(10000, $notice.Title, $notice.Text, [System.Windows.Forms.ToolTipIcon]::None)
    }
}

$script:CodeProcessName = 'Code'
if ($script:CodeExe) { $script:CodeProcessName = [IO.Path]::GetFileNameWithoutExtension($script:CodeExe) }
$script:FlashKeys = @{}   # 点滅のきっかけになったセッション -> そのウィンドウの見分け方（Get-FlashMark）
$script:SeenMarks = @{}   # まだ知らせているセッション -> そのウィンドウの見分け方（Get-FlashMark）。Update-SeenByForeground

function Get-ForegroundCodeTitle {
    <# 前面のウィンドウが VS Code なら、その題名。そうでなければ $null #>
    $hwnd = [AndonWindow]::GetForegroundWindow()
    if ($hwnd -eq [IntPtr]::Zero) { return $null }
    try {
        $p = Get-Process -Id ([AndonWindow]::GetProcessId($hwnd)) -ErrorAction Stop
        $name = $p.ProcessName
        $p.Dispose()
    }
    catch { return $null }
    if ($name -ine $script:CodeProcessName) { return $null }
    return [AndonWindow]::GetTitle($hwnd)
}

function Get-AlertWindows {
    <# 新しく待ち・完了になったセッション（$Hits）の、キー -> そのセッションを映しているウィンドウ（Find-SessionWindow の結果。
       分からなければ $null）。点滅を止める見分けに使う。
       ターミナルのウィンドウは、プロセスとウィンドウを 1 回だけ調べて探す。調べられなければ、どれも $null（VS Code の題名で見分ける） #>
    param([object[]]$Hits)
    $map = @{}
    $procs = $null
    $wins = $null
    $apps = $null
    try {
        $procs = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, CreationDate, Name -ErrorAction Stop)
        $wins = @(Get-ConsoleWindowList)
    }
    catch { $procs = $null }
    # Orca のウィンドウを調べられなくても、ほかのターミナルのセッションは見分ける（Orca のセッションだけ VS Code の題名で見分ける）
    try { $apps = @(Get-OrcaWindowList) } catch { $apps = @() }
    foreach ($e in $Hits) {
        $window = $null
        if (Test-OrcaKey ([string]$e.Key)) {
            # Orca のリモートのセッションは、この PC の Orca のウィンドウ（あれば）で見分ける
            $app = @($apps) | Select-Object -First 1
            if ($app) { $window = [pscustomobject]@{ Handle = [long]$app.Handle; IsCode = $false; OrcaPath = [string]$app.Path } }
        }
        elseif ($null -ne $procs) {
            $window = Find-SessionWindow -Entry $e -CodeProcessName $script:CodeProcessName -Processes $procs -Windows $wins -AppWindows $apps
        }
        $map[[string]$e.Key] = $window
    }
    return $map
}

function Start-Flash {
    <# 新しく待ち・完了になったセッション（$Hits）のために、andon のウィンドウを点滅させる。$Windows は Get-AlertWindows の結果。
       そのセッションのウィンドウ（VS Code のウィンドウか、VS Code の外のターミナルのウィンドウ）がすでに前面にあれば、点滅させない #>
    param([object[]]$Hits, [hashtable]$Windows)
    if (@($Hits).Count -eq 0) { return }
    try {
        if ($null -eq $Windows) { throw (Get-AndonText 'error.windows') }
        $keys = @{}
        foreach ($e in $Hits) {
            $keys[$e.Key] = Get-FlashMark -Entry $e -SessionWindow $Windows[[string]$e.Key]
            $script:SeenMarks[[string]$e.Key] = $keys[$e.Key]   # 見たかの見張り（Update-SeenByForeground）でも使う
        }
        $keys = Get-PendingFlashKeys -FlashKeys $keys -State $script:State -ForegroundTitle (Get-ForegroundCodeTitle) `
            -ForegroundWindow ([AndonWindow]::GetForegroundWindow().ToInt64()) -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode
        if ($keys.Count -eq 0) { return }
        foreach ($k in $keys.Keys) { $script:FlashKeys[$k] = $keys[$k] }
    }
    catch { }   # 調べられなくても点滅はさせる（止めるのは、andon を前面に出したときだけになる）
    [AndonNative]::Flash($form.Handle)
}

function Update-Flash {
    <# 点滅のきっかけになったセッションが、どれも点滅を続ける理由をなくしたら、点滅を止める。
       そのセッションのウィンドウを前面に出した、待ちでも完了でもなくなった、終わった、そのグループを「表示しない」にした、のいずれか #>
    if ($script:FlashKeys.Count -eq 0) { return }
    if ($form.ContainsFocus) { $script:FlashKeys = @{}; return }   # andon を前面に出すと、Windows が点滅を止める
    try {
        $script:FlashKeys = Get-PendingFlashKeys -FlashKeys $script:FlashKeys -State $script:State -ForegroundTitle (Get-ForegroundCodeTitle) `
            -ForegroundWindow ([AndonWindow]::GetForegroundWindow().ToInt64()) -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode
        if ($script:FlashKeys.Count -eq 0) { [AndonWindow]::StopFlash($form.Handle) }
    }
    catch { $script:FlashKeys = @{} }   # 調べられなければ、andon を前面に出すまで点滅を続ける（これまでと同じ）
}

function Update-SeenByForeground {
    <# まだ知らせているセッション（待ち・エラー・完了）のウィンドウを、利用者が自分で前面に出して操作していたら、確認済みにする
       （完了は待機に、待ち・エラーは確認済みに。D-251、D-253）。確認済みにしたものがあれば $true。
       見るのは、前面のウィンドウと、最後にキーかマウスを操作した時刻だけ。何を操作したかは見ない。
       ウィンドウの見分け方は、セッションごとに 1 回だけ調べて覚える（知らせたあとに操作があったときに調べる）。
       andon が前面にあるあいだは、何もしない #>
    param([datetime]$Now)
    $pending = @{}
    foreach ($e in @($script:State.Values)) {
        if ((Test-EntryPending $e) -and (Test-SessionVisible $e -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode)) { $pending[[string]$e.Key] = $e }
    }
    foreach ($k in @($script:SeenMarks.Keys)) { if (-not $pending.ContainsKey($k)) { $script:SeenMarks.Remove($k) } }
    if ($pending.Count -eq 0 -or $form.ContainsFocus) { return $false }
    $idle = [AndonWindow]::GetIdleMilliseconds()
    if ($idle -lt 0) { return $false }
    $lastInput = $Now.AddMilliseconds(-$idle)
    $hwnd = [AndonWindow]::GetForegroundWindow()
    if ($hwnd -eq [IntPtr]::Zero) { return $false }
    # 知らせたあとに操作があったセッションだけ、ウィンドウを調べる（席を外しているあいだは、プロセスを調べない）
    $need = @($pending.Values | Where-Object {
            $at = $_.AlertAt
            if (-not $at) { $at = $_.Since }
            $at -and $lastInput -gt $at -and -not $script:SeenMarks.ContainsKey([string]$_.Key)
        })
    if ($need.Count -gt 0) {
        $windows = Get-AlertWindows -Hits $need
        foreach ($e in $need) { $script:SeenMarks[[string]$e.Key] = Get-FlashMark -Entry $e -SessionWindow $windows[[string]$e.Key] }
    }
    $seen = @(Get-SeenKeys -Marks $script:SeenMarks -State $script:State -ForegroundTitle (Get-ForegroundCodeTitle) `
            -ForegroundWindow $hwnd.ToInt64() -LastInput $lastInput -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode)
    foreach ($k in $seen) {
        Set-EntrySeen -Entry $script:State[$k]
        $script:SeenMarks.Remove($k)
    }
    return $seen.Count -gt 0
}

[void][AndonNative]::SetProcessDPIAware()
[System.Windows.Forms.Application]::EnableVisualStyles()

$form = New-Object System.Windows.Forms.Form
$form.Text = 'andon'
$form.Font = New-Object System.Drawing.Font('Yu Gothic UI', 9)
$form.TopMost = $true
$form.StartPosition = 'Manual'
$g = $form.CreateGraphics()
$scale = $g.DpiX / 96
$g.Dispose()
# 覚えた位置と大きさがあれば戻す。なければ主画面の右下。画面の外になっていれば、一番近い画面に収める
$script:SettingsKey = Get-AndonSettingsKey
$script:Settings = Read-AndonSettings -Key $script:SettingsKey
# The language: the user's choice in the tray menu, or the display language of Windows. Decided before any text is made
$script:LanguageChoice = 'System'
if ($script:Settings.Language) { $script:LanguageChoice = $script:Settings.Language }
$script:WindowsLanguage = Get-WindowsUILanguage
$script:AndonLanguage = Resolve-AndonLanguage -Choice $script:LanguageChoice -WindowsLanguage $script:WindowsLanguage
# Menu items, buttons and columns with a fixed text, so that Update-AndonLanguage can write them again
$script:TextTargets = New-Object System.Collections.ArrayList

function Set-FixedText {
    <# Gives $Target (anything with a Text property) the text for $Key, now and whenever the language changes #>
    param($Target, [string]$Key)
    $Target.Text = Get-AndonText $Key
    [void]$script:TextTargets.Add([pscustomobject]@{ Target = $Target; Key = $Key })
}

function New-TextMenuItem {
    param([string]$Key)
    $mi = New-Object System.Windows.Forms.ToolStripMenuItem
    Set-FixedText $mi $Key
    return $mi
}

$script:Vertical = Test-VerticalLayout $script:Settings
$defaultSize = Get-DefaultClientSize -Vertical $script:Vertical
$form.ClientSize = New-Object System.Drawing.Size([int]($defaultSize.Width * $scale), [int]($defaultSize.Height * $scale))
$script:UseDaemon = $script:Settings.UseDaemon -and $script:CodexHookLoaded
$script:NextDaemonTry = [datetime]::MinValue
$script:DaemonConnection = $null
$screens = @([System.Windows.Forms.Screen]::AllScreens | Sort-Object { -not $_.Primary } | ForEach-Object {
        $area = $_.WorkingArea
        [pscustomobject]@{ Left = $area.Left; Top = $area.Top; Width = $area.Width; Height = $area.Height }
    })
$placement = Get-WindowPlacement -Saved $script:Settings -Screens $screens -DefaultWidth $form.Width -DefaultHeight $form.Height
$form.Bounds = New-Object System.Drawing.Rectangle($placement.Left, $placement.Top, $placement.Width, $placement.Height)
$boldFont = New-Object System.Drawing.Font($form.Font, [System.Drawing.FontStyle]::Bold)
# タスクバーには出さず、通知領域（タスクトレイ）のアイコンで状態を示す
$form.ShowInTaskbar = $false

function New-StateIcon {
    <# 状態を示す丸いアイコン。起動時に状態ごとに 1 つ作り、状態が変わったら差し替える #>
    param([System.Drawing.Color]$Color)
    $size = [System.Windows.Forms.SystemInformation]::SmallIconSize.Width
    $bmp = New-Object System.Drawing.Bitmap($size, $size)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $margin = [Math]::Max(1, [int]($size / 16))
    $d = $size - 2 * $margin - 1
    $brush = New-Object System.Drawing.SolidBrush($Color)
    $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(140, 0, 0, 0), [float][Math]::Max(1, $size / 16))
    $g.FillEllipse($brush, $margin, $margin, $d, $d)
    $g.DrawEllipse($pen, $margin, $margin, $d, $d)
    $pen.Dispose(); $brush.Dispose(); $g.Dispose()
    $icon = [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
    $bmp.Dispose()
    return $icon
}
$script:Icons = @{
    waiting = New-StateIcon ([System.Drawing.Color]::FromArgb(220, 40, 40))
    done    = New-StateIcon ([System.Drawing.Color]::FromArgb(240, 180, 0))
    busy    = New-StateIcon ([System.Drawing.Color]::FromArgb(40, 200, 60))
    none    = New-StateIcon ([System.Drawing.Color]::FromArgb(150, 150, 150))
}
$form.Icon = $script:Icons['none']
# アプリの目印は積層灯、トレイは状態の色。画像がなくてもこれまでのアイコンで動く。
$script:AppIcon = $null
try {
    $script:AppIcon = New-Object System.Drawing.Icon((Join-Path $PSScriptRoot 'andon.ico'), [System.Windows.Forms.SystemInformation]::SmallIconSize)
    $form.Icon = $script:AppIcon
}
catch { }

$tray = New-Object System.Windows.Forms.NotifyIcon
$tray.Icon = $script:Icons['none']
$tray.Text = 'andon'
$trayMenu = New-Object System.Windows.Forms.ContextMenuStrip
# どの PC にどの版が入っているか分かるよう、版を出す
$miVersion = $trayMenu.Items.Add("andon $script:AndonVersion")
$miVersion.Enabled = $false
# 新しい版が見つかったときだけ出す
$miUpdate = $trayMenu.Items.Add('')   # Set-UpdateAction writes the text
$miUpdate.Visible = $false
[void]$trayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miShow = New-TextMenuItem 'menu.show'
[void]$trayMenu.Items.Add($miShow)
$miTrayRead = New-TextMenuItem 'menu.markAllRead'
[void]$trayMenu.Items.Add($miTrayRead)
[void]$trayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miView = New-TextMenuItem 'menu.view'
[void]$trayMenu.Items.Add($miView)
$miUsage = New-TextMenuItem 'menu.usage'
[void]$trayMenu.Items.Add($miUsage)
$miSessions = New-TextMenuItem 'menu.sessions'
[void]$trayMenu.Items.Add($miSessions)
$miAgents = New-TextMenuItem 'menu.agents'
[void]$trayMenu.Items.Add($miAgents)
# ログオン時の起動はインストールしたときだけ表示する。
$miLogon = New-TextMenuItem 'menu.logon'
# Codex の hooks に andon の hook を入れ外しする（D-110）。hook のスクリプトがなければ出さない。Codex を使っていなければ灰色
$miCompact = New-TextMenuItem 'menu.compact'
$miCompact.Visible = $script:ClaudeHookLoaded
$miCodex = New-TextMenuItem 'menu.codex'
$miRepair = New-Object System.Windows.Forms.ToolStripMenuItem   # the text is written when the menu opens
$miDiagnostics = New-TextMenuItem 'menu.codexCheck'
$miDiagnostics.Visible = $script:CodexHookLoaded
$miDaemon = New-TextMenuItem 'menu.daemon'
$miDaemon.Visible = $script:CodexHookLoaded
$miDaemon.Checked = $script:UseDaemon
# リミット（5 時間や週の使用率）を、ウィンドウの下端に出す（D-259、D-260）。claude も codex もなければ、選べない（メニューを開いたときに見る）
$miLimits = New-TextMenuItem 'menu.limits'
# セッションのグループごとの扱い（D-156〜D-162）。「テーマ」と同じく、3 つから選ぶ。クリックでどれを選んだかを Tag で見分ける。
# 「Orca のセッション」は、Orca が動いているときと、初めの値（表示するだけ）から変えたときだけ出す（メニューを開いたときに決める）
function New-GroupModeMenu {
    param([string]$Key, [string]$Group)
    $parent = New-TextMenuItem $Key
    foreach ($choice in @(@{ Key = 'menu.modeNotify'; Mode = $script:ModeNotify }, @{ Key = 'menu.modeShow'; Mode = $script:ModeShow },
            @{ Key = 'menu.modeHide'; Mode = $script:ModeHide })) {
        $mi = New-TextMenuItem $choice.Key
        $mi.Tag = [pscustomobject]@{ Group = $Group; Mode = [int]$choice.Mode }
        [void]$parent.DropDownItems.Add($mi)
    }
    return $parent
}
$miLocalSessions = New-GroupModeMenu -Key 'menu.localSessions' -Group 'local'
$miOrcaSessions = New-GroupModeMenu -Key 'menu.orcaSessions' -Group 'orca'
# Orca のリモート（ペアリング先）のセッションを出す（D-141）。下に、ペアリング先の名前を並べる（開いたときに取る）
$miOrcaRemote = New-TextMenuItem 'menu.orcaRemote'
[void]$miOrcaRemote.DropDownItems.Add((New-TextMenuItem 'menu.loading'))
# 返事が終わって dev サーバーだけが動いているセッションを、確認したあと待機として出す（D-171、D-172）
$miServerIdle = New-TextMenuItem 'menu.serverIdle'
# 外部デバイス（USB で繋いだ小型画面など）に表示する。状態をローカルのファイルに書き出し、ブリッジが端末へ送る
$miDevice = New-TextMenuItem 'menu.device'
$miTheme = New-TextMenuItem 'menu.theme'
$miThemeItems = @()
foreach ($choice in @(@{ Key = 'menu.themeLight'; Name = 'Light' }, @{ Key = 'menu.themeDark'; Name = 'Dark' }, @{ Key = 'menu.matchWindows'; Name = 'System' })) {
    $mi = New-TextMenuItem $choice.Key
    $mi.Tag = $choice.Name   # クリックでどれを選んだかを Tag で見分ける
    [void]$miTheme.DropDownItems.Add($mi)
    $miThemeItems += $mi
}
$miHorizontal = New-TextMenuItem 'menu.horizontal'
# The names of the languages are written in the languages themselves
$miLanguage = New-TextMenuItem 'menu.language'
$miLanguageItems = @((New-TextMenuItem 'menu.matchWindows'), (New-Object System.Windows.Forms.ToolStripMenuItem('日本語')), (New-Object System.Windows.Forms.ToolStripMenuItem('English')))
for ($i = 0; $i -lt $miLanguageItems.Count; $i++) {
    $miLanguageItems[$i].Tag = $script:AndonLanguageChoices[$i]
    [void]$miLanguage.DropDownItems.Add($miLanguageItems[$i])
}
[void]$miView.DropDownItems.Add($miTheme)
[void]$miView.DropDownItems.Add($miLanguage)
[void]$miView.DropDownItems.Add($miHorizontal)
$miFolderOnly = New-TextMenuItem 'menu.folderOnly'
[void]$miView.DropDownItems.Add($miFolderOnly)
$miFolderOnly.CheckOnClick = $true
$miFolderOnly.Checked = $true
[void]$miUsage.DropDownItems.Add($miLimits)
$miRemaining = New-TextMenuItem 'menu.remaining'
[void]$miUsage.DropDownItems.Add($miRemaining)
$miRemaining.CheckOnClick = $true
[void]$miSessions.DropDownItems.Add($miLocalSessions)
[void]$miSessions.DropDownItems.Add($miOrcaSessions)
[void]$miSessions.DropDownItems.Add($miOrcaRemote)
[void]$miSessions.DropDownItems.Add($miServerIdle)
[void]$miAgents.DropDownItems.Add($miCompact)
[void]$miAgents.DropDownItems.Add($miCodex)
[void]$miAgents.DropDownItems.Add($miDaemon)
[void]$miAgents.DropDownItems.Add($miDiagnostics)
[void]$miAgents.DropDownItems.Add($miRepair)
$miAgents.Visible = $script:ClaudeHookLoaded -or $script:CodexHookLoaded
[void]$trayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
[void]$trayMenu.Items.Add($miDevice)
[void]$trayMenu.Items.Add($miLogon)
[void]$trayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miExit = New-TextMenuItem 'menu.exit'
[void]$trayMenu.Items.Add($miExit)
$script:LogonLayout = Get-LogonStartupLayout
$script:ScriptDir = $PSScriptRoot   # イベントの中では $PSScriptRoot に頼らない
$tray.ContextMenuStrip = $trayMenu
$script:Exiting = $false
$script:NoticeKey = $null
$script:NoticeUpdate = $false   # 最後に出した通知が、新しい版の知らせか（クリックで、アップデートするかを尋ねる）
# セッションのグループの扱い。ターミナルのセッションは、既定は表示して通知する。Orca のセッションは、既定は表示するだけ（Orca が自分で
# 通知するので、重ねない。D-140）で、0.3.2 で「Orca のセッションも通知する」を選んでいたら、表示して通知する（Get-SessionModes）
$sessionModes = Get-SessionModes $script:Settings
$script:LocalMode = $sessionModes.Local
$script:OrcaMode = $sessionModes.Orca
$script:OrcaRemoteIds = @($script:Settings.OrcaRemote)   # 選んだペアリング先。既定は、どれも選んでいない
# 「dev サーバーは待機として出す」（D-171、D-172）。既定はオン。見分けに使う型を作れなければ、見分けない（シェル実行中のまま）
$script:ServerIdle = $script:Settings.ServerIdle -ne $false
$script:DeviceExport = $script:Settings.DeviceExport -eq $true   # 外部デバイスに表示するか（既定はオフ）
$script:DeviceBridge = New-DeviceBridgeState   # ブリッジの様子。timer が、上の値に合わせて起動し、止める
Remove-AndonDeviceState   # 起動したときに、前回の残りを消す（andon が落ちたときや、読む側が開いていて消せなかったとき）。オンなら、最初の一覧で書き直す
$script:ShellProbeReady = $false
try { Initialize-ShellProbeType; $script:ShellProbeReady = $true } catch { $script:ShellProbeReady = $false }

$lv = New-Object System.Windows.Forms.ListView
$lv.Dock = 'Fill'
$lv.View = 'Details'
$lv.FullRowSelect = $true
$lv.MultiSelect = $false
$lv.HideSelection = $true
$lv.Activation = 'OneClick'
foreach ($column in @(@{ Key = 'column.status'; Width = (Get-StatusColumnWidth) }, @{ Key = 'column.elapsed'; Width = 70 },
        @{ Key = 'column.session'; Width = 170 }, @{ Key = 'column.folder'; Width = 300 })) {
    Set-FixedText $lv.Columns.Add('', [int]($column.Width * $scale)) $column.Key
}

# 縦表示の一覧（D-78、D-79）。見出しのない 1 列の一覧で、行の高さを 3 段分に広げ、行を自分で描く（Show-VerticalItem）。
# 横の一覧とは別に作り、表示する方を入れ替える（広げた行の高さは、一覧を作り直さないと戻せないため）
$lvV = New-Object System.Windows.Forms.ListView
$lvV.Dock = 'Fill'
$lvV.View = 'Details'
$lvV.HeaderStyle = 'None'
$lvV.FullRowSelect = $true
$lvV.MultiSelect = $false
$lvV.HideSelection = $true
$lvV.Activation = 'OneClick'
$lvV.OwnerDraw = $true
# マウスを乗せた行などを描き直すとき、地の色で消してから描くので、ちらつく。画面の外で描いてから一度に出す（二重バッファ）。
# ListView は DoubleBuffered を LVS_EX_DOUBLEBUFFER として一覧に渡すが、外からは設定できないので、リフレクションで立てる。
# 立てられなくても、少しちらつくだけなので続ける
try { $lvV.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance, NonPublic').SetValue($lvV, $true, $null) }
catch { }
[void]$lvV.Columns.Add('', [int](300 * $scale))   # 幅は、一覧の幅に合わせ直す（Update-VerticalColumn）
$script:VerticalLine = [Math]::Max([System.Windows.Forms.TextRenderer]::MeasureText('漢Ag', $form.Font).Height,
    [System.Windows.Forms.TextRenderer]::MeasureText('漢Ag', $boldFont).Height)
$script:VerticalPadding = [int](3 * $scale)
$script:VerticalGap = [int](8 * $scale)   # 上の段の、状態と経過の間
$script:VerticalHot = -1                  # マウスを乗せている行の番号。なければ -1
# 行の高さは、小さい画像の一覧の、画像の高さまで広がる。画像は描かない（画像の高さは 256 まで）
$verticalRowImages = New-Object System.Windows.Forms.ImageList
$verticalRowImages.ImageSize = New-Object System.Drawing.Size(1, [Math]::Min(256, (Get-VerticalRowHeight -LineHeight $script:VerticalLine -Padding $script:VerticalPadding)))
$lvV.SmallImageList = $verticalRowImages
$lv.Visible = -not $script:Vertical
$lvV.Visible = $script:Vertical

$panel = New-Object System.Windows.Forms.FlowLayoutPanel
$panel.Dock = 'Top'
$panel.AutoSize = $true
$panel.WrapContents = $false
$chkTop = New-Object System.Windows.Forms.CheckBox
Set-FixedText $chkTop 'window.alwaysOnTop'
$chkTop.Checked = $true
# 覚えた「常に手前」を戻す。切り替えたときの処理（保存）は、あとで付けるので、ここでは保存しない
if ($null -ne $script:Settings.TopMost) {
    $chkTop.Checked = $script:Settings.TopMost
    $form.TopMost = $script:Settings.TopMost
}
$chkTop.Appearance = 'Button'
$chkTop.TextAlign = 'MiddleRight'
$chkTop.Add_Paint({
        param($source, $e)
        $g = $e.Graphics
        $saved = $g.Save()
        $pen = [Drawing.Pen]::new($source.ForeColor, 1.5)
        try {
            $g.SmoothingMode = 'AntiAlias'
            $g.TranslateTransform(11 * $scale, $source.Height / 2)
            $g.ScaleTransform($scale, $scale)
            if (-not $source.Checked) { $g.RotateTransform(40) }
            $g.DrawLine($pen, -3, -6, 3, -6)
            $g.DrawLine($pen, -2, -6, -2, -1)
            $g.DrawLine($pen, 2, -6, 2, -1)
            $g.DrawLine($pen, -2, -1, -4, 1)
            $g.DrawLine($pen, 2, -1, 4, 1)
            $g.DrawLine($pen, -4, 1, 4, 1)
            $g.DrawLine($pen, 0, 1, 0, 6)
        }
        finally { $pen.Dispose(); $g.Restore($saved) }
    })
$btnRead = New-Object System.Windows.Forms.Button
Set-FixedText $btnRead 'window.markAllRead'
foreach ($action in $chkTop, $btnRead) {
    $action.FlatStyle = 'Flat'
    $action.FlatAppearance.BorderSize = 0
    $leftGap = if ($action -eq $chkTop) { 7 } else { 4 }
    $action.Margin = [Windows.Forms.Padding]::new([int]($leftGap * $scale), [int](3 * $scale), [int](4 * $scale), [int](3 * $scale))
    $action.Height = $script:VerticalLine + [int](10 * $scale)
}

function Update-ActionWidths {
    <# The widths of the two buttons at the top follow their texts. $chkTop also has an icon #>
    foreach ($action in $chkTop, $btnRead) {
        $extra = if ($action -eq $chkTop) { 24 } else { 12 }
        $action.Width = [Windows.Forms.TextRenderer]::MeasureText($action.Text, $form.Font).Width + [int]($extra * $scale)
    }
}
Update-ActionWidths
$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.AutoSize = $true
$lblStatus.Margin = [Windows.Forms.Padding]::new([int](7 * $scale), [int](8 * $scale), [int](7 * $scale), 0)
$lblStatus.ForeColor = [System.Drawing.Color]::DimGray
$script:StatusLine = $null   # what $lblStatus shows: a key of andon-text.ps1 and its value

function Set-StatusLine {
    param([string]$Key, $Value = $null)
    # Without the texts, the window shows keys such as status.busy. Say why, in the place that is always visible
    if (-not $script:TextLoaded) { $lblStatus.Text = 'andon-text.ps1 not found'; return }
    $script:StatusLine = @($Key, $Value)
    $lblStatus.Text = Get-AndonText $Key $Value
}
$panel.Controls.AddRange(@($chkTop, $btnRead, $lblStatus))

# 新しい版があるあいだだけ、下端に 1 行で出す。押すと、通知のクリックやトレイの「アップデート」と同じ画面を出す（D-233）。
# 上の段は折り返さず、幅の狭い縦表示では右の端が切れるので、下端に置く
$btnUpdate = New-Object System.Windows.Forms.Button
$btnUpdate.Dock = 'Bottom'
$btnUpdate.AutoSize = $true
$btnUpdate.AutoEllipsis = $true
$btnUpdate.Visible = $false

# リミットの行（D-259、D-260）。下端に出す（アップデートのボタンの上）。選んでいなければ、場所を取らない。
# 枠ごとに色を変えるので、自分で描く（Show-LimitRows）。並べ方と高さは、描く前に決めておく（Update-LimitLayout）
$script:LimitStates = @()
$script:LimitLayout = $null
$script:LimitTextFlags = [System.Windows.Forms.TextFormatFlags]'SingleLine, NoPrefix, VerticalCenter'
$script:LimitPadding = [int](3 * $scale)
$script:LimitLine = $script:VerticalLine + [int](2 * $scale)
$limitPanel = New-Object System.Windows.Forms.Panel
$limitPanel.Dock = 'Bottom'
$limitPanel.Visible = $false
try { $limitPanel.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance, NonPublic').SetValue($limitPanel, $true, $null) }
catch { }   # 立てられなくても、少しちらつくだけ

# Fill を先、Top と Bottom を後に追加する（後に追加したものから先に配置される）。横と縦の一覧は、表示している方だけが場所を取る
$form.Controls.Add($lv)
$form.Controls.Add($lvV)
$summaryPanel = New-Object System.Windows.Forms.Panel
$summaryPanel.Dock = 'Top'
$summaryPanel.Height = 2 * $script:VerticalLine
$summaryPanel.Visible = $script:Vertical
$approvalLabel = New-Object System.Windows.Forms.Label
$doneLabel = New-Object System.Windows.Forms.Label
$counterFont = [Drawing.Font]::new($form.Font.FontFamily, 11, [Drawing.FontStyle]::Bold)
foreach ($counter in $approvalLabel, $doneLabel) {
    $counter.Font = $counterFont
    $counter.TextAlign = 'MiddleCenter'
    $summaryPanel.Controls.Add($counter)
}
$approvalLabel.Dock = 'Left'
$divider = [Windows.Forms.Panel]::new()
$divider.Width = [Math]::Max(1, [int]$scale)
$divider.Dock = 'Left'
$summaryPanel.Controls.Add($divider)
$divider.BringToFront()
$doneLabel.Dock = 'Fill'
$doneLabel.BringToFront()
$summaryPanel.Add_Resize({ $approvalLabel.Width = [int]($summaryPanel.ClientSize.Width * 0.55) })
$form.Controls.Add($summaryPanel)
$form.Controls.Add($panel)
$form.Controls.Add($limitPanel)
$form.Controls.Add($btnUpdate)

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$miOpen = New-TextMenuItem 'row.open'
[void]$menu.Items.Add($miOpen)
$miRead = New-TextMenuItem 'row.markRead'
[void]$menu.Items.Add($miRead)
# セッションを、戻すか終わるまで無視する（一番下に灰色で出し、アイコンの色や件数に数えず、通知もしない。D-252、D-256）
$miIgnore = New-TextMenuItem 'row.ignore'
[void]$menu.Items.Add($miIgnore)
# 裏のシェルだけが動いているセッションを、確認したあと待機として出すか、そのセッションだけ選ぶ（D-172）
$miShellIdle = New-TextMenuItem 'row.showIdle'
[void]$menu.Items.Add($miShellIdle)
$lv.ContextMenuStrip = $menu
$lvV.ContextMenuStrip = $menu

# ---------------------------------------------------------------------------
# テーマの塗り分け。ライトは Windows の既定の見た目のまま（これまでと同じ）。ダークは色の組（Get-ThemePalette）で塗る
# ---------------------------------------------------------------------------

$script:PersonalizeKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
$script:ThemeChoice = 'System'
if ($script:Settings.Theme) { $script:ThemeChoice = $script:Settings.Theme }
$script:Palette = Get-ThemePalette -Theme 'Light'   # Update-AndonTheme で決め直す
$script:ThemeApplied = $false
$script:DarkMenuRenderer = $null
$script:DarkMenuFailed = $false
$script:NextThemeCheck = Get-Date

function Get-AccentColor {
    param([string]$Kind)
    $dark = $script:Palette.Name -eq 'Dark'
    $hex = switch ($Kind) {
        'approval' { if ($dark) { '#FF897F' } else { '#AA2222' } }
        'done'     { if ($dark) { '#FFDD58' } else { '#775500' } }
        'seenApproval' { if ($dark) { '#DF9999' } else { '#934545' } }
        'busy'     { if ($dark) { '#81DB91' } else { '#14753C' } }
        'Claude'   { if ($dark) { '#FFC09C' } else { '#94431A' } }
        'Codex'    { if ($dark) { '#9DD9FF' } else { '#126392' } }
        default    { if ($dark) { '#B2B6BE' } else { '#555962' } }
    }
    return [Drawing.ColorTranslator]::FromHtml($hex)
}

function ConvertTo-ThemeColor {
    param([int[]]$Rgb)
    return [System.Drawing.Color]::FromArgb($Rgb[0], $Rgb[1], $Rgb[2])
}

function Set-ThemeColors {
    <# 背景と字の色を塗る。$null なら Windows の既定に戻す #>
    param($Control, [int[]]$Back, [int[]]$Fore)
    if ($Back) { $Control.BackColor = ConvertTo-ThemeColor $Back } else { $Control.ResetBackColor() }
    if ($Fore) { $Control.ForeColor = ConvertTo-ThemeColor $Fore } else { $Control.ResetForeColor() }
}

function Set-ThemeButton {
    <# ボタンを塗る。ダークでは平らなボタンにする（Windows の標準のボタンは、背景の色を変えても明るく描かれる） #>
    param($Button, $Palette)
    if ($Palette.Button) {
        $Button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $Button.BackColor = ConvertTo-ThemeColor $Palette.Button
        $Button.ForeColor = ConvertTo-ThemeColor $Palette.Text
        $Button.FlatAppearance.BorderColor = ConvertTo-ThemeColor $Palette.ButtonBorder
        $Button.FlatAppearance.MouseOverBackColor = ConvertTo-ThemeColor $Palette.ButtonHover
        $Button.FlatAppearance.MouseDownBackColor = ConvertTo-ThemeColor $Palette.ButtonBorder
    }
    else {
        $Button.FlatStyle = [System.Windows.Forms.FlatStyle]::Standard
        $Button.ResetBackColor()
        $Button.ResetForeColor()
        $Button.UseVisualStyleBackColor = $true
    }
}

function Get-DarkMenuRenderer {
    <# ダークのメニューを描くもの。初めて使うときに組み立てる。組み立てられなければ $null（メニューは明るいまま） #>
    if ($script:DarkMenuRenderer) { return $script:DarkMenuRenderer }
    if ($script:DarkMenuFailed) { return $null }
    try {
        if (-not ('AndonMenuRenderer' -as [type])) {
            Add-Type -ReferencedAssemblies (Get-FormsTypeReferences) -ErrorAction Stop -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;
public class AndonMenuColors : ProfessionalColorTable {
    private readonly Color back, selected, border;
    public AndonMenuColors(Color back, Color selected, Color border) { this.back = back; this.selected = selected; this.border = border; UseSystemColors = false; }
    public override Color ToolStripDropDownBackground { get { return back; } }
    public override Color ImageMarginGradientBegin { get { return back; } }
    public override Color ImageMarginGradientMiddle { get { return back; } }
    public override Color ImageMarginGradientEnd { get { return back; } }
    public override Color MenuBorder { get { return border; } }
    public override Color MenuItemBorder { get { return selected; } }
    public override Color MenuItemSelected { get { return selected; } }
    public override Color MenuItemSelectedGradientBegin { get { return selected; } }
    public override Color MenuItemSelectedGradientEnd { get { return selected; } }
    public override Color MenuItemPressedGradientBegin { get { return selected; } }
    public override Color MenuItemPressedGradientMiddle { get { return selected; } }
    public override Color MenuItemPressedGradientEnd { get { return selected; } }
    public override Color SeparatorDark { get { return border; } }
    public override Color SeparatorLight { get { return border; } }
    public override Color CheckBackground { get { return back; } }
    public override Color CheckSelectedBackground { get { return selected; } }
    public override Color CheckPressedBackground { get { return selected; } }
}
public class AndonMenuRenderer : ToolStripProfessionalRenderer {
    private readonly Color text, disabled;
    public AndonMenuRenderer(AndonMenuColors colors, Color text, Color disabled) : base(colors) { this.text = text; this.disabled = disabled; RoundedEdges = false; }
    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e) { e.TextColor = e.Item.Enabled ? text : disabled; base.OnRenderItemText(e); }
    protected override void OnRenderArrow(ToolStripArrowRenderEventArgs e) { e.ArrowColor = text; base.OnRenderArrow(e); }
    // 既定のチェックの印は黒い画像なので、暗い背景では見えない。明るい線で描く
    protected override void OnRenderItemCheck(ToolStripItemImageRenderEventArgs e) {
        Rectangle r = e.ImageRectangle;
        float w = r.Width, h = r.Height;
        PointF[] points = { new PointF(r.Left + w * 0.2f, r.Top + h * 0.52f), new PointF(r.Left + w * 0.42f, r.Top + h * 0.74f), new PointF(r.Left + w * 0.8f, r.Top + h * 0.28f) };
        SmoothingMode saved = e.Graphics.SmoothingMode;
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        using (Pen pen = new Pen(text, Math.Max(1.5f, w / 8f))) { e.Graphics.DrawLines(pen, points); }
        e.Graphics.SmoothingMode = saved;
    }
}
'@
        }
        $p = Get-ThemePalette -Theme 'Dark'
        $colors = New-Object AndonMenuColors((ConvertTo-ThemeColor $p.Menu), (ConvertTo-ThemeColor $p.MenuSelected), (ConvertTo-ThemeColor $p.MenuBorder))
        $script:DarkMenuRenderer = New-Object AndonMenuRenderer($colors, (ConvertTo-ThemeColor $p.MenuText), (ConvertTo-ThemeColor $p.MenuDisabled))
    }
    catch { $script:DarkMenuFailed = $true; return $null }
    return $script:DarkMenuRenderer
}

function Set-DialogTheme {
    <# アップデートを尋ねる画面などを、今の色の組で塗る（ライトなら何もしない） #>
    param($Dialog, [object[]]$Buttons)
    $p = $script:Palette
    if ($p.Name -ne 'Dark') { return }
    try {
        Set-ThemeColors -Control $Dialog -Back $p.Back -Fore $p.Text
        foreach ($b in $Buttons) { Set-ThemeButton -Button $b -Palette $p }
        [AndonThemeNative]::SetDarkTitleBar($Dialog.Handle, $true)
    }
    catch { }   # 塗れなくても、尋ねる画面は使える
}

function Update-AndonTheme {
    <# 選んだテーマと Windows のアプリ モードから色の組を決め、変わったときだけ塗り直す。-Force なら必ず塗り直す #>
    param([switch]$Force)
    $name = Resolve-AndonTheme -Choice $script:ThemeChoice -SystemTheme (Get-SystemAppsTheme -Key $script:PersonalizeKey)
    if (-not $Force -and $script:ThemeApplied -and $script:Palette.Name -eq $name) { return }
    $p = Get-ThemePalette -Theme $name
    $script:Palette = $p
    $script:ThemeApplied = $true
    $dark = $name -eq 'Dark'
    Set-ThemeColors -Control $form -Back $p.Back -Fore $p.Text
    Set-ThemeColors -Control $panel -Back $p.Back -Fore $p.Text
    Set-ThemeColors -Control $summaryPanel -Back $p.List -Fore $p.ListText
    $divider.BackColor = ConvertTo-ThemeColor $p.RowLine
    foreach ($action in $chkTop, $btnRead) {
        Set-ThemeColors -Control $action -Back $p.Back -Fore $p.Text
        $action.FlatAppearance.MouseOverBackColor = if ($dark) { [Drawing.Color]::FromArgb(58,62,68) } else { [Drawing.Color]::Gainsboro }
        $action.FlatAppearance.MouseDownBackColor = if ($dark) { [Drawing.Color]::FromArgb(71,77,85) } else { [Drawing.Color]::Silver }
    }
    $chkTop.FlatAppearance.CheckedBackColor = if ($dark) { [Drawing.Color]::FromArgb(39,65,85) } else { [Drawing.Color]::FromArgb(209,233,252) }
    Set-ThemeButton -Button $btnUpdate -Palette $p
    Set-ThemeColors -Control $limitPanel -Back $p.Back -Fore $p.Text
    $limitPanel.Invalidate()
    $lblStatus.ForeColor = ConvertTo-ThemeColor $p.SubText
    Set-ThemeColors -Control $lv -Back $p.List -Fore $p.ListText
    Set-ThemeColors -Control $lvV -Back $p.List -Fore $p.ListText
    # ダークでは見出しを自分で描く（ライトは Windows の描き方のまま）。縦の一覧は、テーマによらず行を自分で描く
    $lv.OwnerDraw = $dark
    try {
        # スクロールバーと、見出しの右の余白を暗くする。$null で既定の見た目に戻す
        $listTheme = $null
        $headerTheme = $null
        if ($dark) { $listTheme = 'DarkMode_Explorer'; $headerTheme = 'DarkMode_ItemsView' }
        [AndonThemeNative]::SetTheme($lv.Handle, $listTheme)
        [AndonThemeNative]::SetTheme($lvV.Handle, $listTheme)
        $header = [AndonThemeNative]::GetListViewHeader($lv.Handle)
        if ($header -ne [IntPtr]::Zero) { [AndonThemeNative]::SetTheme($header, $headerTheme) }
        [AndonThemeNative]::SetDarkTitleBar($form.Handle, $dark)
    }
    catch { }   # 古い Windows で効かなくても、色は塗れている
    $renderer = $null
    if ($dark) { $renderer = Get-DarkMenuRenderer }
    foreach ($m in @($trayMenu, $menu, $miView.DropDown, $miUsage.DropDown, $miSessions.DropDown, $miAgents.DropDown,
            $miTheme.DropDown, $miLocalSessions.DropDown, $miOrcaSessions.DropDown, $miOrcaRemote.DropDown)) {
        Set-MenuRenderer -Menu $m -Renderer $renderer   # $null（ライトか、組み立てられなかったとき）なら、既定の描き方
    }
    Update-ListView
    $lv.Invalidate()
    $lvV.Invalidate()
}

# ダークのときだけ、見出しを自分で描く。行は Windows の描き方のまま（行の色は Update-ListView で付ける）
$lv.Add_DrawColumnHeader({
        param($source, $e)
        $p = $script:Palette
        if ($p.Name -ne 'Dark') { $e.DrawDefault = $true; return }
        $back = New-Object System.Drawing.SolidBrush((ConvertTo-ThemeColor $p.Header))
        $line = New-Object System.Drawing.Pen((ConvertTo-ThemeColor $p.HeaderLine))
        try {
            $b = $e.Bounds
            $e.Graphics.FillRectangle($back, $b)
            $e.Graphics.DrawLine($line, $b.Right - 1, $b.Top + 3, $b.Right - 1, $b.Bottom - 4)
            $e.Graphics.DrawLine($line, $b.Left, $b.Bottom - 1, $b.Right, $b.Bottom - 1)
            $pad = [int](6 * $scale)
            $rect = New-Object System.Drawing.Rectangle(($b.Left + $pad), $b.Top, [Math]::Max(0, $b.Width - $pad - 2), $b.Height)
            $flags = [System.Windows.Forms.TextFormatFlags]::Left -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor
            [System.Windows.Forms.TextFormatFlags]::EndEllipsis -bor [System.Windows.Forms.TextFormatFlags]::SingleLine
            [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $e.Header.Text, $lv.Font, $rect, (ConvertTo-ThemeColor $p.HeaderText), $flags)
        }
        finally { $back.Dispose(); $line.Dispose() }
    })
$lv.Add_DrawItem({ param($source, $e) $e.DrawDefault = $true })
$lv.Add_DrawSubItem({ param($source, $e) $e.DrawDefault = $true })

function Show-StatusBadge {
    # 16 単位の正方形に描き、行の文字の高さに合わせる。フォントによらず記号の太さを揃える。
    param($Graphics, $Bounds, $Color, $Symbol)
    $saved = $Graphics.Save()
    $path = [Drawing.Drawing2D.GraphicsPath]::new()
    $pen = [Drawing.Pen]::new($Color, 1.5)
    try {
        $Graphics.SmoothingMode = 'AntiAlias'
        $Graphics.TranslateTransform($Bounds.X, $Bounds.Y)
        $Graphics.ScaleTransform($Bounds.Width / 16, $Bounds.Height / 16)
        $pen.LineJoin = 'Round'
        $path.AddArc(1, 1, 5, 5, 180, 90)
        $path.AddArc(10, 1, 5, 5, 270, 90)
        $path.AddArc(10, 10, 5, 5, 0, 90)
        $path.AddArc(1, 10, 5, 5, 90, 90)
        $path.CloseFigure()
        $Graphics.DrawPath($pen, $path)
        $pen.StartCap = $pen.EndCap = 'Round'
        switch ($Symbol) {
            '▷' {
                $Graphics.DrawPolygon($pen, [Drawing.Point[]]@([Drawing.Point]::new(6,4), [Drawing.Point]::new(12,8), [Drawing.Point]::new(6,12)))
            }
            '>_' {
                $Graphics.DrawLine($pen, 4, 5, 7, 8)
                $Graphics.DrawLine($pen, 7, 8, 4, 11)
                $Graphics.DrawLine($pen, 8, 11, 12, 11)
            }
            '✓' {
                $Graphics.DrawLine($pen, 4, 8, 7, 11)
                $Graphics.DrawLine($pen, 7, 11, 12, 5)
            }
            'Ⅱ' {
                $Graphics.DrawLine($pen, 6, 5, 6, 11)
                $Graphics.DrawLine($pen, 10, 5, 10, 11)
            }
            '×' {
                $Graphics.DrawLine($pen, 5, 5, 11, 11)
                $Graphics.DrawLine($pen, 5, 11, 11, 5)
            }
            '?' {
                $Graphics.DrawArc($pen, 6, 4, 4, 4, 180, 270)
                $Graphics.DrawLine($pen, 8, 8, 8, 9)
                $Graphics.DrawLine($pen, 8, 12, 8, 12.1)
            }
            default {
                $Graphics.DrawLine($pen, 8, 4, 8, 9)
                $Graphics.DrawLine($pen, 8, 12, 8, 12.1)
            }
        }
    }
    finally { $pen.Dispose(); $path.Dispose(); $Graphics.Restore($saved) }
}

function Show-VerticalItem {
    <# 縦表示の 1 件を 3 段で描く（D-78、D-79）。上の段に状態と経過（待ちと完了は太字）。中の段にセッション名（入りきらなければ末尾を
       「…」で省略）と、右端に Claude Code か Codex かの印（D-175）、下の段にフォルダ（入りきらなければ途中を「…」で省略して最後のフォルダ名を残す。D-75）。中と下の段は太字にしない。
       行の下に区切りの線を引く。選んだ行は、一覧にフォーカスがあるときだけ Windows の強調色にする（横の一覧と同じ。
       開いたあとは選択を外すので、強調色は残らない。Clear-ListSelection）。
       マウスを乗せた行は、色の組の Hover にする（D-77） #>
    param($DrawArgs)
    $item = $DrawArgs.Item
    $g = $DrawArgs.Graphics
    $b = $DrawArgs.Bounds
    $p = $script:Palette
    # 列は一覧の幅に合わせているが、合わせ直す前に描くこともあるので、右端まで塗る
    $rect = New-Object System.Drawing.Rectangle($b.Left, $b.Top, [Math]::Max($b.Width, $lvV.ClientSize.Width - $b.Left), $b.Height)
    $entry = $script:State[[string]$item.Tag]
    $rank = Get-Rank $entry
    $kind = @('approval','done','busy','idle','idle')[$rank]
    $symbol = @('!', '✓', '▷', 'Ⅱ', '×')[$rank]
    if ($rank -eq 2 -and $entry.Status -eq 'shell') { $symbol = '>_' }
    if ($rank -eq 0 -and $entry.WaitingFor -eq 'input needed') { $symbol = '?' }
    # 待ちとエラーは、確認前後とも横表示と同じ赤系の背景とホバー色を使う（D-268）。
    $askStyle = $null
    if ($rank -eq 0) {
        $askStyle = Get-RowStyle -Palette $p -Entry $entry
        if (Test-EntrySeen $entry) { $kind = 'seenApproval' }
    }
    # 縦表示では淡い背景で状態を区別し、待機と無視は一覧の地色を残す。
    $dark = $p.Name -eq 'Dark'
    $back = switch ($kind) {
        'done'     { if ($dark) { [Drawing.Color]::FromArgb(52,45,25) } else { [Drawing.Color]::FromArgb(255,246,207) } }
        'busy' {
            if ($entry.Status -eq 'shell') {
                if ($dark) { [Drawing.Color]::FromArgb(34,45,42) } else { [Drawing.Color]::FromArgb(232,246,241) }
            }
            elseif ($dark) { [Drawing.Color]::FromArgb(23,46,31) }
            else { [Drawing.Color]::FromArgb(218,244,225) }
        }
        default { $lvV.BackColor }
    }
    if ($askStyle) { $back = ConvertTo-ThemeColor $askStyle.Back }
    $fore = $lvV.ForeColor
    $iconColor = Get-AccentColor $kind
    # 状態、セッション名、フォルダの順にコントラストを下げる。
    $nameColor = if ($p.Name -eq 'Dark') { [Drawing.Color]::FromArgb(207, 211, 218) } else { [Drawing.Color]::FromArgb(54, 59, 66) }
    $secondary = if ($p.Name -eq 'Dark') { [Drawing.Color]::FromArgb(158, 164, 173) } else { [Drawing.Color]::FromArgb(88, 94, 102) }
    if ($rank -eq 4) { $fore = $nameColor = $secondary }
    if ($item.Selected -and $lvV.Focused) {
        $back = [System.Drawing.SystemColors]::Highlight
        $fore = [System.Drawing.SystemColors]::HighlightText
        $iconColor = $nameColor = $secondary = $fore
    }
    elseif ($DrawArgs.ItemIndex -eq $script:VerticalHot) {
        # マウスを乗せても状態の色を保つ。
        if ($askStyle) {
            $back = ConvertTo-ThemeColor $askStyle.Hover
            if ($dark) { $secondary = [Drawing.Color]::FromArgb(210,205,205) }
        }
        elseif ($dark) {
            $back = [Drawing.Color]::FromArgb(($back.R + 12), ($back.G + 12), ($back.B + 12))
            $secondary = [Drawing.Color]::FromArgb(181,187,196)
        }
        else {
            # ライトの待機の地色は Windows の色。ハイコントラストの黒では引けないので、0 で止める（例外になると、行が消える）
            $back = [Drawing.Color]::FromArgb([Math]::Max(0, $back.R - 14), [Math]::Max(0, $back.G - 14), [Math]::Max(0, $back.B - 14))
        }
    }
    $brush = New-Object System.Drawing.SolidBrush($back)
    $pen = New-Object System.Drawing.Pen((ConvertTo-ThemeColor $p.RowLine))
    try {
        $g.FillRectangle($brush, $rect)
        $g.DrawLine($pen, $rect.Left, $rect.Bottom - 1, $rect.Right, $rect.Bottom - 1)
        $flags = [System.Windows.Forms.TextFormatFlags]'SingleLine, NoPrefix, VerticalCenter'
        $elapsed = ''
        $name = ''
        $folder = ''
        $agent = ''
        if ($item.SubItems.Count -gt 1) { $elapsed = $item.SubItems[1].Text }
        if ($item.SubItems.Count -gt 2) { $name = $item.SubItems[2].Text }
        if ($item.SubItems.Count -gt 3) { $folder = $item.SubItems[3].Text }
        if ($item.SubItems.Count -gt 4) { $agent = $item.SubItems[4].Text }
        $unbounded = New-Object System.Drawing.Size([int]::MaxValue, [int]::MaxValue)
        $elapsedWidth = 0
        if ($elapsed) {
            $elapsedWidth = [System.Windows.Forms.TextRenderer]::MeasureText($g, $elapsed, $item.Font, $unbounded, $flags).Width
        }
        # 中の段の右端の印（Claude か Codex。D-175、D-179 の 1）。セッション名と同じ字（太字にしない）で描く
        $agentWidth = 0
        if ($agent) {
            $agentWidth = [System.Windows.Forms.TextRenderer]::MeasureText($g, $agent, $lvV.Font, $unbounded, $flags).Width
        }
        $size = $script:VerticalLine + [int](2 * $scale)
        $margin = $script:VerticalPadding + [int](2 * $scale)
        # 文字の左余白は Get-VerticalItemLayout でも加える。文字の描画時に空く分を補うため、アイコンだけ右に 1px 寄せる。
        $inset = $size + 2 * $margin - $script:VerticalPadding
        $badgeTop = $rect.Top + [int][Math]::Floor(($rect.Height - $size) / 2)
        $badge = [Drawing.Rectangle]::new($rect.Left + $margin + 1, $badgeTop, $size, $size)
        Show-StatusBadge $g $badge $iconColor $symbol
        $layout = Get-VerticalItemLayout -Left ($rect.Left + $inset) -Top $rect.Top -Width ($rect.Width - $inset) -LineHeight $script:VerticalLine `
            -Padding $script:VerticalPadding -ElapsedWidth $elapsedWidth -Gap $script:VerticalGap -AgentWidth $agentWidth
        $toRect = { param($r) New-Object System.Drawing.Rectangle($r.Left, $r.Top, $r.Width, $r.Height) }
        [System.Windows.Forms.TextRenderer]::DrawText($g, $item.Text, $boldFont, (& $toRect $layout.Status), $fore,
            ($flags -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis))
        if ($elapsed) {
            [System.Windows.Forms.TextRenderer]::DrawText($g, $elapsed, $item.Font, (& $toRect $layout.Elapsed), $fore,
                ($flags -bor [System.Windows.Forms.TextFormatFlags]::Right))
        }
        if ($name) {
            [System.Windows.Forms.TextRenderer]::DrawText($g, $name, $lvV.Font, (& $toRect $layout.Name), $nameColor,
                ($flags -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis))
        }
        if ($agent) {
            if (-not $item.Selected -and $rank -ne 4) { $fore = Get-AccentColor $agent }
            [System.Windows.Forms.TextRenderer]::DrawText($g, $agent, $lvV.Font, (& $toRect $layout.Agent), $fore,
                ($flags -bor [System.Windows.Forms.TextFormatFlags]::Right))
        }
        if ($folder) {
            [System.Windows.Forms.TextRenderer]::DrawText($g, $folder, $lvV.Font, (& $toRect $layout.Folder), $secondary,
                ($flags -bor [System.Windows.Forms.TextFormatFlags]::PathEllipsis))
        }
    }
    finally {
        $brush.Dispose()
        $pen.Dispose()
    }
}

function Set-VerticalHot {
    <# マウスを乗せている縦の一覧の行を $Index（なければ -1）に変え、前の行と新しい行を描き直す #>
    param([int]$Index)
    if ($Index -eq $script:VerticalHot) { return }
    $old = $script:VerticalHot
    $script:VerticalHot = $Index
    foreach ($i in @($old, $Index)) {
        if ($i -lt 0 -or $i -ge $lvV.Items.Count) { continue }
        $r = $lvV.GetItemRect($i)
        $lvV.Invalidate((New-Object System.Drawing.Rectangle(0, $r.Top, $lvV.ClientSize.Width, $r.Height)))
    }
}

function Update-VerticalColumn {
    <# 縦の一覧の列を、一覧の幅（スクロールバーを除く）に合わせる。広いと、横のスクロールバーが出る #>
    $w = $lvV.ClientSize.Width
    if ($w -gt 0 -and $lvV.Columns[0].Width -ne $w) { $lvV.Columns[0].Width = $w }
}

# 縦の一覧は、行を全部 Show-VerticalItem で描く。列（SubItem）は Windows に描かせない（DrawDefault を立てない）
$lvV.Add_DrawItem({
        param($source, $e)
        try { Show-VerticalItem -DrawArgs $e }
        catch { }   # 描けなくても、andon は動き続ける
    })
$lvV.Add_DrawSubItem({ param($source, $e) })
$lvV.Add_MouseMove({
        param($source, $mouse)
        $hit = $lvV.GetItemAt($mouse.X, $mouse.Y)
        $index = -1
        if ($hit) { $index = $hit.Index }
        Set-VerticalHot -Index $index
        try { Update-HoverRow -List $lvV -Point $mouse.Location } catch { }   # 窓を出せなくても、一覧は使える
    })
$lvV.Add_MouseLeave({
        Set-VerticalHot -Index -1
        try { Clear-HoverRow } catch { }
    })
# クリック（右クリックも）したら、行の中身を出す窓を消す。ホイールで行が動いたら、乗せている行を忘れる（次にマウスを動かしたときに見直す）
$lvV.Add_MouseDown({ try { Hide-HoverTip } catch { } })
$lvV.Add_MouseWheel({ try { Clear-HoverRow } catch { } })
# 横の一覧も同じ。横の一覧は、列に入りきらない文字を「...」で切り、乗せても Windows は全体を出さない。
# 行のどの列の上でも、その行が取れる（FullRowSelect）。見出しの上は、一覧から外れたことになる
$lv.Add_MouseMove({
        param($source, $mouse)
        try { Update-HoverRow -List $lv -Point $mouse.Location } catch { }   # 窓を出せなくても、一覧は使える
    })
$lv.Add_MouseLeave({ try { Clear-HoverRow } catch { } })
$lv.Add_MouseDown({ try { Hide-HoverTip } catch { } })
$lv.Add_MouseWheel({ try { Clear-HoverRow } catch { } })
# 選んだ行は、フォーカスがあるときだけ強調色で描くので、フォーカスが変わったら描き直す
$lvV.Add_GotFocus({ $lvV.Invalidate() })
$lvV.Add_LostFocus({ $lvV.Invalidate() })
# 縦のスクロールバーが出たり消えたり、ウィンドウの大きさを変えたりしたら、列を一覧の幅に合わせる。
# 一覧が大きさを変えている途中で列の幅を変えると、一覧が横のスクロールバーを消さないので、変え終えてから合わせる
$lvV.Add_ClientSizeChanged({
        if ($lvV.IsHandleCreated) { [void]$lvV.BeginInvoke([Action] { Update-VerticalColumn }) }
        else { Update-VerticalColumn }
    })
# ウィンドウの幅を縮めるときは、一覧が縮む前に列を縮める（フォームは、子の大きさを変える前に Layout を出す）。
# 一覧が先に縮むと、合わせ直すまでの間、列の方が広くて横のスクロールバーが一瞬出る。縦のスクロールバーの有無は、今のままと見なす
$form.Add_Layout({
        # 幅が変わったら、リミットの行の並べ方と高さも、子を並べる前に決める（並べている途中で高さを変えると、行が下にはみ出す）
        $width = $form.ClientSize.Width
        if ($script:LimitStates.Count -gt 0 -and (-not $script:LimitLayout -or $script:LimitLayout.Width -ne $width)) {
            try { Update-LimitLayout -Width $width } catch { }
        }
        if (-not $lvV.Visible -or -not $lvV.IsHandleCreated) { return }
        $target = $form.ClientSize.Width - ($lvV.Width - $lvV.ClientSize.Width)
        if ($target -gt 0 -and $target -lt $lvV.Columns[0].Width) { $lvV.Columns[0].Width = $target }
    })

function Get-ActiveList {
    <# 表示している一覧（縦表示なら縦の一覧） #>
    if ($script:Vertical) { return $lvV }
    return $lv
}

function Get-SelectedEntry {
    $list = Get-ActiveList
    if ($list.SelectedItems.Count -eq 0) { return $null }
    return $script:State[[string]$list.SelectedItems[0].Tag]
}

# ---------------------------------------------------------------------------
# マウスを乗せた行の中身を出す小さな窓（Get-HoverTipText、Initialize-HoverTipType）。縦の一覧と横の一覧の両方につないでいる。
# 行の上でマウスを止めると、少し待って出す。行から外す、クリックする、ホイールを回す、ウィンドウを隠すと消す。
# 乗せたままでも、しばらくすると消す（マウスを置いたまま、ほかのウィンドウで作業することがあるため。動かせば、また出る）。
# 乗せている行は、行の番号ではなくセッションのキーで覚える（行は使い回すので、同じ番号が別のセッションを指すことがある）
# ---------------------------------------------------------------------------
$script:HoverTip = $null       # 窓。作れなければ $null のまま（何も出さずに続ける）
$script:HoverKey = $null       # マウスを乗せている行のセッションのキー。行の上になければ $null
$script:HoverPoint = $null     # 最後に見たマウスの場所（一覧の中の座標）。動いていない MouseMove を見分ける
$script:HoverCursor = $null    # 窓を出したときのカーソルの場所（画面の座標）。文字を差し替えるときも、同じ場所を基に置く
$script:HoverTipText = ''
$script:HoverHeading = ''
$script:HoverBody = ''
$script:HoverHeadingHeight = 0
# 画面の幅より長い行は折り返す（TextBoxControl は、空白のないパスも字の途中で折り返す）。& はそのまま出す
$script:HoverTipFlags = [System.Windows.Forms.TextFormatFlags]'NoPrefix, WordBreak, TextBoxControl'
$script:HoverTipPadX = [int](10 * $scale)
$script:HoverTipPadY = [int](7 * $scale)
$script:HoverShowMs = 500      # 行の上で止めてから、出すまで
$script:HoverReshowMs = 100    # 出しているときに別の行へ動かしてから、出し直すまで
$hoverShowTimer = New-Object System.Windows.Forms.Timer
$hoverHideTimer = New-Object System.Windows.Forms.Timer
$hoverHideTimer.Interval = 10000   # 出してから、乗せたままでも消すまで
try {
    Initialize-HoverTipType
    $tipWindow = New-Object AndonTipWindow
    $tipWindow.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
    $tipWindow.ShowInTaskbar = $false
    $tipWindow.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
    $tipWindow.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
    $tipWindow.Font = $form.Font
    $tipWindow.Add_Paint({
            param($source, $e)
            try {
                $r = $source.ClientRectangle
                $pen = New-Object System.Drawing.Pen((ConvertTo-ThemeColor $script:Palette.TipBorder))
                try { $e.Graphics.DrawRectangle($pen, 0, 0, $r.Width - 1, $r.Height - 1) }
                finally { $pen.Dispose() }
                $rect = New-Object System.Drawing.Rectangle($script:HoverTipPadX, $script:HoverTipPadY,
                    [Math]::Max(0, $r.Width - 2 * $script:HoverTipPadX), [Math]::Max(0, $r.Height - 2 * $script:HoverTipPadY))
                if ($script:HoverHeading) {
                    [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $script:HoverHeading, $boldFont, $rect, $script:HoverHeadingColor, $script:HoverTipFlags)
                    $rect.Y += $script:HoverHeadingHeight
                    $rect.Height = [Math]::Max(0, $rect.Height - $script:HoverHeadingHeight)
                }
                [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $script:HoverBody, $source.Font, $rect, $source.ForeColor, $script:HoverTipFlags)
            }
            catch { }   # 描けなくても、andon は動き続ける
        })
    $script:HoverTip = $tipWindow
}
catch { $script:HoverTip = $null }   # 型を組み立てられなければ、何も出さない

function Hide-HoverTip {
    <# 窓を消す。出すのを待っているなら、やめる。乗せている行は覚えたまま（同じ行の中でマウスを動かせば、また出る） #>
    $hoverShowTimer.Stop()
    $hoverHideTimer.Stop()
    if ($script:HoverTip -and $script:HoverTip.Visible) { $script:HoverTip.Visible = $false }
}

function Get-HoverKey {
    <# いま、カーソルの下にある行のキー（セッションの行か、下端のリミットの行）。andon を隠しているとき、どちらの上にもないときは $null #>
    if (-not $form.Visible) { return $null }
    $limitKey = Get-LimitKeyAt $limitPanel.PointToClient([System.Windows.Forms.Cursor]::Position)
    if ($limitKey) { return $limitKey }
    $list = Get-ActiveList
    $at = $list.PointToClient([System.Windows.Forms.Cursor]::Position)
    if (-not $list.ClientRectangle.Contains($at)) { return $null }
    $hit = $list.GetItemAt($at.X, $at.Y)
    if (-not $hit) { return $null }
    return [string]$hit.Tag
}

function Show-HoverTip {
    <# マウスを乗せている行（$script:HoverKey）の中身を、窓に出す。-Refresh なら、出している窓の文字だけを差し替える
       （一覧を書き換えたとき。経過や状態が変わる）。場所は、出したときのカーソルの場所から決める（Get-HoverTipLocation） #>
    param([switch]$Refresh)
    $w = $script:HoverTip
    if (-not $w) { return }
    if ($Refresh -and -not $w.Visible) { return }
    $text = ''
    $entry = $null
    if (([string]$script:HoverKey).StartsWith($script:LimitKeyPrefix)) {
        $limit = @($script:LimitStates | Where-Object { $script:LimitKeyPrefix + $_.Agent -ceq $script:HoverKey }) | Select-Object -First 1
        $text = Get-LimitTipText -State $limit -Now (Get-Date) -Remaining:$miRemaining.Checked
    }
    else {
        if ($script:HoverKey) { $entry = $script:State[[string]$script:HoverKey] }
        $text = Get-HoverTipText -Entry $entry -Now (Get-Date)
    }
    if (-not $text) { Hide-HoverTip; return }
    if ($Refresh -and $text -ceq $script:HoverTipText -and $script:HoverTheme -eq $script:Palette.Name) { return }
    if (-not $Refresh -or $null -eq $script:HoverCursor) { $script:HoverCursor = [System.Windows.Forms.Cursor]::Position }
    $cursor = $script:HoverCursor
    $area = [System.Windows.Forms.Screen]::FromPoint($cursor).WorkingArea
    $room = New-Object System.Drawing.Size([Math]::Max(1, $area.Width - 2 * $script:HoverTipPadX), [int]::MaxValue)
    # リミットの窓は従来どおり本文だけ。セッションは状態を見出しにして別に測る。
    $script:HoverTheme = $script:Palette.Name
    $script:HoverHeading = ''
    $script:HoverHeadingHeight = 0
    $script:HoverBody = $text
    $headingWidth = 0
    if ($entry) {
        $room.Width = [Math]::Min($room.Width, [int](420 * $scale))
        $script:HoverHeading, $script:HoverBody = $text -split "`n", 2
        $kind = @('approval','done','busy','idle','idle')[(Get-Rank $entry)]
        if (Test-EntrySeen $entry) { $kind = 'seenApproval' }
        $script:HoverHeadingColor = Get-AccentColor $kind
        $heading = [System.Windows.Forms.TextRenderer]::MeasureText($script:HoverHeading, $boldFont, $room, $script:HoverTipFlags)
        $headingWidth = $heading.Width
        $script:HoverHeadingHeight = $heading.Height + [int](4 * $scale)
    }
    $size = [System.Windows.Forms.TextRenderer]::MeasureText($script:HoverBody, $w.Font, $room, $script:HoverTipFlags)
    $width = [Math]::Min($area.Width, [Math]::Max($headingWidth, $size.Width) + 2 * $script:HoverTipPadX)
    $height = [Math]::Min($area.Height, $size.Height + $script:HoverHeadingHeight + 2 * $script:HoverTipPadY)
    $at = Get-HoverTipLocation -CursorX $cursor.X -CursorY $cursor.Y -Width $width -Height $height -Area $area `
        -Below ([int](22 * $scale)) -Above ([int](4 * $scale))
    $script:HoverTipText = $text
    $w.BackColor = ConvertTo-ThemeColor $script:Palette.Tip
    $w.ForeColor = ConvertTo-ThemeColor $script:Palette.TipText
    $w.SetBounds($at.Left, $at.Top, $width, $height)
    $w.Invalidate()
    if (-not $w.Visible) {
        $w.Visible = $true
        $hoverHideTimer.Stop()
        $hoverHideTimer.Start()
    }
    # フォーカスを取らない出し方は、重なりの順を変えない。andon が上になっていたら、窓は andon の下に隠れるので、一番上へ上げる
    $w.RaiseWithoutActivation()
}

function Set-HoverRow {
    <# マウスを乗せている行を、キー $Key の行（行の上になければ $null）に変える。出していた窓は消す。行の上なら、少し待ってから出す。
       出していたところから別の行へ動かしたときは、短く待つ（行から行へ動かすと、すぐ次の行のものに変わる） #>
    param($Key)
    $shown = [bool]($script:HoverTip -and $script:HoverTip.Visible)
    Hide-HoverTip
    $script:HoverKey = $Key
    if (-not $Key -or -not $script:HoverTip) { return }
    $hoverShowTimer.Interval = $script:HoverShowMs
    if ($shown) { $hoverShowTimer.Interval = $script:HoverReshowMs }
    $hoverShowTimer.Start()
}

function Clear-HoverRow {
    <# マウスが一覧から外れたとき、行が動いたとき（ホイール、縦と横の切り替え）、andon を隠したときに呼ぶ。
       窓を消して、乗せている行とマウスの場所を忘れる #>
    Set-HoverRow -Key $null
    $script:HoverPoint = $null
}

function Update-HoverRow {
    <# 一覧か、下端のリミットの行の上でマウスが動いたときに呼ぶ。$Point は、その中の座標 #>
    param($List, [System.Drawing.Point]$Point)
    if (-not $script:HoverTip) { return }
    # 一覧を書き換えたときなどは、マウスが動いていなくても MouseMove が来る。動いていなければ、何もしない
    if ($null -ne $script:HoverPoint -and $script:HoverPoint -eq $Point) { return }
    $script:HoverPoint = $Point
    $key = $null
    if ([object]::ReferenceEquals($List, $limitPanel)) { $key = Get-LimitKeyAt $Point }
    else {
        $hit = $List.GetItemAt($Point.X, $Point.Y)
        if ($hit) { $key = [string]$hit.Tag }
    }
    if ($key -ne $script:HoverKey) { Set-HoverRow -Key $key; return }
    # 同じ行の中で動いた。まだ出していなければ、止まるまで待ち直す。出していれば、そのまま
    if ($key -and -not $script:HoverTip.Visible) {
        $hoverShowTimer.Stop()
        $hoverShowTimer.Interval = $script:HoverShowMs
        $hoverShowTimer.Start()
    }
}

function Sync-HoverTip {
    <# 一覧を書き換えたあとに呼ぶ。窓を出しているか、出すのを待っているときだけ見る。行の並びが変わって、カーソルの下が別の行に
       なっていたら、その行に変える（行がなくなっていたら消す）。同じ行なら、文字だけ差し替える #>
    if (-not $script:HoverTip) { return }
    if (-not $script:HoverTip.Visible -and -not $hoverShowTimer.Enabled) { return }
    $key = Get-HoverKey
    if ($key -ne $script:HoverKey) { Set-HoverRow -Key $key; return }
    Show-HoverTip -Refresh
}

$hoverShowTimer.Add_Tick({
        $hoverShowTimer.Stop()
        try {
            # 待っているあいだに、カーソルの下が変わっていないかを見直す（andon を隠したときは、MouseLeave が来ないことがある）
            $key = Get-HoverKey
            if ($key -ne $script:HoverKey) { Set-HoverRow -Key $key; return }
            # マウスのボタンを押しているあいだ（スクロールバーを動かしているときなど）は出さない
            if ($key -and [System.Windows.Forms.Control]::MouseButtons -eq [System.Windows.Forms.MouseButtons]::None) { Show-HoverTip }
        }
        catch { try { Hide-HoverTip } catch { } }   # 出せなくても、andon は動き続ける
    })
$hoverHideTimer.Add_Tick({ try { Hide-HoverTip } catch { } })

# ---------------------------------------------------------------------------
# 下端のリミットの行（D-259、D-260）
# ---------------------------------------------------------------------------

function Get-LimitKeyAt {
    <# $limitPanel の中の座標 $Point にある行のキー（$script:LimitKeyPrefix と、claude か codex）。行の上でなければ $null #>
    param([System.Drawing.Point]$Point)
    if (-not $limitPanel.Visible -or -not $limitPanel.ClientRectangle.Contains($Point) -or -not $script:LimitLayout) { return $null }
    $line = [int][Math]::Floor(($Point.Y - $script:LimitPadding) / $script:LimitLine)
    foreach ($row in $script:LimitLayout.Rows) {
        if ($line -ge $row.Line -and $line -lt $row.Line + $row.Lines -and $Point.X -ge $row.X -and $Point.X -lt $row.X + $row.Width) {
            return $script:LimitKeyPrefix + $row.State.Agent
        }
    }
    return $null
}

function Update-LimitLayout {
    <# リミットの行に出す枠と、並べ方（Select-LimitLayout）を決め、行の高さを合わせて、描き直す。$Width は、行の幅（ウィンドウの中の幅）。
       取れた値、時刻、幅のどれかが変わったら呼ぶ。最小化しているあいだは幅が 0 になるので、前のままにする #>
    param([int]$Width)
    if ($script:LimitStates.Count -eq 0 -or $Width -le 0) { return }
    $unbounded = New-Object System.Drawing.Size([int]::MaxValue, [int]::MaxValue)
    $measure = { param([string]$Text) [System.Windows.Forms.TextRenderer]::MeasureText($Text, $limitPanel.Font, $unbounded, $script:LimitTextFlags).Width }
    $now = Get-Date
    $rows = @(foreach ($state in $script:LimitStates) {
            $segments = Get-LimitSegments -State $state -Now $now
            [pscustomobject]@{
                State = $state; Segments = $segments; NameWidth = (& $measure $state.Label)
                Items = @(foreach ($segment in $segments) {
                        $note = 0
                        if ($null -eq $segment.Used) { $note = & $measure $segment.Text }
                        [pscustomobject]@{ Label = (& $measure $segment.Label); Timed = $segment.Timed; Note = $note }
                    })
            }
        })
    $percent = & $measure '100%'
    $time = & $measure '00h00m'
    $layout = Select-LimitLayout -Rows $rows -Width $Width -Gap ([int](6 * $scale)) -Percent $percent -Time $time -StackLabel (& $measure 'Fable') `
        -MinBar ([int](32 * $scale)) -MaxBar ([int](90 * $scale)) -Vertical:$script:Vertical
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $layout.Rows[$i] | Add-Member -NotePropertyMembers @{ State = $rows[$i].State; Segments = $rows[$i].Segments }
    }
    $layout | Add-Member -NotePropertyMembers @{ Width = $Width; PercentWidth = $percent; TimeWidth = $time }
    $script:LimitLayout = $layout
    $height = $layout.Lines * $script:LimitLine + 2 * $script:LimitPadding
    if ($limitPanel.Height -ne $height) { $limitPanel.Height = $height }
    $limitPanel.Invalidate()
}

function Show-LimitRows {
    <# リミットの行を、Update-LimitLayout が決めた並べ方で描く。左に名前、右へ枠（枠の名前、使用率のバーと数字、灰色でリセットまでの残り時間）を並べる。
       残りの少ない枠は、待ち・完了と同じ色（赤・黄）にする。取れなくなったときと、古い値のときは、灰色にする #>
    param([System.Drawing.Graphics]$Graphics)
    $pen = New-Object System.Drawing.Pen((ConvertTo-ThemeColor $script:Palette.RowLine))
    try { $Graphics.DrawLine($pen, 0, 0, $limitPanel.Width, 0) } finally { $pen.Dispose() }
    $layout = $script:LimitLayout
    if (-not $layout) { return }
    $line = $script:LimitLine
    $barHeight = [Math]::Max(2, [int]($line / 4)) + [Math]::Max(1, [int]$scale)
    $sub = Get-AccentColor 'idle'
    $track = if ($script:Palette.Name -eq 'Dark') { [Drawing.Brushes]::DimGray } else { [Drawing.Brushes]::LightGray }
    $drawBar = {
        param($Brush, [int]$X, [int]$Y, [int]$Length)
        if ($Length -le 0) { return }
        # 短いバーでも、丸みの分だけ使用率が大きく見えないようにする。
        $diameter = [Math]::Min($Length, $barHeight)
        $path = [Drawing.Drawing2D.GraphicsPath]::new()
        try {
            $path.AddArc($X, $Y, $diameter, $barHeight, 90, 180)
            $path.AddArc(($X + $Length - $diameter), $Y, $diameter, $barHeight, 270, 180)
            $path.CloseFigure()
            $Graphics.FillPath($Brush, $path)
        }
        finally { $path.Dispose() }
    }
    $draw = {
        param($Text, [int]$X, [int]$Y, [int]$W, $Color, [switch]$Right)
        if ($W -le 0 -or -not $Text) { return }
        $flags = $script:LimitTextFlags -bor [Windows.Forms.TextFormatFlags]::EndEllipsis
        if ($Right) { $flags = $flags -bor [Windows.Forms.TextFormatFlags]::Right }
        [Windows.Forms.TextRenderer]::DrawText($Graphics, [string]$Text, $limitPanel.Font, [Drawing.Rectangle]::new($X, $Y, $W, $line), $Color, $flags)
    }
    foreach ($row in $layout.Rows) {
        $agent = Get-AccentColor $row.State.Agent
        & $draw $row.State.Label $row.NameX ($script:LimitPadding + $row.Line * $line) $row.NameWidth $agent
        for ($i = 0; $i -lt $row.Cells.Count; $i++) {
            $cell = $row.Cells[$i]
            $segment = $row.Segments[$i]
            $top = $script:LimitPadding + $cell.Line * $line
            if ($cell.Note) {
                & $draw $segment.Text $cell.X $top $cell.Note $sub
                continue
            }
            $value = [Math]::Round([Math]::Max(0.0, [Math]::Min(100.0, [double]$segment.Used)))
            if ($miRemaining.Checked) { $value = 100 - $value }
            $color = $agent
            if ($segment.Level -eq 1) { $color = Get-AccentColor 'done' }
            if ($segment.Level -eq 2) { $color = Get-AccentColor 'approval' }
            if ($row.State.Stale -or $row.State.Failures) { $color = $sub }
            & $draw $segment.Label $cell.X $top $cell.Label $limitPanel.ForeColor
            if ($cell.Bar -gt 0) {
                $y = $top + [int](($line - $barHeight) / 2)
                $brush = [Drawing.SolidBrush]::new($color)
                $saved = $Graphics.Save()
                try {
                    $Graphics.SmoothingMode = 'AntiAlias'
                    $Graphics.PixelOffsetMode = 'Half'
                    & $drawBar $track $cell.BarX $y $cell.Bar
                    & $drawBar $brush $cell.BarX $y ([int]($cell.Bar * $value / 100))
                }
                finally { $Graphics.Restore($saved); $brush.Dispose() }
            }
            & $draw "$value%" $cell.PercentX $top $layout.PercentWidth $color -Right
            if ($cell.TimeX -ge 0) { & $draw $segment.Rest $cell.TimeX $top $layout.TimeWidth $sub -Right }
        }
    }
}

function Stop-Limits {
    <# 聞いている途中のプロセスを片付ける #>
    foreach ($state in $script:LimitStates) {
        $poll = $state.Poll
        $state.Poll = $null
        Stop-LimitPoll -Poll $poll
    }
}

function Set-LimitsShown {
    <# リミットの行を出す・消す。出すのは、見つかったコマンド（claude、codex）の行だけ。出したら、次の timer で聞く #>
    param([bool]$Shown)
    Stop-Limits
    $script:LimitStates = @()
    if ($Shown) {
        if ($script:ClaudeExe) { $script:LimitStates += New-LimitState -Agent 'claude' -Label 'Claude' -Exe $script:ClaudeExe }
        $codex = Find-CodexCommand
        if ($codex) { $script:LimitStates += New-LimitState -Agent 'codex' -Label 'Codex' -Exe $codex }
    }
    $script:LimitLayout = $null
    Update-LimitLayout -Width $form.ClientSize.Width
    $limitPanel.Visible = $script:LimitStates.Count -gt 0
}

$limitPanel.Add_Paint({
        param($source, $e)
        try { Show-LimitRows -Graphics $e.Graphics } catch { }   # 描けなくても、andon は動き続ける
    })
$limitPanel.Add_SizeChanged({ $limitPanel.Invalidate() })   # 並べ方は $form の Layout で決める。ここでは描き直すだけ
$limitPanel.Add_MouseMove({
        param($source, $mouse)
        try { Update-HoverRow -List $limitPanel -Point $mouse.Location } catch { }   # 窓を出せなくても、行は見える
    })
$limitPanel.Add_MouseLeave({ try { Clear-HoverRow } catch { } })
$limitPanel.Add_MouseDown({ try { Hide-HoverTip } catch { } })

function Update-ListView {
    $now = Get-Date
    # 新しいセッションのグループを、出す前に見分ける（見分けるものがなければ、すぐ返る）。失敗しても一覧は出す（表示して通知する。D-160）
    try { [void](Update-SessionGroups -State $script:State -CodeProcessName $script:CodeProcessName) } catch { }
    $entries = @($script:State.Values | Where-Object { Test-SessionVisible $_ -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode } | Sort-Object `
            @{ Expression = { Get-Rank $_ } }, `
            @{ Expression = { if ($_.Since) { $_.Since } else { [datetime]::MinValue } } })
    Update-CodexNames -Entries $entries
    $summary = Get-ActionSummary $entries
    $approvalLabel.Text = Get-AndonText 'window.countPermission' $summary.Approval
    $doneLabel.Text = Get-AndonText 'window.countDone' $summary.Done
    $neutral = if ($script:Palette.Name -eq 'Dark') { [Drawing.Color]::White } else { [Drawing.Color]::Black }
    $approvalLabel.ForeColor = if ($summary.Approval) { Get-AccentColor 'approval' } else { $neutral }
    $doneLabel.ForeColor = if ($summary.Done) { Get-AccentColor 'done' } else { $neutral }
    $list = Get-ActiveList
    $selectedKey = $null
    if ($list.SelectedItems.Count -gt 0) { $selectedKey = $list.SelectedItems[0].Tag }
    # 並びが変わっても、一番上に見えていたセッションを一番上に保つ。行を書き換える前に覚えておき、あとで合わせる
    $topKey = $null
    $topIndex = -1
    try { if ($list.TopItem) { $topKey = [string]$list.TopItem.Tag; $topIndex = $list.TopItem.Index } } catch { }

    $rows = @(foreach ($e in $entries) {
            $elapsed = ''
            if ($e.Since) { $elapsed = Format-Elapsed ($now - $e.Since) }
            # 縦の中の段は、名前がなければフォルダの名前にする（Show-VerticalItem が描く）。
            # Claude Code か Codex かの印は、横では名前の前に付け、縦では中の段の右端に描く（5 つ目の SubItem。D-175、D-179）
            $label = Get-AgentLabel $e
            if ($script:Vertical) { $name = Get-VerticalName -Name $e.Name -Cwd $e.Cwd }
            else { $name = Get-HorizontalName -Name $e.Name -Label $label }
            $texts = @((Get-StatusLabel $e), $elapsed, $name, (Get-EntryFolder $e))
            if ($script:Vertical) { $texts += $label }
            if ($script:Vertical -and $miFolderOnly.Checked) {
                $leaf = Get-CwdLeaf $e.Cwd
                if ($leaf) {
                    $texts[3] = $leaf
                    if ($e.Remote.EnvName) { $texts[3] = "$($e.Remote.EnvName): $leaf" }
                }
            }
            # 行の色はテーマの色の組（Get-ThemePalette）から。実行中は見てほしい行ではないので、太字にしない
            $style = Get-RowStyle -Palette $script:Palette -Entry $e
            $back = [System.Drawing.Color]::Empty
            $fore = [System.Drawing.Color]::Empty
            if ($style.Back) { $back = ConvertTo-ThemeColor $style.Back }
            if ($style.Fore) { $fore = ConvertTo-ThemeColor $style.Fore }
            [pscustomobject]@{ Key = $e.Key; Texts = $texts; Back = $back; Fore = $fore; Bold = [bool]$style.Bold }
        })
    Set-ListRows -List $list -Rows $rows -SelectedKey $selectedKey -BoldFont $boldFont
    if ($script:Vertical) { Update-VerticalColumn }
    # スクロール位置を合わせる。動かすのは、並びが変わったときだけ。合わせられなくても、一覧は出す
    try {
        $top = Get-ListTopIndex -Keys @($entries | ForEach-Object { [string]$_.Key }) -TopKey $topKey -TopIndex $topIndex
        if ($list.TopItem -and $list.TopItem.Index -ne $top) { $list.TopItem = $list.Items[$top] }
    }
    catch { }
    # リミットの行の、リセットまでの残り時間も進める
    try { Update-LimitLayout -Width $form.ClientSize.Width } catch { }
    # マウスを乗せた行の中身を出しているなら、書き換えた一覧に合わせる。合わせられなくても、一覧は出す
    try { Sync-HoverTip } catch { }

    $pending = @($entries | Where-Object { Test-EntryPending $_ }).Count
    if ($pending -gt 0) { $form.Text = Get-AndonText 'window.title' $pending } else { $form.Text = 'andon' }

    # 変わったときだけ差し替える（毎回差し替えると、トレイのアイコンがちらつく）
    $icon = $script:Icons[(Get-AlertLevel $entries)]
    if (-not [object]::ReferenceEquals($tray.Icon, $icon)) {
        $tray.Icon = $icon
        if (-not $script:AppIcon) { $form.Icon = $icon }
    }
    if ($tray.Text -ne $form.Text) { $tray.Text = $form.Text }

    # デバイス表示用に、画面と同じ並びを書き出す（中身が変わったときだけ書く）。
    # オフのときは、消せずに残ったファイルがあるあいだだけ、消し直す
    if ($script:DeviceExport) { Export-AndonDeviceState -Entries $entries -Now $now }
    elseif ($script:DeviceStateLeft) { Remove-AndonDeviceState }
}

function Save-WindowSettings {
    <# ウィンドウの位置と大きさ、「常に手前」を保存する。最小化・最大化しているときは、位置と大きさを保存しない
       （最小化したウィンドウの位置は画面の外の値になる）。保存できなくても andon は動き続ける #>
    try {
        $values = [ordered]@{ TopMost = [int]$chkTop.Checked }
        if ($form.WindowState -eq [System.Windows.Forms.FormWindowState]::Normal) {
            $b = $form.Bounds
            $values['Left'] = $b.Left
            $values['Top'] = $b.Top
            $values['Width'] = $b.Width
            $values['Height'] = $b.Height
        }
        Write-AndonSettings -Key $script:SettingsKey -Values $values
    }
    catch { }
}

function Show-AndonWindow {
    $form.Show()
    if ($form.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized) {
        $form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
    }
    $form.Activate()
}

function Switch-AndonWindow {
    if ($form.Visible) { $form.Hide() } else { Show-AndonWindow }
}

function Set-AllRead {
    # 無視した行は、そのまま（戻したときに、無視していたあいだの完了が分かる）。待ち・エラーは、確認済みにする
    # 「表示しない」で隠している待ち・エラーも、そのまま（見えていないものを確認済みにしない。戻したときに赤く出す）
    foreach ($e in $script:State.Values) {
        if (Test-EntryIgnored $e) { continue }
        if ((Test-EntryAsking $e) -and (Get-EntryMode -Entry $e -LocalMode $script:LocalMode -OrcaMode $script:OrcaMode) -le 0) { continue }
        Set-EntrySeen -Entry $e
    }
    Update-ListView
}

function Update-ListLayout {
    <# 縦表示か横表示かに合わせて、表示する一覧を入れ替え、中身を入れ直す。ウィンドウの位置と大きさは変えない（D-76） #>
    $script:VerticalHot = -1
    try { Clear-HoverRow } catch { }
    $hide = $lvV
    if ($script:Vertical) { $hide = $lv }
    $hide.Visible = $false
    $hide.Items.Clear()
    (Get-ActiveList).Visible = $true
    $summaryPanel.Visible = $script:Vertical
    $script:LimitLayout = $null
    Update-ListView
}

# 新しい版の確認と、アップデートの zip の取得。claude agents --json と同じく、timer で終わったかだけを見て、待たない
$script:UpdateEnabled = Test-UpdateCheckEnabled -ScriptDir $PSScriptRoot -Disabled $NoUpdateCheck.IsPresent
$script:NextUpdateCheck = (Get-Date).AddSeconds(30)   # ログオンの直後は、ネットワークがまだつながっていないことがある
$script:CheckClient = $null
$script:CheckTask = $null
$script:Update = $null           # 見つけた新しい版（Get-UpdateInfo）
$script:UpdateAction = $null     # The key and the version that Set-UpdateAction showed last
$script:NotifiedUpdate = $null   # 通知した版。起動ごとに、同じ版は 1 回だけ知らせる
$script:DownloadClient = $null
$script:DownloadTask = $null
$script:DownloadInfo = $null

function New-UpdateClient {
    <# GitHub に問い合わせる HttpClient。30 秒で諦める。User-Agent は GitHub の API が求める #>
    param([switch]$Api)
    if (-not ('System.Net.Http.HttpClient' -as [type])) { Add-Type -AssemblyName System.Net.Http }
    # 古い Windows 10 の Windows PowerShell 5.1 は、TLS 1.2 を使わないことがある。OS に任せているとき（SystemDefault）は変えない
    $protocol = [Net.ServicePointManager]::SecurityProtocol
    if ($protocol -ne 0 -and -not ($protocol -band [Net.SecurityProtocolType]::Tls12)) {
        [Net.ServicePointManager]::SecurityProtocol = $protocol -bor [Net.SecurityProtocolType]::Tls12
    }
    $client = New-Object System.Net.Http.HttpClient
    $client.Timeout = [TimeSpan]::FromSeconds(30)
    $client.MaxResponseContentBufferSize = 16MB
    $client.DefaultRequestHeaders.UserAgent.ParseAdd("andon/$script:AndonVersion")
    if ($Api) {
        $client.DefaultRequestHeaders.Accept.ParseAdd('application/vnd.github+json')
        $client.DefaultRequestHeaders.Add('X-GitHub-Api-Version', '2022-11-28')
    }
    return $client
}

function Set-UpdateAction {
    <# アップデートを、トレイのメニューと、ウィンドウの下端のボタンに、同じ文で出す。$Enabled が偽なら、メニューは選べないようにする。
       ボタンは選べるままにする。ダークでは、選べないボタンの文字が背景に沈んで読めないため。zip を落としているあいだに押しても、
       何もしない（Request-AndonUpdate） #>
    param([string]$Key, [string]$Version, [bool]$Enabled)
    $script:UpdateAction = @($Key, $Version)
    $text = Get-AndonText $Key $Version
    $miUpdate.Text = $text
    $miUpdate.Enabled = $Enabled
    $miUpdate.Visible = $true
    $btnUpdate.Text = $text
    $btnUpdate.Visible = $true
}

function Show-UpdateAvailable {
    <# 新しい版をトレイのメニューとウィンドウの下端に出し、その版をまだ知らせていなければ通知する #>
    param($Info)
    $script:Update = $Info
    if (-not $script:DownloadTask) { Set-UpdateAction -Key 'update.menu' -Version $Info.Version -Enabled $true }
    if ($script:NotifiedUpdate -ne $Info.Version) {
        $script:NotifiedUpdate = $Info.Version
        $script:NoticeKey = $null
        $script:NoticeUpdate = $true
        $tray.ShowBalloonTip(10000, (Get-AndonText 'update.noticeTitle'),
            (Get-AndonText 'update.noticeText' $Info.Version),
            [System.Windows.Forms.ToolTipIcon]::None)
    }
}

function New-AndonDialog {
    <# 尋ねる画面と、知らせる画面を作る（出すのは Confirm-AndonAction と Show-AndonMessage）。Windows の MessageBox は、ボタンが
       andon の言語にならず、ダークの色も付かないので使わない（D-280）。$No が空なら、ボタンは 1 つ。
       初めに選んでおくボタン（Enter で押すもの）は $Yes。$DefaultNo なら $No。Esc は $No（ボタンが 1 つなら、そのボタン）。
       余白は、中身の入れ物（TableLayoutPanel）に付ける。画面（Form）の Padding は、Dock していない中身の左と上には効かず、文が端に付く #>
    param([string]$Title, [string]$Text, [string]$Yes, [string]$No = '', [switch]$DefaultNo)
    $dlg = New-Object System.Windows.Forms.Form
    try {
        $dlg.Text = $Title
        $dlg.Font = $form.Font
        $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
        $dlg.MaximizeBox = $false
        $dlg.MinimizeBox = $false
        $dlg.ShowInTaskbar = $true   # andon のウィンドウを隠していても、見失わないように
        $dlg.TopMost = $true
        $dlg.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
        $dlg.AutoSize = $true
        $dlg.AutoSizeMode = [System.Windows.Forms.AutoSizeMode]::GrowAndShrink
        if ($script:AppIcon) { $dlg.Icon = $script:AppIcon }

        $layout = New-Object System.Windows.Forms.TableLayoutPanel
        $layout.AutoSize = $true
        $layout.Margin = New-Object System.Windows.Forms.Padding(0)
        $layout.Padding = New-Object System.Windows.Forms.Padding([int](20 * $scale), [int](18 * $scale), [int](20 * $scale), [int](14 * $scale))
        $layout.ColumnCount = 1
        $label = New-Object System.Windows.Forms.Label
        $label.AutoSize = $true
        $label.UseMnemonic = $false   # a path can contain &
        $label.MaximumSize = New-Object System.Drawing.Size([int](420 * $scale), 0)
        $label.Text = $Text
        $label.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, [int](18 * $scale))
        $buttons = New-Object System.Windows.Forms.FlowLayoutPanel
        $buttons.AutoSize = $true
        $buttons.FlowDirection = [System.Windows.Forms.FlowDirection]::RightToLeft
        $buttons.Dock = [System.Windows.Forms.DockStyle]::Fill
        $buttons.Margin = New-Object System.Windows.Forms.Padding(0)
        $yesButton = New-Object System.Windows.Forms.Button
        $yesButton.Text = $Yes
        $yesButton.AutoSize = $true
        $yesButton.Margin = New-Object System.Windows.Forms.Padding(0)
        $yesButton.DialogResult = [System.Windows.Forms.DialogResult]::Yes
        $noButton = $null
        if ($No) {
            $noButton = New-Object System.Windows.Forms.Button
            $noButton.Text = $No
            $noButton.AutoSize = $true
            $noButton.Margin = New-Object System.Windows.Forms.Padding([int](8 * $scale), 0, 0, 0)
            $noButton.DialogResult = [System.Windows.Forms.DialogResult]::No
        }
        $all = @(@($noButton, $yesButton) | Where-Object { $_ })
        $buttons.Controls.AddRange($all)   # 右から並ぶので、$Yes が左、$No が右
        $layout.Controls.Add($label)
        $layout.Controls.Add($buttons)
        $dlg.Controls.Add($layout)
        $default = $yesButton
        if ($DefaultNo -and $noButton) { $default = $noButton }
        $dlg.AcceptButton = $default
        $dlg.CancelButton = $all[0]
        $dlg.ActiveControl = $default   # Enter presses the button that has the focus, which is the first one in the tab order otherwise
        Set-DialogTheme -Dialog $dlg -Buttons $all
        $dlg.Add_Shown({ param($source) $source.Activate() })   # 通知から開いたときも、前面に出して操作できるように
        return $dlg
    }
    catch { $dlg.Dispose(); throw }
}

function Confirm-AndonAction {
    <# 尋ねる画面を出し、$Yes を選んだら $true を返す。Esc と × は $false #>
    param([string]$Text, [string]$Title = 'andon', [string]$Yes = (Get-AndonText 'dialog.yes'), [string]$No = (Get-AndonText 'dialog.no'), [switch]$DefaultNo)
    $dlg = New-AndonDialog -Title $Title -Text $Text -Yes $Yes -No $No -DefaultNo:$DefaultNo
    try { return ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::Yes) }
    finally { $dlg.Dispose() }
}

function Show-AndonMessage {
    <# 知らせる画面を出し、閉じるまで待つ #>
    param([string]$Text, [string]$Title = 'andon')
    $dlg = New-AndonDialog -Title $Title -Text $Text -Yes (Get-AndonText 'dialog.ok')
    try { [void]$dlg.ShowDialog() }
    finally { $dlg.Dispose() }
}

function Confirm-AndonUpdate {
    <# 新しい版にアップデートするかを尋ねる。「アップデートする」なら $true。Enter で「アップデートする」、Esc で「しない」 #>
    param($Info)
    return Confirm-AndonAction -Title (Get-AndonText 'update.title') -Text (Get-UpdatePrompt -Version $Info.Version -CurrentVersion $script:AndonVersion) `
        -Yes (Get-AndonText 'update.yes') -No (Get-AndonText 'update.no')
}

$script:Confirming = $false
function Request-AndonUpdate {
    <# 通知のクリックと、トレイとウィンドウの下端の「アップデート」。アップデートするかを尋ね、「アップデートする」なら zip を落とし始める。
       尋ねている間は、もう 1 つの画面を出さない（トレイのメニューは、画面を出している間も開ける） #>
    if (-not $script:Update -or $script:DownloadTask -or $script:Confirming) { return }
    $script:Confirming = $true
    try {
        if (Confirm-AndonUpdate -Info $script:Update) { Start-AndonUpdate }
    }
    finally { $script:Confirming = $false }
}

function Start-AndonUpdate {
    <# 新しい版の zip を落とし始める。続きは Complete-AndonUpdate #>
    if (-not $script:Update -or $script:DownloadTask) { return }
    $info = $script:Update
    Set-UpdateAction -Key 'update.preparing' -Version $info.Version -Enabled $false
    try {
        $script:DownloadInfo = $info
        $script:DownloadClient = New-UpdateClient
        $script:DownloadTask = $script:DownloadClient.GetByteArrayAsync($info.ZipUrl)
    }
    catch {
        if ($script:DownloadClient) { $script:DownloadClient.Dispose(); $script:DownloadClient = $null }
        $script:DownloadTask = $null
        Show-UpdateFailure -Info $info -Message $_.Exception.Message
    }
}

function Show-UpdateFailure {
    param($Info, [string]$Message)
    Set-UpdateAction -Key 'update.menu' -Version $Info.Version -Enabled $true
    $script:NoticeKey = $null
    $script:NoticeUpdate = $false
    $tray.ShowBalloonTip(10000, (Get-AndonText 'update.failed'), $Message, [System.Windows.Forms.ToolTipIcon]::Warning)
}

function Complete-AndonUpdate {
    <# 落とした zip を確かめて展開し、新しい版の install.ps1 を見えるコンソールで起動して、andon は終わる。
       install.ps1 は、andon が終わる（mutex が消える）のを待ってからファイルを置き換え、andon を起動し直す #>
    $task = $script:DownloadTask
    $info = $script:DownloadInfo
    $script:DownloadTask = $null
    try {
        if ($task.Status -ne [System.Threading.Tasks.TaskStatus]::RanToCompletion) {
            $reason = Get-AndonText 'update.downloadFailed'
            if ($task.Exception) { $reason += ': ' + $task.Exception.GetBaseException().Message }
            throw $reason
        }
        $work = New-UpdateWorkDir -Version $info.Version
        $installer = Expand-UpdatePackage -Bytes $task.Result -Sha256 $info.Sha256 -WorkDir $work
        $command = Get-UpdateCommand -InstallScript $installer
        # Start-Process は新しいコンソールを開く（andon のコンソールは --headless で見えない）。
        # 7 のモジュールのパスを 5.1 に引き継がない（install.ps1 の Start-Andon と同じ理由）
        $saved = $env:PSModulePath
        try {
            $env:PSModulePath = $null
            Start-Process -FilePath $command.FilePath -ArgumentList $command.Arguments -WorkingDirectory $env:USERPROFILE
        }
        finally { $env:PSModulePath = $saved }
    }
    catch {
        Show-UpdateFailure -Info $info -Message $_.Exception.Message
        return
    }
    finally {
        if ($script:DownloadClient) { $script:DownloadClient.Dispose(); $script:DownloadClient = $null }
    }
    $script:Exiting = $true
    $form.Close()
}

function Update-UpdateCheck {
    <# timer から呼ぶ。アップデートの zip を落とし終えていれば続きを行い、新しい版の確認を始めるか、終わったかを見る。
       確認できなければ 1 時間後に、確認できれば 1 日後にもう一度確かめる。確認の失敗は知らせない #>
    param([datetime]$Now)
    if ($script:DownloadTask -and $script:DownloadTask.IsCompleted) { Complete-AndonUpdate; return }
    if ($script:CheckTask) {
        if (-not $script:CheckTask.IsCompleted) { return }   # 30 秒で HttpClient が諦める
        $task = $script:CheckTask
        $script:CheckTask = $null
        try {
            if ($task.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion) {
                $info = Get-UpdateInfo -Release (ConvertFrom-Json -InputObject $task.Result) -CurrentVersion $script:AndonVersion
                $script:NextUpdateCheck = $Now.AddDays(1)
                if ($info) { Show-UpdateAvailable -Info $info }
            }
        }
        finally {
            $script:CheckClient.Dispose()
            $script:CheckClient = $null
        }
        return
    }
    if ($Now -lt $script:NextUpdateCheck) { return }
    # 始められなかったときに、tick のたびに試さないよう、先に次の時刻を決める
    $script:NextUpdateCheck = $Now.AddHours(1)
    $client = New-UpdateClient -Api
    try { $script:CheckTask = $client.GetStringAsync("https://api.github.com/repos/$script:AndonRepository/releases/latest") }
    catch { $client.Dispose(); throw }
    $script:CheckClient = $client
}

function Clear-ListSelection {
    <# 一覧の行の選択を外す。選んだ行は、一覧にフォーカスがあるあいだ Windows の強調色（青）になり、行の状態の色が見えない。
       開いたあとも andon にフォーカスが残ることがある（前面に出すウィンドウがないときなど）ので、行に対する操作を終えたら外す #>
    try { (Get-ActiveList).SelectedItems.Clear() } catch { }
}

# 行をクリックしたら（Activation = OneClick）、そのセッションを開く。横と縦の一覧で同じ。
# 開いたら、行の選択を外す（Clear-ListSelection）
$onItemActivate = {
    $e = Get-SelectedEntry
    if ($e) { Invoke-OpenSession -Entry $e; Clear-ListSelection; Update-ListView }
}
$lv.Add_ItemActivate($onItemActivate)
$lvV.Add_ItemActivate($onItemActivate)
$miOpen.Add_Click({
        $e = Get-SelectedEntry
        if ($e) { Invoke-OpenSession -Entry $e; Clear-ListSelection; Update-ListView }
    })
$miRead.Add_Click({
        $e = Get-SelectedEntry
        if ($e) { Set-EntrySeen -Entry $e; Clear-ListSelection; Update-ListView }
    })
# 「無視する」は、どの行でも選べる。無視した行ではチェックが付き、もう一度選ぶと戻る
$miIgnore.Add_Click({
        $e = Get-SelectedEntry
        if ($e) { Set-EntryIgnored -Entry $e -On (-not (Test-EntryIgnored $e)); Update-Flash }
        Clear-ListSelection
        Update-ListView
    })
# 「待機として出す」は、裏のシェルだけが動いている（shell の）セッションでだけ選べる。チェックは、今そのセッションに当たっているもの
$menu.Add_Opening({
        $e = Get-SelectedEntry
        $miIgnore.Enabled = $null -ne $e
        $miIgnore.Checked = $null -ne $e -and (Test-EntryIgnored $e)
        $isShell = $null -ne $e -and $e.Status -eq 'shell'
        $miShellIdle.Enabled = $isShell
        $miShellIdle.Checked = $isShell -and (Get-ShellIdleChoice -Entry $e -AutoIdle $script:ServerIdle)
    })
$miShellIdle.Add_Click({
        $e = Get-SelectedEntry
        if ($e -and $e.Status -eq 'shell') {
            # そのセッションが終わるまで覚える（PID を使い回した新しいセッションには引き継がない。New-StateEntry）
            $e.ShellOverride = -not (Get-ShellIdleChoice -Entry $e -AutoIdle $script:ServerIdle)
            Update-ShellIdle -Entries @($script:State.Values) -AutoIdle $script:ServerIdle
        }
        Clear-ListSelection
        Update-ListView
    })
$btnRead.Add_Click({ Set-AllRead })
$chkTop.Add_CheckedChanged({
        $form.TopMost = $chkTop.Checked
        Save-WindowSettings
    })
# 動かし終えたとき、大きさを変え終えたときに保存する（終了するときだけだと、プロセスを止められたときに覚えたものがなくなる）
$form.Add_ResizeEnd({ Save-WindowSettings })

$tray.Add_MouseClick({
        param($source, $mouse)
        if ($mouse.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Switch-AndonWindow }
    })
$tray.Add_BalloonTipClicked({
        if ($script:NoticeUpdate) {
            # 新しい版の知らせは、トレイの「アップデート」と同じく、アップデートするかを尋ねる
            Request-AndonUpdate
            return
        }
        $e = $script:State[[string]$script:NoticeKey]
        if ($e) { Invoke-OpenSession -Entry $e; Update-ListView }
    })
$miUpdate.Add_Click({ Request-AndonUpdate })
$btnUpdate.Add_Click({ Request-AndonUpdate })
$miShow.Add_Click({ Show-AndonWindow })
$miTrayRead.Add_Click({ Set-AllRead })
# メニューを開くたびに読み直す。タスク マネージャーで無効にしたり、ショートカットを手で消したりしても、次に開いたときに表す
$trayMenu.Add_Opening({
        $available = $false
        $checked = $false
        try {
            $l = $script:LogonLayout
            $available = Test-LogonStartupAvailable -ScriptDir $script:ScriptDir -InstallDir $l.InstallDir -StartMenu $l.StartMenu
            if ($available) { $checked = Get-LogonStartup -Startup $l.Startup -ApprovedKey $l.ApprovedKey }
        }
        catch { $available = $false }   # 調べられなければ出さない
        $miLogon.Visible = $available
        $miLogon.Checked = $checked
        # Codex の hooks は、hooks.json に andon の hook があるかを、そのまま設定として使う（手で消しても、次に開いたときに表す）
        $miRepair.Visible = $false
        $miCodex.Visible = $script:CodexHookLoaded
        if ($script:CodexHookLoaded) {
            $codexUsed = $false
            $codexOn = $false
            try {
                $codexUsed = Test-Path -LiteralPath (Get-AndonCodexHome) -PathType Container
                if ($codexUsed) {
                    $json = Read-AndonCodexHooksFile -Path (Get-CodexHooksPath)
                    $codexOn = Test-AndonCodexHooks $json
                    if ($codexOn) {
                        $missing = @(Get-MissingCodexHooks $json)
                        $miRepair.Visible = $missing.Count -gt 0
                        $miRepair.Text = Get-AndonText 'menu.codexRepair' $missing.Count
                    }
                }
            }
            catch { $codexUsed = $false }
            $miCodex.Enabled = $codexUsed
            $miCodex.Checked = $codexOn
        }
        # 圧縮の hook も、settings.json に andon の hook があるかを、そのまま設定として使う
        if ($script:ClaudeHookLoaded) {
            $compactOn = $false
            try { $compactOn = Test-AndonClaudeHooks (Read-AndonClaudeSettingsFile -Path (Get-ClaudeSettingsPath)) }
            catch { $compactOn = $false }
            $miCompact.Checked = $compactOn
        }
        $miLimits.Checked = $script:LimitsShown
        $miLimits.Enabled = $script:LimitsShown -or [bool]$script:ClaudeExe -or [bool](Find-CodexCommand)
        foreach ($mi in $miThemeItems) { $mi.Checked = ([string]$mi.Tag -eq $script:ThemeChoice) }
        foreach ($mi in $miLanguageItems) { $mi.Checked = ([string]$mi.Tag -eq $script:LanguageChoice) }
        $miHorizontal.Checked = -not $script:Vertical
        $miFolderOnly.Enabled = $script:Vertical
        $miRemaining.Enabled = $script:LimitsShown
        $miServerIdle.Checked = $script:ServerIdle
        $miDevice.Checked = $script:DeviceExport
        $miServerIdle.Enabled = $script:ShellProbeReady   # 見分けに使う型を作れなければ、選べない
        $orcaRunning = $false
        try { $orcaRunning = @(Get-OrcaWindowList).Count -gt 0 } catch { $orcaRunning = $false }
        foreach ($mi in $miLocalSessions.DropDownItems) { $mi.Checked = ($mi.Tag.Mode -eq $script:LocalMode) }
        foreach ($mi in $miOrcaSessions.DropDownItems) { $mi.Checked = ($mi.Tag.Mode -eq $script:OrcaMode) }
        $miOrcaSessions.Visible = $orcaRunning -or $script:OrcaMode -ne $script:ModeShow
        $miOrcaRemote.Visible = $orcaRunning -or @($script:OrcaRemoteIds).Count -gt 0
        $miOrcaRemote.Checked = @($script:OrcaRemoteIds).Count -gt 0
        # Orca のセッションを「表示しない」にしているあいだは、リモートを読まないので、選べないようにする（D-161 の 6）
        $miOrcaRemote.Enabled = $script:OrcaMode -ne $script:ModeHide
    })
# 「Orca のリモートを出す」を開いたら、ペアリング先の一覧を取って並べる。選んでいるのに一覧にないものも、外せるように出す
$miOrcaRemote.Add_DropDownOpening({
        $miOrcaRemote.DropDownItems.Clear()
        $envs = $null
        try { $envs = Get-OrcaEnvironments } catch { $envs = $null }
        $shown = @{}
        $rows = @()
        foreach ($e in @($envs)) { if ($e) { $rows += [pscustomobject]@{ Id = $e.Id; Name = $e.Name; Text = $e.Name }; $shown[$e.Id] = $true } }
        foreach ($id in @($script:OrcaRemoteIds)) {
            if (-not $shown.ContainsKey($id)) { $rows += [pscustomobject]@{ Id = $id; Name = ''; Text = (Get-AndonText 'orca.notFound' $id) } }
        }
        if ($rows.Count -eq 0) {
            $text = Get-AndonText 'orca.noServers'
            if ($null -eq $envs) { $text = Get-AndonText 'orca.listFailed' }
            $none = $miOrcaRemote.DropDownItems.Add($text)
            $none.Enabled = $false
            return
        }
        foreach ($row in $rows) {
            $mi = New-Object System.Windows.Forms.ToolStripMenuItem(([string]$row.Text).Replace('&', '&&'))
            $mi.Tag = $row
            $mi.Checked = @($script:OrcaRemoteIds) -ccontains $row.Id
            $mi.Add_Click({
                    param($source)
                    $row = $source.Tag
                    $select = -not $source.Checked
                    if ($select) {
                        if (-not (Confirm-AndonAction -Text (Get-AndonText 'orca.ask' $row.Name) -DefaultNo)) { return }
                    }
                    try { Set-OrcaRemoteSelected -EnvId $row.Id -EnvName $row.Name -Selected $select } catch { }
                })
            [void]$miOrcaRemote.DropDownItems.Add($mi)
        }
    })
# テーマを選んだら、覚えて塗り直す
foreach ($mi in $miThemeItems) {
    $mi.Add_Click({
            param($source)
            $script:ThemeChoice = [string]$source.Tag
            try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ Theme = [array]::IndexOf($script:ThemeChoices, $script:ThemeChoice) }) }
            catch { }   # 覚えられなくても、今の andon の色は変える
            Update-AndonTheme
        })
}

function Update-AndonLanguage {
    <# Decides the language again after the user's choice changed, and writes every text again if it is different #>
    $language = Resolve-AndonLanguage -Choice $script:LanguageChoice -WindowsLanguage $script:WindowsLanguage
    if ($language -ceq $script:AndonLanguage) { return }
    $script:AndonLanguage = $language
    foreach ($t in $script:TextTargets) { $t.Target.Text = Get-AndonText $t.Key }
    Update-ActionWidths
    $lv.Columns[0].Width = [int]((Get-StatusColumnWidth) * $scale)
    if ($script:StatusLine) { $lblStatus.Text = Get-AndonText $script:StatusLine[0] $script:StatusLine[1] }
    if ($script:UpdateAction) { Set-UpdateAction -Key $script:UpdateAction[0] -Version $script:UpdateAction[1] -Enabled $miUpdate.Enabled }
    Update-LimitTitles $script:LimitStates
    try { Hide-HoverTip } catch { }
    Update-ListView   # also the window title, the limits and the external device
}
foreach ($mi in $miLanguageItems) {
    $mi.Add_Click({
            param($source)
            $script:LanguageChoice = [string]$source.Tag
            try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ Language = [array]::IndexOf($script:AndonLanguageChoices, $script:LanguageChoice) }) }
            catch { }   # the current andon changes its language even if the choice cannot be saved
            Update-AndonLanguage
        })
}
# 「dev サーバーは待機として出す」を切り替えたら、覚えて一覧を作り直す（行の右クリックで選んだセッションは、そのまま）
$miServerIdle.Add_Click({
        $script:ServerIdle = -not $script:ServerIdle
        try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ ServerIdle = [int]$script:ServerIdle }) }
        catch { }   # 覚えられなくても、今の andon の表示は変える
        Update-ShellIdle -Entries @($script:State.Values) -AutoIdle $script:ServerIdle
        Update-ListView
    })
# 「外部デバイスに表示する」を切り替えたら、覚えて、オンなら状態をすぐ書き出してブリッジを起動し、オフなら消してブリッジを止める
$miDevice.Add_Click({
        $script:DeviceExport = -not $script:DeviceExport
        try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ DeviceExport = [int]$script:DeviceExport }) }
        catch { }   # 覚えられなくても、今の andon の表示は変える
        if ($script:DeviceExport) { Update-ListView } else { Remove-AndonDeviceState }
        try { Sync-DeviceBridge } catch { }
    })
$miFolderOnly.Add_Click({ Update-ListView })
$miRemaining.Add_Click({ Update-LimitLayout -Width $form.ClientSize.Width })
# 縦表示と横並びを切り替えたら、覚えて一覧を入れ替える
$miHorizontal.Add_Click({
        $script:Vertical = -not $script:Vertical
        try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ Vertical = [int]$script:Vertical }) }
        catch { }   # 覚えられなくても、今の andon の表示は変える
        Update-ListLayout
    })
# グループの扱いを選んだら、覚えて一覧を作り直す。通知は次の知らせから効く。
# 「表示しない」にしたら、そのグループのセッションの点滅も止める。「表示しない」から戻したら、隠していたあいだの完了は既読にする（D-161 の 4、5）
function Set-GroupMode {
    param([string]$Group, [int]$Mode)
    $prev = $script:LocalMode
    $name = 'LocalSessions'
    if ($Group -eq 'orca') { $prev = $script:OrcaMode; $name = 'OrcaSessions' }
    if ($prev -eq $Mode) { return }
    if ($Group -eq 'orca') { $script:OrcaMode = $Mode } else { $script:LocalMode = $Mode }
    try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ $name = $Mode }) }
    catch { }   # 覚えられなくても、今の andon の扱いは変える
    if ($prev -eq $script:ModeHide) { [void](Clear-GroupUnread -Entries @($script:State.Values) -Group $Group) }
    Update-Flash
    Update-ListView
}
foreach ($mi in @($miLocalSessions.DropDownItems) + @($miOrcaSessions.DropDownItems)) {
    $mi.Add_Click({
            param($source)
            Set-GroupMode -Group ([string]$source.Tag.Group) -Mode ([int]$source.Tag.Mode)
        })
}
$miLogon.Add_Click({
        $l = $script:LogonLayout
        $enable = -not $miLogon.Checked
        try { Set-LogonStartup -Enabled $enable -StartMenu $l.StartMenu -Startup $l.Startup -ApprovedKey $l.ApprovedKey }
        catch {
            $what = Get-AndonText 'notice.logonOffFailed'
            if ($enable) { $what = Get-AndonText 'notice.logonOnFailed' }
            $script:NoticeKey = $null   # この通知のクリックでは、何も開かない
            $script:NoticeUpdate = $false
            $tray.ShowBalloonTip(10000, $what, $_.Exception.Message, [System.Windows.Forms.ToolTipIcon]::Warning)
        }
    })
$miDaemon.Add_Click({
        $enabled = -not $script:UseDaemon
        if ($enabled) {
            if (-not (Confirm-AndonAction -Text (Get-AndonText 'codex.daemonAsk') -DefaultNo)) { return }
        }
        try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ UseDaemon = [int]$enabled }) }
        catch {
            Show-AndonMessage -Text (Get-AndonText 'codex.daemonSaveFailed')
            return
        }
        $script:UseDaemon = $enabled
        $miDaemon.Checked = $enabled
        $script:NextDaemonTry = [datetime]::MinValue
        if (-not $enabled) { Disconnect-CodexDaemon; Update-ListView }
    })
# リミットを出すかを切り替えたら、覚えて、下端の行を出す・消す。出す前に、何を動かし、どこへ通信するかを示して確かめる
$miLimits.Add_Click({
        $enabled = -not $script:LimitsShown
        if ($enabled) {
            if (-not (Confirm-AndonAction -Text (Get-AndonText 'limit.ask'))) { return }
        }
        $script:LimitsShown = $enabled
        try { Write-AndonSettings -Key $script:SettingsKey -Values ([ordered]@{ Limits = [int]$enabled }) }
        catch { }   # 覚えられなくても、今の andon の表示は変える
        try { Set-LimitsShown $enabled } catch { }
    })
$miDiagnostics.Add_Click({
        $count = @($script:State.Keys | Where-Object { Test-CodexKey $_ }).Count
        $report = Get-CodexDiagnostics -Path (Get-CodexHooksPath) -Dir $script:CodexStateDir -Count $count
        $phase = 'codex.daemonOff'
        if ($script:UseDaemon) {
            $phase = 'codex.daemonNone'
            if ($script:DaemonConnection) {
                $phase = if ($script:DaemonConnection.Client.Ready) { 'codex.daemonReady' } else { 'codex.daemonConnecting' }
            }
        }
        Show-AndonMessage -Text ($report + "`n" + (Get-AndonText 'codex.checkDaemon' (Get-AndonText $phase))) -Title (Get-AndonText 'codex.checkTitle')
    })
$miRepair.Add_Click({
        try { Set-CodexHooksEnabled -Enabled $true -MissingOnly }
        catch { Show-AndonMessage -Text (Get-AndonText 'codex.repairFailed') }
    })
$miCodex.Add_Click({
        $enable = -not $miCodex.Checked
        try { Set-CodexHooksEnabled -Enabled $enable }
        catch {
            $what = Get-AndonText 'notice.codexRemoveFailed'
            if ($enable) { $what = Get-AndonText 'notice.codexAddFailed' }
            $script:NoticeKey = $null   # この通知のクリックでは、何も開かない
            $script:NoticeUpdate = $false
            $tray.ShowBalloonTip(10000, $what, $_.Exception.Message, [System.Windows.Forms.ToolTipIcon]::Warning)
        }
    })
$miCompact.Add_Click({
        $enable = -not $miCompact.Checked
        try { Set-ClaudeCompactHookEnabled -Enabled $enable }
        catch {
            $what = Get-AndonText 'notice.claudeRemoveFailed'
            if ($enable) { $what = Get-AndonText 'notice.claudeAddFailed' }
            $script:NoticeKey = $null   # この通知のクリックでは、何も開かない
            $script:NoticeUpdate = $false
            $tray.ShowBalloonTip(10000, $what, $_.Exception.Message, [System.Windows.Forms.ToolTipIcon]::Warning)
        }
    })
$miExit.Add_Click({
        $script:Exiting = $true
        $form.Close()
    })
# 最小化したらトレイに隠す（タスクバーに出していないので、最小化したウィンドウが画面の隅に残ってしまう）
$form.Add_Resize({
        if ($form.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized) { $form.Hide() }
    })
# 隠したら、縦の一覧でマウスを乗せている行を忘れ、行の中身を出す窓も消す（隠すときは、MouseLeave が来ないことがある）
$form.Add_VisibleChanged({
        if (-not $form.Visible) {
            $script:VerticalHot = -1
            try { Clear-HoverRow } catch { }
        }
    })
# × や Alt+F4（SC_CLOSE）では終わらずにトレイに隠れる。終了はトレイのメニューから。
# ログオフや、ほかのプログラムが WM_CLOSE で閉じる（taskkill など）ときは UserClosing にならないので、そのまま終わる
$form.Add_FormClosing({
        param($source, $closing)
        if ($closing.CloseReason -eq [System.Windows.Forms.CloseReason]::UserClosing -and -not $script:Exiting) {
            $closing.Cancel = $true
            $form.Hide()
            return
        }
        Save-WindowSettings   # 終わる前に保存する
        Remove-AndonDeviceState   # デバイス表示に古い状態が残らないよう、書き出した状態を消す
    })

$script:PollTask = $null
$script:PollProc = $null
$script:PollStartTime = $null
$script:LastSignature = $null
$script:NextPoll = Get-Date
$script:NextRender = Get-Date

# Orca の CLI を待つ timer（Start-OrcaTabSwitch で動かし、終わったら止める）。タブがすぐ切り替わるよう、状態を見る timer より短くする
$script:OrcaTimer = New-Object System.Windows.Forms.Timer
$script:OrcaTimer.Interval = 100
$script:OrcaTimer.Add_Tick({
        try { Update-OrcaTabSwitch -Now (Get-Date) }
        catch {
            Stop-OrcaTabSwitch
            $script:OrcaTimer.Stop()
        }
    })

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = $ScanMs
$timer.Add_Tick({
        # install.ps1 の合図。トレイの「終了」と同じく終わる
        if ($script:ExitEvent -and $script:ExitEvent.WaitOne(0)) {
            $script:Exiting = $true
            $form.Close()
            return
        }
        # 下の claude agents --json の処理は途中で return するので、その前に行う。失敗しても状態の表示は続ける
        if ($script:UpdateEnabled) {
            try { Update-UpdateCheck -Now (Get-Date) } catch { }
            if ($script:Exiting) { return }   # 新しい版の install.ps1 を起動して、終わるところ
        }
        # 外部デバイスへの表示のブリッジ。落ちていたら起動し直す。失敗しても状態の表示は続ける
        try { Sync-DeviceBridge } catch { }
        # 「Windows に合わせる」なら、Windows のアプリ モードが変わったかを 2 秒ごとに見る。失敗しても状態の表示は続ける
        if ($script:ThemeChoice -eq 'System' -and (Get-Date) -ge $script:NextThemeCheck) {
            $script:NextThemeCheck = (Get-Date).AddSeconds(2)
            try { Update-AndonTheme } catch { }
        }
        try {
            $now = Get-Date
            Update-Flash
            # 自分でウィンドウを前面に出して見たセッションを、確認済みにする。失敗しても状態の表示は続ける
            try { if (Update-SeenByForeground -Now $now) { Update-ListView } } catch { }
            # Codex のセッション。下の claude agents --json の処理は途中で return するので、その前に行う。
            # 失敗しても、Claude のセッションの表示は続ける（次の回に読み直す）
            try {
                $codex = Update-Codex -Now $now
                if ($codex.Changed) {
                    Update-ListView
                    $script:NextRender = $now.AddSeconds(5)
                }
                if ($codex.Alert) { Invoke-Alert -Now $now }
            }
            catch { $script:CodexSignature = $null }
            try {
                $daemon = Update-CodexDaemon $now
                if ($daemon.Changed) { Update-ListView }
                if ($daemon.Alert) { Invoke-Alert -Now $now }
            }
            catch {
                Disconnect-CodexDaemon
                $script:NextDaemonTry = $now.AddSeconds(30)
            }
            # 預かった許可要求のうち、デーモンに確かめられなかったもの。上で失敗しても、知らせ損ねない（D-244）
            try {
                if (Resolve-CodexHolds $now) {
                    Update-ListView
                    Invoke-Alert -Now $now
                }
            }
            catch { }
            # Orca のリモートのセッション。失敗しても、ほかのセッションの表示は続ける
            try {
                $remote = Update-OrcaRemote -Now $now
                if ($remote.Changed) {
                    Update-ListView
                    $script:NextRender = $now.AddSeconds(5)
                }
                if ($remote.Alert) { Invoke-Alert -Now $now }
            }
            catch { try { Stop-OrcaRemotePoll } catch { } }
            # リミット。隠しているあいだは聞かず、出したときに聞く。失敗しても、一覧の表示は続ける
            foreach ($limit in $script:LimitStates) {
                try {
                    $changed = Update-LimitState -State $limit -Now $now -Wanted $form.Visible -Start {
                        param($State)
                        Start-LimitPoll -Agent $State.Agent -Exe $State.Exe -Now (Get-Date) -Version $script:AndonVersion
                    }
                    if ($changed) { Update-LimitLayout -Width $form.ClientSize.Width }
                }
                catch { }
            }
            if ($script:PollTask) {
                if (-not $script:PollTask.IsCompleted) {
                    if (($now - $script:PollStarted).TotalSeconds -gt 30) {
                        try { Stop-ProcessTree -Id $script:PollProc.Id -StartTime $script:PollStartTime } catch { }
                        $script:PollProc.Dispose()
                        $script:PollProc = $null
                        $script:PollTask = $null
                        $script:NextPoll = $now.AddSeconds(5)
                        Set-StatusLine 'window.claudeSilent'
                    }
                    return
                }
                $json = $script:PollTask.Result
                $script:PollTask = $null
                $script:PollProc.Dispose()
                $script:PollProc = $null
                # 会話の圧縮の記録（andon の hook が書いたもの）。読めなければ、ないものとして続ける
                $compactions = $null
                if ($script:ClaudeStateDir) {
                    try { $compactions = Read-AndonClaudeCompactions -Dir $script:ClaudeStateDir -Now $now } catch { $compactions = $null }
                }
                $alert = Update-SessionState -Sessions (Select-ForeignSession (ConvertFrom-SessionJson $json) $script:LimitSessionIds) -Now $now -SessionsDir $script:SessionsDir -Compactions $compactions
                foreach ($e in $script:State.Values) {
                    # 起動引数は変わらないので、新しいセッションだけ 1 回見る。取れなければ普通のセッションとして扱う
                    if ($null -eq $e.Sdk) { $e.Sdk = Test-SdkCommandLine (Get-ProcessCommandLine -Id $e.Key) }
                }
                # 裏のシェルだけが動いているセッションに dev サーバーがあるかを見て、確認したあと待機として出すかを決める（D-171、D-172）。
                # 見分けられなくても、一覧は続ける
                if ($script:ShellProbeReady) {
                    try {
                        Update-ServerShells -Entries @($script:State.Values) -GetProcesses { [AndonShellProbe]::GetProcesses() } `
                            -GetListening { [AndonShellProbe]::GetListeningProcessIds() }
                    }
                    catch { }
                }
                Update-ShellIdle -Entries @($script:State.Values) -AutoIdle $script:ServerIdle
                Update-ListView
                $script:NextRender = $now.AddSeconds(5)
                Set-StatusLine 'window.refreshed' $now.ToString('HH:mm:ss')
                if ($alert) { Invoke-Alert -Now $now }
                $script:NextPoll = $now.AddSeconds($FallbackSec)
                return
            }

            $sig = if ($script:ClaudeExe) { Get-SessionSignature -Path $script:SessionsDir } else { '' }
            # 圧縮の記録が変わったときも、すぐ取り直す（圧縮の終わりを、5 秒以内に見るため）
            if ($sig -and $script:ClaudeStateDir) { $sig += '#' + (Get-SessionSignature -Path $script:ClaudeStateDir) }
            if (Test-ClaudePollDue $script:ClaudeExe $sig $script:LastSignature $now $script:NextPoll) {
                $script:LastSignature = $sig
                Start-Poll
                return
            }
            if (-not $script:ClaudeExe) { Set-StatusLine 'window.noClaude' }
            if ($now -ge $script:NextRender) {
                Update-ListView   # 経過時間の表示だけ更新する
                $script:NextRender = $now.AddSeconds(5)
            }
        }
        catch {
            $script:PollTask = $null
            if ($script:PollProc) {
                try { $script:PollProc.Dispose() } catch { }
                $script:PollProc = $null
            }
            $script:NextPoll = (Get-Date).AddSeconds(5)
            Set-StatusLine 'window.error' $_.Exception.Message
        }
    })

$form.Add_FormClosed({
        $timer.Stop()
        Disconnect-CodexDaemon
        $script:OrcaTimer.Stop()
        try { Stop-OrcaTabSwitch } catch { }
        try { Stop-OrcaRemotePoll } catch { }
        try { Stop-Limits } catch { }
        # 次に起動した andon のブリッジとぶつからないよう、mutex を放す前に止める
        try { Stop-DeviceBridge -Bridge $script:DeviceBridge } catch { }
        # マウスを乗せた行の中身を出す窓も片付ける
        $hoverShowTimer.Stop()
        $hoverHideTimer.Stop()
        if ($script:HoverTip) { try { $script:HoverTip.Dispose() } catch { } }
        # 消さずに終わると、マウスを重ねるまでトレイにアイコンが残る
        $tray.Visible = $false
        $tray.Dispose()
        $counterFont.Dispose()
        if ($script:AppIcon) { $script:AppIcon.Dispose() }
        if ($script:PollProc -and -not $script:PollProc.HasExited) { try { Stop-ProcessTree -Id $script:PollProc.Id -StartTime $script:PollStartTime } catch { } }
        foreach ($client in @($script:CheckClient, $script:DownloadClient)) { if ($client) { try { $client.Dispose() } catch { } } }
        $script:Mutex.ReleaseMutex()
        $script:Mutex.Dispose()
        if ($script:ExitEvent) { $script:ExitEvent.Dispose() }
    })

# リミットの行（既定はオフ）
$script:LimitsShown = [bool]$script:Settings.Limits
try { Set-LimitsShown $script:LimitsShown } catch { }
# 覚えたテーマで塗る。塗れなくても、既定の見た目で動く
try { Update-AndonTheme -Force } catch { }
$tray.Visible = $true
$timer.Start()
# ShowDialog はウィンドウを隠すと終わってしまうので、トレイに隠せるよう Application.Run で動かす
[System.Windows.Forms.Application]::Run($form)
