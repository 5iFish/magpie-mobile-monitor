import 'package:material_ui/material_ui.dart';

import '../app_copy.dart';
import '../app_theme.dart';
import '../connections/remote_instance.dart';
import '../routes/agent_visuals.dart';
import 'token_format.dart';
import 'usage_models.dart';

class UsagePage extends StatelessWidget {
  const UsagePage({
    super.key,
    required this.instance,
    required this.summary,
    required this.period,
    required this.rows,
    required this.isSynchronizing,
    required this.onPeriodChanged,
    required this.onRefresh,
    required this.onRouteSelected,
    required this.onShowLedgerChanged,
    required this.showLedger,
    this.onAddGateway,
  });

  final RemoteInstance? instance;
  final UsageSummary? summary;
  final UsagePeriod period;
  final List<UsageLedgerRow> rows;
  final bool isSynchronizing;
  final ValueChanged<UsagePeriod> onPeriodChanged;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onRouteSelected;
  final ValueChanged<bool> onShowLedgerChanged;
  final bool showLedger;
  final VoidCallback? onAddGateway;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    final visibleRows = ledgerRowsForPeriod(
      rows,
      period,
      now: DateTime.now(),
      periodStart: summary?.since,
    );
    final shownCount = showLedger
        ? visibleRows.length
        : visibleRows.length.clamp(0, 8);
    final s = summary;
    final cacheBase = s == null ? 0 : s.input + s.cacheRead;
    final cacheHitRate =
        s != null && cacheBase > 0 ? (s.cacheRead * 100 / cacheBase).round() : null;

    return RefreshIndicator.adaptive(
      onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            sliver: SliverList.list(
              children: [
                Text('用量趋势', style: theme.textTheme.titleLarge),
                const SizedBox(height: 6),
                Text(
                  instance?.name ?? '连接网关后显示已结算用量',
                  style: theme.textTheme.bodySmall,
                ),
                if (instance == null && onAddGateway != null) ...[
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: theme.dividerColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '添加远端 Magpie 网关后，可查看今日与近七天已结算 Token 趋势、缓存命中率及请求账本。',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: onAddGateway,
                          icon: const Icon(Icons.add_rounded),
                          label: const Text(AppCopy.addGateway),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                SegmentedButton<UsagePeriod>(
                  segments: const [
                    ButtonSegment(value: UsagePeriod.today, label: Text('今天')),
                    ButtonSegment(
                      value: UsagePeriod.sevenDays,
                      label: Text('近七天'),
                    ),
                  ],
                  selected: {period},
                  onSelectionChanged: (selection) =>
                      onPeriodChanged(selection.first),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '已确认 Token',
                                  style: theme.textTheme.bodySmall,
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  s == null ? '—' : formatTokens(s.allTokens),
                                  style: theme.textTheme.headlineMedium
                                      ?.copyWith(color: palette.ink),
                                ),
                              ],
                            ),
                          ),
                          if (isSynchronizing)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 7),
                              child: Text(
                                '正在同步',
                                style: TextStyle(color: palette.amber),
                              ),
                            )
                          else if (cacheHitRate != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: palette.green.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                '缓存命中 $cacheHitRate%',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: palette.green,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        s == null
                            ? '正在等待远端汇总'
                            : '${s.calls} 次请求 · 输入、输出与缓存读写',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (s != null) ...[
                        const SizedBox(height: 16),
                        _UsageChart(points: s.series),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 15, 16, 12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Token 组成', style: theme.textTheme.titleMedium),
                      if (s != null && s.allTokens > 0) ...[
                        const SizedBox(height: 12),
                        _TokenCompositionBar(summary: s),
                      ],
                      const SizedBox(height: 10),
                      _UsageValue(
                        label: '输入',
                        value: s?.input,
                        total: s?.allTokens,
                        dotColor: palette.violet,
                      ),
                      _UsageValue(
                        label: '输出',
                        value: s?.output,
                        total: s?.allTokens,
                        dotColor: palette.green,
                      ),
                      _UsageValue(
                        label: '缓存读取',
                        value: s?.cacheRead,
                        total: s?.allTokens,
                        dotColor: const Color(0xFF2E9FC9),
                      ),
                      _UsageValue(
                        label: '缓存写入',
                        value: s?.cacheWrite,
                        total: s?.allTokens,
                        dotColor: palette.amber,
                      ),
                      if (s != null && s.reasoning > 0)
                        _UsageValue(
                          label: '推理 Token（含于输出）',
                          value: s.reasoning,
                          total: null,
                          dotColor: palette.quiet,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '请求账本',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      '${visibleRows.length} 条',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (visibleRows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 32),
                    child: Text(
                      rows.isEmpty ? '账本读数尚未同步' : '当前周期内没有账本记录',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
          if (visibleRows.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverList.builder(
                itemCount: shownCount,
                itemBuilder: (context, index) {
                  final row = visibleRows[index];
                  final routeId = row.routeId;
                  return _LedgerRow(
                    row: row,
                    expanded: showLedger,
                    onTap: routeId == null
                        ? null
                        : () => onRouteSelected(routeId.toRadixString(36)),
                  );
                },
              ),
            ),
          if (visibleRows.length > 8)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
              sliver: SliverToBoxAdapter(
                child: TextButton(
                  onPressed: () => onShowLedgerChanged(!showLedger),
                  child: Text(
                    showLedger ? '收起请求' : '显示全部 ${visibleRows.length} 条',
                  ),
                ),
              ),
            )
          else
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }
}

class _TokenCompositionBar extends StatelessWidget {
  const _TokenCompositionBar({required this.summary});

  final UsageSummary summary;

  @override
  Widget build(BuildContext context) {
    final palette = MagpieColors.of(context);
    final segments = <(int, Color)>[
      (summary.input, palette.violet),
      (summary.output, palette.green),
      (summary.cacheRead, const Color(0xFF2E9FC9)),
      (summary.cacheWrite, palette.amber),
    ].where((entry) => entry.$1 > 0).toList();
    if (segments.isEmpty) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 7,
        child: Row(
          children: [
            for (final (value, color) in segments)
              Expanded(
                flex: value,
                child: Container(color: color),
              ),
          ],
        ),
      ),
    );
  }
}

