"""andon の端末表示で共通の判定（MicroPython と PC の Python の両方で動く）。

画面に依存しないものだけを置く: 受けた行の組み立てと読み取り、状態の当てはめ、音を鳴らすかの判定、
経過の書き方、帯の文言と色、行の色、文字の切り詰め。
字の幅はフォントが決めるので、幅を測る関数（字 -> ピクセル）を引数で受け取る。

受けた値の型は信じない。型が違えば既定の値にする（例外でプログラムが止まると、古い一覧のまま固まるため）。
画面の大きさ、行の数、フォントは端末ごとのディレクトリで決める。
色は (r, g, b) で持ち、描く側で端末の形に変える（UIFlow2 は rgb888）。
"""


def _int(v, default=0):
    """整数（JSON の数）ならその値、ほかは default。真偽値は数とみなさない。"""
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
    """0xRRGGBB。UIFlow2 の M5.Lcd と canvas は、色をこの形で受け取る（RGB565 ではない）。"""
    return (r << 16) | (g << 8) | b


def row_colors(style):
    """行の (背景, 文字, 太字)。andon のダークテーマの色。"""
    style = str(style)
    if style == "0":  # 待ち（許可待ち・質問待ち）
        return (110, 38, 38), (255, 255, 255), True
    if style == "1":  # 完了
        return (52, 45, 25), (255, 255, 255), True
    if style == "2":  # 実行中
        return (23, 46, 31), (235, 235, 235), True
    if style == "shell":  # シェル実行中
        return (34, 45, 42), (235, 235, 235), True
    if style == "seen":  # 確認した待ち・エラー（まだ答えていない）
        return (68, 32, 32), (235, 235, 235), False
    # 無視した待ち・エラー（"ignored"）は、待機と同じ色
    return (25, 25, 25), (235, 235, 235), False  # 待機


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
    """帯の (背景, 文字, 左の文言)。alert は andon の Get-AlertLevel の値。"""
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
    """帯の右の文言。more は入りきらない行の数。short は幅が足りないときの短い形。"""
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


HALF_WIDTH = "…"  # フォントに無いときの幅の決め方で、ASCII のほかに半角とするもの


def char_width(ch, size):
    """フォントに字が無いときの幅: 半角（ASCII と「…」）は size の半分、それ以外は size。
    字があるときは、フォントの送り幅を使う（ja_font.JaFont.width）。"""
    return size // 2 if ord(ch) < 0x80 or ch in HALF_WIDTH else size


def text_width(s, width):
    """width は字の幅を返す関数（字 -> ピクセル）。"""
    w = 0
    for ch in s:
        w += width(ch)
    return w


def fit_tail(s, max_width, width):
    """幅に収まらなければ、後ろを切って「…」を付ける。字の幅は 1 回ずつしか測らない。"""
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
    """幅に収まらなければ、最後のフォルダ名だけを「…\\」の後に残す。それでも長ければ先頭を切る。"""
    if text_width(s, width) <= max_width:
        return s
    slash = max(s.rfind("\\"), s.rfind("/"))
    leaf = s[slash + 1:] if slash >= 0 else s
    total = width("…") + width("\\") + text_width(leaf, width)
    i = 0
    for ch in leaf:  # MicroPython の str は leaf[i] が先頭から数えるので、添字で回さない
        if total <= max_width:
            break
        total -= width(ch)
        i += 1
    return "…\\" + leaf[i:]


class LineBuffer:
    """1 バイトずつ受けて、改行で 1 行を返す。\\r は捨てる。

    bytes に足していくと、毎回作り直して小さい端末のメモリを食うので、bytearray に貯める。
    limit を超えた行は、次の改行まで読み捨てる（途中から別の行として読まない）。
    """

    def __init__(self, limit=16384):
        self.limit = limit
        self.buf = bytearray()
        self.skipping = False

    def feed(self, b):
        """b は 1 バイト（0-255 の数）。行がそろったら bytes を返し、ほかは None。"""
        if b == 10:  # 改行
            line = None if self.skipping else bytes(self.buf)
            self.buf = bytearray()
            self.skipping = False
            return line if line and line.strip() else None
        if b == 13 or self.skipping:  # 復帰（\\r）
            return None
        self.buf.append(b)
        if len(self.buf) > self.limit:  # 長すぎる行は捨てる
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
    """受けた状態。ticks_sec は端末が動き出してからの秒（時計が無いので、ハートビートの now で合わせる）。"""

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
        """状態を当てはめ、鳴らす音（'waiting' / 'done' / None）を返す。"""
        # state の now は、andon が state.json を書いた時刻で、古いことがある（中身が変わったときしか書かない）。
        # ハートビートで時計を合わせたあとは使わない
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
    """1 行の JSON を ('state', dict) / ('hb', now) / ('who', None) / (None, None) にする。loads は json.loads。

    MicroPython の json.loads は文字列しか受け付けないので、バイト列なら先に UTF-8 で文字列にする
    （PC の Python はバイト列も読めるので、PC のテストだけでは気付けない）。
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
    if t == "who":  # ブリッジが名乗りを求めている
        return "who", None
    return None, None


def hello_line(device):
    """名乗りの行（改行なし）。ブリッジは、これを返した端末にだけ状態を送る。"""
    return '{"t":"hello","device":"%s","proto":1}' % device
