import math
import random
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
TABLES = (HERE.parent / "aac_tables.blood").read_text()
RATES = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000]
LONG, START, SHORT, STOP = range(4)
NEXT = {LONG: [LONG, START], START: [SHORT], SHORT: [SHORT, STOP], STOP: [LONG, START]}
LARGEST = [0, 1, 1, 2, 2, 4, 4, 7, 7, 12, 12, 2000]
NOISE, OUT_OF_PHASE, IN_PHASE = 13, 14, 15


def table(name):
    body = re.search(rf"const {name}: \[\w+; \d+\] = \[(.*?)\n\]", TABLES, re.S).group(1)
    return [int(x, 0) for x in re.findall(r"0x[0-9a-f]+|\d+", body)]


BOOKS = [None] + [list(zip(table(f"BOOK{i}_CODES"), table(f"BOOK{i}_LENS"))) for i in range(1, 12)]
SCALES = list(zip(table("SCALE_CODES"), table("SCALE_LENS")))
LONG_BANDS, SHORT_BANDS = table("LONG_BANDS_48K"), table("SHORT_BANDS_48K")


class Bits:
    def __init__(self):
        self.s = []

    def put(self, width, value):
        assert 0 <= value < (1 << width), (width, value)
        self.s.append(format(value, f"0{width}b") if width else "")

    def code(self, entry):
        self.put(entry[1], entry[0])

    def align(self):
        n = sum(map(len, self.s))
        self.put(-n % 8, 0)

    def bytes(self):
        self.align()
        s = "".join(self.s)
        return bytes(int(s[i:i + 8], 2) for i in range(0, len(s), 8))


