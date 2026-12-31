import 'package:path/path.dart' as path;
import 'package:re_highlight/languages/all.dart';
import 'package:re_highlight/re_highlight.dart';

enum LineKind { source, context, addition, deletion, hunk, metadata }

typedef SourceToken = ({String text, String? scope});

class SourceLine {
  SourceLine(this.text, this.kind, {this.oldNumber, this.number});

  final String text;
  final LineKind kind;
  final int? oldNumber;
  final int? number;
  List<SourceToken>? tokens;
  ({int start, int end})? changedTokens;
}

class SourceSection {
  SourceSection(this.file, this.raw, this.lines);

  final String file;
  final String raw;
  final List<SourceLine> lines;
}

final _syntax = Highlight()..registerLanguages(builtinAllLanguages);

String? _language(String file) {
  final name = path.posix.basename(file.replaceAll('\\', '/')).toLowerCase();
  final extension = name.split('.').last;
  final language = switch (extension) {
    'js' || 'jsx' || 'mjs' || 'cjs' => 'javascript',
    'ts' || 'tsx' || 'mts' || 'cts' => 'typescript',
    'kt' || 'kts' => 'kotlin',
    'rs' => 'rust',
    'py' || 'pyi' => 'python',
    'cs' => 'csharp',
    'h' || 'cc' || 'cxx' || 'hpp' => 'cpp',
    'sh' || 'zsh' => 'bash',
    'ps1' || 'psm1' => 'powershell',
    'jsonc' || 'jsonl' => 'json',
    'toml' => 'ini',
    'yml' => 'yaml',
    'md' || 'mdx' => 'markdown',
    'htm' || 'html' || 'svg' || 'xaml' => 'xml',
    'patch' => 'diff',
    _ => extension,
  };
  return _syntax.getLanguage(language) == null ? null : language;
}

/// Keep the grammar's multiline state, but only build Flutter spans for
/// visible lines. The token scopes are independent of the current theme.
class _LineRenderer implements HighlightRenderer {
  final lines = <List<SourceToken>>[[]];
  final _scopes = <String?>[];

  @override
  void openNode(DataNode node) => _scopes.add(node.scope ?? _scopes.lastOrNull);

  @override
  void closeNode(DataNode node) => _scopes.removeLast();

  @override
  void addText(String text) {
    final parts = text.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) lines.add([]);
      if (parts[i].isNotEmpty) {
        lines.last.add((text: parts[i], scope: _scopes.lastOrNull));
      }
    }
  }
}

void _highlight(List<SourceLine> lines, String? language) {
  if (language == null || lines.isEmpty) return;
  // Bound tokenization for generated/minified files without losing any text.
  const maxBatch = 65536;
  var start = 0;
  while (start < lines.length) {
    var end = start;
    var length = 0;
    while (end < lines.length && length + lines[end].text.length < maxBatch) {
      length += lines[end++].text.length + 1;
    }
    if (start == end) {
      start++;
      continue;
    }
    final code = lines.getRange(start, end).map((line) => line.text).join('\n');
    final renderer = _LineRenderer();
    try {
      _syntax.highlight(code: code, language: language).render(renderer);
      if (renderer.lines.length == end - start) {
        for (var i = start; i < end; i++) {
          final tokens = renderer.lines[i - start];
          if (tokens.isNotEmpty &&
              tokens.map((t) => t.text).join() == lines[i].text) {
            lines[i].tokens = tokens;
          }
        }
      }
    } catch (_) {
      // A grammar failure must never hide the source or block the next batch.
    }
    start = end;
  }
}

// Pair equal-sized replacement blocks only. Unequal blocks keep their line
// backgrounds without guessing which insert corresponds to which deletion.
void _markReplacements(List<SourceLine> lines) {
  var index = 0;
  while (index < lines.length) {
    if (lines[index].kind != LineKind.deletion) {
      index++;
      continue;
    }
    final start = index;
    while (index < lines.length && lines[index].kind == LineKind.deletion) {
      index++;
    }
    final added = index;
    while (index < lines.length && lines[index].kind == LineKind.addition) {
      index++;
    }
    if (added - start != index - added) continue;
    for (var i = 0; i < added - start; i++) {
      final before = lines[start + i];
      final after = lines[added + i];
      final oldTokens = before.tokens;
      final newTokens = after.tokens;
      if (oldTokens == null || newTokens == null) continue;
      var prefix = 0;
      var oldEnd = oldTokens.length;
      var newEnd = newTokens.length;
      while (prefix < oldEnd &&
          prefix < newEnd &&
          oldTokens[prefix].text == newTokens[prefix].text) {
        prefix++;
      }
      while (oldEnd > prefix &&
          newEnd > prefix &&
          oldTokens[oldEnd - 1].text == newTokens[newEnd - 1].text) {
        oldEnd--;
        newEnd--;
      }
      if (prefix == 0 &&
          oldEnd == oldTokens.length &&
          newEnd == newTokens.length) {
        continue;
      }
      before.changedTokens = (start: prefix, end: oldEnd);
      after.changedTokens = (start: prefix, end: newEnd);
    }
  }
}

