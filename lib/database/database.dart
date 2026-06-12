import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

part 'database.g.dart';

class Documents extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get path => text()();
  IntColumn get createdAt => integer()();
  TextColumn get language => text().nullable()();
  IntColumn get pageCount => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class Pages extends Table {
  TextColumn get id => text()();
  TextColumn get documentId => text().references(Documents, #id, onDelete: KeyAction.cascade)();
  IntColumn get pageNumber => integer()();
  TextColumn get content => text()();
  RealColumn get confidence => real().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class Chunks extends Table {
  TextColumn get id => text()();
  TextColumn get documentId => text().references(Documents, #id, onDelete: KeyAction.cascade)();
  IntColumn get pageNumber => integer()();
  TextColumn get chunkText => text()();

  @override
  Set<Column> get primaryKey => {id};
}

class Citations extends Table {
  TextColumn get id => text()();
  TextColumn get chunkId => text().references(Chunks, #id, onDelete: KeyAction.cascade)();
  IntColumn get pageNumber => integer()();
  TextColumn get bbox => text()(); // Stores JSON array: [x1, y1, x2, y2]

  @override
  Set<Column> get primaryKey => {id};
}

class ChatHistory extends Table {
  TextColumn get id => text()();
  TextColumn get documentId => text().references(Documents, #id, onDelete: KeyAction.cascade)();
  TextColumn get question => text()();
  TextColumn get answer => text()();
  IntColumn get timestamp => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class ChunkEmbeddings extends Table {
  TextColumn get chunkId => text().references(Chunks, #id, onDelete: KeyAction.cascade)();
  TextColumn get embeddingJson => text()(); // Stores JSON array of 384-dimensional double

  @override
  Set<Column> get primaryKey => {chunkId};
}

@DriftDatabase(tables: [Documents, Pages, Chunks, Citations, ChatHistory, ChunkEmbeddings])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());
  AppDatabase.forTesting(QueryExecutor e) : super(e);

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      
      // Try to load sqlite_vec and create the virtual table for embeddings
      try {
        await customStatement('''
          CREATE VIRTUAL TABLE IF NOT EXISTS chunk_embeddings USING vec0(
            chunk_id TEXT PRIMARY KEY,
            embedding float[384]
          );
        ''');
      } catch (e) {
        // Handled: sqlite_vec extension might not be compiled or loaded on this environment yet
        print("Warning: Failed to create chunk_embeddings virtual table (sqlite_vec might not be loaded): $e");
      }

      // Create chunks_fts virtual table and triggers
      try {
        await _createFtsTableAndTriggers();
      } catch (e) {
        print("Warning: Failed to create FTS table and triggers: $e");
      }
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        // Create the fallback chunk_embeddings table if upgrading from version 1
        await m.createTable(chunkEmbeddings);
      }
      if (from < 3) {
        // Upgrade to version 3: Create FTS table and triggers, and populate existing chunks
        try {
          await _createFtsTableAndTriggers();
          await customStatement('''
            INSERT INTO chunks_fts (chunk_id, document_id, chunk_text)
            SELECT id, document_id, chunk_text FROM chunks;
          ''');
        } catch (e) {
          print("Warning: Failed to create/populate FTS table in upgrade: $e");
        }
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON;');
    },
  );

  Future<void> _createFtsTableAndTriggers() async {
    await customStatement('''
      CREATE VIRTUAL TABLE IF NOT EXISTS chunks_fts USING fts5(
        chunk_id UNINDEXED,
        document_id UNINDEXED,
        chunk_text,
        tokenize="unicode61"
      );
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS chunks_after_insert
      AFTER INSERT ON chunks
      BEGIN
        INSERT INTO chunks_fts(chunk_id, document_id, chunk_text)
        VALUES (new.id, new.document_id, new.chunk_text);
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS chunks_after_delete
      AFTER DELETE ON chunks
      BEGIN
        DELETE FROM chunks_fts WHERE chunk_id = old.id;
      END;
    ''');
  }
  
  // Basic CRUD helper methods for Document management
  Future<List<Document>> getAllDocuments() => select(documents).get();
  Future<int> insertDocument(DocumentsCompanion doc) => into(documents).insert(doc);
  Future<int> deleteDocument(String id) => (delete(documents)..where((t) => t.id.equals(id))).go();
  Future<void> clearDocumentContent(String docId) async {
    await transaction(() async {
      await (delete(pages)..where((t) => t.documentId.equals(docId))).go();
      await (delete(chunks)..where((t) => t.documentId.equals(docId))).go();
    });
  }
  Future<bool> renameDocument(String id, String newTitle) async {
    final updated = await (update(documents)..where((t) => t.id.equals(id)))
        .write(DocumentsCompanion(title: Value(newTitle)));
    return updated > 0;
  }
  
  // Page CRUD helpers
  Future<List<Page>> getPagesForDocument(String docId) => 
      (select(pages)..where((t) => t.documentId.equals(docId))).get();
  Future<void> insertPages(List<PagesCompanion> pageList) async {
    await batch((b) => b.insertAll(pages, pageList));
  }
  
  // Chunk CRUD helpers
  Future<List<Chunk>> getChunksForDocument(String docId) => 
      (select(chunks)..where((t) => t.documentId.equals(docId))).get();
  Future<void> insertChunks(List<ChunksCompanion> chunkList) async {
    await batch((b) => b.insertAll(chunks, chunkList));
  }

  // Fallback Embeddings CRUD helpers
  Future<List<ChunkEmbedding>> getEmbeddingsForDocument(String docId) {
    final query = select(chunkEmbeddings).join([
      innerJoin(chunks, chunks.id.equalsExp(chunkEmbeddings.chunkId)),
    ])..where(chunks.documentId.equals(docId));
    
    return query.map((row) => row.readTable(chunkEmbeddings)).get();
  }
  Future<void> insertChunkEmbeddings(List<ChunkEmbeddingsCompanion> embeddingList) async {
    await batch((b) => b.insertAll(chunkEmbeddings, embeddingList));
  }

  // Citations CRUD helpers
  Future<List<Citation>> getCitationsForChunk(String chunkId) =>
      (select(citations)..where((t) => t.chunkId.equals(chunkId))).get();
  Future<void> insertCitations(List<CitationsCompanion> citationList) async {
    await batch((b) => b.insertAll(citations, citationList));
  }

  /// Performs full-text search on chunks_fts for a specific document and query.
  /// Returns a list of FtsSearchResult sorted by BM25 rank.
  Future<List<FtsSearchResult>> searchFts(String docId, String sanitizedQuery, {int limit = 20}) async {
    try {
      final rows = await customSelect(
        'SELECT chunk_id, bm25(chunks_fts) as rank FROM chunks_fts WHERE document_id = ? AND chunks_fts MATCH ? ORDER BY rank LIMIT ?;',
        variables: [
          Variable.withString(docId),
          Variable.withString(sanitizedQuery),
          Variable.withInt(limit),
        ],
      ).get();
      
      return rows.map((row) {
        return FtsSearchResult(
          chunkId: row.read<String>('chunk_id'),
          rank: row.read<double>('rank'),
        );
      }).toList();
    } catch (e) {
      print("Warning: FTS search failed: $e");
      return [];
    }
  }

  /// Batch retrieves Chunks by their chunk IDs.
  Future<List<Chunk>> getChunksByIds(List<String> chunkIds) {
    if (chunkIds.isEmpty) return Future.value([]);
    return (select(chunks)..where((t) => t.id.isIn(chunkIds))).get();
  }
}

class FtsSearchResult {
  final String chunkId;
  final double rank;

  FtsSearchResult({required this.chunkId, required this.rank});
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'docmind', 'docmind.db'));
    
    // Ensure parent directory exists
    if (!await file.parent.exists()) {
      await file.parent.create(recursive: true);
    }
    
    return NativeDatabase.createInBackground(file);
  });
}
