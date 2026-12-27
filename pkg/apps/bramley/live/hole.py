import os, socket, sys

door = socket.create_server(("127.0.0.1", 0))
with open(sys.argv[1] + ".new", "w") as f:
    f.write(str(door.getsockname()[1]))
os.rename(sys.argv[1] + ".new", sys.argv[1])
kept = []
while True:
    peer, _ = door.accept()
    line = peer.recv(4096).split(b"\r\n")[0].decode(errors="replace")
    with open(sys.argv[2], "a") as f:
        f.write(line + "\n")
    kept.append(peer)
