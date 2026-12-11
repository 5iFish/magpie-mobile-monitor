import 'package:material_ui/material_ui.dart';

import '../app_theme.dart';
import '../connections/remote_instance.dart';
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

  @override
  Widget build(BuildContext context) {
    final visibleRows = ledgerRowsForPeriod(
      rows,
      period,
      now: DateTime.now(),
      periodStart: summary?.since,
    );
    return RefreshIndicator.adaptive(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
        children: [
          Text('用量趋势', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            instance?.name ?? '连接网关后显示已结算用量',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 18),
          SegmentedButton<UsagePeriod>(
            segments: const [
              ButtonSegment(value: UsagePeriod.today, label: Text('今天')),
              ButtonSegment(value: UsagePeriod.sevenDays, label: Text('近七天')),
            ],
            selected: {period},
            onSelectionChanged: (selection) => onPeriodChanged(selection.first),
          ),
          const SizedBox(height: 22),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '已确认 Token',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      summary == null ? '—' : _formatTokens(summary!.allTokens),
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ],
                ),
              ),
              if (isSynchronizing)
                const Padding(
                  padding: EdgeInsets.only(bottom: 7),
                  child: Text('正在同步', style: TextStyle(color: AppColors.amber)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            summary == null ? '正在等待远端汇总' : '${summary!.calls} 次请求 · 输入、输出与缓存读写',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 20),
          if (summary != null) _UsageChart(points: summary!.series),
          const SizedBox(height: 24),
          Text('Token 组成', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          _UsageValue(label: '输入', value: summary?.input),
          _UsageValue(label: '输出', value: summary?.output),
          _UsageValue(label: '缓存读取', value: summary?.cacheRead),
          _UsageValue(label: '缓存写入', value: summary?.cacheWrite),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(
                  '请求账本',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(
                '${visibleRows.length} 条',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (visibleRows.isEmpty)
            Text(
              rows.isEmpty ? '账本读数尚未同步' : '当前周期内没有账本记录',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else ...[
            for (final row in showLedger ? visibleRows : visibleRows.take(8))
              _LedgerRow(
                row: row,
                expanded: showLedger,
                onTap: () {
                  final routeId = row.routeId;
                  if (routeId != null) {
                    onRouteSelected(routeId.toRadixString(36));
                  }
                },
              ),
            if (visibleRows.length > 8)
              TextButton(
                onPressed: () => onShowLedgerChanged(!showLedger),
                child: Text(
                  showLedger ? '收起请求' : '显示全部 ${visibleRows.length} 条',
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _UsageChart extends StatelessWidget {
  const _UsageChart({required this.points});

  final List<UsagePoint> points;

  @override
  Widget build(BuildContext context) {
    final values = points.map((point) => point.allTokens.toDouble()).toList();
    final largest = values.fold<double>(
      0,
      (current, value) => value > current ? value : current,
    );
    return SizedBox(
      height: 152,
      child: CustomPaint(
        painter: _UsageChartPainter(
          values: values,
          maximum: largest == 0 ? 1 : largest,
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFFB6B0FF)
              : AppColors.violet,
          gridColor: Theme.of(context).dividerColor,
        ),
        child: points.isEmpty
            ? Center(
                child: Text(
                  '远端尚未提供趋势分段',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            : null,
      ),
    );
  }
}

class _UsageChartPainter extends CustomPainter {
  const _UsageChartPainter({
    required this.values,
    required this.maximum,
    required this.color,
    required this.gridColor,
  });

  final List<double> values;
  final double maximum;
  final Color color;
  final Color gridColor;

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
    final path = Path();
    final fillPath = Path();
    for (var index = 0; index < values.length; index++) {
      final x = values.length == 1
          ? size.width / 2
          : size.width * index / (values.length - 1);
      final y =
          size.height -
          (values[index] / maximum * (size.height - 8)).clamp(4, size.height);
      if (index == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
      fillPath,
      Paint()
        ..color = color.withValues(alpha: .09)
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
  }

  @override
  bool shouldRepaint(covariant _UsageChartPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.maximum != maximum ||
      oldDelegate.color != color ||
      oldDelegate.gridColor != gridColor;
}

class _UsageValue extends StatelessWidget {
  const _UsageValue({required this.label, required this.value});

  final String label;
  final int? value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(
          value == null ? '—' : _formatTokens(value!),
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ],
    ),
  );
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow({
    required this.row,
    required this.expanded,
    required this.onTap,
  });

  final UsageLedgerRow row;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  row.agentName.isNotEmpty ? row.agentName : row.agent,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w500),
                ),
              ),
              Text('${_formatTokens(row.attributableTokens)} Token'),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            [
              row.providerName.isNotEmpty ? row.providerName : row.provider,
              row.model,
            ].where((item) => item.isNotEmpty).join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (expanded && row.routeId != null)
            Text(
              '路由 ${row.routeId}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    ),
  );
}

String _formatTokens(int value) => value < 1000000
    ? _grouped(value)
    : '${(value / 1000000).toStringAsFixed(value >= 10000000 ? 1 : 2)}M';

String _grouped(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) buffer.write(',');
    buffer.write(digits[index]);
  }
  return buffer.toString();
}
