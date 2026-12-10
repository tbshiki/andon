"""ja16.bin / ja24.bin を読んで描く（MicroPython 用。PC のプレビューでも同じものを使う）。

ファイルの形（tools/efont_to_jaf.py が作る）:
  先頭 8 バイト: b'JAF2' + 大きさ(1B) + 全角の幅(1B) + 字の数(2B, LE)
  続いて字の数だけ、コードポイント(2B, LE) + 送り幅(1B) + 全角のマスのビットマップ（行ごと、上位ビットが左）
  半角の字はマスの左半分だけを使う。レコードの長さは同じなので、二分探索で seek して読む。

描くときは、字の横の連なり（ラン）を fillRect で引く。字ごとの送り幅とランは覚えておく。
ランは (x, y, 長さ) を 3 バイトずつ並べた bytes にする（タプルより小さい端末のメモリを食わない）。
"""
from andon_model import char_width


class JaFont:
    def __init__(self, path, cache_size=512):
        self._f = open(path, "rb")
        head = self._f.read(8)
        if len(head) < 8 or head[:4] != b"JAF2":
            raise ValueError("bad font file: " + path)
        self.size = head[4]
        self.count = head[6] | (head[7] << 8)
        self.rec_len = 3 + (self.size * self.size) // 8
        self._cache = {}
        self._cache_size = cache_size

    def _glyph(self, cp):
        """(送り幅, ビットマップ)。無ければ None。"""
        lo, hi = 0, self.count - 1
        while lo <= hi:
            mid = (lo + hi) // 2
            self._f.seek(8 + mid * self.rec_len)
            raw = self._f.read(3)
            if len(raw) < 3:
                return None
            mcp = raw[0] | (raw[1] << 8)
            if mcp == cp:
                return raw[2], self._f.read(self.rec_len - 3)
            if mcp < cp:
                lo = mid + 1
            else:
                hi = mid - 1
        return None

    def has(self, ch):
        return self._glyph(ord(ch)) is not None

    def _get(self, ch):
        """(送り幅, ラン)。無い字は枠（豆腐）にする。"""
        hit = self._cache.get(ch)
        if hit is not None:
            return hit
        size = self.size
        glyph = self._glyph(ord(ch))
        out = bytearray()
        add = out.append  # MicroPython の bytearray.extend は、タプルを受け付けないことがあるので、1 バイトずつ足す

        def run(x, y, n):
            add(x)
            add(y)
            add(n)
        if glyph is None:
            w = char_width(ch, size)
            run(0, 1, w)  # 上と下の辺
            run(0, size - 2, w)
            for y in range(2, size - 2):  # 左と右の辺
                run(0, y, 1)
                run(w - 1, y, 1)
        else:
            w, bits = glyph
            row_bytes = size // 8
            for y in range(size):
                base = y * row_bytes
                x = 0
                while x < size:
                    if bits[base + (x >> 3)] & (0x80 >> (x & 7)):
                        start = x
                        while x < size and bits[base + (x >> 3)] & (0x80 >> (x & 7)):
                            x += 1
                        run(start, y, x - start)
                    else:
                        x += 1
        hit = (w, bytes(out))
        if len(self._cache) >= self._cache_size:
            self._cache = {}
        self._cache[ch] = hit
        return hit

    def width(self, ch):
        """字の送り幅（ピクセル）。andon_model の text_width と fit_* に渡す。"""
        return self._get(ch)[0]

    def spans(self, ch):
        """字の (x, y, 長さ) ランの一覧。"""
        runs = self._get(ch)[1]
        return [(runs[i], runs[i + 1], runs[i + 2]) for i in range(0, len(runs), 3)]

    def draw_text(self, gfx, s, x, y, color, bold=False):
        """gfx は fillRect(x, y, w, h, color) を持つもの。描いた幅を返す。"""
        fill = gfx.fillRect
        extra = 1 if bold else 0
        cx = x
        for ch in s:
            w, runs = self._get(ch)
            for i in range(0, len(runs), 3):
                fill(cx + runs[i], y + runs[i + 1], runs[i + 2] + extra, 1, color)
            cx += w
        return cx - x
