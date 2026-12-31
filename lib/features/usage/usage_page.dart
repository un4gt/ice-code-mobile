import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../connection/connection.dart';
import '../../protocol/models.dart';

/// Multi-environment Token & Cost Usage dashboard (`server.getUsageSummary`
/// & `POST /api/auth/environments/{id}/usage`).
///
/// Features:
/// - Single-row `[Cost | Tokens]` + `[24h | 7d | 30d | 90d]` responsive toggles;
/// - True `24h` hourly granularity (`resolution: 'hour'`, 24 enumerated hourly
///   slots) and full calendar-day enumeration for `7d` / `30d` / `90d`;
/// - Y-axis reference gridlines, multi-tick X-axis labels, and touch/mouse
///   scrubbing readout (`Tap / drag / hover` any bar to inspect exact slot);
/// - Responsive 2-column layout on wide tablets/desktop (`>= 620 dp`) matching
///   `t3coder` desktop & T3 Mobile, plus `Totals` & `Tokens by type` bar.
class UsagePage extends StatefulWidget {
  const UsagePage({
    super.key,
    required this.connection,
    this.embeddedInTab = false,
    this.selectedEnvFilterId,
    this.selectedProviderFilter,
    this.onProvidersDiscovered,
    this.refreshSignal,
  });

  final Connection connection;
  final bool embeddedInTab;
  final String? selectedEnvFilterId;
  final String? selectedProviderFilter;
  final ValueChanged<List<String>>? onProvidersDiscovered;
  final ValueNotifier<int>? refreshSignal;

  @override
  State<UsagePage> createState() => _UsagePageState();
}

enum _UsageMetricMode { cost, tokens }

class _ChartSlot {
  _ChartSlot({
    required this.key,
    required this.axisLabel,
    required this.detailLabel,
  });

  final String key;
  final String axisLabel;
  final String detailLabel;
  final Map<String, double> byProviderMetric = {};
  int tokens = 0;
  double costUsd = 0;

  double totalFor(_UsageMetricMode mode) =>
      mode == _UsageMetricMode.cost ? costUsd : tokens.toDouble();
}

class _CachedWindowPayload {
  const _CachedWindowPayload({
    required this.anchorUtc,
    required this.results,
  });

  final DateTime anchorUtc;
  final Map<String, ({UsageSummaryResult? summary, String? error})> results;
}

class _UsagePageState extends State<UsagePage> {
  _UsageMetricMode _metricMode = _UsageMetricMode.tokens;
  int _days = 30;
  int? _inspectedSlotIndex;
  final _cache = <int, _CachedWindowPayload>{};
  bool _loading = false;
  bool _missingDiagPermission = false;
  String? _topError;

  @override
  void initState() {
    super.initState();
    widget.refreshSignal?.addListener(_onExternalRefresh);
    _fetch();
  }

