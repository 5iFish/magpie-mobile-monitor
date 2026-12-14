import 'package:material_ui/material_ui.dart';

import '../app_theme.dart';
import 'usage_trend.dart';
import 'usage_trend_plot.dart';

/// 图下排名与独立时间明细共用。只有周期和按日完整统计可展开全部字段。
class UsageBucketReadout extends StatefulWidget {
  const UsageBucketReadout({
    super.key,
    required this.trend,
    required this.point,
    required this.split,
    required this.metric,
    required this.series,
    this.periodTotal,
    this.onReturn,
    this.onFilter,
    this.details,
    this.onOpenDay,
  });

  final UsageTrend trend;
  final UsageTrendPoint? point;
  final UsageTrendSplit split;
  final UsageTrendMetric metric;
  final List<UsagePlotSeries> series;
  final UsageTrendTotals? periodTotal;
  final VoidCallback? onReturn;
  final ValueChanged<String>? onFilter;
  final Widget Function(UsageTrendTotals)? details;
  final VoidCallback? onOpenDay;

  @override
  State<UsageBucketReadout> createState() => _UsageBucketReadoutState();
}

class _UsageBucketReadoutState extends State<UsageBucketReadout> {
  static const _previewCount = 3;
  static const _pageSize = 10;
  int _shown = _previewCount;
  bool _ascending = false;
  String? _open;

