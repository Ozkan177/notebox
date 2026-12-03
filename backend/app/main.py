import uuid
from datetime import datetime, timezone

from fastapi import Depends, FastAPI
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

from .auth import User, get_current_user
from .config import get_settings
from .store import NoteStore, get_store, iso

app = FastAPI(title="NoteBox API", version="0.1.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=get_settings().cors_origins,
    allow_methods=["GET", "POST", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type"],
    max_age=600,
)


class CreateNoteRequest(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    course: str = Field(min_length=1, max_length=100)
    filename: str = Field(min_length=5, max_length=255, pattern=r"(?i)\.pdf$")


def to_api(note: dict) -> dict:
    """Map a stored note to the contract's Note object (camelCase, fixed keys)."""
    return {
        "id": note["id"],
        "title": note["title"],
        "course": note["course"],
        "ownerName": note["ownerName"],
        "status": note["status"],
        "sizeBytes": note.get("sizeBytes", 0),
        "pageCount": note.get("pageCount", 0),
        "preview": note.get("preview", ""),
        "createdAt": iso(note["createdAt"]),
        "processedAt": iso(note.get("processedAt")),
    }


@app.get("/health")
def health() -> dict:
    return {"status": "ok"}


@app.get("/notes")
def list_notes(
    _user: User = Depends(get_current_user),
    store: NoteStore = Depends(get_store),
) -> dict:
    notes = sorted(store.list_notes(), key=lambda n: n["createdAt"], reverse=True)
    return {"notes": [to_api(n) for n in notes]}


@app.post("/notes", status_code=201)
def create_note(
    body: CreateNoteRequest,
    user: User = Depends(get_current_user),
    store: NoteStore = Depends(get_store),
) -> dict:
    note_id = uuid.uuid4().hex
    data = {
        "title": body.title.strip(),
        "course": body.course.strip(),
        "filename": body.filename,
        "ownerId": user.id,
        "ownerName": user.name,
        "status": "pending",
        "sizeBytes": 0,
        "pageCount": 0,
        "preview": "",
        "createdAt": datetime.now(timezone.utc),
        "processedAt": None,
    }
    note = store.create_note(note_id, data)
    # Presigned S3 POST (uploads/{noteId}.pdf) is added in stage 3.
    return {"note": to_api(note), "upload": {"url": "", "fields": {}}}
