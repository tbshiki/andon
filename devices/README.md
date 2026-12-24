# External devices

andon can show its session list on a small device connected over USB. This folder holds the programs that run on the devices. The PC side is [`andon-device-bridge.ps1`](../andon-device-bridge.ps1), which andon runs while **Show on a USB device** is checked in its tray menu.

The only device so far is the M5Stack CoreS3, running MicroPython (M5Stack's UIFlow2).

The files in this folder are not part of the Release zip. Get them from this repository.

## What andon does

Nothing is sent to a device until you check **Show on a USB device**. While it is checked:

- andon writes the status, name, folder, and time of the last change of each session in the list to `%LOCALAPPDATA%\andon\device\state.json`, whenever something changes. It does not write any text from prompts or replies.
- andon runs the bridge as a separate process without a window. The bridge opens the COM ports of Espressif USB devices (ESP32 boards such as the CoreS3), asks each device to identify itself, and sends the content of `state.json` over USB only to those that answer as an andon device. Nothing is sent over the network.

To stop, uncheck it in the same menu. andon then stops the bridge and deletes `state.json`. It does the same when you exit andon. If another program has the file open, andon deletes it once that program closes it, or when andon next starts.

- **Using another ESP32 board:** the bridge closes the COM port of a board that has not answered within 8 seconds, and tries it again only every 5 minutes until you plug it in again. Uncheck the option while you flash a board or use its COM port for something else.
- **If the bridge stops unexpectedly,** andon starts it again after 5 seconds to 5 minutes. When andon stops the bridge, it signals it to exit and ends the process if it is still running after 5 seconds (2 seconds when you exit andon). The bridge also exits on its own when andon is gone.

`state.json` is JSON in UTF-8 without a BOM. It also has the overall status (waiting, finished, running, or none) and the number of waiting and finished sessions. A row's color follows from its sort order (0: waiting, 1: finished, 2: running, 3: idle) and from `shell`, which marks a session that is read and has only a shell running. There is no elapsed time: the file has the time of the last change in Unix seconds, so count from that.

andon compares the content each time it builds the list and replaces the file through a temporary file only if something changed. If a reader has the file open and it cannot be replaced, andon tries again the next time.

## Layout

```
protocol.md      What the bridge sends to a device
common/          Logic shared by Python devices (andon_model.py). Also tested on the PC
cores3/          CoreS3 program (main.py, screen, settings, fonts)
tools/           Font builder, screen preview, script that copies the files to the CoreS3
tests/           Tests that run on the PC. tests/Test-Andon.ps1 runs them too
```

- **Shared by all devices:** the data from andon, the bridge, the protocol, and the logic in `common/` (when to play a sound, how to write elapsed time, how to shorten text, the texts in Japanese and English).
- **Decided per device:** screen size, number of rows, orientation, fonts and brightness.

## CoreS3

### What you need

- An M5Stack CoreS3 and a USB-C cable that carries data.
- Python on the PC, with `pip install mpremote esptool`. The commands below use `python -m`, because pip does not always put them on the PATH.

The COM port numbers below are examples. Check yours in Device Manager.

### 1. Write UIFlow2

This erases the firmware that is on the CoreS3. The program was tested with UIFlow2 2.5.5.

**With esptool (tested):**

1. Download `uiflow-…-esp32s3-spiram-16mb-cores3-v<version>-<date>.bin` from the Releases of m5stack/uiflow-micropython, and check it against the SHA-256 shown there.
2. Write it at 0x0. It is a full image that includes the bootloader.

   ```powershell
   python -m esptool --chip esp32s3 --port COM5 --baud 1500000 write-flash 0x0 <the .bin file>
   ```

3. **The COM port number changes** after this, because UIFlow2 uses a different USB setup (for example, from COM5 to COM6).
4. Make the CoreS3 run `main.py` directly. UIFlow2 keeps this setting in NVS, as `boot_option` under `uiflow` (0: run main.py, 1: boot menu and network setup, 2: network setup only). `resume` is needed because UIFlow2 is busy with its Wi-Fi setup on the first boot.

   ```powershell
   python -m mpremote connect COM6 resume exec "import esp32; n = esp32.NVS('uiflow'); n.set_u8('boot_option', 0); n.commit()"
   ```

**With M5Burner:** choose UIFlow2.0 CoreS3 and set the boot option to "Run main.py directly". Wi-Fi settings are not needed; this program does not use Wi-Fi.

### 2. Copy the program

Uncheck **Show on a USB device** in andon's tray menu first. While it is on, the bridge keeps the COM port open and the copy fails. Then run this from the root of the repository:

```powershell
powershell -ExecutionPolicy Bypass -File .\devices\tools\deploy-cores3.ps1 -Port COM6
```

- `-SkipFonts` leaves out the fonts, which makes later copies faster. Copy them again if their format changes.
- `-Demo` shows made-up rows, for checking the screen. Copy again without it to remove them.

If the text is sideways or upside down, try 0 to 3 for `ROTATION` in `devices/cores3/config.py`.

### 3. Show the sessions

Check **Show on a USB device** in andon's tray menu. The list appears on the CoreS3 in a few seconds.

- The screen uses the same language as andon. Before the first connection, it shows both.
- The header counts permission requests and finished sessions that you have not looked at yet. If the bridge message omits pending sessions, the header shows the total pending count instead.
- Each row shows a status icon, elapsed time, session name, agent and folder name. Remote folders keep the environment name. The screen fits four rows in landscape and five in portrait.
- The bridge looks for Espressif USB devices (VID 303A) and asks each one to identify itself. It sends the sessions only to a device that answers (see [protocol.md](protocol.md)), so other ESP32 boards do not receive them.
- Hold a finger on the screen to mute or unmute the sound.
- When nothing has arrived for six seconds, the CoreS3 shows that it is waiting for a connection. The numbers at the bottom are for troubleshooting: seconds since boot (`up`), bytes received (`rx`), time taken to draw once (`draw`), whether off-screen drawing is available (`cv`), and the screen size.

### Troubleshooting

- **The CoreS3 keeps waiting for a connection:** look at `%LOCALAPPDATA%\andon\device\bridge.log`. A line that starts with `Connected:`, such as `Connected: COM6 (cores3)`, means that the bridge found it.
- **The log says that the device did not identify itself :** press the RST button on the CoreS3 briefly. Unplugging the cable is not enough when it runs on its battery.
- **The screen is black, or nothing changes:** errors are not shown on the screen. Uncheck **Show on a USB device**, then run this to see the error on the PC:

  ```powershell
  python -m mpremote connect COM6 exec "import main"
  ```

## Tests on the PC

Run these from the root of the repository.

```powershell
python devices\tests\test_model.py   # logic, fonts, and screen layout (if Pillow is installed)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Test-DeviceBridge.ps1   # the bridge (run with pwsh too)
python devices\tools\preview.py      # draws the screens as PNG files in devices\out\
python devices\tools\preview.py --current  # redraws the exported sessions in devices\out\current.png
```

## Fonts

`cores3/fonts/ja16.bin` (16 px, 10839 characters) and `ja24.bin` (24 px, only the characters used in the header and on the waiting screen) were made from efont, as included in M5GFX (`lgfx_efont_ja.c`), with `tools/efont_to_jaf.py`. The format is described at the top of `cores3/ja_font.py`. The efont license is in `cores3/fonts/COPYRIGHT-efont.txt`.
