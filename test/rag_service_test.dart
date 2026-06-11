import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:docmind/database/database.dart';
import 'package:docmind/services/onnx_embedding_service.dart';
import 'package:docmind/services/rag_service.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

void main() {
  late AppDatabase db;
  late OnnxEmbeddingService embeddingService;
  late RagService ragService;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    embeddingService = OnnxEmbeddingService();
    await embeddingService.loadModel('mock_path');

    ragService = RagService(database: db, embeddingService: embeddingService);
  });

  tearDown(() async {
    await db.close();
  });

  test('can import a predefined template and verify database parsing', () async {
    final doc = await ragService.importTemplate('smart_agreement');

    expect(doc.title, equals('Smart Contract Agreement.pdf'));
    expect(doc.pageCount, equals(2));

    final pages = await db.getPagesForDocument(doc.id);
    expect(pages.length, equals(2));
    expect(pages[0].content, contains('Service Level Agreement'));

    final chunks = await db.getChunksForDocument(doc.id);
    expect(chunks.isNotEmpty, isTrue);

    final embeddings = await db.getEmbeddingsForDocument(doc.id);
    expect(embeddings.length, equals(chunks.length));
  });

  test('can perform semantic vector search on imported document', () async {
    final doc = await ragService.importTemplate('setup_guide');

    // Run semantic search for "Kotlin bridge"
    final results = await ragService.searchChunks(doc.id, 'Kotlin method channel bridge');
    expect(results.isNotEmpty, isTrue);

    // The query 'Kotlin method channel bridge' should match the Kotlin bridge text on Page 2
    final bestResult = results.first;
    expect(bestResult.chunk.pageNumber, equals(2));
    expect(bestResult.chunk.chunkText, contains('Kotlin'));
  });

  test('can import custom PDF bytes using importCustomPdf', () async {
    // Generate a simple PDF in memory using Syncfusion
    final PdfDocument document = PdfDocument();
    document.pages.add().graphics.drawString(
      'This is page one text of custom uploaded document.',
      PdfStandardFont(PdfFontFamily.helvetica, 12),
    );
    document.pages.add().graphics.drawString(
      'This is page two text discussing Flutter architecture.',
      PdfStandardFont(PdfFontFamily.helvetica, 12),
    );
    final List<int> pdfBytes = document.saveSync();
    document.dispose();

    // Import the custom PDF
    final doc = await ragService.importCustomPdf(
      title: 'custom_doc.pdf',
      path: '/DocMind/documents/custom_doc.pdf',
      bytes: pdfBytes,
    );

    expect(doc.title, equals('custom_doc.pdf'));
    expect(doc.pageCount, equals(2));

    // Verify pages
    final pages = await db.getPagesForDocument(doc.id);
    expect(pages.length, equals(2));
    expect(pages[0].content, contains('page one text'));
    expect(pages[1].content, contains('Flutter architecture'));

    // Verify vector search matches
    final results = await ragService.searchChunks(doc.id, 'Flutter architecture');
    expect(results.isNotEmpty, isTrue);
    expect(results.first.chunk.pageNumber, equals(2));
  });
}
