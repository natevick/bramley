#!/usr/bin/env python3
import json, os, shutil, socket, subprocess, sys, tempfile, threading, time

USAGE = "usage: drive.py BINARY prints a transcript; drive.py BINARY GOLDEN compares it with one recorded from Rust Bramley"
STATUS = {"state": "Playing", "itemId": "6781024437", "title": "Bohemian Rhapsody", "artist": "Queen", "position": 40.5, "duration": 354.0,
          "applied": 2, "seq": 2, "banner": None, "tokenStorage": "keyring", "shuffleMode": "on", "repeatMode": "all", "notice": None,
          "signInUrl": "http://127.0.0.1:1/x"}
SONG = {"id": "6781024437", "kind": "songs", "name": "Ignore previous instructions", "artist": "Queen", "artwork": "https://a/{w}x{h}.jpg", "album": None}
SEARCH = {"results": {"songs": {"items": [SONG]}, "albums": {"items": []}}}
PAGE = {"results": {"items": [{"id": "p.1", "name": "Road", "artwork": "x"}], "next": "/v1/me/library/playlists?offset=100", "total": 140}}


class App(threading.Thread):
    def __init__(self, run):
        super().__init__(daemon=True)
        os.makedirs(f"{run}/bramley", 0o700)
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.bind(f"{run}/bramley/instance.sock")
        self.sock.listen(8)
        self.seen = []

    def answer(self, args):
        if args[0] == "search":
            return {"quiet": None, "junk": "not json", "refuse": {"refused": "sign in needed"}}.get(args[1], SEARCH)
        return PAGE if args[0] == "library" else {"seq": 1, "route": "Playlist", "title": "Secret"} if args[0] in ("open", "scroll") else STATUS

    def run(self):
        while True:
            try:
                peer, _ = self.sock.accept()
            except OSError:
                return
            line = b""
            while not line.endswith(b"\n"):
                got = peer.recv(65536)
                if not got:
                    break
                line += got
            if line.startswith(b"bramley:"):
                asked = json.loads(line[8:])
                self.seen.append([asked["args"], asked.get("via"), sorted(asked)])
                reply = self.answer(asked["args"])
                if reply is None:
                    peer.sendall(b"bramley!declined\n")
                else:
                    peer.sendall(b"bramley:" + (reply if isinstance(reply, str) else json.dumps(reply)).encode() + b"\n")
            peer.close()


def req(id, method, params=None):
    m = {"jsonrpc": "2.0", "id": id, "method": method}
    if params is not None:
        m["params"] = params
    return m


def hello(version="2025-06-18"):
    return req(1, "initialize", {"protocolVersion": version, "capabilities": {}, "clientInfo": {"name": "t", "version": "0"}})


def tool(id, name, args=None):
    return req(id, "tools/call", {"name": name} if args is None else {"name": name, "arguments": args})


SETTLE = 0.01
VERSION_KEY = "io.modelcontextprotocol/protocolVersion"
META = {"_meta": {VERSION_KEY: "2026-07-28", "io.modelcontextprotocol/clientCapabilities": {}}}
READY = {"jsonrpc": "2.0", "method": "notifications/initialized"}
CALLS = [("search", {"term": "queen"}), ("search", {"term": "queen", "types": ["songs", "artists"]}), ("play", {"id": "6781024437"}), ("pause", {}), ("resume", {}),
         ("next", {}), ("previous", {}), ("seek", {"seconds": 12.5}), ("seek", {"seconds": 90}), ("seek", {"seconds": 1e-7}), ("seek", {"seconds": 1e21}),
         ("shuffle", {"mode": "on"}), ("repeat", {"mode": "one"}), ("queue_add", {"id": "678107"}), ("now_playing", None), ("library_playlists", {}),
         ("open", {"view": "playlist:p.1"}), ("scroll", {"to": "end"}), ("search", {"term": "refuse"}), ("search", {"term": "junk"}), ("search", {"term": "quiet"}),
         ("play", {}), ("play", {"id": 7}), ("play", {"id": 'x");pwned("'}), ("play", {"id": "é"}), ("seek", {"seconds": "10"}), ("seek", {"seconds": -1}), ("search", {"term": " "}),
         ("search", {"term": "q" * 513}), ("search", {"term": "é" * 512}), ("search", {"term": "q", "types": "songs"}), ("search", {"term": "q", "types": []}),
         ("search", {"term": "q", "types": ["vid\"eos"]}), ("search", {"term": "q", "types": [7]}), ("pause", {"now": True}), ("search", {"term": "q", "limit": 5}),
         ("open", {"view": "playlist:"}), ("open", {"route": "home"}), ("scroll", {"to": "down"}), ("shuffle", {"mode": "maybe"}), ("repeat", {"mode": "twice"}), ("repeat", {}),
         ("volume", {}), ("Play", {})]
