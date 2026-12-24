andon: Install and update

日本語の説明は、このファイルの後半にあります。

andon is a small tool for Windows. It lists your Claude Code and Codex sessions with their status
(running, waiting for permission, waiting for an answer, finished), and one click brings the window
of a session (VS Code, Windows Terminal, and others) to the front.
Sessions started from cmd or PowerShell are listed too, not only those in VS Code.
To list Codex (OpenAI's Codex CLI) sessions, open the tray menu and choose
"Claude and Codex" > "Show Codex sessions". You can use andon with Codex alone, without Claude Code.
"Usage" > "Show usage limits" shows how much of your 5-hour and weekly limits you have used.
andon follows the display language of Windows. To choose Japanese or English yourself, open the tray
menu and choose "View" > "Language (言語)".
For more, see the README on GitHub.
https://github.com/tbshiki/andon


* Install and update

1. Right-click the zip, choose "Extract All", and extract it.
   If you open install.cmd inside the zip without extracting it, some zip programs stop with
   "install.ps1 was not found". Extract the zip first.
2. Double-click install.cmd in the extracted folder.
3. If "Open File - Security Warning" appears, choose "Run".
   Windows shows it when you open a file that was downloaded from the internet.
4. andon starts, and its window opens at the bottom right of the screen.
   Its icon appears in the notification area (system tray).

To update to a new version, do the same.
While andon (0.1.1 or later) is running, it also tells you when a new version is available. You can
then update from the bottom of the andon window or from "Update to v..." in the tray menu.

You do not need administrator rights, and the installer does not connect to the internet.
If something goes wrong, the black window shows the reason and stays open until you press a key.


* Where andon is installed

andon is installed in %LOCALAPPDATA%\Programs\andon and runs from there.
The Start menu gets an entry named "andon".
To start andon when you sign in to Windows, right-click the tray icon and choose "Start at sign-in".
You can delete the zip and the extracted folder after installing.


* Uninstall

Open Windows Settings > Apps > Installed apps ("Apps & features" in Windows 10), choose andon, and
click "Uninstall". In Windows 11, "Uninstall" is in the "..." menu to the right of andon.


* Check that the zip is genuine

Download andon only from the Releases page on GitHub.
https://github.com/tbshiki/andon/releases

With the GitHub CLI (gh), you can check, before extracting it, that the zip is the one in the release.
If the zip is named andon-0.2.0.zip, run this in the folder that contains it.

  gh release verify-asset v0.2.0 andon-0.2.0.zip -R tbshiki/andon


----------------------------------------------------------------------

andon のインストール・アップデート

andon は、Claude Code や Codex のセッションの状態（実行中・許可待ち・質問待ち・完了）を一覧し、
クリックでそのセッションのウィンドウ（VS Code や Windows Terminal など）を前面に出す、
Windows 向けの小さなツールです。
VS Code のほか、cmd や PowerShell で起動したセッションも一覧に出ます。
トレイのメニューの「Claude と Codex」→「Codex の状態を出す」で、Codex（OpenAI の Codex CLI）のセッションも一覧に出せます。
Claude Code がなくても Codex 単独で使えます。
「利用状況」→「Claude と Codex のリミットを出す」で、5 時間や週のリミットの使用率も出せます。
andon の言語は、Windows の表示言語に合わせます。トレイのメニューの「表示」→「言語 (Language)」で、日本語か英語を選べます。
使い方と詳しいことは、GitHub の README にあります。
https://github.com/tbshiki/andon


■ インストール・アップデート

1. zip を右クリックして「すべて展開」を選び、展開します。
   展開しないまま zip の中の install.cmd を開くと、zip を開くアプリによっては
   「install.ps1 was not found」と出て止まります。そのときは、先に展開してください。
2. 展開したフォルダの install.cmd をダブルクリックします。
3. 「開いているファイル - セキュリティの警告」が出たら、「実行」を押します。
   インターネットから落としたファイルを開くときに、Windows が出す確認です。
4. andon が起動し、画面の右下にウィンドウが開きます。
   通知領域（タスクトレイ）にもアイコンが出ます。

新しいバージョンにアップデートするときも、同じ手順です。
andon（0.1.1 から）が動いていれば、新しいバージョンが出たときに andon が知らせ、
andon のウィンドウの下端や、トレイのメニューの「アップデート」からもアップデートできます。

管理者の権限は要りません。インターネットにも接続しません。
失敗したときは、黒い画面に理由が出て、キーを押すまで閉じません。


■ andon がインストールされる場所

andon は %LOCALAPPDATA%\Programs\andon にインストールされ、そこから動きます。
スタートメニューに「andon」ができます。
ログオンしたときにも起動するには、トレイのアイコンを右クリックして「ログオン時に起動」を選びます。
展開したフォルダと zip は、インストールしたあと消してかまいません。


■ 消し方

Windows の「設定」→「アプリ」→「インストールされているアプリ」
（Windows 10 では「アプリと機能」）で andon を選び、「アンインストール」を押します。
Windows 11 では、andon の右の「…」から「アンインストール」を選びます。


■ 本物の zip か確かめる

andon は、GitHub の Release のページからだけ落としてください。
https://github.com/tbshiki/andon/releases

GitHub CLI（gh）があれば、落とした zip が Release のものと同じかを、展開する前に確かめられます。
zip の名前が andon-0.2.0.zip なら、zip のあるフォルダで次を実行します。

  gh release verify-asset v0.2.0 andon-0.2.0.zip -R tbshiki/andon
