import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MESSAGE = f"Hello from Fleet v7 ({os.getenv('FLEET_ENV', 'Local')})"

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/healthz":
            payload = {"status": "ok"}
        elif self.path == "/":
            payload = {"message": MESSAGE, "revision": os.getenv("REVISION", "local")}
        else:
            self.send_error(404)
            return
        data = json.dumps(payload).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
