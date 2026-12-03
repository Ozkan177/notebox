import time
from types import SimpleNamespace

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi.testclient import TestClient

from app.auth import EntraTokenValidator, get_validator
from app.main import app
from app.store import get_store

TENANT_ID = "11111111-1111-1111-1111-111111111111"
CLIENT_ID = "22222222-2222-2222-2222-222222222222"
ISSUER = f"https://login.microsoftonline.com/{TENANT_ID}/v2.0"


class InMemoryNoteStore:
    def __init__(self):
        self.notes: dict[str, dict] = {}

    def list_notes(self):
        return [{**n, "id": i} for i, n in self.notes.items()]

    def create_note(self, note_id, data):
        self.notes[note_id] = dict(data)
        return {**data, "id": note_id}

    def get_note(self, note_id):
        n = self.notes.get(note_id)
        return {**n, "id": note_id} if n else None


class FakeJwkClient:
    """Stands in for PyJWKClient: always returns the test public key."""

    def __init__(self, public_key):
        self._key = SimpleNamespace(key=public_key)

    def get_signing_key_from_jwt(self, _token):
        return self._key


@pytest.fixture(scope="session")
def rsa_key():
    return rsa.generate_private_key(public_exponent=65537, key_size=2048)


@pytest.fixture(scope="session")
def other_rsa_key():
    return rsa.generate_private_key(public_exponent=65537, key_size=2048)


@pytest.fixture
def validator(rsa_key):
    return EntraTokenValidator(TENANT_ID, CLIENT_ID, jwk_client=FakeJwkClient(rsa_key.public_key()))


@pytest.fixture
def make_token(rsa_key):
    def _make(key=None, **overrides):
        now = int(time.time())
        claims = {
            "iss": ISSUER,
            "aud": CLIENT_ID,
            "iat": now,
            "nbf": now,
            "exp": now + 3600,
            "scp": "access_as_user",
            "oid": "user-oid-1",
            "name": "Test Student",
            "ver": "2.0",
        }
        claims.update(overrides)
        claims = {k: v for k, v in claims.items() if v is not None}
        return jwt.encode(claims, key or rsa_key, algorithm="RS256", headers={"kid": "test-kid"})

    return _make


@pytest.fixture
def store():
    return InMemoryNoteStore()


@pytest.fixture
def client(store, validator):
    app.dependency_overrides[get_store] = lambda: store
    app.dependency_overrides[get_validator] = lambda: validator
    yield TestClient(app)
    app.dependency_overrides.clear()


@pytest.fixture
def auth_headers(make_token):
    return {"Authorization": f"Bearer {make_token()}"}
