import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals;

import 'package:material_ui/material_ui.dart';

import '../app_theme.dart';
import 'token_format.dart';
import 'usage_bucket_readout.dart';
import 'usage_models.dart';
import 'usage_repository.dart';
import 'usage_trend.dart';
import 'usage_trend_plot.dart';

/// 名称和明细是主身份通道，颜色只作辅助。三个色槽在筛选后不释放。
class UsageSeriesRegistry {
  final _slots = <String, Map<String, int>>{};
  Map<String, int> register(
    UsageTrendSplit split,
    List<UsageTrendGroup> groups,
  ) {
    final slots = _slots.putIfAbsent(split.query, () => {});
    final incoming = groups.toList()
      ..sort((a, b) {
        final order = b.tokens.compareTo(a.tokens);
        return order == 0 ? a.id.compareTo(b.id) : order;
      });
    for (final group in incoming) {
      slots.putIfAbsent(group.id, () => slots.length < 3 ? slots.length : -1);
    }
    return Map.unmodifiable(slots);
  }
}

class UsageTrendCard extends StatefulWidget {
  const UsageTrendCard({
    super.key,
    required this.trend,
    required this.period,
    required this.split,
    required this.metric,
    required this.chartStyle,
    required this.isLoading,
    required this.error,
    required this.onPeriodChanged,
    required this.onSplitChanged,
    required this.onMetricChanged,
    required this.onChartStyleChanged,
    required this.onRefresh,
    this.summaryFallback,
    this.onOpenUsage,
    this.filters = const {},
    this.onFiltersChanged,
    this.refreshSeconds = 5,
    this.onRefreshSecondsChanged,
  });
  final UsageTrend? trend;
  final UsageTrendPeriod period;
  final UsageTrendSplit split;
  final UsageTrendMetric metric;
  final UsageTrendChartStyle chartStyle;
  final bool isLoading;
  final Object? error;
  final ValueChanged<UsageTrendPeriod> onPeriodChanged;
  final ValueChanged<UsageTrendSplit> onSplitChanged;
  final ValueChanged<UsageTrendMetric> onMetricChanged;
  final ValueChanged<UsageTrendChartStyle> onChartStyleChanged;
  final Future<void> Function() onRefresh;
  final UsageSummary? summaryFallback;
  final VoidCallback? onOpenUsage;
  final Map<String, String> filters;
  final ValueChanged<Map<String, String>>? onFiltersChanged;
  final int refreshSeconds;
  final ValueChanged<int>? onRefreshSecondsChanged;

  @override
  State<UsageTrendCard> createState() => _UsageTrendCardState();
}

class _UsageTrendCardState extends State<UsageTrendCard> {
  final _registry = UsageSeriesRegistry();
  // Do not let ExpansionTile or its SelectableText children read/write the
  // parent tab's saved scroll offset through an inherited PageStorageKey.
  final _storage = PageStorageBucket();
  UsageTrend? _lastGood;
  UsageTrend? _periodSnapshot;
  DateTime? _selected;
  int _filterRevision = 0;
  bool _texture = false;

  @override
  void initState() {
    super.initState();
    _rememberTrend();
  }

  void _rememberTrend() {
    final trend = widget.trend;
    if (trend != null) {
      _lastGood = trend;
      if (trend.day.isEmpty) _periodSnapshot = trend;
      if (_selected != null &&
          !trend.series.any(
            (p) => p.time == _selected && trend.hasStarted(p),
          )) {
        _selected = null;
      }
    } else if (!widget.isLoading && widget.error == null) {
      _periodSnapshot = _lastGood = null;
      _selected = null;
    }
  }

  @override
  void didUpdateWidget(covariant UsageTrendCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 单日查询只改变表格的详细程度，保留此前相同筛选的周期读数。
    if (oldWidget.period != widget.period ||
        !mapEquals(
          {...oldWidget.filters}..remove('day'),
          {...widget.filters}..remove('day'),
        )) {
      _periodSnapshot = null;
      _selected = null;
      _filterRevision++;
    } else if (widget.filters['day'] != oldWidget.filters['day']) {
      _selected = null;
    }
    _rememberTrend();
  }

