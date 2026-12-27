#!/usr/bin/env python3
import argparse, collections, os, re, statistics, sys, time

GPU_NODE = "/dev/dri/"


def tree(root):
    kids = collections.defaultdict(list)
    for name in os.listdir("/proc"):
        if name.isdigit():
            try:
                with open(f"/proc/{name}/stat") as f:
                    kids[int(f.read().rsplit(")", 1)[1].split()[1])].append(int(name))
            except OSError:
                pass
    out, todo = [], [root]
    while todo:
        pid = todo.pop()
        out.append(pid)
        todo += kids[pid]
    return out


def rollup(pids):
    total = collections.Counter()
    for pid in pids:
        with open(f"/proc/{pid}/smaps_rollup") as f:
            for line in f:
                m = re.match(r"(\w+):\s+(\d+) kB", line)
                if m:
                    total[m[1]] += int(m[2])
    return {
        "pss": total["Pss"] / 1024,
        "uss": (total["Private_Clean"] + total["Private_Dirty"]) / 1024,
        "rss": total["Rss"] / 1024,
    }


def gpu(pids):
    clients = {}
    for pid in pids:
        for fd in os.listdir(f"/proc/{pid}/fd"):
            try:
                if not os.readlink(f"/proc/{pid}/fd/{fd}").startswith(GPU_NODE):
                    continue
                with open(f"/proc/{pid}/fdinfo/{fd}") as f:
                    info = dict(l.split(":", 1) for l in f if ":" in l)
            except OSError:
                continue
            info = {k: v.strip() for k, v in info.items()}
            clients[info.get("drm-client-id", fd)] = info
    return clients


def number(info, key):
    return int(info.get(key, "0").split()[0])


def engine_ns(clients):
    return sum(number(i, "drm-engine-gfx") for i in clients.values())


def bucket(path, last_file):
    base = os.path.basename(path)
    if path.startswith(GPU_NODE):
        return "GPU buffers mapped from /dev/dri"
    if "amdgpu" in path or path.startswith("/memfd") or path.startswith("/dev/zero"):
        return f"shared memory ({path.split(' ')[0]})"
    if base.startswith("libLLVM"):
        return "libLLVM (file)"
    if base.startswith("libvulkan_lvp"):
        return "lavapipe driver (file)"
    if base.startswith("libvulkan_radeon"):
        return "RADV driver (file)"
    if base.startswith("libvulkan_") or base.startswith("libVkLayer") or base.startswith("libvulkan.so"):
        return "other Vulkan drivers, layers and loader (file)"
    if base.startswith(("libgallium", "libEGL", "libGL", "libgbm", "libglapi", "libdrm")):
        return "OpenGL/EGL/gbm/libdrm (file)"
    if base.startswith("libwgpu"):
        return "libwgpu_native (file)"
    if base.startswith(("libfreetype", "libharfbuzz", "libfontconfig", "libgraphite", "libpng", "libbrotli")):
        return "font libraries (file)"
    if "/fonts/" in path or "fontconfig" in path:
        return "font files and caches (file)"
    if base in ("window", "combined"):
        return "our binary (file)"
    if base.startswith("libwidevinecdm"):
        return "Widevine CDM (file)"
    if base.startswith(("libcurl", "libssl", "libcrypto", "libnghttp2", "libidn2", "librtmp", "libssh", "libpsl", "libgssapi", "libldap", "liblber", "libzstd", "libunistring", "libgnutls", "libhogweed", "libnettle", "libgmp", "libkrb5", "libk5crypto", "libcom_err", "libsasl2", "libp11", "libtasn1", "libkeyutils", "libresolv")):
        return "libcurl and what only it needs (file)"
    if base.startswith(("libpulse", "libsndfile", "libFLAC", "libvorbis", "libogg", "libopus", "libmpg123", "libmp3lame", "libasyncns")):
        return "libpulse and its libraries (file)"
    if path == "" and last_file.endswith("libwidevinecdm.so"):
        return "Widevine CDM (its .bss and what follows it)"
    if path == "[heap]":
        return "[heap] (malloc main arena: C, Rust, driver)"
    if path.startswith("["):
        return "stacks and kernel pages"
    if path.startswith("/"):
        return "other libraries (file)"
    return "anonymous mmap (malloc arenas, Blood heap, driver)"


HEAD = re.compile(r"^([0-9a-f]+)-([0-9a-f]+) (\S+) \S+ \S+ \d+\s*(.*)$")


