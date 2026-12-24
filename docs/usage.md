# Using andon

What the list shows, how notifications work, and what each setting does. To open the settings, right-click andon's icon in the notification area.

- [The list](#the-list)
- [Opening a session](#opening-a-session)
- [Marking sessions as read](#marking-sessions-as-read)
- [Ignoring a session](#ignoring-a-session)
- [Background shells and dev servers](#background-shells-and-dev-servers)
- [Notifications, flashing, and the icon](#notifications-flashing-and-the-icon)
- [Choosing which sessions to show](#choosing-which-sessions-to-show)
- [Claude's compaction](#claudes-compaction)
- [Usage limits](#usage-limits)
- [Window, theme, language, and layout](#window-theme-language-and-layout)

## The list

Sessions that are waiting come first, then finished ones, running ones, and idle ones. The [README](../README.md#what-it-shows) explains the colors. Some statuses appear with a note:

| Status | Color | Meaning |
|---|---|---|
| Needs permission (seen), and the same for other waits and errors | Pale red | You have seen it but not answered yet. It stays near the top, but does not count toward the icon's color or the number of waiting sessions |
| Ignored (idle), Ignored (needs permission), and so on | Gray | You chose to [ignore](#ignoring-a-session) this session |
| Idle (server), Idle (shell) | Gray | The session is idle, with a [background shell](#background-shells-and-dev-servers) still running |

- A session without a name is shown by its folder name. Each session is marked "Claude" or "Codex". Sessions on remote Orca servers are marked the same way.
- Claude Code seems to make its automatic session names from the letters and digits in the folder name. A folder without any, such as one with a Japanese name, gets a name like `claude-a1`. andon shows the folder name instead of these. Names you chose yourself are shown as they are, unless they consist of only `claude-` and two hexadecimal digits.
- Sessions in the Claude Code and Codex extension panels of VS Code are hidden while they are idle, because the Claude Code extension leaves `claude` running after you close a panel. They appear while running, waiting, or finished, and a finished one stays until you mark it as read.
- Hover over a row to see more: the session name and the full folder path, and, when andon knows them, when the status was detected, when the session started, what started it, whether only dev servers are running in the background, the Orca server, and up to the last 8 characters of the Codex session ID. andon shows only what it already has. Hovering does not cause any extra reading or network access. The details disappear after 10 seconds, or when you move away or click. They also appear while andon is not in front, and do not bring it to the front.

## Opening a session

Click a row, or right-click it and choose **Open**.

| Where the session runs | What comes to the front |
|---|---|
| VS Code (integrated terminal or extension panel) | The VS Code window that has the folder open |
| Windows Terminal, cmd, or PowerShell window | That window, restored if it was minimized. andon does not choose the tab in Windows Terminal |
| Orca pane | The Orca window, and the session's tab when andon can tell which one it is. See [orca.md](orca.md) |
| Codex | Usually the VS Code window for the folder. See [codex.md](codex.md#clicking-a-codex-session) |

Without VS Code, andon still shows the list and notifications. Clicking then opens only windows outside VS Code. If andon does not know a session's window, clicking just marks the session as read.

## Marking sessions as read

A finished (yellow) session becomes idle, and a waiting (red) session becomes "seen", when you do one of these:

- click the row
- right-click it and choose **Mark as read**
- choose **Mark all as read**
- bring the session's window to the front yourself, and press a key or use the mouse

Sending the next prompt also clears yellow. If the window was already in front when the session finished, the row stays yellow until you press a key or use the mouse, so that you don't miss it if you were away.

- When a wait you have seen is answered or changes in some other way, the row goes back to its normal color. If the session starts waiting again for the same reason before andon has refreshed, andon cannot tell the two waits apart, and the row stays "seen".
- andon can tell windows apart, but not tabs. All sessions in the same VS Code, Windows Terminal, or Orca window are marked together, even if you were looking at another tab.
- For sessions whose window andon does not look for, such as Codex sessions on the shared daemon, andon uses the VS Code window that has the folder open. Using that VS Code window marks the session as read even if it runs in another terminal.

## Ignoring a session

Right-click a row and choose **Ignore**. The session moves to the bottom of the list in gray, with its current status in parentheses. It no longer counts toward the icon's color, the counts, flashing, notifications, or external devices.

- It stays ignored when its status changes, even if it starts waiting for you, so remember to turn this off when you want to hear from it again.
- Choose **Ignore** again to undo it. If the session finished in the meantime, it appears as finished, without a notification.
- **Mark all as read** does not affect ignored sessions.
- andon forgets the choice when the session ends or when you exit andon. For remote Orca servers, it also forgets when it can no longer read the paired server or when you close Orca on this PC.

## Background shells and dev servers

When Claude finishes a reply but leaves a shell running in the background, andon shows the session as finished. This includes replies that end because Claude is waiting for a test or a build in the background.

After you mark it as read:

- While the shell is still running, the status is "Shell running" in pale green. It is sorted with the running sessions.
- If all the background shells are running something that listens on a port, such as a dev server, the status is "Idle (server)" in gray and counts as idle. To turn this off, uncheck **Sessions and notifications → Treat dev servers as idle**. It is on by default.
- To switch a single session the other way, right-click its row and choose **Treat as idle**. A session with other shells then shows "Idle (shell)". andon remembers this until the session ends or you exit andon.
- If the shell ends and Claude continues, the session goes back to running. If the shell ends and Claude does not continue, it becomes idle.

You are told that a reply has finished either way.

## Notifications, flashing, and the icon

When a session starts waiting or finishes and andon is not in front, andon shows a Windows notification and flashes its title bar.

- The title is the status and the session name, such as "Needs permission · api-refactor". The text is the agent and the folder, such as "Claude Code · backend". The folder is left out when it is the same as the name.
- If several sessions change at once, the title shows the first one and how many others there are, and the text lists up to three of the others.
- Click a notification to open the session in its title.
- Notifications come from `andon`. To stop them or hide the banners, open Settings → System → Notifications in Windows and choose `andon`. If you start `.\andon.ps1` directly in a PowerShell window you are using, they come from PowerShell instead, so that andon's name does not stay on that shell.

Flashing stops when you bring andon or the session's window to the front, or when the session is no longer waiting or finished. andon does not flash if the session's window is already in front. It recognizes VS Code windows by the folder or workspace name in the title, so this does not work if you have changed `window.title` in VS Code. In Windows Terminal and Orca, flashing stops even if you are looking at another tab.

The icon in the notification area is red if a session you have not looked at yet is waiting, yellow if one has finished, green if every session is running, and gray otherwise. The window title and the icon's tooltip show how many red and yellow sessions there are in total. andon does not appear on the taskbar.

## Choosing which sessions to show

Under **Sessions and notifications**, choose separately for **Terminal sessions** and **Orca sessions**:

| Choice | List, icon, and flashing | Windows notifications |
|---|---|---|
| Show and notify | Yes | Yes |
| Show without notifying | Yes | No |
| Hide | No | No |

- "Orca sessions" are sessions in Orca panes and on [remote Orca servers](orca.md#remote-orca-servers). "Terminal sessions" are all the others, including those in VS Code and in the extension panels.
- Terminal sessions start as "Show and notify". Orca sessions start as "Show without notifying", because Orca has its own notifications.
- **Orca sessions** is in the menu while Orca is running, or when you have changed it from "Show without notifying".
- Sessions that finished while hidden appear as idle when you show them again.
- andon remembers your choice.

## Claude's compaction

Claude Code sometimes compacts the conversation of an idle session on its own ("Compacted while idle"). The session is running during that time, so andon would tell you that it finished. To avoid this, check **Claude and Codex → Don't count Claude's compaction as finished**.

- andon first shows what it will write and asks you to confirm. It then adds two hooks, `PreCompact` and `PostCompact`, to Claude Code's settings (`~/.claude/settings.json`), after copying the file to `settings.json.andon-backup`. It does not change a single character of your other settings. If the file cannot be read as UTF-8, andon does not touch it.
- When you uncheck it, andon removes only its own hooks. If the file had no `hooks` before, an empty `hooks` stays.
- If a session that was idle, finished, or had only a shell running starts running just for the compaction, andon keeps showing its previous status and does not notify you. This also applies when you type `/compact`. A finished session you have not read stays that way.
- If andon cannot be sure that there was only a compaction, it shows the session as finished as usual.
- There is one case andon cannot tell apart: a short turn that starts compacting right after your prompt and finishes within 5 seconds of the compaction. You are not told that it finished. If such a turn takes longer, it shows its previous status during the compaction, then running, and you are told when it finishes.
- An installed andon and one run from a clone use different hook paths. The settings keep the hooks of the one where you checked this last.

## Usage limits

Check **Usage → Show usage limits** to show how much of your 5-hour and weekly limits you have used, at the bottom of the window. It is off by default.

- `5h` is the 5-hour limit and `7d` is the weekly one. The time next to the percentage is how long until the limit resets: `4h32m` is 4 hours and 32 minutes. If Claude has limits for specific models, they appear under the model's name.
- A limit turns yellow when less than 30% is left, and red when less than 10% is left. Hover over it to see when it resets.
- Check **Show remaining instead of used** to show what is left instead of what you have used. andon does not remember this after it restarts.
- In the vertical layout, each limit has its own line. In the table layout, Claude and Codex share one line if the window is wide enough, and get one line each if it is not. In a narrow window, each limit has its own line, as in the vertical layout. If there is no room for the time until reset, it is left out.
- While the window is shown, andon briefly starts the `claude` and `codex` on your PC every 5 minutes to ask for the numbers. It does not send a prompt or read your credentials. You don't need VS Code or its extensions for this.
- If andon cannot get new numbers, it shows the last ones in gray with their time, such as "(as of 10:00)", or marked "(earlier value)" if it does not know the time. The session list is not affected.

[How it works](how-it-works.md#usage-limits) has the details.

## Window, theme, language, and layout

- **Layout:** andon starts in the vertical layout, which has three lines per session: status and elapsed time, session name, and folder. It suits a narrow window at the edge of the screen. The top shows how many permission requests and finished sessions you have not seen yet. Check **View → Table layout** for a table with one row per session. Switching does not change the size or position of the window, and andon remembers your choice.
- **Folder names:** in the vertical layout, andon shows only the folder name. Uncheck **View → Show folder names only** for the full path. A long path is shortened in the middle, keeping the last folder. andon does not remember this after it restarts.
- **Theme:** under **View → Theme**, choose **Light**, **Dark**, or **Match Windows** (the default). The last one follows the app mode in Settings → Personalization → Colors, and changes as soon as you change it there. The colors of the icon in the notification area are the same in every theme.
- **Language:** under **View → Language**, choose **Match Windows** (the default), **日本語** (Japanese), or **English**. The change takes effect at once. **Match Windows** uses Japanese if the display language of Windows is Japanese, and English otherwise. Messages that come from Windows or .NET, such as the reason for a file error, stay in the language of Windows.
- **On top:** while this checkbox at the top of the window is checked, the window stays in front of other windows.
- **Size and position:** andon remembers them. If the window would be off the screen, for example because you disconnected a monitor, andon moves it onto the nearest screen.
- **Closing:** closing or minimizing the window hides it in the notification area. Click the icon to show or hide it, or choose **Show andon** in its menu. To quit, right-click the icon and choose **Exit**.

andon keeps these settings in the registry, under `HKCU\Software\tbshiki\andon`.
