import ctypes, sys, time

x11, tst = ctypes.CDLL("libX11.so.6"), ctypes.CDLL("libXtst.so.6")
x11.XOpenDisplay.restype = ctypes.c_void_p
x11.XStringToKeysym.restype = ctypes.c_ulong
screen = ctypes.c_void_p(x11.XOpenDisplay(None))


def press(call, code):
    for down in (1, 0):
        call(screen, code, down, 0)
        x11.XFlush(screen)
        time.sleep(0.05)


for step in sys.argv[1:]:
    if "," in step:
        x, y, *how = step.split(",")
        x, y = int(x), int(y)
        tst.XTestFakeMotionEvent(screen, -1, x, y, 0)
        x11.XFlush(screen)
        time.sleep(0.05)
        if how != ["over"]:
            press(tst.XTestFakeButtonEvent, 3 if how == ["right"] else 1)
    else:
        press(tst.XTestFakeKeyEvent, x11.XKeysymToKeycode(screen, ctypes.c_ulong(x11.XStringToKeysym(step.encode()))))
    time.sleep(0.1)
x11.XCloseDisplay(screen)
