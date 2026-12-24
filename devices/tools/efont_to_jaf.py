#!/usr/bin/env python3
"""Makes the fonts that the device reads (ja16.bin / ja24.bin) from efont in M5GFX (LovyanGFX) (lgfx_efont_ja.c).

efont is a bitmap font that was made for 16 px and 24 px,
so its characters are not distorted by scaling. It has the BSD-style license of efont (fonts/COPYRIGHT-efont.txt).

Usage:
  python devices/tools/efont_to_jaf.py <path of lgfx_efont_ja.c> [output folder]
  lgfx_efont_ja.c is in src/lgfx/Fonts/efont/ of M5GFX (with PlatformIO, .pio/libdeps/<env>/M5GFX/...).

The data of efont is in the format of u8g2 (bits compressed with run lengths). This decodes it and writes
the format that ja_font.py reads (JAF2: records of a fixed length with the advance width and a full-width cell, in the order of the code points).
The advance widths stay those of efont (besides ASCII, characters such as → “” é are half-width too).
"""
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent  # devices/

# 24 px is used only for the header and the screen that waits for a connection, so it has only the characters that are needed (all of them would be about 800 KB).
UI_24 = "andon接続待ち件実行中0123456789 "


def read_c_array(path, name):
    """Gets the contents of const uint8_t name[...] = "..." "..."; from C source code as bytes."""
    text = Path(path).read_text(encoding="latin-1")
    m = re.search(r"\b" + re.escape(name) + r"\[\d+\]\s*=\s*", text)
    if not m:
        raise SystemExit("not found: " + name)
    out = bytearray()
    lit_re = re.compile(r'\s*"((?:[^"\\]|\\.)*)"', re.S)
    pos = m.end()
    while True:  # strings can contain ; too, so read only as long as strings follow
        lit = lit_re.match(text, pos)
        if not lit:
            break
        pos = lit.end()
        s = lit.group(1)
        i = 0
        while i < len(s):
            c = s[i]
            if c != "\\":
                out.append(ord(c))
                i += 1
                continue
            n = s[i + 1]
            if n in "01234567":
                j = i + 1
                while j < len(s) and j < i + 4 and s[j] in "01234567":
                    j += 1
                out.append(int(s[i + 1:j], 8))
                i = j
            else:
                out.append({"n": 10, "t": 9, "r": 13, "0": 0, "a": 7, "b": 8, "f": 12, "v": 11}.get(n, ord(n)))
                i += 2
    out.append(0)  # the 0 at the end of a C string. It is part of the mark for the end of the font
    return bytes(out)


class Bits:
    """Reads bits as u8g2 does (from the lowest bit)."""

    def __init__(self, data, pos):
        self.d = data
        self.p = pos
        self.bit = 0

    def u(self, cnt):
        val = self.d[self.p] >> self.bit
        nxt = self.bit + cnt
        if nxt >= 8:
            self.p += 1
            if nxt > 8:
                val |= self.d[self.p] << (8 - self.bit)
            nxt -= 8
        self.bit = nxt
        return val & ((1 << cnt) - 1)

    def s(self, cnt):
        return self.u(cnt) - (1 << (cnt - 1))


def decode_font(data):
    """Returns {code point: (width, height, x, y, 0/1 for each row, advance width)} and the information about the size of the font."""
    h = {
        "bits0": data[2], "bits1": data[3], "bw": data[4], "bh": data[5], "bx": data[6], "by": data[7], "bd": data[8],
        "max_w": data[9], "max_h": data[10], "x_off": struct.unpack("b", data[11:12])[0], "y_off": struct.unpack("b", data[12:13])[0],
    }
    start_unicode = (data[21] << 8) | data[22]
    glyphs = {}

    def glyph(pos):
        b = Bits(data, pos)
        w, gh = b.u(h["bw"]), b.u(h["bh"])
        x, y = b.s(h["bx"]), b.s(h["by"])
        adv = b.s(h["bd"])  # the advance width to the next character
        pix = []
        if w > 0 and gh > 0:
            while len(pix) < w * gh:
                a, o = b.u(h["bits0"]), b.u(h["bits1"])
                while True:
                    pix.extend([0] * a + [1] * o)
                    if b.u(1) == 0:
                        break
            pix = pix[:w * gh]
        return w, gh, x, y, pix, adv

    pos = 23  # characters below 256: 1 byte for the number of the character + 1 byte for the length
    while data[pos + 1] != 0:
        glyphs[data[pos]] = glyph(pos + 2)
        pos += data[pos + 1]
    # Characters from 256: a table of offsets comes first, and its first entry points to the start of the characters
    table = 23 + start_unicode  # positions count from after the first 23 bytes
    pos = table + ((data[table] << 8) | data[table + 1])
    while True:
        cp = (data[pos] << 8) | data[pos + 1]
        if cp == 0:
            break
        glyphs[cp] = glyph(pos + 3)
        pos += data[pos + 2]
    return glyphs, h


def to_cell(g, size, baseline):
    """Turns a character into a bitmap in a cell (size x size, ASCII in the left half) (by rows, the highest bit is on the left)."""
    w, gh, x, y, pix, _adv = g
    cell = [[0] * size for _ in range(size)]
    top = baseline - (gh + y)
    for r in range(gh):
        for c in range(w):
            if pix[r * w + c]:
                cx, cy = x + c, top + r
                if 0 <= cx < size and 0 <= cy < size:
                    cell[cy][cx] = 1
    out = bytearray()
    for row in cell:
        for bx in range(size // 8):
            v = 0
            for bit in range(8):
                if row[bx * 8 + bit]:
                    v |= 0x80 >> bit
            out.append(v)
    return bytes(out)


def build(src, name, size, out_path, only=None):
    glyphs, h = decode_font(read_c_array(src, name))
    baseline = h["max_h"] + h["y_off"]  # y_off is the part below the baseline (negative)
    cps = sorted(cp for cp in glyphs if cp <= 0xFFFF and (only is None or chr(cp) in only))
    with open(out_path, "wb") as f:
        f.write(b"JAF2" + struct.pack("<BBH", size, size, len(cps)))
        for cp in cps:
            adv = max(0, min(size, glyphs[cp][5]))
            f.write(struct.pack("<HB", cp, adv) + to_cell(glyphs[cp], size, baseline))
    print("%s: %d characters, %d bytes (max %dx%d, y_off %d)" % (out_path, len(cps), Path(out_path).stat().st_size, h["max_w"], h["max_h"], h["y_off"]))


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    src = sys.argv[1]
    out = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "cores3" / "fonts"
    out.mkdir(parents=True, exist_ok=True)
    build(src, "lgfx_efont_ja_16", 16, out / "ja16.bin")
    only24 = set(UI_24) | {chr(c) for c in range(0x20, 0x7F)}
    build(src, "lgfx_efont_ja_24", 24, out / "ja24.bin", only=only24)


if __name__ == "__main__":
    main()
