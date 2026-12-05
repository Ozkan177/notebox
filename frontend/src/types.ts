// Shapes from the API contract in CLAUDE.md (camelCase).
export type NoteStatus = "pending" | "ready" | "failed";

export interface Note {
  id: string;
  title: string;
  course: string;
  ownerName: string;
  status: NoteStatus;
  sizeBytes: number;
  pageCount: number;
  preview: string;
  createdAt: string;
  processedAt: string | null;
}

export interface CreateNoteResponse {
  note: Note;
  upload: { url: string; fields: Record<string, string> };
}

export interface NewNote {
  title: string;
  course: string;
  filename: string;
}
