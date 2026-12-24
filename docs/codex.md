# Codex sessions

andon can also list the sessions of Codex CLI (`codex`) and of the Codex extension for VS Code. You don't need Claude Code for this: if andon does not find `claude` when it starts, it only watches Codex.

- [Set up](#set-up)
- [What appears](#what-appears)
- [Shared daemon](#shared-daemon)
- [Clicking a Codex session](#clicking-a-codex-session)
- [Turning it off](#turning-it-off)
- [Troubleshooting](#troubleshooting)
- [How it works](#how-it-works)

## Set up

1. Right-click andon's icon in the notification area and choose **Claude and Codex → Show Codex status** (Claude と Codex → Codex の状態を出す). andon adds its hooks to Codex's hook settings (`~/.codex/hooks.json`), after copying the file to `hooks.json.andon-backup`. It does not change other hooks.
2. Start `codex` in a terminal, open `/hooks`, and trust andon's hooks (the ones that run `andon-codex-hook.ps1`). Codex does not run hooks that you have not trusted.
3. If you use the Codex extension, restart VS Code. The extension reads the hooks when it starts.

Sessions appear from the first event after that.

## What appears

| Status | When |
|---|---|
| Running | You sent a prompt |
| Permission requested (許可要求) | Codex asked for permission |
| Finished | The reply is finished |
| Idle | The session is waiting for your next prompt, or you interrupted it |

Waits for an answer and errors need the [shared daemon option](#shared-daemon).

- A `codex` in a terminal appears when you send the first prompt, and disappears about a minute after you exit it.
- Sessions in the Codex extension are hidden while they are idle, like those in the Claude Code extension.
- If two or more sessions in the same folder are listed, andon adds a number in the order of their IDs, such as `app #2`. The numbers can change when the number of sessions changes. Hover over a row to see what started the session and up to the last 8 characters of its ID.
- "Permission requested" means that Codex asked for permission. andon cannot see the moment you allow it, so the row stays red while the command runs. It goes back to running when the next model call of the same turn starts. If there is none, it changes when the reply finishes or is interrupted.
- Codex runs the same hook when requests go to its automatic reviewer (`approvals_reviewer = "auto_review"`). With hooks alone, andon cannot tell these apart, so it shows "permission requested" and notifies you even when you don't need to do anything. In folders you have not trusted, Codex does not ask for permission.
- Codex does not run a hook when a reply stops because of a usage limit or a network error. The session then stays "running" until you send the next prompt.

## Shared daemon

`codex` started normally in a terminal runs inside a daemon that its sessions share. andon can ask this daemon whether a session is really waiting for you. Check **Claude and Codex → Use the Codex shared daemon for waits and errors** (Claude と Codex → Codex の共有デーモンで待ちとエラーを補う). It is off by default.

> [!IMPORTANT]
> Depending on which app connects first, the app name that Codex reports to OpenAI can become andon until the daemon restarts.

With this option on:

- **Permission requests:** andon first checks whether Codex is waiting for you. If it is, andon shows "waiting for permission" and notifies you. It stays silent for requests that go to the automatic reviewer. While checking, for up to about 5 seconds, the session stays "running". If andon cannot find out, it shows "permission requested" and notifies you.
- **Subagents:** their requests are checked in the same way and appear on the row of the parent session. If andon cannot find out, "permission requested" stays until the parent session moves on.
- **Questions** appear as "waiting for an answer". After you answer or approve, the session goes back to running once Codex continues.
- **Errors** appear as "error" with a notification, and stay red until you send the next prompt, even if you turn the option off. In rare cases andon shows an error although the session has not stopped, for example when Codex rejects an interruption. It then changes to running or finished when the session moves on.

This covers only running and waiting sessions on the shared daemon that andon already knows from its hooks, and subagents that asked for permission. Sessions in the VS Code extension, and `codex` running on its own in a terminal, still rely on hooks alone.

The option needs `codex app-server proxy` to work on your PC. **Diagnose the Codex integration** (Codex の連携を診断する) shows whether andon is connected.

## Clicking a Codex session

- Usually the VS Code window that has the folder open comes to the front. This is also true for `codex` started normally in a terminal: it runs in the shared daemon, so andon cannot tell which terminal it belongs to.
- If `codex` runs in the terminal itself, without the daemon, as in an Orca pane, that terminal window comes to the front. In Orca, andon also switches to the tab.

## Turning it off

Choose **Show Codex status** again to uncheck it. andon removes only its own hooks.

Codex remembers which hooks you trust by their position in `hooks.json`. This has some side effects:

- If another app added hooks after andon's, removing andon's hooks moves them up, and Codex does not run them until you trust them again. andon warns you before it removes its hooks. Afterwards, start `codex` in a terminal, open `/hooks`, and trust the hooks that need review. Uninstalling andon does the same, but only tells you about it.
- If another app removes its own hooks, you may have to trust andon's hooks again.
- When andon adds its hooks again, for example because you now run it from another folder, it rewrites them in place and does not move other hooks.
- Codex's own record of trusted hooks (`[hooks.state.…]` in `~/.codex/config.toml`) stays. It does no harm.

An installed andon and one run from a clone use different hook paths. `hooks.json` keeps the hooks of the one where you checked this last.

## Troubleshooting

- **No Codex sessions appear:** start `codex` in a terminal, open `/hooks`, and check that andon's hooks are trusted.
- **Repair the Codex integration** (Codex の連携を修復する) **is in the menu:** some hooks are missing. Choose it to add them, and trust the new ones in `/hooks`. Existing hooks and session records are kept. Going back from "permission requested" to "running" needs a Codex version that supports `PreModelRequest`.
- **To see the details,** choose **Diagnose the Codex integration**. It shows the number of hooks, missing events, the time of the latest record, the number of sessions, and the number of read errors. It cannot show whether the hooks are trusted.

## How it works

Codex runs the commands in its hook settings at each event. andon's hook (`andon-codex-hook.ps1`) writes the state of each session to `%LOCALAPPDATA%\andon\codex\<session ID>.json`. andon looks at the names and modification times in that folder every second and reads the files that changed.

| Event | Status |
|---|---|
| `SessionStart` | Idle |
| `UserPromptSubmit` | Running |
| `PermissionRequest` | Permission requested |
| `PreModelRequest` in the parent session, same turn | Back to running after a permission request |
| `Stop` | Finished |
| `Interrupt` | Idle, already read |
| `SessionEnd` | Removed from the list |

andon does not use the events for each tool call (`PreToolUse`, `PostToolUse`).

- **No effect on Codex:** the hooks are added with `async: true`. Codex does not wait for them, except for up to 3 seconds at `SessionEnd`. They cannot take part in decisions such as permissions, and they print nothing.
- **What is recorded:** the session ID, status, working directory, turn ID, times, the subagents that asked for permission and when (the latest 8, removed when the parent's turn ends), and the Codex process that runs the session (its ID, start time, and whether it belongs to the VS Code extension). Prompts, commands, and replies are not recorded. The hook finds the Codex process by following its own parent processes at the first event and when a session is resumed, and tries again at the next event if it cannot find it.
- **Order of events:** hooks run in the background and can arrive out of order. An event older than the record is ignored. When a session ends, its record is replaced by a mark with only the ID and the time. Older events do not bring the session back, and neither do finished, permission, or interruption events within 2 seconds after the end. andon deletes the mark after 5 minutes. A `SessionStart` that comes with the first prompt counts only if there is no record yet.
- **Cleaning up:** andon deletes the record when the Codex process has ended (the start time tells it apart from a new process with the same ID), or 24 hours after the last event. A record is kept longer while its `codex` is still running on its own in a terminal.
- **Shared daemon:** andon reads the state of the sessions and subagents through `codex app-server proxy` with `thread/read` (`includeTurns: false`), when the daemon reports a change and every 30 seconds. If the connection is lost, andon goes back to what the hooks say, except that errors stay, and reconnects while there are sessions to check. The state `systemError` is shown as an error until the next hook arrives.

If a Codex update changes the hooks or their events, Codex sessions may disappear or show the wrong status. Claude Code sessions are not affected.
