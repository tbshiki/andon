"""CoreS3 の画面の組み立て（MicroPython 用。PC のプレビューでも同じものを使う）。

gfx は fillRect(x, y, w, h, color) と fillScreen(color) を持つもの（実機は canvas か LCD）。色は 0xRRGGBB。
画面の大きさは実機から読む。行の数は高さから決める（横長の 320x240 なら 4 行、縦長の 240x320 なら 5 行）。
字の幅はフォントの送り幅で測る。名前とフォルダの切り詰めは、0.5 秒ごとに描き直すたびに計算しないよう覚えておく。
"""
from andon_model import (
    fit_tail, format_elapsed, header_right, header_style,
    rgb888, row_colors, text_width, tr,
)

HEADER_H = 32
ROW_H = 52
LINE_H = 17
BG = (25, 25, 25)
SECONDARY = (158, 164, 173)
RED = (255, 137, 127)
YELLOW = (255, 221, 88)
GREEN = (129, 219, 145)
NEUTRAL = (178, 182, 190)
AGENTS = {"Claude": (255, 192, 156), "Codex": (157, 217, 255)}
BADGE_SIZE = 24
LEFT = BADGE_SIZE + 2 * 5

# 24px の枠内に、記号を 3px 単位で描く。
BADGES = {
    "0": (RED, ("   #", "   #", "   #", "   #", "", "   #")),
    "?": (RED, ("  ###", " #   #", "    #", "   #", "", "   #")),
    "1": (YELLOW, ("      #", "     #", "    #", " # #", "  #")),
    "2": (GREEN, (" ##", " # ##", " #   ##", " #   ##", " # ##", " ##")),
    "shell": (GREEN, (" #", "  #", "   #", "  #", " #  ###")),
    "ignored": (NEUTRAL, (" #    #", "  #  #", "   ##", "   ##", "  #  #", " #    #")),
    "3": (NEUTRAL, ("  #  #", "  #  #", "  #  #", "  #  #", "  #  #", "  #  #")),
}


def folder_name(path, max_width, width):
    # Orca の「接続先: パス」は接続先を残す。
    split = path.find(": ")
    start = split + 2 if split >= 0 else 0
    cwd = path[start:]
    clean = cwd.rstrip("/\\")
    leaf = clean[max(clean.rfind("/"), clean.rfind("\\")) + 1:]
    if not leaf or leaf.endswith(":"):
        leaf = cwd
    return fit_tail(path[:start] + leaf, max_width, width)


def summary(state):
    approval = done = pending = 0
    for row in state.rows:
        if row["rank"] <= 1:
            pending += 1
            if row["rank"] == 1:
                done += 1
            elif row["status"] in ("permission", "request"):
                approval += 1
    # 送信サイズの上限で待ちや完了が欠けたら、全体の件数だけを使う。
    if pending != state.pending:
        return None
    return approval, done


