import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/services.dart';
import 'package:drift/drift.dart' as drift;
import 'package:docmind/database/database.dart';
import 'package:docmind/services/onnx_embedding_service.dart';
import 'package:docmind/services/chunking_engine.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_tesseract_ocr/flutter_tesseract_ocr.dart';
import 'package:pdfx/pdfx.dart' as px;

class SearchResult {
  final Chunk chunk;
  final double score;

  SearchResult({required this.chunk, required this.score});
}

class RagService {
  final AppDatabase database;
  final OnnxEmbeddingService embeddingService;
  static const _channel = MethodChannel('com.example.docmind/parser');

  RagService({
    required this.database,
    required this.embeddingService,
  });

  /// Map of predefined document templates representing realistic PDF imports.
  static final Map<String, Map<String, dynamic>> templates = {
    'setup_guide': {
      'title': 'DocMind RAG Setup Guide.pdf',
      'path': '/DocMind/documents/DocMind_RAG_Setup_Guide.pdf',
      'pages': [
        'This guide outlines the foundation checklist for DocMind. DocMind is an offline-first RAG Android suite designed to process PDF documents entirely on device using local AI components. The system combines sqlite_vec for semantic vector search and llama.cpp for local inference. It requires a local Qwen 1.5B LLM model and ONNX Runtime for generating embeddings.',
        'For the Android Method Channel implementation, DocMind uses a custom Kotlin bridge that forwards PDF files to Chaquopy. PyMuPDF is invoked inside the Python environment to parse PDF streams and extract raw page text, metadata, and tables, returning structured JSON pages.',
        'Device resource allocations are crucial. Devices with less than 4GB RAM will use Qwen 0.5B, while devices with 4GB to 6GB RAM load Qwen 1.5B, and 6GB+ RAM load Qwen 3B models. Background parsing tasks are scheduled via Android WorkManager to prevent UI stutter.'
      ]
    },
    'smart_agreement': {
      'title': 'Smart Contract Agreement.pdf',
      'path': '/DocMind/documents/Smart_Contract_Agreement.pdf',
      'pages': [
        'This Service Level Agreement ("SLA") defines the terms of agreement between the Provider and the Client. The Provider guarantees an uptime SLA of 99.9% for the deployment of local AI networks on client edge devices. In the event of a breach of service commitments, the Client is entitled to service credits of 5% of monthly fees.',
        'Agreement Termination: Either party may terminate this agreement with 30 days written notice. Obligations regarding intellectual property, confidentiality, and data protection shall survive the termination of this agreement. Data parsed locally must remain strictly on the host device.'
      ]
    },
    'model_specs': {
      'title': 'Local AI Model Specifications.pdf',
      'path': '/DocMind/documents/Local_AI_Model_Specifications.pdf',
      'pages': [
        'DocMind uses the multilingual-e5-small ONNX model for embeddings, generating 384-dimensional normalized vectors. The llama.cpp runner loads Qwen 1.5B GGUF models. Using a 4-bit quantization (Q4_K_M), the model size is roughly 980MB, requiring 1.6GB of runtime RAM on Android devices.',
        'Retrieval specs: The system retrieves the top 5 most similar chunks. Similarity is calculated using cosine similarity. Cosine similarity of 0.82 or higher indicates strong semantic relevance. FTS5 BM25 search acts as a secondary keyword search, with results combined using a reciprocal rank fusion algorithm.'
      ]
    }
  };

