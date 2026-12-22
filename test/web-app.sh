#!/usr/bin/env bash
# Checks what a browser needs to install the page: the manifest, the service
# worker and icons of the stated size are served without a login, the page opens
# with a query, and session data still needs a login.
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
assert get("/server.py")[0] == 404, "a file outside the page list is served"
print("ok: web app")
PY
