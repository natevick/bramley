import http.server, json, os, sys, time


class Page(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        with open(sys.argv[2], "a") as log:
            log.write(self.path + "\n")
        body = json.dumps({"token": sys.argv[3], "exp": int(time.time()) + 90 * 86400}).encode()
        self.send_response(200 if self.path == "/developer-token.json" else 404)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


door = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Page)
with open(sys.argv[1] + ".new", "w") as f:
    f.write(str(door.server_address[1]))
os.rename(sys.argv[1] + ".new", sys.argv[1])
door.serve_forever()