final _hunk = RegExp(r'^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@');

SourceSection _patchSection(String file, String raw) {
  final lines = <SourceLine>[];
  final previous = <SourceLine>[];
  final current = <SourceLine>[];
  final language = _language(file);
  int? oldNumber;
  int? number;

  void flushHunk() {
    if (previous.any((line) => line.kind == LineKind.deletion)) {
      _highlight(previous, language);
    }
    _highlight(current, language);
    previous.clear();
    current.clear();
  }

  final patch = raw.replaceAll('\r\n', '\n').split('\n');
  if (patch.last.isEmpty) patch.removeLast();
  for (final text in patch) {
    final hunk = _hunk.firstMatch(text);
    if (hunk != null) {
      flushHunk();
      oldNumber = int.tryParse(hunk[1]!);
      number = int.tryParse(hunk[2]!);
      lines.add(SourceLine(text, LineKind.hunk));
      continue;
    }
    final inHunk = number != null && oldNumber != null;
    final kind = switch (text.isEmpty ? '' : text[0]) {
      '+' when inHunk || !text.startsWith('+++ ') => LineKind.addition,
      '-' when inHunk || !text.startsWith('--- ') => LineKind.deletion,
      ' ' || '' when inHunk => LineKind.context,
      _ => LineKind.metadata,
    };
    if (kind == LineKind.metadata) {
      lines.add(SourceLine(text, kind));
      continue;
    }
    final line = SourceLine(
      text.isEmpty ? '' : text.substring(1),
      kind,
      oldNumber: kind == LineKind.addition ? null : oldNumber,
      number: kind == LineKind.deletion ? null : number,
    );
    lines.add(line);
    if (kind != LineKind.addition) previous.add(line);
    if (kind != LineKind.deletion) current.add(line);
    if (oldNumber != null && kind != LineKind.addition) oldNumber++;
    if (number != null && kind != LineKind.deletion) number++;
  }
  flushHunk();
  _markReplacements(lines);
  return SourceSection(file, raw, lines);
}

/// A null path denotes a unified diff. Clipboard actions use the original
/// strings, never reconstructed tokens, display indentation, or line numbers.
List<SourceSection> prepareSource(({String? path, String text}) input) {
  final file = input.path;
  if (file != null) {
    final lines = [
      for (final (i, text)
          in input.text.replaceAll('\r\n', '\n').split('\n').indexed)
        SourceLine(text, LineKind.source, number: i + 1),
    ];
    _highlight(lines, _language(file));
    return [SourceSection(file, input.text, lines)];
  }

  const suffix = '\n\n[truncated]';
  final raw = input.text.endsWith(suffix)
      ? input.text.substring(0, input.text.length - suffix.length)
      : input.text;
  if (raw.trim().isEmpty) return [];
  final sections = <SourceSection>[];
  final headers = RegExp(r'^diff --git (.*)\r?$', multiLine: true);
  var start = 0;
  String? name;
  void flush(int end) {
    if (end <= start) return;
    final body = raw.substring(start, end);
    final paths = RegExp(
      r'^--- (?:a/)?([^\r\n\t]+)(?:\t[^\n]*)?\r?\n\+\+\+ (?:b/)?([^\r\n\t]+)',
      multiLine: true,
    );
    final header = name == null ? paths.firstMatch(body) : null;
    final filePath =
        name ??
        (header?.group(2) == '/dev/null' ? header?.group(1) : header?.group(2));
    sections.add(_patchSection(filePath ?? '变更补丁', body));
  }

  for (final match in headers.allMatches(raw)) {
    flush(match.start);
    name = match[1]!.split(' b/').last.trim();
    start = match.end;
    if (raw.startsWith('\r', start)) start++;
    if (raw.startsWith('\n', start)) start++;
  }
  flush(raw.length);
  return sections;
}
