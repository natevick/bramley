import json
import os
import random
import re
import subprocess
import sys

mode, seed, base, web, sink, out = sys.argv[1:]
rng = random.Random(int(seed))
LICENSE = "https://proxy.uat.widevine.com/proxy?video_id=2015_tears&provider=widevine_test"
SEGMENT_MS = 10007.8
JUMPS = 5
FUTURE_MS = 100
LEAD_MS = 360
ENGINE_MS = 20
LONGEST_PLAUSIBLE_MS = 300
BUSY_MS = 50 if mode == "boundary" else 0
TIME_TO_SPARE_MS = LONGEST_PLAUSIBLE_MS + ENGINE_MS + LEAD_MS + FUTURE_MS
source = open("pkg/player/gate/jumps.js").read()


def song(left):
    whole = rng.randint(12, 68)
    return round(whole * SEGMENT_MS - left + 10000)


def plan():
    if mode == "plausible":
        return [(0, 300, [song(rng.uniform(1, SEGMENT_MS)) for _ in range(JUMPS)]) for _ in range(18)]
    if mode == "starved":
        return [(2500, 2500, [song(rng.uniform(300, 2000)) for _ in range(4)]) for _ in range(5)]
    if mode == "boundary":
        return [(20, 30, [song(rng.uniform(245, 255)) for _ in range(JUMPS)]) for _ in range(6)]
    return [(d, d, [song(left) for left in (150, 250, 350, 450, 550, 650, 750)]) for d in (0, 50, 100, 150, 200, 250, 300, 400)]


def start(n, low, high, songs):
    name = f"stand-in-{n}.js"
    with open(os.path.join(web, name), "w") as f:
        f.write(source.replace("BASE_URL", base).replace("LICENSE_URL", LICENSE).replace("DELAY_LOW", str(low)).replace("DELAY_HIGH", str(high)).replace("BUSY_MS", str(BUSY_MS)))
    ids = [f"{ms}-{i}" for i, ms in enumerate([*songs, 200000])]
    log = open(os.path.join(out, f"{n}.log"), "w")
    args = ["./build/player-jumps", "--musickit", f"{base}/{name}", "--cdm", "/cdm/libwidevinecdm.so", "--sink", sink, "--songs", ",".join(ids)]
    return subprocess.Popen(args, stderr=log, stdout=log)


def read(n):
    rows, counts, lines = [], [], []
    for line in open(os.path.join(out, f"{n}.log")):
        row = rows[-1] if rows else {}
        if line.startswith("COUNT "):
            counts.append([int(x) for x in line.split()[1:]])
        elif line.startswith("JUMP "):
            rows.append({"target": round(float(line.split()[1]), 3), "early": 0, "dips": []})
        elif line.startswith("bramley: playback dipped"):
            lines.append(line.strip())
            if "landed" in row:
                row["dips"].append(line.strip().removeprefix("bramley: playback dipped "))
            elif rows:
                row["early"] += 1
        elif "MARK " in line and rows:
            m = json.loads(line[line.index("MARK ") + 5:])
            if m["what"] == "jump":
                row.update(rebases=m["rebases"], left=m["left"])
            elif m["what"] == "landed":
                row["landed"] = m["took"]
            elif m["what"] == "segment":
                row.setdefault("took", m["took"])
            elif m["what"] == "resumed" and "landed" in row:
                row.setdefault("resumed", m["ahead"])
    return rows, counts, lines


plans = plan()
running = [start(n, *p) for n, p in enumerate(plans)]
codes = [p.wait() for p in running]
bad = []
every, lines, dips, underflows = [], [], 0, 0
for n, (low, high, songs) in enumerate(plans):
    rows, counts, printed = read(n)
    if codes[n] != 0 or len(rows) != len(songs) or not counts:
        bad.append(f"part {n} exited {codes[n]} after {len(rows)} of {len(songs)} jumps")
        continue
    if counts[-1][2]:
        bad.append(f"part {n} could not decrypt {counts[-1][2]} samples")
    dips += counts[-1][0]
    underflows += counts[-1][1]
    lines += printed
    every += [{**r, "delay": f"{low}-{high}"} for r in rows]

unexplained = early = 0
for r in every:
    if "took" not in r or "resumed" not in r:
        bad.append(f"the jump to {r['target']} was not measured: {r}")
        continue
    unexplained += bool(r["dips"]) and (r["took"] < r["left"] - LEAD_MS - FUTURE_MS or "no segment" in r["dips"][0])
    unexplained += r["early"] > 0 and r["landed"] < 1000
    early += r["early"]
    if r["dips"] or mode == "sweep":
        print(f"delay {r['delay']} target {r['target']} rebases {r['rebases']} left {r['left']} ahead at resume {r['resumed']} next segment {r['took']}: {r['dips'] or 'no dip'}")
far = [r for r in every if r["left"] > TIME_TO_SPARE_MS]
print(f"{len(every)} jumps, {dips} dips ({early} before landing), {len(lines)} lines, {underflows} output underflows, {unexplained} dips not explained by a late segment")
print(f"{len(far)} jumps landed more than {TIME_TO_SPARE_MS} ms before the end of a segment: {sum(bool(r['dips']) for r in far)} dipped")
print(f"added to the delay by the engine and the server, at most: {max((r['took'] - float(r['delay'].split('-')[0]) for r in every if 'took' in r and r['delay'].split('-')[0] == r['delay'].split('-')[1]), default='not measured')} ms")

shape = r"bramley: playback dipped (\d+\.\d\d s after the last seek|with no seek before it), \d+ ms of data ahead, (no segment request in flight|segment request in flight for \d+ ms)"
if len(lines) != dips or not all(re.fullmatch(shape, x) for x in lines):
    bad.append("the stderr lines do not match the dips")
if unexplained:
    bad.append("a dip has no late segment to explain it")
if mode == "plausible" and (len(far) < 60 or any(r["dips"] or r["early"] for r in far)):
    bad.append("a dip, or fewer than 60 jumps, with time to spare")
if mode == "starved" and not all(r["dips"] for r in every):
    bad.append("a starved jump did not dip")
if mode == "boundary":
    near = [r for r in every if 240 <= r.get("left", 0) <= 260]
    print(f"{len(near)} jumps landed 240 to 260 ms before the end of a segment: {sum(bool(r['dips'] or r['early']) for r in near)} dipped")
    if len(near) != 30 or any(r["dips"] or r["early"] for r in near):
        bad.append("a dip, or fewer than 30 jumps, at the end of a segment")
for b in bad:
    print("FAIL:", b)
sys.exit(bool(bad))
