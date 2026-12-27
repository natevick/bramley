import ctypes, struct, sys, zlib

x11 = ctypes.CDLL("libX11.so.6")
x11.XOpenDisplay.restype = ctypes.c_void_p
x11.XDefaultRootWindow.restype = ctypes.c_ulong
x11.XGetImage.restype = ctypes.c_void_p


def pixels(x, y, w, h):
    screen = ctypes.c_void_p(x11.XOpenDisplay(None))
    root = ctypes.c_ulong(x11.XDefaultRootWindow(screen))
    image = x11.XGetImage(screen, root, x, y, w, h, ctypes.c_ulong(0xFFFFFFFF), 2)
    head = ctypes.string_at(image, 48)
    data, stride = struct.unpack_from("P", head, 16)[0], struct.unpack_from("i", head, 44)[0]
    raw = ctypes.string_at(data, stride * h)
    x11.XCloseDisplay(screen)
    return b"".join(raw[n * stride : n * stride + w * 4] for n in range(h))


def picture(path, w, h, raw):
    rows = b"".join(b"\0" + b"".join(raw[i + 2 : i - 1 if i else None : -1] for i in range(n * w * 4, (n + 1) * w * 4, 4)) for n in range(h))

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


x, y, w, h = map(int, sys.argv[1].split(","))
raw = pixels(x, y, w, h)
if len(sys.argv) > 2:
    picture(sys.argv[2], w, h, raw)
print(zlib.crc32(raw))
