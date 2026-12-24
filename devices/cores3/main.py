"""andon's display (CoreS3, MicroPython of UIFlow2).

Receives JSON separated by newlines over USB serial from the bridge (andon-device-bridge.ps1 of andon) (devices/protocol.md):
  {"t":"state","state":{...}}, and {"t":"hb","now":<Unix seconds>} every 2 seconds
It does not use the network. 6 seconds after the last data, it shows that it is waiting for a connection.
After repeated exceptions, it drops the received state and shows that too (so that an old list does not stay on the screen).

The interactive prompt (REPL) of MicroPython uses the same USB serial. To connect with the bridge, put this file at
/flash/main.py, and set UIFlow2 to run main.py directly at startup.
If there is a file /flash/demo, it shows made-up rows (to check Japanese text and the colors).
"""
import gc
import sys
import time

import M5

try:
    import ujson as json
except ImportError:
    import json
try:
    import uselect as select
except ImportError:
    import select

import config
from andon_model import LineBuffer, State, hello_line, parse_line
from ja_font import JaFont
from screen import Screen

# When Ctrl+C (0x03) arrives over USB, MicroPython stops the program. Do not turn this off
# (with micropython.kbd_intr(-1)), or mpremote could not stop it to replace files either.
# Control characters in JSON are escaped, as in \u0003, so the lines of the bridge never contain 0x03.

LCD = M5.Lcd
DEVICE = "cores3"  # the name with which it identifies itself (protocol.md)
MAX_ERRORS = 5  # after this many exceptions without drawing, drop the received state (it draws every 0.5 seconds)


def _try(fn):
    try:
        return fn()
    except Exception:
        return None


def _exists(path):
    try:
        open(path).close()
        return True
    except OSError:
        return False


def _path(name):
    return name if _exists(name) else "/flash/" + name


