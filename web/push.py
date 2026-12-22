"""Web Push without a payload, signed with openssl (RFC 8030 and RFC 8292).

The message is empty, so the browser vendor's push service never sees a session
title. The service worker reads the state from this server when one arrives.
"""
import base64
import functools
import json
import subprocess
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Final
from urllib.parse import urlsplit

SIGNATURE_LIFETIME_S: Final[int] = 12 * 3600
KEEP_UNDELIVERED_S: Final[int] = 3600
# Push services want a contact address and Apple refuses a request without one.
CONTACT: Final[str] = "mailto:admin@example.com"


def send(endpoint: str, key_file: Path) -> int:
    """Send an empty push and return the push service's HTTP status."""
    request = urllib.request.Request(endpoint, data=b"", method="POST", headers={
        "TTL": str(KEEP_UNDELIVERED_S),
        "Urgency": "high",
        "Authorization": f"vapid t={signed_token(endpoint, key_file)}, k={public_key(key_file)}",
    })
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            return response.status
    except urllib.error.HTTPError as error:
        return error.code


def signed_token(endpoint: str, key_file: Path) -> str:
    url = urlsplit(endpoint)
    claims = {"aud": f"{url.scheme}://{url.netloc}", "exp": int(time.time()) + SIGNATURE_LIFETIME_S, "sub": CONTACT}
    signing_input = ".".join(base64url(json.dumps(part).encode()) for part in ({"typ": "JWT", "alg": "ES256"}, claims))
    der = openssl("dgst", "-sha256", "-sign", str(key_file), stdin=signing_input.encode())
    return f"{signing_input}.{base64url(raw_signature(der))}"


def raw_signature(der: bytes) -> bytes:
    """openssl writes two DER integers. A token needs them as 32 bytes each."""
    r_end = 4 + der[3]
    r, s = der[4:r_end], der[r_end + 2:]
    return b"".join(int.from_bytes(number, "big").to_bytes(32, "big") for number in (r, s))


@functools.cache
def public_key(key_file: Path) -> str:
    """The uncompressed P-256 point, which is the last 65 bytes of the DER form."""
    return base64url(openssl("pkey", "-in", str(key_file), "-pubout", "-outform", "DER")[-65:])


def new_private_key() -> str:
    return openssl("genpkey", "-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-256").decode()


def base64url(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode()


def openssl(*args: str, stdin: bytes = b"") -> bytes:
    return subprocess.run(["openssl", *args], input=stdin, capture_output=True, check=True).stdout
