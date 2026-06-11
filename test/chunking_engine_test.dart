import 'package:flutter_test/flutter_test.dart';
import 'package:docmind/services/chunking_engine.dart';

void main() {
  test('chunkText returns empty list for empty input', () {
    expect(ChunkingEngine.chunkText(''), isEmpty);
    expect(ChunkingEngine.chunkText('   '), isEmpty);
  });

  test('chunkText returns a single chunk if text is smaller than chunk size', () {
    final text = 'This is a short sentence.';
    final chunks = ChunkingEngine.chunkText(text, chunkSizeWords: 10, overlapWords: 2);
    expect(chunks.length, equals(1));
    expect(chunks.first, equals('This is a short sentence.'));
  });

  test('chunkText splits text correctly with configured overlaps', () {
    // 15 words
    final text = 'one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen';
    
    // Chunk size: 6 words, overlap: 2 words
    // Expected:
    // Chunk 1: one two three four five six (6 words)
    // Next start: 6 - 2 = 4 (index 4 is 'five')
    // Chunk 2: five six seven eight nine ten (6 words)
    // Next start: 4 + 4 = 8 (index 8 is 'nine')
    // Chunk 3: nine ten eleven twelve thirteen fourteen (6 words)
    // Next start: 8 + 4 = 12 (index 12 is 'thirteen')
    // Chunk 4: thirteen fourteen fifteen (3 words)
    
    final chunks = ChunkingEngine.chunkText(text, chunkSizeWords: 6, overlapWords: 2);
    
    expect(chunks.length, equals(4));
    expect(chunks[0], equals('one two three four five six'));
    expect(chunks[1], equals('five six seven eight nine ten'));
    expect(chunks[2], equals('nine ten eleven twelve thirteen fourteen'));
    expect(chunks[3], equals('thirteen fourteen fifteen'));
  });
}
