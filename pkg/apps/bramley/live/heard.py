import sys

path, begin, end, want = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
rows = [line.split() for line in open(path) if line.endswith("\n")]
peaks = [float(peak) for at, peak in rows if begin <= int(at) <= end]
loud = sum(peak > 0.0001 for peak in peaks)
expected = (end - begin) / 50_000_000
alive = len(peaks) >= 0.7 * expected and len(peaks) > 0
print(f"{loud} of {len(peaks)} moments had sound, peak {max(peaks, default=0):.4f}")
good = loud >= 0.5 * len(peaks) if want == "sound" else loud == 0
sys.exit(0 if alive and good else 1)
