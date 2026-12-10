#!/usr/bin/env python3
"""M5GFX（LovyanGFX）の efont（lgfx_efont_ja.c）から、端末で読むフォント（ja16.bin / ja24.bin）を作る。

C++ 版（andon-cores3）の画面と同じ字の形になる。efont はもともと 16px と 24px のために作られた
ビットマップのフォントなので、拡大や縮小で字が崩れない。ライセンスは efont の BSD 型（fonts/COPYRIGHT-efont.txt）。

使い方:
  python devices/tools/efont_to_jaf.py <lgfx_efont_ja.c のパス> [出力先のフォルダ]
  lgfx_efont_ja.c は M5GFX の src/lgfx/Fonts/efont/ にある（PlatformIO なら .pio/libdeps/<env>/M5GFX/...）。

efont のデータは u8g2 の形（ランレングスで縮めたビット列）。ここで読み解いて、
ja_font.py が読む形（JAF2。字ごとの送り幅と全角のマスの固定長レコードを、コードポイントの順に並べる）にする。
送り幅は efont のまま使う（ASCII のほか、→ “” é なども半角の幅）。C++ 版と同じ並び方になる。
"""
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent  # devices/

# 24px は帯と接続待ちの画面にだけ使うので、要る字だけにする（全部だと 800KB ほどになる）。
UI_24 = "andon接続待ち件実行中0123456789 "


def read_c_array(path, name):
    """C のソースから const uint8_t name[...] = "..." "..."; の中身をバイト列で取り出す。"""
    text = Path(path).read_text(encoding="latin-1")
    m = re.search(r"\b" + re.escape(name) + r"\[\d+\]\s*=\s*", text)
    if not m:
        raise SystemExit("not found: " + name)
    out = bytearray()
    lit_re = re.compile(r'\s*"((?:[^"\\]|\\.)*)"', re.S)
    pos = m.end()
    while True:  # 文字列の中にも ; があるので、文字列が続くあいだだけ読む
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
    out.append(0)  # C の文字列の末尾に付く 0。フォントの終わりの印の一部になっている
    return bytes(out)


class Bits:
    """u8g2 のビットの読み方（下位ビットから）。"""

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
    """{コードポイント: (幅, 高さ, x, y, 行ごとの 0/1 の並び, 送り幅)} と、フォントの大きさの情報を返す。"""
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
        adv = b.s(h["bd"])  # 次の字までの送り幅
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

    pos = 23  # 256 未満の字: 1 バイトの字の番号 + 1 バイトの長さ
    while data[pos + 1] != 0:
        glyphs[data[pos]] = glyph(pos + 2)
        pos += data[pos + 1]
    # 256 以上の字: 先頭に飛び先の表があり、最初の項目が字の並びの始まりを指す
    table = 23 + start_unicode  # 位置は、先頭の 23 バイトの後ろから数える
    pos = table + ((data[table] << 8) | data[table + 1])
    while True:
        cp = (data[pos] << 8) | data[pos + 1]
        if cp == 0:
            break
        glyphs[cp] = glyph(pos + 3)
        pos += data[pos + 2]
    return glyphs, h


def to_cell(g, size, baseline):
    """字をマス（size x size、ASCII は左半分）に置いたビットマップ（行ごと、上位ビットが左）にする。"""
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
    baseline = h["max_h"] + h["y_off"]  # y_off は下に出る分（負）
    cps = sorted(cp for cp in glyphs if cp <= 0xFFFF and (only is None or chr(cp) in only))
    with open(out_path, "wb") as f:
        f.write(b"JAF2" + struct.pack("<BBH", size, size, len(cps)))
        for cp in cps:
            adv = max(0, min(size, glyphs[cp][5]))
            f.write(struct.pack("<HB", cp, adv) + to_cell(glyphs[cp], size, baseline))
    print("%s: %d 字、%d バイト（max %dx%d、y_off %d）" % (out_path, len(cps), Path(out_path).stat().st_size, h["max_w"], h["max_h"], h["y_off"]))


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
