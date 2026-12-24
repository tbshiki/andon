# How andon works

How andon finds out what it shows, and where that has limits. For a list of everything andon reads, writes, starts, and sends, see [SECURITY.md](../SECURITY.md). Codex and Orca have their own pages: [codex.md](codex.md#how-it-works) and [orca.md](orca.md#how-it-works).

- [Session status](#session-status)
- [Finding the window](#finding-the-window)
- [Claude's compaction](#claudes-compaction)
- [Usage limits](#usage-limits)
- [Starting, exiting, and updating](#starting-exiting-and-updating)
- [Limitations](#limitations)
- [Tested configurations](#tested-configurations)

## Session status

**The source** is the official `claude agents --json`. For each interactive session it returns a `status` (`busy`, `waiting`, or `idle`) and, if the session is waiting, the reason (`waitingFor`).

**Noticing changes.** One call takes about 0.3 seconds of CPU time, so andon does not call it all the time. Claude Code rewrites `~/.claude/sessions/<pid>.json` whenever a status changes. andon looks at the names and modification times of these files every second (`-ScanMs`) and calls `claude agents --json` only when something changed, or after 30 seconds (`-FallbackSec`). It never touches the `*.key` files in the same folder. If `CLAUDE_CONFIG_DIR` is set, andon looks there.

**Shell running.** When a reply is finished but a background shell is still running, `claude agents --json` returns `busy`, while Claude Code writes `shell` as the `status` in the session's file. This is not documented; it was confirmed with Claude Code 2.1.332. andon therefore reads that file, but only for sessions reported as `busy`, and uses nothing but `status`. If it is exactly `shell`, andon shows the session as "shell running". If the file cannot be read or has another value, the session is running, as `claude agents --json` says.

**Dev servers.** Only while a session has a shell running, andon reads the list of processes (ID, parent ID, name, start time) and the IDs of the processes that listen on TCP ports.

- If the session has at least one background shell, and every one of them has a listening process below it, only dev servers are running.
- Background shells are `bash.exe`, `sh.exe`, `pwsh.exe`, and `powershell.exe` directly below the session's process, and `cmd.exe` with `pwsh.exe` or `powershell.exe` below it. A `cmd.exe` that runs `node` or similar, such as an MCP server started with `cmd /c npx …`, does not count.
- A process that started before its parent is not treated as a child, because its parent's ID was reused.
- andon does not use port numbers, addresses, or command lines for this.

**Extension panels.** `claude agents --json` returns `kind: interactive` for both terminals and extension panels. When a session first appears, andon checks once whether its command line contains `--input-format stream-json`, which means that it is a panel.

## Finding the window

**Terminals.** andon starts from the session's process and follows its parents to the first one that has a console window. If conhost draws the console, that is the window. For Windows Terminal and the integrated terminal of VS Code, it is the owner of the hidden console window. If this is not a VS Code window, andon brings it to the front.

- andon does not decide by parent processes alone. A shell that you opened in another window from a VS Code terminal has VS Code as an ancestor, but is shown in the other window.
- It follows only parents that started before the child, so that a reused process ID does not lead to an unrelated window. If it reaches VS Code on the way, as with an extension panel, the session belongs to VS Code.
- The console window of an Orca pane has no owner. andon then keeps following the parents until it reaches an `Orca.exe` with a visible window.
- For Codex, andon does this only if the recorded process is a `codex.exe` in a terminal, not the shared daemon or the VS Code extension, and its start time matches.
- Background sessions, whose `kind` is not `interactive`, are not looked up.
- Windows may refuse to bring another window to the front while andon is not in front, for example when you click a notification. andon then attaches to the input of the front window for a moment and tries again.

**VS Code.** For sessions in VS Code, and for sessions whose terminal is unknown, andon passes a workspace or folder to VS Code. If a window already has it open, VS Code brings that window to the front. andon chooses, in this order:

1. the nearest `*.code-workspace`, going up from the working directory to the root of the repository
2. a `*.code-workspace` in the parent folder of the repository, or in a folder next to the repository, whose `folders` lists the repository or a folder in it that contains the working directory (a multi-root workspace). If there are several, the one that lists the folder nearest to the working directory
3. the root of the repository, or the working directory if it is not in a git repository

A workspace above the root of the repository is used only if its `folders` lists the repository, so that andon does not open an unrelated one. Listing a whole parent folder, such as `..`, does not count. Worktrees made by Claude Code (`<repo>\.claude\worktrees\<name>`) count as the original repository.

andon starts `Code.exe` directly, because the `code` command goes through `cmd.exe`, which would expand `%VAR%` in a path. It uses `code.cmd` only if it cannot find `Code.exe`. Without VS Code, andon brings an existing VS Code window to the front as it is, and only marks sessions with an unknown window as read.

## Claude's compaction

During a compaction, `claude agents --json` returns `busy`, as for any other work. If you checked **Don't show Claude's compaction as finished** (Claude の圧縮を「完了」にしない), andon tells them apart with hooks.

- `andon-claude-hook.ps1` runs at `PreCompact` and `PostCompact`. It writes only the session ID, the times before and after the compaction, and the trigger (`manual` or `auto`) to `%LOCALAPPDATA%\andon\claude\<session ID>.json`. It does not write the conversation, the location of its transcript, or the working directory. It prints nothing and always exits with code 0, so it never stops a compaction.
- When an idle session, or one with only a shell running, starts running, andon remembers the previous status. If the compaction started around that moment (from 5 seconds before andon last saw the session not running, to 2 seconds after it saw it running), andon keeps showing the previous status.
- If the session stops running within 5 seconds after the compaction, there was only a compaction, and andon does not notify you. If it takes longer, or if the record is missing or cannot be read, the session is shown as finished. If the end of the compaction is never recorded, the session is shown as running 2 minutes after the compaction started.
- Records are matched by the `sessionId` from `claude agents --json`, and deleted after 24 hours.
- andon edits `settings.json` as text, inserting and removing only its own hooks. It does not touch a file that it cannot read as JSON, or that something else changes at the same moment.

## Usage limits

If you checked **Show Claude and Codex limits** (Claude と Codex のリミットを出す), andon starts `claude` and `codex`, asks through standard input, and uses only the limits' names, the percentages, and the reset times. It closes standard input when it has the answer, and stops the process after 20 seconds without one.

- **Claude Code:** `claude -p --input-format stream-json --output-format stream-json`, with one line that asks for `get_usage` (tested with 2.1.354). The conversation is not saved (`--no-session-persistence`), and your settings, such as hooks and plugins, and MCP servers are not loaded (`--setting-sources ""`, `--strict-mcp-config`). For the 1 to 2 seconds that it runs, this `claude` is in `claude agents --json` as an idle session. andon chooses its session ID (`--session-id`) and leaves it out of the list.
- **Codex:** `codex app-server`, with `initialize` and `account/rateLimits/read` (tested with 0.177.4). andon does not connect to the shared daemon for this.
- andon asks again after 5 minutes, or just after a limit resets if that is earlier. After a failure, it waits 5 to 30 minutes.

## Starting, exiting, and updating

- **Start at logon** is checked if Startup has an andon shortcut and Task Manager has not disabled it. Checking it copies the Start menu shortcut to Startup and deletes the state that Windows recorded for Task Manager. Unchecking it deletes both. Windows keeps that state even when the shortcut is gone, so an old "disabled" would otherwise apply to a new shortcut.
- **Exiting for an update or uninstall:** `install.ps1` signals the named event `Local\andon-exit` and waits until the mutex `Local\andon`, which prevents a second andon, is gone. Without waiting, the new andon would take itself for a second one and exit. Old versions that do not know the signal are stopped by ending the PowerShell process that runs `andon.ps1` with `-File`; their icon stays until you move the mouse over it.
- **Checking for updates:** andon asks the GitHub API for `releases/latest` without blocking the window, and asks again after a day, or after an hour if it failed. It ignores drafts, pre-releases, and releases that are not immutable.
- **Checking the zip:** andon downloads only `andon-<version>.zip` from the release of that tag in this repository. It checks the SHA-256 given by the release, that `andon.ps1` and `install.ps1` are at the top level of the zip, and that no entry is a folder or contains a path. It does not compare the files with its own list, so that it can update to a version with new files. The new `install.ps1` installs only the files on its own list.

## Limitations

**Windows and tabs**

- andon brings windows to the front, not tabs. Only for Orca does it also switch to the tab, when it can tell which one it is.
- andon recognizes a terminal by the owner of its hidden console window. For terminals that do not set an owner, it opens VS Code instead, or only marks the session as read if there is no VS Code.
- Without a workspace file, andon cannot find a VS Code window that has a subfolder of the repository open, or a folder above it. The root of the repository then opens in a new window.
- Background sessions, such as `claude --bg`, are listed, but clicking them opens the VS Code window for the folder. Use `claude agents` to open the conversation.

**Status**

- Sessions that were idle when andon started are shown as idle, because andon does not know when they finished.
- andon can miss that a reply finished if it took less time than the check interval (`-ScanMs`) plus one call of `claude agents --json`.
- `~/.claude/sessions` is internal to Claude Code and may change. andon would then still follow the status every `-FallbackSec` seconds. If `shell` disappeared or changed its meaning, sessions with a background shell would be shown as running.
- Dev servers are recognized only by whether they listen on a port. Another tool that listens, such as a test runner, also counts as one, and a dev server that does not listen stays "shell running". An MCP server started through a shell such as `bash.exe` counts as a background shell. If andon is wrong, right-click the row and choose **Show as idle** (待機として出す).
- If andon cannot tell whether a session belongs to Orca or to a terminal, it shows the session and notifies you, whatever you chose for either. This happens when it could not read the processes, when the session's process is gone, or when it does not know the kind of a Codex process.

**Usage limits**

- `get_usage` is not in the official documentation of Claude Code, and the help of the Codex CLI calls `app-server` experimental. An update could break either. andon would then show that the limits are not available, or the old values in gray, and nothing else would change.
- The server can refuse to answer about Claude's limits if it is asked too often, which seems to include requests from other apps and extensions. `claude` then returns earlier values, which andon shows in gray.
- The limits are those of the accounts that `claude` and `codex` are signed in to. If your network settings, such as a proxy, are in `env` in Claude Code's `settings.json`, they are not loaded, and andon may not get the limits.

**Updates**

- Checking for updates needs access to `api.github.com` and `github.com`. Without it, everything else works as usual.

[Codex](codex.md) and [Orca](orca.md#limitations) have their own limitations.

## Tested configurations

andon has been tested on Windows with:

- **Claude Code** 2.1.318 (older versions may not return a `status` in `claude agents --json`, which andon needs), in VS Code, in PowerShell in Windows Terminal, and in cmd windows, and with the extension panel in VS Code. It also starts and brings windows to the front when VS Code cannot be found.
- **Codex CLI** 0.167.0 and the Codex extension for VS Code: running, finished, interrupted, and ended sessions, and opening VS Code with a click. Waiting for permission was tested with requests that go to the user (`approvals_reviewer = "user"`). andon's hooks also worked next to those of another app (Orca 1.4.254) in the same `hooks.json`, and stayed trusted after that app was restarted.
- **Orca** 1.4.254, with Claude Code and Codex CLI 0.167.0 in its panes: bringing the window to the front, even when minimized, switching to the session's tab, not switching when a worktree has two Claude Code sessions, clicking a notification, and stopping the flashing.
