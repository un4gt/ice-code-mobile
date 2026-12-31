import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/app/theme.dart';
import 'package:ice_code_mobile/features/inspect/diff_sheet.dart';
import 'package:ice_code_mobile/features/inspect/source_document.dart';
import 'package:ice_code_mobile/features/inspect/workspace_files_sheet.dart';
import 'package:ice_code_mobile/protocol/models.dart';

import 'chat_surface_test.dart' show SurfaceConnection;

const _code = 'const title = "你好"; // test';
const _patch =
    '--- a/demo.ts\r\n+++ b/demo.ts\r\n@@ -8,2 +20,2 @@\r\n'
    '-const title = "old";\r\n+$_code\r\n return title;';

class _PreviewConnection extends SurfaceConnection {
  @override
  Future<WorkspaceFilePreview> previewWorkspaceFile({
    required String projectId,
    String? targetThreadId,
    required String path,
  }) async {
    return WorkspaceFilePreview(
      path: path,
      text: '$_code\r\n${'\n' * 100}const value = 42;',
      byteLen: 160,
      truncated: false,
    );
  }

  @override
  Future<TurnDiffResult> fetchTurnDiff({
    required String targetThreadId,
    required int turnCount,
    bool fullThread = false,
  }) async {
    return TurnDiffResult(
      threadId: targetThreadId,
      fromTurnCount: 0,
      toTurnCount: turnCount,
      diff: 'diff --git a/demo.ts b/demo.ts\r\n$_patch',
    );
  }
}

Set<Color> _tokenColors(WidgetTester tester, String line) {
  final text = tester.widget<Text>(find.text(line));
  final span = text.textSpan! as TextSpan;
  return span.children!
      .map((child) => child.style?.color)
      .whereType<Color>()
      .toSet();
}

void main() {
  test('补丁分文件识别语言，区分文件头与行内运算符，保留新旧行号和跨行注释', () {
    const other =
        'diff --git a/foo.py b/foo.py\n@@ -1 +1 @@\n-return 1\n+return 2';
    final sections = prepareSource((
      path: null,
      text:
          'diff --git a/demo.ts b/demo.ts\r\n$_patch\r\n'
          '@@ -44 +60,2 @@\n--- counter;\n+++ counter;\n+const n = 3;\n$other',
    ));
    expect(sections.map((file) => file.file), ['demo.ts', 'foo.py']);
    final rows = sections.first.lines;
    expect(rows.first.kind, LineKind.metadata);
    expect(rows[1].kind, LineKind.metadata);
    expect(rows[3].oldNumber, 8);
    expect(rows[3].number, isNull);
    expect(rows[4].number, 20);
    expect(rows[5].oldNumber, 9);
    expect(rows[5].number, 21);
    expect(rows[7].kind, LineKind.deletion);
    expect(rows[8].kind, LineKind.addition);
    expect(rows[9].number, 61);
    expect(sections.last.lines.last.tokens!.first.scope, 'keyword');
    final replacement = sections.last.lines.last;
    final change = replacement.changedTokens!;
    expect(
      replacement.tokens!
          .sublist(change.start, change.end)
          .map((token) => token.text)
          .join(),
      '2',
    );
    expect(prepareSource((path: null, text: _patch)).single.file, 'demo.ts');
    final source = prepareSource((
      path: 'src/demo.DART',
      text: '/* a\nb */\nconst a = 1;',
    ));
    expect(source.single.lines[1].tokens!.first.scope, 'comment');
    expect(source.single.lines.last.tokens!.first.scope, 'keyword');
  });

  test('过长的单行保留原文，后续行仍可着色，未知文件保持纯文本', () {
    final generated = 'x' * 70000;
    final code = 'const n = 0;\n$generated\nconst flag = true;';
    final file = prepareSource((path: 'lib/test.tsx', text: code)).single;
    expect(file.lines[1].tokens, isNull);
    expect(file.lines[1].text, generated);
    expect(file.lines.last.tokens!.first.scope, 'keyword');
    expect(file.raw, code);
    final plain = prepareSource((path: 'demo.unknown', text: _code)).single;
    expect(plain.lines.single.tokens, isNull);
    expect(plain.lines.single.text, _code);
  });

  testWidgets('文件预览随主题切换语法色，深链接滚到目标行，按需构建可见行', (tester) async {
    final connection = _PreviewConnection();
    addTearDown(connection.dispose);
    Future<void> open(Brightness brightness, {int? line}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: iceTheme(brightness),
          home: WorkspaceFilesPage(
            key: ValueKey(line),
            connection: connection,
            projectId: 'p0',
            initialFilePath: 'src/demo.ts',
            initialLine: line,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open(Brightness.light);
    expect(find.textContaining('只读预览'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byTooltip('复制文件内容'),
      ),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(find.text(_code)).dy,
      closeTo(tester.getBottomLeft(find.byType(AppBar)).dy, 3),
    );
    final light = _tokenColors(tester, _code);
    expect(light.length, greaterThanOrEqualTo(3));
    expect(find.text('const value = 42;'), findsNothing);
    await open(Brightness.dark);
    expect(_tokenColors(tester, _code), isNot(equals(light)));
    await open(Brightness.dark, line: 102);
    expect(
      _tokenColors(tester, 'const value = 42;').length,
      greaterThanOrEqualTo(2),
    );
    expect(find.text(_code), findsNothing);
  });

  testWidgets('Diff 在增删行内着色，复制仍保留补丁符号和原换行', (tester) async {
    final connection = _PreviewConnection();
    addTearDown(connection.dispose);
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = call.arguments['text'];
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: DiffViewerSheet(
          connection: connection,
          threadId: 't0',
          turnCount: 2,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_tokenColors(tester, _code).length, greaterThanOrEqualTo(3));
    expect(
      _tokenColors(tester, 'const title = "old";').length,
      greaterThanOrEqualTo(2),
    );
    await tester.tap(find.byTooltip('复制此文件补丁'));
    await tester.pump();
    expect(copied, _patch);
  });
}
