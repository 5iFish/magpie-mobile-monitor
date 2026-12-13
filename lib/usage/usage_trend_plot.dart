import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app_theme.dart';
import 'token_format.dart';
import 'usage_trend.dart';

// 三色在浅/深色表面均经过 all-pairs 校验，筛选后非相邻色也能区分。
const usageLightSeries = [
  Color(0xFF257DE0),
  Color(0xFFF47230),
  Color(0xFF00B894),
];
const usageDarkSeries = [
  Color(0xFF338CED),
  Color(0xFFE76624),
  Color(0xFF00A888),
];

class UsagePlotSeries {
  const UsagePlotSeries(
    this.id,
    this.label,
    this.mark,
    this.color,
    this.values,
  );
  final String id;
  final String label;
  final String mark;
  final Color color;
  final List<double?> values;
}

List<UsagePlotSeries> usagePlotSeries(
  UsageTrend trend,
  UsageTrendSplit split,
  UsageTrendMetric metric,
  List<UsageTrendGroup> groups,
  Map<String, int> slots,
  List<Color> colors,
  Color other,
) {
  final retained = {
    for (final point in trend.series) ...?point.by[split.query]?.keys,
  };
  // API 只细分 Token 前 24 项。完全未出现在时序中的非零系列属于截断尾部，
  // 不能把其缺失的各时间桶画成零；保留在 Other 和统计列表，筛选后可单独读取。
  final named =
      groups
          .where(
            (group) =>
                (slots[group.id] ?? -1) >= 0 && retained.contains(group.id),
          )
          .toList()
        ..sort((a, b) => slots[a.id]!.compareTo(slots[b.id]!));
  final series = [
    for (final group in named)
      UsagePlotSeries(
        group.id,
        group.displayName,
        '${slots[group.id]! + 1}',
        colors[slots[group.id]!],
        [
          for (final point in trend.series)
            trend.hasStarted(point)
                ? point.partValue(split, group.id, metric)
                : null,
        ],
      ),
  ];
  if (metric.isMean) {
    // 计时统计不能相加；灰虚线是网关已经聚合的整体，灰色小标记是其余系列。
    for (final group in groups.where(
      (g) => retained.contains(g.id) && !named.any((n) => n.id == g.id),
    )) {
      final values = [
        for (final p in trend.series)
          trend.hasStarted(p) ? p.partValue(split, group.id, metric) : null,
      ];
      if (values.any((v) => v != null && v > 0)) {
        series.add(
          UsagePlotSeries(group.id, group.displayName, '·', other, values),
        );
      }
    }
    series.add(
      UsagePlotSeries('::overall', '整体', '全', other, [
        for (final point in trend.series)
          trend.hasStarted(point) ? point.valueFor(metric) : null,
      ]),
    );
  } else {
    final remainder = <double?>[];
    for (var i = 0; i < trend.series.length; i++) {
      final total = trend.hasStarted(trend.series[i])
          ? trend.series[i].valueFor(metric)
          : null;
      final values = series.map((s) => s.values[i]);
      if (total == null || values.any((v) => v == null)) {
        remainder.add(null);
        continue;
      }
      final rest = math.max(
        0.0,
        total - values.fold<double>(0, (sum, v) => sum + v!),
      );
      // 费用的合计与分项可能以不同顺序求和。只处理相对舍入误差，
      // 若网关明确列出其余系列，仍保留这些真实小额。
      if (metric == UsageTrendMetric.cost && rest <= total.abs() * 1e-15) {
        final parts = trend.series[i].by[split.query];
        final tail = parts?.entries.where(
          (e) => !named.any((g) => g.id == e.key),
        );
        remainder.add(
          tail?.fold<double>(0, (sum, e) => sum + e.value.cost) ?? 0,
        );
      } else {
        remainder.add(rest);
      }
    }
    if (remainder.any((n) => n != null && n > 0)) {
      series.add(UsagePlotSeries('::other', '其他', '余', other, remainder));
    }
  }
  return series;
}

