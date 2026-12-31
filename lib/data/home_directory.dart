import 'package:flutter/foundation.dart';
import '../protocol/snapshots.dart';

const _autoSettleAfter = Duration(days: 7);

enum ThreadInboxFilter { all, pending, running, failed }

enum InboxVisualStatus {
  approval,
  userInput,
  desktopOnlyRequest,
  working,
  woke,
  unseenDone,
  usageLimited,
  failed,
  ready,
}

@immutable
class InboxThreadRow {
  const InboxThreadRow({
    required this.thread,
    required this.project,
    required this.visualStatus,
    required this.childPending,
    required this.snoozed,
    required this.settled,
    required this.activityTime,
    this.workingStartedAt,
    this.searchMatch,
  });

  final ThreadSummary thread;
  final Project project;
  final InboxVisualStatus visualStatus;
  final bool childPending;
  final bool snoozed;
  final bool settled;
  final DateTime? activityTime;
  final DateTime? workingStartedAt;
  final ThreadSearchMatch? searchMatch;

  bool get hasAnyPending => thread.hint != null || childPending;

  /// True when the thread (or a nested delegated subagent) is actively working
  /// without blocking on a human approval/question.
  bool get isWorking => workingStartedAt != null && !hasAnyPending;

  bool get isFailed =>
      thread.status == 'failed' ||
      visualStatus == InboxVisualStatus.failed ||
      visualStatus == InboxVisualStatus.usageLimited;

  @override
  bool operator ==(Object other) =>
      other is InboxThreadRow &&
      other.thread == thread &&
      other.project == project &&
      other.visualStatus == visualStatus &&
      other.childPending == childPending &&
      other.snoozed == snoozed &&
      other.settled == settled &&
      other.activityTime == activityTime &&
      other.workingStartedAt == workingStartedAt &&
      other.searchMatch?.messageId == searchMatch?.messageId &&
      other.searchMatch?.snippet == searchMatch?.snippet;

  @override
  int get hashCode => Object.hash(
    thread,
    project,
    visualStatus,
    childPending,
    snoozed,
    settled,
    activityTime,
    workingStartedAt,
    searchMatch?.messageId,
  );
}

@immutable
class InboxDirectoryLayout {
  const InboxDirectoryLayout({
    required this.pinnedRows,
    required this.activeRows,
    required this.workingRows,
    required this.snoozedRows,
    required this.settledRows,
    required this.pendingCount,
    required this.runningCount,
    required this.failedCount,
    required this.unmatchedChildRequest,
    required this.hasProjects,
    this.nextWakeAt,
  });

  final List<InboxThreadRow> pinnedRows;
  final List<InboxThreadRow> activeRows;
  final List<InboxThreadRow> workingRows;
  final List<InboxThreadRow> snoozedRows;
  final List<InboxThreadRow> settledRows;
  final int pendingCount;
  final int runningCount;
  final int failedCount;
  final bool unmatchedChildRequest;
  final bool hasProjects;
  final DateTime? nextWakeAt;

  bool get isEmpty =>
      pinnedRows.isEmpty &&
      activeRows.isEmpty &&
      workingRows.isEmpty &&
      snoozedRows.isEmpty &&
      settledRows.isEmpty;
}

String? listedParentId(Shell shell, ThreadSummary child) {
  var current = child;
  for (var depth = 0; depth < 16; depth++) {
    final parent = shell.threads[current.parentId];
    if (parent == null) return null;
    if (!parent.nested) return parent.id;
    current = parent;
  }
  return null;
}

DateTime? activityAt(ThreadSummary thread, DateTime now) {
  final deadline = thread.snoozedUntil;
  final activity = thread.lastActivity;
  if (deadline != null &&
      !deadline.isAfter(now) &&
      (activity == null || deadline.isAfter(activity))) {
    return deadline;
  }
  return activity;
}

InboxVisualStatus resolveVisualStatus(
  ThreadSummary thread, {
  required bool childPending,
  required bool isWorking,
  required DateTime now,
}) {
  if (thread.pendingUserOnly) return InboxVisualStatus.desktopOnlyRequest;
  if (thread.pendingKind == 'user_input') return InboxVisualStatus.userInput;
  if (thread.hint != null || childPending) return InboxVisualStatus.approval;
  if (isWorking || thread.running) return InboxVisualStatus.working;
  if (thread.status == 'failed') {
    return thread.lastErrorClass == 'usage_limit'
        ? InboxVisualStatus.usageLimited
        : InboxVisualStatus.failed;
  }
  if (thread.hasUnseenWakeAt(now)) return InboxVisualStatus.woke;
  if (thread.hasUnseenCompletion) return InboxVisualStatus.unseenDone;
  return InboxVisualStatus.ready;
}

