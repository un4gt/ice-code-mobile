import 'package:flutter/material.dart';

// The clipboard always uses the source. Only display spans are styled.
TextSpan codeSpans(BuildContext context, String language, String code) {
  if (code.isEmpty || code.length > 16384) return TextSpan(text: code);
  final dark = Theme.of(context).brightness == Brightness.dark;
  final green = dark ? const Color(0xff9ed798) : const Color(0xff17633b);
  final red = dark ? const Color(0xffffa49e) : const Color(0xffb42318);
  final keyword = dark ? const Color(0xffcdb5ff) : const Color(0xff7034a1);
  final number = dark ? const Color(0xff80ceff) : const Color(0xff065d9c);
  final comment = Theme.of(context).colorScheme.onSurfaceVariant;
  final lang = language.toLowerCase();
  if (lang == 'diff' || lang == 'patch') {
    return TextSpan(
      children: [
        for (final line in code.split(RegExp(r'(?<=\n)')))
          if (line.isNotEmpty)
            TextSpan(
              text: line,
              style: TextStyle(
                color: switch (line[0]) {
                  '+' => green,
                  '-' => red,
                  '@' => number,
                  _ => null,
                },
              ),
            ),
      ],
    );
  }
  if (lang == 'terminal') {
    final parts = <TextSpan>[];
    Color? color;
    var start = 0;
    for (final esc in RegExp(r'\x1b\[([\d;]*)m').allMatches(code)) {
      parts.add(
        TextSpan(
          text: code.substring(start, esc.start),
          style: TextStyle(color: color),
        ),
      );
      color = switch (esc[1]!.split(';').last) {
        '31' || '91' => red,
        '32' || '92' => green,
        '34' || '94' => number,
        '35' || '95' => keyword,
        _ => null,
      };
      start = esc.end;
    }
    parts.add(
      TextSpan(
        text: code.substring(start),
        style: TextStyle(color: color),
      ),
    );
    return TextSpan(children: parts);
  }
  if (!_languages.contains(lang)) return TextSpan(text: code);
  final spans = <TextSpan>[];
  var start = 0;
  final hashComments = const {
    'python',
    'py',
    'shell',
    'bash',
    'sh',
    'powershell',
    'ps1',
    'yaml',
    'yml',
    'ruby',
  }.contains(lang);
  final pattern = hashComments ? _hashTokens : _tokens;
  for (final match in pattern.allMatches(code)) {
    final text = match[0]!;
    final color = switch (text[0]) {
      '#' || '/' => comment,
      '"' || "'" || '`' => green,
      _ =>
        _keywords.contains(text)
            ? keyword
            : int.tryParse(text) != null
            ? number
            : null,
    };
    if (color == null) continue;
    if (start != match.start) {
      spans.add(TextSpan(text: code.substring(start, match.start)));
    }
    spans.add(
      TextSpan(
        text: text,
        style: TextStyle(color: color),
      ),
    );
    start = match.end;
  }
  spans.add(TextSpan(text: code.substring(start)));
  return TextSpan(children: spans);
}

const _languages = {
  'dart',
  'json',
  'js',
  'javascript',
  'jsx',
  'ts',
  'tsx',
  'typescript',
  'java',
  'go',
  'python',
  'py',
  'c',
  'cpp',
  'c++',
  'csharp',
  'cs',
  'kotlin',
  'swift',
  'rs',
  'rust',
  'php',
  'ruby',
  'shell',
  'bash',
  'sh',
  'powershell',
  'ps1',
  'yaml',
  'yml',
  'css',
};
const _keywords = {
  'abstract',
  'async',
  'await',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'def',
  'default',
  'do',
  'else',
  'enum',
  'export',
  'extends',
  'false',
  'False',
  'final',
  'fn',
  'for',
  'from',
  'func',
  'function',
  'if',
  'implements',
  'import',
  'in',
  'interface',
  'is',
  'let',
  'match',
  'mut',
  'new',
  'null',
  'None',
  'of',
  'override',
  'package',
  'private',
  'pub',
  'public',
  'return',
  'static',
  'struct',
  'switch',
  'this',
  'throw',
  'true',
  'True',
  'try',
  'type',
  'use',
  'var',
  'void',
  'while',
  'with',
  'yield',
  'int',
  'bool',
  'String',
  'echo',
};
const _common =
    r'''""|"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|`[^`\n]*`|\b\w+\b''';
final _tokens = RegExp(r'//[^\n]*|/\*[\s\S]*?\*/|' + _common);
final _hashTokens = RegExp(r'#[^\n]*|' + _common);