class Screen:
    def __init__(self, gfx, font16, font24, width, height):
        self.gfx = gfx
        self.f16 = font16
        self.f24 = font24
        self.w = width
        self.h = height
        self.max_rows = max(1, (height - HEADER_H) // ROW_H)
        self._fits = {}

    def _fit(self, fn, s, max_width):
        """切り詰めた結果を覚えておく。溜まったら捨てる。"""
        key = (fn, s, max_width)
        hit = self._fits.get(key)
        if hit is None:
            if len(self._fits) >= 64:
                self._fits = {}
            hit = fn(s, max_width, self.f16.width)
            self._fits[key] = hit
        return hit

    def _text16(self, s, x, y, rgb, bold=False):
        return self.f16.draw_text(self.gfx, s, x, y, rgb888(*rgb), bold)

    def _right16(self, s, right_x, y, rgb, bold=False):
        return self._text16(s, right_x - text_width(s, self.f16.width), y, rgb, bold)

    def _center(self, font, s, y, rgb):
        font.draw_text(self.gfx, s, (self.w - text_width(s, font.width)) // 2, y, rgb888(*rgb))

    def header(self, state, muted):
        more = len(state.rows) - self.max_rows
        lang = state.lang
        right = header_right(more, muted, lang=lang)
        counts = summary(state)
        fg = NEUTRAL
        if counts is not None:
            approval, done = counts
            a, b = tr("permission", lang) % approval, tr("done", lang) % done
            split = 14 + text_width(a, self.f16.width)
            left_end = split + 7 + text_width(b, self.f16.width)
            if left_end + 12 + text_width(right, self.f16.width) > self.w:
                right = header_right(more, muted, short=True, lang=lang)
            if left_end + 12 + text_width(right, self.f16.width) > self.w:
                counts = None
        if counts is None:
            bg, fg, text = header_style(state.alert, state.pending, lang)
            self.gfx.fillRect(0, 0, self.w, HEADER_H, rgb888(*bg))
            right = header_right(more, muted, short=True, lang=lang)
            room = self.w - 20 - text_width(right, self.f16.width)
            self._text16(self._fit(fit_tail, text, room), 8, 8, fg, True)
        else:
            self._text16(a, 8, 8, RED if approval else fg, True)
            self.gfx.fillRect(split, 8, 1, 16, 0x55585E)
            self._text16(b, split + 7, 8, YELLOW if done else fg, True)
        if right:
            self._right16(right, self.w - 8, 8, fg)
        self.gfx.fillRect(0, HEADER_H - 1, self.w, 1, 0x373737)

    def badge(self, style, status, y):
        key = style
        if style in ("0", "seen"):
            key = "?" if status == "question" else "0"
        color, pixels = BADGES.get(key, BADGES["3"])
        if style == "seen":
            color = (223, 153, 153)
        c = rgb888(*color)
        fill = self.gfx.fillRect
        for dy in (0, 22):
            fill(9, y + dy, 16, 2, c)
        for x in (5, 27):
            fill(x, y + 4, 2, 16, c)
        for dy in (1, 20):
            fill(6, y + dy, 3, 3, c)
            fill(25, y + dy, 3, 3, c)
        x = 6 if key in ("0", "?") else 5
        top = y + (BADGE_SIZE - len(pixels) * 3) // 2
        for j, line in enumerate(pixels):
            for i, pixel in enumerate(line):
                if pixel == "#":
                    fill(x + i * 3, top + j * 3, 3, 3, c)

    def row(self, row, index, now_sec, blink_on, lang="ja"):
        w = self.w
        y = HEADER_H + index * ROW_H
        bg, fg, bold = row_colors(row["style"])
        if blink_on and row["rank"] <= 1:  # 待ちと完了は点滅する
            bg = tuple(min(255, c + 45) for c in bg)
        self.gfx.fillRect(0, y, w, ROW_H, rgb888(*bg))
        self.gfx.fillRect(0, y + ROW_H - 1, w, 1, rgb888(55, 55, 55))
        top = y + 2
        elapsed = format_elapsed(row["since"], now_sec, lang)
        self.badge(row["style"], row["status"], y + (ROW_H - BADGE_SIZE) // 2)
        ignored = row["style"] == "ignored"
        if ignored:
            fg = SECONDARY
        available = w - LEFT - 6
        label_max = available - (text_width(elapsed, self.f16.width) + 10 if elapsed else 0)
        self._text16(self._fit(fit_tail, row["label"], label_max), LEFT, top, fg, bold)
        if elapsed:
            self._right16(elapsed, w - 6, top, fg)
        agent = self._fit(fit_tail, row["agent"], w // 3)
        name_max = available - (text_width(agent, self.f16.width) + 10 if agent else 0)
        name_color = SECONDARY if ignored else (207, 211, 218)
        self._text16(self._fit(fit_tail, row["name"], name_max), LEFT, top + LINE_H, name_color)
        if agent:
            color = SECONDARY if ignored else AGENTS.get(agent, NEUTRAL)
            self._right16(agent, w - 6, top + LINE_H, color)
        self._text16(self._fit(folder_name, row["folder"], available), LEFT, top + LINE_H * 2, SECONDARY)

    def list(self, state, muted, now_sec, blink_on):
        self.gfx.fillScreen(rgb888(*BG))
        self.header(state, muted)
        for i, row in enumerate(state.rows[:self.max_rows]):
            self.row(row, i, now_sec, blink_on, state.lang)
        if not state.rows:
            self._center(self.f16, tr("empty", state.lang), HEADER_H + (self.h - HEADER_H) // 2 - 8, (160, 160, 160))

    def waiting(self, diag_lines=(), lang=None):
        """接続待ち。diag_lines は画面の下に小さく出す数字（動いている秒、受け取ったバイトなど）。

        Before the first state (lang is None), the device does not know the language, so it shows both.
        """
        self.gfx.fillScreen(rgb888(*BG))
        mid = self.h // 2
        self._center(self.f24, "andon", mid - 42, (235, 235, 235))
        self._center(self.f24, tr("disconnected", lang), mid - 7, (235, 235, 235))
        self._center(self.f16, tr("connect", lang), mid + 32, (160, 160, 160))
        if lang is None:
            self._center(self.f16, tr("connect", "en"), mid + 52, (160, 160, 160))
        y = self.h - 18 * len(diag_lines) - 2
        for line in diag_lines:
            self._center(self.f16, line, y, (235, 200, 80))
            y += 18