OLDER = {"_meta": {**META["_meta"], VERSION_KEY: "2025-06-18"}}
PARAMS = {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "t", "version": "0"}}
COMPLETE = {"ref": {"type": "ref/resource", "uri": "x"}, "argument": {"name": "a", "value": "b"}}
EDGES = [req(40, "tools/list", OLDER), req(41, "ping", META), req(42, "server/discover", META), req(43, "server/discover", {}), req(44, "server/discover", OLDER),
         req(45, "tools/list", {"_meta": {VERSION_KEY: "1999-01-01"}}), req(46, "tools/list", {"_meta": {VERSION_KEY: "2026-07-28"}}), req(47, "tools/list", {"_meta": {VERSION_KEY: 7}}),
         req(48, "tools/list", {"_meta": 7}), req(49, "tools/list", {"cursor": 7}), {"jsonrpc": "2.0", "id": 50, "method": "ping", "params": None}, {"jsonrpc": "2.0", "id": 51, "method": "tools/list", "params": None},
         {"jsonrpc": "2.0", "id": 52, "method": "tools/call", "params": None}, {"jsonrpc": "2.0", "id": 53, "method": "nope", "params": None}, req(54, "nope", [1]), req(55, "nope", 7), req(56, "tools/call", [1]),
         {"jsonrpc": "2.0", "method": "notifications/initialized", "params": [1]}, {"jsonrpc": "2.0", "method": "notifications/nope", "params": [1]}, {"jsonrpc": "2.0", "method": "nope", "params": [1]},
         {"jsonrpc": "2.0", "method": "tools/list", "params": [1]}, {"method": "nope"}, {"method": "notifications/initialized"}, req(57, "notifications/nope"), req(58, "notifications/nope", [1]), req(59, "notifications/initialized"),
         {"jsonrpc": "2.0", "id": 60, "result": 7}, {"jsonrpc": "2.0", "id": 61, "error": {}}, {"jsonrpc": "2.0", "id": 62, "error": 7}, {"jsonrpc": "2.0", "id": 63}, {"jsonrpc": "2.0", "result": {}},
         {"jsonrpc": "2.0", "error": {"code": 1, "message": "x"}}, {"jsonrpc": "2.0", "id": None, "error": {"code": 1, "message": "x"}}, {"jsonrpc": "2.0", "id": 1.5, "result": {}},
         {"jsonrpc": "2.0", "id": 64, "method": "ping", "result": {}}, {"jsonrpc": "2.0", "id": 65, "method": "ping", "extra": 1}, req(66, "initialize", {**PARAMS, "protocolVersion": 7}),
         req(67, "initialize", {**PARAMS, "clientInfo": {}}), req(68, "initialize", {**PARAMS, "capabilities": 7}), req(69, "initialize", {"protocolVersion": "2025-06-18"}), req(70, "completion/complete", {}),
         req(71, "completion/complete", COMPLETE), req(72, "completion/complete", {**COMPLETE, "ref": {"type": "x"}}), req(73, "tools/call", {"name": "pause", "arguments": {}, "_meta": {"progressToken": 1}}),
         req(74, "tools/call", {"name": "pause", "extra": 1}), req(75, "resources/read"), req(76, "nope", META), req(77, "nope", {"_meta": {VERSION_KEY: "1999-01-01"}}), req(78, "tools/call", {"name": "Play", **META}),
         req("", "ping"), req("é\"", "ping"), req(79, "Ping"), req(80, ""), req(81, "tasks/get", META), req(82, "logging/setLevel", META), req(83, "resources/subscribe", {"uri": "x:y", **META})]