  @override
  void didUpdateWidget(covariant UsagePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshSignal != widget.refreshSignal) {
      oldWidget.refreshSignal?.removeListener(_onExternalRefresh);
      widget.refreshSignal?.addListener(_onExternalRefresh);
    }
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_onExternalRefresh);
    super.dispose();
  }

  void _onExternalRefresh() => _fetch(force: true);

  static String _formatDay(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}';

  static String formatCompactTokens(int count) {
    if (count >= 1000000000) {
      final v = count / 1000000000;
      return '${v.toStringAsFixed(v >= 100 ? 0 : v >= 10 ? 1 : 2)}B';
    }
    if (count >= 1000000) {
      final v = count / 1000000;
      return '${v.toStringAsFixed(v >= 100 ? 0 : v >= 10 ? 1 : 2)}M';
    }
    if (count >= 1000) {
      final v = count / 1000;
      return '${v.toStringAsFixed(v >= 100 ? 0 : 1)}K';
    }
    return '$count';
  }

  static String formatAxisMetric(double value, _UsageMetricMode mode) {
    if (value <= 0) return mode == _UsageMetricMode.cost ? '\$0' : '0';
    if (mode == _UsageMetricMode.cost) {
      if (value >= 1000) {
        return '\$${(value / 1000).toStringAsFixed(value >= 10000 ? 0 : 1)}K';
      }
      if (value >= 10) return '\$${value.toStringAsFixed(0)}';
      if (value >= 1) return '\$${value.toStringAsFixed(1)}';
      return '\$${value.toStringAsFixed(2)}';
    }
    return formatCompactTokens(value.round());
  }

  static String formatUsd(double usd) {
    if (usd >= 1000) {
      final whole = usd.toStringAsFixed(2);
      final parts = whole.split('.');
      final reg = RegExp(r'\B(?=(\d{3})+(?!\d))');
      return '\$${parts[0].replaceAllMapped(reg, (_) => ',')}.${parts[1]}';
    }
    return '\$${usd.toStringAsFixed(2)}';
  }

  Future<void> _fetch({bool force = false}) async {
    if (!force && _cache.containsKey(_days)) return;
    if (!widget.connection.canReadDiagnostics) {
      setState(() {
        _missingDiagPermission = true;
        _topError = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _missingDiagPermission = false;
      _topError = null;
    });

    final now = DateTime.now().toUtc();
    final isHourly = _days <= 1;
    final endHourUtc = DateTime.utc(now.year, now.month, now.day, now.hour);
    final startHourUtc = endHourUtc.subtract(const Duration(hours: 23));
    final untilTimeUtc = endHourUtc
        .add(const Duration(hours: 1))
        .subtract(const Duration(milliseconds: 1));

    final sinceDay = isHourly
        ? _formatDay(startHourUtc.subtract(const Duration(days: 1)))
        : _formatDay(now.subtract(Duration(days: _days - 1)));
    final untilDay = isHourly
        ? _formatDay(endHourUtc.add(const Duration(days: 1)))
        : _formatDay(now);

    try {
      final res = await widget.connection.fetchUsageAcrossEnvironments(
        sinceDay: sinceDay,
        untilDay: untilDay,
        timeZone: 'UTC',
        resolution: isHourly ? 'hour' : 'day',
        sinceTime: isHourly ? startHourUtc.toIso8601String() : null,
        untilTime: isHourly ? untilTimeUtc.toIso8601String() : null,
      );
      if (!mounted) return;
      setState(() {
        _cache[_days] = _CachedWindowPayload(
          anchorUtc: isHourly
              ? endHourUtc
              : DateTime.utc(now.year, now.month, now.day),
          results: res,
        );
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _topError = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = widget.connection.preferences;
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final s = IceStrings.fromCode(prefs.languageCode);
        final shell = IceShellColors.of(context);
        final content = IceLocaleScope(
          languageCode: prefs.languageCode,
          child: Builder(builder: (ctx) => _buildContent(ctx, shell, s)),
        );
        if (widget.embeddedInTab) return content;

        return Scaffold(
          backgroundColor: shell.frame,
          appBar: AppBar(
            title: Text(s.usageTitle),
            actions: [
              IconButton(
                tooltip: s.refreshUsageTooltip,
                onPressed: _loading ? null : () => _fetch(force: true),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: ScreenSheetCard(child: content),
        );
      },
    );
  }

  Widget _buildContent(
    BuildContext context,
    IceShellColors shell,
    IceStrings s,
  ) {
    final envs = widget.connection.environments;
    final payload = _cache[_days];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final metricToggle = _PillSegmentRow<_UsageMetricMode>(
                key: const ValueKey('usage-metric-toggle'),
                items: [
                  (_UsageMetricMode.cost, s.metricCost),
                  (_UsageMetricMode.tokens, s.metricTokens),
                ],
                selected: _metricMode,
                onChanged: (next) => setState(() => _metricMode = next),
              );
              final rangeToggle = _PillSegmentRow<int>(
                key: const ValueKey('usage-range-toggle'),
                items: const [
                  (1, '24h'),
                  (7, '7d'),
                  (30, '30d'),
                  (90, '90d'),
                ],
                selected: _days,
                onChanged: (next) {
                  setState(() {
                    _days = next;
                    _inspectedSlotIndex = null;
                  });
                  _fetch();
                },
              );

              if (constraints.maxWidth >= 430) {
                return Row(
                  children: [
                    SizedBox(width: 146, child: metricToggle),
                    const Spacer(),
                    SizedBox(width: 236, child: rangeToggle),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(flex: 37, child: metricToggle),
                  const SizedBox(width: 8),
                  Expanded(flex: 63, child: rangeToggle),
                ],
              );
            },
          ),
        ),
        Expanded(
          child: _missingDiagPermission || _topError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text(
                      _missingDiagPermission
                          ? s.missingDiagnosticsScope
                          : _topError!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: shell.muted),
                    ),
                  ),
                )
              : _loading && payload == null
              ? const Center(child: CircularProgressIndicator.adaptive())
              : envs == null || payload == null
              ? Center(
                  child: Text(
                    s.noUsageData,
                    style: TextStyle(color: shell.muted),
                  ),
                )
              : _buildAggregatedDashboard(context, shell, s, envs, payload),
        ),
      ],
    );
  }

  List<_ChartSlot> _enumerateWindowSlots(DateTime anchorUtc, IceStrings s) {
    if (_days <= 1) {
      final startHour = anchorUtc.subtract(const Duration(hours: 23));
      return [
        for (var i = 0; i < 24; i++)
          () {
            final instant = startHour.add(Duration(hours: i));
            final epochHour = instant.millisecondsSinceEpoch ~/ 3600000;
            return _ChartSlot(
              key: 'H:$epochHour',
              axisLabel: s.hourAxisLabel(instant),
              detailLabel: s.hourAxisLabel(instant, includeDate: true),
            );
          }(),
      ];
    }

    final startDay = anchorUtc.subtract(Duration(days: _days - 1));
    return [
      for (var i = 0; i < _days; i++)
        () {
          final dayStr = _formatDay(startDay.add(Duration(days: i)));
          final label = s.shortDateLabel(dayStr);
          return _ChartSlot(
            key: 'D:$dayStr',
            axisLabel: label,
            detailLabel: label,
          );
        }(),
    ];
  }

  Widget _buildAggregatedDashboard(
    BuildContext context,
    IceShellColors shell,
    IceStrings s,
    dynamic envs,
    _CachedWindowPayload payload,
  ) {
    final isHourly = _days <= 1;
    final filterEnv = widget.selectedEnvFilterId;
    final filterProvider = widget.selectedProviderFilter;
    var totalTokens = 0;
    var cachedTokens = 0;
    var uncachedTokens = 0;
    var outputTokens = 0;
    var totalCost = 0.0;
    var totalSavings = 0.0;
    var totalSessions = 0;

    final slots = _enumerateWindowSlots(payload.anchorUtc, s);
    final slotByKey = <String, _ChartSlot>{
      for (final slot in slots) slot.key: slot,
    };

    final discoveredProviders = <String, int>{};
    final byProvider =
        <String, ({int tokens, double cost, int sessions})>{};
    final errors = <({String label, String error})>[];

    for (final env in envs.choices) {
      if (filterEnv != null && env.id != filterEnv) continue;
      final label = envs.displayLabel(env) as String;
      final entry = payload.results[env.id];
      if (entry?.error != null) {
        errors.add((label: label, error: entry!.error!));
        continue;
      }
      final summary = entry?.summary;
      if (summary == null) continue;
      for (final b in summary.buckets) {
        final provKey = _displayProviderName(b.provider);
        discoveredProviders[provKey] =
            (discoveredProviders[provKey] ?? 0) + b.totalTokens;
        if (filterProvider != null && provKey != filterProvider) continue;

        _ChartSlot? targetSlot;
        if (isHourly) {
          if (b.hourStart != null) {
            final parsed = DateTime.tryParse(b.hourStart!)?.toUtc();
            if (parsed != null) {
              final epochHour = parsed.millisecondsSinceEpoch ~/ 3600000;
              targetSlot = slotByKey['H:$epochHour'];
            }
          } else if (b.day == _formatDay(payload.anchorUtc) &&
              slots.isNotEmpty) {
            // Fallback for minimal mock servers that omit hourStart
            targetSlot = slots.last;
          }
          if (targetSlot == null) continue;
        } else {
          targetSlot = slotByKey['D:${b.day}'];
          if (targetSlot == null) continue;
        }

        totalTokens += b.totalTokens;
        cachedTokens += b.cachedInputTokens;
        uncachedTokens += b.uncachedInputTokens + b.cacheCreationTokens;
        outputTokens += b.outputTokens;
        totalCost += b.costUsd;
        totalSavings += b.cacheSavingsUsd;
        totalSessions += b.sessions;

        final prev =
            byProvider[provKey] ?? (tokens: 0, cost: 0.0, sessions: 0);
        byProvider[provKey] = (
          tokens: prev.tokens + b.totalTokens,
          cost: prev.cost + b.costUsd,
          sessions: prev.sessions + b.sessions,
        );

        final metricVal = _metricMode == _UsageMetricMode.cost
            ? b.costUsd
            : b.totalTokens.toDouble();
        targetSlot.tokens += b.totalTokens;
        targetSlot.costUsd += b.costUsd;
        targetSlot.byProviderMetric[provKey] =
            (targetSlot.byProviderMetric[provKey] ?? 0) + metricVal;
      }
    }

    if (widget.onProvidersDiscovered != null &&
        discoveredProviders.isNotEmpty) {
      final ranked = discoveredProviders.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      widget.onProvidersDiscovered!(ranked.map((e) => e.key).toList());
    }

    final sortedProviders = byProvider.entries.toList()
      ..sort(
        (a, b) => _metricMode == _UsageMetricMode.cost
            ? b.value.cost.compareTo(a.value.cost)
            : b.value.tokens.compareTo(a.value.tokens),
      );

    final chartTitle = isHourly
        ? (_metricMode == _UsageMetricMode.cost
              ? s.hourlyCostTitle
              : s.hourlyTokensTitle)
        : (_metricMode == _UsageMetricMode.cost
              ? s.dailyCostTitle
              : s.dailyTokensTitle);

    final validInspected =
        (_inspectedSlotIndex != null &&
            _inspectedSlotIndex! >= 0 &&
            _inspectedSlotIndex! < slots.length)
        ? slots[_inspectedSlotIndex!]
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 620;

        Widget buildHeadline() {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _metricMode == _UsageMetricMode.cost
                    ? formatUsd(totalCost)
                    : formatCompactTokens(totalTokens),
                style: TextStyle(
                  fontSize: wide ? 36 : 38,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.1,
                  color: shell.ink,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                s.sessionsCount(totalSessions),
                style: TextStyle(
                  fontSize: 14.5,
                  color: shell.muted,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          );
        }

        Widget buildProviderRows({required bool compact}) {
          if (sortedProviders.isEmpty) return const SizedBox.shrink();
          return Column(
            children: [
              for (final entry in sortedProviders)
                _ProviderBreakdownRow(
                  providerName: entry.key,
                  tokens: entry.value.tokens,
                  costUsd: entry.value.cost,
                  sessions: entry.value.sessions,
                  sharePercent: _metricMode == _UsageMetricMode.cost
                      ? (totalCost > 0
                            ? (entry.value.cost / totalCost) * 100
                            : 0)
                      : (totalTokens > 0
                            ? (entry.value.tokens / totalTokens) * 100
                            : 0),
                  metricMode: _metricMode,
                  compact: compact,
                  shell: shell,
                  s: s,
                ),
            ],
          );
        }

        Widget buildChartSection({required double chartHeight}) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      chartTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: shell.muted,
                      ),
                    ),
                  ),
                  if (validInspected != null)
                    GestureDetector(
                      onTap: () => setState(() => _inspectedSlotIndex = null),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          color: shell.sheet,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: shell.subtleBorder),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${validInspected.detailLabel} · '
                              '${_metricMode == _UsageMetricMode.cost ? formatUsd(validInspected.costUsd) : formatCompactTokens(validInspected.tokens)}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: shell.ink,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.close_rounded,
                              size: 12,
                              color: shell.muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _InteractiveUsageChart(
                slots: slots,
                metricMode: _metricMode,
                height: chartHeight,
                wide: wide,
                inspectedIndex: _inspectedSlotIndex,
                onInspectChanged: (idx) {
                  if (_inspectedSlotIndex != idx) {
                    setState(() => _inspectedSlotIndex = idx);
                  }
                },
                emptyLabel: s.noActivityInWindow,
                shell: shell,
              ),
            ],
          );
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 96),
          children: [
            // Partial failure banners (never silently treated as 0!)
            for (final err in errors)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.errorContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  s.envUsageReadFailed(err.label, err.error),
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),

            if (wide)
              // Wide Tablet / Landscape 2-Column Hero Layout (matches t3coder desktop & T3 Mobile)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: shell.groupedCard,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 248,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          buildHeadline(),
                          if (sortedProviders.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            buildProviderRows(compact: true),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(child: buildChartSection(chartHeight: 204)),
                  ],
                ),
              )
            else
              // Portrait Phone Single-Column Hero Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: shell.groupedCard,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    buildHeadline(),
                    const SizedBox(height: 18),
                    buildChartSection(chartHeight: 168),
                    if (sortedProviders.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      buildProviderRows(compact: false),
                    ],
                  ],
                ),
              ),

            const SizedBox(height: 14),

            // Totals & Tokens-by-Type Proportion Card
            _TotalsBreakdownCard(
              totalTokens: totalTokens,
              cachedTokens: cachedTokens,
              uncachedTokens: uncachedTokens,
              outputTokens: outputTokens,
              totalSavings: totalSavings,
              shell: shell,
              s: s,
            ),
          ],
        );
      },
    );
  }

  static String _displayProviderName(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower.contains('codex') || lower.contains('openai')) return 'Codex';
    if (lower.contains('antigravity') || lower.contains('gemini')) {
      return 'Antigravity';
    }
    if (lower.contains('claude') || lower.contains('anthropic')) {
      return 'Claude';
    }
    if (lower == 'pi' ||
        lower.startsWith('pi-') ||
        lower.contains('deepseek')) {
      return 'Pi';
    }
    if (lower.contains('opencode')) return 'OpenCode';
    if (lower.contains('cursor')) return 'Cursor';
    if (lower.contains('grok')) return 'Grok';
    if (lower.contains('muse')) return 'Muse';
    if (lower.contains('freehand')) return 'FreeHand';
    if (lower == 'acp') return 'ACP';
    return raw.isEmpty ? 'Other' : raw;
  }
}

