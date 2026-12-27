import json
import sys

which, status_path, monitor_path, inputs_path = sys.argv[1:]
status = json.load(open(status_path))
monitor = {k: float(v) for k, v in (p.split("=") for p in open(monitor_path).read().split())}
inputs = [line.split() for line in open(inputs_path).read().splitlines()]
app, medias = status["app"], list(status["medias"].values())
media = max(medias, key=lambda m: m["decodedDecryptedSeconds"], default=None)
failed = False
LONGEST_SILENCE_IN_CONTENT_MS = {"angel": 101.3125}
ADDED_SILENCE_MS = 20


def check(ok, text):
    global failed
    failed = failed or not ok
    print(("PASS " if ok else "FAIL ") + text)


def check_playing(seconds):
    check(status["platform"]["eme"]["usableSeen"] is True, "a usable key was seen")
    check(media["decodedDecryptedSeconds"] > seconds, f"decrypted and decoded {media['decodedDecryptedSeconds']:.2f} s (over {seconds})")
    check(media["decodeErr"] == 0 and media["decryptFail"] == {}, f"decode errors {media['decodeErr']}, decrypt failures {media['decryptFail']}")
    check(len(inputs) == 1 and inputs[0][0] == inputs[0][1], f"one stream, on the null sink only: {inputs}")
    check(monitor["rms"] > 0.001, f"monitor RMS {monitor['rms']:.4f} (over 0.001)")
    limit = LONGEST_SILENCE_IN_CONTENT_MS.get(which, 0) + ADDED_SILENCE_MS
    check(0 <= monitor["gap_ms"] <= limit, f"longest gap after first sound {monitor['gap_ms']:.1f} ms (at most {limit:.1f})")
    check(monitor["span_ms"] > seconds * 1000, f"monitor heard {monitor['span_ms'] / 1000:.2f} s")


print(f"INFO errors {app['errors']} {status['errors']} {status['platform']['uncaught']}")
print(f"INFO phase {app['phase']}, events {app['mediaEvents']}")
print(f"INFO live {status['live']}, ops {status['opCounts']}")
if media is None:
    check(False, "a media element exists")
elif which == "angel":
    check_playing(25)
    check(app["maxCurrentTime"] > 30, f"reached {app['maxCurrentTime']:.2f} s (over 30)")
    check(app["mediaEvents"].get("ended") == 1, f"ended events: {app['mediaEvents'].get('ended')}")
    check((media["drainsAcked"], media["drainTimeouts"]) == (1, 0), f"drains acknowledged {media['drainsAcked']}, timed out {media['drainTimeouts']}")
    heard, sent = monitor["span_ms"] / 1000, media["sentSeconds"]
    check(abs(heard - sent) <= 0.1, f"the monitor heard {heard:.3f} s of {sent:.3f} s sent (within 0.1)")
elif which == "cbcs":
    check_playing(25)
    schemes = [b["init"]["protected"]["scheme"] for b in status["sourceBuffers"].values() if b["init"] and b["init"]["protected"]]
    check(schemes == ["cbcs"], f"protection scheme {schemes}")
    check(media["encryptedSamples"] > 1000, f"encrypted samples {media['encryptedSamples']} (over 1000)")
elif which == "tracks":
    tracks = status["tracks"]
    check(len(tracks) == 10, f"tracks finished: {len(tracks)}")
    keys, decrypted = 0, 0.0
    for i, t in enumerate(tracks):
        gained = t["decodedDecryptedSeconds"] - decrypted
        check(t["js"]["keyLoaded"] > keys and gained >= 9, f"track {i + 1}: keys {t['js']['keyLoaded']}, {gained:.1f} s decrypted, PSS {t['pssMiB']:.1f} MiB, live {t['live']}")
        keys, decrypted = t["js"]["keyLoaded"], t["decodedDecryptedSeconds"]
    for op in ("cdm_create", "ms_create", "sb_add"):
        check(status["opCounts"].get(op, 0) >= 10, f"{op} {status['opCounts'].get(op, 0)} (at least 10)")
    if len(tracks) == 10:
        grew = tracks[9]["pssMiB"] - tracks[0]["pssMiB"]
        check(grew <= 8, f"PSS grew {grew:.1f} MiB over ten tracks (at most 8)")
elif which == "pause-seek":
    steps = {s["step"]: s for s in status["scenario"]["steps"]}
    check(status["scenario"]["done"], f"steps {list(steps)}")
    if status["scenario"]["done"]:
        at, after = steps["pause-at-15"]["native"], steps["after-20s-pause"]["native"]
        check(abs(after["currentTime"] - at["currentTime"]) < 0.1, f"time held at {at['currentTime']:.3f} -> {after['currentTime']:.3f} s over a 20 s pause")
        check(abs(steps["seeked-to-40"]["js"]["currentTime"] - 40) < 0.05, f"seek landed at {steps['seeked-to-40']['js']['currentTime']}")
        resumed = steps["5s-after-resume"]["js"]["currentTime"]
        check(44 < resumed < 46, f"5 s after resuming the time is {resumed:.2f} s")
pss = status["pssMiB"][5:] or status["pssMiB"]
print(f"INFO PSS MiB while playing: first {pss[0]:.1f}, highest {max(pss):.1f}, last {pss[-1]:.1f}")
print(f"INFO media {json.dumps(media)}")
sys.exit(failed)
