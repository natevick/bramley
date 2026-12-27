import struct, sys, zlib

data = open(sys.argv[1], "rb").read()
at, body, w, h, kind = 8, b"", 0, 0, 0
while at < len(data):
    size, name = struct.unpack(">I4s", data[at:at + 8])
    if name == b"IHDR":
        w, h, _, kind = struct.unpack(">IIBB", data[at + 8:at + 18])
    if name == b"IDAT":
        body += data[at + 8:at + 8 + size]
    at += size + 12
deep = {2: 3, 6: 4}[kind]
raw, last, count = zlib.decompress(body), bytearray(w * deep), 0
for y in range(h):
    way = raw[y * (w * deep + 1)]
    line = bytearray(raw[y * (w * deep + 1) + 1:(y + 1) * (w * deep + 1)])
    for x in range(len(line)):
        a, b, c = line[x - deep] if x >= deep else 0, last[x], last[x - deep] if x >= deep else 0
        guess = 0
        if way == 1:
            guess = a
        elif way == 2:
            guess = b
        elif way == 3:
            guess = (a + b) // 2
        elif way == 4:
            p = a + b - c
            guess = min((abs(p - a), 0, a), (abs(p - b), 1, b), (abs(p - c), 2, c))[2]
        line[x] = (line[x] + guess) & 255
    last = line
    count += sum(1 for x in range(0, len(line), deep) if line[x] > 200 and line[x + 1] < 80 and line[x + 2] < 40)
print(count)
