#!/usr/bin/env python3
"""Draws the screen of the CoreS3 on a PC as PNG files (with the same screen.py and ja*.bin as the device).

Usage: python devices/tools/preview.py [output folder] (default: devices/out/)
Needs Pillow (pip install pillow). These are not photos of the device.
"""
import argparse
import json
import os
import sys
import time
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
    """Turns 0xRRGGBB (the form on the device) into (r, g, b) for PIL."""
    return ((c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF)


class FakeGfx:
    """Passes fillRect and fillScreen to PIL, and counts the calls."""

    def __init__(self, w, h):
        self.img = Image.new("RGB", (w, h))
        self.d = ImageDraw.Draw(self.img)
        self.calls = 0
        self.outside = 0  # the number of fillRect calls outside the screen

    def fillRect(self, x, y, w, h, c):
        self.calls += 1
        if x < 0 or y < 0 or x + w > self.img.width or y + h > self.img.height:
            self.outside += 1
        if w > 0 and h > 0:
            self.d.rectangle([x, y, x + w - 1, y + h - 1], fill=rgb(c))

    def fillScreen(self, c):
        self.calls += 1
        self.d.rectangle([0, 0, self.img.width - 1, self.img.height - 1], fill=rgb(c))


def sample_state_en(now):
    """The state that an English andon sends. "label" stays Japanese (devices/protocol.md)."""
    rows = [
        ("d1", 0, "0", "permission", "許可待ち", "Needs permission", "Claude", "Fix the login form", "C:\\Users\\you\\src\\example-app", 125),
        ("d2", 3, "seen", "question", "質問待ち（確認済み）", "Needs answer (seen)", "Codex", "Add tests", "C:\\Users\\you\\src\\sample-tool", 765),
        ("d3", 1, "1", "done", "完了", "Finished", "Claude", "A long session name that does not fit in one line",
         "C:\\Users\\you\\Documents\\projects\\nested\\deep\\folder-name", 3725),
        ("d4", 3, "ignored", "permission", "無視（許可待ち）", "Ignored (needs permission)", "Claude", "Shell", "C:\\Users\\you\\src\\shell", 86000),
        ("d5", 2, "2", "busy", "実行中", "Running", "Claude", "Fifth", "C:\\Users\\you\\src\\fifth", 40),
        ("d6", 3, "3", "idle", "待機", "Idle", "Codex", "Sixth", "C:\\Users\\you\\src\\sixth", 7200),
    ]
    return {
        "lang": "en", "now": now, "alert": "waiting", "pending": 2,
        "rows": [{"key": k, "rank": r, "style": s, "status": c, "label": lab, "text": x, "agent": a, "name": n, "folder": f,
                  "since": now - ago} for (k, r, s, c, lab, x, a, n, f, ago) in rows],
    }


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
        "now": now, "alert": "waiting", "pending": 2,
        "rows": [{"key": k, "rank": r, "style": s, "label": lab, "agent": a, "name": n, "folder": f, "since": now - ago}
                 for (k, r, s, lab, a, n, f, ago) in rows],
    }


def render(kind, w, h, muted=False, state=None, lang=None):
    gfx = FakeGfx(w, h)
    scr = Screen(gfx, JaFont(str(FONTS / "ja16.bin")), JaFont(str(FONTS / "ja24.bin")), w, h)
    if kind == "waiting":
        scr.waiting(("up 20s rx 664", "draw 85ms cv 1 %dx%d" % (w, h)), lang)
    else:
        st = State()
        now = int(time.time()) if state is not None else 1800000000
        sample = sample_state_en if lang == "en" else sample_state
        st.apply(state if state is not None else sample(now), 0)
        scr.list(st, muted, now, blink_on=False)
    return gfx


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", nargs="?", type=Path, default=ROOT / "out")
    parser.add_argument("--current", action="store_true", help="save the current list as a PNG in landscape")
    args = parser.parse_args()
    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    if args.current:
        try:
            source = Path(os.environ["LOCALAPPDATA"]) / "andon" / "device" / "state.json"
            state = json.loads(source.read_text(encoding="utf-8-sig"))
        except (KeyError, OSError, ValueError):
            parser.error("Cannot read the list. Check \"Show on a USB device\" in andon.")
        path = out / "current.png"
        render("list", 320, 240, state=state).img.save(path)
        print(path)
        return
    for name, kind, w, h, muted, lang in (
        ("list-landscape", "list", 320, 240, False, "ja"),
        ("list-landscape-muted", "list", 320, 240, True, "ja"),
        ("list-portrait", "list", 240, 320, True, "ja"),
        ("waiting-landscape", "waiting", 320, 240, False, "ja"),
        ("list-landscape-en", "list", 320, 240, False, "en"),
        ("list-landscape-muted-en", "list", 320, 240, True, "en"),
        ("list-portrait-en", "list", 240, 320, True, "en"),
        ("waiting-landscape-en", "waiting", 320, 240, False, "en"),
        ("waiting-landscape-first", "waiting", 320, 240, False, None),
        ("waiting-portrait-first", "waiting", 240, 320, False, None),
    ):
        gfx = render(kind, w, h, muted, lang=lang)
        path = out / (name + ".png")
        gfx.img.resize((w * 2, h * 2), Image.NEAREST).save(path)
        print("%s  %d fillRect calls" % (path, gfx.calls))


if __name__ == "__main__":
    main()
