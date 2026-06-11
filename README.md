# DocMind v1: Android-only, Offline-First, Production-Oriented RAG

DocMind is a production-grade, fully offline document search and chat application designed specifically for Android. It processes, indexes, and retrieves information from local PDF documents entirely on-device, leveraging local embeddings and lightweight Large Language Models (LLMs).

---

## Final Architecture

```mermaid
graph TD
    classDef layer fill:#1E1E24,stroke:#3B82F6,stroke-width:2px,color:#fff;
    classDef component fill:#2D3142,stroke:#4E5460,stroke-width:1px,color:#E2E8F0;

    App["FLUTTER APP"] --> DocLayer["DOCUMENT LAYER"]
    
    subgraph DocLayer ["Document Layer"]
        PDFUpload["PDF Upload"]
        FileMgmt["File Management"]
        MetaMgmt["Metadata Management"]
    end

    DocLayer --> IngestPipe["INGESTION PIPELINE"]

    subgraph IngestPipe ["Ingestion Pipeline"]
        PyMuPDF["Digital PDF: PyMuPDF"]
        Tesseract["Scanned PDF: Tesseract OCR"]
        OpenDataLoader["Complex PDF (Phase 2): OpenDataLoader"]
    end

    IngestPipe --> DocNorm["DOCUMENT NORMALIZATION"]

    subgraph DocNorm ["Document Normalization"]
        PageMap["Page Number Mapping"]
        HeadDetect["Heading Detection"]
        ParaDetect["Paragraph Detection"]
        TableDetect["Table Detection"]
        CitMap["Citation Mapping"]
    end

    DocNorm --> ChunkEngine["CHUNKING ENGINE"]

    subgraph ChunkEngine ["Chunking Engine"]
        Semantic["Semantic Chunking"]
        Section["Section-aware Chunking"]
        Overlap["Overlap Management"]
    end

    ChunkEngine --> EmbedGen["EMBEDDING GENERATION"]

    subgraph EmbedGen ["Embedding Generation"]
        E5["multilingual-e5-small"]
        ONNX["ONNX Runtime Mobile"]
    end

    EmbedGen --> LocalDB["LOCAL DATABASE"]

    subgraph LocalDB ["Local Database"]
        SQLite["SQLite / sqlite_vec"]
        FTS5["FTS5 Full-Text Search"]
    end

    LocalDB --> RetEngine["RETRIEVAL ENGINE"]

    subgraph RetEngine ["Retrieval Engine"]
        Vector["Vector Search"]
        BM25["BM25 Search"]
        Hybrid["Hybrid Search (Vector + BM25)"]
    end

    RetEngine --> LocalLLM["LOCAL LLM"]

    subgraph LocalLLM ["Local LLM"]
        LlamaCpp["llama.cpp"]
        Qwen15["Qwen2.5-1.5B (Q4)"]
        Qwen3["Qwen2.5-3B (Q4)"]
    end

    LocalLLM --> AnsEngine["ANSWER ENGINE"]

    subgraph AnsEngine ["Answer Engine"]
        Grounded["Grounded Responses"]
        Citation["Citation Generation"]
        Hallucination["Hallucination Prevention"]
    end
```

---

## Technology Stack

| Layer | Technologies |
| :--- | :--- |
| **Frontend** | Flutter, Riverpod, GoRouter |
| **Database** | SQLite, `sqlite_vec` (vector search), `FTS5` (full-text search), Drift ORM |
| **AI Runtime** | `llama.cpp` (via JNI/Android NDK), ONNX Runtime Mobile |
| **Embedding Model** | `multilingual-e5-small` |
| **Local LLM** | Qwen2.5-1.5B Q4, Qwen2.5-3B Q4 |
| **OCR** | Tesseract OCR |
| **PDF Parsing** | **Phase 1**: PyMuPDF<br>**Phase 2**: OpenDataLoader |
| **Android Bridge** | Kotlin, Method Channels, Chaquopy |

---

## Storage Architecture

All models, configuration assets, and data files are stored within the app's sandboxed Android storage directory:

```
/docmind/
│
├── documents/          # Original uploaded PDFs
│   ├── book.pdf
│   ├── contract.pdf
│   └── invoice.pdf
│
├── parsed/             # Extracted and normalized page text structures
│   ├── book.json
│   └── contract.json
│
├── models/             # GGUF LLMs and ONNX Embedding models
│   ├── qwen-1.5b.gguf
│   ├── qwen-3b.gguf
│   └── embedding.onnx
│
└── cache/              # Transient parsing cache and OCR temporary files
```

---

## Database Schema

