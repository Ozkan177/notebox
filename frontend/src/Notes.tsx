import { useCallback, useEffect, useRef, useState } from "react";
import type { Api } from "./api";
import type { Note } from "./types";
import { MAX_UPLOAD_BYTES } from "./config";
import { trackEvent } from "./analytics";

const POLL_MS = 3000;

export function Notes({ api }: { api: Api }) {
  const [notes, setNotes] = useState<Note[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  const refresh = useCallback(async () => {
    try {
      setNotes(await api.listNotes());
      setError(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    }
  }, [api]);

  useEffect(() => {
    void refresh();
  }, [refresh]);

  // Poll while any note is still being processed by the Lambda.
  const hasPending = notes?.some((n) => n.status === "pending") ?? false;
  useEffect(() => {
    if (!hasPending) return;
    const timer = setInterval(() => void refresh(), POLL_MS);
    return () => clearInterval(timer);
  }, [hasPending, refresh]);

  return (
    <>
      <UploadForm api={api} onCreated={refresh} />
      <section className="card">
        <div className="card-head">
          <h2>Notes</h2>
          <button className="link" onClick={() => void refresh()}>
            Refresh
          </button>
        </div>
        {error && <p className="error">Could not load notes: {error}</p>}
        {notes === null && !error && (
          <p className="muted">Loading notes… the API may need a few seconds to wake up.</p>
        )}
        {notes?.length === 0 && <p className="muted">No notes yet. Upload the first one.</p>}
        <ul className="notes">
          {notes?.map((note) => (
            <NoteRow key={note.id} api={api} note={note} />
          ))}
        </ul>
      </section>
    </>
  );
}

function NoteRow({ api, note }: { api: Api; note: Note }) {
  const [busy, setBusy] = useState(false);

  async function download() {
    setBusy(true);
    try {
      const url = await api.downloadUrl(note.id);
      trackEvent("download_note", { course: note.course });
      if (!window.open(url, "_blank", "noopener")) window.location.assign(url);
    } catch (err) {
      alertError(err);
    } finally {
      setBusy(false);
    }
  }

  return (
    <li className="note">
      <div className="note-main">
        <div className="note-title">
          {note.title} <StatusBadge status={note.status} />
        </div>
        <div className="note-meta">
          {note.course} · {note.ownerName} · {formatDate(note.createdAt)}
          {note.status === "ready" && (
            <>
              {" "}
              · {note.pageCount} pages · {formatSize(note.sizeBytes)}
            </>
          )}
        </div>
        {note.preview && <p className="preview">{note.preview}</p>}
      </div>
      <button onClick={() => void download()} disabled={busy || note.status !== "ready"}>
        {busy ? "…" : "Download"}
      </button>
    </li>
  );
}

function StatusBadge({ status }: { status: Note["status"] }) {
  const label = status === "pending" ? "processing" : status;
  return <span className={`pill ${status}`}>{label}</span>;
}

function UploadForm({ api, onCreated }: { api: Api; onCreated: () => Promise<void> }) {
  const [title, setTitle] = useState("");
  const [course, setCourse] = useState("");
  const [file, setFile] = useState<File | null>(null);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ kind: "ok" | "error" | "info"; text: string } | null>(null);
  const fileInput = useRef<HTMLInputElement>(null);

  function clearFile() {
    setFile(null);
    if (fileInput.current) fileInput.current.value = "";
  }

  function pickFile(f: File | null) {
    setMessage(null);
    if (f && !(f.type === "application/pdf" || f.name.toLowerCase().endsWith(".pdf"))) {
      setMessage({ kind: "error", text: "Only PDF files are accepted." });
      f = null;
    } else if (f && f.size > MAX_UPLOAD_BYTES) {
      setMessage({ kind: "error", text: `File is ${formatSize(f.size)}; the limit is 10 MB.` });
      f = null;
    }
    setFile(f);
    if (!f && fileInput.current) fileInput.current.value = "";
  }

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    if (!file) return;
    setBusy(true);
    setMessage(null);
    try {
      const { upload } = await api.createNote({ title: title.trim(), course: course.trim(), filename: file.name });
      if (!upload.url) {
        // Backend without presigned URLs yet: the note exists but the file is not stored.
        setMessage({ kind: "info", text: "Note created, but the API did not return an upload URL yet." });
      } else {
        await api.uploadFile(upload, file);
        trackEvent("upload_note", { course: course.trim(), size_kb: Math.round(file.size / 1024) });
        setMessage({ kind: "ok", text: "Uploaded. Processing usually takes a few seconds." });
      }
      setTitle("");
      setCourse("");
      clearFile();
      await onCreated();
    } catch (err) {
      setMessage({ kind: "error", text: err instanceof Error ? err.message : String(err) });
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className="card">
      <h2>Upload a note</h2>
      <form className="upload" onSubmit={(e) => void submit(e)}>
        <label>
          Title
          <input value={title} onChange={(e) => setTitle(e.target.value)} maxLength={200} required />
        </label>
        <label>
          Course
          <input
            value={course}
            onChange={(e) => setCourse(e.target.value)}
            maxLength={100}
            placeholder="e.g. CSE 415"
            required
          />
        </label>
        <label className="file">
          PDF (max 10 MB)
          <input
            ref={fileInput}
            type="file"
            accept="application/pdf,.pdf"
            onChange={(e) => pickFile(e.target.files?.[0] ?? null)}
            required
          />
        </label>
        <button className="primary" type="submit" disabled={busy || !file || !title.trim() || !course.trim()}>
          {busy ? "Uploading…" : "Upload"}
        </button>
      </form>
      {message && <p className={message.kind}>{message.text}</p>}
    </section>
  );
}

function formatSize(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${Math.round(bytes / 1024)} KB`;
  return `${(bytes / 1024 / 1024).toFixed(1)} MB`;
}

function formatDate(iso: string): string {
  return new Date(iso).toLocaleString(undefined, { dateStyle: "medium", timeStyle: "short" });
}

function alertError(err: unknown) {
  window.alert(err instanceof Error ? err.message : String(err));
}
