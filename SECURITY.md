# Security policy

## Reporting a vulnerability

Please do not report vulnerabilities in a public issue or pull request. Use GitHub's private reporting instead: [Report a vulnerability](https://github.com/tbshiki/andon/security/advisories/new).

It helps if you include:

- the impact (what someone could do)
- the steps to reproduce it
- the versions you checked (Windows, PowerShell, Claude Code, VS Code, Codex CLI)

andon is developed by one person, so I cannot promise when I will reply or fix something, but I will look into every report.

## Supported versions

Only the [latest release](https://github.com/tbshiki/andon/releases/latest) is supported. To check that a zip is the one from the release, use `gh release verify-asset` as described in the [README](README.md#install).

## What andon does

Use this list to judge whether something is in scope. andon does only what is listed here. Items marked **(option)** happen only after you choose the setting in the tray menu.

- [Network](#network)
- [What andon reads](#what-andon-reads)
- [What andon writes](#what-andon-writes)
- [What andon starts](#what-andon-starts)
- [How andon acts on windows and other processes](#how-andon-acts-on-windows-and-other-processes)
- [What the hooks do](#what-the-hooks-do)
- [What the device bridge does](#what-the-device-bridge-does)
- [What the installer does](#what-the-installer-does)

### Network

andon itself connects only to GitHub. It does not sign in and does not read any credentials.

- **Checking for updates:** shortly after it starts and then once a day, andon requests `https://api.github.com/repos/tbshiki/andon/releases/latest`. This is a plain HTTP request with the User-Agent `andon/<version>`. It sends nothing about your sessions or files. andon does not check if you use `-NoUpdateCheck`, or if there is a `.git` next to `andon.ps1`.
- **Updating:** only when you choose 「アップデートする」 ("Update") in the update dialog, andon downloads `andon-<version>.zip` from the release in this repository. It uses only published, immutable releases, and checks the zip against the SHA-256 given by the release before it extracts it.

Programs that andon starts can connect to other places:

- **Usage limits (option):** `claude` connects to Anthropic and `codex` to OpenAI, each with its own credentials. andon does not read these credentials. The app name that Codex reports to OpenAI is andon.
- **Orca remotes (option):** Orca's CLI connects from this PC to the paired server you chose, using the connection Orca saved when you paired it. andon reads neither the address nor the pairing key. Otherwise andon runs the CLI without naming a server, which leaves it to the CLI's default, normally the Orca on this PC.
- **Codex shared daemon (option):** andon connects to the daemon that runs on this PC. Depending on which app connects first, the app name that Codex reports to OpenAI can become andon until the daemon restarts.

### What andon reads

**Claude Code**

- The list of sessions, from `claude agents --json`.
- The names and modification times of `sessions/*.json` in Claude Code's settings folder (`~/.claude` by default). For sessions that `claude agents --json` reports as `busy`, andon reads `sessions/<pid>.json` (it makes the name from the process ID) and uses only `status`, to tell whether only a background shell is running. It does not use or save other values, does not read files larger than 256 KB, and never touches `*.key`.
- `settings.json`, when you open the tray menu, only to see whether andon's hooks are in it.

**Codex**

- `~/.codex/hooks.json` (or the one under `CODEX_HOME`), when you open the tray menu, to see whether andon's hooks are in it. andon does not touch Codex's `config.toml`.
- Shared daemon (option): the state of sessions that andon knows from its hooks and of subagents that asked for permission, through `codex app-server proxy` with `thread/read` (`includeTurns: false`). andon does not request the conversation and does not save the answers.

**Records written by andon's hooks**

- The files in `%LOCALAPPDATA%\andon\claude` and `%LOCALAPPDATA%\andon\codex`.

**Orca**

- Whether an `Orca.exe` has a visible window, and the path of its program. andon checks this at the same moments as console windows (see [below](#how-andon-acts-on-windows-and-other-processes)). When you open the tray menu, it also checks whether Orca is running.
- When you click a session in an Orca pane: the list of terminals from `orca terminal list --json` (handle, worktree path, kind of agent).
- Orca remotes (option): the output of `orca worktree ps`. It also contains text from prompts and replies. andon uses only the status, the kind of agent, the pane ID, the project and workspace names, the path, and the time the status changed. It discards the rest and does not save it. It uses IDs only if they consist of letters, digits, `_`, `.`, `:`, and `-`.
- The IDs and names of paired servers, from `orca environment list --json`, when you open the menu for Orca remotes and when andon starts reading them. This command reads what Orca has saved and should not contact the servers.
- andon does not read Orca's internal files.

**Processes and windows**

- The list of processes (`Win32_Process`: ID, parent ID, start time, name), to follow a session's process to its parents. For Codex, andon does this only if the recorded process is a `codex.exe` in a terminal. When a session first appears, andon follows its parents once to see whether it runs in an Orca pane, and reads the command line of its process to see whether it is an extension panel.
- While a session has only a background shell running: the list of processes (ID, parent ID, name, start time) and the IDs of the processes that listen on TCP ports, through the Windows API (`CreateToolhelp32Snapshot`, `GetProcessTimes`, `GetExtendedTcpTable`), each time andon calls `claude agents --json`. It does not use or save port numbers, addresses, or command lines.
- The front window, and its title if it belongs to VS Code, to know when to stop flashing.
- While andon is telling you about a waiting or finished session: the front window, and the time since you last used the keyboard or mouse (`GetLastInputInfo`), to know whether you have seen the session. This gives only a time, not what you typed or clicked, and is not saved. If there was input after andon told you, it looks up the session's window once.

**Other**

- `*.code-workspace` files in and around a session's working directory, to choose what to open in VS Code.
- The app mode of Windows (`AppsUseLightTheme` under `HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize`), if the theme is set to match Windows.
- andon's own settings in the registry (see below).

### What andon writes

**Registry**

- `HKCU\Software\tbshiki\andon`: the size and position of the window, always on top, theme, layout, whether to show the list on an external device, whether to show usage limits, how to treat terminal and Orca sessions, and the IDs of the Orca servers you chose. These are only numbers and a list of IDs. andon reads them when it starts and ignores values it cannot use. It also reads, but does not write, one value from version 0.3.2 (「Orca のセッションも通知する」, "Also notify for Orca sessions").
- `HKCU\Software\Classes\AppUserModelId\tbshiki.andon`: the display name and the location of `andon.png`, so that notifications show andon's name and icon.
- Start at logon (option): deletes the value `andon.lnk` under `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder`, where Windows records whether Task Manager disabled the shortcut.

**Settings of Claude Code and Codex**

- 「Claude の圧縮を「完了」にしない」 ("Don't show Claude's compaction as finished", option): adds hooks for `PreCompact` and `PostCompact`, which run `andon-claude-hook.ps1`, to Claude Code's `~/.claude/settings.json` (or the one under `CLAUDE_CONFIG_DIR`), or removes them.
  - andon first shows what it will write and asks you to confirm.
  - It edits the file as text and changes only its own hooks, so your other settings stay as they are. If the file had no `hooks`, an empty `hooks` stays after andon's hooks are removed.
  - It copies the file to `settings.json.andon-backup` first. The copy has the same content as `settings.json`, so treat it with the same care.
  - It does not touch the file if it cannot read it as JSON.
- 「Codex の状態を出す」 ("Show Codex status") and 「Codex の連携を修復する」 ("Repair the Codex integration") (options): add hooks that run `andon-codex-hook.ps1` with `async: true` to `~/.codex/hooks.json` (or the one under `CODEX_HOME`). Unchecking the first one removes them. andon does not change other hooks, copies the file to `hooks.json.andon-backup` first, and does not touch it if it cannot read it as JSON.

**Files**

- `%LOCALAPPDATA%\andon\claude`: andon deletes records 24 hours after they were written. The hooks write them.
- `%LOCALAPPDATA%\andon\codex`: andon deletes the records of sessions whose Codex process has ended, or whose last event was 24 hours ago unless their process still runs in a terminal of its own. What remains after a session ends, only an ID and a time, is deleted after 5 minutes. The hooks write these records too.
- Show on an external device (option): `%LOCALAPPDATA%\andon\device\state.json`, with the status, name, folder, time of the last change, and an ID for each session shown. It contains no text from prompts or replies. andon replaces it through a temporary file when something changes, and deletes both when you uncheck the option or exit andon. If another program has the file open, andon deletes it later, at the latest when it next starts.
- Start at logon (option): `andon.lnk` in the Startup folder, a copy of the Start menu shortcut. Unchecking it deletes the shortcut. Only an installed andon does this, not one that runs from a clone.
- Updating: the zip and its extracted files in `%TEMP%\andon-update-*`.

### What andon starts

- `claude agents --json`.
- `Code.exe`, with the folder or workspace to open, when you click a session.
- Orca's CLI (`resources\bin\orca.exe` in the folder of the running `Orca.exe`; `PATH` is not used), without a window and without environment variables that start with `ORCA_`:
  - When you click a session in an Orca pane: `orca terminal list --json`, and `orca terminal switch --terminal <handle> --json` if exactly one tab matches. andon stops it after 5 seconds.
  - Orca remotes (option), while an Orca window is open on this PC: `orca worktree ps --environment <server ID> --limit 500 --json`, every 10 seconds while a session is running or waiting and every 60 seconds otherwise. andon stops it after 15 seconds. When you click a remote session: `orca terminal list --environment <ID> --json` and `orca terminal switch --terminal <handle> --environment <ID> --json`.
  - andon never starts Orca itself.
- Usage limits (option; andon first shows what it will run and where that connects, and asks you to confirm): the two commands below, without a window, every 5 minutes while andon's window is shown, and up to 30 minutes apart after failures.
  - `claude -p --input-format stream-json --output-format stream-json --verbose --strict-mcp-config --no-session-persistence --session-id <ID made by andon> --setting-sources ""`, with a `get_usage` request on standard input. For the 1 to 2 seconds that it runs, this `claude` is listed as a session by `claude agents --json`, so other apps may show it. andon leaves it out of its own list.
  - `codex app-server`, with `initialize` and `account/rateLimits/read` on standard input. andon does not connect to the shared daemon for this.
  - andon sends no prompt. From the answers it uses only the kind of limit, the model name, the percentage, and the reset time. It discards the rest, such as your plan and account ID, and saves nothing. It closes standard input when it has the answer and stops the process if it does not end within 5 seconds, or if there is no answer within 20 seconds. Like any run of `claude` or `codex`, these may write logs and caches in their own settings folders.
- Codex shared daemon (option): `codex app-server proxy`.
- Show on an external device (option): `andon-device-bridge.ps1`, in a separate Windows PowerShell 5.1 process, until you uncheck the option or exit andon.
- Updating: a console that runs the new version's `install.ps1`. andon then exits.

### How andon acts on windows and other processes

- When you click a session or its notification, and before andon flashes or notifies you, it goes through the console windows, including the hidden ones of Windows Terminal and of VS Code's integrated terminal, and looks at their class and owner. After a click, it brings the session's window to the front, restoring it if it was minimized. If Windows refuses, andon attaches to the input of the front window for a moment (`AttachThreadInput`) and tries again.
- andon exits when it receives the named event `Local\andon-exit`. Any process in the same Windows session can send it.

### What the hooks do

Claude Code and Codex run these scripts, after you turned on the option that adds them. They print nothing.

- **`andon-claude-hook.ps1`** runs before and after Claude Code compacts a conversation. From the JSON it receives, it uses only the session ID, the kind of hook, and the trigger (`manual` or `auto`). It writes the session ID, the times before and after the compaction, and the trigger to `%LOCALAPPDATA%\andon\claude\<session ID>.json`. It does not write the conversation, the location of its transcript, the working directory, or the instructions for the compaction. It always exits with code 0, so it never stops a compaction.
- **`andon-codex-hook.ps1`** runs at Codex's events. From the JSON it receives, it uses only the session ID, status, working directory, turn ID, and the ID of a subagent that asked for permission, and writes them to `%LOCALAPPDATA%\andon\codex\<session ID>.json`. It does not write prompts, commands, or replies. At the first event, when it could not find the Codex process before, and when a session is resumed after its process ended, it reads the list of processes (`Win32_Process`: ID, parent ID, start time, name, command line) and follows its own parents to the Codex process. Codex trusts the command that runs this script, so updating andon can change the script without asking you to trust it again.

### What the device bridge does

`andon-device-bridge.ps1` runs only while 「外部デバイスに表示する」 ("Show on an external device") is checked. It does not use the network.

- It asks Windows (`Win32_PnPEntity`) for the COM ports of Espressif USB devices (VID 303A), opens them, and sends one line that asks who they are (`{"t":"who"}`), once a second for 8 seconds. Only to a device that answers in the expected form does it send the content of `state.json` and the PC's clock.
- The answer is what the device says about itself, not authentication. If you plug in a device that pretends to be an andon device, it also receives the names and folders of your sessions.
- It uses what it receives from a device only to look for that answer, and never runs it.
- It writes starts and exits, COM port numbers, device names, and error messages to `%LOCALAPPDATA%\andon\device\bridge.log`, and empties the file when it exceeds 1 MB. It does not write session names or folders there.
- It exits when it receives the named event `Local\andon-device-bridge-stop`. Any process in the same Windows session can send it.

### What the installer does

`install.ps1` does only the following. It does not use the network or ask for administrator rights.

- It puts `andon.ps1`, `install.ps1`, `install.cmd`, `README.txt`, `andon.ico`, `andon.png`, `LICENSE`, `andon-codex-hook.ps1`, `andon-device-bridge.ps1`, and `andon-claude-hook.ps1` from its own folder in `%LOCALAPPDATA%\Programs\andon`, and removes the downloaded mark (Mark of the Web) from them.
- It creates a Start menu shortcut that starts andon. When updating, it rewrites the Startup shortcut if there is one. It does not create one for a new install.
- It adds andon to "Installed apps" (`HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\tbshiki.andon`). The uninstall command there starts Windows PowerShell 5.1 by its full path, without `cmd.exe`, and runs `install.ps1 -Uninstall -PauseOnError`.
- It exits the running andon. For old versions that do not know the signal, it ends the PowerShell process that runs `andon.ps1` with `-File`.
- With `-Uninstall`, it removes andon's hooks from Claude Code's `settings.json` and Codex's `hooks.json`, keeping all other settings and hooks. It then removes everything listed above, `%LOCALAPPDATA%\andon`, and the registry entries that andon and Windows made: `AppUserModelId\tbshiki.andon`, `Notifications\Settings\tbshiki.andon`, `Uninstall\tbshiki.andon`, the value `andon.lnk` in `StartupApproved\StartupFolder`, and `Software\tbshiki\andon`. It also removes `Software\tbshiki` if nothing else is in it.

`install.cmd` only runs `install.ps1` from the same folder with Windows PowerShell 5.1, started by its full path. It waits for a key before it closes only if the install failed.
