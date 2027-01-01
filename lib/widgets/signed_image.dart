import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../connection/connection.dart';

class SignedImageTile extends StatefulWidget {
  const SignedImageTile({
    super.key,
    required this.connection,
    this.attachmentId,
    this.threadId,
    this.workspacePath,
    this.label,
    this.maxHeight = 220,
    this.gallery = const [],
    this.fullscreen = false,
  });

  final Connection connection;
  final String? attachmentId;
  final String? threadId;
  final String? workspacePath;
  final String? label;
  final double maxHeight;
  final List<String> gallery;
  final bool fullscreen;

  @override
  State<SignedImageTile> createState() => _SignedImageTileState();
}

class _SignedImageTileState extends State<SignedImageTile> {
  Future<Uint8List>? _future;
  late int _generation;
  late int _imageRevision;

  @override
  void initState() {
    super.initState();
    widget.connection.addListener(_onConnectionChanged);
    _resetImage();
  }

  @override
  void didUpdateWidget(covariant SignedImageTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connection != widget.connection) {
      oldWidget.connection.removeListener(_onConnectionChanged);
      widget.connection.addListener(_onConnectionChanged);
    }
    if (oldWidget.connection != widget.connection ||
        oldWidget.attachmentId != widget.attachmentId ||
        oldWidget.workspacePath != widget.workspacePath ||
        oldWidget.threadId != widget.threadId) {
      _resetImage();
    }
  }

  @override
  void dispose() {
    widget.connection.removeListener(_onConnectionChanged);
    super.dispose();
  }

  void _resetImage() {
    _generation = widget.connection.generation;
    _imageRevision = widget.connection.imageRevision;
    _future = null;
  }

  void _onConnectionChanged() {
    final conn = widget.connection;
    if (_generation != conn.generation ||
        _imageRevision != conn.imageRevision ||
        (_future == null && conn.ready)) {
      setState(_resetImage);
    }
  }

  void _load() {
    final conn = widget.connection;
    final cred = conn.current;
    final envId = conn.environments?.active;
    final gateway = conn.activeGateway;
    final rpc = conn.activeRpc;
    if (cred == null || envId == null || gateway == null || rpc == null) {
      _future = Future.error('等待连接恢复后加载图片');
      return;
    }
    if (widget.attachmentId != null) {
      _future = conn.assetCache.loadAttachment(
        connectionId: cred.id,
        environmentId: envId,
        credential: cred,
        gateway: gateway,
        rpc: rpc,
        attachmentId: widget.attachmentId!,
      );
    } else if (conn.canReadFiles &&
        widget.threadId != null &&
        widget.workspacePath != null) {
      _future = conn.assetCache.loadWorkspaceMedia(
        connectionId: cred.id,
        environmentId: envId,
        credential: cred,
        gateway: gateway,
        rpc: rpc,
        threadId: widget.threadId!,
        path: widget.workspacePath!,
      );
    } else {
      _future = Future.error('未授予文件读取权限');
    }
  }

  Future<void> _openFullscreen(BuildContext context) async {
    final gallery = widget.gallery;
    final initial = gallery.indexOf(widget.attachmentId ?? '');
    final controller = PageController(initialPage: initial < 0 ? 0 : initial);
    final conn = widget.connection;
    final privacyRevision = conn.privacyRevision;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            ListenableBuilder(
              listenable: conn,
              builder: (_, _) {
                if (conn.privacyRevision != privacyRevision) {
                  return const SizedBox.shrink();
                }
                if (initial < 0 || gallery.length == 1) {
                  return SignedImageTile(
                    connection: conn,
                    attachmentId: widget.attachmentId,
                    threadId: widget.threadId,
                    workspacePath: widget.workspacePath,
                    fullscreen: true,
                  );
                }
                return PageView.builder(
                  controller: controller,
                  itemCount: gallery.length,
                  itemBuilder: (_, index) => Center(
                    child: SignedImageTile(
                      connection: conn,
                      attachmentId: gallery[index],
                      fullscreen: true,
                    ),
                  ),
                );
              },
            ),
            SafeArea(
              child: Align(
                alignment: Alignment.topRight,
                child: IconButton.filledTonal(
                  tooltip: '关闭预览',
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ),
            if (initial >= 0 && gallery.length > 1)
              SafeArea(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ListenableBuilder(
                    listenable: controller,
                    builder: (_, _) {
                      final index = controller.hasClients
                          ? controller.page?.round() ?? initial
                          : initial;
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: '上一张',
                            color: Colors.white,
                            onPressed: index > 0
                                ? () => controller.previousPage(
                                    duration: const Duration(milliseconds: 200),
                                    curve: Curves.easeOut,
                                  )
                                : null,
                            icon: const Icon(Icons.chevron_left),
                          ),
                          Text(
                            '${index + 1} / ${gallery.length}',
                            style: const TextStyle(color: Colors.white),
                          ),
                          IconButton(
                            tooltip: '下一张',
                            color: Colors.white,
                            onPressed: index + 1 < gallery.length
                                ? () => controller.nextPage(
                                    duration: const Duration(milliseconds: 200),
                                    curve: Curves.easeOut,
                                  )
                                : null,
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    controller.dispose();
  }

  Widget _zoom(Uint8List bytes) => Center(
    child: InteractiveViewer(
      minScale: 1,
      maxScale: 5,
      child: Image.memory(
        bytes,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Text(
          '无法解码图片',
          style: TextStyle(
            color: widget.workspacePath == null
                ? Colors.white
                : Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final decodeWidth = (MediaQuery.sizeOf(context).width * dpr).round().clamp(
      320,
      1600,
    );

    if (_future == null) {
      if (!widget.connection.ready) return const SizedBox(height: 120);
      _load();
    }
    return FutureBuilder<Uint8List>(
      key: ObjectKey(_future),
      future: _future,
      builder: (context, snapshot) {
        if (widget.connection.generation != _generation) {
          return const SizedBox.shrink();
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            height: 120,
            width: 180,
            decoration: BoxDecoration(
              color: colors.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            ),
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colors.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.broken_image_outlined,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    widget.label ?? '图片加载失败',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: () => setState(_resetImage),
                  child: const Text('重试'),
                ),
              ],
            ),
          );
        }
        final bytes = snapshot.data!;
        if (widget.fullscreen) return _zoom(bytes);
        return GestureDetector(
          onTap: () => _openFullscreen(context),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: widget.maxHeight,
                maxWidth: 340,
              ),
              child: Image.memory(
                bytes,
                cacheWidth: decodeWidth,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Text(widget.label ?? '无法解码图片'),
              ),
            ),
          ),
        );
      },
    );
  }
}
