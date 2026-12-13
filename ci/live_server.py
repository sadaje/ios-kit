#!/usr/bin/env python3
"""Live iPhone: shows the iOS Simulator's screen in a web browser and passes
your taps, swipes and typing back to it.

Started by ci/live.sh on the cloud Mac. It only listens on 127.0.0.1; the
Cloudflare tunnel is what makes it reachable from your phone or PC.

Access needs the password from the LIVE_PASSWORD repository secret. The
password is read once from the environment, removed from it, and never
printed or written anywhere.
"""
import hmac
import http.cookies
import http.server
import json
import os
import re
import secrets
import struct
import subprocess
import sys
import tempfile
import threading
import time

UDID = os.environ.get("UDID", "").strip()
PORT = int(os.environ.get("LIVE_PORT", "8080"))
MIN_PASSWORD_LENGTH = 10

_PASSWORD = os.environ.pop("LIVE_PASSWORD", "")
if not _PASSWORD:
    sys.exit("LIVE_PASSWORD is empty. Set the repository secret first (GUIDE.md, part 9).")
if len(_PASSWORD) < MIN_PASSWORD_LENGTH:
    sys.exit("LIVE_PASSWORD is shorter than %d characters. Use a longer one." % MIN_PASSWORD_LENGTH)
if not UDID:
    sys.exit("UDID is not set.")
_PASSWORD_BYTES = _PASSWORD.encode("utf-8")
del _PASSWORD

COOKIE = "live_session"
_sessions = set()
_sessions_lock = threading.Lock()
_login_lock = threading.Lock()  # one password check at a time
_input_lock = threading.Lock()  # one tap/swipe/type at a time

_frame = {"data": b"", "at": 0.0, "wanted": 0.0}
_frame_cond = threading.Condition()
_screen = {"w": 0.0, "h": 0.0}


def run(args, timeout=20, stdin=None):
    """Run a command (list form, no shell) and return (code, stdout)."""
    try:
        p = subprocess.run(args, input=stdin, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           timeout=timeout)
        return p.returncode, p.stdout
    except (OSError, subprocess.TimeoutExpired):
        return 1, b""


def jpeg_size(data):
    """Width and height of a JPEG, from its SOF marker."""
    i = 2
    while i + 9 < len(data):
        if data[i] != 0xFF:
            i += 1
            continue
        marker = data[i + 1]
        if marker in (0xC0, 0xC1, 0xC2):
            h, w = struct.unpack(">HH", data[i + 5:i + 9])
            return w, h
        if marker in (0xD8, 0x01) or 0xD0 <= marker <= 0xD7:
            i += 2
            continue
        seg = struct.unpack(">H", data[i + 2:i + 4])[0]
        i += 2 + seg
    return 0, 0


def screen_points():
    """The simulator screen's size in points, which is what AXe taps use."""
    if _screen["w"] > 0:
        return _screen["w"], _screen["h"]
    code, out = run(["axe", "describe-ui", "--udid", UDID], timeout=30)
    if code == 0:
        try:
            tree = json.loads(out)
            root = tree[0] if isinstance(tree, list) else tree
            frame = root.get("frame") or {}
            w, h = float(frame.get("width", 0)), float(frame.get("height", 0))
            if w > 0 and h > 0:
                _screen["w"], _screen["h"] = w, h
                print("Screen size: %.0f x %.0f points (from AXe)" % (w, h), flush=True)
                return w, h
        except (ValueError, AttributeError, IndexError, TypeError):
            pass
    code, out = run(["axe", "displays", "--udid", UDID], timeout=30)
    m = re.search(r"(\d+(?:\.\d+)?)\s*[x×]\s*(\d+(?:\.\d+)?)\s*pt", out.decode("utf-8", "replace"))
    if code == 0 and m:
        _screen["w"], _screen["h"] = float(m.group(1)), float(m.group(2))
        print("Screen size: %.0f x %.0f points (from AXe displays)" % (_screen["w"], _screen["h"]), flush=True)
        return _screen["w"], _screen["h"]
    # Fallback: screenshot pixels divided by 3 (the scale of current iPhones).
    data = capture_frame(resize=False)
    pw, ph = jpeg_size(data)
    if pw and ph:
        _screen["w"], _screen["h"] = pw / 3.0, ph / 3.0
        print("Screen size: %.0f x %.0f points (from the screenshot)" % (_screen["w"], _screen["h"]), flush=True)
    return _screen["w"], _screen["h"]