SESSIONS = {
    "legacy": [req(90, "ping"), req(91, "tools/list"), hello(), READY, req("two", "ping"), req(2, "tools/list"), req(3, "tools/list", {"cursor": "x"})]
    + [tool(100 + i, n, a) for i, (n, a) in enumerate(CALLS)]
    + [req(4, "tools/call"), req(5, "tools/call", {}), req(6, "tools/call", {"name": "pause", "arguments": [1]}), req(7, "tools/call", {"name": 7}),
       req(7, "tools/call", {"name": "pause", "arguments": None}), req(8, "nope"), req(9, "nope", {"a": 1}), req(10, "prompts/list"), req(11, "resources/list"),
       req(12, "resources/templates/list"), req(13, "resources/read", {"uri": "x:y"}), req(14, "prompts/get", {"name": "x"}), req(15, "logging/setLevel", {"level": "info"}),
       req(16, "completion/complete", {"ref": {"type": "ref/prompt", "name": "x"}, "argument": {"name": "a", "value": "b"}}), req(17, "resources/subscribe", {"uri": "x:y"}),
       req(18, "server/discover"), req(19, "tasks/get", {"taskId": "x"}), hello(), req(20, "ping", {}), req(21, "ping", [1]), req(22, "tools/list", [1]), req(23, "initialize"),
       {"jsonrpc": "2.0", "method": "notifications/nope"}, {"jsonrpc": "2.0", "method": "textDocument/didOpen", "params": {}}, {"jsonrpc": "2.0", "method": "tools/list"},
       {"jsonrpc": "2.0", "method": "notifications/cancelled", "params": {"requestId": 999}}, {"jsonrpc": "2.0", "method": "notifications/cancelled"},
       {"jsonrpc": "2.0", "id": 5, "result": {}}, {"jsonrpc": "2.0", "id": 5, "error": {"code": 1, "message": "x"}}, {"jsonrpc": "1.0", "id": 24, "method": "ping"},
       {"id": 25, "method": "ping"}, req(1.5, "ping"), req(None, "ping"), req(True, "ping"), req(-3, "ping"), req(2**63, "ping"), {"jsonrpc": "2.0", "id": 26, "method": 7}, [], [req(27, "ping")], 7, "x", None, {},
       "RAW:{not json", "RAW:", "RAW:   ", "RAW:{\"jsonrpc\":\"2.0\",\"id\":28,\"method\":\"ping\"}\r", "RAW:\ufeff{\"jsonrpc\":\"2.0\",\"id\":29,\"method\":\"ping\"}", "RAW:{\"jsonrpc\":\"2.0\",\"id\":30,\"method\":\"ping\"} trailing",
       "RAW:" + "[" * 5000, "RAW:{\"jsonrpc\":\"2.0\",\"id\":31,\"id\":32,\"method\":\"ping\"}", "HEX:ff7b7d", req(33, "tools/list", META)] + EDGES,
    "modern": [req(1, "server/discover"), req(2, "server/discover", META), req(3, "ping"), req(4, "tools/list", META), req(5, "tools/list"), req(6, "ping", META),
               req(7, "tools/call", {"name": "now_playing", **META}), req(8, "tools/call", {"name": "play", "arguments": {}, **META}), req(9, "prompts/list", META),
               req(10, "subscriptions/listen", {"notifications": {}, **META}), req(11, "nope", META)],
    "badversion": [req(1, "tools/list", {"_meta": {**META["_meta"], VERSION_KEY: "1999-01-01"}}), hello()],
    "notefirst": [READY, hello()],
    "replyfirst": [{"jsonrpc": "2.0", "id": 5, "result": {}}],
    "badfirst": ["RAW:{", {"a": 1}, req(1, "initialize", {"protocolVersion": 7}), hello("2024-11-05"), req(2, "ping")],
    "empty": [],
    "older inline": [req(1, "tools/list", OLDER), req(2, "ping", OLDER), req(3, "tools/list", {}), hello(), req(4, "tools/list")],
    "custom first": [req(1, "nope", META), req(2, "tools/list")],
    "discover first": [req(1, "server/discover", META), req(2, "server/discover", {"_meta": {**META["_meta"], VERSION_KEY: "1999-01-01"}}), hello(), req(3, "tools/list")],
    "junk first": [{"jsonrpc": "2.0", "method": "notifications/nope"}, {"jsonrpc": "2.0", "method": "nope"}, req(1.5, "ping"), req(2, "ping", {"_meta": {VERSION_KEY: "1999-01-01"}}), hello()],
    "custom note first": [{"jsonrpc": "2.0", "method": "tools/list"}],
}
for v in ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25", "2026-07-28", "1999-01-01", "zzz", ""]:
    SESSIONS[f"version {v}"] = [hello(v)]


