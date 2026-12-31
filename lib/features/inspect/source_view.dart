import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:re_highlight/styles/github-dark.dart';
import 'package:re_highlight/styles/github.dart';

import '../../app/theme.dart';
import 'source_document.dart';

// Keep keywords distinct from deletion red, including over tinted rows.
final _lightSyntax = {
  ...githubTheme,
  'keyword': const TextStyle(color: Color(0xff7d299f)),
  'type': const TextStyle(color: Color(0xff00655d)),
  'built_in': const TextStyle(color: Color(0xff00655d)),
  'comment': const TextStyle(color: Color(0xff566474)),
  'string': const TextStyle(color: Color(0xff0c603f)),
  'title.function_': const TextStyle(color: Color(0xff954519)),
};
final _darkSyntax = {
  ...githubDarkTheme,
  'keyword': const TextStyle(color: Color(0xffd1afff)),
  'type': const TextStyle(color: Color(0xff70dfce)),
  'built_in': const TextStyle(color: Color(0xff70dfce)),
  'comment': const TextStyle(color: Color(0xff9baabc)),
  'title.function_': const TextStyle(color: Color(0xffffbd81)),
};

class SourceTruncatedIndicator extends StatelessWidget {
  const SourceTruncatedIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '内容已截断',
      triggerMode: TooltipTriggerMode.tap,
      child: SizedBox.square(
        dimension: 48,
        child: Icon(
          Icons.warning_amber_rounded,
          size: 21,
          color: Theme.of(context).brightness == Brightness.dark
              ? Colors.amber.shade300
              : Colors.orange.shade900,
        ),
      ),
    );
  }
}

/// A shared, read-only surface. Both axes scroll the whole document, while
/// the vertical list only lays out visible rows, even in a single large patch.
class SourceView extends StatefulWidget {
  const SourceView.file({
    super.key,
    required String path,
    required this.text,
    this.initialLine,
  }) : file = path,
       header = null;

  const SourceView.diff({
    super.key,
    required this.text,
    required Widget Function(SourceSection) buildHeader,
  }) : file = null,
       initialLine = null,
       header = buildHeader;

  final String text;
  final String? file;
  final int? initialLine;
  final Widget Function(SourceSection)? header;

  @override
  State<SourceView> createState() => _SourceViewState();
}

class _SourceViewState extends State<SourceView> {
  late Future<List<SourceSection>> sections = _load();

  Future<List<SourceSection>> _load() {
    final input = (path: widget.file, text: widget.text);
    if (widget.text.length > 8192) {
      return compute(prepareSource, input, debugLabel: 'Highlight source');
    }
    return SynchronousFuture(prepareSource(input));
  }

  @override
  void didUpdateWidget(SourceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text || widget.file != oldWidget.file) {
      sections = _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<SourceSection>>(
      key: ObjectKey(sections),
      future: sections,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return SingleChildScrollView(child: SelectableText(widget.text));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator.adaptive());
        }
        if (snapshot.data!.isEmpty) {
          return const Center(child: Text('此轮次没有记录到文件变更 Diff'));
        }
        return _SourceRows(
          sections: snapshot.data!,
          initialLine: widget.initialLine,
          header: widget.header,
        );
      },
    );
  }
}

class _SourceRows extends StatefulWidget {
  const _SourceRows({required this.sections, this.initialLine, this.header});

  final List<SourceSection> sections;
  final int? initialLine;
  final Widget Function(SourceSection)? header;

  @override
  State<_SourceRows> createState() => _SourceRowsState();
}

class _SourceRowsState extends State<_SourceRows> {
  final _horizontal = ScrollController();
  ScrollController? _vertical;
  final _rows = <Object>[];
  int _columns = 0;
  int _digits = 3;

  @override
  void initState() {
    super.initState();
    for (final section in widget.sections) {
      if (widget.header != null) _rows.add(section);
      for (final line in section.lines) {
        _rows.add(line);
        final lastNumber = math.max(line.number ?? 0, line.oldNumber ?? 0);
        _digits = math.max(_digits, lastNumber.toString().length);
        var columns = 0;
        for (final unit in line.text.codeUnits) {
          columns += unit == 9
              ? 4
              : unit >= 0x1100
              ? 2
              : 1;
        }
        _columns = math.max(_columns, columns);
      }
    }
  }

