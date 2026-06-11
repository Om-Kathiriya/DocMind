import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:docmind/database/database.dart';


void main() {
  late AppDatabase db;

  setUp(() {
    // Open a database in memory for speed and isolation during unit testing
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('can insert and retrieve a document', () async {
    final docId = 'doc-123';
    final timestamp = DateTime.now().millisecondsSinceEpoch;

    // Insert document
    await db.insertDocument(DocumentsCompanion.insert(
      id: docId,
      title: 'Test Document',
      path: '/DocMind/documents/test.pdf',
      createdAt: timestamp,
      pageCount: 10,
    ));

    // Retrieve and verify
    final docs = await db.getAllDocuments();
    expect(docs.length, equals(1));
    expect(docs.first.id, equals(docId));
    expect(docs.first.title, equals('Test Document'));
    expect(docs.first.path, equals('/DocMind/documents/test.pdf'));
    expect(docs.first.pageCount, equals(10));
    expect(docs.first.createdAt, equals(timestamp));
  });

  test('can insert multiple chunks for a document and retrieve them', () async {
    final docId = 'doc-456';

    // Insert parent document (required due to foreign key constraints)
    await db.insertDocument(DocumentsCompanion.insert(
      id: docId,
      title: 'Doc to Chunk',
      path: '/DocMind/documents/doc_to_chunk.pdf',
      createdAt: DateTime.now().millisecondsSinceEpoch,
      pageCount: 2,
    ));

    // Insert chunks
    await db.insertChunks([
      ChunksCompanion.insert(
        id: 'chunk-1',
        documentId: docId,
        pageNumber: 1,
        chunkText: 'This is the first chunk of text from page 1.',
      ),
      ChunksCompanion.insert(
        id: 'chunk-2',
        documentId: docId,
        pageNumber: 2,
        chunkText: 'This is the second chunk of text from page 2.',
      ),
    ]);

    // Retrieve and verify chunks
    final retrievedChunks = await db.getChunksForDocument(docId);
    expect(retrievedChunks.length, equals(2));
    expect(retrievedChunks[0].id, equals('chunk-1'));
    expect(retrievedChunks[0].chunkText, contains('first chunk'));
    expect(retrievedChunks[1].id, equals('chunk-2'));
    expect(retrievedChunks[1].pageNumber, equals(2));
  });

  test('can insert and retrieve chunk embeddings', () async {
    final docId = 'doc-789';
    final chunkId = 'chunk-emb-1';

    await db.insertDocument(DocumentsCompanion.insert(
      id: docId,
      title: 'Doc with Embeddings',
      path: '/DocMind/documents/emb.pdf',
      createdAt: DateTime.now().millisecondsSinceEpoch,
      pageCount: 1,
    ));

    await db.insertChunks([
      ChunksCompanion.insert(
        id: chunkId,
        documentId: docId,
        pageNumber: 1,
        chunkText: 'Text to embed.',
      ),
    ]);

    await db.insertChunkEmbeddings([
      ChunkEmbeddingsCompanion.insert(
        chunkId: chunkId,
        embeddingJson: '[0.1, 0.2, 0.3]',
      ),
    ]);

    final retrievedEmbeddings = await db.getEmbeddingsForDocument(docId);
    expect(retrievedEmbeddings.length, equals(1));
    expect(retrievedEmbeddings.first.chunkId, equals(chunkId));
    expect(retrievedEmbeddings.first.embeddingJson, equals('[0.1, 0.2, 0.3]'));
  });

  test('FTS triggers and search: inserting chunks populates FTS virtual table', () async {
    final docId = 'doc-fts';

    await db.insertDocument(DocumentsCompanion.insert(
      id: docId,
      title: 'FTS Document',
      path: '/DocMind/documents/fts.pdf',
      createdAt: DateTime.now().millisecondsSinceEpoch,
      pageCount: 1,
    ));

    await db.insertChunks([
      ChunksCompanion.insert(
        id: 'chunk-fts-1',
        documentId: docId,
        pageNumber: 1,
        chunkText: 'This agreement constitutes a legal contract between the parties.',
      ),
      ChunksCompanion.insert(
        id: 'chunk-fts-2',
        documentId: docId,
        pageNumber: 1,
        chunkText: 'No other details about performance are available.',
      ),
    ]);

    // Test exact match query on FTS table
    final results = await db.searchFts(docId, 'agreement*');
    expect(results.length, equals(1));
    expect(results.first.chunkId, equals('chunk-fts-1'));

    // Test trigger on deletion: deleting document (which deletes chunks due to cascade) deletes FTS records
    await db.deleteDocument(docId);
    final resultsAfterDelete = await db.searchFts(docId, 'agreement*');
    expect(resultsAfterDelete, isEmpty);
  });

  test('can batch retrieve chunks by their IDs', () async {
    final docId = 'doc-batch';

    await db.insertDocument(DocumentsCompanion.insert(
      id: docId,
      title: 'Batch Document',
      path: '/DocMind/documents/batch.pdf',
      createdAt: DateTime.now().millisecondsSinceEpoch,
      pageCount: 1,
    ));

    await db.insertChunks([
      ChunksCompanion.insert(
        id: 'b-chunk-1',
        documentId: docId,
        pageNumber: 1,
        chunkText: 'First batch chunk.',
      ),
      ChunksCompanion.insert(
        id: 'b-chunk-2',
        documentId: docId,
        pageNumber: 1,
        chunkText: 'Second batch chunk.',
      ),
      ChunksCompanion.insert(
        id: 'b-chunk-3',
        documentId: docId,
        pageNumber: 1,
        chunkText: 'Third batch chunk.',
      ),
    ]);

    final chunks = await db.getChunksByIds(['b-chunk-1', 'b-chunk-3']);
    expect(chunks.length, equals(2));
    final ids = chunks.map((c) => c.id).toList();
    expect(ids, contains('b-chunk-1'));
    expect(ids, contains('b-chunk-3'));
    expect(ids, isNot(contains('b-chunk-2')));
  });
}