def breakdown(pids):
    groups = collections.defaultdict(collections.Counter)
    big = []
    for pid in pids:
        cur, last_file = None, ""
        with open(f"/proc/{pid}/smaps") as f:
            for line in f:
                m = HEAD.match(line)
                if m:
                    cur = m[4]
                    group = bucket(cur, last_file)
                    size = (int(m[2], 16) - int(m[1], 16)) // 1024
                    groups[group]["Size"] += size
                    last_file = cur if cur else last_file if group.startswith("Widevine") else ""
                    row = {"path": cur or "(anon)", "after": last_file, "perm": m[3], "size": size}
                    big.append(row)
                    continue
                m = re.match(r"(\w+):\s+(\d+) kB", line)
                if m and m[1] in ("Rss", "Pss", "Private_Clean", "Private_Dirty", "Pss_Anon", "Pss_File", "Pss_Shmem"):
                    groups[group][m[1]] += int(m[2])
                    row[m[1]] = int(m[2])
    print("\nwhere it goes (MiB)         mapped      rss      pss      uss")
    for name, c in sorted(groups.items(), key=lambda kv: -kv[1]["Pss"]):
        uss = c["Private_Clean"] + c["Private_Dirty"]
        print(f"  {c['Size']/1024:28.1f} {c['Rss']/1024:8.1f} {c['Pss']/1024:8.1f} {uss/1024:8.1f}  {name}")
    print("largest single mappings by pss (MiB)")
    for r in sorted(big, key=lambda r: -r.get("Pss", 0))[:14]:
        print(f"  {r['Pss']/1024:7.1f} of {r['size']/1024:7.1f} {r['perm']} {r['path']}")


STAT = re.compile(r"t=(\d+) frames=(\d+) uploads=(\d+) failed=(\d+) textures=(\d+) kept=(\d+) rows=(\d+)\.\.(\d+) slowest_ms=(\d+)")


def stats(path):
    with open(path) as f:
        return [tuple(map(int, m.groups())) for m in STAT.finditer(f.read())]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--pid", type=int, required=True)
    ap.add_argument("--log", required=True)
    ap.add_argument("--secs", type=int, default=60)
    ap.add_argument("--limit", type=float, default=110)
    ap.add_argument("--samples", required=True)
    ap.add_argument("--slowest-frame", type=int)
    a = ap.parse_args()

    before = stats(a.log)
    clients0 = gpu(tree(a.pid))
    busy0, t0 = engine_ns(clients0), time.monotonic()
    rows, died = [], False
    with open(a.samples, "w") as out:
        out.write("second pss_mib uss_mib rss_mib processes\n")
        for i in range(a.secs):
            time.sleep(max(0, t0 + i + 1 - time.monotonic()))
            try:
                pids = tree(a.pid)
                r = rollup(pids)
            except OSError:
                died = True
                break
            rows.append(r)
            out.write(f"{i+1} {r['pss']:.2f} {r['uss']:.2f} {r['rss']:.2f} {len(pids)}\n")
    if died or not rows:
        print("FAIL the window died while it was measured")
        return 1
    clients = gpu(pids)
    busy = engine_ns(clients) - busy0
    span = time.monotonic() - t0
    during = stats(a.log)[len(before):]
    med = {k: statistics.median(r[k] for r in rows) for k in ("pss", "uss", "rss")}
    peak = max(r["pss"] for r in rows)
    low = min(r["pss"] for r in rows)

    print(f"samples={len(rows)} processes={len(pids)} seconds={span:.1f}")
    print(f"median PSS={med['pss']:.1f} MiB  USS={med['uss']:.1f}  RSS={med['rss']:.1f}  (PSS min {low:.1f}, max {peak:.1f})")
    driver = "none"
    for i in clients.values():
        if number(i, "drm-engine-gfx"):
            driver = f"{i.get('drm-driver')} {i.get('drm-pdev')}"
            mem = {k[11:]: number(i, k) / 1024 for k in i if k.startswith("drm-memory-")}
            print(f"GPU client {driver}: gfx busy {busy/1e6:.0f} ms of {span*1000:.0f}; " + ", ".join(f"{k} {v:.1f} MiB" for k, v in mem.items()))
    breakdown(pids)

    seen_top = any(s[6] == 1 for s in during)
    seen_end = any(s[7] == 1000 for s in during)
    frames = during[-1][1] - during[0][1] if len(during) > 1 else 0
    uploads = during[-1][2] - during[0][2] if len(during) > 1 else 0
    failed = max((s[3] for s in during), default=0)
    print(f"\nscroll: frames={frames} uploads={uploads} failed={failed} textures={during[-1][4] if during else 0} kept={during[-1][5] if during else 0} top={seen_top} end={seen_end}")
    checks = [
        ("ran: 60 samples, both ends of the list, 1000+ frames, no failed upload", len(rows) == a.secs and seen_top and seen_end and frames >= 1000 and failed == 0),
        ("gpu: the AMD GPU drew it, not llvmpipe", driver.startswith("amdgpu") and busy > 0),
        (f"pss: median {med['pss']:.1f} <= {a.limit:g} MiB", med["pss"] <= a.limit),
    ]
    if a.slowest_frame:
        slowest = max((s[8] for s in during), default=10**6)
        checks.append((f"responsive: slowest frame {slowest} <= {a.slowest_frame} ms", slowest <= a.slowest_frame))
    for name, ok in checks:
        print(("PASS " if ok else "FAIL ") + name)
    return 0 if all(ok for _, ok in checks) else 1


sys.exit(main())
