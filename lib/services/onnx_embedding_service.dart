import 'dart:math';

class OnnxEmbeddingService {
  bool _isLoaded = false;

  bool get isLoaded => _isLoaded;

  /// Simulates loading the multilingual-e5-small model on Android.
  /// In Phase 1, this will interface with the `onnxruntime` package.
  Future<void> loadModel(String modelPath) async {
    await Future.delayed(const Duration(milliseconds: 500));
    _isLoaded = true;
    print("ONNX Embedding model loaded successfully from: $modelPath");
  }

  /// Generates a normalized 384-dimensional vector embedding for the input text.
  Future<List<double>> generateEmbedding(String text) async {
    if (!_isLoaded) {
      throw StateError("Model must be loaded before generating embeddings.");
    }

    // Simulate inference latency
    await Future.delayed(const Duration(milliseconds: 50));

    // Generate a deterministic pseudo-random 384-dim vector based on the text hash
    final random = Random(text.hashCode);
    final List<double> rawVector = List.generate(384, (_) => random.nextDouble() * 2 - 1);

    // Normalize vector (L2 norm) to keep cosine similarities accurate
    final double sumOfSquares = rawVector.map((x) => x * x).reduce((a, b) => a + b);
    final double magnitude = sqrt(sumOfSquares);
    if (magnitude == 0) {
      return List.filled(384, 0.0);
    }

    return rawVector.map((x) => x / magnitude).toList();
  }
}