DateTime? _later(DateTime? a, DateTime? b) {
  if (a == null) return b;
  return b != null && b.isAfter(a) ? b : a;
}

// Match T3 Code's activeOrderKeyAt. A timestamp and a saved drag position
// must be comparable even when only some rows have an explicit key.
String _orderKeyAt(int milliseconds) {
  const maxTime = 141167095653375; // 26^10 - 1
  var value = maxTime - milliseconds.clamp(0, maxTime);
  final digits = List<int>.filled(10, 0);
  for (var i = digits.length - 1; i >= 0; i--) {
    digits[i] = 0x61 + value % 26;
    value ~/= 26;
  }
  return '0${String.fromCharCodes(digits)}n';
}

String _activeSortKey(InboxThreadRow row, bool showWorkingSection) {
  final thread = row.thread;
  final anchor = _later(thread.createdAt, thread.unsettledAt);
  final saved = thread.activeOrderKey;
  if (!showWorkingSection) {
    return saved ??
        _orderKeyAt((anchor ?? row.activityTime)?.millisecondsSinceEpoch ?? 0);
  }

  // In Working mode, completing a run returns the thread above older work.
  // A newer manual arrangement holds until the next return.
  final latestRun = _later(
    thread.latestRunRequestedAt,
    thread.latestRunCompletedAt,
  );
  final returned = _later(anchor, latestRun) ?? row.activityTime;
  final returnedMs = returned?.millisecondsSinceEpoch ?? 0;
  final orderedMs = thread.activeOrderAt?.millisecondsSinceEpoch;
  if (saved == null || orderedMs == null || returnedMs > orderedMs) {
    return _orderKeyAt(returnedMs);
  }
  // Bound a move above the top row to the reference's one-minute clock skew.
  final top = _orderKeyAt(
    orderedMs + const Duration(minutes: 1).inMilliseconds,
  );
  return saved.compareTo(top) < 0 ? top : saved;
}

