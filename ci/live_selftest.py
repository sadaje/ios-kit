#!/usr/bin/env python3
"""Checks the live server end to end on the runner, before the link is shared.

It signs in with the LIVE_PASSWORD secret, fetches the screen, taps the sample
app's "Tap me" button through the server and checks that the counter went up.
It never prints the password or the session cookie.
"""
import http.client
import json
import os
import subprocess
import sys
import time
from urllib.parse import urlencode

PORT = int(os.environ.get("LIVE_PORT", "8080"))
UDID = os.environ.get("UDID", "")
PASSWORD = os.environ.get("LIVE_PASSWORD", "")


def request(method, path, body=None, headers=None):
    conn = http.client.HTTPConnection("127.0.0.1", PORT, timeout=40)
    try:
        conn.request(method, path, body=body, headers=headers or {})
        r = conn.getresponse()
        return r.status, r.getheader("Set-Cookie") or "", r.read()
    finally:
        conn.close()


def ui_tree():
    p = subprocess.run(["axe", "describe-ui", "--udid", UDID], capture_output=True, timeout=60)
    if p.returncode != 0:
        return None
    try:
        return json.loads(p.stdout)
    except ValueError:
        return None


def walk(node):
    if isinstance(node, list):
        for n in node:
            yield from walk(n)
    elif isinstance(node, dict):
        yield node
        yield from walk(node.get("children") or [])


def find(tree, ident, label_start):
    for n in walk(tree):
        if n.get("AXUniqueId") == ident or str(n.get("AXLabel") or "").startswith(label_start):
            return n
    return None


def main():
    if not PASSWORD or not UDID:
        print("Self-test skipped: password or simulator id missing.")
        return 1
    status, cookie, _ = request("POST", "/login", urlencode({"password": PASSWORD}),
                                {"Content-Type": "application/x-www-form-urlencoded"})
    token = cookie.split(";", 1)[0] if cookie.startswith("live_session=") else ""
    if status != 303 or not token:
        print("::warning::Self-test: signing in with the secret did not work (status %d)." % status)
        return 1
    auth = {"Cookie": token}
    print("Self-test: signing in with the secret works.")

    frame, status = b"", 0
    for attempt in range(6):  # up to about 3 minutes for a slow simulator
        status, _, frame = request("GET", "/frame.jpg", headers=auth)
        if status == 200 and frame.startswith(b"\xff\xd8"):
            break
        if attempt == 0:
            print("Self-test: no screen picture yet, waiting for the iPhone.")
        time.sleep(5)
    if status != 200 or not frame.startswith(b"\xff\xd8"):
        print("::warning::Self-test: no picture of the screen (status %d)." % status)
        return 1
    print("Self-test: the screen picture comes through (%d KB)." % (len(frame) // 1024))

    tree = ui_tree()
    root = next(walk(tree), None) if tree is not None else None
    button = find(tree, "tapButton", "Tap me") if tree is not None else None
    label = find(tree, "countLabel", "Taps:") if tree is not None else None
    if not root or not button or not label:
        print("::warning::Self-test: could not find the sample app's button, so the tap check was skipped.")
        return 1
    sw, sh = float(root["frame"]["width"]), float(root["frame"]["height"])
    bf = button["frame"]
    x = (float(bf["x"]) + float(bf["width"]) / 2) / sw
    y = (float(bf["y"]) + float(bf["height"]) / 2) / sh
    before = str(label.get("AXLabel") or label.get("AXValue") or "")

    status, _, _ = request("POST", "/tap", json.dumps({"x": x, "y": y}),
                           {"Content-Type": "application/json", **auth})
    after = before
    for _ in range(10):
        time.sleep(1)
        t = ui_tree()
        lab = find(t, "countLabel", "Taps:") if t is not None else None
        after = str((lab or {}).get("AXLabel") or (lab or {}).get("AXValue") or "")
        if after and after != before:
            break
    if status == 200 and after != before:
        print("Self-test: a tap sent through the web page reached the iPhone (%s, then %s)." % (before, after))
    else:
        print("::warning::Self-test: the tap did not change the counter (status %d, %s, then %s)."
              % (status, before, after))
        return 1

    request("POST", "/logout", b"", auth)
    print("Self-test passed.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:  # never stop the session because of the self-test
        print("::warning::Self-test could not finish: %s" % type(e).__name__)
        sys.exit(1)
