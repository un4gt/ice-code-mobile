import 'package:flutter/foundation.dart';
import '../protocol/snapshots.dart';

({String path, int? line})? workspaceTarget(String raw, String? workspaceRoot) {
  var path = raw.trim().replaceAll('\\', '/');
  final match = RegExp(r'(?:#L|:)(\d+)(?:-L?\d+|:\d+)?$').firstMatch(path);
  final line = match == null ? null : int.tryParse(match[1]!);
  if (match != null) path = path.substring(0, match.start);
  final windows = RegExp(r'^[a-zA-Z]:/').hasMatch(path);
  if (windows || path.startsWith('/')) {
    if (workspaceRoot == null || workspaceRoot.isEmpty) return null;
    final root =
        "${workspaceRoot.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '')}/";
    if (windows
        ? !path.toLowerCase().startsWith(root.toLowerCase())
        : !path.startsWith(root)) {
      return null;
    }
    path = path.substring(root.length);
  }
  if (path.isEmpty ||
      path.contains(':') ||
      path.startsWith('/') ||
      path.split('/').contains('..') ||
      path.contains('\x00')) {
    return null;
  }
  return (path: path, line: line);
}

@immutable
class ReadingAnchor {
  const ReadingAnchor({
    required this.offset,
    this.itemKey,
    this.viewportDelta = 0,
  });

  final double offset;
  final RowId? itemKey;
  final double viewportDelta;
}

// A full snapshot replaces the previous one; incremental deltas merge into the
// authoritative baseline. Listeners select their own row.
class Workspace {
  final _positions = <String, double>{};
  final _anchors = <String, ReadingAnchor>{};
  final _acknowledgedHighPrivilege = <String, String>{};

  // Survive a trip into a thread, but never a change of environment or grant.
  final collapsedProjects = <String>{};
  bool includeOlder = false;
  bool activeSectionExpanded = true;
  bool workingSectionExpanded = true;
  bool settledShelfExpanded = false;
  bool snoozedShelfExpanded = false;

  double position(String id) => _positions[id] ?? 0;

  ReadingAnchor? anchor(String id) => _anchors[id];

  void remember(
    String id,
    double offset, {
    RowId? itemKey,
    double viewportDelta = 0,
  }) {
    _positions.remove(id);
    _anchors.remove(id);
    if (offset <= 48 && itemKey == null) return;
    if (_positions.length >= 12) {
      final oldest = _positions.keys.first;
      _positions.remove(oldest);
      _anchors.remove(oldest);
    }
    if (offset > 48) {
      _positions[id] = offset;
    }
    _anchors[id] = ReadingAnchor(
      offset: offset > 48 ? offset : 0,
      itemKey: itemKey,
      viewportDelta: viewportDelta,
    );
  }

  /// Returns true when the thread runs with `auto` or `full-access` and the
  /// user hasn't yet acknowledged this mode for the thread in the current
  /// environment session (or the mode escalated since last acknowledgement).
  bool needsHighPrivilegeNotice(String threadId, String runtimeMode) {
    if (runtimeMode != 'auto' && runtimeMode != 'full-access') {
      _acknowledgedHighPrivilege.remove(threadId);
      return false;
    }
    return _acknowledgedHighPrivilege[threadId] != runtimeMode;
  }

  void acknowledgeHighPrivilege(String threadId, String runtimeMode) {
    _acknowledgedHighPrivilege[threadId] = runtimeMode;
  }

  void forgetViewState() {
    _positions.clear();
    _anchors.clear();
    _acknowledgedHighPrivilege.clear();
    collapsedProjects.clear();
    includeOlder = false;
    activeSectionExpanded = true;
    workingSectionExpanded = true;
    settledShelfExpanded = false;
    snoozedShelfExpanded = false;
  }

  final config = ValueNotifier<Configuration?>(null);
  final directory = ValueNotifier<Shell?>(null);
  final detail = ValueNotifier<Transcript?>(null);

  String? rootForThread(String threadId) {
    final current = detail.value;
    final thread = directory.value?.threads[threadId];
    final active = current?.threadId == threadId ? current : null;
    final tree = active?.worktreePath ?? thread?.worktreePath;
    if (tree != null && tree.isNotEmpty) return tree;
    return directory
        .value
        ?.projects[active?.projectId ?? thread?.projectId]
        ?.workspaceRoot;
  }

  /// File previews take a relative path. Signed media uses the host path.
  String? mediaPath(String threadId, String path) {
    final root = rootForThread(threadId);
    final target = workspaceTarget(path, root);
    if (target == null) return null;
    if (root == null || root.isEmpty) return target.path;
    final base = root.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '');
    return '$base/${target.path}';
  }

  void applyConfig(Configuration next) {
    config.value = next;
  }

  void applyProviderStatuses(List<ProviderCatalogInfo> providers) {
    final current = config.value;
    if (current != null) {
      config.value = current.withProviders(providers);
    }
  }

  void applyShell(Shell next, {bool replaceBaseline = false}) {
    final previous = directory.value;
    if (!replaceBaseline &&
        previous != null &&
        (previous.epoch == null ||
            next.epoch == null ||
            previous.epoch == next.epoch) &&
        next.sequence < previous.sequence) {
      return;
    }
    _positions.removeWhere((id, _) => !next.threads.containsKey(id));
    _anchors.removeWhere((id, _) => !next.threads.containsKey(id));
    collapsedProjects.removeWhere((id) => !next.projects.containsKey(id));
    directory.value = next;
  }

  DeltaOutcome applyShellDelta(ShellDelta delta) {
    final current = directory.value;
    if (current == null) return DeltaOutcome.resyncRequired;
    final result = current.applyDelta(delta);
    if (result.outcome == DeltaOutcome.applied) {
      applyShell(result.shell);
    }
    return result.outcome;
  }

  void applyDetail(Transcript next, {bool replaceBaseline = false}) {
    final previous = detail.value;
    if (!replaceBaseline &&
        previous != null &&
        previous.threadId == next.threadId &&
        (previous.epoch == null ||
            next.epoch == null ||
            previous.epoch == next.epoch) &&
        next.sequence < previous.sequence) {
      return;
    }
    detail.value = next;
  }

  DeltaOutcome applyDetailDelta(ThreadDelta delta) {
    final current = detail.value;
    if (current == null) return DeltaOutcome.resyncRequired;
    final result = current.applyDelta(delta);
    if (result.outcome == DeltaOutcome.applied) {
      applyDetail(result.transcript);
    }
    return result.outcome;
  }

  void clear() {
    config.value = null;
    detail.value = null;
    directory.value = null;
  }

  void dispose() {
    config.dispose();
    directory.dispose();
    detail.dispose();
  }
}
