import collections, csv, pathlib, re, sys

here = pathlib.Path(__file__).resolve().parent.parent
rust = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "/rust") / "crates"
wrong = []

wanted = collections.Counter()
marked = 0
for f in sorted(rust.rglob("*.rs")):
    if "target" in f.parts:
        continue
    text = f.read_text()
    marked += len(re.findall(r"^\s*#\[test\]", text, re.M))
    for name in re.findall(r"#\[test\]\s*(?:#\[[^\]]*\]\s*)*fn\s+(\w+)", text):
        wanted[(str(f.relative_to(rust)), name)] += 1

blood = set()
for f in (here / "pkg").rglob("*_tests.blood"):
    if ".blood" in f.parts:
        continue
    package = f.parent.name
    for name in re.findall(r'^test "((?:[^"\\]|\\.)*)"', f.read_text(), re.M):
        blood.add(f"{package}: {name}")

live = {f.stem: f.read_text() for f in (here / "pkg/apps/bramley/live").glob("*.sh")}

with open(here / "docs/window-tests.tsv") as f:
    rows = list(csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE))

listed = collections.Counter((r["rust file"], r["rust test"]) for r in rows)
for key in wanted - listed:
    wrong.append(f"not listed: {key}")
for key in listed - wanted:
    wrong.append(f"no such Rust test, or listed twice: {key}")
if marked != sum(wanted.values()):
    wrong.append(f"{marked} test marks but {sum(wanted.values())} names")

for r in rows:
    name, where, note = r["rust test"], r["where"], r["note"]
    if r["outcome"] == "test":
        for one in where.split(" + "):
            if one not in blood:
                wrong.append(f"{name}: no Blood test {one!r}")
    elif r["outcome"] == "live":
        mode, said = where.split(": ", 1)
        if said not in live.get(mode, ""):
            wrong.append(f"{name}: {mode}.sh has no check {said!r}")
    elif r["outcome"] == "script":
        script, word = where.split(": ", 1)
        if not re.search(rf"\b{word}\b", (here / script).read_text()):
            wrong.append(f"{name}: {script} has no {word!r}")
    elif r["outcome"] not in ("does not apply", "gap") or not note:
        wrong.append(f"{name}: no reason")

vague = re.compile(r"needs drawing|window builder|not done|app loop|not this piece|left out|ported in part", re.I)
for f in ("pkg/core/TESTS.md", "docs/player-tests.md"):
    for n, line in enumerate((here / f).read_text().splitlines(), 1):
        if vague.search(line):
            wrong.append(f"{f}:{n}: unexplained")
        for told in re.findall(r"`(\w+): ([^`]+)`", line):
            if ": ".join(told) not in blood:
                wrong.append(f"{f}:{n}: no Blood test {told}")

for line in wrong:
    print(line)
print(f"{marked} Rust tests, {len(rows)} rows:", ", ".join(f"{n} {k}" for k, n in collections.Counter(r["outcome"] for r in rows).most_common()))
sys.exit(1 if wrong else 0)
