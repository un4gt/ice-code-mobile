import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/i18n.dart';
import '../../connection/connection.dart';
import '../../protocol/session.dart';
import '../../protocol/snapshots.dart';

void openLocalText(BuildContext context, String title, String text) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(
          title: Text(title),
          actions: [
            IconButton(
              tooltip: '复制全文',
              onPressed: () => Clipboard.setData(ClipboardData(text: text)),
              icon: const Icon(Icons.copy_rounded),
            ),
          ],
        ),
        body: SafeArea(child: LongTextView(text: text)),
      ),
    ),
  );
}

class LongTextView extends StatelessWidget {
  const LongTextView({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    const size = 8192;
    int boundary(int offset) {
      if (offset >= text.length) return text.length;
      if (offset == 0) return 0;
      // Prefer a nearby line break without scanning the entire document.
      final start = offset - 1024;
      final newline = text.substring(start, offset).lastIndexOf('\n');
      if (newline >= 0) return start + newline + 1;
      final last = text.codeUnitAt(offset - 1);
      if (last == 13 && text.codeUnitAt(offset) == 10) return offset - 1;
      return last >= 0xd800 && last <= 0xdbff ? offset - 1 : offset;
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: (text.length + size - 1) ~/ size,
      itemBuilder: (_, i) => SelectableText(
        text.substring(boundary(i * size), boundary((i + 1) * size)),
        style: const TextStyle(fontFamily: 'monospace', height: 1.45),
      ),
    );
  }
}

/// Keep large fields out of the live transcript and lay out only visible text.
class TurnItemPage extends StatefulWidget {
  const TurnItemPage({
    super.key,
    required this.connection,
    required this.rowId,
    required this.title,
  });

  final Connection connection;
  final RowId rowId;
  final String title;

  @override
  State<TurnItemPage> createState() => _TurnItemPageState();
}

class _TurnItemPageState extends State<TurnItemPage> {
  late final _generation = widget.connection.generation;
  late Future<String> _content = _load();

  Future<String> _load() async {
    final item = await widget.connection.fetchTurnItem(widget.rowId);
    final sections = <String>{
      for (final field in const [
        'title',
        'input',
        'text',
        'markdown',
        'diffStr',
        'oldStr',
        'newStr',
        'changes',
        'results',
        'message',
        'questions',
        'questionAnswer',
        'prompt',
        'reason',
        'output',
        'iceDetail',
        'summary',
        'result',
      ])
        if (itemFieldText(item[field]) case final value? when value.isNotEmpty)
          value,
    };
    if (sections.isEmpty || item['iceTruncated'] == true) {
      throw const IceError('无法读取完整内容');
    }
    return sections.join('\n\n');
  }

  @override
  Widget build(BuildContext context) {
    final isEn = IceStrings.of(context).isEn;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.connection,
          builder: (context, _) {
            if (widget.connection.generation != _generation) {
              return Center(
                child: Text(isEn ? 'Connection changed' : '连接已变更，请重新打开'),
              );
            }
            return FutureBuilder<String>(
              future: _content,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator.adaptive(),
                  );
                }
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton.icon(
                      onPressed: () => setState(() => _content = _load()),
                      icon: const Icon(Icons.refresh),
                      label: Text(
                        isEn ? 'Content unavailable. Retry' : '无法读取完整内容，点击重试',
                      ),
                    ),
                  );
                }
                return Column(
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => Clipboard.setData(
                          ClipboardData(text: snapshot.requireData),
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: Text(isEn ? 'Copy all' : '复制全文'),
                      ),
                    ),
                    Expanded(child: LongTextView(text: snapshot.requireData)),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}
