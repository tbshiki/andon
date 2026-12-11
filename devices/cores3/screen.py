"""CoreS3 の画面の組み立て（MicroPython 用。PC のプレビューでも同じものを使う）。

gfx は fillRect(x, y, w, h, color) と fillScreen(color) を持つもの（実機は canvas か LCD）。色は 0xRRGGBB。
画面の大きさは実機から読む。行の数は高さから決める（横長の 320x240 なら 4 行、縦長の 240x320 なら 5 行）。
字の幅はフォントの送り幅で測る。名前とフォルダの切り詰めは、0.5 秒ごとに描き直すたびに計算しないよう覚えておく。
"""
from andon_model import (
    fit_folder, fit_tail, format_elapsed, header_right, header_style,
    rgb888, row_colors, text_width,
)

HEADER_H = 32
ROW_H = 52
LINE_H = 17
BG = (25, 25, 25)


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
        """fit_tail / fit_folder の結果を覚えておく。一覧が変われば中身も変わるので、溜まったら捨てる。"""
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
        bg, fg, text = header_style(state.alert, state.pending)
        self.gfx.fillRect(0, 0, self.w, HEADER_H, rgb888(*bg))
        self.f24.draw_text(self.gfx, text, 8, 4, rgb888(*fg))
        left_end = 8 + text_width(text, self.f24.width)
        more = len(state.rows) - self.max_rows
        right = header_right(more, muted)
        if right and self.w - 8 - text_width(right, self.f16.width) < left_end + 8:
            right = header_right(more, muted, short=True)  # 左の文言と重なるなら短く書く
        if right:
            self._right16(right, self.w - 8, 8, fg)

    def row(self, row, index, now_sec, blink_on):
        w = self.w
        y = HEADER_H + index * ROW_H
        bg, fg, bold = row_colors(row["style"])
        if blink_on and row["rank"] <= 1:  # 待ちと完了は点滅する
            bg = tuple(min(255, c + 45) for c in bg)
        self.gfx.fillRect(0, y, w, ROW_H, rgb888(*bg))
        self.gfx.fillRect(0, y + ROW_H - 1, w, 1, rgb888(55, 55, 55))
        top = y + 2
        elapsed = format_elapsed(row["since"], now_sec)
        label_max = w - 12 - (text_width(elapsed, self.f16.width) + 10 if elapsed else 0)
        self._text16(self._fit(fit_tail, row["label"], label_max), 6, top, fg, bold)
        if elapsed:
            self._right16(elapsed, w - 6, top, fg)
        agent = self._fit(fit_tail, row["agent"], w // 3)
        name_max = w - 12 - (text_width(agent, self.f16.width) + 10 if agent else 0)
        self._text16(self._fit(fit_tail, row["name"], name_max), 6, top + LINE_H, fg)
        if agent:
            self._right16(agent, w - 6, top + LINE_H, (160, 160, 160))
        self._text16(self._fit(fit_folder, row["folder"], w - 12), 6, top + LINE_H * 2, fg)

    def list(self, state, muted, now_sec, blink_on):
        self.gfx.fillScreen(rgb888(*BG))
        self.header(state, muted)
        for i, row in enumerate(state.rows[:self.max_rows]):
            self.row(row, i, now_sec, blink_on)
        if not state.rows:
            self._center(self.f16, "セッションはありません", HEADER_H + (self.h - HEADER_H) // 2 - 8, (160, 160, 160))

    def waiting(self, diag_lines=()):
        """接続待ち。diag_lines は画面の下に小さく出す数字（動いている秒、受け取ったバイトなど）。"""
        self.gfx.fillScreen(rgb888(*BG))
        mid = self.h // 2
        self._center(self.f24, "andon", mid - 42, (235, 235, 235))
        self._center(self.f24, "接続待ち", mid - 7, (235, 235, 235))
        self._center(self.f16, "USBでWindowsに繋いでください", mid + 32, (160, 160, 160))
        y = self.h - 18 * len(diag_lines) - 2
        for line in diag_lines:
            self._center(self.f16, line, y, (235, 200, 80))
            y += 18