class App:
    def __init__(self):
        M5.begin()
        if config.ROTATION is not None:
            LCD.setRotation(config.ROTATION)
        self.w = LCD.width()
        self.h = LCD.height()
        # Drawing on a canvas in the background and showing it at once avoids flicker. If that is not possible, draw directly.
        self.canvas = _try(lambda: LCD.newCanvas(self.w, self.h, 16, True))
        gfx = self.canvas if self.canvas is not None else LCD
        self.screen = Screen(gfx, JaFont(_path("ja16.bin")), JaFont(_path("ja24.bin")), self.w, self.h)
        _try(lambda: M5.Speaker.setVolume(config.VOLUME))
        self.state = State()
        self.muted = False
        self.last_msg = time.ticks_ms()
        self.received = False
        self.rx_bytes = 0
        self.draw_ms = 0
        self.touch_start = 0
        self.touch_handled = False
        self.lines = LineBuffer(16384)
        self.errors = 0  # the number of exceptions since it last drew
        self.error_total = 0
        self.demo = _exists(_path("demo"))
        self.poll = select.poll()
        self.poll.register(sys.stdin, select.POLLIN)
        self.stdin = getattr(sys.stdin, "buffer", sys.stdin)

    # Receiving ------------------------------------------------------------

    def read_serial(self, limit=2048):
        n = 0
        while n < limit and self.poll.poll(0):
            ch = self.stdin.read(1)
            if not ch:
                break
            if isinstance(ch, str):
                ch = ch.encode()
            n += len(ch)
            for b in ch:
                line = self.lines.feed(b)
                if line is not None:
                    self.handle_line(line)
        self.rx_bytes += n
        # Once connected, data that arrives also counts as connected in the middle of a line.
        # With many sessions, sending the line with the state takes several seconds, and no line is complete during that time
        if n and self.received:
            self.last_msg = time.ticks_ms()

    def handle_line(self, line):
        kind, payload = parse_line(line, json.loads)
        if kind is None:
            return
        if kind == "who":  # identify itself. The bridge sends the state only to a device that did
            sys.stdout.write(hello_line(DEVICE) + "\n")
            return
        self.last_msg = time.ticks_ms()
        self.received = True
        ticks = time.ticks_ms() // 1000
        if kind == "state":
            sound = self.state.apply(payload, ticks)
            if sound:
                self.beep(sound)
            self.render()
        elif kind == "hb":
            self.state.set_clock(payload, ticks)

    # Sound and drawing ------------------------------------------------------------

    def beep(self, kind):
        if self.muted:
            return
        if kind == "waiting":
            _try(lambda: M5.Speaker.tone(880, 120))
            time.sleep_ms(160)
            _try(lambda: M5.Speaker.tone(880, 120))
        elif kind == "done":
            _try(lambda: M5.Speaker.tone(660, 100))

    def connected(self):
        if self.demo:
            return True
        return self.received and self.state.have and time.ticks_diff(time.ticks_ms(), self.last_msg) < config.TIMEOUT_MS

    def render(self):
        start = time.ticks_ms()
        if self.connected():
            _try(lambda: LCD.setBrightness(config.BRIGHTNESS))
            now_sec = self.state.epoch_sec(time.ticks_ms() // 1000)
            blink_on = (time.ticks_ms() // 600) % 2 == 1
            self.screen.list(self.state, self.muted, now_sec, blink_on)
        else:
            _try(lambda: LCD.setBrightness(config.BRIGHTNESS_WAITING))
            lines = ()
            if config.SHOW_DIAG:
                lines = (
                    "up %ds rx %d err %d" % (time.ticks_ms() // 1000, self.rx_bytes, self.error_total),
                    "draw %dms cv %d %dx%d" % (self.draw_ms, 1 if self.canvas is not None else 0, self.w, self.h),
                )
            self.screen.waiting(lines, self.state.lang)
        if self.canvas is not None:
            self.canvas.push(0, 0)
        self.draw_ms = time.ticks_diff(time.ticks_ms(), start)
        self.errors = 0  # it could draw

    # Touch ---------------------------------------------------------------

    def check_touch(self):
        pressed = bool(_try(lambda: M5.Touch.getCount() > 0))
        if pressed:
            if self.touch_start == 0:
                self.touch_start = time.ticks_ms()
                self.touch_handled = False
            if not self.touch_handled and time.ticks_diff(time.ticks_ms(), self.touch_start) >= 800:
                self.muted = not self.muted  # a long press turns the sound off and on
                self.touch_handled = True
                self.render()
        else:
            self.touch_start = 0

    # Running ---------------------------------------------------------------

    def load_demo(self):
        ticks = time.ticks_ms() // 1000
        now = 1800000000
        rows = [
            ("d1", 0, "0", "許可待ち", "Claude", "表示の直し", "C:\\Users\\you\\src\\example-app", 125),
            ("d2", 2, "2", "実行中", "Codex", "テストを足す", "C:\\Users\\you\\src\\sample-tool", 765),
            ("d3", 1, "1", "完了", "Claude", "とても長いセッションの名前で右端が切れるかを見る", "C:\\Users\\you\\Documents\\projects\\nested\\deep\\folder-name", 3725),
            ("d4", 3, "3", "待機", "Claude", "待機の行", "C:\\Users\\you\\src\\idle", 5400),
            ("d5", 3, "shell", "シェル実行中", "Claude", "5 行目（横長では出ない）", "C:\\Users\\you\\src\\fifth", 60),
        ]
        self.state.apply({
            "now": now, "alert": "waiting", "pending": 2,
            "rows": [{"key": k, "rank": r, "style": s, "label": l, "agent": a, "name": n, "folder": f, "since": now - ago}
                     for (k, r, s, l, a, n, f, ago) in rows],
        }, ticks)

    def run(self):
        if self.demo:
            self.load_demo()
        self.render()
        last_render = time.ticks_ms()
        while True:
            try:
                M5.update()
                self.read_serial()
                self.check_touch()
                if time.ticks_diff(time.ticks_ms(), last_render) >= 500:  # update the elapsed time and the blinking
                    last_render = time.ticks_ms()
                    self.render()
            except Exception:  # does not catch KeyboardInterrupt (Ctrl+C), so that mpremote can stop it
                self.errors += 1
                self.error_total += 1
                gc.collect()
                if self.errors >= MAX_ERRORS:
                    # Drawing may fail every time with the same state, so drop the received state and go back to waiting for a connection.
                    # It is applied again when the bridge sends it the next time
                    self.errors = 0
                    lang = self.state.lang
                    self.state = State()
                    self.state.lang = lang
                    self.lines = LineBuffer(16384)
                    _try(self.render)
            time.sleep_ms(10)


App().run()
