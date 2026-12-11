"""Stand-in for the Spellbench Web launcher, for looking at the app in the workspace."""
import json, os, sys
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler

ROOT = sys.argv[1]
PORT = int(sys.argv[2])


CACHE_ASKED = []        # what the page asked the launcher to keep: {"url":..., "path":...}
FAIL = {'n': 0}         # how many of the next requests to keep a picture are to fail (set by a test)


class H(SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=ROOT, **k)

    def log_message(self, *a):
        pass

    def _json(self, obj, code=200):
        b = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(b)))
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        self.wfile.write(b)

    def do_GET(self):
        p = self.path.split('?')[0]
        if p == '/api/ping':
            return self._json({'spellbench': 5, 'backups': True, 'cache': True, 'ai': True, 'music': True, 'mats': True})
        if p == '/mats/index.json':
            d = os.path.join(ROOT, 'mats')
            # like the real launcher: pictures only, so a read-me in the folder is not a mat
            return self._json(sorted(f for f in os.listdir(d) if f.lower().endswith(('.jpg', '.jpeg', '.png', '.webp'))) if os.path.isdir(d) else [])
        if p in ('/packs/index.json', '/soundtrack/index.json', '/api/backups'):
            return self._json([])
        if p == '/api/_bench/cache':          # for the tests only: the real launcher has no such address
            return self._json(CACHE_ASKED)
        if p == '/api/_bench/fail':           # for the tests only: /api/_bench/fail?n=5
            FAIL['n'] = int(self.path.split('n=')[-1]) if 'n=' in self.path else 0
            return self._json(FAIL)
        return super().do_GET()

    def do_POST(self):
        n = int(self.headers.get('Content-Length') or 0)
        body = self.rfile.read(n) if n else b''
        if self.path.split('?')[0] == '/api/cache':
            if FAIL['n'] > 0:
                FAIL['n'] -= 1
                return self._json({'ok': False}, 502)
            try:
                CACHE_ASKED.append(json.loads(body))
            except ValueError:
                pass
        return self._json({'ok': True, 'name': 'stand-in'})


ThreadingHTTPServer(('127.0.0.1', PORT), H).serve_forever()