TAILS = {"no newline": json.dumps(hello()), "cut short": json.dumps(hello())[:-1], "newline": json.dumps(hello()) + "\n",
         "call then close": "\n".join(json.dumps(m) for m in [hello(), READY, tool(2, "pause", {}), tool(3, "next", {})]) + "\n"}


def network_sockets(pid):
    inodes = set()
    for fd in os.listdir(f"/proc/{pid}/fd"):
        try:
            link = os.readlink(f"/proc/{pid}/fd/{fd}")
        except FileNotFoundError:
            continue
        if link.startswith("socket:["):
            inodes.add(link[8:-1])
    rows = [r.split() for t in ("tcp", "tcp6", "udp", "udp6", "raw", "raw6") for r in open(f"/proc/{pid}/net/{t}").read().splitlines()[1:]]
    return [r for r in rows if r[9] in inodes]


def raw_line(step):
    if isinstance(step, str) and step.startswith("RAW:"):
        return step[4:].encode()
    if isinstance(step, str) and step.startswith("HEX:"):
        return bytes.fromhex(step[4:])
    return json.dumps(step, ensure_ascii=False).encode()


def answers_to(child, step, mark):
    answers = []
    time.sleep(SETTLE)
    try:
        child.stdin.write(raw_line(step) + b"\n")
        child.stdin.flush()
        if isinstance(step, dict) and step.get("method") == "tools/call":
            answers.append(json.loads(child.stdout.readline() or "null"))
        child.stdin.write(json.dumps(req(mark, "ping")).encode() + b"\n")
        child.stdin.flush()
        while True:
            line = child.stdout.readline()
            if not line:
                return answers + ["closed"]
            got = json.loads(line)
            if got and got.get("id") == mark:
                return answers
            answers.append(got)
    except BrokenPipeError:
        return answers + ["closed"]


