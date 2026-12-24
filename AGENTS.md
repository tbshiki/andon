# AI 開発ガイドライン

このファイルは、このリポジトリで作業する AI への共通指示の正典です。

## プロジェクト概要

- andon は、Claude Code の対話セッションの状態（実行中・許可待ち・質問待ち・完了）を一覧し、クリックでそのセッションのウィンドウ（VS Code や Windows Terminal など）を前面に出す、Windows 向けの小さな GUI ツールである。
- 技術スタック: PowerShell + Windows Forms。Windows PowerShell 5.1 と PowerShell 7 の両方で動かす。ビルドはない。
- 状態の正本は公式の `claude agents --json` とする。Claude Code の設定ディレクトリ（既定は `~/.claude`）の内部ファイルは、変化の検知（ファイル名と更新時刻）にだけ使い、中身を解釈しない。内部の形式が変わっても定期取得で動き続けること（フェイルソフト）を必須とする。
  - 例外は 1 つだけ: `claude agents --json` が `busy` と返したセッションの `sessions/<pid>.json` の `status` を読み、ちょうど `shell`（返事が終わって裏のシェルだけが動いている。`claude agents --json` は `busy` にまとめて返す）なら、シェル実行中として扱う。ほかの値は使わない。読めないときや、ほかの値のときは `claude agents --json` に従う。ファイルの名前は PID から作り、`*.key` には触れない。
  - 会話の圧縮（compaction）のあいだの `busy` は、`claude agents --json` では利用者のターンと見分けられない。利用者がトレイのメニューで選んだときだけ、Claude Code の `settings.json` に andon の hook（`PreCompact` と `PostCompact` で `andon-claude-hook.ps1` を動かすもの）を足し、hook が書いた記録（`%LOCALAPPDATA%\andon\claude`）で、圧縮だけだった実行中を完了にしない。hook は、セッションの ID・圧縮の前と後の時刻・きっかけだけを書き、会話の中身や会話の記録の場所を書かず、何も出力せず、終了コードを 0 にする（圧縮を止めない）。`settings.json` は、文字のまま andon の hook のところだけを差し込み、外し、ほかを 1 文字も変えない。JSON として読めなければ触らない。記録がない、読めない、圧縮だけだったと言い切れないときは、`claude agents --json` のとおりに完了として知らせる（フェイルソフト）。