_shot_note = {"at": 0.0}


def capture_frame(resize=True):
    with tempfile.TemporaryDirectory() as tmp:
        raw = os.path.join(tmp, "s.jpg")
        args = ["xcrun", "simctl", "io", UDID, "screenshot", "--type=jpeg", raw]
        try:
            p = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=45)
            code, err = p.returncode, p.stderr
        except (OSError, subprocess.TimeoutExpired) as e:
            code, err = 1, str(e).encode()
        if code != 0 or not os.path.exists(raw):
            # Say why, at most every 30 seconds, so a broken screen is easy to spot.
            if time.time() - _shot_note["at"] > 30:
                _shot_note["at"] = time.time()
                why = err.decode("utf-8", "replace").strip().splitlines()
                print("Screen picture failed: %s" % (why[-1][:200] if why else "no reason given"), flush=True)
            return b""
        path = raw
        if resize:
            small = os.path.join(tmp, "small.jpg")
            code, _ = run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "60",
                           "-Z", "900", raw, "--out", small])
            if code == 0 and os.path.exists(small):
                path = small
        with open(path, "rb") as f:
            return f.read()


def frame_loop():
    """Takes screenshots while someone is watching (asked within 10 seconds)."""
    while True:
        with _frame_cond:
            while time.time() - _frame["wanted"] > 10:
                _frame_cond.wait(timeout=5)
        data = capture_frame()
        if data:
            with _frame_cond:
                _frame["data"], _frame["at"] = data, time.time()
                _frame_cond.notify_all()
        else:
            time.sleep(1)


def clamp01(v):
    v = float(v)
    if v != v:  # NaN
        raise ValueError("bad number")
    return min(max(v, 0.0), 1.0)


LOGIN_PAGE = """<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Live iPhone</title>
<style>body{font-family:system-ui,sans-serif;background:#111;color:#eee;display:flex;
min-height:100vh;align-items:center;justify-content:center;margin:0}
form{display:flex;flex-direction:column;gap:12px;width:280px}
input,button{font-size:18px;padding:10px;border-radius:8px;border:1px solid #555}
button{background:#0a84ff;color:#fff;border:0}.e{color:#ff6b6b}</style></head>
<body><form method="post" action="/login"><h2>Live iPhone</h2>%s
<input type="password" name="password" placeholder="Password" autocomplete="current-password" autofocus required>
<button type="submit">Open</button></form></body></html>"""

VIEW_PAGE = """<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<title>Live iPhone</title>
<style>html,body{margin:0;background:#111;color:#eee;font-family:system-ui,sans-serif}
#wrap{display:flex;flex-direction:column;align-items:center;gap:8px;padding:8px}
#screen{max-height:80vh;max-width:96vw;border-radius:24px;touch-action:none;user-select:none;
-webkit-user-drag:none;cursor:pointer;background:#000}
.bar{display:flex;gap:8px;flex-wrap:wrap;justify-content:center}
button,input{font-size:16px;padding:8px 12px;border-radius:8px;border:1px solid #555;background:#222;color:#eee}
#status{font-size:13px;color:#aaa}</style></head>
<body><div id="wrap">
<img id="screen" alt="iPhone screen" draggable="false">
<div class="bar"><button id="home">Home</button>
<input id="text" placeholder="Type here, then Send" autocomplete="off"><button id="send">Send</button>
<button id="logout">Sign out</button></div>
<div id="status">Connecting...</div></div>
<script src="/app.js"></script></body></html>"""

