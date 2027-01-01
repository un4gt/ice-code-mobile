import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;

import '../connection/connection.dart';
import '../protocol/snapshots.dart' show preview;
import 'signed_image.dart';
import 'code_text.dart';

class _SourceFence extends md.FencedCodeBlockSyntax {
  final _positions = <md.BlockParser, int>{};

  @override
  md.Node parse(md.BlockParser parser) {
    final line = parser.lines.indexOf(parser.current, _positions[parser] ?? 0);
    _positions[parser] = line + 1;
    final node = super.parse(parser) as md.Element;
    node.attributes['source-line'] = line.toString();
    return node;
  }
}

// Recover the raw source on demand, even when the preview ends mid-fence.
// Nested or indented blocks fall back to the parser only for a complete body.
String? _copySource(
  String source,
  int line,
  String displayed,
  bool incomplete,
) {
  var offset = 0;
  for (var i = 0; i < line; i++) {
    offset = source.indexOf('\n', offset) + 1;
    if (offset == 0) return null;
  }
  final fence = RegExp(
    r' {0,3}(`{3,}|~{3,})[^\n]*\n',
  ).matchAsPrefix(source, offset);
  if (fence != null) {
    final marker = fence[1]!;
    final closing = RegExp(
      '^ {0,3}${marker[0]}{${marker.length},}[ \\t]*\\r?\$',
      multiLine: true,
    );
    final end = closing.allMatches(source, fence.end).firstOrNull;
    if (end != null) {
      final raw = source
          .substring(fence.end, end.start)
          .replaceFirst(RegExp(r'\r?\n$'), '');
      final prefix = incomplete && displayed.endsWith('…')
          ? displayed.substring(0, displayed.length - 1)
          : displayed;
      final normalized = raw.replaceAll('\r\n', '\n');
      if (normalized == prefix ||
          (incomplete && normalized.startsWith(prefix))) {
        return raw;
      }
    }
  }
  return incomplete ? null : displayed;
}

/// Retain only the latest document for each row, even while streaming.
class _MarkdownAstCache {
  static const int maxEntries = 240;
  static final _map = <String, (String, List<md.Node>)>{};

  static List<md.Node> parse(String cacheKey, String source) {
    final hit = _map.remove(cacheKey);
    if (hit != null && hit.$1 == source) {
      _map[cacheKey] = hit;
      return hit.$2;
    }
    final doc = md.Document(
      blockSyntaxes: [_SourceFence()],
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    );
    final nodes = doc.parseLines(const LineSplitterCompat().convert(source));
    if (_map.length >= maxEntries) {
      _map.remove(_map.keys.first);
    }
    _map[cacheKey] = (source, nodes);
    return nodes;
  }
}

class LineSplitterCompat {
  const LineSplitterCompat();
  List<String> convert(String text) =>
      text.replaceAll('\r\n', '\n').split('\n');
}

// Parse before clipping so closing delimiters and link targets outside the
// preview still apply. Only rebuild the path to the cut, never the cached AST.
List<md.Node> _previewNodes(List<md.Node> nodes, int limit) {
  var remaining = limit;

  List<md.Node> take(List<md.Node> siblings) {
    for (var i = 0; i < siblings.length; i++) {
      if (remaining <= 0) return siblings.sublist(0, i);
      final node = siblings[i];
      if (node is md.Text) {
        if (node.text.length > remaining) {
          return [...siblings.take(i), md.Text(preview(node.text, remaining))];
        }
        remaining -= node.text.length;
      } else if (node is md.Element) {
        final children = node.children;
        if (children != null) {
          final visible = take(children);
          if (!identical(visible, children)) {
            return [
              ...siblings.take(i),
              md.Element(node.tag, visible, node.attributes),
            ];
          }
        }
        // Empty elements, images and short link labels also consume space.
        remaining -= 1;
        remaining -= node.attributes['src']?.length ?? 0;
        remaining -= node.attributes['href']?.length ?? 0;
      }
    }
    return siblings;
  }

  return take(nodes);
}

class IceMarkdownBody extends StatefulWidget {
  static const bodyStyle = TextStyle(fontSize: 16, height: 23 / 16);

  const IceMarkdownBody({
    super.key,
    required this.cacheKey,
    required this.markdown,
    this.previewLimit,
    this.incomplete = false,
    this.sourceText,
    this.connection,
    this.threadId,
    this.onOpenWorkspaceFile,
  });