- Codex（OpenAI の Codex CLI）のセッションも一覧に出す。Codex の状態の正本は、Codex の hooks とする。利用者がトレイのメニューで選んだときだけ、`~/.codex/hooks.json` に andon の hook（`andon-codex-hook.ps1` を `async: true` で動かすもの）を足し、hook が書いた記録（`%LOCALAPPDATA%\andon\codex`）を andon が読む。hook は、セッションの ID・状態・作業フォルダ・ターンの ID・時刻・許可を求めたサブエージェントの ID とその時刻・Codex のプロセスだけを書き、プロンプトやコマンドの中身を書かず、何も出力しない。共有デーモンへの接続は既定でオフにする。接続順で OpenAI に伝わるアプリ名が変わり得ることを案内し、利用者が明示的にオンにした場合だけ、hook で確認した共有デーモンのセッションの許可待ち・質問待ちと、エラーで止まったことを補い、許可要求は、利用者を待っているかを確かめてから知らせる（確かめられなければ、hook のとおりに知らせる）。会話履歴を要求せず、切断時は hook の状態に戻す（エラーは、ターンが終わっているので、次の hook まで残す）。Codex の `config.toml` と、`~/.codex` の中の内部のファイルは読まない・書かない。
- Orca（ターミナルの区画で Claude Code や Codex を動かすアプリ）のリモート（ペアリングした Orca サーバー）のセッションも一覧に出す。その状態の正本は、Orca の CLI（`orca worktree ps --environment <ID> --json`）とする。利用者がトレイのメニューで選んだペアリング先だけを、この PC で Orca が動いているあいだだけ読む。CLI はこの PC からペアリング先へ通信するので、読む回数を抑える（実行中か待ちがあれば 10 秒ごと、なければ 60 秒ごと）。CLI の出力のうち使うのは、状態・エージェントの種類・区画の ID・プロジェクトと workspace の名前・パス・状態が変わった時刻だけで、プロンプトや返事の文字は使わず、保存しない。CLI が返す ID は形を確かめてから使う。andon は Orca を起動しない。Orca の内部のファイルは読まない。CLI の出力の形が変わっても、リモートのセッションが出なくなるだけで、ほかのセッションの表示は続くこと（フェイルソフト）を必須とする。
- Claude Code と Codex のリミット（5 時間や週の使用率）を、ウィンドウの下端に出せる。利用者がトレイのメニューで選んだあいだだけ、公式の `claude`（標準入力から `get_usage`）と `codex app-server`（`account/rateLimits/read`）を、5 分ごとに短く起動して聞く。ログイン情報のファイルやトークンは読まず、非公式の API に自分で送らない。プロンプトは送らない。使うのは、枠の種類・モデルの名前・使用率・リセットの時刻だけで、保存しない。Codex の共有デーモンにはつながない。起動した `claude` は `claude agents --json` に出るので、andon が決めたセッションの ID で見分けて、一覧と通知から除く。答えの形が変わっても、リミットが出なくなるだけで、セッションの表示は続くこと（フェイルソフト）を必須とする。
- 一覧は、USB で繋いだ外部デバイス（小型画面など）にも出せる。利用者がトレイのメニューで選んだあいだだけ、andon が状態を `%LOCALAPPDATA%\andon\device\state.json` に書き、別のプロセスのブリッジ（`andon-device-bridge.ps1`）が、名乗った端末にだけ USB シリアルで送る。送り方は `devices/protocol.md`、端末のプログラムは `devices/`（Release の zip には入れない）にある。ブリッジが落ちても、端末がなくても、andon の表示は続くこと（フェイルソフト）を必須とする。
- 公開リポジトリである。実在のパス、user 名、セッション名、メールアドレスなどの個人の値を、コード、テスト、文書、コミットメッセージに書かない。例には placeholder を使う。

## コミュニケーション

- ユーザーへの応答、進捗、検証結果は日本語で記述する。
- 不明点が軽微なら安全な仮定を明示して進め、結果に影響する判断だけを確認する。

## 作業規約

- 作業開始時に `git status --short` を確認し、既存の未コミット変更を保持する。
- `~/.claude/sessions/*.key`、`~/.claude/.credentials.json`、`.env`、鍵、トークンなどの秘密情報を読み取ったり、表示したり、コミットしたりしない。
- 既存の設計と設定を尊重し、タスクに無関係な変更を混ぜない。

## 表記

- README.md、SECURITY.md、`docs/`、`assets/README.md`、`devices/` の文書、Release のノート、Issue と PR の題は、英語で書く。画面の文字は、英語の画面に出るとおりに太字で書き、日本語は添えない（例: **Update**）。README は入口に絞り、細かい説明は `docs/` に書く。
- 画面、通知、`install.ps1` の文は、`andon-text.ps1` に日本語と英語を並べて持ち、ほかのファイルに直接書かない。`README.txt` は英語、日本語の順に書く。コードのコメントとブリッジのログは英語で書く。
- 利用者が読む日本語（andon の画面と通知、`install.ps1` のメッセージ、`README.txt`）では、「版」ではなく「バージョン」と書く。新しいバージョンに入れ替えることは、「更新」ではなく「アップデート」と書く。
- 利用者が読む日本語では、andon を「入れる」と書かず、「インストールする」と書く。andon が「入る」（入る場所など）は「インストールされる」と書く。新しく入れるときにも、アップデートのときにも使うもの（`install.cmd` など）は、「インストール・アップデート」と書く。「zip に入っている」のように、インストールの意味でないものは、そのままでよい。
- 「更新」は、状態の取り直し（画面の「更新 HH:mm:ss」）とファイルの更新時刻にだけ使う。andon は状態の取り直しを「更新」と表示しているので、入れ替えも「更新」と書くと、どちらの意味か分からなくなる。
- 利用者が読む日本語では、andon が「終わる」「終わらせる」と書かず、「終了する」と書く（「動いている andon を終了します」）。トレイのメニューの「終了」と揃える。セッションが終わる、`install.ps1` が何もせずに終わる、のように、andon のことでないものは、そのままでよい。
- この AGENTS.md と、コードのコメントや開発者向けのエラーでは、用語として「版」「入れる」「終わる」を使ってよい（「版を上げる」など）。