APP_JS = r"""
const img = document.getElementById('screen');
const status = document.getElementById('status');
function setStatus(t){ status.textContent = t; }
async function post(path, body){
  const r = await fetch(path, {method:'POST', headers:{'Content-Type':'application/json'},
    body: JSON.stringify(body || {}), credentials:'same-origin'});
  if (r.status === 401) { location.href = '/'; return; }
  if (!r.ok) setStatus('That did not work (' + r.status + ')');
}
async function loop(){
  while (true) {
    try {
      const r = await fetch('/frame.jpg?t=' + Date.now(), {credentials:'same-origin', cache:'no-store'});
      if (r.status === 401) { location.href = '/'; return; }
      if (r.ok) {
        const b = await r.blob();
        const u = URL.createObjectURL(b);
        const old = img.src; img.src = u;
        if (old.startsWith('blob:')) URL.revokeObjectURL(old);
        setStatus('Live. Tap or drag on the screen.');
      } else { setStatus('Waiting for the screen...'); await new Promise(s=>setTimeout(s,1000)); }
    } catch (e) { setStatus('Connection lost, retrying...'); await new Promise(s=>setTimeout(s,2000)); }
    await new Promise(s=>setTimeout(s,150));
  }
}
function frac(ev){
  const r = img.getBoundingClientRect();
  return {x:(ev.clientX - r.left)/r.width, y:(ev.clientY - r.top)/r.height};
}
let start = null;
img.addEventListener('pointerdown', ev => { ev.preventDefault(); start = frac(ev); });
img.addEventListener('pointerup', ev => {
  ev.preventDefault();
  if (!start) return;
  const end = frac(ev);
  const dist = Math.hypot(end.x - start.x, end.y - start.y);
  if (dist < 0.02) post('/tap', start);
  else post('/swipe', {x1:start.x, y1:start.y, x2:end.x, y2:end.y});
  start = null;
});
document.getElementById('home').onclick = () => post('/button', {name:'home'});
document.getElementById('send').onclick = () => {
  const t = document.getElementById('text');
  if (t.value) { post('/type', {text:t.value}); t.value=''; }
};
document.getElementById('text').addEventListener('keydown', ev => {
  if (ev.key === 'Enter') document.getElementById('send').click();
});
document.getElementById('logout').onclick = async () => { await post('/logout'); location.href='/'; };
loop();
"""


