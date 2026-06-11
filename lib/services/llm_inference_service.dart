import 'package:docmind/database/database.dart';

class LlmInferenceService {
  bool _isModelLoaded = false;
  String? _loadedModelPath;

  bool get isModelLoaded => _isModelLoaded;
  String? get loadedModelPath => _loadedModelPath;

  /// Simulates loading local LLM models (e.g. Qwen 1.5B/3B GGUF) on-device
  /// via llama.cpp JNI/NDK bindings.
  Future<void> loadLLM(String modelPath) async {
    // Simulating GGUF model files loading latency
    await Future.delayed(const Duration(seconds: 1));
    _isModelLoaded = true;
    _loadedModelPath = modelPath;
    print("Local LLM model loaded successfully from: $modelPath");
  }

  /// Unloads the LLM to free system RAM (crucial for lower-tier Android devices).
  Future<void> unloadLLM() async {
    if (!_isModelLoaded) return;
    await Future.delayed(const Duration(milliseconds: 200));
    _isModelLoaded = false;
    _loadedModelPath = null;
    print("Local LLM model unloaded from memory.");
  }

  /// Simulates generating a streaming response based on a context prompt.
  Stream<String> generateResponseStream(String question, List<Chunk> contextChunks) async* {
    if (!_isModelLoaded) {
      throw StateError("LLM model is not loaded in memory.");
    }

    if (contextChunks.isEmpty) {
      const response = "I searched the document database but could not find any relevant context to answer your question. Please make sure the document is imported and contains relevant terms.";
      for (final word in response.split(' ')) {
        await Future.delayed(const Duration(milliseconds: 40));
        yield "$word ";
      }
      return;
    }

    // Heuristic keyword overlap search to find the single most relevant chunk
    final queryWords = question.toLowerCase()
        .replaceAll(RegExp(r'[^\w\s]'), '')
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 2)
        .toList();

    Chunk bestChunk = contextChunks.first;
    int maxOverlap = -1;

    for (final chunk in contextChunks) {
      final chunkTextLower = chunk.chunkText.toLowerCase();
      int overlap = 0;
      for (final word in queryWords) {
        if (chunkTextLower.contains(word)) {
          overlap++;
        }
      }
      if (overlap > maxOverlap) {
        maxOverlap = overlap;
        bestChunk = chunk;
      }
    }

    final text = bestChunk.chunkText;
    final int page = bestChunk.pageNumber;

    // Stream a professional synthesized response prefix
    final responsePrefix = "Based on the retrieved context (Page $page):\n\n";
    for (final word in responsePrefix.split(' ')) {
      if (word.isEmpty) continue;
      await Future.delayed(const Duration(milliseconds: 30));
      yield "$word ";
    }

    // Stream the chunk content word-by-word
    for (final word in text.split(' ')) {
      if (word.isEmpty) continue;
      await Future.delayed(const Duration(milliseconds: 30));
      yield "$word ";
    }
  }
}
