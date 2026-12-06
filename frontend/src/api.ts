import { config } from "./config";
import type { CreateNoteResponse, NewNote, Note } from "./types";

export interface Api {
  listNotes(): Promise<Note[]>;
  createNote(input: NewNote): Promise<CreateNoteResponse>;
  uploadFile(upload: CreateNoteResponse["upload"], file: File): Promise<void>;
  downloadUrl(noteId: string): Promise<string>;
}

export class ApiError extends Error {
  constructor(
    public status: number,
    message: string,
  ) {
    super(message);
  }
}

// ---------------------------------------------------------------------------
// Real API on Cloud Run (Bearer = Entra access token)
// ---------------------------------------------------------------------------
export function httpApi(getToken: () => Promise<string>): Api {
  async function call<T>(path: string, init: RequestInit = {}): Promise<T> {
    const token = await getToken();
    const res = await fetch(`${config.apiUrl}${path}`, {
      ...init,
      headers: {
        Authorization: `Bearer ${token}`,
        ...(init.body ? { "Content-Type": "application/json" } : {}),
      },
    });
    if (!res.ok) {
      const text = await res.text().catch(() => "");
      throw new ApiError(res.status, `${res.status} ${res.statusText} ${text}`.trim());
    }
    return (await res.json()) as T;
  }

  return {
    async listNotes() {
      return (await call<{ notes: Note[] }>("/notes")).notes;
    },
    createNote(input) {
      return call<CreateNoteResponse>("/notes", { method: "POST", body: JSON.stringify(input) });
    },
    async uploadFile(upload, file) {
      // Presigned POST: all policy fields first, the file last.
      const form = new FormData();
      for (const [key, value] of Object.entries(upload.fields)) form.append(key, value);
      form.append("file", file);
      const res = await fetch(upload.url, { method: "POST", body: form });
      if (!res.ok) throw new ApiError(res.status, `S3 upload failed (${res.status})`);
    },
    async downloadUrl(noteId) {
      return (await call<{ url: string }>(`/notes/${encodeURIComponent(noteId)}/download`)).url;
    },
  };
}

// ---------------------------------------------------------------------------
// In-memory mock with the same shapes; "processing" finishes after 3 seconds.
// ---------------------------------------------------------------------------
export function mockApi(): Api {
  const notes: Note[] = [
    {
      id: "demo-1",
      title: "Week 3 - Virtualization",
      course: "CSE 415",
      ownerName: "Demo User",
      status: "ready",
      sizeBytes: 482_113,
      pageCount: 18,
      preview: "Virtualization lets one physical machine run several isolated virtual machines...",
      createdAt: new Date(Date.now() - 86_400_000).toISOString(),
      processedAt: new Date(Date.now() - 86_390_000).toISOString(),
    },
  ];
  const files = new Map<string, File>();

  return {
    async listNotes() {
      return [...notes].sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    },
    async createNote(input) {
      const note: Note = {
        id: crypto.randomUUID().replace(/-/g, ""),
        title: input.title,
        course: input.course,
        ownerName: "Demo User",
        status: "pending",
        sizeBytes: 0,
        pageCount: 0,
        preview: "",
        createdAt: new Date().toISOString(),
        processedAt: null,
      };
      notes.push(note);
      return { note, upload: { url: `mock://uploads/${note.id}.pdf`, fields: { key: `uploads/${note.id}.pdf` } } };
    },
    async uploadFile(upload, file) {
      const id = upload.url.split("/").pop()!.replace(/\.pdf$/, "");
      files.set(id, file);
      setTimeout(() => {
        const note = notes.find((n) => n.id === id);
        if (!note) return;
        note.status = "ready";
        note.sizeBytes = file.size;
        note.pageCount = Math.max(1, Math.round(file.size / 60_000));
        note.preview = `(mock) Text preview of ${file.name}`;
        note.processedAt = new Date().toISOString();
      }, 3000);
    },
    async downloadUrl(noteId) {
      const file = files.get(noteId);
      return file ? URL.createObjectURL(file) : "about:blank";
    },
  };
}
