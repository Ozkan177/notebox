"""NoteBox PDF processor (AWS Lambda, S3 ObjectCreated trigger on uploads/*.pdf).

For each uploaded PDF: read page count, size and a short text preview, write
processed/{noteId}.json next to it, then notify the API on Google Cloud with an
HMAC-signed callback (POST /internal/processed, format in CLAUDE.md).
"""

import hashlib
import hmac
import io
import json
import logging
import os
import re
import time
import urllib.error
import urllib.parse
import urllib.request

import boto3
from pypdf import PdfReader

log = logging.getLogger()
log.setLevel(logging.INFO)

PREVIEW_CHARS = 300
UPLOAD_KEY = re.compile(r"^uploads/(?P<note_id>[A-Za-z0-9_-]{1,64})\.pdf$")

_s3 = None
_secrets = None
_callback_key: str | None = None


def s3():
    global _s3
    if _s3 is None:
        _s3 = boto3.client("s3")
    return _s3


def secrets():
    global _secrets
    if _secrets is None:
        _secrets = boto3.client("secretsmanager")
    return _secrets


def get_callback_key(refresh: bool = False) -> str:
    """Read the shared HMAC key from Secrets Manager once per container and cache it."""
    global _callback_key
    if _callback_key is None or refresh:
        value = secrets().get_secret_value(SecretId=os.environ["SECRET_ID"])["SecretString"]
        _callback_key = value.strip()  # a trailing newline must not change the signature
    return _callback_key


# ---------------------------------------------------------------------------
# Pure functions (unit tested)
# ---------------------------------------------------------------------------
def note_id_from_key(key: str) -> str | None:
    match = UPLOAD_KEY.match(key)
    return match.group("note_id") if match else None


def extract_metadata(pdf_bytes: bytes) -> dict:
    """Page count, size and the first PREVIEW_CHARS characters of the first page's text."""
    reader = PdfReader(io.BytesIO(pdf_bytes))
    text = ""
    if reader.pages:
        text = reader.pages[0].extract_text() or ""
    preview = " ".join(text.split())[:PREVIEW_CHARS]
    return {"pageCount": len(reader.pages), "sizeBytes": len(pdf_bytes), "preview": preview}


def build_body(note_id: str, status: str, meta: dict | None = None, error: str | None = None) -> bytes:
    """Serialise the callback body once; these exact bytes are signed and sent."""
    meta = meta or {}
    payload = {
        "noteId": note_id,
        "status": status,
        "pageCount": meta.get("pageCount", 0),
        "sizeBytes": meta.get("sizeBytes", 0),
        "preview": meta.get("preview", ""),
        "error": error,
    }
    return json.dumps(payload, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def sign(key: str, timestamp: str, body: bytes) -> str:
    return hmac.new(key.encode(), timestamp.encode() + b"." + body, hashlib.sha256).hexdigest()


# ---------------------------------------------------------------------------
# Side effects
# ---------------------------------------------------------------------------
def _post_signed(url: str, key: str, body: bytes) -> int:
    timestamp = str(int(time.time()))
    request = urllib.request.Request(
        url,
        data=body,
        method="POST",
        headers={
            "Content-Type": "application/json",
            "X-Timestamp": timestamp,
            "X-Signature": sign(key, timestamp, body),
        },
    )
    # Cloud Run may be cold (~8 s), so allow a generous timeout inside the 30 s Lambda limit.
    with urllib.request.urlopen(request, timeout=20) as response:
        return response.status


def send_callback(body: bytes) -> int:
    url = os.environ["API_URL"].rstrip("/") + "/internal/processed"
    try:
        return _post_signed(url, get_callback_key(), body)
    except urllib.error.HTTPError as exc:
        if exc.code != 401:
            raise
        # The key may have been rotated since this container cached it: reload it once and retry.
        log.warning("callback rejected with 401, reloading the callback key and retrying once")
        return _post_signed(url, get_callback_key(refresh=True), body)


def process_record(bucket: str, key: str) -> dict:
    note_id = note_id_from_key(key)
    if note_id is None:
        log.warning("ignoring unexpected key %s", key)
        return {"key": key, "skipped": True}

    try:
        pdf_bytes = s3().get_object(Bucket=bucket, Key=key)["Body"].read()
        meta = extract_metadata(pdf_bytes)
        body = build_body(note_id, "ready", meta)
    except Exception as exc:  # corrupt or encrypted PDF: report failure instead of retrying forever
        log.exception("processing failed for %s", key)
        body = build_body(note_id, "failed", error=f"{type(exc).__name__}: {exc}"[:300])

    s3().put_object(
        Bucket=bucket,
        Key=f"processed/{note_id}.json",
        Body=body,
        ContentType="application/json",
    )

    try:
        status = send_callback(body)
    except urllib.error.HTTPError as exc:
        log.error("callback for %s rejected: %s %s", note_id, exc.code, exc.read()[:500])
        raise
    log.info("note %s processed, callback status %s", note_id, status)
    return {"noteId": note_id, "callbackStatus": status}


def lambda_handler(event, _context):
    results = []
    for record in event.get("Records", []):
        bucket = record["s3"]["bucket"]["name"]
        key = urllib.parse.unquote_plus(record["s3"]["object"]["key"])
        results.append(process_record(bucket, key))
    return {"results": results}
