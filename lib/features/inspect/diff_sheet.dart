import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../connection/connection.dart';
import '../../protocol/models.dart';
import 'source_document.dart';
import 'source_view.dart';

class DiffViewerSheet extends StatefulWidget {
  const DiffViewerSheet({
    super.key,
    required this.connection,
    required this.threadId,
    required this.turnCount,
    this.initialFullThread = false,
    this.onOpenFile,
  });

  final Connection connection;
  final String threadId;
  final int turnCount;
  final bool initialFullThread;
  final ValueChanged<String>? onOpenFile;

  @override
  State<DiffViewerSheet> createState() => _DiffViewerSheetState();
}

class _DiffViewerSheetState extends State<DiffViewerSheet> {
  late bool _fullThread = widget.initialFullThread;
  Future<TurnDiffResult>? _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = widget.connection.fetchTurnDiff(
      targetThreadId: widget.threadId,
      turnCount: widget.turnCount,
      fullThread: _fullThread,
    );
  }

  Widget _fileHeader(SourceSection section) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
      ),
      child: Row(
        children: [
          const Icon(Icons.difference_outlined, size: 17),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              section.file,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (widget.onOpenFile != null && widget.connection.canReadFiles)
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                widget.onOpenFile!(section.file);
              },
              child: const Text('查看文件'),
            ),
          IconButton(
            tooltip: '复制此文件补丁',
            visualDensity: VisualDensity.compact,
            onPressed: () {
              Clipboard.setData(ClipboardData(text: section.raw));
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('已复制补丁片段')));
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<TurnDiffResult>(
      future: _future,
      builder: (context, snapshot) => Scaffold(
        appBar: AppBar(
          title: Text(_fullThread ? 'Diff' : 'Diff #${widget.turnCount}'),
          actions: [
            if (snapshot.connectionState == ConnectionState.done &&
                snapshot.data?.isTruncated == true)
              const SourceTruncatedIndicator(),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: false, label: Text('单轮')),
                ButtonSegment(value: true, label: Text('全会话')),
              ],
              selected: {_fullThread},
              onSelectionChanged: (s) => setState(() {
                _fullThread = s.first;
                _reload();
              }),
            ),
            const SizedBox(width: 12),
          ],
        ),
        body: _buildDiff(snapshot),
      ),
    );
  }

  Widget _buildDiff(AsyncSnapshot<TurnDiffResult> snapshot) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (snapshot.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(snapshot.error.toString(), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: () => setState(_reload),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    return SafeArea(
      top: false,
      child: SourceView.diff(
        text: snapshot.requireData.diff,
        buildHeader: _fileHeader,
      ),
    );
  }
}