  void _returnToPeriod() {
    setState(() => _selected = null);
    if (widget.filters.containsKey('day')) {
      widget.onFiltersChanged?.call({...widget.filters}..remove('day'));
    }
  }

  @override
  Widget build(BuildContext context) =>
      PageStorage(bucket: _storage, child: _buildCard(context));

  Widget _buildCard(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    final trend = widget.trend ?? (widget.isLoading ? _lastGood : null);
    final pendingOld = widget.trend == null && trend != null;
    final chartGroups =
        trend?.chartBy[widget.split.query] ??
        trend?.by[widget.split.query] ??
        const <UsageTrendGroup>[];
    final slots = _registry.register(widget.split, chartGroups);
    final colors = theme.brightness == Brightness.dark
        ? usageDarkSeries
        : usageLightSeries;
    final plot = trend == null
        ? <UsagePlotSeries>[]
        : usagePlotSeries(
            trend,
            widget.split,
            widget.metric,
            chartGroups,
            slots,
            colors,
            palette.secondary,
          );
    final selectedIndex =
        trend?.series.indexWhere(
          (p) => _selected != null
              ? p.time == _selected
              : trend.day.isNotEmpty && trend.dayKey(p) == trend.day,
        ) ??
        -1;
    final selected = selectedIndex < 0 || _selected == null
        ? null
        : trend!.series[selectedIndex];
    final hasData = plot.any(
      (series) => series.values.any((n) => n != null && n > 0),
    );
    final periodName =
        UsageTrendPeriod.values
            .where((p) => p.query == trend?.period)
            .firstOrNull
            ?.label ??
        '';
    final periodTotal = trend == null || trend.day.isEmpty
        ? trend?.total
        : _periodSnapshot?.total;
    final metric = widget.metric;
    final periodValue = periodTotal?.valueFor(metric);
    final scope = periodName == '今天' ? '今日' : periodName;
    final headline = switch (metric) {
      UsageTrendMetric.tokens => '$scope已确认 Token',
      UsageTrendMetric.cost => '$scope费用（USD）',
      UsageTrendMetric.ttft => '$scope平均首字延迟',
      _ => '$scope${metric.label}',
    };

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('用量趋势', style: theme.textTheme.titleMedium),
                ),
                IconButton(
                  onPressed: widget.isLoading ? null : () => widget.onRefresh(),
                  tooltip: '刷新用量趋势',
                  icon: widget.isLoading
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                ),
                if (trend != null)
                  PopupMenuButton<_TrendAction>(
                    tooltip: '更多趋势选项',
                    icon: const Icon(Icons.more_horiz),
                    onSelected: (action) {
                      switch (action) {
                        case _TrendAction.time:
                          _openBuckets(trend, plot);
                        case _TrendAction.texture:
                          setState(() => _texture = !_texture);
                        case _TrendAction.about:
                          _openAbout(trend);
                      }
                    },
                    itemBuilder: (_) => [
                      if (trend.series.isNotEmpty)
                        const PopupMenuItem(
                          value: _TrendAction.time,
                          child: Text('时间明细'),
                        ),
                      const PopupMenuItem(
                        value: _TrendAction.about,
                        child: Text('统计口径'),
                      ),
                      CheckedPopupMenuItem(
                        value: _TrendAction.texture,
                        checked: _texture,
                        child: const Text('纹理辅助'),
                      ),
                    ],
                  ),
                if (widget.onOpenUsage != null)
                  IconButton(
                    onPressed: widget.onOpenUsage,
                    tooltip: '打开请求账本',
                    icon: const Icon(Icons.receipt_long_outlined, size: 20),
                  ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final period in UsageTrendPeriod.values)
                  ChoiceChip(
                    label: Text(period.label),
                    selected: period == widget.period,
                    onSelected: (_) => widget.onPeriodChanged(period),
                    showCheckmark: false,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final dimension = _select<UsageTrendSplit>(
                  label: '拆分维度',
                  value: widget.split,
                  values: {
                    for (final split in UsageTrendSplit.values)
                      split: split.label,
                  },
                  choose: widget.onSplitChanged,
                );
                final metric = _select<UsageTrendMetric>(
                  label: '指标',
                  value: widget.metric,
                  values: {
                    for (final metric in UsageTrendMetric.values)
                      metric: metric.label,
                  },
                  choose: widget.onMetricChanged,
                );
                if (constraints.maxWidth < 290) {
                  return Column(
                    children: [dimension, const SizedBox(height: 12), metric],
                  );
                }
                return Row(
                  children: [
                    Expanded(flex: 3, child: dimension),
                    const SizedBox(width: 8),
                    Expanded(flex: 2, child: metric),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<UsageTrendChartStyle>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: UsageTrendChartStyle.bars,
                      icon: Icon(Icons.bar_chart_rounded),
                      label: Text('柱状'),
                      tooltip: '柱状图',
                    ),
                    ButtonSegment(
                      value: UsageTrendChartStyle.line,
                      icon: Icon(Icons.show_chart_rounded),
                      label: Text('折线'),
                      tooltip: '折线图',
                    ),
                  ],
                  selected: {widget.chartStyle},
                  onSelectionChanged: (set) =>
                      widget.onChartStyleChanged(set.single),
                ),
                if (widget.onFiltersChanged != null)
                  TextButton.icon(
                    onPressed: () => _openFilters(trend),
                    icon: const Icon(Icons.filter_list_rounded, size: 18),
                    label: Text(
                      widget.filters.isEmpty
                          ? '筛选'
                          : '筛选 (${widget.filters.length})',
                    ),
                  ),
                if (widget.onRefreshSecondsChanged != null)
                  PopupMenuButton<int>(
                    tooltip: '自动刷新间隔',
                    onSelected: widget.onRefreshSecondsChanged,
                    itemBuilder: (_) => [
                      for (final seconds in [0, 5, 10, 30, 60, 300, 900, 1800])
                        PopupMenuItem(
                          value: seconds,
                          child: Text(_refreshLabel(seconds)),
                        ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 14,
                        horizontal: 4,
                      ),
                      child: Text(
                        _refreshLabel(widget.refreshSeconds),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ),
              ],
            ),
            if (widget.filters.isNotEmpty)
              Wrap(
                spacing: 4,
                children: [
                  for (final entry in widget.filters.entries)
                    InputChip(
                      label: Text(
                        '${_filterNames[entry.key] ?? entry.key}：${_filterValueLabel(trend, entry.key, entry.value)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                      onDeleted: widget.onFiltersChanged == null
                          ? null
                          : () => widget.onFiltersChanged!(
                              {...widget.filters}..remove(entry.key),
                            ),
                    ),
                  TextButton(
                    onPressed: () => widget.onFiltersChanged?.call({}),
                    child: const Text('清除筛选'),
                  ),
                ],
              ),
            if (trend != null &&
                (trend.zoneLabel.isNotEmpty ||
                    trend.rangeLabel.isNotEmpty ||
                    trend.day.isNotEmpty)) ...[
              const SizedBox(height: 6),
              if (trend.zoneLabel.isNotEmpty)
                Text(trend.zoneLabel, style: theme.textTheme.bodySmall),
              if (trend.rangeLabel.isNotEmpty)
                Text(trend.rangeLabel, style: theme.textTheme.bodySmall),
              if (trend.day.isNotEmpty)
                Text(
                  periodTotal == null
                      ? '已查询网关日 ${trend.day} 完整统计，缺少周期合计'
                      : '已查询网关日 ${trend.day} 完整统计，顶部沿用上次周期读数',
                  style: theme.textTheme.bodySmall,
                ),
            ],
            if (pendingOld)
              Text(
                '正在读取 ${widget.period.label}；以下暂为 $periodName 上次读数（可能属于上次筛选）',
                style: theme.textTheme.bodySmall,
              ),
            if (widget.error != null)
              Row(
                children: [
                  const Icon(Icons.info_outline, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _errorLabel(widget.error),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    onPressed: () => widget.onRefresh(),
                    child: const Text('重试'),
                  ),
                ],
              ),
            const SizedBox(height: 14),
            // 原网关摘要与 Requests 聚合的来源范围不同，不能拼接成同一读数。
            if (trend == null &&
                widget.summaryFallback != null &&
                widget.filters.isEmpty &&
                metric == UsageTrendMetric.tokens &&
                widget.period == UsageTrendPeriod.today)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '网关摘要（趋势尚未就绪，非完整账本统计）',
                    style: theme.textTheme.bodySmall,
                  ),
                  if (widget.summaryFallback!.since != null)
                    Text(
                      '网关摘要起点（手机时间）${formatLocalTimestamp(widget.summaryFallback!.since!)}；截止时间未提供',
                      style: theme.textTheme.bodySmall,
                    ),
                  Text(
                    formatTokens(widget.summaryFallback!.allTokens),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: palette.ink,
                    ),
                  ),
                ],
              )
            else ...[
              Text(headline, style: theme.textTheme.bodySmall),
              Text(
                periodValue == null
                    ? (trend == null ? '—' : '未提供')
                    : metric == UsageTrendMetric.tokens
                    ? formatTokens(periodTotal!.tokens)
                    : formatUsageMetric(metric, periodValue),
                key: const ValueKey('usage-period-value'),
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: palette.ink,
                ),
              ),
              if (periodTotal != null)
                Text(
                  _summaryText(periodTotal, metric),
                  style: theme.textTheme.bodySmall,
                ),
            ],
            const SizedBox(height: 12),
            if (trend == null)
              _empty(widget.error == null ? '正在等待网关用量趋势' : '暂无可显示的趋势数据')
            else if (trend.day.isEmpty &&
                trend.total.has('calls') &&
                trend.total.calls == 0)
              _empty('当前周期没有已记录请求')
            else if (trend.series.isEmpty)
              _empty('网关未返回可绘制的时段')
            else if (!hasData)
              _empty(_emptyLabel(widget.metric))
            else
              UsageTrendPlot(
                key: const ValueKey('usage-trend-plot'),
                trend: trend,
                series: plot,
                metric: widget.metric,
                style: widget.chartStyle,
                selected: selectedIndex < 0 ? null : selectedIndex,
                texture: _texture,
                onSelect: (index) {
                  if (pendingOld) return;
                  if (index == null) {
                    _returnToPeriod();
                  } else {
                    final point = trend.series[index];
                    setState(
                      () => _selected = trend.day == trend.dayKey(point)
                          ? null
                          : point.time,
                    );
                  }
                },
              ),
            if (plot.isNotEmpty && hasData) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 18,
                runSpacing: 8,
                children: [for (final series in plot) _LegendEntry(series)],
              ),
            ],
            if (trend != null &&
                (trend.day.isNotEmpty ||
                    chartGroups.isNotEmpty ||
                    selected != null ||
                    hasData))
              UsageBucketReadout(
                key: ValueKey(_filterRevision),
                trend: trend,
                point: selected,
                periodTotal: periodTotal,
                split: widget.split,
                metric: metric,
                series: plot,
                onReturn: _returnToPeriod,
                onFilter: widget.onFiltersChanged == null || pendingOld
                    ? null
                    : _filterGroup,
                details: _statDetails,
                onOpenDay:
                    selected != null &&
                        trend.bucket == 'day' &&
                        widget.onFiltersChanged != null &&
                        !pendingOld
                    ? () => widget.onFiltersChanged!({
                        ...widget.filters,
                        'day': trend.dayKey(selected),
                      })
                    : null,
              ),
          ],
        ),
      ),
    );
  }

  Widget _empty(String label) => SizedBox(
    height: 160,
    child: Center(
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ),
  );

  Widget _statDetails(UsageTrendTotals group) {
    final speed = group.medianSpeed;
    final floor = group.medianFloor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _detail(
          'Token',
          group.hasTokens ? formatGroupedInt(group.tokens) : '未提供',
        ),
        for (final entry in const {
          'input': '输入',
          'output': '输出',
          'cache_read': '缓存读取',
          'cache_write': '缓存写入',
          'reasoning': '推理（包含于输出）',
          'calls': '请求数',
          'errors': '最终失败数',
        }.entries)
          _detail(
            entry.value,
            group.has(entry.key)
                ? formatGroupedInt(group.count(entry.key))
                : '未提供',
          ),
        _detail(
          '费用（USD）',
          group.has('cost')
              ? group.cost > 0 && group.cost < .0000005
                    ? formatUsageMetric(UsageTrendMetric.cost, group.cost)
                    : '\$${group.cost.toStringAsFixed(6)}'
              : '未提供',
        ),
        if (group.unpriced > 0) _detail('未计价请求', '${group.unpriced}'),
        _detail(
          '吞吐',
          speed == null
              ? '未提供计时样本'
              : '${formatUsageMetric(UsageTrendMetric.speed, speed)} · ${group.decodeN > 0 ? '${group.decodeN} 样本' : '样本数未提供'}',
        ),
        if (floor != null)
          _detail(
            '会话记录速度下界',
            '≥${formatUsageMetric(UsageTrendMetric.speed, floor)} · ${group.floorN} 样本',
          ),
        _detail(
          '平均首字延迟',
          group.averageTtftMs == null
              ? '未提供计时样本'
              : '${formatUsageMetric(UsageTrendMetric.ttft, group.averageTtftMs)} · ${group.timed} 样本',
        ),
        _detail(
          '缓存命中率',
          group.cacheHitRate == null
              ? '未提供可用样本'
              : '${(group.cacheHitRate! * 100).toStringAsFixed(2)}%（${group.cacheRead}/${group.cachePrompt}）',
        ),
        if (group.cacheUnknownCalls > 0)
          _detail('缓存未知，已排除', '${group.cacheUnknownCalls} 次请求'),
        _detail(
          '流量',
          group.valueFor(UsageTrendMetric.traffic) == null
              ? '未提供'
              : '↑ ${formatUsageMetric(UsageTrendMetric.traffic, group.upBytes.toDouble())} '
                    '↓ ${formatUsageMetric(UsageTrendMetric.traffic, group.downBytes.toDouble())}',
        ),
        if (group.canceled > 0) _detail('取消（不计失败）', '${group.canceled}'),
        if (group.retried > 0) _detail('重试后成功', '${group.retried}'),
        if (group.loops > 0) _detail('其中循环失败', '${group.loops}'),
        if (group.credited > 0)
          _detail('供应商积分', '${group.credits} · ${group.credited} 次报告'),
      ],
    );
  }

  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Wrap(spacing: 8, children: [Text('$label：'), SelectableText(value)]),
  );

  void _openAbout(UsageTrend trend) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('统计口径', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              Text(
                [
                  if (trend.zoneLabel.isNotEmpty) trend.zoneLabel,
                  if (trend.rangeLabel.isNotEmpty) trend.rangeLabel,
                  'Token 包含输入、输出和缓存读写。费用按 USD 有效价格合计，未计价请求另列。',
                  '灰色“其他”为其余系列的合计。占比以所选范围的合计为准。每个时段最多列出 24 项，未列出的用量保留在合计中。',
                  '首字延迟按已计时回复数加权。吞吐优先取回复速度的中位数，旧网关使用总输出除以总解码时间。≥ 表示速度下界。两项独立统计，不展示占比。',
                  '缓存命中率包含缓存写入，排除缓存状态未知的请求。',
                ].join('\n\n'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openBuckets(UsageTrend trend, List<UsagePlotSeries> plot) {
    final metric = widget.metric;
    final split = widget.split;
    final points = trend.series.where(trend.hasStarted).toList();
    final periodTotal = trend.day.isEmpty
        ? trend.total
        : _periodSnapshot?.total;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .8,
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: points.length + 1,
            itemBuilder: (_, index) => index == 0
                ? Text(
                    [
                      '时间明细 · ${metric.label}',
                      if (trend.zoneLabel.isNotEmpty) trend.zoneLabel,
                      if (trend.rangeLabel.isNotEmpty) trend.rangeLabel,
                    ].join('\n'),
                  )
                : ExpansionTile(
                    title: Text(trend.pointLabel(points[index - 1])),
                    subtitle: Text(
                      formatUsageMetric(
                        metric,
                        points[index - 1].valueFor(metric),
                      ),
                    ),
                    children: [
                      UsageBucketReadout(
                        trend: trend,
                        point: points[index - 1],
                        periodTotal: periodTotal,
                        split: split,
                        metric: metric,
                        series: plot,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  void _filterGroup(String id) {
    final next = {...widget.filters}..remove('day');
    if (widget.split == UsageTrendSplit.modelAt) {
      final slash = id.indexOf('/');
      if (slash < 0) return;
      next['provider'] = id.substring(0, slash);
      next['model'] = id.substring(slash + 1);
    } else {
      next[widget.split.query] = id;
    }
    widget.onFiltersChanged?.call(next);
  }

  Future<void> _openFilters(UsageTrend? trend) async {
    if (trend == null) return;
    final draft = {...widget.filters};
    var query = draft['q'] ?? '';
    final result = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final options = {
            ...trend.options,
            'callerKey': [
              ...?trend.options['callerKey'],
              if ((trend.by['callerKey'] ?? []).any(
                    (group) => group.id == 'none',
                  ) &&
                  !(trend.options['callerKey'] ?? []).any(
                    (option) => option.id == 'none',
                  ))
                const UsageTrendOption('none', '无网关密钥'),
            ],
            'model': trend.options['model'] ?? [
              for (final group in trend.by['model'] ?? <UsageTrendGroup>[])
                UsageTrendOption(group.id, group.displayName),
            ],
            'via': const [
              UsageTrendOption('through', '经过网关'),
              UsageTrendOption('direct', '本地会话'),
              UsageTrendOption('reported', '应用报告'),
            ],
          };
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                0,
                20,
                MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: SizedBox(
                height: math.min(
                  MediaQuery.sizeOf(context).height * .72,
                  math.max(
                    120.0,
                    MediaQuery.sizeOf(context).height -
                        MediaQuery.viewInsetsOf(context).bottom -
                        90,
                  ),
                ),
                child: ListView(
                  children: [
                    Text('用量筛选', style: Theme.of(context).textTheme.titleLarge),
                    const Text('筛选仅用于用量趋势，结算明细和请求账本保持不变。'),
                    const SizedBox(height: 12),
                    for (final entry in options.entries)
                      if (entry.value.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: _select<String>(
                            label: _filterNames[entry.key] ?? entry.key,
                            value: draft[entry.key] ?? '',
                            values: {
                              '': '全部',
                              for (final option in entry.value)
                                option.id: option.label,
                              if (draft[entry.key] case final String chosen)
                                if (!entry.value.any(
                                  (option) => option.id == chosen,
                                ))
                                  chosen: chosen,
                            },
                            choose: (value) => update(() {
                              if (value.isEmpty) {
                                draft.remove(entry.key);
                              } else {
                                draft[entry.key] = value;
                              }
                            }),
                          ),
                        ),
                    _select<String>(
                      label: '请求结果',
                      value: draft['failed'] == '1'
                          ? 'failed'
                          : draft['retried'] == '1'
                          ? 'retried'
                          : '',
                      values: const {
                        '': '全部',
                        'failed': '曾失败（含回退后成功）',
                        'retried': '重试后成功',
                      },
                      choose: (value) => update(() {
                        draft
                          ..remove('failed')
                          ..remove('retried');
                        if (value.isNotEmpty) draft[value] = '1';
                      }),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      initialValue: query,
                      onChanged: (value) => query = value,
                      decoration: const InputDecoration(
                        labelText: '搜索模型、供应商或标识',
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        draft.remove('day');
                        if (query.trim().isEmpty) {
                          draft.remove('q');
                        } else {
                          draft['q'] = query.trim();
                          draft.remove('model');
                        }
                        Navigator.pop(context, draft);
                      },
                      child: const Text('应用筛选'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (mounted && result != null) widget.onFiltersChanged?.call(result);
  }
}

enum _TrendAction { time, about, texture }

class _LegendEntry extends StatelessWidget {
  const _LegendEntry(this.series);
  final UsagePlotSeries series;

  @override
  Widget build(BuildContext context) {
    final label = series.label;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '图例 $label',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 11, color: series.color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

Widget _select<T>({
  required String label,
  required T value,
  required Map<T, String> values,
  required ValueChanged<T> choose,
}) => DropdownButtonFormField<T>(
  key: ValueKey('$label:$value'),
  initialValue: value,
  isExpanded: true,
  decoration: InputDecoration(
    labelText: label,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
  ),
  items: [
    for (final entry in values.entries)
      DropdownMenuItem(
        value: entry.key,
        child: Text(entry.value, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
  ],
  onChanged: (value) {
    if (value != null) choose(value);
  },
);

const _filterNames = {
  'agent': 'Agent',
  'provider': '供应商',
  'model': '模型',
  'callerKey': '网关密钥',
  'account': '账号',
  'purpose': '用途',
  'computer': '电脑',
  'via': '数据来源',
  'day': '日期',
  'failed': '曾失败',
  'retried': '重试成功',
  'q': '搜索',
};
String _filterValueLabel(UsageTrend? trend, String key, String value) {
  if (key == 'failed' || key == 'retried') return '是';
  if (key == 'callerKey' && value == 'none') return '无网关密钥';
  if (key == 'via') {
    return const {
          'through': '经过网关',
          'direct': '本地会话',
          'reported': '应用报告',
        }[value] ??
        value;
  }
  final name = trend?.options[key]
      ?.where((option) => option.id == value)
      .firstOrNull
      ?.label;
  return name ??
      trend?.by[key]
          ?.where((group) => group.id == value)
          .firstOrNull
          ?.displayName ??
      value;
}

String _refreshLabel(int seconds) => seconds == 0
    ? '自动刷新关闭'
    : seconds < 60
    ? '每 $seconds 秒'
    : '每 ${seconds ~/ 60} 分钟';
String _summaryText(UsageTrendTotals total, UsageTrendMetric metric) => [
  if (total.unpriced > 0) '${formatGroupedInt(total.unpriced)} 次请求未计价',
  if (metric != UsageTrendMetric.calls)
    total.has('calls') ? '${formatGroupedInt(total.calls)} 次请求' : '请求数未提供',
  if (total.has('errors')) '${total.errors} 次失败',
  if (total.cacheHitRate != null)
    '缓存命中 ${(total.cacheHitRate! * 100).toStringAsFixed(2)}%',
].join(' · ');
String _emptyLabel(UsageTrendMetric metric) => switch (metric) {
  UsageTrendMetric.cost => '当前周期没有可计价用量',
  UsageTrendMetric.speed => '当前周期没有已测吞吐样本',
  UsageTrendMetric.ttft => '当前周期没有首字延迟样本',
  UsageTrendMetric.traffic => '当前周期没有已记录流量',
  _ => '当前周期没有此项统计读数',
};
String _errorLabel(Object? error) {
  if (error is FormatException) return error.message;
  if (error is UsageSourceException) {
    return switch (error.statusCode) {
      401 => '网关密钥无效或已停用，请检查连接。',
      403 => '网关拒绝读取，请检查共享开关与密钥权限。',
      404 => '网关不支持用量趋势接口，请更新 Magpie。',
      503 => '网关正在处理其他统计请求，请稍后重试。',
      _ => '读取失败（HTTP ${error.statusCode}），请重试。',
    };
  }
  return '无法读取用量趋势，请检查连接后重试。';
}