  /// Ensures that the physical PDF file exists on the disk for a given document.
  /// If it doesn't exist (e.g. templates, or deleted custom files), it dynamically reconstructs
  /// the PDF from the text content stored in the database.
  Future<File?> ensurePdfFileExists(Document doc) async {
    final file = File(doc.path);
    if (await file.exists()) {
      return file;
    }

    // Try to reconstruct the PDF from database content
    final pages = await database.getPagesForDocument(doc.id);
    if (pages.isEmpty) {
      return null;
    }

    try {
      final appDir = await getApplicationDocumentsDirectory();
      final documentsDir = Directory(p.join(appDir.path, 'docmind', 'documents'));
      if (!await documentsDir.exists()) {
        await documentsDir.create(recursive: true);
      }

      // Safe file name from document title
      final safeTitle = doc.title.replaceAll(RegExp(r'[^\w\s\.\-]'), '_');
      final targetPath = p.join(documentsDir.path, safeTitle);
      final targetFile = File(targetPath);

      if (await targetFile.exists()) {
        return targetFile;
      }

      // Generate the PDF file
      final PdfDocument pdfDoc = PdfDocument();
      final sortedPages = List<Page>.from(pages)..sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
      
      for (final page in sortedPages) {
        final PdfPage pdfPage = pdfDoc.pages.add();
        pdfPage.graphics.drawString(
          page.content,
          PdfStandardFont(PdfFontFamily.helvetica, 12),
          bounds: Rect.fromLTWH(
            20,
            20,
            pdfPage.getClientSize().width - 40,
            pdfPage.getClientSize().height - 40,
          ),
        );
      }

      final List<int> pdfBytes = await pdfDoc.save();
      pdfDoc.dispose();

      await targetFile.writeAsBytes(pdfBytes);

      // Update path in database for future direct access
      await (database.update(database.documents)..where((t) => t.id.equals(doc.id)))
          .write(DocumentsCompanion(path: drift.Value(targetPath)));

      return targetFile;
    } catch (e) {
      print("Error reconstructing PDF for ${doc.title}: $e");
      return null;
    }
  }

  /// Imports a template document, running the full chunking, embedding, and storage pipeline.
  Future<Document> importTemplate(String templateKey) async {
    final template = templates[templateKey];
    if (template == null) {
      throw ArgumentError("Unknown template key: $templateKey");
    }

    final String title = template['title'];
    final List<String> pages = List<String>.from(template['pages']);

    // Generate actual PDF file on disk for the template
    final appDir = await getApplicationDocumentsDirectory();
    final documentsDir = Directory(p.join(appDir.path, 'docmind', 'documents'));
    if (!await documentsDir.exists()) {
      await documentsDir.create(recursive: true);
    }
    final String targetPath = p.join(documentsDir.path, title);

    try {
      final PdfDocument pdfDoc = PdfDocument();
      for (final pageContent in pages) {
        final PdfPage pdfPage = pdfDoc.pages.add();
        pdfPage.graphics.drawString(
          pageContent,
          PdfStandardFont(PdfFontFamily.helvetica, 12),
          bounds: Rect.fromLTWH(
            20,
            20,
            pdfPage.getClientSize().width - 40,
            pdfPage.getClientSize().height - 40,
          ),
        );
      }
      final List<int> pdfBytes = await pdfDoc.save();
      pdfDoc.dispose();

      final File pdfFile = File(targetPath);
      await pdfFile.writeAsBytes(pdfBytes);
    } catch (e) {
      print("Warning: Failed to generate template PDF file on disk: $e");
    }

    final docId = 'doc-${DateTime.now().millisecondsSinceEpoch}';
    final timestamp = DateTime.now().millisecondsSinceEpoch;

    // 1. Insert Document record
    final docCompanion = DocumentsCompanion.insert(
      id: docId,
      title: title,
      path: targetPath,
      createdAt: timestamp,
      pageCount: pages.length,
    );
    await database.insertDocument(docCompanion);

    // 2. Process page contents, chunking, and generating embeddings
    final List<PagesCompanion> pagesToInsert = [];
    final List<ChunksCompanion> chunksToInsert = [];
    final List<ChunkEmbeddingsCompanion> embeddingsToInsert = [];

    int chunkIndex = 1;

    for (int i = 0; i < pages.length; i++) {
      final pageNum = i + 1;
      final pageContent = pages[i];
      final pageId = '$docId-p-$pageNum';

      pagesToInsert.add(PagesCompanion.insert(
        id: pageId,
        documentId: docId,
        pageNumber: pageNum,
        content: pageContent,
        confidence: const drift.Value(98.5),
      ));

      // Chunk text into sentences/phrases
      final chunks = ChunkingEngine.chunkText(pageContent, chunkSizeWords: 45, overlapWords: 10);
      for (final chunkText in chunks) {
        final chunkId = '$docId-c-$chunkIndex';
        chunksToInsert.add(ChunksCompanion.insert(
          id: chunkId,
          documentId: docId,
          pageNumber: pageNum,
          chunkText: chunkText,
        ));

        // Generate embedding vector
        final vector = await embeddingService.generateEmbedding(chunkText);
        embeddingsToInsert.add(ChunkEmbeddingsCompanion.insert(
          chunkId: chunkId,
          embeddingJson: jsonEncode(vector),
        ));

        chunkIndex++;
      }
    }

    // 3. Batch insert pages, chunks, and embeddings
    await database.insertPages(pagesToInsert);
    await database.insertChunks(chunksToInsert);
    await database.insertChunkEmbeddings(embeddingsToInsert);

    // 4. Return the newly created Document
    final docs = await database.getAllDocuments();
    return docs.firstWhere((d) => d.id == docId);
  }

