# セキュリティポリシー

## 脆弱性の報告

脆弱性を見つけた場合は、公開の Issue や Pull Request には書かず、GitHub の非公開の報告（[Report a vulnerability](https://github.com/tbshiki/andon/security/advisories/new)）から知らせてください。

次の内容を含めてもらえると助かります。

- 影響（何ができてしまうか）
- 再現の手順
- 確認した環境（Windows、PowerShell、Claude Code、VS Code、Codex CLI のバージョン）

個人で開発しているため、返信や修正の時期は約束できませんが、確認して対応します。

## 対象

最新の [Release](https://github.com/tbshiki/andon/releases/latest) だけを対象にします。Release の zip が本物かは、README の「インストール」にある `gh release verify-asset` で確かめられます。

## andon が行うこと

報告の範囲を判断する参考にしてください。andon が行うのは次のことだけです。

- `claude agents --json` を実行し、セッションの一覧を読む
- トレイのメニューの「Claude の圧縮を「完了」にしない」を選んだときだけ、Claude Code の設定（`~/.claude/settings.json`。`CLAUDE_CONFIG_DIR` があればその下）に、andon の hook（`PreCompact` と `PostCompact` で `andon-claude-hook.ps1` を動かすもの）を足す、または消す。足す前に、何を書くかを示して確かめる。JSON として読んで書き直すことをせず、文字のまま、andon の hook のところだけを差し込み、外すので、ほかの設定は変わらない（設定に `hooks` がなかったときは、外したあとに、andon が作った空の `hooks` が残る）。書き換える前に、`settings.json.andon-backup` に写しを作る（`settings.json` と同じ中身なので、同じように扱う）。JSON として読めなければ触らない。メニューを開いたときは、チェックを決めるために `settings.json` を読む。読んだ中身のうち使うのは、`hooks` の中に andon の hook があるかだけ
- `andon-claude-hook.ps1` は、Claude Code が、会話の圧縮の前と後に hook として動かす。Claude Code から渡る JSON のうち、セッションの ID、hook の種類、きっかけ（`manual` か `auto`）だけを使い、セッションの ID、圧縮の前と後の時刻、きっかけを `%LOCALAPPDATA%\andon\claude\<セッションの ID>.json` に書く（会話の中身、会話の記録の場所、作業フォルダ、圧縮の指示は書かない）。何も出力せず、終了コードはいつも 0（圧縮を止めない）。andon は、そのフォルダのファイル名と更新時刻を見て、取り直しのときに中身を読み、書かれてから 24 時間たった記録を消す
- トレイのメニューの「Codex の状態を出す」か「Codex の連携を修復する」を選んだときだけ、Codex の hooks の設定（`~/.codex/hooks.json`。`CODEX_HOME` があればその下）に、andon の hook（`andon-codex-hook.ps1` を `async: true` で動かすもの）を足す、または消す。ほかの hook は変えない。書き換える前に、`hooks.json.andon-backup` に写しを作る。JSON として読めなければ触らない。Codex の `config.toml` には触らない。メニューを開いたときは、チェックを決めるために `hooks.json` を読む
- `andon-codex-hook.ps1` は、Codex が hook として動かす。Codex から渡る JSON のうち、セッションの ID、状態、作業フォルダ、ターンの ID と、許可を求めたサブエージェントの ID だけを使い、`%LOCALAPPDATA%\andon\codex\<セッションの ID>.json` に書く（プロンプト、コマンド、返事の中身は書かない）。最初のイベント、前回特定できなかったとき、再開で以前のプロセスが終了していたときに、プロセスの一覧（`Win32_Process` の PID、親の PID、起動時刻、名前、起動引数）を読み、自分の親をたどって Codex のプロセスを探す。何も出力しない。Codex が信頼するのは、このスクリプトを動かすコマンドなので、スクリプトの中身は andon のアップデートで変わる
- 「Codex の共有デーモンで待ちとエラーを補う」を明示的にオンにした場合だけ、実行中のローカル共有デーモンに `codex app-server proxy` で接続する。hook で把握したセッションと、許可を求めたサブエージェントの ID を渡して `thread/read`（`includeTurns: false`）で状態を確認する。会話履歴を要求せず、応答は保存しない。接続順によってはデーモンの再起動まで、Codex が OpenAI に伝えるアプリ名が andon になることがある
- トレイのメニューの「Claude と Codex のリミットを出す」を選んだときだけ（選ぶ前に、何を動かし、どこへ通信するかを示して確かめる）、andon のウィンドウを出しているあいだ、5 分ごと（取れないときは、30 分まで間をあける）に、次の 2 つをウィンドウを出さずに起動して、使用率を聞く。プロンプトは送らない。答えのうち使うのは、枠の種類・モデルの名前・使用率・リセットの時刻だけで、ほか（契約の種類やアカウントの ID など）は捨て、保存しない。答えを受け取ったら標準入力を閉じ、5 秒で終わらなければ止める。20 秒答えなければ止める。起動した `claude` と `codex` は、ふだん動かすときと同じく、自分の設定フォルダのログやキャッシュを書き換えることがある
  - `claude -p --input-format stream-json --output-format stream-json --verbose --strict-mcp-config --no-session-persistence --session-id <andon が作った ID> --setting-sources ""` を起動し、標準入力に `get_usage` の問い合わせを書く。`claude` は Anthropic へ通信する。動いているあいだ（1〜2 秒）、この `claude` は `claude agents --json` にセッションとして出るので、ほかのアプリの一覧にも出ることがある。andon の一覧からは、ID で見分けて除く
  - `codex app-server` を起動し、標準入力に `initialize` と `account/rateLimits/read` を書く。`codex` は OpenAI へ通信する。Codex が OpenAI に伝えるアプリ名は andon になる。共有デーモンにはつながない
- andon は、`%LOCALAPPDATA%\andon\codex` のファイル名と更新時刻を見て、変わったら中身を読む。Codex のプロセスが終わったセッションと、最後のイベントから 24 時間たったセッションの記録を消す（専用ターミナルのプロセスが生存中なら期限を適用しない）。セッションが終了したあとの記録（ID と時刻だけ）は、5 分たったら消す
- Claude Code の設定ディレクトリ（既定は `~/.claude`）にある `sessions/*.json` の、ファイル名と更新時刻を見る。`claude agents --json` が `busy` と返したセッションだけ、`sessions/<pid>.json`（名前は PID から作る）を読み、その中の `status` だけを使う（返事が終わって裏のシェルだけが動いているかを見分けるため）。ほかの値は使わず、保存しない。256 KB より大きければ読まない。`*.key` には触れない
- セッションの作業フォルダとその周辺の `*.code-workspace` を読み、開く対象を VS Code（`Code.exe`）に渡す
- プロセスの一覧（`Win32_Process` の PID、親の PID、起動時刻、名前）を読み、セッションのプロセス（Codex のセッションは、記録した Codex のプロセスがターミナルの中の `codex.exe` のときだけ、そのプロセス）から親へたどる。新しいセッションが出たときは、Orca の区画のセッションか（VS Code より先に `Orca.exe` に着くか）を見分けるため、1 回だけ親へたどる。拡張機能のパネルのセッションかを見分けるため、そのプロセスの起動引数も読む
- 返事が終わって裏のシェルだけが動いているセッションがあるときだけ、`claude agents --json` を呼ぶたびに、プロセスの一覧（PID、親の PID、名前、起動時刻）と、TCP で待ち受けているポートの持ち主の PID を、Windows の API（`CreateToolhelp32Snapshot`、`GetProcessTimes`、`GetExtendedTcpTable`）で読み、そのセッションの裏のシェルのそれぞれの下に、待ち受けているプロセス（dev サーバー）があるかを見る。ポートの番号やアドレス、プロセスの起動引数は使わず、保存しない
- セッションの行や通知をクリックしたときと、新しく待ちや完了が出たとき（点滅と通知の前）に、コンソールのウィンドウ（Windows Terminal や VS Code の統合ターミナルが持つ、隠れたウィンドウを含む）を数え、そのクラスと持ち主を見る。クリックしたときは、セッションを映しているウィンドウを前面に出す（最小化していれば元に戻す）。Windows が断ったときは、前面のウィンドウの入力に一時的につないで（`AttachThreadInput`）、もう一度試す
- 同じとき、Orca のプロセス（`Orca.exe`）が見えるウィンドウを持つかと、その実行ファイルのパスを読む。セッションが Orca の区画で動いていれば、クリックのときは Orca のウィンドウを前面に出す。トレイのメニューを開いたときも、「Orca のセッション」を出すかを決めるために、Orca が動いているかを見る
- クリックのときは、そのあと、その `Orca.exe` と同じフォルダの Orca の CLI（`resources\bin\orca.exe`。PATH は見ない）を、ウィンドウを出さずに起動し、`orca terminal list --json` で Orca のターミナルの一覧（handle、worktree のパス、エージェントの種類）を読む。セッションのタブが 1 つに決まれば、`orca terminal switch --terminal <handle> --json` でそのタブに切り替える。CLI には `ORCA_` で始まる環境変数を渡さない。5 秒で終わらなければ止める。Orca の内部のファイルは読まない
- トレイのメニューの「Orca のリモートを出す」でペアリング先（ペアリングした Orca サーバー）を選んだときだけ、この PC で Orca のウィンドウが出ているあいだ、Orca の CLI を `orca worktree ps --environment <ペアリング先の ID> --limit 500 --json` で定期的に動かす（実行中か待ちのセッションがあれば 10 秒ごと、なければ 60 秒ごと。15 秒で終わらなければ止める）。CLI は、Orca がペアリングのときに覚えた繋ぎ先を使って、この PC からペアリング先のマシンへ通信する。andon は、繋ぎ先も、ペアリングの鍵も読まない。CLI の出力にはプロンプトや返事の文字も入るが、使うのは、状態、エージェントの種類、区画の ID、プロジェクトと workspace の名前、パス、状態が変わった時刻だけで、ほかは捨て、保存しない。ID は、英数字と `_` `.` `:` `-` だけのものに限って使う。andon は Orca を起動しない
- 同じメニューを開いたときと、リモートを読み始めるときに、`orca environment list --json` でペアリング先の一覧を読み、ID と名前だけを使う（Orca が保存しているペアリング先を読むコマンドで、ペアリング先へは通信しない見込み）。リモートのセッションの行や通知をクリックしたときは、`orca terminal list --environment <ID> --json` と `orca terminal switch --terminal <handle> --environment <ID> --json` で、この PC の Orca をそのタブに切り替える
- 点滅を止めるため、前面のウィンドウを調べ、VS Code のウィンドウなら題名を読む
- 待ちや完了を知らせているセッションがあるあいだ、利用者がそのウィンドウを見たかを決めるため、同じく前面のウィンドウを調べ、最後にキーかマウスを操作してからの時間を Windows の API（`GetLastInputInfo`）で読む。分かるのは時刻だけで、何を操作したかは読まない。保存しない。知らせたあとに操作があったときは、そのセッションのウィンドウを 1 回だけ調べる（上の、コンソールのウィンドウと Orca のプロセスの調べ方と同じ）
- 通知の送り元に `andon` の名前とアイコンを出すため、`HKCU\Software\Classes\AppUserModelId\tbshiki.andon` に表示名と、`andon.png` の場所を書く
- ウィンドウの位置と大きさ、「常に手前」、テーマ、縦表示か横並びか、外部デバイスに表示するか、リミットを出すか、ターミナルのセッションと Orca のセッションの扱い、選んだ Orca のペアリング先の ID を、`HKCU\Software\tbshiki\andon` に書き、起動したときに読む（数値と、ペアリング先の ID の並びだけ。読めない値は使わない）。バージョン 0.3.2 の「Orca のセッションも通知する」の値は、引き継ぐために読む（書かない）
- テーマを「Windows に合わせる」にしているときは、Windows のアプリ モード（`HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize` の `AppsUseLightTheme`）を読む（書かない）
- トレイのメニューの「ログオン時に起動」を選んだときだけ、スタートアップのフォルダに `andon.lnk`（スタートメニューの `andon` のショートカットの写し）を作る、または消す。あわせて、タスク マネージャーの有効・無効の記録（`HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder` の値 `andon.lnk`）を消す。インストールした andon だけが行い、clone から動かしている andon は行わない
- トレイのメニューの「外部デバイスに表示する」を選んだときだけ、表示中のセッションの状態・名前・フォルダ・状態が変わった時刻と、セッションを見分ける ID を、`%LOCALAPPDATA%\andon\device\state.json` に書く（プロンプトや返事の中身は書かない）。状態が変わったときだけ、一時ファイル経由で置き換える。チェックを外したときと、andon を終了するときに、一時ファイルと合わせて消す。ファイルを読む側が開いていて消せなかったときは、読む側が閉じたあとか、次に起動したときに消す。ネットワークには送らない
- 同じメニューを選んでいるあいだだけ、`andon-device-bridge.ps1`（ブリッジ）を Windows PowerShell 5.1 の別のプロセスで動かす。チェックを外したときと、andon を終了したときに止める。ブリッジが行うのは次のことだけで、ネットワークには通信しない
  - Espressif の USB 機器（VID 303A）の COM ポートを Windows（`Win32_PnPEntity`）に問い合わせて探し、開いて、名乗りを求める 1 行（`{"t":"who"}`）を 8 秒のあいだ 1 秒ごとに送る。決まった形で答えた機器にだけ、`state.json` の中身と PC の時刻を送る。答えは機器の自己申告で、認証ではない。andon の端末のふりをする機器を自分の PC に挿せば、その機器にもセッションの名前やフォルダが届く
  - 機器から受け取ったものは、名乗りを探すのにだけ使い、実行しない
  - `%LOCALAPPDATA%\andon\device\bridge.log` に、起動・終了、COM ポートの番号、機器の名前、エラーの文を書く（1MB を超えたら空にする）。セッションの名前やフォルダは書かない
  - 名前付きのイベント `Local\andon-device-bridge-stop` の合図を受けたら終了する（同じ Windows のセッションのプロセスなら、ブリッジを終了できる）
- 名前付きのイベント `Local\andon-exit` の合図を受けたら終了する（同じ Windows のセッションのプロセスなら、andon を終了できる）
- 起動して少し後と、その後 1 日 1 回、`https://api.github.com/repos/tbshiki/andon/releases/latest` を取得して、新しいバージョンがあるかを確かめる。送るのは普通の HTTP の要求（User-Agent は `andon/<バージョン>`）だけで、セッションやファイルの情報は送らない。`-NoUpdateCheck` を付けたときと、`andon.ps1` の隣に `.git` があるときは確かめない
- アップデートするかを尋ねる画面（通知のクリックか、ウィンドウの下端かトレイの「アップデート」で出る）で「アップデートする」を選んだときだけ、そのバージョンの `andon-<バージョン>.zip` を、このリポジトリの Release から落とす。使うのは、公開済みで immutable の Release だけ。zip が、Release が示す sha256 と同じかを確かめてから一時フォルダ（`%TEMP%\andon-update-*`）に展開し、新しいバージョンの `install.ps1` を実行するコンソールを開いて、andon は終了する

andon が自分でネットワークに通信するのは、上の GitHub だけです。GitHub にはログインせずに問い合わせ、認証情報は読みません。「Claude と Codex のリミットを出す」を選んだときは、andon が起動した `claude` と `codex` が、それぞれ自分のログイン情報で Anthropic と OpenAI へ通信します。andon は、そのログイン情報を読みません。Orca の CLI は、ふつうは繋ぎ先を指定せずに動かし、CLI の既定（ふつうは同じ PC で動いている Orca）に任せます。「Orca のリモートを出す」でペアリング先を選んだときだけ、そのペアリング先を指定して動かし、CLI がそのマシンへ通信します。

`install.ps1` が行うのは次のことだけです。ネットワークには通信しません。管理者の権限を求めません。

- 同じフォルダにある `andon.ps1`・`install.ps1`・`install.cmd`・`README.txt`・`andon.ico`・`andon.png`・`LICENSE`・`andon-codex-hook.ps1`・`andon-device-bridge.ps1`・`andon-claude-hook.ps1` を `%LOCALAPPDATA%\Programs\andon` に置き、ダウンロードした印（Mark of the Web）を外す
- スタートメニューに、andon を起動するショートカットを作る。スタートアップのショートカットは、アップデートのときにあれば書き直す（新しくインストールするときは作らない）
- Windows の「インストールされているアプリ」に andon を登録する（`HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\tbshiki.andon`）。登録するアンインストールのコマンドは、cmd.exe を通さず、Windows PowerShell 5.1 を絶対パスで起動して `install.ps1 -Uninstall -PauseOnError` を実行する
- 動いている andon を終了する。合図を受けられない古いバージョンは、`andon.ps1` を `-File` で動かしている PowerShell のプロセスを止める
- `-Uninstall` を付けたときは、Claude Code の `settings.json` と Codex の `hooks.json` から andon の hook を消し（ほかの設定と hook は残す）、`%LOCALAPPDATA%\andon` を消す。あわせて、これらと、andon と Windows が作ったレジストリのキーと値（`AppUserModelId\tbshiki.andon`、`Notifications\Settings\tbshiki.andon`、`Uninstall\tbshiki.andon`、`StartupApproved\StartupFolder` の `andon.lnk`、設定の `Software\tbshiki\andon`。`Software\tbshiki` は、ほかに何もなければ消す）を消す

`install.cmd` は、同じフォルダの `install.ps1` を、Windows PowerShell 5.1 を絶対パスで起動して実行するだけです。失敗したときだけ、閉じる前にキーを待ちます。