## ファイルエンコーディング

- 通常のテキストは UTF-8・LF。PowerShell スクリプト（`*.ps1`）は UTF-8 BOM 付き・CRLF で保存する。
- Windows PowerShell 5.1 は BOM なし UTF-8 をレガシーコードページとして読む。日本語のコメントが次の行を飲み込み、その行のコードが黙って消えることがある。PowerShell 7 では再現しないので、7 で動いても 5.1 で壊れる。
- この規約は `.editorconfig` と `.gitattributes` に定義してあるが、**AI やツールのファイル書き込みはこれらを適用しない**。`*.ps1` を新規作成・編集したら BOM と CRLF を自分で確認して直す。テストもこれを検査する。
- PowerShell 7 の `Set-Content -Encoding UTF8` は BOM を付けない。BOM 付きで書くには `-Encoding utf8BOM` か `New-Object Text.UTF8Encoding($true)` を使う。
- PowerShell からテキストを読む処理は `Get-Content` / `Select-String` に `-Encoding UTF8` を明示する。

## Git 運用

- このリポジトリの Git 運用（ブランチ作成、コミット、マージ）は AI が主体的に行ってよい。
- 基本の流れは「（必要なら作業用ブランチを作成）→ 英語でコミット」まで。タスクが完了しても、その場では `main` へマージしない。
- コミットメッセージは英語で書き、Conventional Commits 形式（`type: short description`）を使う。主な type は `feat`（機能追加）、`fix`（修正）、`docs`（文書）、`chore`（雑務・設定）、`refactor`（リファクタリング）、`test`（テスト）とする。マージのコミットは `chore: merge <ブランチ名>` とする。
- 例: `feat: show the waiting count on the taskbar`、`fix: window does not open for paths with spaces`、`chore: update AI development guidelines`、`chore: merge feat/waiting-count`
- コミットメッセージの末尾に、作業した AI の `Co-Authored-By:` 行を付ける。モデル名は実行中のモデルのものを使う。
- コミット後は、ユーザーから別途止める指示がない限り、作業ブランチをリモートへプッシュする。外部公開操作のため、実行環境の承認が必要な場合はその承認を求める。
- `main` へのマージは、これまでと異なるタスクを開始するタイミングで行う。次の依頼が現在の作業ブランチと無関係な場合、AI は現在の変更をコミット済みか確認し、作業ブランチを `main` へ `--no-ff` でマージしてから、新しい作業ブランチを作成して次の作業とコミットを行う。関連する続きの場合は、マージせず現在のブランチで継続する。
- マージ済みの作業用ブランチは削除してよい。
- tag の作成・プッシュは、通常のブランチプッシュとは別にユーザーへ確認する。
- コミット前に `git status --short` と対象ファイルを確認し、秘密情報と個人の値が含まれていないことを確かめる。

## 版

- 版は `andon.ps1` の `$script:AndonVersion` に `MAJOR.MINOR.PATCH` で書く。Release の tag は `v<版>` にする。
- 版は Release を出すときに上げる。コミットのたびには上げない。
- MAJOR は、ユーザーが決めたときに上げ、MINOR と PATCH を 0 に戻す。
- MINOR は、配るファイル（`install.ps1` の `Get-AndonPayload`）を増やしたとき、減らしたときに上げ、PATCH を 0 に戻す。
- 配るファイルの名前は、英数字と `.`・`_`・`-` だけにする（先頭は英数字）。zip に入れるのは直下だけで、フォルダは作らない。andon はトレイの「アップデート」で zip を展開する前に、項目の名前をこの形に限って確かめる。そのため、ほかの形の名前のファイルを足すと、それより古い andon はメニューからアップデートできなくなる。`andon.ps1` と `install.ps1` は、名前を変えない。`andon-codex-hook.ps1` も、名前を変えない（利用者の `~/.codex/hooks.json` に、インストール先のこのファイルのパスが書かれ、Codex はそのコマンドを信頼しているため）。`andon-claude-hook.ps1` も、名前を変えない（利用者の Claude Code の `settings.json` に、インストール先のこのファイルのパスが書かれるため）。
- PATCH は、配るファイルを直しただけのときに上げる。セキュリティの修正も含む。
- 1 回の Release に、配るファイルの追加（または削除）と更新の両方があれば、MINOR を上げる。
- 配らないファイル（テスト、CI、README など）だけを変えたときは、Release を出さず、版も上げない。

