"""Run the compiled Swift client against Crest's observed HTTP shapes on loopback."""
import json
import subprocess
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from threading import Thread

workout = dict(mode="erg", state="running", duration=0, stage=0, freeWatts=130, target=130)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, code, obj=None, cookie=None):
        data = json.dumps(obj).encode() if obj is not None else b""
        self.send_response(code)
        if cookie:
            self.send_header("Set-Cookie", f"{self.server.cookie_name}={cookie}; HttpOnly; SameSite=Lax; Path=/; Max-Age=90")
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def authorized(self):
        return self.headers.get("Cookie") == f"{self.server.cookie_name}={self.server.token}"

    def do_GET(self):
        if not self.authorized():
            return self.reply(401)
        if self.path == "/api/sensors":
            self.server.token = "renewed-fixture"
            return self.reply(200, dict(workout=workout, recording=dict(sessionId="fixture"),
                              live=dict(power=130, powerFresh=True, heartRate=None, heartFresh=False, cadence=83)),
                              cookie=self.server.token)
        if self.path == "/api/profile":
            return self.reply(200, dict(ftp=201))
        self.reply(404)

    def do_POST(self):
        if self.headers.get("Origin") != self.server.origin or self.headers.get("Content-Type") != "application/json":
            return self.reply(403)
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path == "/api/pair" and body == {"code": "0123"}:
            return self.reply(204, cookie=self.server.token)
        if not self.authorized():
            return self.reply(401)
        if self.path != "/api/workout/command":
            return self.reply(404)
        if body == {"action": "adjust_target", "delta_watts": 15}:
            workout["freeWatts"] += 15
        elif body == {"action": "pause"}:
            workout["state"] = "paused"
        else:
            return self.reply(409, dict(message="Unsupported command"))
        self.reply(200, dict(ok=True, workout=workout))


if __name__ == "__main__":
    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        server.cookie_name = f"crest_pair_{server.server_port}"
        server.token = "pair-fixture"
        server.origin = f"http://127.0.0.1:{server.server_port}"
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            subprocess.run([sys.argv[1], server.origin], check=True, timeout=30)
        finally:
            server.shutdown()
