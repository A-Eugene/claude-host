#!/usr/bin/env bash
# Checks what a browser needs to install the page: the manifest, the service
# worker and icons of the stated size are served without a login, the page opens
# with a query, and session data still needs a login. Checks too that a push is
# signed with the published key and goes out only when a session starts waiting.
set -uo pipefail
web="$(cd "$(dirname "$0")/../web" && pwd)"
tmp=$(mktemp -d); trap 'kill "$server" 2>/dev/null; rm -rf "$tmp"' EXIT
export CREW_WEB_PORT="${TEST_PORT:-3199}" CREW_WEB_CONFIG="$tmp/config" CREW_BIN=/bin/false
echo "test-password" | python3 "$web/server.py" set-password >/dev/null
python3 "$web/server.py" & server=$!
python3 - "http://127.0.0.1:$CREW_WEB_PORT" <<'PY'
import json, struct, sys, time, urllib.error, urllib.request
base = sys.argv[1]

def get(path):
    try:
        with urllib.request.urlopen(base + path) as r:
            return r.status, r.headers["Content-Type"], r.read()
    except urllib.error.HTTPError as e:
        return e.code, "", b""

for _ in range(50):
    try:
        get("/"); break
    except OSError:
        time.sleep(.1)

assert get("/?q=pensi")[0] == 200, "the page with a search query is not served"
status, ctype, body = get("/manifest.webmanifest")
assert (status, ctype) == (200, "application/manifest+json"), (status, ctype)
icons = json.loads(body)["icons"]
assert {"any", "maskable"} <= {i["purpose"] for i in icons}, "an icon purpose is missing"
for path, size in [*((i["src"], i["sizes"]) for i in icons), ("/apple-touch-icon.png", "180x180")]:
    status, ctype, body = get(path)
    assert (status, ctype) == (200, "image/png"), (path, status, ctype)
    assert "%dx%d" % struct.unpack(">II", body[16:24]) == size, f"{path} is not {size}"
assert get("/sw.js")[1].startswith("text/javascript"), "the service worker has the wrong type"
assert get("/api/state")[0] == 401, "session data is served without a login"
assert get("/push-key.pem")[0] == 404, "the push key is served"
assert get("/server.py")[0] == 404, "a file outside the page list is served"
PY
[ $? = 0 ] || exit 1
cd "$web" && python3 - "$tmp" <<'PY'
import base64, subprocess, sys
from pathlib import Path
import push, server

def scan(**states):
    return {"sessions": [{"session": k, "state": v} for k, v in states.items()]}

assert server.newly_waiting(scan(a="working"), scan(a="dialog")) == {"a"}, "a new prompt sends no push"
assert server.newly_waiting(scan(a="dialog"), scan(a="dialog")) == set(), "one prompt sends a push on every scan"
assert server.newly_waiting(None, scan(a="dialog")) == set(), "a server restart sends a push"

def decode(text):
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))

def der_integer(raw):
    body = raw.lstrip(b"\0")
    body = b"\0" + body if body[0] > 127 else body
    return bytes([2, len(body)]) + body

tmp = Path(sys.argv[1]); key = tmp / "config" / "push-key.pem"
assert key.stat().st_mode & 0o777 == 0o600, "the push key is readable by others"
# The DER length of a signature varies, so one signature could pass by luck.
for _ in range(20):
    signing_input, _, signature = push.signed_token("https://push.example.com/abc", key).rpartition(".")
    raw = decode(signature)
    assert len(raw) == 64, len(raw)
    pair = der_integer(raw[:32]) + der_integer(raw[32:])
    (tmp / "sig").write_bytes(bytes([0x30, len(pair)]) + pair)
    (tmp / "pub").write_bytes(bytes.fromhex("3059301306072a8648ce3d020106082a8648ce3d030107034200") + decode(push.public_key(key)))
    subprocess.run(["openssl", "dgst", "-sha256", "-verify", tmp / "pub", "-keyform", "DER", "-signature", tmp / "sig"],
                   input=signing_input.encode(), check=True, capture_output=True)
print("ok: web app")
PY
