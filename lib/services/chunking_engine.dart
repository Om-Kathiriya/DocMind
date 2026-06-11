class ChunkingEngine {
  /// Splits input text into chunks of roughly [chunkSizeWords] words
  /// with a specified [overlapWords] overlap.
  /// 
  /// In standard English text, 500-700 tokens corresponds to roughly 380-530 words.
  /// Default values target a 600-token chunk (450 words) with a 100-token overlap (75 words).
  static List<String> chunkText(
    String text, {
    int chunkSizeWords = 450,
    int overlapWords = 75,
  }) {
    if (text.trim().isEmpty) return [];

    final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return [];

    final List<String> chunks = [];
    int start = 0;

    while (start < words.length) {
      int end = start + chunkSizeWords;
      if (end > words.length) {
        end = words.length;
      }

      chunks.add(words.sublist(start, end).join(' '));

      if (end == words.length) {
        break;
      }

      // Step forward by chunk size minus overlap
      final step = chunkSizeWords - overlapWords;
      if (step <= 0) {
        // Prevent infinite loops if overlap is configured incorrectly
        start += chunkSizeWords;
      } else {
        start += step;
      }
    }

    return chunks;
  }
}
