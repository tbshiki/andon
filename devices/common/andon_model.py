"""The logic shared by andon's device displays (runs in both MicroPython and Python on a PC).

Only what does not depend on the screen is here: assembling and reading the received lines, applying the state, deciding whether to play a sound,
the form of the elapsed time, the text and colors of the header, the colors of the rows, and shortening text.
The font decides the width of a character, so a function that measures it (character -> pixels) is passed as an argument.

The types of received values are not trusted. A value of another type becomes the default (if an exception stopped the program, an old list would stay on the screen).
The size of the screen, the number of rows and the fonts are decided in the directory of each device.
Colors are (r, g, b), and the drawing side converts them to the form of the device (rgb888 for UIFlow2).
"""


def _int(v, default=0):
    """The value if it is an integer (a JSON number), otherwise default. A boolean does not count as a number."""
    if isinstance(v, bool):
        return default
    if isinstance(v, int):
        return v
    if isinstance(v, float):
        return int(v)
    return default


def _str(v):
    return v if isinstance(v, str) else ""


def rgb888(r, g, b):
    """0xRRGGBB. M5.Lcd and canvas of UIFlow2 take colors in this form (not RGB565)."""
    return (r << 16) | (g << 8) | b


def row_colors(style):
    """The (background, text, bold) of a row. The colors of andon's dark theme."""
    style = str(style)
    if style == "0":  # waiting (for permission or an answer)
        return (110, 38, 38), (255, 255, 255), True
    if style == "1":  # finished
        return (52, 45, 25), (255, 255, 255), True
    if style == "2":  # running
        return (23, 46, 31), (235, 235, 235), True
    if style == "shell":  # shell running
        return (34, 45, 42), (235, 235, 235), True
    if style == "seen":  # a wait or an error that was seen (not answered yet)
        return (68, 32, 32), (235, 235, 235), False
    # An ignored wait or error ("ignored") has the same color as idle
    return (25, 25, 25), (235, 235, 235), False  # idle


# The texts that the device makes itself, in Japanese and English. The texts of the statuses come from andon.
TEXTS = {
    "pending": ("待ち %d 件", "%d waiting"),
    "busy": ("実行中", "Running"),
    "more": ("ほか %d 件", "+%d more"),
    "muted": ("消音", "Muted"),
    "seconds": ("%d秒", "%ds"),
    "minutes": ("%d分", "%dm"),
    "hours": ("%d時間%d分", "%dh %dm"),
    "permission": ("許可待ち %d", "Permission %d"),
    "done": ("完了 %d", "Finished %d"),
    "empty": ("セッションはありません", "No sessions"),
    "disconnected": ("接続待ち", "Waiting for andon"),
    "connect": ("USBでWindowsに繋いでください", "Connect to Windows with USB"),
}


def tr(key, lang):
    """The text for key. lang is "en" for English, and anything else is Japanese."""
    return TEXTS[key][1 if lang == "en" else 0]


def header_style(alert, pending, lang="ja"):
    """The (background, text, text on the left) of the header. alert is the value of Get-AlertLevel in andon."""
    pending = _int(pending)
    if alert == "waiting":
        bg, fg = (200, 50, 50), (255, 255, 255)
    elif alert == "done":
        bg, fg = (225, 185, 40), (40, 40, 40)
    elif alert == "busy":
        bg, fg = (45, 160, 75), (255, 255, 255)
    else:
        bg, fg = (90, 90, 90), (255, 255, 255)
    if pending > 0:
        text = tr("pending", lang) % pending
    elif alert == "busy":
        text = tr("busy", lang)
    else:
        text = "andon"
    return bg, fg, text


def header_right(more, muted, short=False, lang="ja"):
    """The text on the right of the header. more is the number of rows that do not fit. short is the short form for a narrow screen."""
    if short:
        right = "+%d" % more if more > 0 else ""
        sep = " "
    else:
        right = tr("more", lang) % more if more > 0 else ""
        sep = "  "
    if muted:
        text = tr("muted", lang)
        right = right + sep + text if right else text
    return right