  static const Map<String, List<String>> _synonymMap = {
    'contract': ['agreement', 'deal', 'treaty', 'document'],
    'termination': ['cancel', 'end', 'cancelation', 'expire', 'terminate'],
    'implementation': ['setup', 'installation', 'build', 'implement'],
    'setup': ['install', 'installation', 'configuration', 'configure'],
    'guide': ['tutorial', 'manual', 'help', 'documentation'],
    'specifications': ['specs', 'requirements', 'details'],
    'performance': ['speed', 'efficiency', 'scale', 'fast'],
    'database': ['db', 'storage', 'drift', 'sqlite'],
    'agreement': ['contract', 'deal', 'treaty'],
    'terminate': ['end', 'cancel', 'stop'],
    'error': ['issue', 'problem', 'failure', 'bug'],
    'search': ['find', 'retrieve', 'query'],
  };

  /// Sanitizes input query and performs synonym-based query expansion for FTS5.
  String _sanitizeAndExpandFtsQuery(String queryText) {
    // Extract words (support alphanumeric, Devanagari and Gujarati unicode ranges)
    final wordRegExp = RegExp(r'[\w\u0900-\u097F\u0A80-\u0AFF]+');
    final matches = wordRegExp.allMatches(queryText);
    final words = matches.map((m) => m.group(0)!).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '';
    
    final List<String> ftsTerms = [];
    for (final word in words) {
      final lowercaseWord = word.toLowerCase();
      final groupTerms = ['$word*'];
      
      // Look up synonyms
      if (_synonymMap.containsKey(lowercaseWord)) {
        for (final syn in _synonymMap[lowercaseWord]!) {
          groupTerms.add('$syn*');
        }
      }
      
      if (groupTerms.length > 1) {
        ftsTerms.add('(${groupTerms.join(" OR ")})');
      } else {
        ftsTerms.add(groupTerms.first);
      }
    }
    
    return ftsTerms.join(' ');
  }

  /// Performs hybrid search over stored chunk embeddings and FTS keywords,
  /// reranking the results using Reciprocal Rank Fusion (RRF).
  Future<List<SearchResult>> searchChunks(String docId, String queryText, {int limit = 5}) async {
    // --- 1. Semantic Vector Search ---
    if (!embeddingService.isLoaded) {
      await embeddingService.loadModel('auto_fallback_path');
    }
    final queryVector = await embeddingService.generateEmbedding(queryText);

    final docEmbeddings = await database.getEmbeddingsForDocument(docId);
    final docChunks = await database.getChunksForDocument(docId);
    final chunkMap = {for (var c in docChunks) c.id: c};

    final List<SearchResult> vectorResults = [];
    for (final emb in docEmbeddings) {
      final chunk = chunkMap[emb.chunkId];
      if (chunk == null) continue;

      final List<dynamic> jsonList = jsonDecode(emb.embeddingJson);
      final List<double> vector = jsonList.map((x) => (x as num).toDouble()).toList();

      double dotProduct = 0.0;
      for (int i = 0; i < 384; i++) {
        dotProduct += queryVector[i] * vector[i];
      }

      vectorResults.add(SearchResult(chunk: chunk, score: dotProduct));
    }

    // Sort vector results by score descending
    vectorResults.sort((a, b) => b.score.compareTo(a.score));
    final topVectorResults = vectorResults.take(20).toList();

    // --- 2. FTS5 Keyword Search ---
    final sanitizedFtsQuery = _sanitizeAndExpandFtsQuery(queryText);
    List<FtsSearchResult> ftsResults = [];
    if (sanitizedFtsQuery.isNotEmpty) {
      ftsResults = await database.searchFts(docId, sanitizedFtsQuery, limit: 20);
    }

    // --- 3. Reciprocal Rank Fusion (RRF) Reranking ---
    final double k = 60.0;
    final Map<String, double> rrfScores = {};
    final Map<String, Chunk> candidateChunks = {};

    // Populate candidate chunks map from already fetched vector results
    for (final res in topVectorResults) {
      candidateChunks[res.chunk.id] = res.chunk;
    }

    // Calculate RRF contributions from Vector Search
    for (int i = 0; i < topVectorResults.length; i++) {
      final chunkId = topVectorResults[i].chunk.id;
      final rank = i + 1;
      rrfScores[chunkId] = (rrfScores[chunkId] ?? 0.0) + (1.0 / (k + rank));
    }

    // Identify FTS result chunk IDs that we haven't loaded yet
    final List<String> missingChunkIds = [];
    for (final ftsRes in ftsResults) {
      if (!candidateChunks.containsKey(ftsRes.chunkId)) {
        missingChunkIds.add(ftsRes.chunkId);
      }
    }

    // Batch load missing chunks from the database
    if (missingChunkIds.isNotEmpty) {
      final loadedChunks = await database.getChunksByIds(missingChunkIds);
      for (final chunk in loadedChunks) {
        candidateChunks[chunk.id] = chunk;
      }
    }

    // Calculate RRF contributions from FTS Search
    for (int i = 0; i < ftsResults.length; i++) {
      final chunkId = ftsResults[i].chunkId;
      if (!candidateChunks.containsKey(chunkId)) continue; // safeguard

      final rank = i + 1;
      rrfScores[chunkId] = (rrfScores[chunkId] ?? 0.0) + (1.0 / (k + rank));
    }

    // Sort candidate IDs by their RRF score descending
    final sortedChunkIds = rrfScores.keys.toList()
      ..sort((a, b) => rrfScores[b]!.compareTo(rrfScores[a]!));

    // Construct final SearchResult objects using the RRF score
    final List<SearchResult> hybridResults = [];
    for (final chunkId in sortedChunkIds) {
      final chunk = candidateChunks[chunkId];
      if (chunk == null) continue;
      hybridResults.add(SearchResult(chunk: chunk, score: rrfScores[chunkId]!));
    }

    return hybridResults.take(limit).toList();
  }

