"""Local stand-in for Code.gs, to try the watch app's sending in the simulator.

    python tools/logsheet/mock_server.py [port] [token]

Same protocol and duplicate rule as Code.gs; received rows are printed.
"""
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
TOKEN = sys.argv[2] if len(sys.argv) > 2 else "test"
KINDS = ["JCC/JCG", "SOTA", "POTA"]
last = {}


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0))
        try:
            body = json.loads(self.rfile.read(n))
        except ValueError:
            return self.reply({"ok": False, "error": "bad json"})
        if body.get("token") != TOKEN:
            return self.reply({"ok": False, "error": "token"})
        rid = str(body.get("id", ""))
        top = last.get(rid, -1)
        for seq, t, kind, text in body.get("entries", []):
            if seq <= top:
                continue
            stamp = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(t))
            print(f"{stamp}  {KINDS[kind] if 0 <= kind < 3 else kind:8} {text:12} id={rid} seq={seq}", flush=True)
            top = seq
        last[rid] = top
        self.reply({"ok": True, "upTo": top + 1})

    def reply(self, obj):
        data = json.dumps(obj).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    print(f"listening on http://127.0.0.1:{PORT}/ token={TOKEN}", flush=True)
    HTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