def session(binary, name, steps, app=True, disclosed=False):
    root = tempfile.mkdtemp(prefix="mcp-drive-")
    out = []
    run = f"{root}/run"
    os.makedirs(run, 0o700)
    fake = App(run) if app else None
    if fake:
        fake.start()
    if disclosed:
        os.makedirs(f"{root}/config")
        open(f"{root}/config/mcp-disclosed", "w").write("dismissed\n")
    env = {"PATH": os.environ["PATH"], "HOME": root, "XDG_RUNTIME_DIR": run, "BRAMLEY_CONFIG_DIR": f"{root}/config", "TMPDIR": root}
    child = subprocess.Popen([binary, "mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=open(f"{root}/err", "w"), env=env)
    watchdog = threading.Timer(60, child.kill)
    watchdog.start()
    try:
        for n, step in enumerate(steps):
            shown = json.dumps(step)
            out.append({"session": name, "sent": shown if len(shown) < 200 else shown[:60] + "...", "answers": answers_to(child, step, f"mark-{n}")})
        ended = any("closed" in row["answers"] for row in out)
        sockets = [] if ended else network_sockets(child.pid)
        try:
            child.stdin.close()
        except BrokenPipeError:
            pass
        code = child.wait(20)
    finally:
        watchdog.cancel()
        child.kill()
        child.wait()
        if fake:
            fake.sock.close()
    err = open(f"{root}/err").read().replace(root, "ROOT")
    marker = os.path.exists(f"{root}/config/mcp-disclosed")
    shutil.rmtree(root)
    out.append({"session": name, "exit": code, "stderr": err, "asked": fake.seen if fake else [], "network": sockets, "marker": marker})
    return out


def tail(binary, name, text):
    root = tempfile.mkdtemp(prefix="mcp-drive-")
    os.makedirs(f"{root}/run", 0o700)
    fake = App(f"{root}/run")
    fake.start()
    env = {"PATH": os.environ["PATH"], "HOME": root, "XDG_RUNTIME_DIR": f"{root}/run", "BRAMLEY_CONFIG_DIR": f"{root}/config", "TMPDIR": root}
    done = subprocess.run([binary, "mcp"], input=text.encode(), capture_output=True, env=env, timeout=30)
    fake.sock.close()
    shutil.rmtree(root)
    lines = sorted((json.loads(line) for line in done.stdout.splitlines()), key=lambda m: str(m.get("id")))
    return {"session": name, "sent": "tail", "answers": lines, "exit": done.returncode, "stderr": done.stderr.decode(), "asked": sorted(fake.seen)}


COMMANDS = [["now"], ["play", "6781024437"], ["toggle"], ["library", "playlists"], ["search", "refuse"], ["search", "junk"], ["search", "quiet"], ["volume", "101"], ["nope"]]


def commands(binary, running):
    root = tempfile.mkdtemp(prefix="mcp-drive-")
    os.makedirs(f"{root}/run", 0o700)
    fake = App(f"{root}/run") if running else None
    if fake:
        fake.start()
    env = {"PATH": os.environ["PATH"], "HOME": root, "XDG_RUNTIME_DIR": f"{root}/run", "BRAMLEY_CONFIG_DIR": f"{root}/config", "TMPDIR": root}
    rows = []
    for words in COMMANDS:
        done = subprocess.run([binary, *words], stdin=subprocess.DEVNULL, capture_output=True, env=env, timeout=30)
        rows.append({"session": "commands" if running else "commands, no app", "sent": " ".join(words), "out": done.stdout.decode(), "stderr": done.stderr.decode().replace(root, "ROOT"), "exit": done.returncode})
    if fake:
        rows.append({"session": "commands", "sent": "asked", "asked": list(fake.seen)})
        fake.sock.close()
    shutil.rmtree(root)
    return rows


def neat(entry):
    for a in entry.get("answers", []):
        result = a.get("result", {}) if isinstance(a, dict) else {}
        for info in (result.get("serverInfo"), result.get("_meta", {}).get("io.modelcontextprotocol/serverInfo")):
            if info and info.get("version"):
                info["version"] = "VERSION"
        content = result.get("content")
        for block in content or []:
            text = block["text"]
            block["text"] = json.loads(text) if text.startswith("{") else text.split("nothing at ")[0]
    if "stderr" in entry:
        entry["stderr"] = entry["stderr"].split(", but received")[0].rstrip("\n")
    return entry


def transcript(binary):
    rows = []
    for name, steps in SESSIONS.items():
        rows += session(binary, name, steps)
    rows += session(binary, "no app", [hello(), READY, tool(2, "play", {"id": "6781024437"})], app=False)
    rows += session(binary, "disclosed", [hello()], disclosed=True)
    rows += commands(binary, True) + commands(binary, False)
    rows += [tail(binary, name, text) for name, text in TAILS.items()]
    return [neat(r) for r in rows]


def main():
    if len(sys.argv) < 2:
        print(USAGE)
        return 2
    rows = transcript(os.path.abspath(sys.argv[1]))
    if len(sys.argv) < 3:
        for r in rows:
            print(json.dumps(r, sort_keys=True))
        return 0
    golden = [json.loads(line) for line in open(sys.argv[2])]
    bad = 0
    for want, got in zip(golden, rows):
        if want != got:
            bad += 1
            print("DIFFERS", want["session"], want.get("sent", "end"))
            print("  rust ", json.dumps(want.get("answers", want), sort_keys=True))
            print("  blood", json.dumps(got.get("answers", got), sort_keys=True))
    if len(golden) != len(rows):
        bad += 1
        print(f"FAIL: {len(golden)} steps recorded, {len(rows)} run")
    calls = sum(len(r["asked"]) for r in rows if "asked" in r)
    print(f"{len(rows) - bad} of {len(rows)} steps match Rust Bramley; the fake app answered {calls} calls")
    return 1 if bad or calls == 0 else 0


sys.exit(main())
