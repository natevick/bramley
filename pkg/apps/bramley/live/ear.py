import array, sys, time

RATE, CHANNELS, STEP = 48000, 2, 0.05
size = int(RATE * STEP) * CHANNELS * 4
with open(sys.argv[1], "a", buffering=1) as levels:
    while True:
        block = sys.stdin.buffer.read(size)
        if len(block) < size:
            break
        sound = array.array("f", block)
        levels.write(f"{time.time_ns()} {max(max(sound), -min(sound)):.6f}\n")
