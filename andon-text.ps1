#Requires -Version 5.1
<#
.SYNOPSIS
    The text that andon and its installer show, in Japanese and English.

.DESCRIPTION
    andon.ps1 and install.ps1 dot-source this file. Each entry of $script:AndonTexts has the Japanese text first and the
    English text second. {0}, {1} and so on are filled in by Get-AndonText. Both texts must use the same placeholders
    (tests/Test-Andon.ps1 checks this).

    The scripts that Claude Code and Codex run as hooks do not load this file. When andon or the installer calls their
    functions, their error messages also come from here (see Get-AndonClaudeHookText and Get-AndonCodexHookText).
#>

$script:AndonTexts = @{
    # ----- Status of a session (list, notifications, external device)
    'status.permission'      = @('許可待ち', 'Needs permission')
    'status.request'         = @('許可要求', 'Permission requested')
    'status.question'        = @('質問待ち', 'Needs answer')
    'status.waiting'         = @('待ち', 'Waiting')
    'status.waitingFor'      = @('待ち（{0}）', 'Waiting ({0})')
    'status.error'           = @('エラー', 'Error')
    'status.done'            = @('完了', 'Finished')
    'status.busy'            = @('実行中', 'Running')
    'status.shell'           = @('シェル実行中', 'Shell running')
    'status.idle'            = @('待機', 'Idle')
    'status.idleServer'      = @('待機（サーバー）', 'Idle (server)')
    'status.idleShell'       = @('待機（シェル）', 'Idle (shell)')
    'status.seen'            = @('{0}（確認済み）', '{0} (seen)')
    'status.ignored'         = @('無視（{0}）', 'Ignored ({0})')

    # ----- Elapsed and remaining time
    'time.seconds'           = @('{0}秒', '{0}s')
    'time.minutes'           = @('{0}分', '{0}m')
    'time.hoursMinutes'      = @('{0}時間{1}分', '{0}h {1}m')
    'time.daysHours'         = @('{0}日{1}時間', '{0}d {1}h')
    # Formats for [datetime]::ToString
    'time.dateFormat'        = @('M/d HH:mm', 'MMM d HH:mm')
    'time.fullFormat'        = @('yyyy/MM/dd HH:mm:ss', 'yyyy-MM-dd HH:mm:ss')

    # ----- Small parts
    'list.separator'         = @('、', ', ')
    'dialog.yes'             = @('はい(&Y)', '&Yes')
    'dialog.no'              = @('いいえ(&N)', '&No')
    'dialog.ok'              = @('OK', 'OK')

    # ----- Window
    'window.title'           = @('andon - 待ち {0} 件', 'andon - {0} waiting')
    'window.countPermission' = @('許可待ち {0}', 'Needs permission {0}')
    'window.countDone'       = @('完了 {0}', 'Finished {0}')
    # The two buttons and the time share one line of the narrow window, so the English texts are short
    'window.alwaysOnTop'     = @('常に手前', 'On top')
    'window.markAllRead'     = @('すべて既読', 'Mark all read')
    'window.refreshed'       = @('更新 {0}', 'Checked {0}')
    'window.noClaude'        = @('Claude Code なし', 'Claude Code not found')
    'window.claudeSilent'    = @('claude agents --json が応答しません', 'claude agents --json is not responding')
    'window.error'           = @('エラー: {0}', 'Error: {0}')
    'column.status'          = @('状態', 'Status')
    'column.elapsed'         = @('経過', 'Elapsed')
    'column.session'         = @('セッション', 'Session')
    'column.folder'          = @('フォルダ', 'Folder')

    # ----- Right-click menu of a row
    'row.open'               = @('開く', 'Open')
    'row.markRead'           = @('既読にする', 'Mark as read')
    'row.ignore'             = @('無視する', 'Ignore')
    'row.showIdle'           = @('待機として出す', 'Treat as idle')

    # ----- Tray menu
    'menu.show'              = @('andon を表示', 'Show andon')
    'menu.markAllRead'       = @('すべて既読', 'Mark all as read')
    'menu.view'              = @('表示', 'View')
    'menu.usage'             = @('利用状況', 'Usage')
    'menu.sessions'          = @('セッションと通知', 'Sessions and notifications')
    'menu.agents'            = @('Claude と Codex', 'Claude and Codex')
    'menu.device'            = @('外部デバイスに表示する', 'Show on a USB device')
    'menu.logon'             = @('ログオン時に起動', 'Start at sign-in')
    'menu.exit'              = @('終了', 'Exit')
    'menu.theme'             = @('テーマ', 'Theme')
    'menu.themeLight'        = @('ライト', 'Light')
    'menu.themeDark'         = @('ダーク', 'Dark')
    'menu.matchWindows'      = @('Windows に合わせる', 'Match Windows')
    # Both languages in both texts, so that the item can be found from a language that the user cannot read
    'menu.language'          = @('言語 (Language)', 'Language (言語)')
    'menu.horizontal'        = @('横並び', 'Table layout')
    'menu.folderOnly'        = @('フォルダ名のみ表示', 'Show folder names only')
    'menu.limits'            = @('Claude と Codex のリミットを出す', 'Show usage limits')
    'menu.remaining'         = @('残量で表示', 'Show remaining instead of used')
    'menu.localSessions'     = @('ターミナルのセッション', 'Terminal sessions')
    'menu.orcaSessions'      = @('Orca のセッション', 'Orca sessions')
    'menu.modeNotify'        = @('表示して通知する', 'Show and notify')
    'menu.modeShow'          = @('表示するだけ（通知しない）', 'Show without notifying')
    'menu.modeHide'          = @('表示しない', 'Hide')
    'menu.orcaRemote'        = @('Orca のリモートを出す', 'Remote Orca servers')
    'menu.loading'           = @('読み込み中…', 'Loading…')
    'menu.serverIdle'        = @('dev サーバーは待機として出す', 'Treat dev servers as idle')
    'menu.compact'           = @('Claude の圧縮を「完了」にしない', "Don't count Claude's compaction as finished")
    'menu.codex'             = @('Codex の状態を出す', 'Show Codex sessions')
    'menu.daemon'            = @('Codex の共有デーモンで待ちとエラーを補う', 'Detect Codex questions and errors (shared daemon)')
    'menu.codexCheck'        = @('Codex の連携を診断する', 'Check Codex integration')
    'menu.codexRepair'       = @('Codex の連携を修復する（不足 {0} 件）', 'Repair Codex integration ({0} missing)')

    # ----- Notifications
    'notice.more'            = @('（ほか {0} 件）', ' (+{0} more)')
    'notice.line'            = @('{0}（{1}）', '{0} ({1})')
    'notice.openFailed'      = @('セッションを開けませんでした', "Couldn't open the session")
    'notice.logonOnFailed'   = @('ログオン時に起動するようにできませんでした', "Couldn't turn on Start at sign-in")
    'notice.logonOffFailed'  = @('ログオン時に起動しないようにできませんでした', "Couldn't turn off Start at sign-in")
    'notice.codexAddFailed'  = @('Codex の hooks に andon の hook を足せませんでした', "Couldn't add andon's hook to Codex")
    'notice.codexRemoveFailed' = @('Codex の hooks から andon の hook を消せませんでした', "Couldn't remove andon's hook from Codex")
    'notice.claudeAddFailed' = @('Claude Code の設定に andon の hook を足せませんでした', "Couldn't add andon's hooks to the Claude Code settings")
    'notice.claudeRemoveFailed' = @('Claude Code の設定から andon の hook を消せませんでした', "Couldn't remove andon's hooks from the Claude Code settings")

    # ----- Details shown when the mouse is over a row
    'hover.unseen'           = @('（未確認）', ' (not seen yet)')
    'hover.serverOnly'       = @('バックグラウンド　dev サーバーのみ', 'In the background: only a dev server')
    'hover.shellRunning'     = @('応答は終了し、シェルが動いています', 'The reply is finished, but a shell is still running')
    'hover.askSubagent'      = @('許可要求元　サブエージェント', 'Permission requested by: a subagent')
    'hover.since'            = @('状態を検知　{0}', 'Status since: {0}')
    'hover.started'          = @('セッション開始　{0}', 'Session started: {0}')
    'hover.source'           = @('起動元　{0}', 'Running in: {0}')
    'hover.sourceOrcaRemote' = @('Orca（リモート）', 'Orca (remote)')
    'hover.sourceTerminal'   = @('ターミナル', 'a terminal')
    'hover.sourceDaemon'     = @('共有デーモン', 'the shared daemon')
    'hover.sessionId'        = @('セッション ID　{0}', 'Session ID: {0}')
    'hover.server'           = @('接続先　{0}', 'Server: {0}')

    # ----- Usage limits
    'limit.fiveHours'        = @('5 時間', '5-hour')
    'limit.week'             = @('週', 'Weekly')
    'limit.weekOf'           = @('週（{0}）', 'Weekly ({0})')
    'limit.days'             = @('{0} 日', '{0}-day')
    'limit.hours'            = @('{0} 時間', '{0}-hour')
    'limit.minutes'          = @('{0} 分', '{0}-minute')
    'limit.unknownLength'    = @('長さの分からない枠', 'Unknown period')
    'limit.loading'          = @('取得中…', 'Loading…')
    'limit.unavailable'      = @('取得できません', 'Not available')
    'limit.none'             = @('リミットなし', 'No limits')
    'limit.old'              = @('（前の値）', '(earlier value)')
    'limit.asOf'             = @('（{0} 時点）', '(as of {0})')
    'limit.title'            = @('{0} のリミット（{1}）', '{0} usage limits ({1})')
    'limit.used'             = @('使用率', 'used')
    'limit.remaining'        = @('残量', 'remaining')
    'limit.reset'            = @('（{0} にリセット）', ' (resets {0})')
    'limit.resetIn'          = @('（{0} にリセット、あと {1}）', ' (resets {0}, in {1})')
    'limit.noWindows'        = @('枠がありません（API キーで使っているときなど）', 'There are no limits (for example, when you use an API key)')
    'limit.fetched'          = @('{0} に取得', 'As of {0}')
    'limit.failed'           = @('取得できませんでした。{0} にもう一度試します', "Couldn't get the limits. Trying again at {0}")
    'limit.stale'            = @('いまの値は取れず、Claude Code が前に取った値を出しています。{0} にもう一度試します', "Couldn't get the current values. These are the last ones that Claude Code got. Trying again at {0}")
    'limit.fetching'         = @('取得中です', 'Getting the limits')
    'limit.ask'              = @(
        ("Claude Code と Codex のリミット（5 時間や週の使用率）を、ウィンドウの下端に出します。`n`n" +
        "・andon のウィンドウを出しているあいだ、5 分ごとに、この PC の claude と codex を短く起動して聞きます（1 回 1〜2 秒）。プロンプトは送りません。`n" +
        "・claude は Anthropic に、codex は OpenAI に通信します。andon は、ログイン情報を読みません。`n" +
        "・起動した claude は、動いているあいだ、ほかのアプリのセッションの一覧に出ることがあります（andon の一覧には出しません）。`n`n出しますか？"),
        ("andon will show your Claude Code and Codex usage limits (how much of the 5-hour and weekly limits you have used) at the bottom of its window.`n`n" +
        "• While the window is open, andon briefly runs claude and codex on this PC every 5 minutes to ask for the limits (1 to 2 seconds each time). It sends no prompts.`n" +
        "• claude connects to Anthropic, and codex connects to OpenAI. andon does not read your sign-in information.`n" +
        "• While that claude is running, other apps may list it as a session. andon does not.`n`nShow the limits?"))

    # ----- Update
    'update.menu'            = @('アップデート（v{0}）', 'Update to v{0}')
    'update.preparing'       = @('アップデート（v{0}）を準備しています…', 'Preparing the update to v{0}…')
    'update.noticeTitle'     = @('andon の新しいバージョンがあります', 'A new version of andon is available')
    'update.noticeText'      = @('クリックすると、v{0} にアップデートするかを選べます。あとでアップデートするときは、andon のウィンドウの下端か、トレイのメニューの「アップデート（v{0}）」を押します。',
        'Click here to choose whether to update to v{0}. To update later, click "Update to v{0}" at the bottom of the andon window or in the tray menu.')
    'update.title'           = @('andon のアップデート', 'Update andon')
    'update.available'       = @('andon v{0} があります（今のバージョンは v{1}）。', 'andon v{0} is available. You have v{1}.')
    'update.explain'         = @('アップデートは、いま起動している andon を終了して新しいバージョンをインストールして起動しなおします。', 'Updating closes andon, installs the new version, and starts andon again.')
    'update.yes'             = @('アップデートする', 'Update')
    'update.no'              = @('しない', 'Not now')
    'update.failed'          = @('andon をアップデートできませんでした', "Couldn't update andon")
    'update.downloadFailed'  = @('zip を落とせませんでした', "Couldn't download the zip")
    'update.consoleFailed'   = @('アップデートできませんでした。Enter キーで閉じます', "Couldn't update andon. Press Enter to close")
    'update.zipEmpty'        = @('zip が空です', 'The zip is empty')
    'update.zipTooLarge'     = @('zip が大きすぎます', 'The zip is too large')
    'update.zipHash'         = @('zip の sha256 が、Release が示す値と違います', 'The SHA-256 of the zip does not match the release')
    'update.zipBadEntry'     = @('zip に扱えない項目があります: {0}', 'The zip has an entry that andon does not accept: {0}')
    'update.zipDuplicate'    = @('zip に同じ名前の項目が 2 つあります: {0}', 'The zip has two entries with the same name: {0}')
    'update.zipExpanded'     = @('zip を展開すると大きすぎます', 'The zip is too large when extracted')
    'update.zipMissing'      = @('zip に {0} がありません', 'The zip does not contain {0}')

    # ----- Codex integration
    'codex.shiftedAsk'       = @(
        ("Codex の hooks で、andon の hook の後ろに、ほかの hook があります（{0}）。`n`n" +
        "andon の hook を外すと、Codex は、それらの hook を信頼し直すまで動かしません（Codex は、hook の信頼を、並びの位置で覚えているため）。" +
        "外したあと、ターミナルで codex を起動し、/hooks を開いて、確認待ちになった hook を信頼し直してください。`n`n外しますか？"),
        ("Codex has other hooks after andon's hook ({0}).`n`n" +
        "If you remove andon's hook, Codex will not run them until you trust them again, because it remembers trusted hooks by their position. " +
        "After removing it, run codex in a terminal, open /hooks, and trust the hooks that need review.`n`nRemove andon's hook?"))
    'codex.added'            = @(
        ("Codex の hooks（{0}）に、andon の hook を足しました。`n`n" +
        "Codex のセッションを一覧に出すには、次のことを行ってください。`n" +
        "1. ターミナルで codex を起動し、/hooks を開いて、andon の hook（andon-codex-hook.ps1 を動かすもの）を信頼します。`n" +
        "2. VS Code の Codex 拡張機能で使うときは、VS Code を起動し直します。`n`n" +
        'ターミナルの codex のセッションは、最初のプロンプトを送ったときに一覧に出ます。'),
        ("andon's hook was added to Codex ({0}).`n`n" +
        "To see your Codex sessions in the list:`n" +
        "1. Run codex in a terminal, open /hooks, and trust andon's hook (the one that runs andon-codex-hook.ps1).`n" +
        "2. If you use the Codex extension for VS Code, restart VS Code.`n`n" +
        'A codex session in a terminal appears in the list after you send its first prompt.'))
    'codex.removedShifted'   = @("andon の hook を外しました。`n`nターミナルで codex を起動し、/hooks を開いて、確認待ちになった hook（{0}）を信頼し直してください。",
        "andon's hook was removed.`n`nRun codex in a terminal, open /hooks, and trust the hooks that need review ({0}).")
    'codex.repairFailed'     = @('Codex の連携を修復できませんでした。hooks.json を確認してください。', "Couldn't repair the Codex integration. Check hooks.json.")
    'codex.daemonAsk'        = @(
        ('実行中の Codex の共有デーモンから、許可待ち・質問待ちと、エラーで止まったことを取得します。' +
        '接続順によってはデーモンの再起動まで、Codex が OpenAI に伝えるアプリ名が andon になる場合があります。オンにしますか？'),
        ('andon will ask the running Codex shared daemon whether a session needs your permission or your answer, or has stopped on an error. ' +
        'Depending on which app connects first, Codex may report its app name to OpenAI as andon until the daemon restarts. Turn this on?'))
    'codex.daemonSaveFailed' = @('共有デーモンの設定を保存できませんでした。', "Couldn't save the shared daemon setting.")
    'codex.checkTitle'       = @('Codex の連携', 'Codex integration')
    'codex.checkHooks'       = @('hook の登録　{0} / {1}', 'Hooks registered: {0} of {1}')
    'codex.checkMissing'     = @('未登録　{0}', 'Not registered: {0}')
    'codex.checkUnreadable'  = @('hooks.json を読み取れません', "Can't read hooks.json")
    'codex.checkFolder'      = @('記録フォルダ　あり', 'Status folder: found')
    'codex.checkFolderUnreadable' = @('記録フォルダを読み取れません', "Can't read the status folder")
    'codex.checkFolderMissing' = @('記録フォルダ　未作成またはアクセス不可', 'Status folder: not created yet, or no access')
    'codex.checkNone'        = @('なし', 'none')
    'codex.checkLatest'      = @('最新の記録　{0}', 'Latest record: {0}')
    'codex.checkCount'       = @('セッション数　{0}', 'Sessions: {0}')
    'codex.checkErrors'      = @('記録の読み取りエラー　{0}', 'Records that could not be read: {0}')
    'codex.checkTrust'       = @('hook の信頼状態は Codex の /hooks で確認してください。', 'To see whether the hooks are trusted, open /hooks in Codex.')
    'codex.checkDaemon'      = @('共有デーモン　{0}', 'Shared daemon: {0}')
    'codex.daemonOff'        = @('オフ', 'off')
    'codex.daemonNone'       = @('対象なし、または再接続待ち', 'nothing to connect to, or waiting to reconnect')
    'codex.daemonReady'      = @('接続済み', 'connected')
    'codex.daemonConnecting' = @('接続中', 'connecting')

    # ----- Claude Code hooks for compaction
    'claude.compactAsk'      = @(
        ("Claude Code の設定（{0}）に、andon の hook を 2 つ足します（会話の圧縮の前に動く PreCompact と、後に動く PostCompact）。`n`n" +
        "・待機しているセッションが、会話の圧縮のあいだだけ実行中になっても、「完了」として知らせなくなります。`n" +
        "・hook は、セッションの ID と、圧縮の前と後の時刻、圧縮のきっかけ（手動か自動か）だけを、{1} に書きます。会話の中身は書きません。`n" +
        "・ほかの設定は変えません。書き換える前の写しを、settings.json.andon-backup に残します。`n" +
        "・圧縮のたびに、PowerShell が 2 回動きます（1 回 1 秒ほど）。`n`n" +
        '足しますか？'),
        ("andon will add two hooks to your Claude Code settings ({0}): PreCompact, which runs before a conversation is compacted, and PostCompact, which runs after it.`n`n" +
        "• When an idle session runs only to compact its conversation, andon will no longer tell you that it has finished.`n" +
        "• The hooks write only the session ID, the times before and after the compaction, and whether it was manual or automatic, to {1}. They do not write anything from the conversation.`n" +
        "• Your other settings do not change. A copy of the current file is kept as settings.json.andon-backup.`n" +
        "• PowerShell runs twice for each compaction (about 1 second each time).`n`n" +
        'Add the hooks?'))

    # ----- Remote Orca servers
    'orca.notFound'          = @('{0}（見つかりません）', '{0} (not found)')
    'orca.noServers'         = @('ペアリング先がありません', 'No paired servers')
    'orca.listFailed'        = @('Orca から一覧を取れませんでした', "Couldn't get the list from Orca")
    'orca.ask'               = @(
        ("「{0}」のセッションを一覧に出します。`n`n" +
        "andon は、Orca が動いているあいだ、Orca の CLI を 10〜60 秒ごとに動かします。CLI は、この PC から「{0}」へ通信します。`n" +
        "受け取った内容のうち、使うのは状態・種類・名前・パスだけで、保存しません。`n`n出しますか。"),
        ("andon will show the sessions on `"{0}`" in the list.`n`n" +
        "While Orca is running, andon runs the Orca CLI every 10 to 60 seconds. The CLI connects from this PC to `"{0}`".`n" +
        "andon uses only the status, type, name, and path of each session, and does not save them.`n`nShow these sessions?"))

    # ----- Errors (status line, notifications)
    'error.outputEmpty'      = @('{0} の出力が空です', '{0} returned nothing')
    'error.outputNotArray'   = @('{0} の出力が JSON 配列ではありません', '{0} did not return a JSON array')
    'error.outputNotJson'    = @('{0} の出力が JSON ではありません', '{0} did not return JSON')
    'error.commandFailed'    = @('{0} が失敗しました', '{0} failed')
    'error.listTruncated'    = @('{0} の一覧が切れています', 'The list from {0} is incomplete')
    'error.orcaId'           = @('ペアリング先の ID の形が違います', 'The ID of the paired server has an unexpected form')
    'error.frameTooLarge'    = @('WebSocket のフレームが大きすぎます（{0} バイト）', 'The WebSocket frame is too large ({0} bytes)')
    'error.upgradeTooLong'   = @('Upgrade の応答が長すぎます', 'The response to Upgrade is too long')
    'error.messageTooLarge'  = @('メッセージが大きすぎます', 'The message is too large')
    'error.proxySend'        = @('proxy に送信できません', "Can't send to the proxy")
    'error.codexHookBusy'    = @('Codex の hook が記録を書いています', 'A Codex hook is writing its record')
    'error.settingsKey'      = @('設定のキーがありません', 'There is no registry key for the settings')
    'error.noShortcut'       = @('スタートメニューに andon のショートカットがありません: {0}', 'There is no shortcut to andon in the Start menu: {0}')
    'error.windows'          = @('ウィンドウを調べられませんでした', "Couldn't look up the windows")

    # ----- Errors from andon-claude-hook.ps1 and andon-codex-hook.ps1
    'hook.jsonString'        = @('JSON の文字列の位置が正しくありません', 'A JSON string is in the wrong place')
    'hook.jsonValue'         = @('JSON の値の位置が正しくありません', 'A JSON value is in the wrong place')
    'hook.jsonOpen'          = @('JSON の括弧の位置が正しくありません', 'A JSON bracket is in the wrong place')
    'hook.jsonDepth'         = @('JSON の入れ子が深すぎます', 'The JSON is nested too deeply')
    'hook.jsonClose'         = @('JSON の閉じ括弧の位置が正しくありません', 'A closing JSON bracket is in the wrong place')
    'hook.jsonColon'         = @('JSON の : の位置が正しくありません', 'A colon in the JSON is in the wrong place')
    'hook.jsonComma'         = @('JSON の , の位置が正しくありません', 'A comma in the JSON is in the wrong place')
    'hook.jsonInvalid'       = @('JSON として読めません', 'The file is not valid JSON')
    'hook.rootNotObject'     = @('{0} の形が、オブジェクトではありません', '{0} is not a JSON object')
    'hook.hooksNotObject'    = @('{0} の hooks が、オブジェクトではありません', 'hooks in {0} is not an object')
    'hook.eventNotArray'     = @('settings.json の hooks の {0} が、配列ではありません', '{0} under hooks in settings.json is not an array')
    'hook.removeFailed'      = @('andon の hook を外しきれませんでした', "Couldn't remove all of andon's hooks")
    'hook.addFailed'         = @('andon の hook を足せませんでした', "Couldn't add andon's hooks")
    'hook.fileChanged'       = @('settings.json が、書き換えの途中で変わりました。もう一度お試しください', 'settings.json changed while andon was editing it. Try again')

    # ----- Installer
    'install.note'           = @('注意:', 'Note:')
    'install.pressEnter'     = @('Enter キーで閉じます', 'Press Enter to close')
    'install.languageMode'   = @('この PC では PowerShell が制限された言語モード（Constrained Language Mode）で動くため、andon は動きません。', 'andon cannot run on this PC, because PowerShell runs in Constrained Language Mode here.')
    'install.badVersion'     = @('版の形が MAJOR.MINOR.PATCH ではありません: {0}', 'The version is not in the form MAJOR.MINOR.PATCH: {0}')
    'install.payloadMissing' = @('配るファイルがありません: {0}', 'A file to distribute is missing: {0}')
    'install.hookRemoved'    = @('andon の hook を消しました: {0}', "Removed andon's hook: {0}")
    'install.claudeHookFailed' = @('注意: Claude Code の設定から andon の hook を消せませんでした。{0} から、andon-claude-hook.ps1 を動かす hook を手で消してください: {1}', "Note: Couldn't remove andon's hooks from the Claude Code settings. Remove the hooks that run andon-claude-hook.ps1 from {0} by hand: {1}")
    'install.codexHookFailed' = @('注意: Codex の hooks から andon の hook を消せませんでした。{0} から、andon-codex-hook.ps1 を動かす hook を手で消してください: {1}', "Note: Couldn't remove andon's hook from Codex. Remove the hook that runs andon-codex-hook.ps1 from {0} by hand: {1}")
    'install.codexTrust'     = @('注意: andon の hook の後ろにあった hook（{0}）は、Codex で信頼し直しが要ります。ターミナルで codex を起動し、/hooks を開いて、信頼し直してください。', "Note: Codex needs you to trust the hooks that came after andon's hook again ({0}). Run codex in a terminal, open /hooks, and trust them.")
    'install.removed'        = @('消しました: {0}', 'Removed: {0}')
    'install.folderLeft'     = @('注意: フォルダを消しきれませんでした: {0}', "Note: Couldn't remove the whole folder: {0}")
    'install.folderInUse'    = @('注意: フォルダを消しきれませんでした。そのフォルダを開いているシェルやエクスプローラーを閉じてから消してください: {0}', "Note: Couldn't remove the whole folder. Close any shell or File Explorer window that has it open, then delete it: {0}")
    'install.sourceMissing'  = @('andon.ps1 が見つかりません: {0}', 'andon.ps1 was not found: {0}')
    'install.shortcut'       = @('Claude Code・Codex のセッションの待ち・完了を一覧する', 'Shows which Claude Code and Codex sessions are waiting or finished')
    'install.stopping'       = @('動いている andon を終了します。', 'Closing the andon that is running.')
    'install.notStopped'     = @('andon を終了できませんでした。トレイのアイコンを右クリックして「終了」を選んでから、もう一度実行してください。', "Couldn't close andon. Right-click its icon in the notification area, choose `"Exit`" (the last item in the menu), and run this again.")
    'install.uninstalled'    = @('andon を消しました。', 'andon has been uninstalled.')
    'install.need64Bit'      = @('この PowerShell（{0}）は 32 ビットなので、andon をインストールできません。install.cmd をダブルクリックするか、64 ビットの PowerShell（{1}）で実行してください。', "Can't install andon from this PowerShell ({0}), because it is 32-bit. Double-click install.cmd, or use the 64-bit PowerShell ({1}).")
    'install.runAsFile'      = @('andon.ps1 が見つかりません。install.ps1 は、andon.ps1 と同じフォルダに置いたまま、ファイルとして実行してください。', 'andon.ps1 was not found. Keep install.ps1 in the same folder as andon.ps1, and run it as a file.')
    'install.policy'         = @('グループ ポリシーで実行ポリシーが決められているため（MachinePolicy: {0}、UserPolicy: {1}）、署名のない andon は起動できません。', 'andon cannot start, because it is not signed and Group Policy sets the execution policy on this PC (MachinePolicy: {0}, UserPolicy: {1}).')
    'install.notFound'       = @('見つかりません: {0}', 'Not found: {0}')
    'install.noClaude'       = @('claude が PATH に見つからないため Claude Code の監視を省きます。Codex 単独でも利用できます。', 'claude was not found in PATH, so andon will not show Claude Code sessions. You can still use andon with Codex alone.')
    'install.noVSCode'       = @('注意: VS Code の code.cmd が見つかりません。andon は動きますが、クリックしても VS Code では開けません（cmd や PowerShell のウィンドウは前面に出せます）。', "Note: code.cmd of VS Code was not found. andon works without it, but clicking a session cannot open VS Code. It can still bring cmd and PowerShell windows to the front.")
    'install.registerFailed' = @('注意: 「インストールされているアプリ」に登録できませんでした: {0}', "Note: Couldn't add andon to Installed apps: {0}")
    'install.otherShortcut'  = @('注意: スタートアップに、andon を起動する別のショートカットがあります。要らなければ消してください: {0}', "Note: There is another shortcut that starts andon in the Startup folder. Delete it if you don't need it: {0}")
    'install.done'           = @('{0} をインストールして、起動しました: {1}', '{0} has been installed and started: {1}')
    'install.startAgain'     = @('トレイから「終了」したあとは、スタートメニューの「andon」で起動できます。', 'After you exit andon from the tray menu, you can start it again from the Start menu.')
    'install.logonDisabled'  = @('スタートアップは、タスク マネージャーで無効にしてあるので、ログオンしたときには起動しません。トレイのアイコンを右クリックして「ログオン時に起動」を選ぶと、有効に戻ります。', 'andon will not start when you sign in, because it is disabled in Task Manager. To enable it again, right-click the tray icon and choose "Start at sign-in".')
    'install.logonOn'        = @('ログオンしたときにも起動します（スタートアップ）。', 'andon will also start when you sign in to Windows.')
    'install.logonOff'       = @('ログオンしたときにも起動するには、トレイのアイコンを右クリックして「ログオン時に起動」を選びます。', 'To start andon when you sign in to Windows, right-click the tray icon and choose "Start at sign-in".')
    'install.howToRemove'    = @('消すときは、Windows の「設定」→「アプリ」→「インストールされているアプリ」で andon を選びます。', 'To uninstall, open Windows Settings > Apps > Installed apps, and choose andon.')
    'install.removeCommand'  = @('PowerShell から消すときは: powershell.exe -NoProfile -ExecutionPolicy Bypass -File "{0}" -Uninstall', 'To uninstall from PowerShell: powershell.exe -NoProfile -ExecutionPolicy Bypass -File "{0}" -Uninstall')
    'install.failed'         = @('失敗しました: {0}', 'Failed: {0}')
}

# The language setting (Language, a DWORD in andon's registry key) is an index into this array
$script:AndonLanguageChoices = @('System', 'Japanese', 'English')

function Get-AndonText {
    <# Returns the text for $Key in $Language ('ja' or 'en'; andon's current language if omitted), with $Values filled in.
       An unknown key returns the key itself, so that a missing text never stops andon #>
    param([string]$Key, [object[]]$Values = @(), [string]$Language = $script:AndonLanguage)
    $pair = $script:AndonTexts[$Key]
    if ($null -eq $pair) { return $Key }
    $text = $pair[0]
    if ($Language -ceq 'en') { $text = $pair[1] }
    if ($Values.Count -eq 0) { return $text }
    return [string]::Format([Globalization.CultureInfo]::InvariantCulture, $text, $Values)
}

function Get-WindowsUILanguage {
    <# The display language of this Windows user, such as ja-JP. In Windows PowerShell 5.1, Get-UICulture returns en-US on a
       Japanese Windows when the console uses code page 437 or 65001, so ask Windows first #>
    try {
        if (-not ('AndonUILanguage' -as [type])) {
            Add-Type -TypeDefinition 'using System.Runtime.InteropServices; public static class AndonUILanguage { [DllImport("kernel32.dll")] public static extern ushort GetUserDefaultUILanguage(); }' -ErrorAction Stop
        }
        $name = [Globalization.CultureInfo]::GetCultureInfo([int][AndonUILanguage]::GetUserDefaultUILanguage()).Name
        if ($name) { return $name }
    }
    catch { }
    try { return (Get-UICulture).Name } catch { return '' }
}

function Resolve-AndonLanguage {
    <# Decides the language ('ja' or 'en') from the user's choice (one of $script:AndonLanguageChoices) and the display language of Windows.
       Anything other than Japanese is English #>
    param([string]$Choice, [string]$WindowsLanguage)
    if ($Choice -eq 'Japanese') { return 'ja' }
    if ($Choice -eq 'English') { return 'en' }
    if ($WindowsLanguage -match '^ja(-|$)') { return 'ja' }
    return 'en'
}

if (-not $script:AndonLanguage) { $script:AndonLanguage = Resolve-AndonLanguage -Choice 'System' -WindowsLanguage (Get-WindowsUILanguage) }
