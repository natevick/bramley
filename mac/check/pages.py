import pathlib
import struct
import sys
import zlib


def pixels(path):
    data = path.read_bytes()
    at, packed, head = 8, b"", None
    while at < len(data):
        size, kind = struct.unpack(">I4s", data[at : at + 8])
        body = data[at + 8 : at + 8 + size]
        if kind == b"IHDR":
            head = struct.unpack(">IIBB", body[:10])
        if kind == b"IDAT":
            packed += body
        at += size + 12
    width, height, depth, colour = head
    if depth != 8 or colour not in (2, 6):
        sys.exit(f"{path}: not an 8-bit colour picture")
    step = 4 if colour == 6 else 3
    raw, row = zlib.decompress(packed), width * step
    before, out = bytearray(row), bytearray()
    for y in range(height):
        start = y * (row + 1)
        how, line = raw[start], bytearray(raw[start + 1 : start + 1 + row])
        for i in range(row) if how else ():
            left = line[i - step] if i >= step else 0
            up, corner = before[i], before[i - step] if i >= step else 0
            if how == 1:
                guess = left
            elif how == 2:
                guess = up
            elif how == 3:
                guess = (left + up) // 2
            else:
                want = left + up - corner
                a, b, c = abs(want - left), abs(want - up), abs(want - corner)
                guess = left if a <= b and a <= c else up if b <= c else corner
            line[i] = (line[i] + guess) & 255
        out += line
        before = line
    return width, height, step, out


def compare(want, got):
    a, b = pixels(want), pixels(got)
    if a[:3] != b[:3]:
        return 1.0, 255
    if a[3] == b[3]:
        return 0.0, 0
    step, near, most = a[2], 0, 0
    for i in range(0, len(a[3]), step):
        if a[3][i : i + 3] != b[3][i : i + 3]:
            gap = max(abs(a[3][i + c] - b[3][i + c]) for c in range(3))
            most = max(most, gap)
            near += gap > 3
    return near / (a[0] * a[1]), most


def main():
    want, got = (pathlib.Path(p) for p in sys.argv[1:3])
    names = sorted(p.name for p in want.glob("*.png"))
    if not names or names != sorted(p.name for p in got.glob("*.png")):
        sys.exit("FAIL the two folders hold different pages")
    bad = 0
    for name in names:
        share, most = compare(want / name, got / name)
        bad += share > 0.0005
        if most > 0:
            print(f"{'FAIL' if share > 0.0005 else 'ok  '} {name}: over 3 levels {share * 100:.4f}%, biggest gap {most}")
    print(f"{'FAIL' if bad else 'PASS'} {len(names)} pages")
    return bad > 0


if __name__ == "__main__":
    sys.exit(main())
