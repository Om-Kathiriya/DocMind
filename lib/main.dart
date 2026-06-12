import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart' hide Page;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:docmind/providers/providers.dart';
import 'package:docmind/database/database.dart';
import 'package:drift/drift.dart' as drift;
import 'package:docmind/services/rag_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';

void main() {
  runApp(
    const ProviderScope(
      child: DocMindApp(),
    ),
  );
}

class DocMindApp extends StatelessWidget {
  const DocMindApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DocMind Core Suite',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        primaryColor: const Color(0xFF10B981), // Emerald Accent
        scaffoldBackgroundColor: const Color(0xFF0F172A), // Dark Slate
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF10B981),
          secondary: Color(0xFF3B82F6),
          surface: Color(0xFF1E293B),
          background: Color(0xFF0F172A),
        ),
        textTheme: const TextTheme(
          headlineMedium: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
            color: Colors.white,
          ),
          titleMedium: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Colors.white70,
          ),
          bodyMedium: TextStyle(
            fontSize: 14,
            color: Color(0xFF94A3B8), // Cool Grey
          ),
        ),
      ),
      home: const DashboardPage(),
    );
  }
}

// Validation Step definition
enum ValidationState { idle, validating, success, failed }

class ValidationStep {
  final String title;
  final String description;
  final ValidationState state;
  final String? errorMessage;

  ValidationStep({
    required this.title,
    required this.description,
    this.state = ValidationState.idle,
    this.errorMessage,
  });