  @override
  void dispose() {
    _horizontal.dispose();
    _vertical?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final size = scaler.scale(13);
    final extent = math.max(22.0, size * 1.65);
    final target = widget.initialLine?.clamp(1, _rows.length);
    _vertical ??= ScrollController(
      initialScrollOffset: math.max(0, (target ?? 1) - 4) * extent,
    );
    final diff = widget.header != null;
    final gutter = _digits * size * .65 + 10;
    final contentWidth = _columns * size * .63 + (diff ? 2 : 1) * gutter + 40;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return SingleChildScrollView(
          controller: _horizontal,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: math.max(width, contentWidth),
            child: SelectionArea(
              child: ListView.builder(
                controller: _vertical,
                itemCount: _rows.length,
                itemExtent: diff ? null : extent,
                padding: const EdgeInsets.only(bottom: 16),
                itemBuilder: (context, index) {
                  final row = _rows[index];
                  if (row is SourceSection) {
                    // Keep per-file controls in the viewport when reading long lines.
                    return Align(
                      alignment: Alignment.centerLeft,
                      child: AnimatedBuilder(
                        animation: _horizontal,
                        builder: (_, child) => Padding(
                          padding: EdgeInsets.only(
                            left: _horizontal.hasClients
                                ? _horizontal.offset.clamp(
                                    0.0,
                                    math.max(0.0, contentWidth - width),
                                  )
                                : 0,
                          ),
                          child: child,
                        ),
                        child: SizedBox(
                          width: width,
                          child: widget.header!(row),
                        ),
                      ),
                    );
                  }
                  return _CodeRow(
                    line: row as SourceLine,
                    gutter: gutter,
                    extent: extent,
                    selected: index + 1 == target,
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CodeRow extends StatelessWidget {
  const _CodeRow({
    required this.line,
    required this.gutter,
    required this.extent,
    required this.selected,
  });

  final SourceLine line;
  final double gutter;
  final double extent;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final palette = dark ? _darkSyntax : _lightSyntax;
    final kind = line.kind;
    final added = kind == LineKind.addition;
    final removed = kind == LineKind.deletion;
    final header = kind == LineKind.metadata || kind == LineKind.hunk;
    final focus = dark ? const Color(0xff91bbff) : colors.primary;
    final accent = switch (kind) {
      LineKind.addition =>
        dark ? const Color(0xff50d9a4) : const Color(0xff087a55),
      LineKind.deletion =>
        dark ? const Color(0xffff8796) : const Color(0xffbe2649),
      LineKind.hunk => focus,
      _ => selected ? focus : colors.onSurfaceVariant,
    };
    final background = switch (kind) {
      LineKind.addition => Color(dark ? 0x3310b981 : 0x2110b981),
      LineKind.deletion => Color(dark ? 0x33f43f5e : 0x21f43f5e),
      LineKind.hunk => colors.primary.withValues(alpha: .08),
      _ =>
        selected ? colors.primary.withValues(alpha: .12) : Colors.transparent,
    };
    final style = TextStyle(
      fontFamily: 'monospace',
      fontFamilyFallback: kCjkFontFallback,
      fontSize: 13,
      letterSpacing: 0,
      height: 1.5,
      color: header ? accent : colors.onSurface,
    );

    TextStyle? tokenStyle(SourceToken token, int index) {
      final syntax =
          palette[token.scope] ?? palette[token.scope?.split('.').first];
      final range = line.changedTokens;
      if (range == null || index < range.start || index >= range.end) {
        return syntax;
      }
      return (syntax ?? const TextStyle()).copyWith(
        backgroundColor: added
            ? const Color(0x3910b981)
            : const Color(0x37f43f5e),
      );
    }

    Widget number(int? value) => SizedBox(
      width: gutter,
      child: Text(
        value?.toString() ?? '',
        textAlign: TextAlign.right,
        style: style.copyWith(color: accent, fontSize: 12),
      ),
    );

    return Container(
      height: extent,
      decoration: BoxDecoration(
        color: background,
        border: Border(
          left: BorderSide(
            width: 3,
            color: added || removed || selected ? accent : Colors.transparent,
          ),
        ),
      ),
      child: Row(
        children: [
          if (header)
            const SizedBox(width: 12)
          else
            SelectionContainer.disabled(
              child: Row(
                children: [
                  if (kind != LineKind.source) number(line.oldNumber),
                  number(line.number),
                  SizedBox(
                    width: 22,
                    child: Text(
                      added
                          ? '+'
                          : removed
                          ? '−'
                          : '',
                      textAlign: TextAlign.center,
                      style: style.copyWith(
                        color: accent,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: Text.rich(
              TextSpan(
                style: style,
                text: line.tokens == null
                    ? line.text.replaceAll('\t', '    ')
                    : null,
                children: [
                  for (final (index, token)
                      in (line.tokens ?? const <SourceToken>[]).indexed)
                    TextSpan(
                      text: token.text.replaceAll('\t', '    '),
                      style: tokenStyle(token, index),
                    ),
                ],
              ),
              softWrap: false,
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }
}
