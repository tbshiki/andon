# Orca sessions

[Orca](https://github.com/stablyai/orca) is an app that runs Claude Code and Codex in terminal panes. andon lists the sessions in Orca panes on this PC, and can also list those on paired Orca servers.

- [Orca on this PC](#orca-on-this-pc)
- [Orca remotes](#orca-remotes)
- [How it works](#how-it-works)
- [Limitations](#limitations)

## Orca on this PC

Sessions in Orca panes appear in the list like any other session. Codex sessions need the [setup for Codex](codex.md#set-up).

- **Notifications:** at first, andon shows Orca sessions without Windows notifications, because Orca has its own. To change this, choose **Sessions and notifications → Orca sessions** (セッションと通知 → Orca のセッション) in the tray menu. See [usage.md](usage.md#choosing-which-sessions-to-show).
- **Clicking a session** brings the Orca window to the front and switches to the session's tab. If two or more agents of the same kind (Claude Code or Codex) run in the same worktree, andon cannot tell which tab it is, and only brings the window to the front.

## Orca remotes

andon can also show the Claude Code and Codex sessions that run on another machine through a paired Orca server. This is off at first.

1. Start Orca on this PC.
2. Right-click andon's icon in the notification area, open **Sessions and notifications → Show Orca remotes** (セッションと通知 → Orca のリモートを出す), and choose a paired server. Choose **Yes** (はい) in the confirmation dialog.

To stop, uncheck the server in the same menu.

andon then runs Orca's CLI (`orca worktree ps --environment <server ID> --limit 500 --json`) at intervals to read the sessions on that server.

- **Network:** the CLI connects from this PC to the paired server, using the connection that Orca saved when you paired it.
- **How often:** every 10 seconds while a session is running or waiting, and every 60 seconds otherwise. andon can therefore be up to 10 seconds late in noticing a wait or a finished session, and a session started while nothing was running can take up to 60 seconds to appear.
- **Only while Orca's window is open:** if you exit Orca or hide it in the notification area, andon stops reading, and the remote sessions disappear from the list. andon never starts Orca.
- **Names:** the session is shown as `project : workspace` and the folder as `server: path`. If a workspace has two or more sessions, andon adds `(1)`, `(2)`, and so on, in the order of Orca's pane IDs. This can differ from the order of the tabs, and can change when sessions start or end.
- **Clicking** a row or a notification brings Orca on this PC to the front and switches to the session's tab.
- **Notifications** follow **Orca sessions** (Orca のセッション), as for sessions on this PC. While it is set to **Hide** (表示しない), andon does not read the servers and you cannot open **Show Orca remotes**. Your chosen servers are kept.
- **Privacy:** the CLI's output also contains text from prompts and replies. andon uses only the status, the kind of agent, the pane ID, the project and workspace names, the path, and the time the status changed. It discards the rest and does not save it.

## How it works

**Finding Orca sessions.** When a session first appears, andon follows its parent processes once. If it reaches `Orca.exe` before VS Code, it is an Orca session, even if no Orca window is visible. A session in a VS Code that was started from an Orca pane is a terminal session.

**Switching tabs.** After bringing the Orca window to the front, andon runs the CLI in the folder of that `Orca.exe` (`resources\bin\orca.exe`; `PATH` is not used).

- It reads the terminals with `orca terminal list --json` and looks for the deepest worktree that contains the session's working directory. If exactly one terminal there has the same kind of agent (`agentIdentity`), it switches with `orca terminal switch`.
- andon does not wait for the CLI, and stops it after 5 seconds. The window is then in front, but the tab is not switched. The same happens if the list was cut off (`truncated`) or if a terminal handle contains anything other than letters, digits, `_`, `.`, `:`, and `-`.
- andon does not pass environment variables that start with `ORCA_` to the CLI. Otherwise, an andon started from an Orca pane would pass on that pane's values.
- andon does not read Orca's internal files.

**Reading remotes.** andon runs `orca worktree ps --environment <ID> --json` in the background for each server you chose.

- The status comes from `state`: `working` is running, `waiting` is waiting (for permission, if Orca sees the agent as blocked), `done` is finished, and `idle` is idle. An unknown state is shown under its own name, without a notification.
- Only agents of the kinds `claude` and `codex` are shown, without those started by another session.
- A session counts as newly finished when the time of its last change is different from before, so that andon does not miss work that starts and finishes between two reads. This time comes from the server's clock, so andon uses it only for this comparison. The elapsed time starts when andon noticed the change.
- Sessions that had already finished when andon started are shown as idle, because andon does not know when they finished.
- If the CLI does not answer within 15 seconds, andon stops it and waits 60 seconds. After three failures in a row, the server's sessions disappear until andon can read them again.
- andon uses server IDs, pane IDs, and terminal handles only if they consist of letters, digits, `_`, `.`, `:`, and `-`. It removes control characters from names and paths.
- To choose the tab, andon matches the agent's `paneKey` with the `tabId` and `leafId` from `orca terminal list --environment <ID> --json`, then runs `orca terminal switch --terminal <handle> --environment <ID>`.
- The names in the menu come from `orca environment list --json`. This reads the servers that Orca has saved and should not contact them, though this has not been tested with an unreachable server.

## Limitations

- If there are two Orca windows, either one may come to the front.
- If Orca runs an agent as a chat instead of in a terminal, andon only brings the window to the front.
- Sessions that Orca opened on another machine over SSH are not shown.
- A paired server with more than 500 workspaces cannot be read, and its sessions do not appear.
- Remote waits other than permission requests appear only as "waiting" (待ち).
- andon relies on the CLI's `--json` output. If an Orca update changes it, andon may only bring the window to the front, or remote sessions may disappear. Other sessions are not affected.
