# Installing andon

The [README](../README.md#install) has the short version. This page covers the details.

- [What the installer does](#what-the-installer-does)
- [Starting andon](#starting-andon)
- [Startup options](#startup-options)
- [Update](#update)
- [Uninstall](#uninstall)
- [Troubleshooting](#troubleshooting)
- [Running from a clone](#running-from-a-clone)

## What the installer does

`install.cmd` runs `install.ps1` from the same folder with Windows PowerShell 5.1. `install.ps1` downloads nothing. It:

- puts andon in `%LOCALAPPDATA%\Programs\andon` and removes the downloaded mark (Mark of the Web) from the files
- creates an `andon` shortcut in the Start menu. It does not create one in Startup. When updating, it rewrites the Startup shortcut if there is one
- adds andon to "Installed apps" in Windows (`HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\tbshiki.andon`)
- starts andon

If it fails, the console shows why and stays open until you press a key. The zip also contains `README.txt`, a short guide in English and Japanese. The messages of the installer follow the display language of Windows.

The assets of a published release cannot be replaced (immutable releases), so `gh release verify-asset` in the README tells you whether your zip is the published one.

**Do not use "Run with PowerShell" on `install.ps1`** in File Explorer. It starts PowerShell without an execution policy, which can block the downloaded script. `install.cmd` and the command in the README use `-ExecutionPolicy Bypass`, which applies only to that one PowerShell process and does not change the policy of your PC. andon's shortcuts do the same for andon's own process.

## Starting andon

andon opens a window at the bottom right of the screen and puts an icon in the notification area. If andon is already running, a second one exits right away; click the icon to show the hidden window. After you exit andon, start it again from the Start menu. The top of the tray menu shows the installed version.

**Start at sign-in:** right-click the icon and choose **Start at sign-in**. This creates a shortcut in Startup, and choosing it again removes the shortcut. Updates keep your choice.

- In Task Manager's "Startup apps", andon appears as `conhost.exe` by Microsoft Corporation. andon is a PowerShell script that Windows' `conhost.exe` starts, and Task Manager shows the name of the program, not of the shortcut.
- If you disable it in Task Manager, **Start at sign-in** is unchecked too. Check it again to enable it.
- Running `install.ps1` with `-NoStartup` also removes the Startup shortcut.

## Startup options

Add options at the end of "Target" in the properties of andon's shortcut, for example `-ScanMs 500`. Updates keep them.

| Option | What it does |
|---|---|
| `-ScanMs <200-5000>` | How often andon looks for changes, in milliseconds. The default is 1000. A larger value makes andon slower to notice that a session is waiting |
| `-FallbackSec <5-600>` | How often andon refreshes even if nothing seems to have changed, in seconds. The default is 30 |
| `-NoUpdateCheck` | Do not check for new versions |

The Start menu and Startup have separate shortcuts. The one in Startup is a copy of the one in the Start menu, made when you choose **Start at sign-in**. If you already have both, add the option to both.

## Update

andon checks the latest release on GitHub shortly after it starts and then once a day. If there is a new version, **Update to v\<version>** appears at the bottom of the window and in the tray menu, and andon shows one notification each time it starts, until you update.

Clicking any of them opens a dialog that asks whether to update. If you choose **Not now**, you can still update later. If you choose **Update**, andon:

1. downloads the zip of that version, and checks that its SHA-256 matches the one in the release
2. extracts it to a temporary folder
3. opens a console that runs the new `install.ps1`, and exits

The installer then replaces the files and starts andon again. If it fails, the console shows why and stays open until you press Enter. andon has already exited by then, so start it again from the Start menu.

To update by hand, download the new zip and run its `install.cmd` as when you installed it. It exits the running andon, replaces the files, and starts andon again. It does not create the Startup shortcut again if you removed it. Version 0.1.0 does not check for updates and has to be updated this way.

An andon that runs from a clone does not check for updates.

## Uninstall

Uninstall andon from "Installed apps" in Windows, or run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\Programs\andon\install.ps1" -Uninstall
```

If it fails, the console shows why. When you started it from "Installed apps", the console stays open until you press Enter.

In andon 0.3.0 to 0.6.1, uninstalling could stop with `Failed:` and a message about `StartsWith`. This happened on PCs where the Codex sessions, the compaction option, and the USB device had never been turned on. By then only `%LOCALAPPDATA%\Programs\andon` is left, so delete that folder by hand. To avoid it, update to 0.7.0 or later before you uninstall.

Both exit the running andon and remove:

- the `andon` shortcuts in the Start menu and Startup
- `%LOCALAPPDATA%\Programs\andon`
- `%LOCALAPPDATA%\andon`: what andon's hooks recorded about Codex sessions and Claude Code's compaction
- andon's hooks in Codex's `~/.codex/hooks.json` and Claude Code's `~/.claude/settings.json`. Other hooks and settings stay as they are
- these registry entries:

| Under `HKCU\Software` | What it is |
|---|---|
| `tbshiki\andon` | andon's [settings](usage.md#window-theme-language-and-layout). `tbshiki` is also removed if nothing else is in it |
| `Microsoft\Windows\CurrentVersion\Uninstall\tbshiki.andon` | The entry in "Installed apps" |
| `Classes\AppUserModelId\tbshiki.andon` | The name and icon that notifications show. andon writes it each time it starts |
| `Microsoft\Windows\CurrentVersion\Notifications\Settings\tbshiki.andon` | Notification settings that Windows creates at the first notification |
| `Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder`, value `andon.lnk` | Whether Windows starts the Startup shortcut. If it stayed, a new install would take over the old state |

The settings that Windows keeps for the icon in the notification area (`powershell.exe` under `HKCU\Control Panel\NotifyIconSettings`) are not removed. Windows manages them, and they are hard to tell apart from the icons of other PowerShell scripts.

## Troubleshooting

`install.ps1` stops without changing anything when it finds that andon cannot run on the PC:

- Group Policy sets the execution policy to `AllSigned` or `Restricted`. andon is not signed.
- PowerShell runs in Constrained Language Mode, for example because of App Control.

If you install VS Code while andon is running, restart andon. It looks for VS Code only when it starts.

If Codex sessions do not appear, see [codex.md](codex.md#troubleshooting).

## Running from a clone

```powershell
git clone https://github.com/tbshiki/andon.git
Start-Process conhost.exe '--headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\andon\andon.ps1'
```

`conhost.exe --headless` runs PowerShell without a console window. `powershell.exe -WindowStyle Hidden` does not work well on Windows 11: the console is handed over to Windows Terminal, is not hidden, and stays on the taskbar.

An andon that runs from a clone has no **Start at sign-in** in its menu. To start it when you sign in, press `Win + R`, open `shell:startup`, and put a shortcut there with this target:

```text
conhost.exe --headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "<clone>\andon.ps1"
```

Use either this or an installed andon, not both, because you cannot tell which one would start.

Running `install.ps1` in a clone installs that clone's andon to `%LOCALAPPDATA%\Programs\andon`. Running `install.ps1 -Uninstall` there removes the registry entries and the installed andon, if there is one. It also removes shortcuts that you made yourself if they are named `andon` and start `andon.ps1`. It does not delete the clone.

### Tests

Run the tests in both Windows PowerShell 5.1 and PowerShell 7. They cover the parts that do not depend on the GUI, and do not touch your installed andon.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-Andon.ps1
pwsh -NoProfile -File .\tests\Test-Andon.ps1
```

Save `*.ps1` files as UTF-8 with BOM and CRLF line endings. Without the BOM, Windows PowerShell 5.1 misreads the Japanese text. All the text that andon shows, in both languages, is in `andon-text.ps1`. The rules for developing with AI are in [`AGENTS.md`](../AGENTS.md) (in Japanese).
