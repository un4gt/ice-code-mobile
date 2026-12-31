import 'dart:convert';

import 'package:flutter/material.dart';
import '../../connection/connection.dart';
import '../../protocol/models.dart';
import '../../widgets/signed_image.dart';
import '../inspect/turn_item_page.dart';

class MessageAttachments extends StatelessWidget {
  const MessageAttachments({
    super.key,
    required this.connection,
    required this.attachments,
    this.aboveText = false,
    this.messageContext,
    this.onOpenFile,
  });

  final Connection connection;
  final List<AttachmentRef> attachments;
  final bool aboveText;
  final Object? messageContext;
  final ValueChanged<String>? onOpenFile;

  @override
  Widget build(BuildContext context) {
    final gallery = [
      for (final file in attachments)
        if (file.isImage) file.id,
    ];
    final metadata = messageContext;
    final records = metadata is Map ? metadata['records'] : null;
    return Padding(
      padding: aboveText
          ? const EdgeInsets.only(bottom: 6)
          : const EdgeInsets.only(top: 6),
      child: Wrap(
        alignment: aboveText ? WrapAlignment.end : WrapAlignment.start,
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final (index, file) in attachments.indexed)
            if (file.isImage)
              SignedImageTile(
                key: ValueKey((index, file.id)),
                connection: connection,
                attachmentId: file.id,
                label: file.name,
                gallery: gallery,
                maxHeight: gallery.length > 1 ? 130 : 220,
              )
            else
              ActionChip(
                avatar: const Icon(Icons.insert_drive_file_outlined, size: 16),
                label: Text(file.name, overflow: TextOverflow.ellipsis),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        _AttachmentViewer(connection: connection, file: file),
                  ),
                ),
              ),
          if (records is List)
            for (final record in records.whereType<Map>())
              ActionChip(
                avatar: const Icon(Icons.format_quote, size: 16),
                label: Text(
                  (record['label'] ?? record['path'] ?? record['kind'] ?? '引用')
                      .toString(),
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: () {
                  final path = record['path'];
                  if (path is String && onOpenFile != null) {
                    onOpenFile!(path);
                  } else {
                    openLocalText(
                      context,
                      '引用内容',
                      (record['text'] ??
                              record['excerpt'] ??
                              record['label'] ??
                              '当前会话未提供引用正文')
                          .toString(),
                    );
                  }
                },
              ),
        ],
      ),
    );
  }
}

class _AttachmentViewer extends StatefulWidget {
  const _AttachmentViewer({required this.connection, required this.file});
  final Connection connection;
  final AttachmentRef file;

  @override
  State<_AttachmentViewer> createState() => _AttachmentViewerState();
}

class _AttachmentViewerState extends State<_AttachmentViewer> {
  late final generation = widget.connection.generation;
  late Future<String?> load = _read();

  Future<String?> _read() async {
    final conn = widget.connection;
    final key = conn.current;
    final env = conn.environments?.active;
    final gateway = conn.activeGateway;
    final rpc = conn.activeRpc;
    if (key == null || env == null || gateway == null || rpc == null) {
      throw StateError('连接不可用');
    }
    final bytes = await conn.assetCache.loadAttachment(
      connectionId: key.id,
      environmentId: env,
      credential: key,
      gateway: gateway,
      rpc: rpc,
      attachmentId: widget.file.id,
    );
    if (bytes.contains(0)) return null;
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.file.name)),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.connection,
        builder: (_, _) {
          if (widget.connection.generation != generation) {
            return const Center(child: Text('连接已变更，请重新打开'));
          }
          return FutureBuilder<String?>(
            future: load,
            builder: (_, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(
                  child: CircularProgressIndicator.adaptive(),
                );
              }
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: () => setState(() => load = _read()),
                    child: const Text('附件加载失败，点击重试'),
                  ),
                );
              }
              if (snapshot.data == null || snapshot.data!.isEmpty) {
                return Center(
                  child: Text(
                    '${widget.file.mimeType} · ${widget.file.sizeBytes} B\n没有可预览的 UTF-8 文本',
                  ),
                );
              }
              return LongTextView(text: snapshot.data!);
            },
          );
        },
      ),
    ),
  );
}
