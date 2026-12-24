# andon

<img src="assets/andon-192.png" alt="A stack light with three colored lenses and a cat on each: alert on red, lively on yellow, asleep on green" width="96">

A small window for Windows that **lists your Claude Code and Codex sessions, puts the ones waiting for you at the top, and takes you to a session's window with one click**.

Instead of checking every window to see what has finished, you see it in one place. andon lists sessions in VS Code (the integrated terminal and the extension panels), Windows Terminal, cmd and PowerShell windows, and [Orca](https://github.com/stablyai/orca). It is named after the andon boards in factories, which light up when a station needs help.

> [!NOTE]
> andon's window, menus, and notifications are in Japanese only for now. Where you need to find something on the screen, these documents add the Japanese text in parentheses or in an "On screen" column.

This README describes the latest version. For an older version, read the README at that version's [tag](https://github.com/tbshiki/andon/tags).

## What it shows

| Status | On screen | Color | Meaning |
|---|---|---|---|
| Waiting for permission | 許可待ち | Red | Claude or Codex needs your approval |
| Waiting for an answer | 質問待ち | Red | Claude or Codex asked you a question |
| Error | エラー | Red | A Codex session stopped because of an error, such as a usage limit. Shown only with the [shared daemon option](docs/codex.md#shared-daemon) |
| Finished | 完了 | Yellow | The reply is finished and you have not looked at it yet |
| Running | 実行中 | Green | Running a tool or writing a reply |
| Shell running | シェル実行中 | Pale green | The reply is finished and read, but a background shell, such as a build, is still running |
| Idle | 待機 | Gray | Waiting for your next prompt |

The icon in the notification area is red if a session you have not looked at yet is waiting, yellow if one has finished, green if every session is running, and gray otherwise. When a session starts waiting or finishes while you are in another window, andon also shows a Windows notification.

## Requirements

- Windows 10 or 11, with Windows PowerShell 5.1 or PowerShell 7
- Claude Code, Codex CLI, or both. The versions andon was tested with are in [docs/how-it-works.md](docs/how-it-works.md#tested-configurations). Codex sessions appear after a [short setup](docs/codex.md)
- VS Code is optional. andon uses it to open sessions that run in VS Code

## Install

You don't need administrator rights.

1. Download `andon-<version>.zip` from the [latest release](https://github.com/tbshiki/andon/releases/latest). Only download andon from the Releases page of this repository: the installer runs with a double-click, so a fake zip from somewhere else would run just as easily.
2. Optional: before you extract the zip, check with the [GitHub CLI](https://cli.github.com/) that it is the one from the release.

   ```powershell
   gh release verify-asset v<version> .\andon-<version>.zip -R tbshiki/andon
   ```

3. Right-click the zip, choose "Extract All", and extract it.
4. Double-click `install.cmd` in the extracted folder. If an "Open File - Security Warning" dialog appears, click "Run".

andon opens at the bottom right of the screen and puts an icon in the notification area. You can then delete the zip and the extracted folder. If the install fails, the console shows why and stays open until you press a key.

To install from PowerShell instead, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<extracted folder>\install.ps1"
```

What the installer does, startup options, and running from a clone are in [docs/install.md](docs/install.md).

## Everyday use

- **Go to a session:** click its row, or click the notification. The session's window comes to the front.
- **Clear yellow and red:** clicking a row marks it as read. So does using the session's window yourself. A finished session becomes idle, and a waiting one turns a paler red until you answer it. **Mark all as read** (すべて既読) marks every row.
- **Ignore a session:** right-click its row and choose **Ignore** (無視する). It moves to the bottom in gray and no longer notifies you.
- **Hide or show the window:** closing or minimizing the window hides it. Click the icon in the notification area to bring it back. To quit andon, right-click the icon and choose **Exit** (終了).
- **Keep the icon visible:** Windows 11 hides new icons behind `^` at first. Drag the icon from there to the taskbar.

Right-click the icon in the notification area to change settings.

| Menu | On screen | What you can set |
|---|---|---|
| View | 表示 | Theme, horizontal layout, folder name only |
| Usage | 利用状況 | Show Claude and Codex limits, show remaining |
| Sessions and notifications | セッションと通知 | Which sessions to show and notify for, Orca remotes, dev servers |
| Claude and Codex | Claude と Codex | Claude's compaction, Codex sessions, the shared daemon |
| Show on an external device | 外部デバイスに表示する | Show the list on a [small USB screen](devices/README.md) |
| Start at logon | ログオン時に起動 | Start andon when you sign in to Windows |

Each setting is explained in [docs/usage.md](docs/usage.md).

## Update

andon checks GitHub for a new version once a day and tells you when there is one. Click the notification, or **Update (v\<version>)** (アップデート) in the window or the tray menu. Then choose **Update** (アップデートする). andon never updates without asking.

You can also update by hand: download the new zip and double-click its `install.cmd`. Version 0.1.0 can only be updated this way.

## Uninstall

In Windows, open Settings → Apps → Installed apps ("Apps & features" on Windows 10), choose andon, and click "Uninstall". From PowerShell, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\Programs\andon\install.ps1" -Uninstall
```

This also removes andon's settings and the hooks it added to Claude Code and Codex. The full list is in [docs/install.md](docs/install.md#uninstall).

## Limitations

- andon brings a window to the front, but it cannot choose a terminal tab inside it. Orca is the exception: andon also switches to the tab when it can tell which one it is.
- Clicking a Codex session usually opens the VS Code window for its folder, not the terminal that `codex` was started from.
- Very short replies can finish between two checks, and andon then misses that they finished.
- andon does not run where Group Policy requires signed scripts (`AllSigned`) or blocks scripts (`Restricted`), or where PowerShell runs in Constrained Language Mode.

More are listed in [docs/how-it-works.md](docs/how-it-works.md#limitations).

## More documentation

- [docs/usage.md](docs/usage.md): the list, notifications, and every setting
- [docs/install.md](docs/install.md): installing, startup options, uninstalling, and running from a clone
- [docs/codex.md](docs/codex.md): Codex sessions
- [docs/orca.md](docs/orca.md): Orca sessions, on this PC and on paired servers
- [docs/how-it-works.md](docs/how-it-works.md): how andon finds out what it shows, and its limitations
- [devices/README.md](devices/README.md): showing the list on a small USB screen

## Security

[SECURITY.md](SECURITY.md) lists everything andon reads, writes, starts, and sends. Please report vulnerabilities privately as described there, not in a public issue.

## License

[MIT](LICENSE)
