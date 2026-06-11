
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:docmind/main.dart';

void main() {
  testWidgets('DocMind App Onboarding Smoke Test', (WidgetTester tester) async {
    // Build our app and trigger a frame
    await tester.pumpWidget(
      const ProviderScope(
        child: DocMindApp(),
      ),
    );

    // Verify that our onboarding screen title and checklist headers render correctly
    expect(find.text('DocMind Suite'), findsOneWidget);
    expect(find.text('FOUNDATION CHECKLIST'), findsOneWidget);
  });
}
