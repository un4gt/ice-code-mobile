import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/layout.dart';
import '../../app/theme.dart';
import '../../connection/connection.dart';
import '../../data/local_store.dart';
import '../../protocol/models.dart' show inferMimeTypeFromName;
import '../../widgets/ice_picker.dart';

export '../../protocol/models.dart' show inferMimeTypeFromName;

Future<void> pickAttachmentsForDraft({
  required BuildContext context,
  required Connection connection,
  required String draftKey,
  String? threadId,
}) async {
  final generation = connection.generation;
  final en = IceStrings.of(context).isEn;
  final shortSide = MediaQuery.sizeOf(context).shortestSide;
  // Keep the same width when rotating a tablet, with at least 16 dp on either side.
  final sheetWidth = shortSide < WorkspaceLayoutSpec.kCompactMaxWidth
      ? double.infinity
      : math.min(iceActionSheetMaxWidth, shortSide - 32);
  FocusScope.of(context).unfocus();
  final imagesOnly = await showIceActionSheet<bool>(
    context: context,
    maxWidth: sheetWidth,
    builder: (context) {
      final shell = IceShellColors.of(context);
      Widget action(bool image, String title, IconData icon, int limit) {
        final mib = limit / (1024 * 1024);
        final amount = mib == mib.truncate()
            ? mib.toStringAsFixed(0)
            : mib.toStringAsFixed(1);
        return ListTile(
          leading: Icon(icon, size: 20, color: shell.ink),
          title: Text(title),
          trailing: Text(
            '≤ $amount MiB',
            style: TextStyle(color: shell.muted, fontSize: 13),
          ),
          onTap: () => Navigator.pop(context, image),
        );
      }

      return IcePickerGroup(
        children: [
          action(
            true,
            en ? 'Choose image' : '选择图片',
            Icons.image_outlined,
            Connection.maxImageBytes,
          ),
          action(
            false,
            en ? 'Choose file' : '选择文件',
            Icons.attach_file_rounded,
            connection.maxFileUploadBytes,
          ),
        ],
      );
    },
  );
  if (!context.mounted ||
      imagesOnly == null ||
      generation != connection.generation ||
      !connection.canOperate ||
      (threadId != null &&
          connection.workspace.detail.value?.threadId != threadId)) {
    return;
  }
  connection.onAppInactive();
  List<PlatformFile> files;
  try {
    files = await FilePicker.pickFiles(
      type: imagesOnly ? FileType.image : FileType.any,
    );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('未打开文件选择器，文字对话与草稿不受影响')));
    }
    return;
  }
  if (files.isEmpty) return;
  for (final picked in files) {
    final mime = inferMimeTypeFromName(picked.name);
    final limit = mime.startsWith('image/')
        ? Connection.maxImageBytes
        : connection.maxFileUploadBytes;
    final len = await picked.length();
    if (len != null && len > limit) {
      if (context.mounted) {
        final mib = (limit / (1024 * 1024)).toStringAsFixed(0);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${picked.name} 超过 $mib MiB 上限')),
        );
      }
      continue;
    }
    Uint8List bytes;
    try {
      bytes = await picked.readAsBytes();
    } catch (_) {
      continue;
    }
    try {
      await connection.addDraftAttachment(
        draftKey: draftKey,
        fileName: picked.name,
        mimeType: mime,
        bytes: bytes,
        localPath: picked.path,
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
      break;
    }
  }
}

class ComposerAttachmentStrip extends StatelessWidget {
  const ComposerAttachmentStrip({
    super.key,
    required this.connection,
    required this.draftKey,
    required this.attachments,
  });

  final Connection connection;
  final String draftKey;
  final List<DraftAttachmentHandle> attachments;

  static String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }

  @override
  Widget build(BuildContext context) {
    if (attachments.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: 66,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        itemCount: attachments.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final item = attachments[index];
          return Container(
            constraints: const BoxConstraints(maxWidth: 210),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: item.error != null
                    ? colors.error
                    : colors.outlineVariant,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (item.isImage && item.bytes != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.memory(
                      item.bytes!,
                      width: 38,
                      height: 38,
                      cacheWidth: 120,
                      fit: BoxFit.cover,
                    ),
                  )
                else
                  Icon(
                    item.isImage
                        ? Icons.image_outlined
                        : Icons.insert_drive_file_outlined,
                    size: 22,
                    color: colors.primary,
                  ),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      if (item.uploading)
                        LinearProgressIndicator(
                          value: item.progress,
                          minHeight: 3,
                        )
                      else if (item.error != null)
                        Text(
                          '上传失败 · 点击重试',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: colors.error),
                        )
                      else
                        Text(
                          '${_formatSize(item.sizeBytes)} · ${item.isUploaded ? '已就绪' : '待上传'}',
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (item.error != null)
                  IconButton(
                    tooltip: '重试上传',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    onPressed: () async {
                      try {
                        await connection.uploadDraftAttachment(
                          draftKey: draftKey,
                          localId: item.localId,
                        );
                      } catch (_) {}
                    },
                  ),
                IconButton(
                  tooltip: '移除附件',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded, size: 17),
                  onPressed: () => connection.removeDraftAttachment(
                    draftKey: draftKey,
                    localId: item.localId,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