  final String cacheKey;
  final String markdown;
  final int? previewLimit;
  final bool incomplete;
  final String? sourceText;
  final Connection? connection;
  final String? threadId;
  final ValueChanged<String>? onOpenWorkspaceFile;

  @override
  State<IceMarkdownBody> createState() => _IceMarkdownBodyState();
}

class _IceMarkdownBodyState extends State<IceMarkdownBody> {
  final _links = <TapGestureRecognizer>[];

  TapGestureRecognizer _link(VoidCallback onTap) {
    final recognizer = TapGestureRecognizer()..onTap = onTap;
    _links.add(recognizer);
    return recognizer;
  }

  void _clearLinks() {
    for (final link in _links) {
      link.dispose();
    }
    _links.clear();
  }

  @override
  void dispose() {
    _clearLinks();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clearLinks();
    final document = _MarkdownAstCache.parse(widget.cacheKey, widget.markdown);
    final limit = widget.previewLimit;
    final nodes = limit == null ? document : _previewNodes(document, limit);
    if (nodes.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < nodes.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          _buildBlock(context, nodes[i]),
        ],
      ],
    );
  }

  Widget _buildBlock(BuildContext context, md.Node node) {
    final colors = Theme.of(context).colorScheme;
    if (node is md.Text) {
      return SelectableText(node.text, style: IceMarkdownBody.bodyStyle);
    }
    if (node is! md.Element) return const SizedBox.shrink();

    switch (node.tag) {
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        final size = switch (node.tag) {
          'h1' => 21.0,
          'h2' => 19.0,
          'h3' => 17.0,
          _ => 15.0,
        };
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: SelectableText.rich(
            TextSpan(
              style: TextStyle(
                fontSize: size,
                fontWeight: FontWeight.w700,
                height: 1.4,
                color: colors.onSurface,
              ),
              children: _inlineSpans(context, node.children ?? const []),
            ),
          ),
        );

      case 'p':
        final children = node.children ?? const [];
        if (children.length == 1 &&
            children.first is md.Element &&
            (children.first as md.Element).tag == 'img') {
          return _buildImage(context, children.first as md.Element);
        }
        if (children.whereType<md.Element>().any((el) => el.tag == 'img')) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: _buildMixedFlow(context, children),
          );
        }
        return SelectableText.rich(
          TextSpan(
            style: IceMarkdownBody.bodyStyle.copyWith(color: colors.onSurface),
            children: _inlineSpans(context, children),
          ),
        );

      case 'pre':
        String codeText = node.textContent;
        String language = '';
        if (node.children?.isNotEmpty == true &&
            node.children!.first is md.Element) {
          final codeEl = node.children!.first as md.Element;
          codeText = codeEl.textContent;
          final cls = codeEl.attributes['class'] ?? '';
          if (cls.startsWith('language-')) {
            language = cls.substring('language-'.length);
          }
        }
        if (codeText.endsWith('\n')) {
          codeText = codeText.substring(0, codeText.length - 1);
        }
        final line = int.tryParse(node.attributes['source-line'] ?? '');
        return _CodeBlockCard(
          language: language,
          code: codeText,
          copySource: () {
            final sourceText = widget.sourceText;
            if (widget.incomplete && sourceText == null) return null;
            final incomplete = widget.incomplete || widget.previewLimit != null;
            if (line == null) return incomplete ? null : codeText;
            return _copySource(
              sourceText ?? widget.markdown,
              line,
              codeText,
              incomplete,
            );
          },
        );

      case 'blockquote':
        return Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: colors.primary, width: 3)),
            color: colors.surfaceContainer.withValues(alpha: 0.55),
          ),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final child in node.children ?? const <md.Node>[])
                _buildBlock(context, child),
            ],
          ),
        );

      case 'ul':
      case 'ol':
        final ordered = node.tag == 'ol';
        final items = (node.children ?? const [])
            .whereType<md.Element>()
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < items.length; i++)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: ordered ? 24 : 12,
                    child: Text(
                      ordered ? '${i + 1}.' : '•',
                      style: IceMarkdownBody.bodyStyle.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: _buildMixedFlow(
                        context,
                        items[i].children ?? [md.Text(items[i].textContent)],
                      ),
                    ),
                  ),
                ],
              ),
          ],
        );

      case 'table':
        return _buildTable(context, node);

      case 'hr':
        return Divider(color: colors.outlineVariant, height: 18);

      case 'img':
        return _buildImage(context, node);

      default:
        return SelectableText.rich(
          TextSpan(
            style: IceMarkdownBody.bodyStyle.copyWith(color: colors.onSurface),
            children: _inlineSpans(
              context,
              node.children ?? [md.Text(node.textContent)],
            ),
          ),
        );
    }
  }

  static const _blockTags = <String>{
    'img',
    'p',
    'ul',
    'ol',
    'pre',
    'blockquote',
    'table',
    'hr',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
  };

  /// Groups consecutive inline AST nodes (e.g. inside tight `<li>` items) into
  /// a single rich paragraph while rendering nested block elements (`<p>`,
  /// `<ul>`, `<pre>`) as block widgets.
  List<Widget> _buildMixedFlow(BuildContext context, List<md.Node> nodes) {
    final colors = Theme.of(context).colorScheme;
    final out = <Widget>[];
    final inlineBuf = <md.Node>[];

    void flushInline() {
      if (inlineBuf.isEmpty) return;
      final spans = _inlineSpans(context, List<md.Node>.of(inlineBuf));
      inlineBuf.clear();
      if (spans.isEmpty) return;
      out.add(
        SelectableText.rich(
          TextSpan(
            style: IceMarkdownBody.bodyStyle.copyWith(color: colors.onSurface),
            children: spans,
          ),
        ),
      );
    }

    for (final n in nodes) {
      if (n is md.Element && _blockTags.contains(n.tag)) {
        flushInline();
        if (out.isNotEmpty) out.add(const SizedBox(height: 4));
        out.add(_buildBlock(context, n));
      } else {
        inlineBuf.add(n);
      }
    }
    flushInline();
    return out;
  }

  Widget _buildImage(BuildContext context, md.Element img) {
    final src = img.attributes['src']?.trim() ?? '';
    final alt = img.attributes['alt']?.trim() ?? '图片';
    final colors = Theme.of(context).colorScheme;
    if (src.isEmpty) return const SizedBox.shrink();
    final connection = widget.connection;
    final threadId = widget.threadId;
    if (connection != null && connection.canReadFiles && threadId != null) {
      final path = connection.workspace.mediaPath(
        threadId,
        _decodeFilePath(src),
      );
      if (path != null) {
        return SignedImageTile(
          connection: connection,
          threadId: threadId,
          workspacePath: path,
          label: alt,
        );
      }
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.image_outlined, size: 17, color: colors.onSurfaceVariant),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              '$alt ($src)',
              style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTable(BuildContext context, md.Element table) {
    final colors = Theme.of(context).colorScheme;
    final rows = <List<md.Element>>[];
    for (final section in table.children ?? const <md.Node>[]) {
      if (section is md.Element &&
          (section.tag == 'thead' || section.tag == 'tbody')) {
        for (final tr in section.children ?? const <md.Node>[]) {
          if (tr is md.Element && tr.tag == 'tr') {
            rows.add(
              (tr.children ?? const <md.Node>[])
                  .whereType<md.Element>()
                  .toList(),
            );
          }
        }
      } else if (section is md.Element && section.tag == 'tr') {
        rows.add(
          (section.children ?? const <md.Node>[])
              .whereType<md.Element>()
              .toList(),
        );
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    final colCount = rows.fold<int>(
      0,
      (maxCols, r) => r.length > maxCols ? r.length : maxCols,
    );
    if (colCount == 0) return const SizedBox.shrink();

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder.symmetric(
            inside: BorderSide(color: colors.outlineVariant, width: 0.7),
          ),
          children: [
            for (var rIdx = 0; rIdx < rows.length; rIdx++)
              TableRow(
                decoration: rIdx == 0
                    ? BoxDecoration(color: colors.surfaceContainer)
                    : null,
                children: [
                  for (var cIdx = 0; cIdx < colCount; cIdx++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: cIdx < rows[rIdx].length
                          ? SelectableText.rich(
                              TextSpan(
                                children: _inlineSpans(
                                  context,
                                  rows[rIdx][cIdx].children ?? const [],
                                ),
                              ),
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: rIdx == 0
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  List<InlineSpan> _inlineSpans(BuildContext context, List<md.Node> nodes) {
    final colors = Theme.of(context).colorScheme;
    final spans = <InlineSpan>[];
    for (final node in nodes) {
      if (node is md.Text) {
        spans.add(TextSpan(text: node.text));
      } else if (node is md.Element) {
        switch (node.tag) {
          case 'strong':
            spans.add(
              TextSpan(
                style: const TextStyle(fontWeight: FontWeight.w700),
                children: _inlineSpans(context, node.children ?? const []),
              ),
            );
          case 'em':
            spans.add(
              TextSpan(
                style: const TextStyle(fontStyle: FontStyle.italic),
                children: _inlineSpans(context, node.children ?? const []),
              ),
            );
          case 'del':
            spans.add(
              TextSpan(
                style: const TextStyle(decoration: TextDecoration.lineThrough),
                children: _inlineSpans(context, node.children ?? const []),
              ),
            );
          case 'code':
            final code = node.textContent;
            final looksLikeFile =
                widget.onOpenWorkspaceFile != null &&
                _isLikelyRelativeFilePath(code);
            spans.add(
              TextSpan(
                text: code,
                recognizer: looksLikeFile
                    ? _link(() => widget.onOpenWorkspaceFile?.call(code))
                    : null,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 13.8,
                  backgroundColor: colors.surfaceContainer,
                  color: looksLikeFile ? colors.primary : colors.onSurface,
                  decoration: looksLikeFile ? TextDecoration.underline : null,
                ),
              ),
            );
          case 'a':
            final href = node.attributes['href']?.trim() ?? '';
            final label = node.textContent.isEmpty ? href : node.textContent;
            spans.add(
              TextSpan(
                text: label,
                style: TextStyle(
                  color: colors.primary,
                  decoration: TextDecoration.underline,
                ),
                recognizer: _link(() => _handleLinkTap(context, href)),
              ),
            );
          case 'img':
            spans.add(TextSpan(text: node.attributes['alt'] ?? '图片'));
          case 'br':
            spans.add(const TextSpan(text: '\n'));
          default:
            spans.addAll(_inlineSpans(context, node.children ?? const []));
        }
      }
    }
    return spans;
  }

  static bool _isLikelyRelativeFilePath(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('http://') ||
        trimmed.startsWith('https://')) {
      return false;
    }
    final clean = _stripLineAnchor(trimmed);
    return !clean.contains('\n') &&
        !clean.contains('..') &&
        RegExp(r'\.[a-zA-Z0-9]{1,8}$').hasMatch(clean);
  }

  static String _stripLineAnchor(String raw) {
    final hash = raw.indexOf('#');
    final base = hash >= 0 ? raw.substring(0, hash) : raw;
    return base.replaceFirst(RegExp(r':\d+(?::\d+)?$'), '');
  }

  String _decodeFilePath(String href) {
    var clean = href.startsWith('file:///') ? href.substring(7) : href;
    if (RegExp(r'^/[a-zA-Z]:/').hasMatch(clean)) clean = clean.substring(1);
    try {
      return Uri.decodeComponent(clean);
    } on FormatException {
      return clean;
    } on ArgumentError {
      return clean;
    }
  }

  void _handleLinkTap(BuildContext context, String href) {
    if (href.isEmpty) return;
    if (!href.startsWith('http://') &&
        !href.startsWith('https://') &&
        !href.startsWith('mailto:')) {
      final clean = _decodeFilePath(href);
      final onOpenWorkspaceFile = widget.onOpenWorkspaceFile;
      if (onOpenWorkspaceFile != null &&
          !clean.startsWith('#') &&
          (!_stripLineAnchor(clean).contains(':') ||
              RegExp(r'^[A-Za-z]:[\\/]').hasMatch(clean))) {
        onOpenWorkspaceFile(clean);
        return;
      }
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('外部链接'),
        content: SelectableText(
          '$href\n\n为保护会话凭据安全，应用不会携带配对 Cookie 访问外部链接。你可以复制地址后在系统浏览器中打开。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
          FilledButton.tonal(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: href));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('已复制链接地址')));
            },
            child: const Text('复制链接'),
          ),
        ],
      ),
    );
  }
}

class _CodeBlockCard extends StatelessWidget {
  const _CodeBlockCard({
    required this.language,
    required this.code,
    required this.copySource,
  });
  final String? Function() copySource;
  final String language;
  final String code;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 6, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    language.isEmpty ? 'code' : language,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w600,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () async {
                    final original = copySource();
                    if (original == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('代码尚不完整，请展开或加载完整内容后再复制')),
                      );
                      return;
                    }
                    await Clipboard.setData(ClipboardData(text: original));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('已复制代码（保留原始字符）'),
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 15),
                  label: const Text('复制', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(12),
            child: SelectableText.rich(
              codeSpans(context, language, code),
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 13.2,
                height: 1.5,
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