class UsageTrendPlot extends StatelessWidget {
  const UsageTrendPlot({
    super.key,
    required this.trend,
    required this.series,
    required this.metric,
    required this.style,
    required this.selected,
    required this.onSelect,
    required this.texture,
  });
  final UsageTrend trend;
  final List<UsagePlotSeries> series;
  final UsageTrendMetric metric;
  final UsageTrendChartStyle style;
  final int? selected;
  final ValueChanged<int?> onSelect;
  final bool texture;

  @override
  Widget build(BuildContext context) {
    final palette = MagpieColors.of(context);
    final theme = Theme.of(context);
    final points = trend.series;
    final count = trend.startedCount;
    if (count == 0) return const SizedBox.shrink();
    final index = selected ?? -1;
    String description(int index) =>
        '${trend.pointLabel(points[index])}，${series.map((s) => '${s.label} ${formatUsageMetric(metric, s.values[index])}').join('，')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final geometry = UsagePlotGeometry(trend, constraints.maxWidth);
            void select(double x) {
              final next = geometry.nearest(x);
              if (next != selected) onSelect(next);
            }

            return Semantics(
              label: trend.zoneLabel.isNotEmpty
                  ? '${metric.label}时间图，${trend.zoneLabel}'
                  : trend.rangeLabel.isNotEmpty
                  ? '${metric.label}时间图，${trend.rangeLabel}'
                  : '${metric.label}时间图',
              value: selected == null ? '当前周期' : description(index),
              increasedValue: description(math.min(index + 1, count - 1)),
              decreasedValue: description(math.max(index - 1, 0)),
              onIncrease: () => onSelect(math.min(index + 1, count - 1)),
              onDecrease: index <= 0 ? null : () => onSelect(index - 1),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  final next = geometry.nearest(d.localPosition.dx);
                  onSelect(selected == next ? null : next);
                },
                onHorizontalDragStart: (d) => select(d.localPosition.dx),
                onHorizontalDragUpdate: (d) => select(d.localPosition.dx),
                child: SizedBox(
                  height: 230,
                  width: constraints.maxWidth,
                  child: CustomPaint(
                    painter: _TrendPainter(
                      trend: trend,
                      series: series,
                      metric: metric,
                      style: style,
                      selected: selected,
                      texture: texture,
                      surface: theme.colorScheme.surface,
                      ink: palette.ink,
                      secondary: palette.secondary,
                      grid: palette.line,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// 横轴使用真实时间间距。缺失桶不插造，也不会把跨日空缺压成相邻一小时。
class UsagePlotGeometry {
  UsagePlotGeometry(this.trend, double width)
    : count = trend.startedCount,
      plotWidth = math.max(1.0, width - left - right).toDouble();
  final int count;
  final UsageTrend trend;
  final double plotWidth;
  static const left = 52.0;
  static const right = 16.0;
  double get step => trend.bucket == 'hour'
      ? 3600000
      : trend.bucket == 'week'
      ? 604800000
      : 86400000;
  double get span => count < 2
      ? step
      : trend.series[count - 1].time!
                .difference(trend.series.first.time!)
                .inMilliseconds +
            step;
  double x(int index) =>
      left +
      plotWidth *
          (trend.series[index].time!
                  .difference(trend.series.first.time!)
                  .inMilliseconds +
              step / 2) /
          span;
  double get slot => plotWidth * step / span;
  int nearest(double xPosition) {
    var best = 0;
    for (var i = 1; i < count; i++) {
      if ((x(i) - xPosition).abs() < (x(best) - xPosition).abs()) best = i;
    }
    return best;
  }

  bool follows(int index) {
    if (index == 0) return false;
    final diff = trend.series[index].time!.difference(
      trend.series[index - 1].time!,
    );
    // 日期桶允许 DST 的 23/25 小时，小时桶必须是真实相邻的一小时。
    return diff.inMilliseconds <= step + (trend.bucket == 'hour' ? 1 : 7200000);
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.trend,
    required this.series,
    required this.metric,
    required this.style,
    required this.selected,
    required this.texture,
    required this.surface,
    required this.ink,
    required this.secondary,
    required this.grid,
  });
  final UsageTrend trend;
  final List<UsagePlotSeries> series;
  final UsageTrendMetric metric;
  final UsageTrendChartStyle style;
  final int? selected;
  final bool texture;
  final Color surface, ink, secondary, grid;

  @override
  void paint(Canvas canvas, Size size) {
    final geo = UsagePlotGeometry(trend, size.width);
    const top = 14.0, bottom = 34.0;
    final height = size.height - top - bottom;
    var maximum = 0.0;
    for (var i = 0; i < geo.count; i++) {
      if (style == UsageTrendChartStyle.bars && !metric.isMean) {
        maximum = math.max(
          maximum,
          series.fold<double>(0, (v, s) => v + (s.values[i] ?? 0)),
        );
      } else {
        for (final s in series) {
          maximum = math.max(maximum, s.values[i] ?? 0);
        }
      }
    }
    final axis = usageAxisTop(maximum);
    double y(double value) => top + height * (1 - value / axis);
    for (var i = 0; i <= 4; i++) {
      final value = axis * i / 4;
      canvas.drawLine(
        Offset(UsagePlotGeometry.left, y(value)),
        Offset(size.width - UsagePlotGeometry.right, y(value)),
        Paint()
          ..color = grid
          ..strokeWidth = 1,
      );
      _text(
        canvas,
        _axisLabel(metric, value),
        Offset(UsagePlotGeometry.left - 6, y(value) - 7),
        secondary,
        align: TextAlign.right,
        maxWidth: UsagePlotGeometry.left - 4,
      );
    }
    // 依据实际文字宽度去碰撞，而不是强行放最后一个标签。
    var labelRight = -1.0;
    for (var i = 0; i < geo.count; i++) {
      final label = trend.tick(trend.series[i]);
      final text = _layout(label, secondary, maxWidth: geo.plotWidth);
      final x = (geo.x(i) - text.width / 2).clamp(
        UsagePlotGeometry.left,
        math.max(UsagePlotGeometry.left, size.width - text.width),
      );
      if (x < labelRight + 10) continue;
      text.paint(canvas, Offset(x.toDouble(), size.height - bottom + 9));
      labelRight = x + text.width;
    }
    final bounds = Rect.fromLTWH(
      UsagePlotGeometry.left,
      top,
      geo.plotWidth,
      height,
    );
    canvas.save();
    canvas.clipRect(bounds.inflate(1));
    if (style == UsageTrendChartStyle.bars) {
      final width = math.min(24.0, geo.slot * .68);
      for (var i = 0; i < geo.count; i++) {
        var stack = 0.0;
        for (final s
            in metric.isMean
                ? [
                    ...series.where((s) => s.id == '::overall'),
                    ...series.where((s) => s.id != '::overall'),
                  ]
                : series) {
          final value = s.values[i];
          if (value == null || value <= 0) continue;
          final x = geo.x(i);
          if (metric.isMean) {
            if (s.id == '::overall') {
              canvas.drawRect(
                Rect.fromLTRB(x - width / 2, y(value), x + width / 2, y(0)),
                Paint()..color = s.color.withValues(alpha: .12),
              );
            } else {
              canvas.drawCircle(
                Offset(x, y(value)),
                6,
                Paint()..color = surface,
              );
              _symbol(canvas, Offset(x, y(value)), s, radius: 4);
            }
            continue;
          }
          final rect = Rect.fromLTRB(
            x - width / 2,
            y(stack + value),
            x + width / 2,
            y(stack) - (stack == 0 ? 0 : 2),
          );
          if (rect.height > 0) {
            final shape = RRect.fromRectAndCorners(
              rect,
              topLeft: const Radius.circular(4),
              topRight: const Radius.circular(4),
            );
            canvas.drawRRect(shape, Paint()..color = s.color);
            if (texture) _hatch(canvas, shape, s.mark == '2');
          }
          stack += value;
        }
      }
    } else {
      // 非加法序列不填充；可加法序列零值连续，计时缺样本断开。
      for (final s in series.reversed) {
        var run = <Offset>[];
        void finish() {
          if (run.isEmpty) return;
          final path = usageMonotonePath(run);
          if (!metric.isMean && run.length > 1) {
            final area = Path.from(path)
              ..lineTo(run.last.dx, y(0))
              ..lineTo(run.first.dx, y(0))
              ..close();
            canvas.drawPath(
              area,
              Paint()..color = s.color.withValues(alpha: .1),
            );
          }
          if (s.id == '::overall') {
            _dashed(canvas, path, s.color);
          } else if (run.length > 1) {
            canvas.drawPath(
              path,
              Paint()
                ..color = s.color
                ..strokeWidth = 2
                ..strokeCap = StrokeCap.round
                ..strokeJoin = StrokeJoin.round
                ..style = PaintingStyle.stroke,
            );
          }
          final point = run.last;
          if (s.id != '::overall') {
            canvas.drawCircle(point, 6, Paint()..color = surface);
            _symbol(canvas, point, s, radius: 4);
          }
          run = [];
        }

        for (var i = 0; i < geo.count; i++) {
          final value = s.values[i];
          if (i > 0 && !geo.follows(i)) finish();
          if (value == null || metric.isMean && value <= 0) {
            finish();
          } else {
            run.add(Offset(geo.x(i), y(value)));
          }
        }
        finish();
      }
    }
    if (selected != null && selected! < geo.count) {
      final x = geo.x(selected!);
      if (style == UsageTrendChartStyle.line) {
        canvas.drawLine(
          Offset(x, top),
          Offset(x, y(0)),
          Paint()
            ..color = secondary
            ..strokeWidth = 1,
        );
      } else {
        canvas.drawRect(
          Rect.fromLTWH(x - geo.slot / 2, top, geo.slot, height),
          Paint()..color = ink.withValues(alpha: .07),
        );
      }
    }
    canvas.restore();
  }

  void _symbol(
    Canvas canvas,
    Offset point,
    UsagePlotSeries s, {
    required double radius,
  }) {
    final paint = Paint()..color = s.color;
    if (s.mark == '2') {
      canvas.drawRect(Rect.fromCircle(center: point, radius: radius), paint);
    } else if (s.mark == '3') {
      canvas.drawPath(
        Path()
          ..moveTo(point.dx, point.dy - radius - 1)
          ..lineTo(point.dx + radius + 1, point.dy + radius)
          ..lineTo(point.dx - radius - 1, point.dy + radius)
          ..close(),
        paint,
      );
    } else {
      canvas.drawCircle(point, radius, paint);
    }
  }

  void _hatch(Canvas canvas, RRect rect, bool reverse) {
    canvas.save();
    canvas.clipRRect(rect);
    final paint = Paint()
      ..color = surface.withValues(alpha: .7)
      ..strokeWidth = 1;
    for (
      double x = rect.left - rect.height;
      x < rect.right + rect.height;
      x += 7
    ) {
      canvas.drawLine(
        Offset(x, reverse ? rect.top : rect.bottom),
        Offset(x + rect.height, reverse ? rect.bottom : rect.top),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) =>
      old.trend != trend ||
      old.series != series ||
      old.metric != metric ||
      old.style != style ||
      old.selected != selected ||
      old.surface != surface ||
      old.texture != texture;
}

/// Web curveMonotoneX 的 Fritsch–Carlson 插值，不超出相邻数据点。
Path usageMonotonePath(List<Offset> points) {
  final path = Path();
  if (points.isEmpty) return path;
  path.moveTo(points.first.dx, points.first.dy);
  if (points.length == 1) return path;
  final slopes = [
    for (var i = 0; i < points.length - 1; i++)
      (points[i + 1].dy - points[i].dy) / (points[i + 1].dx - points[i].dx),
  ];
  final m = List<double>.filled(points.length, 0);
  for (var i = 1; i < points.length - 1; i++) {
    final h0 = points[i].dx - points[i - 1].dx;
    final h1 = points[i + 1].dx - points[i].dx;
    final p = (slopes[i - 1] * h1 + slopes[i] * h0) / (h0 + h1);
    m[i] = slopes[i - 1] * slopes[i] <= 0
        ? 0
        : (slopes[i - 1].sign + slopes[i].sign) *
              math.min(
                math.min(slopes[i - 1].abs(), slopes[i].abs()),
                p.abs() / 2,
              );
  }
  m[0] = points.length > 2 ? (3 * slopes.first - m[1]) / 2 : slopes.first;
  m[m.length - 1] = points.length > 2
      ? (3 * slopes.last - m[m.length - 2]) / 2
      : slopes.first;
  for (var i = 0; i < points.length - 1; i++) {
    final a = points[i], b = points[i + 1], dx = (b.dx - a.dx) / 3;
    path.cubicTo(
      a.dx + dx,
      a.dy + dx * m[i],
      b.dx - dx,
      b.dy - dx * m[i + 1],
      b.dx,
      b.dy,
    );
  }
  return path;
}

void _dashed(Canvas canvas, Path path, Color color) {
  final paint = Paint()
    ..color = color
    ..strokeWidth = 1.5
    ..style = PaintingStyle.stroke;
  for (final metric in path.computeMetrics()) {
    for (double d = 0; d < metric.length; d += 10) {
      canvas.drawPath(
        metric.extractPath(d, math.min(d + 6, metric.length)),
        paint,
      );
    }
  }
}

TextPainter _layout(String text, Color color, {required double maxWidth}) =>
    TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: 11),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: maxWidth);
void _text(
  Canvas canvas,
  String text,
  Offset at,
  Color color, {
  TextAlign align = TextAlign.left,
  double maxWidth = 100,
}) {
  final painter = _layout(text, color, maxWidth: maxWidth);
  painter.paint(
    canvas,
    align == TextAlign.right ? at - Offset(painter.width, 0) : at,
  );
}

double usageAxisTop(double maximum) {
  if (maximum <= 0) return 4;
  final e = math
      .pow(10, (math.log(maximum / 4) / math.ln10).floor())
      .toDouble();
  for (final n in [1, 2, 2.5, 5, 10]) {
    if (n * e * 4 >= maximum) return n * e * 4;
  }
  return 40 * e;
}

String _axisLabel(UsageTrendMetric metric, double value) {
  if (metric == UsageTrendMetric.cost) {
    return '\$${value.toStringAsFixed(value >= 10 ? 0 : 3)}';
  }
  if (metric == UsageTrendMetric.ttft) {
    return value < 1000
        ? '${value.round()}ms'
        : '${(value / 1000).toStringAsFixed(1)}s';
  }
  if (metric == UsageTrendMetric.traffic) {
    return formatUsageMetric(metric, value);
  }
  if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
  if (value >= 10000) return '${(value / 1000).round()}K';
  return formatGroupedInt(value.round());
}

String formatUsageMetric(UsageTrendMetric metric, double? value) =>
    UsageMetricReading(metric, value).formatted;

/// 同一列的单位相同时可以提到表头，读屏和图表仍使用完整读数。
class UsageMetricReading {
  const UsageMetricReading._(this.number, this.unit);
  final String number;
  final String unit;

  String get formatted => switch (unit) {
    '' => number,
    'USD' => '\$$number',
    _ => '$number $unit',
  };

  factory UsageMetricReading(UsageTrendMetric metric, double? value) {
    if (value == null) return const UsageMetricReading._('未提供', '');
    final (number, unit) = switch (metric) {
      UsageTrendMetric.tokens => (formatGroupedInt(value.round()), 'Token'),
      UsageTrendMetric.calls => (formatGroupedInt(value.round()), '次'),
      UsageTrendMetric.cost => (
        value > 0 && value < .00005
            ? value.toStringAsPrecision(3)
            : value.toStringAsFixed(4),
        'USD',
      ),
      UsageTrendMetric.speed => (value.toStringAsFixed(1), 'Token/s'),
      UsageTrendMetric.ttft =>
        value < 1000
            ? ('${value.round()}', 'ms')
            : ((value / 1000).toStringAsFixed(2), '秒'),
      UsageTrendMetric.traffic =>
        value >= 1048576
            ? ((value / 1048576).toStringAsFixed(1), 'MB')
            : value >= 1024
            ? ((value / 1024).toStringAsFixed(1), 'KB')
            : ('${value.round()}', 'B'),
    };
    return UsageMetricReading._(number, unit);
  }
}