class Handler(http.server.BaseHTTPRequestHandler):
    server_version = "LiveiPhone"
    sys_version = ""

    def log_message(self, fmt, *args):  # keep the public run log clean
        pass

    def _headers(self, code, ctype, length=None, extra=None):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy",
                         "default-src 'self'; img-src 'self' blob:; style-src 'unsafe-inline'; "
                         "script-src 'self'; frame-ancestors 'none'; form-action 'self'")
        for k, v in (extra or []):
            self.send_header(k, v)
        if length is not None:
            self.send_header("Content-Length", str(length))
        self.end_headers()

    def _send(self, code, body, ctype="text/html; charset=utf-8", extra=None):
        if isinstance(body, str):
            body = body.encode("utf-8")
        self._headers(code, ctype, len(body), extra)
        self.wfile.write(body)

    def _authed(self):
        c = http.cookies.SimpleCookie()
        try:
            c.load(self.headers.get("Cookie", ""))
        except http.cookies.CookieError:
            return False
        token = c.get(COOKIE)
        if not token:
            return False
        with _sessions_lock:
            return any(hmac.compare_digest(token.value, s) for s in _sessions)

    def _read_body(self, limit=4096):
        n = int(self.headers.get("Content-Length") or 0)
        if n < 0 or n > limit:
            raise ValueError("body too large")
        return self.rfile.read(n)

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path == "/healthz":
            return self._send(200, "ok", "text/plain")
        if not self._authed():
            if path == "/":
                return self._send(200, LOGIN_PAGE % "")
            return self._send(401, "Sign in first", "text/plain")
        if path == "/":
            return self._send(200, VIEW_PAGE)
        if path == "/app.js":
            return self._send(200, APP_JS, "application/javascript; charset=utf-8")
        if path == "/frame.jpg":
            with _frame_cond:
                _frame["wanted"] = time.time()
                _frame_cond.notify_all()
                if not _frame["data"]:
                    # The first picture after the iPhone starts can be slow.
                    _frame_cond.wait(timeout=30)
                elif time.time() - _frame["at"] > 5:
                    _frame_cond.wait(timeout=8)
                data = _frame["data"]
            if not data:
                return self._send(503, "No screen yet", "text/plain")
            return self._send(200, data, "image/jpeg")
        return self._send(404, "Not found", "text/plain")

    def do_POST(self):
        path = self.path.split("?", 1)[0]
        if path == "/login":
            return self._login()
        if not self._authed():
            return self._send(401, "Sign in first", "text/plain")
        if path == "/logout":
            c = http.cookies.SimpleCookie()
            c.load(self.headers.get("Cookie", ""))
            with _sessions_lock:
                _sessions.discard(c[COOKIE].value)
            return self._send(200, "{}", "application/json",
                              [("Set-Cookie", "%s=; Max-Age=0; Path=/; HttpOnly; Secure; SameSite=Strict" % COOKIE)])
        if self.headers.get("Content-Type", "").split(";")[0].strip() != "application/json":
            return self._send(415, "Send JSON", "text/plain")
        try:
            body = json.loads(self._read_body() or b"{}")
            args = self._command(path, body)
        except (ValueError, TypeError, KeyError):
            return self._send(400, "Bad request", "text/plain")
        if args is None:
            return self._send(404, "Not found", "text/plain")
        stdin = None
        if isinstance(args, tuple):
            args, stdin = args
        with _input_lock:
            code, _ = run(args, timeout=30, stdin=stdin)
        with _frame_cond:
            _frame["at"] = 0  # ask for a fresh screenshot
        return self._send(200 if code == 0 else 500, "{}", "application/json")

    def _command(self, path, body):
        if path == "/tap":
            w, h = screen_points()
            if not w:
                raise ValueError("no screen size")
            x, y = clamp01(body["x"]) * w, clamp01(body["y"]) * h
            return ["axe", "tap", "-x", "%.1f" % x, "-y", "%.1f" % y, "--udid", UDID]
        if path == "/swipe":
            w, h = screen_points()
            if not w:
                raise ValueError("no screen size")
            return ["axe", "swipe",
                    "--start-x", "%.1f" % (clamp01(body["x1"]) * w),
                    "--start-y", "%.1f" % (clamp01(body["y1"]) * h),
                    "--end-x", "%.1f" % (clamp01(body["x2"]) * w),
                    "--end-y", "%.1f" % (clamp01(body["y2"]) * h),
                    "--udid", UDID]
        if path == "/type":
            text = str(body["text"])[:500]
            if not text:
                raise ValueError("empty")
            return ["axe", "type", "--stdin", "--udid", UDID], text.encode("utf-8")
        if path == "/button":
            name = body.get("name")
            if name not in ("home", "lock", "side-button", "siri"):
                raise ValueError("unknown button")
            return ["axe", "button", name, "--udid", UDID]
        return None

    def _login(self):
        try:
            raw = self._read_body(limit=2048).decode("utf-8", "replace")
        except ValueError:
            return self._send(400, "Bad request", "text/plain")
        from urllib.parse import parse_qs
        given = (parse_qs(raw).get("password") or [""])[0].encode("utf-8")
        with _login_lock:
            ok = hmac.compare_digest(given, _PASSWORD_BYTES)
            if not ok:
                time.sleep(2)  # slows down anyone guessing
        if not ok:
            return self._send(403, LOGIN_PAGE % '<p class="e">Wrong password.</p>')
        token = secrets.token_urlsafe(32)
        with _sessions_lock:
            _sessions.add(token)
        self.send_response(303)
        self.send_header("Location", "/")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Set-Cookie", "%s=%s; Path=/; HttpOnly; Secure; SameSite=Strict" % (COOKIE, token))
        self.send_header("Content-Length", "0")
        self.end_headers()


def main():
    _frame["wanted"] = time.time()  # take the first picture right away
    threading.Thread(target=frame_loop, daemon=True).start()
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    srv.daemon_threads = True
    print("Live server listening on 127.0.0.1:%d" % PORT, flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
