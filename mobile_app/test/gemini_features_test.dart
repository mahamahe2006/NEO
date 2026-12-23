import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neo_ai/core/theme/neo_theme.dart';
import 'package:neo_ai/features/chat/widgets/neo_markdown_text.dart';
import 'package:neo_ai/services/api/chat_api_service.dart';

void main() {
  test('cleanMarkdownReply preserves Markdown while stripping think/action tags', () {
    const String raw = '''
<think>hidden reasoning</think>
# Exam Plan

- Revise **Tamil**
- Practice code

| Topic | Time |
| --- | --- |
| Essay | 1h |

```python
print("hello")
```
[[ACTION:{"name":"open_url"}]]''';

    final String md = ChatApiService.cleanMarkdownReply(raw);
    expect(md, contains('# Exam Plan'));
    expect(md, contains('- Revise **Tamil**'));
    expect(md, contains('| Topic | Time |'));
    expect(md, contains('```python\nprint("hello")\n```'));
    expect(md.contains('hidden reasoning'), isFalse);
    expect(md.contains('ACTION:'), isFalse);

    final String spoken = ChatApiService.cleanDisplayReply(raw);
    expect(spoken.contains('\n'), isFalse);
  });

  testWidgets(
    'NeoMarkdownText renders headings, lists, tables, and copyable code blocks',
    (WidgetTester tester) async {
      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (MethodCall call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map<dynamic, dynamic>)['text'] as String?;
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      const String sample = '''
## Python Example

- Step **one**
- Step two

| File | Role |
| --- | --- |
| app.dart | Router |

```python
def greet():
    return "hi"
```
''';

      await tester.pumpWidget(
        MaterialApp(
          theme: NeoTheme.lightTheme,
          home: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: NeoMarkdownText(data: sample),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Python Example'), findsOneWidget);
      expect(find.text('•'), findsNWidgets(2));
      expect(find.text('File'), findsOneWidget);
      expect(find.text('Router'), findsOneWidget);
      expect(find.text('python'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);

      await tester.tap(find.text('Copy'));
      await tester.pump();
      expect(copiedText, 'def greet():\n    return "hi"');
      expect(find.text('Copied'), findsOneWidget);

      // Flush the 2s "Copied" feedback timer cleanly before teardown.
      await tester.pump(const Duration(seconds: 2));
    },
  );
}
