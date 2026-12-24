#!/usr/bin/env python3
"""Tests that run in Python on a PC, with python devices/tests/test_model.py (pytest works too).

They check andon_model.py (the shared logic), and the fonts and the screen of the CoreS3.
The test of the screen is skipped without Pillow.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent  # devices/
sys.path.insert(0, str(ROOT / "common"))
sys.path.insert(0, str(ROOT / "cores3"))

from andon_model import (  # noqa: E402
    LineBuffer, State, TEXTS, char_width, fit_folder, fit_tail, format_elapsed, header_right, header_style, hello_line,
    parse_line, rgb888, text_width,
)
from ja_font import JaFont  # noqa: E402

FONTS = ROOT / "cores3" / "fonts"


def test_format_elapsed():
    assert format_elapsed(1000, 1030) == "30秒"
    assert format_elapsed(1000, 1000 + 125) == "2分"
    assert format_elapsed(1000, 1000 + 3725) == "1時間2分"
    assert format_elapsed(0, 5000) == ""
    assert format_elapsed(2000, 1000) == "0秒"  # never negative, even if the clocks differ and it is in the future


def test_english():
    assert [format_elapsed(1000, 1000 + s, "en") for s in (30, 125, 3725)] == ["30s", "2m", "1h 2m"]
    assert header_style("waiting", 2, "en")[2] == "2 waiting" and header_style("busy", 0, "en")[2] == "Running"
    assert header_right(2, True, lang="en") == "+2 more  Muted" and header_right(3, True, short=True, lang="en") == "+3 Muted"
    for key, (ja, en) in TEXTS.items():
        assert ja.count("%d") == en.count("%d"), key
        assert all(ord(c) < 0x7F for c in en), key  # the fonts have every ASCII character


def test_language():
    """lang, status and text are new in andon 0.7.0. The state of an older andon still works."""
    st = State()
    assert st.lang is None
    old = {"rank": 0, "style": "0", "label": "質問待ち"}
    st.apply({"rows": [old, dict(old, label="許可要求"), dict(old, label="エラー")]}, 0)
    assert st.lang == "ja" and [r["status"] for r in st.rows] == ["question", "request", ""]
    assert st.rows[0]["label"] == "質問待ち"
    new = {"rank": 0, "style": "0", "label": "質問待ち", "status": "question", "text": "Needs answer"}
    st.apply({"lang": "en", "rows": [new, dict(new, text=None), dict(new, text=5, status=5)]}, 0)
    assert st.lang == "en" and [r["label"] for r in st.rows] == ["Needs answer", "質問待ち", "質問待ち"]
    assert [r["status"] for r in st.rows] == ["question"] * 3
    st.apply({"lang": ["en"], "rows": []}, 0)
    assert st.lang == "ja"


def test_rgb888():
    assert rgb888(200, 50, 50) == 0xC83232  # UIFlow2 takes 0xRRGGBB (RGB565 would change the color)
    assert rgb888(0, 0, 255) == 0x0000FF


def test_header():
    assert header_style("waiting", 2)[2] == "待ち 2 件"
    assert header_style("busy", 0)[2] == "実行中"
    assert header_style("none", 0)[2] == "andon"
    assert header_right(2, False) == "ほか 2 件"
    assert header_right(2, True) == "ほか 2 件  消音"
    assert header_right(0, True) == "消音"
    assert header_right(0, False) == ""
    assert header_right(3, True, short=True) == "+3 消音"


def w16(ch):
    return char_width(ch, 16)


def test_fit():
    assert fit_tail("abcdef", 24, w16) == "ab…"  # "…" is half-width too
    assert fit_tail("abc", 100, w16) == "abc"
    assert fit_tail("abcdef", 4, w16) == "…"  # only "…" if even that does not fit
    assert fit_tail("あいう", 40, w16) == "あい…"
    assert text_width("aあ", w16) == 24
    assert text_width("…", w16) == 8
    assert fit_folder("C:\\src\\app", 308, w16) == "C:\\src\\app"
    got = fit_folder("C:\\very\\long\\path\\to\\leaf-name", 120, w16)
    assert got.startswith("…\\") and got.endswith("name") and text_width(got, w16) <= 120
    assert got == "…\\leaf-name"  # the name of the last folder stays if it fits
    assert fit_folder("C:\\x\\" + "y" * 50, 40, w16) == "…\\yyy"


def test_fit_cost():
    """Shortening measures each character only a few times (it used to measure the whole text again for every character it removed)."""
    calls = [0]

    def counting(ch):
        calls[0] += 1
        return w16(ch)
    long_name = "あ" * 300
    fit_tail(long_name, 200, counting)
    assert calls[0] <= 2 * len(long_name) + 2, calls[0]
    calls[0] = 0
    fit_folder("C:\\x\\" + "y" * 300, 200, counting)
    assert calls[0] <= 3 * 305, calls[0]


def test_line_buffer():
    lb = LineBuffer(limit=10)
    got = [lb.feed(b) for b in b'{"a":1}\r\n']
    assert got[-1] == b'{"a":1}' and all(g is None for g in got[:-1])  # \r is dropped
    assert lb.feed(10) is None  # an empty line is not returned
    assert all(lb.feed(b) is None for b in b"0123456789ABCDEF")  # a line that is too long
    assert lb.feed(10) is None  # is dropped up to the newline (its rest is not returned as another line)
    assert [lb.feed(b) for b in b"ok\n"][-1] == b"ok"  # the next line can be read


def test_parse_line():
    assert parse_line('{"t":"hb","now":123}', json.loads) == ("hb", 123)
    assert parse_line(b'{"t":"state","state":{"rows":[]}}', json.loads) == ("state", {"rows": []})
    assert parse_line("not json", json.loads) == (None, None)
    assert parse_line('{"t":"state","state":[]}', json.loads) == (None, None)
    assert parse_line("[1]", json.loads) == (None, None)
    assert parse_line('{"t":"who"}', json.loads) == ("who", None)
    hello = json.loads(hello_line("cores3"))
    assert hello["t"] == "hello" and hello["device"] == "cores3"

    def str_only_loads(s):  # accepts only strings, like json.loads of MicroPython
        if not isinstance(s, str):
            raise TypeError("str only")
        return json.loads(s)
    assert parse_line(b'{"t":"hb","now":5}', str_only_loads) == ("hb", 5)
    line = '{"t":"state","state":{"rows":[{"name":"日本語"}]}}'.encode("utf-8")
    assert parse_line(line, str_only_loads) == ("state", {"rows": [{"name": "日本語"}]})
    assert parse_line(b"\xff\xfe", str_only_loads) == (None, None)  # what is not UTF-8 is dropped


def test_row_colors():
    from andon_model import row_colors
    assert row_colors("0")[2] and row_colors(0) == row_colors("0")
    seen = row_colors("seen")
    assert seen[0] != row_colors("0")[0] and seen[0][0] > seen[0][1] and not seen[2]  # a wait that was seen is light red and not bold
    assert row_colors("ignored") == row_colors("3") == row_colors("unknown")  # ignored and unknown styles have the color of idle


def test_state_sounds():
    st = State()
    row = {"key": "a", "rank": 0, "style": "0", "label": "許可待ち", "since": 9900}
    assert st.apply({"now": 10000, "alert": "waiting", "pending": 1, "rows": [row]}, 500) == "waiting"
    assert st.epoch_sec(500) == 10000
    assert st.apply({"now": 10002, "alert": "waiting", "pending": 1, "rows": [row]}, 502) is None  # no sound while the same wait goes on
    busy = dict(row, rank=2, style="2")
    assert st.apply({"now": 10003, "alert": "busy", "rows": [busy]}, 503) is None
    done = dict(row, rank=1, style="1")
    assert st.apply({"now": 10004, "alert": "done", "rows": [done]}, 504) == "done"  # a sound when it goes from running to finished
    idle = dict(row, rank=3, style="3")
    assert st.apply({"now": 10006, "rows": [idle]}, 506) is None
    assert st.apply({"rows": ["bad", idle]}, 507) is None and len(st.rows) == 1  # a row of another form is skipped


def test_state_bad_types():
    """Values of another type do not cause an exception (if it stopped, an old list would stay on the screen)."""
    st = State()
    bad = {"now": "x", "alert": 5, "pending": "2", "rows": [
        {"key": {"a": 1}, "rank": None, "style": None, "label": 5, "agent": [], "name": None, "folder": 3,
         "since": "1", "unread": "yes"},
        {"key": "b", "rank": 9, "since": 1.5e9},
        {"key": "c", "rank": True},
    ]}
    assert st.apply(bad, 10) is None
    r = st.rows[0]
    assert r["rank"] == 3 and r["style"] == "3" and r["label"] == "" and r["agent"] == "" and r["since"] == 0
    assert st.rows[1]["rank"] == 3 and st.rows[1]["since"] == 1500000000
    assert st.rows[2]["rank"] == 3  # a boolean does not count as a number
    assert st.alert == "none" and st.pending == 0
    assert st.apply({"rows": "x"}, 11) is None and st.rows == []
    assert st.apply({"rows": [{"rank": 0}]}, 12) == "waiting"  # a sound even without key
    st.set_clock("x", 13)
    st.set_clock(None, 13)
    assert header_style("waiting", "3")[2] == "andon"  # a count that is not a number is 0
    assert format_elapsed("5", 10) == ""


def test_clock():
    """After a heartbeat has set the clock, now in state (which can be old) does not set it back."""
    st = State()
    st.apply({"now": 1000, "rows": []}, 100)
    assert st.epoch_sec(100) == 1000  # before a heartbeat, now in state is used
    st.set_clock(5000, 200)
    assert st.epoch_sec(200) == 5000
    st.apply({"now": 1000, "rows": []}, 210)  # a state with an old now that the bridge sent again
    assert st.epoch_sec(210) == 5010


def test_font():
    f16 = JaFont(str(FONTS / "ja16.bin"))
    f24 = JaFont(str(FONTS / "ja24.bin"))
    assert f16.size == 16 and f24.size == 24
    for ch in "許可待ち質問完了待機実行中接続秒分時間件消音ほかセッションはありませんシェル…\\A":
        assert f16.has(ch), ch
    for ch in "待ち件実行中接続andon":
        assert f24.has(ch), ch
    assert not f16.has("\U0001F600")  # there are no emoji (they become a box)
    box = f16.spans("\U0001F600")
    assert (0, 1, 16) in box and (0, 14, 16) in box and (0, 7, 1) in box and (15, 7, 1) in box  # the top, bottom, left and right edges
    assert len(f16.spans("許")) > 5
    # The advance widths are those of efont. → “ é are half-width too
    for ch, w in (("A", 8), ("あ", 16), ("…", 8), ("→", 8), ("“", 8), ("é", 8), ("許", 16), ("\U0001F600", 16)):
        assert f16.width(ch) == w, (ch, f16.width(ch))
    assert f24.width("待") == 24 and f24.width("1") == 12


def test_vertical_layout():
    from screen import folder_name, summary
    assert folder_name("C:\\src\\app\\", 100, w16) == "app"
    assert folder_name("dev: /home/src/app", 100, w16) == "dev: app"
    assert folder_name("C:\\", 100, w16) == "C:\\"
    st = State()
    rows = [{"rank": r, "label": label} for r, label in (
        (0, "許可要求"), (0, "許可待ち"), (0, "質問待ち"), (0, "エラー"),
        (1, "完了"), (3, "許可待ち（確認済み）"), (3, "無視（許可待ち）"))]
    st.apply({"pending": 5, "rows": rows}, 0)
    assert summary(st) == (2, 1)
    st.apply({"pending": 5, "rows": rows[:4]}, 0)
    assert summary(st) is None
    # With "status", the text of the row does not matter
    rows = [{"rank": r, "status": code, "text": "x"} for r, code in (
        (0, "request"), (0, "permission"), (0, "question"), (0, "error"), (1, "done"), (3, "permission"))]
    st.apply({"lang": "en", "pending": 5, "rows": rows}, 0)
    assert summary(st) == (2, 1)


def test_screen():
    try:
        import PIL  # noqa: F401
    except ImportError:
        print("SKIP test_screen (no Pillow)")
        return
    sys.path.insert(0, str(ROOT / "tools"))
    import preview as pv
    for kind, w, h in (("list", 320, 240), ("list", 240, 320), ("waiting", 320, 240), ("waiting", 240, 320)):
        for lang in ("ja", "en", None):
            gfx = pv.render(kind, w, h, muted=True, lang=lang)
            assert gfx.calls > 50, (kind, w, h, lang)
            assert gfx.img.size == (w, h)
            assert gfx.outside == 0, (kind, w, h, lang, gfx.outside)  # nothing is drawn outside the screen
    # Values of another type do not cause an exception while drawing either
    from andon_model import State as St
    from screen import Screen
    from ja_font import JaFont as F
    st = St()
    st.apply({"now": 1, "rows": [{"key": 1, "rank": None, "label": None, "name": 5, "folder": None, "since": "x"}]}, 0)
    gfx = pv.FakeGfx(320, 240)
    Screen(gfx, F(str(FONTS / "ja16.bin")), F(str(FONTS / "ja24.bin")), 320, 240).list(st, False, 100, True)


if __name__ == "__main__":
    # Do not stop at the output if its encoding cannot write Japanese (such as Windows in CI)
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(encoding="utf-8", errors="replace")
    failed = 0
    for name, fn in list(globals().items()):
        if name.startswith("test_") and callable(fn):
            try:
                fn()
                print("[OK]  " + name)
            except AssertionError as e:
                failed += 1
                print("[FAIL] %s %s" % (name, e))
    print("Failed: %d" % failed)
    sys.exit(1 if failed else 0)