class Stream:
    def __init__(self, seed, noise=False, level=400000.0):
        self.r = random.Random(seed)
        self.noise = noise
        self.level = level
        self.last = {}

    def info(self, key):
        r = self.r
        seq = r.choice(NEXT[self.last.get(key, LONG)])
        self.last[key] = seq
        groups = [1]
        if seq == SHORT:
            for _ in range(7):
                if r.random() < 0.5:
                    groups[-1] += 1
                else:
                    groups.append(1)
        bands = SHORT_BANDS if seq == SHORT else LONG_BANDS
        most = len(bands) - 1
        return dict(seq=seq, shape=r.randrange(2), groups=groups, bands=bands,
                    max_sfb=r.randint(most * 3 // 5, most))

    def put_info(self, b, i):
        b.put(1, 0)
        b.put(2, i["seq"])
        b.put(1, i["shape"])
        if i["seq"] == SHORT:
            b.put(4, i["max_sfb"])
            together = []
            for n in i["groups"]:
                together += [0] + [1] * (n - 1)
            for bit in together[1:]:
                b.put(1, bit)
        else:
            b.put(6, i["max_sfb"])
            b.put(1, 0)

    def channel(self, b, info, common, lfe=False, intensity=False):
        r = self.r
        books = []
        for _ in info["groups"]:
            row = []
            while len(row) < info["max_sfb"]:
                choices = list(range(12))
                if intensity:
                    choices += [OUT_OF_PHASE, IN_PHASE]
                if self.noise:
                    choices = [0, NOISE, NOISE, NOISE]
                row += [r.choice(choices)] * r.randint(1, 5)
            books.append(row[:info["max_sfb"]])

        gain = None
        prev, position, noise = 0, 0, None
        scale_codes = []
        sf = {}
        for g, row in enumerate(books):
            for sfb, book in enumerate(row):
                if book == 0:
                    continue
                if book in (OUT_OF_PHASE, IN_PHASE):
                    step = r.randint(-4, 6)
                    if not -20 <= position + step <= 30:
                        step = 0
                    position += step
                    scale_codes.append(("huff", step))
                    continue
                tilt = self.level * r.uniform(0.1, 1.0) / (1 + sfb * 0.3)
                if book == NOISE:
                    want = round(4 * math.log2(tilt))
                    if noise is None:
                        noise = want
                        gain = gain if gain is not None else 150
                        scale_codes.append(("raw", want))
                    else:
                        step = max(-60, min(60, want - noise))
                        noise += step
                        scale_codes.append(("huff", step))
                    continue
                want = round(100 + 4 * math.log2(tilt / LARGEST[book] ** (4 / 3)))
                want = max(0, min(255, want))
                if gain is None:
                    gain = prev = want
                step = max(-60, min(60, want - prev))
                prev += step
                sf[g, sfb] = prev
                scale_codes.append(("huff", step))
        gain = 100 if gain is None else gain
        b.put(8, gain)
        if not common:
            self.put_info(b, info)

        short = info["seq"] == SHORT
        width = 3 if short else 5
        escape = (1 << width) - 1
        for row in books:
            k = 0
            while k < len(row):
                n = 1
                while k + n < len(row) and row[k + n] == row[k]:
                    n += 1
                b.put(4, row[k])
                k += n
                while n >= escape:
                    b.put(width, escape)
                    n -= escape
                b.put(width, n)
        for kind, v in scale_codes:
            if kind == "raw":
                b.put(9, v - gain + 90 + 256)
            else:
                b.code(SCALES[v + 60])

        pulse = not short and not lfe and r.random() < 0.5
        b.put(1, pulse)
        if pulse:
            n = r.randint(1, 4)
            b.put(2, n - 1)
            b.put(6, r.randrange(info["max_sfb"] // 2))
            for _ in range(n):
                b.put(5, r.randrange(32))
                b.put(4, r.randrange(16))

        tns = not lfe and r.random() < 0.6
        b.put(1, tns)
        if tns:
            for _ in range(8 if short else 1):
                n = r.randint(0, 1 if short else 3)
                b.put(1 if short else 2, n)
                if not n:
                    continue
                resolution = r.randrange(2)
                b.put(1, resolution)
                for _ in range(n):
                    b.put(4 if short else 6, r.randint(3, 15 if short else 30))
                    order = r.randint(0, 7 if short else 12)
                    b.put(3 if short else 5, order)
                    if not order:
                        continue
                    b.put(1, r.randrange(2))
                    compress = r.randrange(2)
                    b.put(1, compress)
                    size = 3 + resolution - compress
                    for _ in range(order):
                        small = max(1, (1 << (size - 1)) // 2)
                        b.put(size, r.randint(-small, small - 1) & ((1 << size) - 1))
        b.put(1, 0)

        for g, row in enumerate(books):
            for sfb, book in enumerate(row):
                if not 1 <= book <= 11:
                    continue
                size = info["bands"][sfb + 1] - info["bands"][sfb]
                for _ in range(size * info["groups"][g] // (4 if book <= 4 else 2)):
                    self.tuple(b, book)

    def tuple(self, b, book):
        r = self.r
        most = LARGEST[book]
        values = [round(r.triangular(-most, most, 0)) for _ in range(4 if book <= 4 else 2)]
        if book == 11 and r.random() < 0.7:
            values = [max(-15, min(15, v)) for v in values]
        signed = book in (1, 2, 5, 6)
        base = [0, 3, 3, 3, 3, 9, 9, 8, 8, 13, 13, 17][book]
        index = 0
        for v in values:
            digit = v + most if signed else min(abs(v), 16)
            index = index * base + digit
        b.code(BOOKS[book][index])
        if not signed:
            for v in values:
                if v:
                    b.put(1, v < 0)
        if book == 11:
            for v in values:
                if abs(v) >= 16:
                    n = abs(v).bit_length() - 5
                    b.put(n + 1, (1 << (n + 1)) - 2)
                    b.put(n + 4, abs(v) - (1 << (n + 4)))

    def single(self, b, tag, lfe=False):
        info = self.info(("lfe" if lfe else "sce", tag))
        if lfe:
            info.update(seq=LONG, groups=[1], bands=LONG_BANDS, max_sfb=8)
            self.last["lfe", tag] = LONG
        b.put(3, 3 if lfe else 0)
        b.put(4, tag)
        self.channel(b, info, False, lfe=lfe)

    def pair(self, b, tag):
        r = self.r
        a, c = ("l", tag), ("r", tag)
        same_state = self.last.get(a, LONG) == self.last.get(c, LONG)
        common = same_state and r.random() < 0.8
        b.put(3, 1)
        b.put(4, tag)
        b.put(1, common)
        left = self.info(a)
        if common:
            self.last[c] = left["seq"]
            self.put_info(b, left)
            mode = r.randrange(3)
            b.put(2, mode)
            if mode == 1:
                for _ in range(len(left["groups"]) * left["max_sfb"]):
                    b.put(1, r.randrange(2))
            right = left
        else:
            right = self.info(c)
        self.channel(b, left, common)
        self.channel(b, right, common, intensity=common and mode != 2)

    def extras(self, b, pce):
        r = self.r
        if r.random() < 0.3:
            n = r.choice([3, 20, 260])
            b.put(3, 4)
            b.put(4, 1)
            b.put(1, 1)
            b.put(8, min(n, 255))
            if n >= 255:
                b.put(8, n - 255)
            b.align()
            for _ in range(n):
                b.put(8, r.randrange(256))
        if r.random() < 0.3:
            n = r.choice([1, 9, 40])
            b.put(3, 6)
            b.put(4, min(n, 15))
            if n >= 15:
                b.put(8, n - 14)
            for _ in range(n):
                b.put(8, 0)
        if pce:
            b.put(3, 5)
            b.put(4, 0)
            b.put(2, 1)
            b.put(4, 4)
            for width, v in [(4, 1), (4, 0), (4, 0), (2, 0), (3, 0), (4, 0), (1, 0), (1, 0), (1, 0)]:
                b.put(width, v)
            b.put(1, 1)
            b.put(4, 0)
            b.align()
            b.put(8, 3)
            for c in b"pce":
                b.put(8, c)

    def frame(self, elements, pce=False):
        b = Bits()
        self.extras(b, pce)
        for kind, tag in elements:
            if kind == "pair":
                self.pair(b, tag)
            else:
                self.single(b, tag, lfe=kind == "lfe")
        b.put(3, 7)
        return b.bytes()


def adts(frame, rate, config):
    size = len(frame) + 7
    assert size < 8192
    b = Bits()
    for width, v in [(12, 0xFFF), (1, 0), (2, 0), (1, 1), (2, 1), (4, RATES.index(rate)), (1, 0),
                     (3, config), (4, 0), (13, size), (11, 0x7FF), (2, 0)]:
        b.put(width, v)
    return b.bytes() + frame


def ffmpeg(*args):
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-bitexact", *args], check=True)


def reference(source):
    out = source.with_suffix(".flac")
    ffmpeg("-ignore_editlist", "1", "-i", str(source), "-c:a", "flac", "-sample_fmt", "s16",
           "-compression_level", "12", str(out)) if source.suffix == ".mp4" else ffmpeg(
        "-i", str(source), "-c:a", "flac", "-sample_fmt", "s16", "-compression_level", "12", str(out))


def synthetic(name, seed, rate, config, elements, frames, pce=False, **options):
    s = Stream(seed, **options)
    path = HERE / name
    path.write_bytes(b"".join(
        adts(s.frame(elements, pce and i % 7 == 3), rate, config) for i in range(frames)))
    reference(path)


def encoded(name):
    path = HERE / name
    tone = ("aevalsrc='0.2*sin(2*PI*(300+900*t)*t)+0.3*exp(-40*mod(t,0.25))*sin(2*PI*3000*t)"
            "|0.15*sin(2*PI*440*t)+0.3*exp(-60*mod(t,0.33))*(random(0)-0.5)':s=44100:d=1.5")
    ffmpeg("-f", "lavfi", "-i", tone, "-c:a", "aac", "-b:a", "128k", "-aac_pns", "0",
           "-movflags", "+frag_keyframe+empty_moov+default_base_moof", "-frag_duration", "500000",
           str(path))
    reference(path)


def main():
    print(subprocess.run(["ffmpeg", "-version"], capture_output=True, text=True).stdout.split("\n")[0])
    reference(HERE / "clear-aac.mp4")
    encoded("encoded-stereo-44100.mp4")
    synthetic("tools-stereo-44100.aac", 1, 44100, 2, [("pair", 0)], 40, pce=True)
    synthetic("tools-mono-48000.aac", 2, 48000, 1, [("single", 0)], 40)
    synthetic("tools-surround-48000.aac", 3, 48000, 6,
              [("single", 0), ("pair", 0), ("pair", 1), ("lfe", 0)], 8, level=120000.0)
    synthetic("noise-stereo-44100.aac", 4, 44100, 2, [("pair", 0)], 20, noise=True, level=200000.0)
    for f in sorted(HERE.iterdir()):
        print(f.stat().st_size, f.name)


if __name__ == "__main__":
    sys.exit(main())