def format_elapsed(since, now_sec, lang="ja"):
    since = _int(since)
    if since <= 0:
        return ""
    diff = int(now_sec - since)
    if diff < 0:
        diff = 0
    if diff < 60:
        return tr("seconds", lang) % diff
    if diff < 3600:
        return tr("minutes", lang) % (diff // 60)
    return tr("hours", lang) % (diff // 3600, (diff % 3600) // 60)


HALF_WIDTH = "…"  # besides ASCII, what counts as half-width when the font does not have the character


def char_width(ch, size):
    """The width of a character that is not in the font: half of size for half-width ones (ASCII and "…"), size otherwise.
    For a character in the font, its advance width is used (ja_font.JaFont.width)."""
    return size // 2 if ord(ch) < 0x80 or ch in HALF_WIDTH else size


def text_width(s, width):
    """width is a function that returns the width of a character (character -> pixels)."""
    w = 0
    for ch in s:
        w += width(ch)
    return w


def fit_tail(s, max_width, width):
    """If it does not fit, cuts the end and adds "…". Measures the width of each character only once."""
    if text_width(s, width) <= max_width:
        return s
    room = max_width - width("…")
    used = 0
    for i, ch in enumerate(s):
        used += width(ch)
        if used > room:
            return s[:i] + "…"
    return s + "…"


def fit_folder(s, max_width, width):
    """If it does not fit, keeps only the name of the last folder after "…\\". If that is still too long, cuts its start."""
    if text_width(s, width) <= max_width:
        return s
    slash = max(s.rfind("\\"), s.rfind("/"))
    leaf = s[slash + 1:] if slash >= 0 else s
    total = width("…") + width("\\") + text_width(leaf, width)
    i = 0
    for ch in leaf:  # leaf[i] of a str in MicroPython counts from the start each time, so do not loop with an index
        if total <= max_width:
            break
        total -= width(ch)
        i += 1
    return "…\\" + leaf[i:]


class LineBuffer:
    """Takes one byte at a time, and returns a line at each newline. Drops \\r.

    Adding to bytes would make a new object each time and use up the memory of a small device, so it collects them in a bytearray.
    A line longer than limit is dropped up to the next newline (its rest is not read as another line).
    """

    def __init__(self, limit=16384):
        self.limit = limit
        self.buf = bytearray()
        self.skipping = False

    def feed(self, b):
        """b is one byte (a number from 0 to 255). Returns bytes when a line is complete, and None otherwise."""
        if b == 10:  # newline
            line = None if self.skipping else bytes(self.buf)
            self.buf = bytearray()
            self.skipping = False
            return line if line and line.strip() else None
        if b == 13 or self.skipping:  # carriage return (\\r)
            return None
        self.buf.append(b)
        if len(self.buf) > self.limit:  # drop a line that is too long
            self.buf = bytearray()
            self.skipping = True
        return None


# The status codes for the Japanese labels, for an andon before 0.7.0, which does not send "status"
OLD_LABELS = (("許可待ち", "permission"), ("許可要求", "request"), ("質問待ち", "question"))


def status_code(row):
    code = row.get("status")
    if isinstance(code, str):
        return code
    label = _str(row.get("label"))
    for text, code in OLD_LABELS:
        if label.startswith(text):
            return code
    return ""


class State:
    """The received state. ticks_sec is the number of seconds since the device started (it has no clock, so now in the heartbeat sets it)."""

    def __init__(self):
        self.alert = "none"
        self.pending = 0
        self.rows = []
        self.have = False
        self.lang = None  # "ja" or "en", or None until the first state arrives
        self.clock_offset = 0  # epoch_sec = ticks_sec + clock_offset
        self.clock_from_hb = False
        self.prev_rank = {}

    def apply(self, state, ticks_sec):
        """Applies a state and returns the sound to play ('waiting' / 'done' / None)."""
        # now in state is when andon wrote state.json, which can be old (it is written only when the contents change).
        # After a heartbeat has set the clock, it is not used
        now = _int(state.get("now"))
        if now > 0 and not self.clock_from_hb:
            self.clock_offset = now - ticks_sec
        self.lang = "en" if state.get("lang") == "en" else "ja"  # an andon before 0.7.0 sends no lang and is Japanese
        self.alert = _str(state.get("alert")) or "none"
        self.pending = max(0, _int(state.get("pending")))
        rows = []
        src = state.get("rows")
        for r in (src if isinstance(src, list) else ()):
            if not isinstance(r, dict):
                continue
            rank = _int(r.get("rank"), 3)
            style = r.get("style")
            rows.append({
                "key": str(r.get("key")),
                "rank": rank if 0 <= rank <= 3 else 3,
                "style": "3" if style is None else str(style),
                "status": status_code(r),
                "label": _str(r.get("text")) or _str(r.get("label")),
                "agent": _str(r.get("agent")),
                "name": _str(r.get("name")),
                "folder": _str(r.get("folder")),
                "since": _int(r.get("since")),
                "unread": bool(r.get("unread")),
            })
        new_waiting = False
        new_done = False
        for row in rows:
            prev = self.prev_rank.get(row["key"], 99)
            if row["rank"] == 0 and prev != 0:
                new_waiting = True
            if row["rank"] == 1 and prev > 1:
                new_done = True
        self.prev_rank = {row["key"]: row["rank"] for row in rows}
        self.rows = rows
        self.have = True
        if new_waiting:
            return "waiting"
        if new_done:
            return "done"
        return None

    def set_clock(self, now, ticks_sec):
        now = _int(now)
        if now > 0:
            self.clock_offset = now - ticks_sec
            self.clock_from_hb = True

    def epoch_sec(self, ticks_sec):
        return ticks_sec + self.clock_offset


def parse_line(line, loads):
    """Turns one line of JSON into ('state', dict) / ('hb', now) / ('who', None) / (None, None). loads is json.loads.

    json.loads of MicroPython accepts only strings, so bytes are first decoded as UTF-8
    (Python on a PC can read bytes too, so tests on a PC alone would not notice).
    """
    try:
        if isinstance(line, (bytes, bytearray)):
            line = line.decode("utf-8")
        doc = loads(line)
    except Exception:
        return None, None
    if not isinstance(doc, dict):
        return None, None
    t = doc.get("t")
    if t == "state":
        st = doc.get("state")
        return ("state", st) if isinstance(st, dict) else (None, None)
    if t == "hb":
        return "hb", doc.get("now") or 0
    if t == "who":  # the bridge asks the device to identify itself
        return "who", None
    return None, None


def hello_line(device):
    """The line in which the device identifies itself (without a newline). The bridge sends the state only to a device that returned it."""
    return '{"t":"hello","device":"%s","proto":1}' % device
