import collections, json, os, re, statistics, subprocess, sys, time

SAMPLES, EVERY_S, COVERS = 20, 1.0, 50
FIELDS = ("Rss", "Pss", "Private_Clean", "Private_Dirty")
GRAPHICS = ("libgallium", "libEGL", "libGLX", "libvulkan", "libwgpu", "libLLVM")
root, status, client, bar, kept = int(sys.argv[1]), sys.argv[2], sys.argv[3], float(sys.argv[4]), sys.argv[5]


def family(pid):
    found = [pid]
    for name in filter(str.isdigit, os.listdir("/proc")):
        try:
            parent = int(open(f"/proc/{name}/stat").read().rsplit(")", 1)[1].split()[1])
        except OSError:
            continue
        if parent == pid:
            found += family(int(name))
    return found


def split(pid):
    parts, name = collections.defaultdict(collections.Counter), ""
    for line in open(f"/proc/{pid}/smaps"):
        if re.match(r"[0-9a-f]+-[0-9a-f]+ ", line):
            fields = line.split(None, 5)
            name = os.path.basename(fields[5].strip()) if len(fields) > 5 else "[anon]"
        else:
            key, _, value = line.partition(":")
            if key in FIELDS:
                parts[name][key] += int(value.split()[0]) / 1024
    return parts


rows, faults = [], []
for n in range(SAMPLES):
    began = time.time()
    subprocess.run([client, "now"], stdout=subprocess.DEVNULL, timeout=20, check=True)
    said = json.load(open(status))
    everyone = family(root)
    parts = collections.defaultdict(collections.Counter)
    for pid in everyone:
        for name, sizes in split(pid).items():
            parts[name].update(sizes)
    total = collections.Counter()
    for sizes in parts.values():
        total.update(sizes)
    rows.append({"pss": total["Pss"], "uss": total["Private_Clean"] + total["Private_Dirty"], "rss": total["Rss"]})
    for wrong, why in (
        ((said.get("texturesUploaded") or 0) < COVERS, f"only {said.get('texturesUploaded')} covers kept to draw"),
        (said.get("engineStarted") is not False, "a player was started"),
        (said.get("pid") != root, "the status came from another process"),
        (said.get("banner") is not None, f"a banner shows: {said.get('banner')}"),
        ("processor" not in str(said.get("glRenderer")), f"the renderer is {said.get('glRenderer')}"),
        (said.get("decodedBytesKept") != 0, f"{said.get('decodedBytesKept')} bytes of cover pixels are still in memory"),
        (any(name.startswith(GRAPHICS) for name in parts), "a graphics driver is loaded"),
        (len(everyone) != 1, f"{len(everyone)} processes"),
    ):
        if wrong:
            faults.append(f"sample {n + 1}: {why}")
    time.sleep(max(0.0, EVERY_S - (time.time() - began)))
middle = {k: round(statistics.median(r[k] for r in rows), 1) for k in ("pss", "uss", "rss")}
json.dump({"median": middle, "samples": rows, "split": parts}, open(kept, "w"))
print(f"median of {len(rows)}: PSS {middle['pss']}, USS {middle['uss']}, RSS {middle['rss']} MiB; covers {said.get('texturesUploaded')}, kept in memory {said.get('decodedBytesKept')} bytes")
print("     PSS     RSS   clean   dirty")
for name, s in sorted(parts.items(), key=lambda p: -p[1]["Pss"])[:16]:
    print(f"  {s['Pss']:6.1f}  {s['Rss']:6.1f}  {s['Private_Clean']:6.1f}  {s['Private_Dirty']:6.1f}  {name}")
if middle["pss"] > bar:
    faults.append(f"PSS median {middle['pss']} > {bar:g}")
for fault in faults[:8]:
    print(fault)
sys.exit(1 if faults else 0)