## Release

1. 前の Release からの、配るファイルの変更を見て、上の規則で版を決め、`andon.ps1` の `$script:AndonVersion` を上げてコミットする。
2. 作業用ブランチを `main` へ `--no-ff` でマージし、`main` を push して CI の成功を確かめる。
3. tag `v<版>` を作る前に、ユーザーに確認する。確認を得たら、`main` のそのコミットに `git tag -a v<版> -m "andon <版>"` で tag を付けて push する。
4. workflow `release`（`.github/workflows/release.yml`）が、tag のコミットでテストし、tag と `$script:AndonVersion` が一致するか、tag のコミットが `main` にあるかを確かめて、`andon-<版>.zip` を付けた下書きの Release を作る。zip の中身は `install.ps1` の `Get-AndonPayload`。
5. 下書きは AI が公開しない。ユーザーが GitHub で中身を確かめて公開する。公開すると、asset と tag は変えられなくなる。
   - 下書きのノートを AI が直すときは、`gh release edit v<版> --notes-file <ファイル>` を使う。`gh api` で `body` だけを送らない。GitHub の API は、`tag_name` を渡さない更新で Release から tag を外す。そのまま公開すると `untagged-…` という tag の Release になり、どの andon もアップデートを知らせない（0.2.2 で一度起きた。そのときは、Release と `untagged-…` の tag を消して、同じ版で出し直した）。
   - ノートを直したあと、下書きの `tag_name` が `v<版>` のままかを確かめてから、公開をお願いする。下書きの URL が `untagged-…` なのは普通のことで、見るのは `tag_name`。
   - 公開されたら、`releases/latest` の `tag_name` が `v<版>` かを確かめる。
6. workflow が失敗したときや、下書きのうちに誤りに気付いたときは、下書きと tag を消して（ruleset で admin だけができる）、直してから付け直す。公開したあとに誤りに気付いたときは、同じ版を作り直せないので、次の版を出す。

## GitHub の設定

- `main` は ruleset で保護している（force push と削除の禁止、PR のマージには CI の成功が必須）。admin は規則を迂回できるので、ローカルで `--no-ff` マージした `main` はこれまで通り push できる。
- `v*` の tag は ruleset（`release-tags`）で、作成・更新・削除を admin だけに限っている。Release は immutable releases を有効にしていて、公開したあとは asset と tag を変えられない。
- GitHub Actions で使える action は GitHub 製のものに限り、コミットの SHA での固定を必須にしている。action を追加・更新するときは `uses: owner/action@<コミットの SHA> # vX.Y.Z` の形で書く。tag で書くと CI が動かない。
- action の更新は Dependabot が PR で出す。CI の成功を確かめてからマージする。
- GitHub の設定を変える操作（ruleset、Actions の権限、セキュリティ機能）は外部に影響するので、変える内容を示してユーザーの承認を得てから行う。

## 実装と検証

- GUI に依存しない処理は、`andon.ps1` と `install.ps1` のドットソース境界（`if ($MyInvocation.InvocationName -eq '.') { return }`）より前に置き、テストから呼べるようにする。
- `install.ps1` は、実際の場所（`%LOCALAPPDATA%\Programs\andon`、スタートメニュー、スタートアップ、`HKCU`）に書き込み、動いている andon を終わらせる。AI は実行せず、ユーザーに実行するコマンドを示す。テストでは、場所を引数で変えられる関数だけを呼ぶ。
- 変更後は `tests/Test-Andon.ps1` を Windows PowerShell 5.1 と PowerShell 7 の両方で実行する。

  ```powershell
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Andon.ps1
  pwsh -NoProfile -File .\tests\Test-Andon.ps1
  ```

- GUI、`claude agents --json`、`code` コマンドに依存する部分はテストで確かめられない。触った場合は実際に起動して確かめ、確かめた操作を報告する。
- 最終報告には変更内容、実施した検証、検証できなかった項目と残るリスクを含める。