class _UsageChart extends StatefulWidget {
  const _UsageChart({required this.points});

  final List<UsagePoint> points;

  @override
  State<_UsageChart> createState() => _UsageChartState();
}

class _UsageChartState extends State<_UsageChart> {
  int? _selectedIndex;

  @override
  void didUpdateWidget(covariant _UsageChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedIndex != null && _selectedIndex! >= widget.points.length) {
      _selectedIndex = null;
    }
  }

  void _selectAt(double localDx, double width) {
    if (widget.points.isEmpty || width <= 0) return;
    final index = widget.points.length == 1
        ? 0
        : ((localDx / width) * (widget.points.length - 1))
              .round()
              .clamp(0, widget.points.length - 1);
    if (index != _selectedIndex) {
      setState(() => _selectedIndex = index);
    }
  }

  String _pointLabel(UsagePoint point) {
    if (point.label.isNotEmpty) return point.label;
    if (point.time != null) return formatShortTimestamp(point.time!);
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    final points = widget.points;
    if (points.isEmpty) {
      return SizedBox(
        height: 124,
        child: Center(
          child: Text('远端尚未提供趋势分段', style: theme.textTheme.bodySmall),
        ),
      );
    }
    final values = points.map((point) => point.allTokens.toDouble()).toList();
    final largest = values.fold<double>(
      0,
      (current, value) => value > current ? value : current,
    );
    final selected =
        _selectedIndex != null && _selectedIndex! < points.length
        ? points[_selectedIndex!]
        : null;
    final firstLabel = _pointLabel(points.first);
    final midLabel = points.length >= 3
        ? _pointLabel(points[points.length ~/ 2])
        : '';
    final lastLabel = points.length >= 2 ? _pointLabel(points.last) : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 20,
          child: selected != null
              ? Row(
                  children: [
                    Text(
                      _pointLabel(selected),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.violet,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${formatTokens(selected.allTokens)} Token（入 ${formatTokens(selected.input)} · 出 ${formatTokens(selected.output)}）',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Text(
                      largest > 0 ? '峰值 ${formatTokens(largest.round())}' : '0',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: palette.quiet,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '按住图表查看时段明细',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: palette.quiet,
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 4),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) =>
                  _selectAt(details.localPosition.dx, width),
              onHorizontalDragStart: (details) =>
                  _selectAt(details.localPosition.dx, width),
              onHorizontalDragUpdate: (details) =>
                  _selectAt(details.localPosition.dx, width),
              onHorizontalDragEnd: (_) => setState(() => _selectedIndex = null),
              child: SizedBox(
                height: 132,
                width: width,
                child: CustomPaint(
                  painter: _UsageChartPainter(
                    values: values,
                    maximum: largest == 0 ? 1 : largest,
                    color: palette.violet,
                    gridColor: theme.dividerColor,
                    surfaceColor: theme.colorScheme.surface,
                    selectedIndex: _selectedIndex,
                  ),
                ),
              ),
            );
          },
        ),
        if (firstLabel.isNotEmpty || lastLabel.isNotEmpty) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                firstLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: palette.quiet,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              if (midLabel.isNotEmpty)
                Text(
                  midLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: palette.quiet,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              const Spacer(),
              Text(
                lastLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: palette.quiet,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _UsageChartPainter extends CustomPainter {
  const _UsageChartPainter({
    required this.values,
    required this.maximum,
    required this.color,
    required this.gridColor,
    required this.surfaceColor,
    required this.selectedIndex,
  });

  final List<double> values;
  final double maximum;
  final Color color;
  final Color gridColor;
  final Color surfaceColor;
  final int? selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var line = 0; line < 4; line++) {
      final y = size.height * line / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    if (values.isEmpty) return;

    Offset pointAt(int index) {
      final x = values.length == 1
          ? size.width / 2
          : size.width * index / (values.length - 1);
      final y =
          size.height -
          (values[index] / maximum * (size.height - 10)).clamp(4, size.height);
      return Offset(x, y);
    }

    if (values.length == 1) {
      final center = pointAt(0);
      canvas.drawLine(
        Offset(center.dx, size.height),
        center,
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(center, 4.5, Paint()..color = color);
      return;
    }

    final path = Path();
    final fillPath = Path();
    for (var index = 0; index < values.length; index++) {
      final offset = pointAt(index);
      if (index == 0) {
        path.moveTo(offset.dx, offset.dy);
        fillPath.moveTo(offset.dx, size.height);
        fillPath.lineTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
        fillPath.lineTo(offset.dx, offset.dy);
      }
    }
    fillPath
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
      fillPath,
      Paint()
        ..color = color.withValues(alpha: .11)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );

    if (selectedIndex != null &&
        selectedIndex! >= 0 &&
        selectedIndex! < values.length) {
      final focus = pointAt(selectedIndex!);
      canvas.drawLine(
        Offset(focus.dx, 0),
        Offset(focus.dx, size.height),
        Paint()
          ..color = color.withValues(alpha: 0.45)
          ..strokeWidth = 1.2,
      );
      canvas.drawCircle(focus, 5, Paint()..color = color);
      canvas.drawCircle(focus, 2.5, Paint()..color = surfaceColor);
    }
  }

  @override
  bool shouldRepaint(covariant _UsageChartPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.maximum != maximum ||
      oldDelegate.color != color ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.surfaceColor != surfaceColor ||
      oldDelegate.selectedIndex != selectedIndex;
}

class _UsageValue extends StatelessWidget {
  const _UsageValue({
    required this.label,
    required this.value,
    required this.total,
    required this.dotColor,
  });

  final String label;
  final int? value;
  final int? total;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    final share = value != null && total != null && total! > 0
        ? '${(value! * 100 / total!).round()}%'
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 9),
          Expanded(child: Text(label)),
          if (share != null) ...[
            Text(
              share,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 10),
          ],
          Text(
            value == null ? '—' : formatTokens(value!),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow({
    required this.row,
    required this.expanded,
    required this.onTap,
  });

  final UsageLedgerRow row;
  final bool expanded;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    final agentDisplay = row.agentName.isNotEmpty ? row.agentName : row.agent;
    final providerModel = [
      row.providerName.isNotEmpty ? row.providerName : row.provider,
      row.model,
    ].where((item) => item.isNotEmpty).join(' · ');
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          AgentBadgeIcon(agent: agentDisplay, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        agentDisplay.isEmpty ? '未知 Agent' : agentDisplay,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${formatTokens(row.attributableTokens)} Token',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        providerModel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    if (row.failed) ...[
                      const SizedBox(width: 6),
                      Text(
                        row.status != null && row.status! > 0
                            ? 'HTTP ${row.status}'
                            : '失败',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.red,
                          fontSize: 11,
                        ),
                      ),
                    ],
                    if (row.time != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        formatShortTimestamp(row.time!),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.quiet,
                          fontSize: 11,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
                if (expanded && row.routeId != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '路由 ${row.routeId}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.quiet,
                        fontSize: 11,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: palette.quiet),
          ],
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        child: onTap == null
            ? content
            : InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(14),
                child: content,
              ),
      ),
    );
  }
}