  /// Estimates the OCR confidence score based on special character ratio and common vowel/script patterns
  static double estimateOcrConfidence(String text) {
    if (text.trim().isEmpty) return 0.0;
    
    final totalChars = text.length;
    final specialChars = RegExp(r'[~`@#$^*\\|\[\]_<>]').allMatches(text).length;
    
    // Penalty for special characters (common noise in low-quality OCR)
    double score = 100.0 - (specialChars / totalChars * 250.0);
    
    final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return 0.0;
    
    int garbageWords = 0;
    for (final word in words) {
      // Flag words that lack vowels, digits, or common Indic script characters
      if (word.length > 3 &&
          !RegExp(r'[aeiouAEIOU\d]').hasMatch(word) &&
          !RegExp(r'[\u0900-\u097F]').hasMatch(word) && // Devanagari range
          !RegExp(r'[\u0A80-\u0AFF]').hasMatch(word)) { // Gujarati range
        garbageWords++;
      }
    }
    
    score -= (garbageWords / words.length * 100.0);
    return score.clamp(10.0, 100.0);
  }

  /// Removes hyphens from words that are split across line breaks (e.g. "collab-\norating" -> "collaborating")
  static String cleanHyphenatedWords(String text) {
    return text.replaceAllMapped(
      RegExp(r'(\w+)-\s*\r?\n\s*(\w+)'),
      (match) => '${match.group(1)}${match.group(2)}',
    );
  }

  /// Removes single line breaks and merges lines within paragraphs while preserving real paragraph breaks
  static String cleanLineBreaks(String text) {
    if (text.trim().isEmpty) return text;
    
    // Normalize newlines to \n
    final normalized = text.replaceAll('\r\n', '\n');
    final lines = normalized.split('\n');
    final List<String> processedLines = [];
    
    for (int i = 0; i < lines.length; i++) {
      final currentLine = lines[i].trim();
      if (currentLine.isEmpty) {
        if (processedLines.isNotEmpty) {
          final prevLine = processedLines.last.trim();
          if (prevLine.endsWith('.') ||
              prevLine.endsWith('।') ||
              prevLine.endsWith('?') ||
              prevLine.endsWith('!') ||
              prevLine.endsWith('"') ||
              prevLine.endsWith('”')) {
            processedLines.add(''); // Preserve real paragraph break
          }
        }
        continue;
      }
      
      if (processedLines.isEmpty) {
        processedLines.add(currentLine);
      } else {
        final prevLine = processedLines.last.trim();
        if (prevLine.isEmpty) {
          processedLines.add(currentLine);
        } else {
          final endsWithTerminator = prevLine.endsWith('.') ||
                                     prevLine.endsWith('।') ||
                                     prevLine.endsWith('?') ||
                                     prevLine.endsWith('!') ||
                                     prevLine.endsWith('"') ||
                                     prevLine.endsWith('”');
          
          if (!endsWithTerminator) {
            // Merge continuation line with previous line
            processedLines[processedLines.length - 1] = '$prevLine $currentLine';
          } else {
            // Keep as separate line/paragraph
            processedLines.add(currentLine);
          }
        }
      }
    }
    
    final result = processedLines.join('\n');
    return result.replaceAll(RegExp(r' +'), ' ').trim();
  }