Color _providerSeriesColor(String providerName, bool dark) {
  return switch (providerName) {
    'Codex' => dark ? const Color(0xFFD4D4D8) : const Color(0xFF333338),
    'Antigravity' => const Color(0xFF8B7CF6),
    'Claude' => const Color(0xFFD97757),
    'Pi' => const Color(0xFF10B981),
    'OpenCode' => const Color(0xFF0EA5E9),
    'Cursor' => const Color(0xFF6366F1),
    'Grok' => const Color(0xFFF59E0B),
    'Muse' => const Color(0xFF0081FB),
    _ => const Color(0xFF3B82F6),
  };
}

double _niceAxisCeiling(double peak) {
  if (peak <= 0) return 1;
  final exp = (math.log(peak) / math.ln10).floor();
  final mag = math.pow(10.0, exp).toDouble();
  final norm = peak / mag;
  final step = norm <= 1.2
      ? 1.2
      : norm <= 1.5
      ? 1.5
      : norm <= 2.0
      ? 2.0
      : norm <= 2.5
      ? 2.5
      : norm <= 3.0
      ? 3.0
      : norm <= 4.0
      ? 4.0
      : norm <= 5.0
      ? 5.0
      : norm <= 6.0
      ? 6.0
      : norm <= 8.0
      ? 8.0
      : 10.0;
  return step * mag;
}