```sql
-- Documents metadata table
CREATE TABLE documents (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    path TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    language TEXT,
    page_count INTEGER NOT NULL
);

-- Full text content per page
CREATE TABLE pages (
    id TEXT PRIMARY KEY,
    document_id TEXT NOT NULL,
    page_number INTEGER NOT NULL,
    content TEXT NOT NULL,
    FOREIGN KEY(document_id) REFERENCES documents(id) ON DELETE CASCADE
);

-- Parsed text chunks
CREATE TABLE chunks (
    id TEXT PRIMARY KEY,
    document_id TEXT NOT NULL,
    page_number INTEGER NOT NULL,
    chunk_text TEXT NOT NULL,
    FOREIGN KEY(document_id) REFERENCES documents(id) ON DELETE CASCADE
);

-- Vector table for semantic similarity (sqlite_vec)
CREATE VIRTUAL TABLE chunk_embeddings USING vec0(
    chunk_id TEXT PRIMARY KEY,
    embedding float[384] -- Dimension size for multilingual-e5-small
);

-- Citation boundary boxes for UI highlighting
CREATE TABLE citations (
    id TEXT PRIMARY KEY,
    chunk_id TEXT NOT NULL,
    page_number INTEGER NOT NULL,
    bbox_x1 REAL NOT NULL,
    bbox_y1 REAL NOT NULL,
    bbox_x2 REAL NOT NULL,
    bbox_y2 REAL NOT NULL,
    FOREIGN KEY(chunk_id) REFERENCES chunks(id) ON DELETE CASCADE
);

-- Local session chat history
CREATE TABLE chat_history (
    id TEXT PRIMARY KEY,
    document_id TEXT NOT NULL,
    question TEXT NOT NULL,
    answer TEXT NOT NULL,
    timestamp INTEGER NOT NULL,
    FOREIGN KEY(document_id) REFERENCES documents(id) ON DELETE CASCADE
);
```

---

## Pipelines & Flows

### Ingestion Pipeline

```mermaid
flowchart TD
    A[Upload PDF] --> B{Detect Type}
    B -- Digital PDF --> C1[Parse with PyMuPDF]
    B -- Scanned PDF --> C2[Render Page & OCR with Tesseract]
    B -- Complex PDF --> C3[Parse with OpenDataLoader]
    
    C1 --> D[Normalize Output JSON]
    C2 --> D
    C3 --> D
    
    D --> E[Semantic Chunking: 500-700 tokens, 100 overlap]
    E --> F[Generate Embeddings: ONNX Runtime Mobile]
    F --> G[(Store in SQLite + sqlite_vec)]
```

*   **Normalization Structure**:
    ```json
    {
      "page": 1,
      "heading": "...",
      "text": "..."
    }
    ```

### Query Pipeline

```mermaid
flowchart TD
    Q[User Question] --> EMB[Generate Query Embedding]
    EMB --> VS[Vector Search on sqlite_vec]
    EMB --> BM25[BM25 Search on FTS5]
    VS --> HYB[Hybrid Merge]
    BM25 --> HYB
    HYB --> TOP[Select Top K Chunks]
    TOP --> PROM[Build Grounded Prompt]
    PROM --> LLM[Inference via Local Qwen LLM]
    LLM --> ANS[Grounded Answer + Page Citations]
```

---

## Prompt Architecture

Strict instructions are passed to the local LLM to prevent hallucination:

```
You are DocMind.

Answer ONLY from the provided context.

If the answer does not exist in the documents, say:
"I could not find supporting information in the uploaded documents."

Always provide page citations.
Never use outside knowledge.
```

---

## RAM & Memory Management Strategy

Running AI workloads locally on mobile requires conservative, deterministic RAM scheduling to prevent Out-Of-Memory (OOM) failures:

### RAM Lifecycle
```
INGESTION PIPELINE:
[Idle] ➔ Load Parser/OCR ➔ [Execute Ingestion] ➔ Unload Parser/OCR ➔ Load Embedding ONNX ➔ [Embed & Index] ➔ Unload ONNX ➔ [Idle]
(Peak Usage: 400MB–600MB)

QUERY PIPELINE:
[Idle] ➔ Load Embedding ONNX ➔ [Generate Query Vector] ➔ Unload ONNX ➔ Load Qwen LLM ➔ [Generate Answer] ➔ Unload Qwen LLM ➔ [Idle]
(Peak Usage: 1GB–2GB)
```

### Device Tiering Strategy

| Device RAM | Target LLM Model | Context Length & Settings |
| :--- | :--- | :--- |
| **3GB RAM** | Qwen2.5-0.5B | Context: 1024 tokens |
| **4GB RAM** | Qwen2.5-1.5B | Context: 2048 tokens |
| **6GB+ RAM** | Qwen2.5-3B | Context: 4096 tokens |

---

## Development Roadmap

### Phase 1: MVP
*   Basic Flutter UI shell with state management
*   SQLite database schema + Drift configuration
*   Digital PDF extraction using PyMuPDF (via Android Method Channels)
*   Text chunking logic and ONNX Mobile Embeddings
*   Local vector search using `sqlite_vec`
*   Local LLM inference via `llama.cpp` using Qwen2.5-1.5B (Q4)
*   Standard UI chat interface with page citation rendering

### Phase 2: OCR & Multi-language Support
*   Integration of Tesseract OCR for scanned documents
*   OCR support for Indian languages (Hindi, Gujarati)

### Phase 3: Hybrid Search
*   Implementation of FTS5 BM25 search
*   Hybrid Retrieval with Reciprocal Rank Fusion (RRF) reranking

### Phase 4: Complex PDF Processing
*   Integration of OpenDataLoader for advanced tables extraction
*   Accurate structural mapping for double-column layouts, legal documents, and research papers

### Phase 5: Knowledge Engine
*   Knowledge graphs generation
*   Offline study aids (Flashcards, Timelines, Summaries)

### Phase 6: Performance Optimization
*   Background indexing (work manager integration)
*   Dynamic memory footprint tracking and automated Model Management
