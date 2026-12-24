"""Reads ja16.bin / ja24.bin and draws text (for MicroPython. The preview on a PC uses it too).

The format of the files (made by tools/efont_to_jaf.py):
  the first 8 bytes: b'JAF2' + size (1B) + width of a full-width character (1B) + number of characters (2B, LE)
  then for each character: code point (2B, LE) + advance width (1B) + bitmap of a full-width cell (by rows, the highest bit is on the left)
  Half-width characters use only the left half of the cell. All records have the same length, so they are found with a binary search and seek.

For drawing, horizontal runs of pixels are drawn with fillRect. The advance width and the runs of each character are remembered.
Runs are kept as bytes with 3 bytes (x, y, length) each (which uses less of the small memory of the device than tuples).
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
        """(advance width, bitmap), or None if there is none."""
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
        """(advance width, runs). A character that is not in the font becomes a box."""
        hit = self._cache.get(ch)
        if hit is not None:
            return hit
        size = self.size
        glyph = self._glyph(ord(ch))
        out = bytearray()
        add = out.append  # bytearray.extend of MicroPython may not accept a tuple, so add one byte at a time

        def run(x, y, n):
            add(x)
            add(y)
            add(n)
        if glyph is None:
            w = char_width(ch, size)
            run(0, 1, w)  # the top and bottom edges
            run(0, size - 2, w)
            for y in range(2, size - 2):  # the left and right edges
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
        """The advance width of a character (in pixels). Passed to text_width and fit_* of andon_model."""
        return self._get(ch)[0]

    def spans(self, ch):
        """The list of the (x, y, length) runs of a character."""
        runs = self._get(ch)[1]
        return [(runs[i], runs[i + 1], runs[i + 2]) for i in range(0, len(runs), 3)]

    def draw_text(self, gfx, s, x, y, color, bold=False):
        """gfx has fillRect(x, y, w, h, color). Returns the width that was drawn."""
        fill = gfx.fillRect
        extra = 1 if bold else 0
        cx = x
        for ch in s:
            w, runs = self._get(ch)
            for i in range(0, len(runs), 3):
                fill(cx + runs[i], y + runs[i + 1], runs[i + 2] + extra, 1, color)
            cx += w
        return cx - x