class _PillSegmentRow<T> extends StatelessWidget {
  const _PillSegmentRow({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
  });

  final List<(T, String)> items;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    return Container(
      height: 36,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: shell.groupedCard,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: [
          for (final (value, label) in items)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(value),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: value == selected ? shell.sheet : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: value == selected
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: value == selected
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: value == selected ? shell.ink : shell.muted,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Interactive stacked bar chart with Y-axis reference gridlines, multi-tick
/// X-axis labels, adaptive bar width (supports 24h, 7d, 30d, 90d without
/// overflow or single-bar brick stretching), and mouse/touch scrubbing.
class _InteractiveUsageChart extends StatelessWidget {
  const _InteractiveUsageChart({
    required this.slots,
    required this.metricMode,
    required this.height,
    required this.wide,
    required this.inspectedIndex,
    required this.onInspectChanged,
    required this.emptyLabel,
    required this.shell,
  });

  final List<_ChartSlot> slots;
  final _UsageMetricMode metricMode;
  final double height;
  final bool wide;
  final int? inspectedIndex;
  final ValueChanged<int?> onInspectChanged;
  final String emptyLabel;
  final IceShellColors shell;

  List<int> _tickIndices(int n) {
    if (n <= 1) return const [0];
    if (n <= 7) {
      return [0, n ~/ 2, n - 1];
    }
    if (wide && n >= 20) {
      return [0, n ~/ 4, n ~/ 2, (n * 3) ~/ 4, n - 1];
    }
    return [0, n ~/ 3, (n * 2) ~/ 3, n - 1];
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    var peak = 0.0;
    for (final slot in slots) {
      final v = slot.totalFor(metricMode);
      if (v > peak) peak = v;
    }

    if (slots.isEmpty || peak <= 0) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            emptyLabel,
            style: TextStyle(color: shell.muted, fontSize: 13.5),
          ),
        ),
      );
    }