/// Assemble sections before sorting. Unread, failed and pending indicators
/// change how a row looks, never the order within its section.
InboxDirectoryLayout buildInboxDirectory(
  Shell shell,
  DateTime now, {
  ThreadInboxFilter filter = ThreadInboxFilter.all,
  String? projectFilterId,
  String searchQuery = '',
  Map<String, ThreadSearchMatch> remoteMatches = const {},
  bool autoSettle = true,
  int autoSettleDays = 7,
  bool showWorkingSection = true,
}) {
  final pendingParents = <String>{};
  final runningChildStartedByParent = <String, DateTime>{};
  var unmatchedRequest = false;
  for (final child in shell.threads.values) {
    if (!child.nested) continue;
    final parent = listedParentId(shell, child);
    if (child.hint != null) {
      if (parent == null) {
        unmatchedRequest = true;
      } else {
        pendingParents.add(parent);
      }
    }
    if (child.running && parent != null) {
      final started = child.workingStartCandidate ?? now;
      final existing = runningChildStartedByParent[parent];
      if (existing == null || started.isBefore(existing)) {
        runningChildStartedByParent[parent] = started;
      }
    }
  }

  DateTime? nextWakeAt;
  var pendingCount = 0;
  var runningCount = 0;
  var failedCount = 0;

  final foldedQuery = searchQuery.trim().toLowerCase();
  final cutoff = now.subtract(Duration(days: autoSettleDays.clamp(1, 90)));
  final pinnedRows = <InboxThreadRow>[];
  final activeRows = <InboxThreadRow>[];
  final workingRows = <InboxThreadRow>[];
  final snoozedRows = <InboxThreadRow>[];
  final settledRows = <InboxThreadRow>[];

  for (final thread in shell.threads.values) {
    if (thread.nested) continue;
    if (projectFilterId != null && thread.projectId != projectFilterId) {
      continue;
    }
    final project = shell.projects[thread.projectId];
    if (project == null) continue;

    final actTime = activityAt(thread, now);
    final childPending = pendingParents.contains(thread.id);
    final hasPending = thread.hint != null || childPending;

    final DateTime? rawWorkingStarted = thread.running
        ? (thread.workingStartCandidate ?? actTime ?? now)
        : runningChildStartedByParent[thread.id];
    // Threads blocked on approval / user_input return to Active, not Working
    final isWorking = !hasPending && rawWorkingStarted != null;
    final isFailed = thread.status == 'failed';

    if (hasPending) pendingCount++;
    if (isWorking) runningCount++;
    if (isFailed) failedCount++;

    final snoozed = !hasPending && !isWorking && thread.isSnoozedAt(now);
    if (snoozed && thread.snoozedUntil != null) {
      if (nextWakeAt == null || thread.snoozedUntil!.isBefore(nextWakeAt)) {
        nextWakeAt = thread.snoozedUntil;
      }
    }

    // Apply status filter
    final passesStatus = switch (filter) {
      ThreadInboxFilter.all => true,
      ThreadInboxFilter.pending => hasPending,
      ThreadInboxFilter.running => isWorking,
      ThreadInboxFilter.failed => isFailed,
    };
    if (!passesStatus) continue;

    // Apply local + remote search filter
    final remoteHit = remoteMatches[thread.id];
    if (foldedQuery.isNotEmpty) {
      final localHit =
          thread.title.toLowerCase().contains(foldedQuery) ||
          thread.preview.toLowerCase().contains(foldedQuery) ||
          project.title.toLowerCase().contains(foldedQuery) ||
          (thread.branch?.toLowerCase().contains(foldedQuery) ?? false);
      if (!localHit && remoteHit == null) continue;
    }

    final autoSettled =
        autoSettle && actTime != null && !actTime.isAfter(cutoff);
    final settled =
        !thread.pinned &&
        !hasPending &&
        !isWorking &&
        !snoozed &&
        (thread.settled || autoSettled);
    final visual = resolveVisualStatus(
      thread,
      childPending: childPending,
      isWorking: isWorking,
      now: now,
    );
    final row = InboxThreadRow(
      thread: thread,
      project: project,
      visualStatus: visual,
      childPending: childPending,
      snoozed: snoozed,
      settled: settled,
      activityTime: actTime,
      workingStartedAt: rawWorkingStarted,
      searchMatch: remoteHit,
    );

    if (thread.pinned) {
      pinnedRows.add(row);
    } else if (isWorking && showWorkingSection) {
      workingRows.add(row);
    } else if (snoozed) {
      snoozedRows.add(row);
    } else if (settled) {
      settledRows.add(row);
    } else {
      activeRows.add(row);
    }
  }

  int newestFirst(
    InboxThreadRow a,
    InboxThreadRow b,
    DateTime? left,
    DateTime? right,
  ) {
    final cmp = (right?.millisecondsSinceEpoch ?? 0).compareTo(
      left?.millisecondsSinceEpoch ?? 0,
    );
    return cmp != 0 ? cmp : a.thread.id.compareTo(b.thread.id);
  }

  pinnedRows.sort((a, b) {
    final left = a.thread.pinOrderKey;
    final right = b.thread.pinOrderKey;
    if (left == null && right == null) {
      return newestFirst(a, b, a.thread.createdAt, b.thread.createdAt);
    }
    if (left == null) return 1;
    if (right == null) return -1;
    final cmp = left.compareTo(right);
    return cmp != 0 ? cmp : a.thread.id.compareTo(b.thread.id);
  });
  final activeKeys = {
    for (final row in activeRows)
      row.thread.id: _activeSortKey(row, showWorkingSection),
  };
  activeRows.sort((a, b) {
    final cmp = activeKeys[a.thread.id]!.compareTo(activeKeys[b.thread.id]!);
    return cmp != 0 ? cmp : a.thread.id.compareTo(b.thread.id);
  });
  DateTime? sentAt(InboxThreadRow row) =>
      _later(row.thread.createdAt, row.thread.lastUserSendAt) ??
      row.workingStartedAt;
  workingRows.sort((a, b) => newestFirst(a, b, sentAt(a), sentAt(b)));
  snoozedRows.sort((a, b) {
    final aWake = a.thread.snoozedUntil?.microsecondsSinceEpoch ?? 0;
    final bWake = b.thread.snoozedUntil?.microsecondsSinceEpoch ?? 0;
    final cmp = aWake.compareTo(bWake);
    return cmp != 0 ? cmp : a.thread.id.compareTo(b.thread.id);
  });
  settledRows.sort(
    (a, b) => newestFirst(
      a,
      b,
      a.thread.settledAt ?? a.activityTime,
      b.thread.settledAt ?? b.activityTime,
    ),
  );

  return InboxDirectoryLayout(
    pinnedRows: pinnedRows,
    activeRows: activeRows,
    workingRows: workingRows,
    snoozedRows: snoozedRows,
    settledRows: settledRows,
    pendingCount: pendingCount,
    runningCount: runningCount,
    failedCount: failedCount,
    unmatchedChildRequest: unmatchedRequest,
    hasProjects: shell.projects.isNotEmpty,
    nextWakeAt: nextWakeAt,
  );
}