  /// Imports a custom PDF or Image file, extracts text page-by-page (performing Tesseract OCR if scanned or if image),
  /// chunks it, embeds it, and indexes it.
  Future<Document> importCustomPdf({
    required String title,
    required String path,
    required List<int> bytes,
    String ocrLanguage = 'eng',
  }) async {
    final docId = 'doc-${DateTime.now().millisecondsSinceEpoch}';
    final timestamp = DateTime.now().millisecondsSinceEpoch;

    // Resolve an absolute writable path on the local disk
    String localFilePath = path;
    final fileObj = File(path);
    if (!await fileObj.exists() || path.startsWith('/DocMind/documents/')) {
      final appDir = await getApplicationDocumentsDirectory();
      final documentsDir = Directory(p.join(appDir.path, 'docmind', 'documents'));
      if (!await documentsDir.exists()) {
        await documentsDir.create(recursive: true);
      }
      final targetPath = p.join(documentsDir.path, title);
      await File(targetPath).writeAsBytes(bytes);
      localFilePath = targetPath;
    }

    final lowercasePath = localFilePath.toLowerCase();
    final isImage = lowercasePath.endsWith('.png') ||
                    lowercasePath.endsWith('.jpg') ||
                    lowercasePath.endsWith('.jpeg');

    final List<PagesCompanion> pagesToInsert = [];
    final List<ChunksCompanion> chunksToInsert = [];
    final List<ChunkEmbeddingsCompanion> embeddingsToInsert = [];
    final List<CitationsCompanion> citationsToInsert = [];

    if (isImage) {
      String ocrText = "";
      double confidence = 100.0;

      try {
        ocrText = await FlutterTesseractOcr.extractText(
          localFilePath,
          language: ocrLanguage,
          args: {
            "psm": "3",
            "preserve_interword_spaces": "1",
          },
        );
        ocrText = cleanHyphenatedWords(ocrText);
        ocrText = cleanLineBreaks(ocrText);
        confidence = estimateOcrConfidence(ocrText);
      } catch (e) {
        print("Error performing Tesseract OCR on image: $e");
        ocrText = "OCR scanning failed for this image. Details: $e";
        confidence = 0.0;
      }

      if (ocrText.trim().isEmpty) {
        ocrText = "Image document with no readable text detected.";
        confidence = 100.0;
      }

      // Prepare Page Companion
      final pageId = '$docId-p-1';
      pagesToInsert.add(PagesCompanion.insert(
        id: pageId,
        documentId: docId,
        pageNumber: 1,
        content: ocrText,
        confidence: drift.Value(confidence),
      ));

      // Process Chunking
      final chunks = ChunkingEngine.chunkText(ocrText, chunkSizeWords: 45, overlapWords: 10);
      int chunkIndex = 1;
      for (final chunkText in chunks) {
        final chunkId = '$docId-c-$chunkIndex';
        chunksToInsert.add(ChunksCompanion.insert(
          id: chunkId,
          documentId: docId,
          pageNumber: 1,
          chunkText: chunkText,
        ));

        final vector = await embeddingService.generateEmbedding(chunkText);
        embeddingsToInsert.add(ChunkEmbeddingsCompanion.insert(
          chunkId: chunkId,
          embeddingJson: jsonEncode(vector),
        ));

        citationsToInsert.add(CitationsCompanion.insert(
          id: '$docId-cit-$chunkIndex',
          chunkId: chunkId,
          pageNumber: 1,
          bbox: jsonEncode([0.0, 0.0, 0.0, 0.0]),
        ));
        chunkIndex++;
      }
    } else {
      // Process PDF document using layout parser
      await _processLayoutAndEmbed(
        docId: docId,
        localFilePath: localFilePath,
        bytes: bytes,
        ocrLanguage: ocrLanguage,
        pagesToInsert: pagesToInsert,
        chunksToInsert: chunksToInsert,
        embeddingsToInsert: embeddingsToInsert,
        citationsToInsert: citationsToInsert,
      );
    }

    // 1. Insert Document record
    final docCompanion = DocumentsCompanion.insert(
      id: docId,
      title: title,
      path: localFilePath,
      createdAt: timestamp,
      pageCount: isImage ? 1 : pagesToInsert.length,
      language: drift.Value(ocrLanguage),
    );
    await database.insertDocument(docCompanion);

    // 2. Batch insert pages, chunks, embeddings, and citations
    await database.insertPages(pagesToInsert);
    await database.insertChunks(chunksToInsert);
    await database.insertChunkEmbeddings(embeddingsToInsert);
    await database.insertCitations(citationsToInsert);

    final docs = await database.getAllDocuments();
    return docs.firstWhere((d) => d.id == docId);
  }

