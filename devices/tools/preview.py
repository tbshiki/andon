#!/usr/bin/env python3
"""CoreS3 の画面を PC で描いて PNG にする（実機と同じ screen.py と ja*.bin を使う）。

使い方: python devices/tools/preview.py [出力先のフォルダ]（既定は devices/out/）
Pillow が要る（pip install pillow）。実機の写真ではない。
"""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent  # devices/
sys.path.insert(0, str(ROOT / "common"))
sys.path.insert(0, str(ROOT / "cores3"))

from PIL import Image, ImageDraw  # noqa: E402

from andon_model import State  # noqa: E402
from ja_font import JaFont  # noqa: E402
from screen import Screen  # noqa: E402

FONTS = ROOT / "cores3" / "fonts"


def rgb(c):
    """0xRRGGBB（実機と同じ形）を PIL の (r, g, b) にする。"""
    return ((c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF)


class FakeGfx:
    """fillRect と fillScreen を PIL に流す。何回呼ばれたかも数える。"""

    def __init__(self, w, h):
        self.img = Image.new("RGB", (w, h))
        self.d = ImageDraw.Draw(self.img)
        self.calls = 0
        self.outside = 0  # 画面からはみ出した fillRect の数

    def fillRect(self, x, y, w, h, c):
        self.calls += 1
        if x < 0 or y < 0 or x + w > self.img.width or y + h > self.img.height:
            self.outside += 1
        if w > 0 and h > 0:
            self.d.rectangle([x, y, x + w - 1, y + h - 1], fill=rgb(c))

    def fillScreen(self, c):
        self.calls += 1
        self.d.rectangle([0, 0, self.img.width - 1, self.img.height - 1], fill=rgb(c))


def sample_state(now):
    rows = [
        ("d1", 0, "0", "許可待ち", "Claude", "表示の直し", "C:\\Users\\you\\src\\example-app", 125),
        ("d2", 2, "2", "実行中", "Codex", "テストを足す", "C:\\Users\\you\\src\\sample-tool", 765),
        ("d3", 1, "1", "完了", "Claude", "とても長いセッションの名前で右端が切れるかを見る",
         "C:\\Users\\you\\Documents\\projects\\nested\\deep\\folder-name", 3725),
        ("d4", 3, "shell", "シェル実行中", "Claude", "シェルの行", "C:\\Users\\you\\src\\shell", 60),
        ("d5", 3, "3", "待機", "Claude", "5 行目", "C:\\Users\\you\\src\\fifth", 5400),
        ("d6", 3, "3", "待機", "Codex", "6 行目", "C:\\Users\\you\\src\\sixth", 7200),
    ]
    return {
        "now": now, "alert": "waiting", "pending": 1,
        "rows": [{"key": k, "rank": r, "style": s, "label": lab, "agent": a, "name": n, "folder": f, "since": now - ago}
                 for (k, r, s, lab, a, n, f, ago) in rows],
    }


def render(kind, w, h, muted=False):
    gfx = FakeGfx(w, h)
    scr = Screen(gfx, JaFont(str(FONTS / "ja16.bin")), JaFont(str(FONTS / "ja24.bin")), w, h)
    if kind == "waiting":
        scr.waiting(("up 20s rx 664", "draw 85ms cv 1 %dx%d" % (w, h)))
    else:
        st = State()
        now = 1800000000
        st.apply(sample_state(now), 0)
        scr.list(st, muted, now, blink_on=False)
    return gfx


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "out"
    out.mkdir(parents=True, exist_ok=True)
    for name, kind, w, h, muted in (
        ("list-landscape", "list", 320, 240, False),
        ("list-landscape-muted", "list", 320, 240, True),
        ("list-portrait", "list", 240, 320, True),
        ("waiting-landscape", "waiting", 320, 240, False),
    ):
        gfx = render(kind, w, h, muted)
        path = out / (name + ".png")
        gfx.img.resize((w * 2, h * 2), Image.NEAREST).save(path)
        print("%s  fillRect %d 回" % (path, gfx.calls))


if __name__ == "__main__":
    main()