  @override
  void didUpdateWidget(UsageBucketReadout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.point?.time != oldWidget.point?.time ||
        widget.split != oldWidget.split ||
        widget.metric != oldWidget.metric ||
        widget.trend.day != oldWidget.trend.day) {
      _open = null;
    }
    if (widget.split != oldWidget.split) _shown = _previewCount;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = MagpieColors.of(context);
    final trend = widget.trend;
    final point = widget.point;
    final metric = widget.metric;
    final split = widget.split.query;
    final day = trend.day.isNotEmpty && point == null;
    final selected = point != null || day;
    final period = UsageTrendPeriod.values
        .where((p) => p.query == trend.period)
        .firstOrNull;
    final today = period == UsageTrendPeriod.today;
    final range = point != null
        ? trend.pointRange(point)
        : day
        ? trend.selectedDayRange
        : period?.label ?? '当前周期';
    final names = {
      for (final group in trend.chartBy[split] ?? <UsageTrendGroup>[])
        group.id: group.displayName,
      for (final group in trend.by[split] ?? <UsageTrendGroup>[])
        group.id: group.displayName,
    };
    final markers = {
      for (final series in widget.series) series.id: series.color,
    };
    final started = point == null || trend.hasStarted(point);
    final totals = point ?? trend.total;
    final total = started ? totals.valueFor(metric) : null;
    // 按日查询的 total 只有一天，不能用它当整个周期的分母。
    final periodValue =
        (widget.periodTotal ?? (trend.day.isEmpty ? trend.total : null))
            ?.valueFor(metric);
    final entries = <String, UsageTrendTotals>{
      if (point == null)
        for (final group in trend.by[split] ?? <UsageTrendGroup>[])
          group.id: group
      else if (started)
        ...?point.by[split],
    }.entries.toList();
    double? value(UsageTrendTotals group) =>
        group.valueFor(metric, ranking: point == null);
    entries.sort((a, b) {
      final av = value(a.value);
      final bv = value(b.value);
      if (av == null || bv == null) {
        return av == bv
            ? a.key.compareTo(b.key)
            : av == null
            ? 1
            : -1;
      }
      final order = _ascending ? av.compareTo(bv) : bv.compareTo(av);
      return order == 0 ? a.key.compareTo(b.key) : order;
    });
    // 时段最多 24 项可一次展开，周期统计可能有数百个系列，按页补充。
    final shown = point != null && _shown > _previewCount
        ? entries.length
        : _shown;
    final remaining = entries.length - shown;
    final hasNextPage = point == null && remaining > _pageSize;
    final readings = {
      for (final entry in entries)
        entry.key: UsageMetricReading(metric, value(entry.value)),
    };
    final units = {for (final row in readings.values) row.unit}..remove('');
    final unit = units.length == 1 ? units.single : null;
    final heading = unit == null || unit == metric.label
        ? metric.label
        : '${metric.label}（$unit）';
    final caption = theme.textTheme.bodySmall!.copyWith(letterSpacing: 0);
    final figures = theme.textTheme.bodyMedium!.copyWith(
      color: colors.ink,
      letterSpacing: 0,
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final share = !metric.isMean && total != null && total > 0;
    final scope = today ? '今日' : '本周期';
    final hint = metric.isMean
        ? '按${metric.label}排序，独立统计'
        : '按$scope累计${metric == UsageTrendMetric.tokens ? '用量' : metric.label}排序';
    final description = !started
        ? '尚无可查询的读数'
        : !selected
        ? hint
        : [
            formatUsageMetric(metric, total),
            if (!metric.isMean &&
                total != null &&
                periodValue != null &&
                periodValue > 0)
              '占$scope ${_percent(total, periodValue)}',
            if (metric.isMean) '整体读数',
          ].join(' · ');
    final title =
        '${widget.split.label}${metric == UsageTrendMetric.tokens ? '用量' : metric.label}';
    final titleStyle = theme.textTheme.titleSmall!.copyWith(letterSpacing: 0);
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$range · $title', style: titleStyle),
        const SizedBox(height: 3),
        if (selected && started)
          SelectableText(
            description,
            style: caption.copyWith(color: colors.ink),
            semanticsLabel:
                '${point == null ? range : trend.pointLabel(point)}，$description',
          )
        else
          Text(description, style: caption),
      ],
    );
    final back = selected && widget.onReturn != null
        ? TextButton(
            onPressed: widget.onReturn,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6),
            ),
            child: Text(today ? '返回今天' : '返回本周期'),
          )
        : null;
    return LayoutBuilder(
      builder: (context, bounds) {
        final em = MediaQuery.textScalerOf(context).scale(14);
        final narrow = bounds.maxWidth < em * 19;
        final shareWidth = share
            ? (em * 4.25).clamp(0.0, bounds.maxWidth * .36)
            : 0.0;
        final separate = narrow || period == UsageTrendPeriod.last24Hours;
        final dimension = Text(widget.split.label, style: caption);
        final sort = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _ascending ? Icons.arrow_upward : Icons.arrow_downward,
              size: 14,
              color: colors.secondary,
            ),
            const SizedBox(width: 3),
            Flexible(
              child: Text(heading, textAlign: TextAlign.end, style: caption),
            ),
            if (share)
              SizedBox(
                width: shareWidth,
                child: Text('占比', textAlign: TextAlign.end, style: caption),
              ),
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Container(
                constraints: const BoxConstraints(minHeight: 72),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? colors.violetWash
                      : theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.centerLeft,
                child: separate
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          header,
                          if (back != null)
                            Align(
                              alignment: Alignment.centerRight,
                              child: back,
                            ),
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(child: header),
                          ?back,
                        ],
                      ),
              ),
            ),
            if (entries.isNotEmpty) ...[
              Semantics(
                button: true,
                label: '按${metric.label}${_ascending ? '升序' : '降序'}，点按切换排序',
                child: InkWell(
                  onTap: () => setState(() => _ascending = !_ascending),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                    child: narrow
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              dimension,
                              Align(
                                alignment: Alignment.centerRight,
                                child: sort,
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(child: dimension),
                              const SizedBox(width: 6),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: bounds.maxWidth * .62,
                                ),
                                child: sort,
                              ),
                            ],
                          ),
                  ),
                ),
              ),
              for (final entry in entries.take(shown))
                _row(
                  entry,
                  readings[entry.key]!,
                  names[entry.key] ?? entry.key,
                  markers[entry.key] ?? colors.secondary,
                  unit,
                  share ? total : null,
                  shareWidth,
                  figures,
                  caption,
                  narrow,
                  colors.line,
                ),
              if (remaining > 0)
                TextButton(
                  onPressed: () => setState(() => _shown += _pageSize),
                  child: Text(
                    hasNextPage ? '再显示 $_pageSize 项' : '展开其余 $remaining 项',
                  ),
                ),
              if (_shown > _previewCount && entries.length > _previewCount)
                TextButton(
                  onPressed: () => setState(() {
                    _shown = _previewCount;
                    _open = null;
                  }),
                  child: const Text('收起明细'),
                ),
              if (point != null && entries.length >= 24)
                Text('网关每个时段最多细分 24 项，整体读数包含未列出的系列。', style: caption),
            ] else if (started)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  selected
                      ? '该时段没有${widget.split.label}明细'
                      : '当前周期没有${widget.split.label}明细',
                  style: caption,
                ),
              ),
            if (widget.onOpenDay != null)
              TextButton(
                onPressed: widget.onOpenDay,
                child: const Text('查看当天完整统计'),
              ),
          ],
        );
      },
    );
  }

  Widget _row(
    MapEntry<String, UsageTrendTotals> entry,
    UsageMetricReading reading,
    String name,
    Color marker,
    String? unit,
    double? total,
    double shareWidth,
    TextStyle figures,
    TextStyle caption,
    bool narrow,
    Color line,
  ) {
    final group = entry.value;
    final id = entry.key;
    final exact = group.valueFor(widget.metric, ranking: widget.point == null);
    final floor =
        widget.metric == UsageTrendMetric.speed &&
        widget.point == null &&
        group.usesFloor;
    final prefix = floor ? '≥' : '';
    final value =
        '$prefix${reading.unit == unit ? reading.number : reading.formatted}';
    final percent = total != null && exact != null
        ? _percent(exact, total)
        : '—';
    final details = widget.point == null ? widget.details : null;
    final canExpand = details != null || widget.onFilter != null;
    final expanded = _open == id;
    final title = ExcludeSemantics(
      child: Row(
        children: [
          Icon(Icons.circle, size: 8, color: marker),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              name,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(letterSpacing: 0),
            ),
          ),
          if (canExpand)
            Icon(
              expanded ? Icons.expand_less : Icons.expand_more,
              size: 15,
              color: caption.color,
            ),
        ],
      ),
    );
    final number = Semantics(
      container: true,
      child: SelectableText(
        value,
        textAlign: TextAlign.end,
        semanticsLabel: '$name，$prefix${reading.formatted}',
        style: figures,
      ),
    );
    final ratio = total == null
        ? null
        : SizedBox(
            width: shareWidth,
            child: Text(
              percent,
              textAlign: TextAlign.end,
              style: caption.copyWith(fontFeatures: figures.fontFeatures),
            ),
          );
    return Container(
      key: ValueKey('${widget.split.query}:$id'),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: line, width: .6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: canExpand
                ? () => setState(() => _open = expanded ? null : id)
                : null,
            child: Container(
              padding: const EdgeInsets.fromLTRB(0, 8, 6, 8),
              constraints: const BoxConstraints(minHeight: 44),
              alignment: Alignment.center,
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final numberWidth = TextPainter.computeWidth(
                    text: TextSpan(text: value, style: figures),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                  );
                  if (narrow ||
                      numberWidth + shareWidth > bounds.maxWidth * .54) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        title,
                        Wrap(
                          alignment: WrapAlignment.end,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [number, ?ratio],
                        ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: title),
                      const SizedBox(width: 8),
                      number,
                      ?ratio,
                    ],
                  );
                },
              ),
            ),
          ),
          if (expanded) ...[
            if (details != null) details(group),
            if (widget.onFilter != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => widget.onFilter!(id),
                  icon: Icon(
                    Icons.filter_alt_outlined,
                    size: 18,
                    color: marker,
                  ),
                  label: const Text('只看此系列'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

String _percent(double value, double total) =>
    '${(value * 100 / total).toStringAsFixed(1)}%';