  /// Clears the existing document text extraction, re-runs Tesseract OCR
  /// or the native layout parser, and re-indexes all embeddings and citations.
  Future<void> reExtractDocument(Document doc, String newOcrLanguage) async {
    final file = File(doc.path);
    if (!await file.exists()) {
      throw Exception("Original file not found at ${doc.path}");
    }
    final bytes = await file.readAsBytes();

    // 1. Delete existing page and chunk contents (triggers cascade deletion)
    await database.clearDocumentContent(doc.id);

    final List<PagesCompanion> pagesToInsert = [];
    final List<ChunksCompanion> chunksToInsert = [];
    final List<ChunkEmbeddingsCompanion> embeddingsToInsert = [];
    final List<CitationsCompanion> citationsToInsert = [];

    final lowercasePath = doc.path.toLowerCase();
    final isImage = lowercasePath.endsWith('.png') ||
                    lowercasePath.endsWith('.jpg') ||
                    lowercasePath.endsWith('.jpeg');

    if (isImage) {
      String ocrText = "";
      double confidence = 100.0;

      try {
        ocrText = await FlutterTesseractOcr.extractText(
          doc.path,
          language: newOcrLanguage,
          args: {
            "psm": "3",
            "preserve_interword_spaces": "1",
          },
        );
        ocrText = cleanHyphenatedWords(ocrText);
        ocrText = cleanLineBreaks(ocrText);
        confidence = estimateOcrConfidence(ocrText);
      } catch (e) {
        print("Error performing Tesseract OCR on image: $e");
        ocrText = "OCR scanning failed for this image. Details: $e";
        confidence = 0.0;
      }

      if (ocrText.trim().isEmpty) {
        ocrText = "Image document with no readable text detected.";
        confidence = 100.0;
      }

      pagesToInsert.add(PagesCompanion.insert(
        id: '${doc.id}-p-1',
        documentId: doc.id,
        pageNumber: 1,
        content: ocrText,
        confidence: drift.Value(confidence),
      ));

      final chunks = ChunkingEngine.chunkText(ocrText, chunkSizeWords: 45, overlapWords: 10);
      int chunkIndex = 1;
      for (final chunkText in chunks) {
        final chunkId = '${doc.id}-c-$chunkIndex';
        chunksToInsert.add(ChunksCompanion.insert(
          id: chunkId,
          documentId: doc.id,
          pageNumber: 1,
          chunkText: chunkText,
        ));

        final vector = await embeddingService.generateEmbedding(chunkText);
        embeddingsToInsert.add(ChunkEmbeddingsCompanion.insert(
          chunkId: chunkId,
          embeddingJson: jsonEncode(vector),
        ));

        citationsToInsert.add(CitationsCompanion.insert(
          id: '${doc.id}-cit-$chunkIndex',
          chunkId: chunkId,
          pageNumber: 1,
          bbox: jsonEncode([0.0, 0.0, 0.0, 0.0]),
        ));
        chunkIndex++;
      }
    } else {
      // Process PDF document using layout parser
      await _processLayoutAndEmbed(
        docId: doc.id,
        localFilePath: doc.path,
        bytes: bytes,
        ocrLanguage: newOcrLanguage,
        pagesToInsert: pagesToInsert,
        chunksToInsert: chunksToInsert,
        embeddingsToInsert: embeddingsToInsert,
        citationsToInsert: citationsToInsert,
      );
    }

    // 2. Batch insert pages, chunks, embeddings, and citations
    await database.insertPages(pagesToInsert);
    await database.insertChunks(chunksToInsert);
    await database.insertChunkEmbeddings(embeddingsToInsert);
    await database.insertCitations(citationsToInsert);

    // 3. Update document language and page count in database
    await (database.update(database.documents)..where((t) => t.id.equals(doc.id)))
        .write(DocumentsCompanion(
          language: drift.Value(newOcrLanguage),
          pageCount: drift.Value(isImage ? 1 : pagesToInsert.length),
        ));
  }

