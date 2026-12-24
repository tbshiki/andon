# External devices

andon can show its session list on a small device connected over USB. This folder holds the programs that run on the devices. The PC side is [`andon-device-bridge.ps1`](../andon-device-bridge.ps1), which andon runs while **外部デバイスに表示する** is checked in its tray menu.

The only device so far is the M5Stack CoreS3, running MicroPython (M5Stack's UIFlow2).

The files in this folder are not part of the Release zip. Get them from this repository.

## Layout

```
protocol.md      What the bridge sends to a device
common/          Logic shared by Python devices (andon_model.py). Also tested on the PC
cores3/          CoreS3 program (main.py, screen, settings, fonts)
tools/           Font builder, screen preview, script that copies the files to the CoreS3
tests/           Tests that run on the PC. tests/Test-Andon.ps1 runs them too
```

- **Shared by all devices:** the data from andon, the bridge, the protocol, and the logic in `common/` (when to play a sound, how to write elapsed time, how to shorten text).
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

Uncheck **外部デバイスに表示する** in andon's tray menu first. While it is on, the bridge keeps the COM port open and the copy fails. Then run this from the root of the repository:

```powershell
powershell -ExecutionPolicy Bypass -File .\devices\tools\deploy-cores3.ps1 -Port COM6
```

- `-SkipFonts` leaves out the fonts, which makes later copies faster. Copy them again if their format changes.
- `-Demo` shows made-up rows, for checking the screen. Copy again without it to remove them.

If the text is sideways or upside down, try 0 to 3 for `ROTATION` in `devices/cores3/config.py`.

### 3. Show the sessions

Check **外部デバイスに表示する** in andon's tray menu. The list appears on the CoreS3 in a few seconds.

- The header counts pending approvals (許可待ち) and unread completions (完了). If the bridge message omits pending sessions, the header shows the total pending count instead.
- Each row shows a status icon, elapsed time, session name, agent and folder name. Remote folders keep the environment name. The screen fits four rows in landscape and five in portrait.
- The bridge looks for Espressif USB devices (VID 303A) and asks each one to identify itself. It sends the sessions only to a device that answers (see [protocol.md](protocol.md)), so other ESP32 boards do not receive them.
- Hold a finger on the screen to mute or unmute the sound.
- When nothing has arrived for six seconds, the CoreS3 shows 接続待ち (waiting for a connection). The numbers at the bottom are for troubleshooting: seconds since boot (`up`), bytes received (`rx`), time taken to draw once (`draw`), whether off-screen drawing is available (`cv`), and the screen size.

### Troubleshooting

- **The CoreS3 stays on 接続待ち:** look at `%LOCALAPPDATA%\andon\device\bridge.log`. A line such as `接続: COM6（cores3）` means that the bridge found it.
- **The log says 名乗らないので送らない (it did not identify itself):** press the RST button on the CoreS3 briefly. Unplugging the cable is not enough when it runs on its battery.
- **The screen is black, or nothing changes:** errors are not shown on the screen. Uncheck **外部デバイスに表示する**, then run this to see the error on the PC:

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
