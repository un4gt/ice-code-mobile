import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../connection/connection.dart';
import '../../protocol/models.dart';
import '../../widgets/signed_image.dart';
import 'source_view.dart';

export '../../data/workspace.dart' show workspaceTarget;

/// Read-only workspace directory & file preview (M2 `workspace.listDirectory` &
/// `workspace.previewFile`). Resolves relative paths against the thread's
/// worktree via `threadId`, and never issues `workspace.saveFile`.
class WorkspaceFilesPage extends StatefulWidget {
  const WorkspaceFilesPage({
    super.key,
    required this.connection,
    required this.projectId,
    this.threadId,
    this.initialFilePath,
    this.initialLine,
  });

  final Connection connection;
  final String projectId;
  final String? threadId;
  final String? initialFilePath;
  final int? initialLine;

  @override
  State<WorkspaceFilesPage> createState() => _WorkspaceFilesPageState();
}

class _WorkspaceFilesPageState extends State<WorkspaceFilesPage> {
  String _currentDir = '';
  String? _selectedFile;
  Future<List<WorkspaceDirEntry>>? _dirFuture;
  Future<WorkspaceFilePreview>? _fileFuture;
  String? _imagePath;

  @override
  void initState() {
    super.initState();
    if (!widget.connection.canReadFiles) return;
    if (widget.initialFilePath != null &&
        widget.initialFilePath!.trim().isNotEmpty) {
      final clean = widget.initialFilePath!.replaceAll('\\', '/').trim();
      _selectedFile = clean;
      final slash = clean.lastIndexOf('/');
      _currentDir = slash > 0 ? clean.substring(0, slash) : '';
      _loadFile(clean);
    } else {
      _loadDir('');
    }
  }

  void _loadDir(String dir) {
    setState(() {
      _currentDir = dir;
      _selectedFile = null;
      _fileFuture = null;
      _imagePath = null;
      _dirFuture = widget.connection.listWorkspaceDirectory(
        projectId: widget.projectId,
        targetThreadId: widget.threadId,
        path: dir,
      );
    });
  }

  void _loadFile(String path) {
    setState(() {
      _selectedFile = path;
      final threadId = widget.threadId;
      _imagePath = threadId != null && isImageFile(path)
          ? widget.connection.workspace.mediaPath(threadId, path)
          : null;
      if (_imagePath != null) {
        _fileFuture = null;
        return;
      }
      _fileFuture = widget.connection.previewWorkspaceFile(
        projectId: widget.projectId,
        targetThreadId: widget.threadId,
        path: path,
      );
    });
  }

  void _navigateUp() {
    if (_selectedFile != null) {
      _loadDir(_currentDir);
      return;
    }
    if (_currentDir.isEmpty) return;
    final slash = _currentDir.lastIndexOf('/');
    _loadDir(slash > 0 ? _currentDir.substring(0, slash) : '');
  }

  Future<void> _copyFile(WorkspaceFilePreview file) async {
    await Clipboard.setData(ClipboardData(text: file.text!));
    if (!mounted || file.path != _selectedFile) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(file.truncated ? '已复制显示部分' : '已复制')));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (!widget.connection.canReadFiles) {
      return Scaffold(
        appBar: AppBar(title: const Text('工作区文件')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.folder_off_outlined,
                  size: 40,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(height: 14),
                const Text(
                  '未授予文件读取权限',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final title =
        _selectedFile ?? (_currentDir.isEmpty ? '工作区根目录' : _currentDir);

    return FutureBuilder<WorkspaceFilePreview>(
      future: _fileFuture,
      builder: (context, snapshot) {
        final file = snapshot.connectionState == ConnectionState.done
            ? snapshot.data
            : null;
        return Scaffold(
          appBar: AppBar(
            title: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontFamily: 'monospace'),
            ),
            actions: [
              if (file != null && !file.isBinary) ...[
                if (file.truncated) const SourceTruncatedIndicator(),
                IconButton(
                  tooltip: file.truncated ? '复制显示部分' : '复制文件内容',
                  onPressed: () => _copyFile(file),
                  icon: const Icon(Icons.copy_rounded, size: 20),
                ),
              ],
              if (_selectedFile != null || _currentDir.isNotEmpty)
                IconButton(
                  tooltip: '返回上级目录',
                  onPressed: _navigateUp,
                  icon: const Icon(Icons.drive_folder_upload_outlined),
                ),
            ],
          ),
          body: _selectedFile == null
              ? _buildDirectoryList(context)
              : _buildFilePreview(snapshot),
        );
      },
    );
  }

  Widget _buildDirectoryList(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FutureBuilder<List<WorkspaceDirEntry>>(
      future: _dirFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator.adaptive());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                snapshot.error.toString(),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final entries = List<WorkspaceDirEntry>.from(snapshot.data ?? const [])
          ..sort((a, b) {
            if (a.isDirectory != b.isDirectory) {
              return a.isDirectory ? -1 : 1;
            }
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });

        if (entries.isEmpty) {
          return Center(
            child: Text(
              '此目录为空',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          );
        }

        return ListView.separated(
          itemCount: entries.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final entry = entries[index];
            return ListTile(
              leading: Icon(
                entry.isDirectory
                    ? Icons.folder_outlined
                    : Icons.description_outlined,
                color: entry.isDirectory
                    ? colors.primary
                    : colors.onSurfaceVariant,
              ),
              title: Text(
                entry.name,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
              ),
              trailing: entry.isDirectory
                  ? const Icon(Icons.chevron_right_rounded)
                  : null,
              onTap: () => entry.isDirectory
                  ? _loadDir(entry.path)
                  : _loadFile(entry.path),
            );
          },
        );
      },
    );
  }

  Widget _buildFilePreview(AsyncSnapshot<WorkspaceFilePreview> snapshot) {
    if (_imagePath != null) {
      return SafeArea(
        child: Center(
          child: SignedImageTile(
            connection: widget.connection,
            threadId: widget.threadId,
            workspacePath: _imagePath,
            fullscreen: true,
          ),
        ),
      );
    }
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
              OutlinedButton(
                onPressed: () => _loadDir(_currentDir),
                child: const Text('浏览所在目录'),
              ),
            ],
          ),
        ),
      );
    }
    final file = snapshot.requireData;
    if (file.isBinary) {
      return const Center(child: Text('无法预览二进制文件'));
    }
    return SafeArea(
      top: false,
      child: SourceView.file(
        path: file.path,
        text: file.text!,
        initialLine:
            widget.initialFilePath?.replaceAll('\\', '/') == _selectedFile
            ? widget.initialLine
            : null,
      ),
    );
  }
}
