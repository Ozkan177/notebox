import io
import json

import pytest
from pypdf import PdfWriter

import handler


def make_pdf(pages: int = 2) -> bytes:
    writer = PdfWriter()
    for _ in range(pages):
        writer.add_blank_page(width=200, height=200)
    buf = io.BytesIO()
    writer.write(buf)
    return buf.getvalue()


# Shared test vector agreed with the API side (backend/tests uses the same values).
TEST_KEY = "notebox-test-key"
TEST_TIMESTAMP = "1765000000"
TEST_BODY = b'{"noteId":"abc123","status":"ready","pageCount":12,"sizeBytes":123456,"preview":"Hello","error":null}'
TEST_SIGNATURE = "d52b3280db0c56cd9972c0deb3919cdd7e12d14db67b8dd244b6952aac7746ac"


def test_signature_matches_shared_vector():
    assert handler.sign(TEST_KEY, TEST_TIMESTAMP, TEST_BODY) == TEST_SIGNATURE


def test_body_serialisation_matches_shared_vector():
    body = handler.build_body("abc123", "ready", {"pageCount": 12, "sizeBytes": 123456, "preview": "Hello"})
    assert body == TEST_BODY


def test_failed_body_has_error_and_zero_metadata():
    payload = json.loads(handler.build_body("abc123", "failed", error="PdfReadError: bad"))
    assert payload == {
        "noteId": "abc123",
        "status": "failed",
        "pageCount": 0,
        "sizeBytes": 0,
        "preview": "",
        "error": "PdfReadError: bad",
    }


@pytest.mark.parametrize(
    "key,expected",
    [
        ("uploads/abc123.pdf", "abc123"),
        ("uploads/0f3c9a2b7d1e4c5f8a6b9c0d1e2f3a4b.pdf", "0f3c9a2b7d1e4c5f8a6b9c0d1e2f3a4b"),
        ("processed/abc123.json", None),
        ("uploads/../x.pdf", None),
        ("uploads/abc123.txt", None),
    ],
)
def test_note_id_from_key(key, expected):
    assert handler.note_id_from_key(key) == expected


def test_extract_metadata_counts_pages_and_size():
    pdf = make_pdf(pages=3)
    meta = handler.extract_metadata(pdf)
    assert meta["pageCount"] == 3
    assert meta["sizeBytes"] == len(pdf)
    assert meta["preview"] == ""  # blank pages have no text


def test_extract_metadata_rejects_non_pdf():
    with pytest.raises(Exception):
        handler.extract_metadata(b"not a pdf")


class FakeS3:
    def __init__(self, objects):
        self.objects = objects
        self.put = {}

    def get_object(self, Bucket, Key):
        return {"Body": io.BytesIO(self.objects[Key])}

    def put_object(self, Bucket, Key, Body, ContentType):
        self.put[Key] = Body


def test_handler_writes_result_and_signs_exact_bytes(monkeypatch):
    pdf = make_pdf(pages=2)
    fake_s3 = FakeS3({"uploads/note42.pdf": pdf})
    sent = {}

    def fake_urlopen(request, timeout):
        sent["body"] = request.data
        sent["headers"] = dict(request.header_items())

        class Response:
            status = 200

            def __enter__(self):
                return self

            def __exit__(self, *exc):
                return False

        return Response()

    monkeypatch.setattr(handler, "s3", lambda: fake_s3)
    monkeypatch.setattr(handler, "get_callback_key", lambda: TEST_KEY)
    monkeypatch.setattr(handler.urllib.request, "urlopen", fake_urlopen)

    event = {"Records": [{"s3": {"bucket": {"name": "b"}, "object": {"key": "uploads/note42.pdf"}}}]}
    result = handler.lambda_handler(event, None)

    assert result == {"results": [{"noteId": "note42", "callbackStatus": 200}]}
    written = fake_s3.put["processed/note42.json"]
    assert written == sent["body"]  # the stored JSON and the signed body are the same bytes
    payload = json.loads(written)
    assert payload["status"] == "ready" and payload["pageCount"] == 2 and payload["sizeBytes"] == len(pdf)
    headers = {k.lower(): v for k, v in sent["headers"].items()}
    assert headers["x-signature"] == handler.sign(TEST_KEY, headers["x-timestamp"], sent["body"])


def test_handler_reports_failed_for_corrupt_pdf(monkeypatch):
    fake_s3 = FakeS3({"uploads/bad1.pdf": b"%PDF-1.4 broken"})
    bodies = []
    monkeypatch.setattr(handler, "s3", lambda: fake_s3)
    monkeypatch.setattr(handler, "send_callback", lambda body: bodies.append(body) or 200)

    event = {"Records": [{"s3": {"bucket": {"name": "b"}, "object": {"key": "uploads/bad1.pdf"}}}]}
    handler.lambda_handler(event, None)

    payload = json.loads(bodies[0])
    assert payload["status"] == "failed" and payload["error"]


def test_callback_key_is_stripped_and_cached(monkeypatch):
    calls = []

    class FakeSecrets:
        def get_secret_value(self, SecretId):
            calls.append(SecretId)
            return {"SecretString": "  abc\n"}

    monkeypatch.setattr(handler, "_callback_key", None)
    monkeypatch.setattr(handler, "secrets", lambda: FakeSecrets())
    assert handler.get_callback_key() == "abc"
    assert handler.get_callback_key() == "abc"
    assert calls == ["notebox/callback-key"]


def _http_error(code):
    return handler.urllib.error.HTTPError("https://api.example.test", code, "error", {}, io.BytesIO(b""))


def test_callback_reloads_key_once_after_401(monkeypatch):
    keys = iter(["old-key", "new-key"])
    used = []

    def fake_get_key(refresh=False):
        return next(keys)

    def fake_post(url, key, body):
        used.append(key)
        if key == "old-key":
            raise _http_error(401)
        return 200

    monkeypatch.setattr(handler, "get_callback_key", fake_get_key)
    monkeypatch.setattr(handler, "_post_signed", fake_post)
    assert handler.send_callback(b"{}") == 200
    assert used == ["old-key", "new-key"]


def test_callback_does_not_retry_other_errors(monkeypatch):
    calls = []

    def fake_post(url, key, body):
        calls.append(key)
        raise _http_error(500)

    monkeypatch.setattr(handler, "get_callback_key", lambda refresh=False: "k")
    monkeypatch.setattr(handler, "_post_signed", fake_post)
    with pytest.raises(handler.urllib.error.HTTPError):
        handler.send_callback(b"{}")
    assert calls == ["k"]


def test_refresh_bypasses_cache(monkeypatch):
    values = iter(["first", "second"])

    class FakeSecrets:
        def get_secret_value(self, SecretId):
            return {"SecretString": next(values)}

    monkeypatch.setattr(handler, "_callback_key", None)
    monkeypatch.setattr(handler, "secrets", lambda: FakeSecrets())
    assert handler.get_callback_key() == "first"
    assert handler.get_callback_key() == "first"
    assert handler.get_callback_key(refresh=True) == "second"
