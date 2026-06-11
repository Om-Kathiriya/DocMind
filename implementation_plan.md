# DocMind

> **Android-only, offline-first document intelligence app** — chat with your PDFs, scanned documents, and images using a fully local AI pipeline. No cloud. No subscriptions. No data leaving your device.

---

## Table of Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Tech Stack](#tech-stack)
- [Implementation Phases](#implementation-phases)
  - [Phase 0 — Foundation & Research](#phase-0--foundation--research-week-1-2)
  - [Phase 1 — Core RAG MVP](#phase-1--core-rag-mvp-week-3-5)
  - [Phase 2 — OCR & Scanned Documents](#phase-2--ocr--scanned-documents-week-6-8)
  - [Phase 3 — Production Retrieval Engine](#phase-3--production-retrieval-engine-week-9-11)
  - [Phase 4 — NotebookLM-Level Parsing](#phase-4--notebooklm-level-parsing-week-12-16)
  - [Phase 5 — Advanced Intelligence Layer](#phase-5--advanced-intelligence-layer-week-17-22)
  - [Phase 6 — Performance & Scale](#phase-6--performance--scale-week-23-26)
- [Document Processing Pipeline](#document-processing-pipeline)
- [Supported Languages (OCR)](#supported-languages-ocr)

---

## Overview

DocMind is a local-first Android application that lets users upload PDFs and images, extract and index their content, and chat with them using an on-device LLM. It is designed to work entirely offline, with no API calls to external services.

Key goals:
- **Privacy-first** — all processing happens on-device
- **Multilingual** — OCR support for English, Hindi, and Gujarati
- **Smart retrieval** — hybrid vector + keyword search for accurate answers
- **NotebookLM-style features** — summaries, flashcards, legal analysis, and timelines

---

## Architecture

```
Flutter
│
├── Riverpod (state management)
├── GoRouter (navigation)
│
├── Document Manager
├── PDF Viewer
├── Chat UI
│
├── PyMuPDF           ← digital PDF text extraction
├── Tesseract         ← OCR for scanned PDFs & images
├── OpenDataLoader    ← complex document structure parsing
│
├── Chunking Engine
├── Embedding Engine
│   └── ONNX Runtime (multilingual-e5-small → 384-dim vectors)
│
├── sqlite_vec        ← vector similarity search
├── FTS5              ← BM25 keyword search
├── Hybrid Retrieval  ← merged & ranked results
│
├── llama.cpp
├── Qwen 1.5B / 3B    ← local LLM inference
│
├── Citation Engine
├── Knowledge Graph
├── Flashcards
├── Study Mode
└── Legal Mode
```

### Native Bridge

```
Flutter  →  Method Channels  →  Kotlin  →  Chaquopy  →  Python
```

---

## Tech Stack

| Layer | Technology |
|---|---|
| UI Framework | Flutter |
| State Management | Riverpod |
| Navigation | GoRouter |
| Database | Drift (SQLite) |
| PDF Parsing | PyMuPDF |
| OCR | Tesseract |
| Document Structure | OpenDataLoader |
| Embedding Model | multilingual-e5-small (ONNX) |
| Vector Search | sqlite_vec |
| Keyword Search | FTS5 (BM25) |
| LLM Runtime | llama.cpp |
| LLM Model | Qwen 0.5B / 1.5B / 3B (RAM-dependent) |
| Background Tasks | Android WorkManager |

---

## Implementation Phases

### Phase 0 — Foundation & Research

**Objective:** Validate that the core stack works on Android.

**Deliverables:**
- Flutter project setup with Riverpod, GoRouter, and Drift
- Method Channel bridge from Flutter → Kotlin
- AI runtime validation: llama.cpp + ONNX Runtime
- SQLite database with `documents`, `chunks`, and `chat_history` tables

**Success Criteria:**
- ✅ Flutter app runs on Android
- ✅ SQLite reads and writes correctly
- ✅ Qwen 1.5B loads via llama.cpp
- ✅ Embedding model loads via ONNX Runtime

---

### Phase 1 — Core RAG MVP

**Objective:** Upload a PDF and chat with it.

#### Modules

| Module | Details |
|---|---|
| PDF Management | Import, delete, rename, view PDFs. Stored at `/DocMind/documents` |
| Text Extraction | PyMuPDF for digital PDFs. Output: `{ "page": 1, "text": "..." }` stored as `parsed.json` |
| Chunking Engine | 500–700 tokens per chunk, 100-token overlap |
| Embeddings | multilingual-e5-small via ONNX Runtime → 384-dim vectors stored in SQLite |
| Vector Search | sqlite_vec — top 5 chunks retrieved per query |
| Local LLM | Qwen 1.5B via llama.cpp — answers strictly from retrieved context |
| Citations | Source page number and document name returned alongside every answer |

**Success Criteria:**
- ✅ User can upload a PDF
- ✅ User can ask a question
- ✅ User receives an answer with citations (e.g., *Source: Page 14*)

---

### Phase 2 — OCR & Scanned Documents

**Objective:** Support scanned PDFs and images.

#### OCR Pipeline

```
PDF / Image  →  Render Page  →  Tesseract  →  Text
```

- Confidence score stored per page: `{ "page": 2, "confidence": 87 }`
- Pages with confidence below 70% show a warning to the user

**Supported File Types:** `.jpg`, `.png`, `.jpeg`, scanned `.pdf`

**Success Criteria:**
- ✅ Scanned PDFs are indexed and searchable
- ✅ Images are indexed and searchable
- ✅ Low-confidence OCR pages are flagged

---

### Phase 3 — Production Retrieval Engine

**Objective:** Improve answer quality through hybrid retrieval.

#### Hybrid Search Pipeline

```
Question
  ↓
Vector Search  (semantic similarity)
  +
FTS5 BM25 Search  (keyword matching)
  ↓
Merged & Re-ranked Results
```

**Query Expansion example:**
> Input: `contract termination`
> Expanded: `termination`, `cancel`, `end agreement`

**Success Criteria:**
- ✅ Answer quality noticeably improves over vector-only search

---

### Phase 4 — NotebookLM-Level Parsing

**Objective:** Handle complex, structured PDFs accurately.

#### OpenDataLoader Integration

```
Flutter  →  Kotlin  →  Chaquopy  →  Python  →  OpenDataLoader
```

Extracts: headings, tables, lists, captions, reading order, and bounding box coordinates.

**Output format:**
```json
{
  "heading": "Introduction",
  "page": 1,
  "bbox": [120, 40, 560, 90]
}
```

**Supported Document Types:**
- Research papers
- Legal documents
- Financial reports
- Multi-column PDFs

**Note:** OCR runs *before* OpenDataLoader. For scanned PDFs:
```
PDF  →  OCR  →  OpenDataLoader (optional)  →  Chunking  →  Embeddings
```

**Success Criteria:**
- ✅ Complex, multi-column PDFs are answered correctly

---

### Phase 5 — Advanced Intelligence Layer

**Objective:** Become more than a PDF chatbot.

| Feature | Description |
|---|---|
| Knowledge Graph | Extracts people, places, organizations, dates, and concepts into an entity graph |
| Flashcard Generation | Auto-generates Q&A pairs from document content |
| Study Mode | Produces summaries, key points, and practice questions |
| Legal Mode | Extracts obligations, deadlines, clauses, and risks |
| Timeline Mode | Extracts events and dates and sequences them chronologically |

**Success Criteria:**
- ✅ NotebookLM-style productivity features are available in-app

---

### Phase 6 — Performance & Scale

**Objective:** Make DocMind production-ready on real Android devices.

#### Model Selection by RAM

| Device RAM | Model Used |
|---|---|
| < 4 GB | Qwen 0.5B |
| 4–6 GB | Qwen 1.5B |
| 6 GB+ | Qwen 3B |

#### Key Optimisations

- **Background processing** via Android WorkManager (OCR, embeddings, indexing)
- **Sequential memory management** — each pipeline stage unloads before the next loads
- **Incremental indexing** — only changed chunks are re-embedded on document update
- **Crash recovery** — OCR and indexing progress is persisted and auto-resumed

**Success Criteria:**
- ✅ App runs smoothly on low-RAM devices
- ✅ Background indexing does not block the UI
- ✅ Interrupted indexing resumes automatically after restart

---

## Document Processing Pipeline

**Digital PDFs:**
```
PDF  →  PyMuPDF  →  Chunking  →  Embeddings  →  sqlite_vec
```

**Scanned PDFs / Images:**
```
PDF / Image  →  OCR (Tesseract)  →  OpenDataLoader  →  Chunking  →  Embeddings  →  sqlite_vec
```

**Query Flow:**
```
User Question  →  Embedding  →  Hybrid Search  →  Top Chunks  →  Qwen LLM  →  Answer + Citation
```

---

## Supported Languages (OCR)

| Language | Tesseract Data File |
|---|---|
| English | `eng.traineddata` |
| Hindi | `hin.traineddata` |
| Gujarati | `guj.traineddata` |
