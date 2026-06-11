-- Documents Table
CREATE TABLE IF NOT EXISTS documents (
    id TEXT PRIMARY KEY NOT NULL,
    title TEXT NOT NULL,
    path TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    language TEXT,
    page_count INTEGER NOT NULL
);

-- Pages Table
CREATE TABLE IF NOT EXISTS pages (
    id TEXT PRIMARY KEY NOT NULL,
    document_id TEXT NOT NULL,
    page_number INTEGER NOT NULL,
    content TEXT NOT NULL,
    confidence REAL, -- OCR confidence if scanned
    FOREIGN KEY(document_id) REFERENCES documents(id) ON DELETE CASCADE
);

-- Chunks Table
CREATE TABLE IF NOT EXISTS chunks (
    id TEXT PRIMARY KEY NOT NULL,
    document_id TEXT NOT NULL,
    page_number INTEGER NOT NULL,
    chunk_text TEXT NOT NULL,
    FOREIGN KEY(document_id) REFERENCES documents(id) ON DELETE CASCADE
);

-- Citations Table (Stores bounding box coordinates)
CREATE TABLE IF NOT EXISTS citations (
    id TEXT PRIMARY KEY NOT NULL,
    chunk_id TEXT NOT NULL,
    page_number INTEGER NOT NULL,
    bbox TEXT NOT NULL, -- JSON array of bbox coordinates: [x1, y1, x2, y2]
    FOREIGN KEY(chunk_id) REFERENCES chunks(id) ON DELETE CASCADE
);

-- Chat History Table
CREATE TABLE IF NOT EXISTS chat_history (
    id TEXT PRIMARY KEY NOT NULL,
    document_id TEXT NOT NULL,
    question TEXT NOT NULL,
    answer TEXT NOT NULL,
    timestamp INTEGER NOT NULL,
    FOREIGN KEY(document_id) REFERENCES documents(id) ON DELETE CASCADE
);

-- sqlite_vec virtual table (needs sqlite_vec loaded)
-- Note: sqlite_vec virtual tables are typically created with vec0 module.
-- CREATE VIRTUAL TABLE IF NOT EXISTS chunk_embeddings USING vec0(
--     chunk_id TEXT PRIMARY KEY,
--     embedding float[384]
-- );