  ValidationStep copyWith({
    ValidationState? state,
    String? errorMessage,
  }) {
    return ValidationStep(
      title: title,
      description: description,
      state: state ?? this.state,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

// Riverpod Notifier to manage the onboarding process
class OnboardingNotifier extends Notifier<List<ValidationStep>> {
  @override
  List<ValidationStep> build() {
    return [
      ValidationStep(
        title: "Flutter SDK & Engine",
        description: "Verifies Flutter UI runtime, Material 3 configurations, and device channels.",
        state: ValidationState.success,
      ),
      ValidationStep(
        title: "SQLite & Drift ORM",
        description: "Initializes local SQLite database and verifies core document, pages, and chunks tables.",
      ),
      ValidationStep(
        title: "ONNX embedding model",
        description: "Loads the multilingual-e5-small model onto the ONNX Runtime engine.",
      ),
      ValidationStep(
        title: "Local LLM Runtime",
        description: "Loads the Qwen 1.5B GGUF model via llama.cpp NDK loader.",
      ),
    ];
  }

  Future<void> runFullValidation() async {
    state = [
      state[0],
      state[1].copyWith(state: ValidationState.validating),
      state[2].copyWith(state: ValidationState.validating),
      state[3].copyWith(state: ValidationState.validating),
    ];

    // ---- STEP 1: SQLite Validation ----
    await Future.delayed(const Duration(milliseconds: 800));
    try {
      final db = ref.read(databaseProvider);
      final tempId = 'verify-${DateTime.now().millisecondsSinceEpoch}';
      await db.insertDocument(
        DocumentsCompanion.insert(
          id: tempId,
          title: 'Validation Document',
          path: '/DocMind/test.pdf',
          createdAt: DateTime.now().millisecondsSinceEpoch,
          pageCount: 1,
        ),
      );
      final docs = await db.getAllDocuments();
      final success = docs.any((d) => d.id == tempId);
      await db.deleteDocument(tempId);

      if (success) {
        state = [
          state[0],
          state[1].copyWith(state: ValidationState.success),
          state[2],
          state[3],
        ];
      } else {
        throw Exception("Database read-back verification failed.");
      }
    } catch (e) {
      state = [
        state[0],
        state[1].copyWith(state: ValidationState.failed, errorMessage: e.toString()),
        state[2].copyWith(state: ValidationState.idle),
        state[3].copyWith(state: ValidationState.idle),
      ];
      return;
    }

    // ---- STEP 2: ONNX Embedding Validation ----
    await Future.delayed(const Duration(milliseconds: 800));
    try {
      final onboarding = ref.read(onboardingServiceProvider);
      await onboarding.embeddingService.loadModel('app_flutter/docmind/models/embedding.onnx');
      state = [
        state[0],
        state[1],
        state[2].copyWith(state: ValidationState.success),
        state[3],
      ];
    } catch (e) {
      state = [
        state[0],
        state[1],
        state[2].copyWith(state: ValidationState.failed, errorMessage: e.toString()),
        state[3].copyWith(state: ValidationState.idle),
      ];
      return;
    }

    // ---- STEP 3: llama.cpp LLM Validation ----
    await Future.delayed(const Duration(milliseconds: 1000));
    try {
      final onboarding = ref.read(onboardingServiceProvider);
      await onboarding.llmService.loadLLM('app_flutter/docmind/models/qwen-1.5b.gguf');
      state = [
        state[0],
        state[1],
        state[2],
        state[3].copyWith(state: ValidationState.success),
      ];
    } catch (e) {
      state = [
        state[0],
        state[1],
        state[2],
        state[3].copyWith(state: ValidationState.failed, errorMessage: e.toString()),
      ];
      return;
    }
  }
}

final onboardingProvider = NotifierProvider<OnboardingNotifier, List<ValidationStep>>(() {
  return OnboardingNotifier();
});

// Chat Log structure
class ChatMessage {
  final String text;
  final bool isUser;
  final String? citation;
  final String? citationDocId;
  final int? citationPage;
  final String? citationChunkId;

  ChatMessage({
    required this.text,
    required this.isUser,
    this.citation,
    this.citationDocId,
    this.citationPage,
    this.citationChunkId,
  });
}

// Riverpod Notifier for Chat Playgrounds
class ChatHistoryNotifier extends Notifier<List<ChatMessage>> {
  @override
  List<ChatMessage> build() {
    return [
      ChatMessage(
        text: "Hello! Select a document from the left sidebar and type a question to perform vector search RAG.",
        isUser: false,
      )
    ];
  }

  void clearChat() {
    state = [];
  }

  Future<void> sendQuestion(String question, String? activeDocId) async {
    if (question.trim().isEmpty) return;

    state = [...state, ChatMessage(text: question, isUser: true)];

    final llmService = ref.read(llmInferenceProvider);
    if (!llmService.isModelLoaded) {
      state = [
        ...state,
        ChatMessage(
          text: "⚠️ Local LLM model is not loaded. Please run the Stack Validation in the Foundation Hub first.",
          isUser: false,
        )
      ];
      return;
    }

    if (activeDocId == null) {
      state = [
        ...state,
        ChatMessage(
          text: "⚠️ No active document selected. Please import or select a document in the sidebar to chat with it.",
          isUser: false,
        )
      ];
      return;
    }

    state = [...state, ChatMessage(text: "Generating...", isUser: false)];
    final responseIndex = state.length - 1;

    try {
      final ragService = ref.read(ragServiceProvider);
      final db = ref.read(databaseProvider);

      // Perform cosine similarity vector search
      final searchResults = await ragService.searchChunks(activeDocId, question, limit: 5);
      final List<Chunk> chunks = searchResults.map((r) => r.chunk).toList();

      final allDocs = await db.getAllDocuments();
      final doc = allDocs.firstWhere((d) => d.id == activeDocId);

      String fullAnswer = "";
      await for (final token in llmService.generateResponseStream(question, chunks)) {
        fullAnswer += token;
        final bestChunk = chunks.isNotEmpty ? chunks.first : null;
        final citationLabel = bestChunk != null
            ? "Source: ${doc.title}, Page ${bestChunk.pageNumber}"
            : null;

        state = List.from(state)..[responseIndex] = ChatMessage(
          text: fullAnswer,
          isUser: false,
          citation: citationLabel,
          citationDocId: activeDocId,
          citationPage: bestChunk?.pageNumber,
          citationChunkId: bestChunk?.id,
        );
      }
    } catch (e) {
      state = List.from(state)..[responseIndex] = ChatMessage(
        text: "Error generating response: $e",
        isUser: false,
      );
    }
  }
}

final chatProvider = NotifierProvider<ChatHistoryNotifier, List<ChatMessage>>(() {
  return ChatHistoryNotifier();
});

// Document List Notifier
class DocumentListNotifier extends Notifier<List<Document>> {
  @override
  List<Document> build() {
    return [];
  }

  Future<void> loadDocuments() async {
    final db = ref.read(databaseProvider);
    state = await db.getAllDocuments();
  }

  Future<void> importTemplate(String templateKey) async {
    final rag = ref.read(ragServiceProvider);
    await rag.importTemplate(templateKey);
    await loadDocuments();
  }

  Future<void> deleteDocument(String id) async {
    final db = ref.read(databaseProvider);
    await db.deleteDocument(id);
    await loadDocuments();
  }

  Future<void> renameDocument(String id, String newTitle) async {
    final db = ref.read(databaseProvider);
    await db.renameDocument(id, newTitle);
    await loadDocuments();
  }
}

final documentListProvider = NotifierProvider<DocumentListNotifier, List<Document>>(() {
  return DocumentListNotifier();
});

// Active Document Notifier
class ActiveDocumentNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void selectDocument(String? docId) {
    state = docId;
    if (docId != null) {
      ref.read(documentPagesProvider.notifier).loadPages(docId);
      ref.read(activePageProvider.notifier).state = 1;
      ref.read(highlightedChunkProvider.notifier).state = null;
      ref.read(chatProvider.notifier).clearChat();
    }
  }
}

final activeDocumentProvider = NotifierProvider<ActiveDocumentNotifier, String?>(() {
  return ActiveDocumentNotifier();
});

// Document Pages Notifier
class DocumentPagesNotifier extends Notifier<List<Page>> {
  @override
  List<Page> build() => [];

  Future<void> loadPages(String docId) async {
    final db = ref.read(databaseProvider);
    state = await db.getPagesForDocument(docId);
  }
}

final documentPagesProvider = NotifierProvider<DocumentPagesNotifier, List<Page>>(() {
  return DocumentPagesNotifier();
});

// Global state provider for app views and selections
class ActivePageNotifier extends Notifier<int> {
  @override
  int build() => 1;
  set state(int value) => super.state = value;
}
final activePageProvider = NotifierProvider<ActivePageNotifier, int>(() => ActivePageNotifier());

class HighlightedChunkNotifier extends Notifier<String?> {
  @override
  String? build() => null;
  set state(String? value) => super.state = value;
}
final highlightedChunkProvider = NotifierProvider<HighlightedChunkNotifier, String?>(() => HighlightedChunkNotifier());

class CurrentWorkspaceTabNotifier extends Notifier<int> {
  @override
  int build() => 0;
  set state(int value) => super.state = value;
}
final currentWorkspaceTabProvider = NotifierProvider<CurrentWorkspaceTabNotifier, int>(() => CurrentWorkspaceTabNotifier());

class CurrentAppTabNotifier extends Notifier<int> {
  @override
  int build() => 0;
  set state(int value) => super.state = value;
}
final currentAppTabProvider = NotifierProvider<CurrentAppTabNotifier, int>(() => CurrentAppTabNotifier());

class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
  final TextEditingController _questionController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(documentListProvider.notifier).loadDocuments();
      ref.read(onboardingProvider.notifier).runFullValidation();
    });
  }

  @override
  void dispose() {
    _questionController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF0B0F19), Color(0xFF1E293B)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // --- Premium Header ---
              _buildTopHeader(context),
              const Divider(color: Color(0xFF334155), height: 1),

              // --- Active Tab View ---
              Expanded(
                child: _buildDocumentWorkspace(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopHeader(BuildContext context) {
    final steps = ref.watch(onboardingProvider);
    final isAllSuccess = steps.every((step) => step.state == ValidationState.success);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withOpacity(0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.psychology,
                        color: Color(0xFF10B981),
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        "DocMind Suite",
                        style: Theme.of(context).textTheme.headlineMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  "Offline-First RAG Android Foundation",
                  style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: isAllSuccess
                  ? const Color(0xFF10B981).withOpacity(0.1)
                  : const Color(0xFF64748B).withOpacity(0.1),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isAllSuccess
                    ? const Color(0xFF10B981).withOpacity(0.3)
                    : const Color(0xFF64748B).withOpacity(0.3),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  isAllSuccess ? Icons.offline_bolt : Icons.offline_bolt_outlined,
                  size: 14,
                  color: isAllSuccess ? const Color(0xFF10B981) : const Color(0xFF64748B),
                ),
                const SizedBox(width: 6),
                Text(
                  isAllSuccess ? "Stack Validated" : "Validation Pending",
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: isAllSuccess ? const Color(0xFF10B981) : const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppTabButton(WidgetRef ref, int index, String label, IconData icon) {
    final activeTab = ref.watch(currentAppTabProvider);
    final isActive = activeTab == index;

    return Expanded(
      child: GestureDetector(
        onTap: () => ref.read(currentAppTabProvider.notifier).state = index,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isActive ? const Color(0xFF10B981) : const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isActive ? const Color(0xFF10B981) : const Color(0xFF334155),
            ),
            boxShadow: isActive
                ? [
                    BoxShadow(
                      color: const Color(0xFF10B981).withOpacity(0.2),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    )
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: isActive ? Colors.white : const Color(0xFF94A3B8),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isActive ? Colors.white : const Color(0xFF94A3B8),
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- TAB 0: Foundation Hub ---
  Widget _buildFoundationHub(BuildContext context) {
    final steps = ref.watch(onboardingProvider);
    final chatMessages = ref.watch(chatProvider);
    final llmLoaded = ref.watch(llmInferenceProvider).isModelLoaded;

    final isAllSuccess = steps.every((step) => step.state == ValidationState.success);
    final isAnyValidating = steps.any((step) => step.state == ValidationState.validating);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  "FOUNDATION CHECKLIST",
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF64748B),
                    letterSpacing: 1.2,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              if (!isAllSuccess)
                ElevatedButton.icon(
                  onPressed: isAnyValidating
                      ? null
                      : () => ref.read(onboardingProvider.notifier).runFullValidation(),
                  icon: isAnyValidating
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Icon(Icons.play_arrow, size: 16),
                  label: Text(isAnyValidating ? "Validating..." : "Run Validation"),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                )
              else
                Row(
                  children: [
                    const Icon(Icons.check_circle, color: Color(0xFF10B981), size: 16),
                    const SizedBox(width: 6),
                    const Text(
                      "Ready for Phase 1",
                      style: TextStyle(
                        color: Color(0xFF10B981),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 16),
          ...steps.map((step) => _buildValidationCard(context, step)),
          const SizedBox(height: 24),
          const Text(
            "LOCAL RAG ENGINE PLAYGROUND",
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Color(0xFF64748B),
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 12),
          _buildChatPlayground(context, chatMessages, llmLoaded),
        ],
      ),
    );
  }

  Widget _buildValidationCard(BuildContext context, ValidationStep step) {
    Widget statusIcon;

    switch (step.state) {
      case ValidationState.idle:
        statusIcon = const Icon(Icons.radio_button_unchecked, color: Color(0xFF64748B), size: 20);
        break;
      case ValidationState.validating:
        statusIcon = const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF3B82F6)),
          ),
        );
        break;
      case ValidationState.success:
        statusIcon = const Icon(Icons.check_circle, color: Color(0xFF10B981), size: 22);
        break;
      case ValidationState.failed:
        statusIcon = const Icon(Icons.error, color: Color(0xFFEF4444), size: 22);
        break;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B).withOpacity(0.6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: step.state == ValidationState.success
              ? const Color(0xFF10B981).withOpacity(0.25)
              : step.state == ValidationState.validating
                  ? const Color(0xFF3B82F6).withOpacity(0.25)
                  : const Color(0xFF334155),
          width: 1.2,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2.0),
            child: statusIcon,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: step.state == ValidationState.success ? Colors.white : Colors.white70,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  step.description,
                  style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                ),
                if (step.errorMessage != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFEF4444).withOpacity(0.3)),
                    ),
                    child: Text(
                      step.errorMessage!,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: Color(0xFFFCA5A5),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatPlayground(BuildContext context, List<ChatMessage> messages, bool isLlmLoaded) {
    return Container(
      height: 380,
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF334155), width: 1.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: const Color(0xFF1E293B),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isLlmLoaded ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isLlmLoaded ? "Qwen 1.5B (Active Offline)" : "Qwen 1.5B (Unloaded)",
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFF64748B)),
                    onPressed: () => ref.read(chatProvider.notifier).clearChat(),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.all(16),
                itemCount: messages.length,
                itemBuilder: (context, index) {
                  final msg = messages[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12.0),
                    child: Row(
                      mainAxisAlignment:
                          msg.isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!msg.isUser) ...[
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withOpacity(0.15),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.auto_awesome, size: 14, color: Color(0xFF10B981)),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Column(
                            crossAxisAlignment: msg.isUser
                                ? CrossAxisAlignment.end
                                : CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  color: msg.isUser
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFF1E293B),
                                  borderRadius: BorderRadius.only(
                                    topLeft: const Radius.circular(16),
                                    topRight: const Radius.circular(16),
                                    bottomLeft: Radius.circular(msg.isUser ? 16 : 4),
                                    bottomRight: Radius.circular(msg.isUser ? 4 : 16),
                                  ),
                                ),
                                child: Text(
                                  msg.text,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: msg.isUser ? Colors.white : const Color(0xFFE2E8F0),
                                  ),
                                ),
                              ),
                              if (msg.citation != null) ...[
                                const SizedBox(height: 4),
                                Padding(
                                  padding: const EdgeInsets.only(left: 4.0),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.bookmark_outline, size: 12, color: Color(0xFF64748B)),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          msg.citation!,
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            color: Color(0xFF64748B),
                                            fontWeight: FontWeight.w500,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: const BoxDecoration(
                color: Color(0xFF1E293B),
                border: Border(top: BorderSide(color: Color(0xFF334155))),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _questionController,
                      style: const TextStyle(fontSize: 13.5),
                      decoration: const InputDecoration(
                        hintText: "Ask the offline engine...",
                        hintStyle: TextStyle(color: Color(0xFF64748B)),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(vertical: 8),
                      ),
                      onSubmitted: (val) {
                        ref.read(chatProvider.notifier).sendQuestion(val, null);
                        _questionController.clear();
                        _scrollToBottom();
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send, color: Color(0xFF10B981), size: 20),
                    onPressed: () {
                      final val = _questionController.text;
                      ref.read(chatProvider.notifier).sendQuestion(val, null);
                      _questionController.clear();
                      _scrollToBottom();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- TAB 1: Document Workspace (Phase 1) ---
  Widget _buildDocumentWorkspace(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 900;
        if (isDesktop) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Sidebar Panel (Document List)
              SizedBox(
                width: 250,
                child: _buildDocumentSidebar(context),
              ),
              const VerticalDivider(color: Color(0xFF334155), width: 1),
              // 2. Center Panel (PDF Page Viewer)
              Expanded(
                child: _buildDocumentViewer(context),
              ),
              const VerticalDivider(color: Color(0xFF334155), width: 1),
              // 3. Right Panel (RAG Chat)
              SizedBox(
                width: 380,
                child: _buildWorkspaceChat(context),
              ),
            ],
          );
        } else {
          // Mobile responsive tab stack
          final mobileTab = ref.watch(currentWorkspaceTabProvider);
          return Column(
            children: [
              _buildMobileWorkspaceTabBar(),
              const Divider(color: Color(0xFF334155), height: 1),
              Expanded(
                child: IndexedStack(
                  index: mobileTab,
                  children: [
                    _buildDocumentSidebar(context),
                    _buildDocumentViewer(context),
                    _buildWorkspaceChat(context),
                  ],
                ),
              ),
            ],
          );
        }
      },
    );
  }

  Widget _buildMobileWorkspaceTabBar() {
    final currentTab = ref.watch(currentWorkspaceTabProvider);
    final tabs = ["Files", "Viewer", "Chat"];
    final icons = [Icons.folder_open, Icons.menu_book, Icons.chat_bubble];

    return Row(
      children: List.generate(tabs.length, (index) {
        final isActive = currentTab == index;
        return Expanded(
          child: GestureDetector(
            onTap: () => ref.read(currentWorkspaceTabProvider.notifier).state = index,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: isActive ? const Color(0xFF10B981) : Colors.transparent,
                    width: 2,
                  ),
                ),
                color: isActive ? const Color(0xFF1E293B).withOpacity(0.4) : Colors.transparent,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icons[index],
                    size: 16,
                    color: isActive ? const Color(0xFF10B981) : const Color(0xFF64748B),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tabs[index],
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                      color: isActive ? const Color(0xFF10B981) : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildDocumentSidebar(BuildContext context) {
    final docs = ref.watch(documentListProvider);
    final activeDocId = ref.watch(activeDocumentProvider);

    return Container(
      color: const Color(0xFF0F172A).withOpacity(0.3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Sidebar header with Import PDF button
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  "MY DOCUMENTS",
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF64748B),
                    letterSpacing: 1.1,
                  ),
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.add, color: Color(0xFF10B981), size: 20),
                  tooltip: "Add Document",
                  onSelected: (key) async {
                    if (key == 'upload_local') {
                      await _handleLocalFileUpload(context);
                    } else {
                      await _handleTemplateImport(context, key);
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'upload_local',
                      child: Row(
                        children: [
                          Icon(Icons.upload_file, size: 16, color: Color(0xFF10B981)),
                          SizedBox(width: 8),
                          Text("Upload Custom PDF"),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      value: 'setup_guide',
                      child: Text("Import Template: Setup Guide"),
                    ),
                    const PopupMenuItem(
                      value: 'smart_agreement',
                      child: Text("Import Template: SLA Agreement"),
                    ),
                    const PopupMenuItem(
                      value: 'model_specs',
                      child: Text("Import Template: Model Specs"),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFF334155), height: 1),

          Expanded(
            child: docs.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.folder_open, size: 28, color: Color(0xFF334155)),
                          SizedBox(height: 8),
                          Text(
                            "No PDFs imported.\nClick the '+' icon to select a template.",
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: const Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: docs.length,
                    itemBuilder: (context, idx) {
                      final doc = docs[idx];
                      final isActive = doc.id == activeDocId;

                      return Container(
                        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: isActive ? const Color(0xFF10B981).withOpacity(0.12) : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isActive ? const Color(0xFF10B981).withOpacity(0.3) : Colors.transparent,
                          ),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                          dense: true,
                          leading: Icon(
                            Icons.description_outlined,
                            color: isActive ? const Color(0xFF10B981) : const Color(0xFF64748B),
                            size: 18,
                          ),
                          title: Text(
                            doc.title,
                            style: TextStyle(
                              color: isActive ? Colors.white : const Color(0xFF94A3B8),
                              fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                              fontSize: 12.5,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            "${doc.pageCount} pages",
                            style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                          ),
                          onTap: () {
                            ref.read(activeDocumentProvider.notifier).selectDocument(doc.id);
                            ref.read(currentWorkspaceTabProvider.notifier).state = 1; // Tab 1 = Viewer (on mobile)
                          },
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(
                                  Icons.visibility_outlined,
                                  size: 14,
                                  color: isActive ? const Color(0xFF10B981) : const Color(0xFF64748B),
                                ),
                                tooltip: "Preview",
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                onPressed: () async {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text("Opening '${doc.title}'..."),
                                      duration: const Duration(milliseconds: 1500),
                                      backgroundColor: const Color(0xFF1E293B),
                                    ),
                                  );

                                  try {
                                    final rag = ref.read(ragServiceProvider);
                                    final file = await rag.ensurePdfFileExists(doc);
                                    if (!context.mounted) return;

                                    if (file != null && await file.exists()) {
                                      final result = await OpenFilex.open(file.path);
                                      if (!context.mounted) return;

                                      if (result.type != ResultType.done) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text("Could not open file: ${result.message}"),
                                            backgroundColor: const Color(0xFFEF4444),
                                          ),
                                        );
                                      }
                                    } else {
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text("PDF file does not exist on disk and could not be reconstructed."),
                                          backgroundColor: Color(0xFFEF4444),
                                        ),
                                      );
                                    }
                                  } catch (e) {
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text("Error opening PDF: $e"),
                                        backgroundColor: const Color(0xFFEF4444),
                                      ),
                                    );
                                  }
                                },
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                icon: const Icon(Icons.translate, size: 14, color: Color(0xFF64748B)),
                                tooltip: "Change Language",
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                onPressed: () => _showChangeLanguageDialog(context, doc),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 14, color: Color(0xFF64748B)),
                                tooltip: "Delete",
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                onPressed: () {
                                  if (isActive) {
                                    ref.read(activeDocumentProvider.notifier).selectDocument(null);
                                  }
                                  ref.read(documentListProvider.notifier).deleteDocument(doc.id);
                                },
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  void _showChangeLanguageDialog(BuildContext context, Document doc) {
    String selectedLanguage = doc.language ?? 'eng';

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF1E293B),
              title: const Text("Change OCR Language", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("OCR Language", style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: selectedLanguage,
                    dropdownColor: const Color(0xFF1E293B),
                    decoration: const InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: Color(0xFF0F172A),
                      border: OutlineInputBorder(borderSide: BorderSide(color: Color(0xFF334155))),
                      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Color(0xFF10B981))),
                    ),
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    items: const [
                      DropdownMenuItem(value: 'eng', child: Text("English")),
                      DropdownMenuItem(value: 'hin', child: Text("Hindi")),
                      DropdownMenuItem(value: 'guj', child: Text("Gujarati")),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() {
                          selectedLanguage = val;
                        });
                      }
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  child: const Text("Cancel", style: TextStyle(color: Color(0xFF64748B))),
                  onPressed: () => Navigator.pop(ctx),
                ),
                TextButton(
                  child: const Text("Save", style: TextStyle(color: Color(0xFF10B981), fontWeight: FontWeight.bold)),
                  onPressed: () async {
                    final languageChanged = selectedLanguage != doc.language;

                    Navigator.pop(ctx); // Close settings dialog

                    if (languageChanged) {
                      // Show progress dialog for re-extraction
                      if (!context.mounted) return;
                      showDialog(
                        context: context,
                        barrierDismissible: false,
                        builder: (progressCtx) => const Center(
                          child: Card(
                            color: Color(0xFF1E293B),
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(
                                    valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF10B981)),
                                  ),
                                  SizedBox(height: 16),
                                  Text(
                                    "Re-extracting Document Content...",
                                    style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                                  ),
                                  SizedBox(height: 4),
                                  Text(
                                    "Performing OCR with new language and re-indexing...",
                                    style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );

                      try {
                        final rag = ref.read(ragServiceProvider);
                        // Re-extract document content
                        await rag.reExtractDocument(doc, selectedLanguage);
                        
                        // Reload document list
                        await ref.read(documentListProvider.notifier).loadDocuments();

                        // Refresh active document view if the current document is edited
                        final activeDocId = ref.read(activeDocumentProvider);
                        if (activeDocId == doc.id) {
                          ref.read(activeDocumentProvider.notifier).selectDocument(doc.id);
                        }
                      } catch (e) {
                        print("Error re-extracting document: $e");
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text("Error re-extracting document: $e"),
                            backgroundColor: const Color(0xFFEF4444),
                          ),
                        );
                      } finally {
                        if (context.mounted) {
                          Navigator.of(context, rootNavigator: true).pop(); // Close progress dialog
                        }
                      }
                    }
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildDocumentViewer(BuildContext context) {
    final activeDocId = ref.watch(activeDocumentProvider);
    final docs = ref.watch(documentListProvider);
    final pages = ref.watch(documentPagesProvider);
    final activePageNum = ref.watch(activePageProvider);
    final highlightedChunkId = ref.watch(highlightedChunkProvider);

    if (activeDocId == null || docs.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.menu_book, size: 48, color: Color(0xFF1E293B)),
              SizedBox(height: 16),
              Text(
                "No Document Selected",
                style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white70),
              ),
              SizedBox(height: 6),
              Text(
                "Select a PDF from the sidebar, or import a template to browse pages.",
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: const Color(0xFF64748B)),
              ),
            ],
          ),
        ),
      );
    }

    final Document doc = docs.firstWhere((d) => d.id == activeDocId, orElse: () => docs.first);
    if (pages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    // Safely retrieve current page index
    final currentPageIndex = (activePageNum - 1).clamp(0, pages.length - 1);
    final page = pages[currentPageIndex];



    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Viewer control bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: const Color(0xFF1E293B).withOpacity(0.5),
          child: Row(
            children: [
              const Icon(Icons.menu_book_outlined, size: 16, color: Color(0xFF10B981)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  doc.title,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 12),
              // Page switcher controls
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left, size: 20),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: activePageNum > 1
                        ? () {
                            ref.read(activePageProvider.notifier).state = activePageNum - 1;
                            ref.read(highlightedChunkProvider.notifier).state = null; // clear highlight
                          }
                        : null,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    "Page $activePageNum of ${pages.length}",
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    icon: const Icon(Icons.chevron_right, size: 20),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: activePageNum < pages.length
                        ? () {
                            ref.read(activePageProvider.notifier).state = activePageNum + 1;
                            ref.read(highlightedChunkProvider.notifier).state = null; // clear highlight
                          }
                        : null,
                  ),
                  const SizedBox(width: 12),
                  const SizedBox(
                    height: 16,
                    child: VerticalDivider(color: Color(0xFF334155), width: 1, thickness: 1),
                  ),
                  const SizedBox(width: 12),
                  IconButton(
                    icon: const Icon(Icons.copy_all_outlined, size: 18, color: Color(0xFF10B981)),
                    tooltip: "Copy Page Content",
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: page.content));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Row(
                            children: [
                              const Icon(Icons.check_circle_outline, color: Colors.white, size: 16),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  "Extracted page $activePageNum content copied to clipboard!",
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                          backgroundColor: const Color(0xFF10B981),
                          duration: const Duration(seconds: 2),
                          behavior: SnackBarBehavior.floating,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(color: Color(0xFF334155), height: 1),

        // Display highlighted notification if citation clicked
        if (highlightedChunkId != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: const Color(0xFF10B981).withOpacity(0.08),
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 14, color: Color(0xFF10B981)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    "Showing highlighted source reference context below.",
                    style: TextStyle(fontSize: 11, color: Color(0xFF10B981), fontWeight: FontWeight.w500),
                  ),
                ),
                GestureDetector(
                  onTap: () => ref.read(highlightedChunkProvider.notifier).state = null,
                  child: const Text(
                    "Dismiss",
                    style: TextStyle(fontSize: 11, color: Color(0xFF64748B), decoration: TextDecoration.underline),
                  ),
                ),
              ],
            ),
          ),

        // Display warning banner for low confidence OCR pages
        if (page.confidence != null && page.confidence! < 70.0)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFEF4444).withOpacity(0.10),
              border: const Border(
                bottom: BorderSide(color: Color(0xFFEF4444), width: 1),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning_amber_outlined, size: 16, color: Color(0xFFEF4444)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    "Low OCR confidence (${page.confidence!.toStringAsFixed(1)}%). Some text extraction might be inaccurate.",
                    style: const TextStyle(fontSize: 11.5, color: Color(0xFFEF4444), fontWeight: FontWeight.w500),
                  ),
                ),
              ],
            ),
          ),

        // Scrollable page content container
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: FutureBuilder<List<Chunk>>(
              future: ref.read(databaseProvider).getChunksForDocument(doc.id),
              builder: (context, snapshot) {
                String? chunkText;
                if (highlightedChunkId != null && snapshot.hasData) {
                  final matching = snapshot.data!.where((c) => c.id == highlightedChunkId);
                  if (matching.isNotEmpty) {
                    chunkText = matching.first.chunkText;
                  }
                }
                return _buildPageContent(page.content, chunkText);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPageContent(String content, String? highlightedText) {
    if (highlightedText == null || !content.contains(highlightedText)) {
      return SelectableText(
        content,
        style: const TextStyle(fontSize: 14.5, height: 1.6, color: Color(0xFFE2E8F0)),
      );
    }

    final index = content.indexOf(highlightedText);
    final before = content.substring(0, index);
    final highlighted = content.substring(index, index + highlightedText.length);
    final after = content.substring(index + highlightedText.length);

    return SelectableText.rich(
      TextSpan(
        style: const TextStyle(fontSize: 14.5, height: 1.6, color: Color(0xFFE2E8F0), fontFamily: 'Inter'),
        children: [
          TextSpan(text: before),
          TextSpan(
            text: highlighted,
            style: TextStyle(
              fontSize: 14.5,
              color: Colors.white,
              fontWeight: FontWeight.w600,
              backgroundColor: const Color(0xFF10B981).withOpacity(0.35),
            ),
          ),
          TextSpan(text: after),
        ],
      ),
    );
  }

  Widget _buildWorkspaceChat(BuildContext context) {
    final activeDocId = ref.watch(activeDocumentProvider);
    final chatMessages = ref.watch(chatProvider);
    final isLlmLoaded = ref.watch(llmInferenceProvider).isModelLoaded;

    return Container(
      color: const Color(0xFF0F172A).withOpacity(0.2),
      child: Column(
        children: [
          // Chat title bar info
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: const Color(0xFF1E293B),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isLlmLoaded ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isLlmLoaded ? "Qwen 1.5B (Active Offline)" : "Qwen 1.5B (Unloaded)",
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFF64748B)),
                  onPressed: () => ref.read(chatProvider.notifier).clearChat(),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFF334155), height: 1),

          // Message history list
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              itemCount: chatMessages.length,
              itemBuilder: (context, index) {
                final msg = chatMessages[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12.0),
                  child: Row(
                    mainAxisAlignment:
                        msg.isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!msg.isUser) ...[
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withOpacity(0.15),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.auto_awesome, size: 14, color: Color(0xFF10B981)),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Column(
                          crossAxisAlignment: msg.isUser
                              ? CrossAxisAlignment.end
                              : CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: msg.isUser
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFF1E293B),
                                borderRadius: BorderRadius.only(
                                  topLeft: const Radius.circular(16),
                                  topRight: const Radius.circular(16),
                                  bottomLeft: Radius.circular(msg.isUser ? 16 : 4),
                                  bottomRight: Radius.circular(msg.isUser ? 4 : 16),
                                ),
                              ),
                              child: Text(
                                msg.text,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: msg.isUser ? Colors.white : const Color(0xFFE2E8F0),
                                ),
                              ),
                            ),
                            if (msg.citation != null) ...[
                              const SizedBox(height: 4),
                              Padding(
                                padding: const EdgeInsets.only(left: 4.0),
                                child: InkWell(
                                  onTap: () {
                                    if (msg.citationDocId != null && msg.citationPage != null) {
                                      ref.read(activeDocumentProvider.notifier).selectDocument(msg.citationDocId);
                                      ref.read(activePageProvider.notifier).state = msg.citationPage!;
                                      ref.read(highlightedChunkProvider.notifier).state = msg.citationChunkId;

                                      // On mobile, force-navigate tab index to Viewer (1)
                                      ref.read(currentWorkspaceTabProvider.notifier).state = 1;

                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text("Jumping to Page ${msg.citationPage} in document viewer"),
                                          duration: const Duration(seconds: 1),
                                          backgroundColor: const Color(0xFF10B981),
                                        ),
                                      );
                                    }
                                  },
                                  borderRadius: BorderRadius.circular(4),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.bookmark_outline, size: 12, color: Color(0xFF10B981)),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          msg.citation!,
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            color: Color(0xFF10B981),
                                            fontWeight: FontWeight.w600,
                                            decoration: TextDecoration.underline,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const Divider(color: Color(0xFF334155), height: 1),

          // Message input bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: const BoxDecoration(color: Color(0xFF1E293B)),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _questionController,
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: activeDocId == null
                          ? "Select a document to chat..."
                          : "Ask document AI...",
                      hintStyle: const TextStyle(color: Color(0xFF64748B)),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      enabled: activeDocId != null,
                    ),
                    onSubmitted: (val) {
                      ref.read(chatProvider.notifier).sendQuestion(val, activeDocId);
                      _questionController.clear();
                      _scrollToBottom();
                    },
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.send,
                    color: activeDocId != null ? const Color(0xFF10B981) : const Color(0xFF64748B),
                    size: 18,
                  ),
                  onPressed: activeDocId != null
                      ? () {
                          final val = _questionController.text;
                          ref.read(chatProvider.notifier).sendQuestion(val, activeDocId);
                          _questionController.clear();
                          _scrollToBottom();
                        }
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleLocalFileUpload(BuildContext context) async {
    try {
      final FilePickerResult? result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
        withData: true,
      );

      if (result == null || result.files.isEmpty) {
        return;
      }

      final file = result.files.first;
      final bytes = file.bytes ?? (file.path != null ? await File(file.path!).readAsBytes() : null);

      if (bytes == null) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Failed to read file bytes from selected file."),
            backgroundColor: Color(0xFFEF4444),
          ),
        );
        return;
      }

      // Select OCR Language Dialog
      String selectedLanguage = 'eng';
      bool userCancelled = false;

      if (!context.mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) {
          String tempLang = 'eng';
          return StatefulBuilder(
            builder: (context, setDialogState) {
              return AlertDialog(
                backgroundColor: const Color(0xFF1E293B),
                title: const Text("Select OCR Language", style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      "Choose the primary language of the document for text extraction:",
                      style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: tempLang,
                      dropdownColor: const Color(0xFF1E293B),
                      decoration: const InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: Color(0xFF0F172A),
                        border: OutlineInputBorder(borderSide: BorderSide(color: Color(0xFF334155))),
                        focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Color(0xFF10B981))),
                      ),
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      items: const [
                        DropdownMenuItem(value: 'eng', child: Text("English")),
                        DropdownMenuItem(value: 'hin', child: Text("Hindi")),
                        DropdownMenuItem(value: 'guj', child: Text("Gujarati")),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() {
                            tempLang = val;
                          });
                        }
                      },
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    child: const Text("Cancel", style: TextStyle(color: Color(0xFF64748B))),
                    onPressed: () {
                      userCancelled = true;
                      Navigator.pop(ctx);
                    },
                  ),
                  TextButton(
                    child: const Text("Import", style: TextStyle(color: Color(0xFF10B981), fontWeight: FontWeight.bold)),
                    onPressed: () {
                      selectedLanguage = tempLang;
                      Navigator.pop(ctx);
                    },
                  ),
                ],
              );
            },
          );
        },
      );

      if (userCancelled) {
        return;
      }

      if (!context.mounted) return;
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => const Center(
          child: Card(
            color: Color(0xFF1E293B),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(
                    valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF10B981)),
                  ),
                  SizedBox(height: 16),
                  Text(
                    "Extracting Document Content...",
                    style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                  SizedBox(height: 4),
                  Text(
                    "Parsing text, performing OCR and indexing vectors...",
                    style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      try {
        final rag = ref.read(ragServiceProvider);
        await rag.importCustomPdf(
          title: file.name,
          path: file.path ?? '/DocMind/documents/${file.name}',
          bytes: bytes,
          ocrLanguage: selectedLanguage,
        );
        await ref.read(documentListProvider.notifier).loadDocuments();
      } catch (e) {
        print("Error during custom document import: $e");
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Error parsing document: $e"),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      } finally {
        if (context.mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
      }
    } catch (e) {
      print("Error picking file: $e");
    }
  }

  Future<void> _handleTemplateImport(BuildContext context, String key) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(
        child: Card(
          color: Color(0xFF1E293B),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF10B981)),
                ),
                SizedBox(height: 16),
                Text(
                  "Importing & Indexing PDF...",
                  style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                ),
                SizedBox(height: 4),
                Text(
                  "Generating 384-dim semantic embeddings...",
                  style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    try {
      await ref.read(documentListProvider.notifier).importTemplate(key);
    } catch (e) {
      print("Error importing: $e");
    } finally {
      Navigator.of(context, rootNavigator: true).pop();
    }
  }
}
