import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:docmind/database/database.dart';
import 'package:docmind/services/onnx_embedding_service.dart';
import 'package:docmind/services/llm_inference_service.dart';
import 'package:docmind/services/onboarding_service.dart';
import 'package:docmind/services/rag_service.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(() => db.close());
  return db;
});

final onnxEmbeddingProvider = Provider<OnnxEmbeddingService>((ref) {
  return OnnxEmbeddingService();
});

final llmInferenceProvider = Provider<LlmInferenceService>((ref) {
  return LlmInferenceService();
});

final onboardingServiceProvider = Provider<OnboardingService>((ref) {
  final embeddingService = ref.watch(onnxEmbeddingProvider);
  final llmService = ref.watch(llmInferenceProvider);
  return OnboardingService(
    embeddingService: embeddingService,
    llmService: llmService,
  );
});

final ragServiceProvider = Provider<RagService>((ref) {
  final db = ref.watch(databaseProvider);
  final embeddingService = ref.watch(onnxEmbeddingProvider);
  return RagService(
    database: db,
    embeddingService: embeddingService,
  );
});
