import http.server
import os
import re
import sys
import time
import urllib.parse


class Slow(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    disable_nagle_algorithm = True

    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        delay = float(urllib.parse.parse_qs(url.query).get("delay", ["0"])[0])
        path = os.path.join(root, os.path.basename(url.path))
        if not os.path.isfile(path):
            self.send_error(404)
            return
        with open(path, "rb") as f:
            asked = re.fullmatch(r"bytes=(\d+)-(\d+)", self.headers.get("Range", ""))
            if asked:
                first, last = int(asked[1]), int(asked[2])
                f.seek(first)
                body = f.read(last - first + 1)
            else:
                body = f.read()
        time.sleep(delay / 1000)
        self.send_response(206 if asked else 200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except ConnectionError:
            self.close_connection = True

    def log_message(self, *_):
        pass


root = sys.argv[1]
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Slow)
server.daemon_threads = True
print(server.server_port, flush=True)
server.serve_forever()