    final ceiling = _niceAxisCeiling(peak);
    final topLabel = _UsagePageState.formatAxisMetric(ceiling, metricMode);
    final midLabel = _UsagePageState.formatAxisMetric(ceiling / 2, metricMode);
    final zeroLabel = metricMode == _UsageMetricMode.cost ? '\$0' : '0';
    final ticks = _tickIndices(slots.length);

    return Column(
      children: [
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Y-axis labels column
              SizedBox(
                width: 40,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      topLabel,
                      style: TextStyle(fontSize: 11, color: shell.muted),
                    ),
                    Text(
                      midLabel,
                      style: TextStyle(fontSize: 11, color: shell.muted),
                    ),
                    Text(
                      zeroLabel,
                      style: TextStyle(fontSize: 11, color: shell.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              // Plot canvas with hover & touch scrub gestures
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final plotW = constraints.maxWidth;
                    int indexAtDx(double dx) {
                      if (plotW <= 0 || slots.isEmpty) return 0;
                      return ((dx / plotW) * slots.length)
                          .floor()
                          .clamp(0, slots.length - 1);
                    }

                    return MouseRegion(
                      onHover: (e) =>
                          onInspectChanged(indexAtDx(e.localPosition.dx)),
                      onExit: (_) => onInspectChanged(null),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (d) {
                          final idx = indexAtDx(d.localPosition.dx);
                          onInspectChanged(
                            inspectedIndex == idx ? null : idx,
                          );
                        },
                        onHorizontalDragStart: (d) =>
                            onInspectChanged(indexAtDx(d.localPosition.dx)),
                        onHorizontalDragUpdate: (d) =>
                            onInspectChanged(indexAtDx(d.localPosition.dx)),
                        child: CustomPaint(
                          size: Size(plotW, height),
                          painter: _UsageBarsPainter(
                            slots: slots,
                            metricMode: metricMode,
                            ceiling: ceiling,
                            inspectedIndex: inspectedIndex,
                            dark: dark,
                            gridColor: shell.subtleBorder,
                            highlightColor: shell.primaryAccent,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(left: 46),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final idx in ticks)
                Text(
                  slots[idx].axisLabel,
                  style: TextStyle(fontSize: 11.5, color: shell.muted),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _UsageBarsPainter extends CustomPainter {
  const _UsageBarsPainter({
    required this.slots,
    required this.metricMode,
    required this.ceiling,
    required this.inspectedIndex,
    required this.dark,
    required this.gridColor,
    required this.highlightColor,
  });

  final List<_ChartSlot> slots;
  final _UsageMetricMode metricMode;
  final double ceiling;
  final int? inspectedIndex;
  final bool dark;
  final Color gridColor;
  final Color highlightColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final topPad = 6.0;
    final plotH = math.max(10.0, h - topPad);

    // 1. Horizontal reference gridlines (100%, 50%, 0%)
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: dark ? 0.65 : 0.85)
      ..strokeWidth = 1.0;
    for (final frac in const [0.0, 0.5, 1.0]) {
      final y = topPad + plotH * frac;
      canvas.drawLine(Offset(0, y), Offset(w, y), gridPaint);
    }

    final n = slots.length;
    if (n == 0) return;
    final stride = w / n;
    final gap = n >= 60
        ? 1.2
        : n >= 25
        ? 2.6
        : n >= 16
        ? 3.6
        : 8.0;
    final maxBarW = n <= 10 ? 28.0 : (n <= 24 ? 18.0 : 22.0);
    final barW = (stride - gap).clamp(1.2, maxBarW);
    final radius = Radius.circular((barW * 0.28).clamp(1.2, 5.0));

    // Optional vertical highlight column when scrubbing/hovering
    if (inspectedIndex != null &&
        inspectedIndex! >= 0 &&
        inspectedIndex! < n) {
      final cx = (inspectedIndex! + 0.5) * stride;
      final bandW = math.max(barW + 6, stride * 0.86);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(cx - bandW / 2, 0, bandW, h),
          const Radius.circular(6),
        ),
        Paint()..color = highlightColor.withValues(alpha: dark ? 0.14 : 0.08),
      );
    }

    // 2. Stacked bars per slot
    for (var i = 0; i < n; i++) {
      final slot = slots[i];
      final slotTotal = slot.totalFor(metricMode);
      final cx = (i + 0.5) * stride;
      final left = cx - barW / 2;
      final dimmed = inspectedIndex != null && inspectedIndex != i;
      final alpha = dimmed ? 0.38 : 1.0;

      if (slotTotal <= 0) {
        // Empty hour/day baseline tick so full 24h / 7d / 30d window stays legible
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, h - 2.2, barW, 2.2),
            const Radius.circular(1.2),
          ),
          Paint()
            ..color = gridColor.withValues(
              alpha: (dark ? 0.55 : 0.85) * alpha,
            ),
        );
        continue;
      }

      final totalBarH = ((slotTotal / ceiling) * plotH).clamp(3.5, plotH);
      final topY = h - totalBarH;
      final barRect = Rect.fromLTWH(left, topY, barW, totalBarH);

      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndCorners(
          barRect,
          topLeft: radius,
          topRight: radius,
          bottomLeft: const Radius.circular(1.5),
          bottomRight: const Radius.circular(1.5),
        ),
      );

      var cursorBottom = h;
      for (final entry in slot.byProviderMetric.entries) {
        if (entry.value <= 0) continue;
        final segH = (entry.value / slotTotal) * totalBarH;
        final segTop = (cursorBottom - segH).clamp(topY, h);
        final baseColor = _providerSeriesColor(entry.key, dark);
        canvas.drawRect(
          Rect.fromLTRB(left, segTop, left + barW, cursorBottom),
          Paint()..color = baseColor.withValues(alpha: alpha),
        );
        cursorBottom = segTop;
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _UsageBarsPainter oldDelegate) =>
      oldDelegate.slots != slots ||
      oldDelegate.metricMode != metricMode ||
      oldDelegate.ceiling != ceiling ||
      oldDelegate.inspectedIndex != inspectedIndex ||
      oldDelegate.dark != dark;
}

class _TotalsBreakdownCard extends StatelessWidget {
  const _TotalsBreakdownCard({
    required this.totalTokens,
    required this.cachedTokens,
    required this.uncachedTokens,
    required this.outputTokens,
    required this.totalSavings,
    required this.shell,
    required this.s,
  });

  final int totalTokens;
  final int cachedTokens;
  final int uncachedTokens;
  final int outputTokens;
  final double totalSavings;
  final IceShellColors shell;
  final IceStrings s;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final sumTyped = uncachedTokens + cachedTokens + outputTokens;
    final inputColor = dark ? const Color(0xFF71717A) : const Color(0xFF6E6F78);
    final cacheColor = dark ? const Color(0xFFA1A1AA) : const Color(0xFFB4B6C0);
    final outColor = dark ? const Color(0xFFF4F4F5) : const Color(0xFF232428);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: shell.groupedCard,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.totalsTitle,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: shell.ink,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 26,
            runSpacing: 14,
            children: [
              _StatColumn(
                label: s.processedTokens,
                value: _UsagePageState.formatCompactTokens(totalTokens),
                shell: shell,
              ),
              _StatColumn(
                label: s.cachedInput,
                value: _UsagePageState.formatCompactTokens(cachedTokens),
                shell: shell,
              ),
              _StatColumn(
                label: s.uncachedInput,
                value: _UsagePageState.formatCompactTokens(uncachedTokens),
                shell: shell,
              ),
              _StatColumn(
                label: s.outputLabel,
                value: _UsagePageState.formatCompactTokens(outputTokens),
                shell: shell,
              ),
              _StatColumn(
                label: s.cacheSavings,
                value: _UsagePageState.formatUsd(totalSavings),
                shell: shell,
              ),
            ],
          ),
          if (sumTyped > 0) ...[
            const SizedBox(height: 16),
            Text(
              s.tokensByType,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: shell.muted,
              ),
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 7,
                child: Row(
                  children: [
                    if (uncachedTokens > 0)
                      Expanded(
                        flex: ((uncachedTokens / sumTyped) * 1000)
                            .round()
                            .clamp(12, 1000),
                        child: Container(color: inputColor),
                      ),
                    if (cachedTokens > 0)
                      Expanded(
                        flex: ((cachedTokens / sumTyped) * 1000)
                            .round()
                            .clamp(12, 1000),
                        child: Container(color: cacheColor),
                      ),
                    if (outputTokens > 0)
                      Expanded(
                        flex: ((outputTokens / sumTyped) * 1000)
                            .round()
                            .clamp(12, 1000),
                        child: Container(color: outColor),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                _LegendDotLabel(
                  color: inputColor,
                  text:
                      '${s.uncachedInput} ${_UsagePageState.formatCompactTokens(uncachedTokens)}',
                  shell: shell,
                ),
                _LegendDotLabel(
                  color: cacheColor,
                  text:
                      '${s.cachedInput} ${_UsagePageState.formatCompactTokens(cachedTokens)}',
                  shell: shell,
                ),
                _LegendDotLabel(
                  color: outColor,
                  text:
                      '${s.outputLabel} ${_UsagePageState.formatCompactTokens(outputTokens)}',
                  shell: shell,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _LegendDotLabel extends StatelessWidget {
  const _LegendDotLabel({
    required this.color,
    required this.text,
    required this.shell,
  });

  final Color color;
  final String text;
  final IceShellColors shell;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(text, style: TextStyle(fontSize: 11.5, color: shell.muted)),
      ],
    );
  }
}

class _ProviderBreakdownRow extends StatelessWidget {
  const _ProviderBreakdownRow({
    required this.providerName,
    required this.tokens,
    required this.costUsd,
    required this.sessions,
    required this.sharePercent,
    required this.metricMode,
    required this.compact,
    required this.shell,
    required this.s,
  });

  final String providerName;
  final int tokens;
  final double costUsd;
  final int sessions;
  final double sharePercent;
  final _UsageMetricMode metricMode;
  final bool compact;
  final IceShellColors shell;
  final IceStrings s;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final dotColor = _providerSeriesColor(providerName, dark);

    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 6.5 : 9),
      child: Row(
        children: [
          ProviderBrandGlyph(provider: providerName, size: compact ? 18 : 22),
          SizedBox(width: compact ? 9 : 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  providerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 14.5 : 16,
                    fontWeight: FontWeight.w600,
                    color: shell.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        s.providerShareSessions(
                          sharePercent.toStringAsFixed(1),
                          sessions,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compact ? 12 : 13.5,
                          color: shell.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                metricMode == _UsageMetricMode.cost
                    ? _UsagePageState.formatUsd(costUsd)
                    : _UsagePageState.formatCompactTokens(tokens),
                style: TextStyle(
                  fontSize: compact ? 15 : 16.5,
                  fontWeight: FontWeight.w700,
                  color: shell.ink,
                ),
              ),
              const SizedBox(height: 1.5),
              Text(
                metricMode == _UsageMetricMode.cost
                    ? _UsagePageState.formatCompactTokens(tokens)
                    : _UsagePageState.formatUsd(costUsd),
                style: TextStyle(
                  fontSize: compact ? 12 : 13.5,
                  color: shell.muted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  const _StatColumn({
    required this.label,
    required this.value,
    required this.shell,
  });

  final String label;
  final String value;
  final IceShellColors shell;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: shell.muted)),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: shell.ink,
          ),
        ),
      ],
    );
  }
}