  /// Layout-aware parser processor that falls back to Tesseract OCR per page if scanned.
  Future<void> _processLayoutAndEmbed({
    required String docId,
    required String localFilePath,
    required List<int> bytes,
    required String ocrLanguage,
    required List<PagesCompanion> pagesToInsert,
    required List<ChunksCompanion> chunksToInsert,
    required List<ChunkEmbeddingsCompanion> embeddingsToInsert,
    required List<CitationsCompanion> citationsToInsert,
  }) async {
    // Determine page count via Syncfusion PDF
    int pageCount = 1;
    try {
      final PdfDocument document = PdfDocument(inputBytes: bytes);
      pageCount = document.pages.count;
      document.dispose();
    } catch (e) {
      print("Warning: failed to parse PDF page count with Syncfusion: $e");
    }

    // 1. Invoke native Python layout parser
    List<dynamic>? elements;
    try {
      final String? layoutJsonStr = await _channel.invokeMethod<String>(
        'parsePdf',
        {'path': localFilePath},
      );
      if (layoutJsonStr != null) {
        final decoded = jsonDecode(layoutJsonStr);
        if (decoded is List) {
          elements = decoded;
        } else if (decoded is Map && decoded['status'] == 'error') {
          print("Native layout parser error: ${decoded['message']}");
        }
      }
    } catch (e) {
      print("Failed to run native layout parser MethodChannel: $e");
    }

    // Group elements by page number
    final Map<int, List<Map<String, dynamic>>> elementsByPage = {};
    if (elements != null) {
      for (final elem in elements) {
        if (elem is Map<String, dynamic>) {
          final pageNum = elem['page'] as int?;
          if (pageNum != null) {
            elementsByPage.putIfAbsent(pageNum, () => []).add(elem);
          }
        }
      }
    }

    int chunkIndex = 1;

    for (int pageNum = 1; pageNum <= pageCount; pageNum++) {
      final pageElements = elementsByPage[pageNum] ?? [];
      
      // Calculate total text length of elements on this page
      int textLength = 0;
      for (final elem in pageElements) {
        final text = elem['text'] as String?;
        if (text != null) {
          textLength += text.length;
        }
      }

      String pageContent = "";
      double pageConfidence = 100.0;
      bool isScanned = pageElements.isEmpty || (textLength < 25 && pageElements.every((e) => e['type'] != 'table'));

      if (isScanned) {
        // Run Tesseract OCR on page image
        try {
          final pxDoc = await px.PdfDocument.openFile(localFilePath);
          final pxPage = await pxDoc.getPage(pageNum);
          final pxPageImage = await pxPage.render(
            width: pxPage.width * 2,
            height: pxPage.height * 2,
            format: px.PdfPageImageFormat.png,
          );
          await pxPage.close();
          await pxDoc.close();

          if (pxPageImage != null) {
            final tempDir = await getTemporaryDirectory();
            final tempFile = File(p.join(tempDir.path, 'ocr_${docId}_p_$pageNum.png'));
            await tempFile.writeAsBytes(pxPageImage.bytes);

            final ocrResultText = await FlutterTesseractOcr.extractText(
              tempFile.path,
              language: ocrLanguage,
              args: {
                "psm": "3",
                "preserve_interword_spaces": "1",
              },
            );

            if (await tempFile.exists()) {
              await tempFile.delete();
            }

            if (ocrResultText.trim().isNotEmpty) {
              pageContent = ocrResultText;
              pageConfidence = estimateOcrConfidence(ocrResultText);
            } else {
              pageContent = "Scanned PDF page. No text detected during OCR scanning.";
              pageConfidence = 100.0;
            }
          }
        } catch (e) {
          print("Error rendering PDF page $pageNum for Tesseract OCR: $e");
          pageContent = "Scanned PDF page. [Failed to run OCR scanning: $e]";
          pageConfidence = 0.0;
        }

        pageContent = cleanHyphenatedWords(pageContent);
        pageContent = cleanLineBreaks(pageContent);

        // Process standard chunking for scanned content
        final chunks = ChunkingEngine.chunkText(pageContent, chunkSizeWords: 45, overlapWords: 10);
        for (final chunkText in chunks) {
          final chunkId = '$docId-c-$chunkIndex';
          chunksToInsert.add(ChunksCompanion.insert(
            id: chunkId,
            documentId: docId,
            pageNumber: pageNum,
            chunkText: chunkText,
          ));

          final vector = await embeddingService.generateEmbedding(chunkText);
          embeddingsToInsert.add(ChunkEmbeddingsCompanion.insert(
            chunkId: chunkId,
            embeddingJson: jsonEncode(vector),
          ));

          citationsToInsert.add(CitationsCompanion.insert(
            id: '$docId-cit-$chunkIndex',
            chunkId: chunkId,
            pageNumber: pageNum,
            bbox: jsonEncode([0.0, 0.0, 0.0, 0.0]),
          ));

          chunkIndex++;
        }
      } else {
        // Process layout elements
        final List<String> pageSegments = [];
        
        for (final elem in pageElements) {
          final type = elem['type'] as String? ?? 'paragraph';
          final bboxList = elem['bbox'] as List<dynamic>? ?? [0, 0, 0, 0];
          final bboxJson = jsonEncode(bboxList.map((x) => (x as num).toDouble()).toList());

          if (type == 'table') {
            final grid = elem['grid'] as List<dynamic>? ?? [];
            if (grid.isEmpty) continue;

            final tableText = grid.map((row) => (row as List).map((c) => c?.toString() ?? '').join(' | ')).join('\n');
            final formattedTableStr = "Table:\n$tableText";
            pageSegments.add(formattedTableStr);

            // Insert table as a single chunk
            final chunkId = '$docId-c-$chunkIndex';
            chunksToInsert.add(ChunksCompanion.insert(
              id: chunkId,
              documentId: docId,
              pageNumber: pageNum,
              chunkText: formattedTableStr,
            ));

            final vector = await embeddingService.generateEmbedding(formattedTableStr);
            embeddingsToInsert.add(ChunkEmbeddingsCompanion.insert(
              chunkId: chunkId,
              embeddingJson: jsonEncode(vector),
            ));

            citationsToInsert.add(CitationsCompanion.insert(
              id: '$docId-cit-$chunkIndex',
              chunkId: chunkId,
              pageNumber: pageNum,
              bbox: bboxJson,
            ));

            chunkIndex++;
          } else {
            final text = elem['text'] as String? ?? '';
            if (text.trim().isEmpty) continue;

            final cleanedText = cleanLineBreaks(cleanHyphenatedWords(text));
            pageSegments.add(cleanedText);

            // Chunk paragraphs, headings, lists
            final chunks = ChunkingEngine.chunkText(cleanedText, chunkSizeWords: 45, overlapWords: 10);
            for (final chunkText in chunks) {
              final chunkId = '$docId-c-$chunkIndex';
              chunksToInsert.add(ChunksCompanion.insert(
                id: chunkId,
                documentId: docId,
                pageNumber: pageNum,
                chunkText: chunkText,
              ));

              final vector = await embeddingService.generateEmbedding(chunkText);
              embeddingsToInsert.add(ChunkEmbeddingsCompanion.insert(
                chunkId: chunkId,
                embeddingJson: jsonEncode(vector),
              ));

              citationsToInsert.add(CitationsCompanion.insert(
                id: '$docId-cit-$chunkIndex',
                chunkId: chunkId,
                pageNumber: pageNum,
                bbox: bboxJson,
              ));

              chunkIndex++;
            }
          }
        }

        pageContent = pageSegments.join('\n\n');
      }

      pagesToInsert.add(PagesCompanion.insert(
        id: '$docId-p-$pageNum',
        documentId: docId,
        pageNumber: pageNum,
        content: pageContent,
        confidence: drift.Value(pageConfidence),
      ));
    }
  }
}