// ---------------------------------------------------------------------------
// Project-grouped directory (retained for optional Project Tree mode & tests)
// ---------------------------------------------------------------------------

typedef HomeEntry = ({
  Project project,
  String? thread,
  int count,
  bool childPending,
  bool older,
});

typedef HomeDirectory = ({
  List<HomeEntry> entries,
  int older,
  bool unmatchedRequest,
  bool hasProjects,
  DateTime? nextChange,
});

class _Group {
  _Group(this.project);
  final Project project;
  final items = <({ThreadSummary thread, int activity, bool older})>[];
  int latest = -1;
  bool pending = false;
}

HomeDirectory homeDirectory(
  Shell shell,
  DateTime now, {
  bool includeOlder = false,
  Set<String> collapsed = const {},
}) {
  final pendingParents = <String>{};
  var unmatchedRequest = false;
  for (final child in shell.threads.values) {
    if (!child.nested || child.hint == null) continue;
    final parent = listedParentId(shell, child);
    if (parent == null) {
      unmatchedRequest = true;
    } else {
      pendingParents.add(parent);
    }
  }

  DateTime? nextChange;
  void schedule(DateTime time) {
    if (nextChange == null || time.isBefore(nextChange!)) nextChange = time;
  }

  final groups = <String, _Group>{};
  final cutoff = now.subtract(_autoSettleAfter);
  var olderCount = 0;
  for (final thread in shell.threads.values) {
    if (thread.nested) continue;
    final deadline = thread.snoozedUntil;
    final snoozed = deadline != null && deadline.isAfter(now);
    final activity = activityAt(thread, now);
    final pending = thread.hint != null || pendingParents.contains(thread.id);
    final keep = thread.pinned || thread.running || pending;
    final older =
        !keep &&
        (thread.settled ||
            snoozed ||
            (activity != null && !activity.isAfter(cutoff)));

    if (snoozed) {
      schedule(deadline);
    } else if (!keep && !older && activity != null) {
      schedule(activity.add(_autoSettleAfter));
    }
    if (older) {
      olderCount++;
      if (!includeOlder) continue;
    }

    final group = groups.putIfAbsent(
      thread.projectId,
      () => _Group(shell.projects[thread.projectId]!),
    );
    final time = activity?.microsecondsSinceEpoch ?? -1;
    if (time > group.latest) group.latest = time;
    if (pending) group.pending = true;
    group.items.add((thread: thread, activity: time, older: older));
  }

  final projects = groups.values.toList()
    ..sort((a, b) {
      if (a.project.pinned != b.project.pinned) {
        return a.project.pinned ? -1 : 1;
      }
      final byActivity = b.latest.compareTo(a.latest);
      return byActivity != 0
          ? byActivity
          : a.project.id.compareTo(b.project.id);
    });
  final entries = <HomeEntry>[];
  for (final group in projects) {
    final closed = collapsed.contains(group.project.id);
    final items = group.items;
    entries.add((
      project: group.project,
      thread: null,
      count: items.length,
      childPending: closed && group.pending,
      older: false,
    ));
    if (closed) continue;
    items.sort((a, b) {
      if (a.thread.pinned != b.thread.pinned) return a.thread.pinned ? -1 : 1;
      final byActivity = b.activity.compareTo(a.activity);
      return byActivity != 0 ? byActivity : a.thread.id.compareTo(b.thread.id);
    });
    for (final item in items) {
      entries.add((
        project: group.project,
        thread: item.thread.id,
        count: items.length,
        childPending: pendingParents.contains(item.thread.id),
        older: item.older,
      ));
    }
  }
  return (
    entries: entries,
    older: olderCount,
    unmatchedRequest: unmatchedRequest,
    hasProjects: shell.projects.isNotEmpty,
    nextChange: nextChange,
  );
}
