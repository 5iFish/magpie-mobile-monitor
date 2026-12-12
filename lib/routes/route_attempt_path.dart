import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app_copy.dart';
import '../app_theme.dart';
import 'route_feed_parser.dart';
import 'route_monitor_state.dart';

/// The remote feed names attempts that actually happened, not candidate seats.
class RouteAttemptPath extends StatefulWidget {
  const RouteAttemptPath({
    super.key,
    required this.route,
    this.compact = false,
  });

  final ObservedRoute route;
  // In a list the row heading already names the agent.
  final bool compact;

  @override
  State<RouteAttemptPath> createState() => _RouteAttemptPathState();
}

enum _FlightIntent {
  outboundFromAgent,
  outboundFromHub,
  returningToHub,
  returningHome,
}

class _RouteAttemptPathState extends State<RouteAttemptPath>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _flight = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 920),
    value: 1,
  );
  bool _pageVisible = false;
  bool _foreground = true;
  bool _reduceMotion = false;
  bool _initialised = false;
  bool _pendingFlight = false;
  bool _terminalFlight = false;
  _FlightIntent? _intent;

  bool get _animate => _pageVisible && _foreground && !_reduceMotion;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final wasVisible = _pageVisible;
    final wasReduced = _reduceMotion;
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _pageVisible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);

    if (!_initialised) {
      _initialised = true;
      _configureInitialFlight();
    } else if (_animate && !wasVisible && _pendingFlight) {
      _startPendingFlight();
    }

    if (_reduceMotion) {
      _pendingFlight = false;
      _flight.stop(canceled: false);
      _flight.value = 1;
    } else if (wasReduced && _animate && _pendingFlight) {
      _startPendingFlight();
    } else if (!_animate) {
      if (_flight.isAnimating) _flight.stop(canceled: false);
      _flight.value = 1;
      if (!_reduceMotion && _isActiveRoute(widget.route.current)) {
        _pendingFlight = true;
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    _foreground = foreground;
    if (!foreground) {
      if (!_reduceMotion && _isActiveRoute(widget.route.current)) {
        _pendingFlight = true;
      }
      _flight.stop(canceled: false);
      _flight.value = 1;
    } else if (_animate && _pendingFlight) {
      _startPendingFlight();
    }
    setState(() {});
  }

  @override
  void didUpdateWidget(RouteAttemptPath oldWidget) {
    super.didUpdateWidget(oldWidget);
    final last = oldWidget.route.current;
    final next = widget.route.current;
    final routeChanged = next.id != last.id;
    final phaseChanged = next.phase != last.phase;
    final attemptChanged = next.attempt != last.attempt;
    if (!routeChanged && !phaseChanged && !attemptChanged) return;

    _flight.stop(canceled: false);
    _flight.value = 1;
    _terminalFlight = false;

    // A snapshot can appear after a page rebuild. It describes the current
    // state, but is not itself a transport event and must not replay a flight.
    if (routeChanged && widget.route.startedFromSnapshot) {
      _intent = null;
      _pendingFlight = false;
      return;
    }

    if (_isTerminalRoute(next)) {
      if (next.phase == 'done' && last.id.isNotEmpty && !_reduceMotion) {
        _startFlight(_FlightIntent.returningHome, terminal: true);
      } else {
        _intent = null;
        _pendingFlight = false;
      }
      return;
    }

    final intent = routeChanged
        ? _initialIntent(next)
        : _changedIntent(last, next);
    _startFlight(intent);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flight.dispose();
    super.dispose();
  }

  void _configureInitialFlight() {
    final current = widget.route.current;
    if (widget.route.startedFromSnapshot || _isTerminalRoute(current)) {
      _intent = null;
      _pendingFlight = false;
      return;
    }
    _intent = _initialIntent(current);
    if (_reduceMotion) {
      _pendingFlight = false;
      return;
    }
    if (_animate) {
      _startFlight(_intent!);
    } else {
      _pendingFlight = true;
    }
  }

  void _startPendingFlight() {
    if (!_pendingFlight || !_animate || _intent == null) return;
    _pendingFlight = false;
    _flight.forward(from: 0);
  }

  void _startFlight(_FlightIntent intent, {bool terminal = false}) {
    _intent = intent;
    _terminalFlight = terminal;
    if (_reduceMotion) {
      _pendingFlight = false;
      return;
    }
    if (!_animate) {
      _pendingFlight = true;
      return;
    }
    _pendingFlight = false;
    _flight.forward(from: 0);
  }

  _FlightIntent _initialIntent(RouteActivity activity) {
    if (activity.phase == 'responding' || activity.phase == 'attempt_done') {
      return _FlightIntent.returningToHub;
    }
    return _FlightIntent.outboundFromAgent;
  }

  _FlightIntent _changedIntent(RouteActivity old, RouteActivity next) {
    if (next.attempt != old.attempt) return _FlightIntent.outboundFromHub;
    if (next.phase == 'responding' || next.phase == 'attempt_done') {
      return _FlightIntent.returningToHub;
    }
    return _FlightIntent.outboundFromHub;
  }

  bool _isActiveRoute(RouteActivity activity) => !_isTerminalRoute(activity);

  bool _isTerminalRoute(RouteActivity activity) =>
      activity.phase == 'done' || activity.phase == 'dropped';

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final current = route.current;
    final colors = Theme.of(context).colorScheme;
    final duration = _animate
        ? const Duration(milliseconds: 180)
        : Duration.zero;
    final attempts = route.attempts.toList()
      ..sort((a, b) => a.attempt.compareTo(b.attempt));
    final specs = _nodeSpecs(context, route, attempts);

    return AnimatedSize(
      duration: duration,
      alignment: Alignment.topLeft,
      curve: Curves.easeOut,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final layout = _PathLayout.fromConstraints(
            constraints: constraints,
            nodeCount: specs.length,
            compact: widget.compact,
          );
          final centers = layout.centers;
          final hubIndex = widget.compact ? 0 : 1;
          final targetIndex = _targetIndex(specs, current, hubIndex);
          final points = _flightPoints(
            centers,
            hubIndex: hubIndex,
            targetIndex: targetIndex,
            intent: _intent,
          );
          final wireColors = [for (final spec in specs) spec.color];
          return SizedBox(
            width: layout.width,
            height: layout.height,
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    key: const ValueKey('route-wires'),
                    painter: _RouteWirePainter(
                      centers: centers,
                      connectorY: layout.connectorY,
                      dividerColor: Theme.of(context).dividerColor,
                      wireColors: wireColors,
                      highlightedFrom: math.min(hubIndex, targetIndex),
                      highlightedTo: math.max(hubIndex, targetIndex),
                    ),
                  ),
                ),
                Positioned(
                  left: layout.padding,
                  top: 0,
                  width: layout.nodeRowWidth,
                  height: layout.height,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var index = 0; index < specs.length; index++) ...[
                        SizedBox(
                          width: layout.nodeWidth,
                          height: layout.height,
                          child: specs[index].build(
                            context,
                            duration: duration,
                            compact: widget.compact,
                            width: layout.nodeWidth,
                          ),
                        ),
                        if (index != specs.length - 1)
                          SizedBox(width: layout.gap),
                      ],
                    ],
                  ),
                ),
                if (points.length > 1 && _shouldShowBird(current))
                  Positioned.fill(
                    child: _buildBird(
                      points,
                      color: current.phase == 'dropped'
                          ? colors.onSurfaceVariant
                          : _color(context, current, true),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  List<_PathNodeSpec> _nodeSpecs(
    BuildContext context,
    ObservedRoute route,
    List<RouteActivity> attempts,
  ) {
    final current = route.current;
    final colors = Theme.of(context).colorScheme;
    final specs = <_PathNodeSpec>[];
    if (!widget.compact) {
      specs.add(
        _PathNodeSpec(
          label: 'Agent',
          title: current.agent.isEmpty ? '未知 Agent' : current.agent,
          icon: Icons.person_outline_rounded,
          color: colors.onSurfaceVariant,
        ),
      );
    }
    specs.add(
      _PathNodeSpec(
        label: '网关',
        title: 'Magpie',
        icon: Icons.hub_outlined,
        note: route.startedFromSnapshot ? AppCopy.fromSnapshot : null,
        color: colors.primary,
      ),
    );
    if (attempts.isEmpty) {
      specs.add(
        _PathNodeSpec(
          label: '上游',
          title: _status(current, true),
          icon: _icon(current, true),
          color: _color(context, current, true),
        ),
      );
    } else {
      for (final attempt in attempts) {
        final isCurrent = attempt.attempt == current.attempt;
        specs.add(
          _PathNodeSpec(
            key: ValueKey((current.id, attempt.attempt)),
            attempt: attempt.attempt,
            label: '第 ${attempt.attempt} 次尝试',
            title: attempt.provider?.isNotEmpty == true
                ? attempt.provider!
                : '供应商未提供',
            model: attempt.model,
            status: _status(attempt, isCurrent),
            metrics: [
              if (attempt.status != null) 'HTTP ${attempt.status}',
              if (attempt.ttftMilliseconds != null)
                '首段 ${(attempt.ttftMilliseconds! / 1000).toStringAsFixed(1)} 秒',
              if (!widget.compact && attempt.elapsedMilliseconds != null)
                '耗时 ${(attempt.elapsedMilliseconds! / 1000).toStringAsFixed(1)} 秒',
              if (!widget.compact &&
                  route.observations[attempt.attempt] != null)
                '手机观察 ${TimeOfDay.fromDateTime(route.observations[attempt.attempt]!.toLocal()).format(context)}',
            ],
            icon: _icon(attempt, isCurrent),
            color: _color(context, attempt, isCurrent),
          ),
        );
      }
    }
    return specs;
  }

  int _targetIndex(
    List<_PathNodeSpec> specs,
    RouteActivity current,
    int hubIndex,
  ) {
    if (current.attempt <= 0) return hubIndex;
    for (var index = 0; index < specs.length; index++) {
      if (specs[index].attempt == current.attempt) return index;
    }
    return hubIndex;
  }

  List<Offset> _flightPoints(
    List<Offset> centers, {
    required int hubIndex,
    required int targetIndex,
    required _FlightIntent? intent,
  }) {
    if (intent == null || centers.isEmpty) return const [];
    final agentIndex = widget.compact ? hubIndex : 0;
    int from;
    int to;
    switch (intent) {
      case _FlightIntent.outboundFromAgent:
        from = agentIndex;
        to = targetIndex;
      case _FlightIntent.outboundFromHub:
        from = hubIndex;
        to = targetIndex;
      case _FlightIntent.returningToHub:
        from = targetIndex;
        to = hubIndex;
      case _FlightIntent.returningHome:
        from = targetIndex;
        to = agentIndex;
    }
    if (from < 0 || to < 0 || from >= centers.length || to >= centers.length) {
      return const [];
    }
    final step = from <= to ? 1 : -1;
    final points = <Offset>[];
    for (var index = from; ; index += step) {
      points.add(centers[index]);
      if (index == to) break;
    }
    return points;
  }

  bool _shouldShowBird(RouteActivity current) {
    if (_intent == null) return false;
    if (_reduceMotion) return !_isTerminalRoute(current) && !_terminalFlight;
    return _flight.isAnimating &&
        (_terminalFlight || !_isTerminalRoute(current));
  }

  Widget _buildBird(List<Offset> points, {required Color color}) {
    if (_reduceMotion) {
      return IgnorePointer(
        child: CustomPaint(
          key: const ValueKey('route-bird'),
          painter: _RouteBirdPainter(
            points: points,
            progress: 0.5,
            color: color,
          ),
        ),
      );
    }
    return AnimatedBuilder(
      animation: _flight,
      builder: (context, child) {
        if (!_shouldShowBird(widget.route.current)) {
          return const SizedBox.shrink();
        }
        return IgnorePointer(
          child: CustomPaint(
            key: const ValueKey('route-bird'),
            painter: _RouteBirdPainter(
              points: points,
              progress: Curves.easeInOut.transform(_flight.value),
              color: color,
            ),
          ),
        );
      },
    );
  }
}

String _status(RouteActivity a, bool current) {
  if (a.phase == 'dropped') return AppCopy.requestInterrupted;
  if (!current && a.failed) return AppCopy.fallback;
  if (a.phase == 'done') {
    if (a.failed) return '失败';
    return a.status == 499 ? '已取消' : '完成';
  }
  if (a.failed) return '上游失败';
  return switch (a.phase) {
    'started' => '等待首次尝试',
    'responding' => '响应中',
    'attempt_done' => '本次尝试已结束',
    _ => a.fallback ? '回退尝试中' : '尝试中',
  };
}

IconData _icon(RouteActivity a, bool current) {
  if (a.phase == 'dropped') return Icons.link_off_rounded;
  if (!current && a.failed) return Icons.alt_route_rounded;
  if (a.failed) return Icons.close_rounded;
  if (a.phase == 'done') {
    return a.status == 499 ? Icons.block_rounded : Icons.check_rounded;
  }
  if (a.phase == 'started') return Icons.more_horiz_rounded;
  return a.phase == 'responding'
      ? Icons.south_west_rounded
      : Icons.north_east_rounded;
}

Color _color(BuildContext context, RouteActivity a, bool current) {
  final theme = Theme.of(context);
  final dark = theme.brightness == Brightness.dark;
  if (a.phase == 'dropped' || (a.status == 499 && !a.failed)) {
    return theme.colorScheme.onSurfaceVariant;
  }
  if (!current && a.failed) {
    return dark ? const Color(0xFFE5B65F) : AppColors.amber;
  }
  if (a.failed) return theme.colorScheme.error;
  if (a.phase == 'done') {
    return dark ? const Color(0xFF70D2A6) : AppColors.green;
  }
  return current
      ? theme.colorScheme.primary
      : theme.colorScheme.onSurfaceVariant;
}

class _PathNodeSpec {
  const _PathNodeSpec({
    required this.label,
    required this.title,
    required this.icon,
    required this.color,
    this.key,
    this.model,
    this.status,
    this.note,
    this.metrics = const [],
    this.attempt,
  });

  final Key? key;
  final String label;
  final String title;
  final String? model;
  final String? status;
  final String? note;
  final List<String> metrics;
  final IconData icon;
  final Color color;
  final int? attempt;

  Widget build(
    BuildContext context, {
    required Duration duration,
    required bool compact,
    required double width,
  }) => _PathNode(
    key: key,
    label: label,
    title: title,
    icon: icon,
    color: color,
    duration: duration,
    model: model,
    status: status,
    note: note,
    metrics: metrics,
    compact: compact,
    width: width,
  );
}

class _PathNode extends StatelessWidget {
  const _PathNode({
    super.key,
    required this.label,
    required this.title,
    required this.icon,
    required this.color,
    required this.duration,
    required this.compact,
    required this.width,
    this.model,
    this.status,
    this.note,
    this.metrics = const [],
  });

  final String label, title;
  final String? model, status, note;
  final List<String> metrics;
  final IconData icon;
  final Color color;
  final Duration duration;
  final bool compact;
  final double width;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final maxWidth = width;
    final iconSize = math.min(compact ? 28.0 : 34.0, width * 0.42);
    return Padding(
      padding: EdgeInsets.only(top: compact ? 6 : 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: AnimatedContainer(
              width: iconSize,
              height: iconSize,
              duration: duration,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withAlpha(24),
                border: Border.all(color: color.withAlpha(110)),
              ),
              child: Icon(
                icon,
                size: math.min(compact ? 15.0 : 17.0, iconSize * 0.5),
                color: color,
              ),
            ),
          ),
          SizedBox(height: compact ? 4 : 6),
          SizedBox(
            width: maxWidth,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: text.bodySmall,
            ),
          ),
          SizedBox(
            width: maxWidth,
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: compact ? text.bodyMedium : text.titleMedium,
            ),
          ),
          if (model != null && model!.isNotEmpty)
            SizedBox(
              width: maxWidth,
              child: Text(
                model!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: text.bodySmall,
              ),
            ),
          if (status != null || metrics.isNotEmpty)
            SizedBox(
              width: maxWidth,
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 6,
                runSpacing: 1,
                children: [
                  if (status != null)
                    AnimatedSwitcher(
                      duration: duration,
                      child: Text(
                        status!,
                        key: ValueKey(status),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(color: color),
                      ),
                    ),
                  for (final metric in metrics)
                    Text(
                      metric,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall,
                    ),
                ],
              ),
            ),
          if (note != null)
            SizedBox(
              width: maxWidth,
              child: Text(
                note!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: text.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}

class _PathLayout {
  const _PathLayout({
    required this.width,
    required this.height,
    required this.padding,
    required this.nodeWidth,
    required this.nodeRowWidth,
    required this.gap,
    required this.connectorY,
    required this.centers,
  });

  final double width, height, padding, nodeWidth, nodeRowWidth, gap;
  final double connectorY;
  final List<Offset> centers;

  factory _PathLayout.fromConstraints({
    required BoxConstraints constraints,
    required int nodeCount,
    required bool compact,
  }) {
    final outerPadding = compact ? 4.0 : 6.0;
    final maxNodeWidth = compact ? 112.0 : 136.0;
    final desiredGap = compact ? 10.0 : 16.0;
    final height = compact ? 142.0 : 184.0;
    final viewport = constraints.maxWidth.isFinite && constraints.maxWidth > 0
        ? constraints.maxWidth
        : 320.0;
    final availableWidth = math.max(0.0, viewport - outerPadding * 2);
    final gap = nodeCount < 2
        ? 0.0
        : math.min(desiredGap, availableWidth / (nodeCount * 2));
    final nodeWidth = nodeCount == 0
        ? 0.0
        : math.min(
            maxNodeWidth,
            math.max(
              0.0,
              (availableWidth - math.max(0, nodeCount - 1) * gap) / nodeCount,
            ),
          );
    final nodeRowWidth =
        nodeCount * nodeWidth + math.max(0, nodeCount - 1) * gap;
    final padding =
        outerPadding + math.max(0.0, (availableWidth - nodeRowWidth) / 2);
    final connectorY = compact ? 20.0 : 25.0;
    final centers = [
      for (var index = 0; index < nodeCount; index++)
        Offset(padding + nodeWidth / 2 + index * (nodeWidth + gap), connectorY),
    ];
    return _PathLayout(
      width: viewport,
      height: height,
      padding: padding,
      nodeWidth: nodeWidth,
      nodeRowWidth: nodeRowWidth,
      gap: gap,
      connectorY: connectorY,
      centers: centers,
    );
  }
}

class _RouteWirePainter extends CustomPainter {
  const _RouteWirePainter({
    required this.centers,
    required this.connectorY,
    required this.dividerColor,
    required this.wireColors,
    required this.highlightedFrom,
    required this.highlightedTo,
  });

  final List<Offset> centers;
  final double connectorY;
  final Color dividerColor;
  final List<Color> wireColors;
  final int highlightedFrom, highlightedTo;

  @override
  void paint(Canvas canvas, Size size) {
    if (centers.length < 2) return;
    final base = Paint()
      ..color = dividerColor.withAlpha(180)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var index = 0; index < centers.length - 1; index++) {
      canvas.drawLine(centers[index], centers[index + 1], base);
      if (index >= highlightedFrom && index < highlightedTo) {
        final color = wireColors[math.min(index + 1, wireColors.length - 1)];
        final active = Paint()
          ..color = color.withAlpha(150)
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(centers[index], centers[index + 1], active);
      }
    }
  }

  @override
  bool shouldRepaint(_RouteWirePainter oldDelegate) =>
      oldDelegate.centers != centers ||
      oldDelegate.dividerColor != dividerColor ||
      oldDelegate.highlightedFrom != highlightedFrom ||
      oldDelegate.highlightedTo != highlightedTo ||
      oldDelegate.wireColors != wireColors;
}

class _RouteBirdPainter extends CustomPainter {
  const _RouteBirdPainter({
    required this.points,
    required this.progress,
    required this.color,
  });

  final List<Offset> points;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final path = _Polyline(points);
    final point = path.pointAt(progress);
    final before = path.pointAt(math.max(0, progress - 0.02));
    final after = path.pointAt(math.min(1, progress + 0.02));
    final dx = after.dx - before.dx;
    final dy = after.dy - before.dy;
    if (dx.abs() + dy.abs() < 0.01) return;
    final bank = math.max(-0.42, math.min(0.42, math.atan2(dy, dx.abs())));
    final flip = dx < 0;

    final body = Paint()..color = color;
    final farWing = Paint()..color = color.withAlpha(155);
    final belly = Paint()..color = color.withAlpha(210);
    final outline = Paint()
      ..color = color.withAlpha(220)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..strokeCap = StrokeCap.round;
    final beak = Paint()..color = color.withAlpha(235);

    canvas.save();
    canvas.translate(point.dx, point.dy);
    canvas.rotate(bank);
    canvas.scale(flip ? -1 : 1, 1);
    canvas.scale(1.05, 1.05);

    final tail = Path()
      ..moveTo(-25, 4)
      ..lineTo(-14, -2)
      ..lineTo(-13, 2)
      ..lineTo(-24, 5)
      ..close();
    canvas.drawPath(tail, farWing);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(-9, -1), width: 16, height: 8),
      body,
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(-10, 1), width: 9, height: 3),
      belly,
    );
    canvas.drawCircle(const Offset(-2, -3), 3.2, body);
    final beakPath = Path()
      ..moveTo(1, -4.2)
      ..lineTo(6, -2.6)
      ..lineTo(1, -1.8)
      ..close();
    canvas.drawPath(beakPath, beak);

    final farWingPath = Path()
      ..moveTo(-13, -3)
      ..cubicTo(-15, -9, -13, -14, -8, -18)
      ..cubicTo(-9, -12, -9, -7, -8, -2)
      ..close();
    canvas.drawPath(farWingPath, farWing);
    final nearWingPath = Path()
      ..moveTo(-14, -3)
      ..cubicTo(-16, -10, -13, -16, -7, -20)
      ..cubicTo(-8, -13, -9, -7, -8, -2)
      ..close();
    canvas.drawPath(nearWingPath, body);
    canvas.drawPath(
      Path()
        ..moveTo(-13, -5)
        ..cubicTo(-14, -10, -12, -14, -9, -17),
      outline,
    );
    canvas.drawCircle(
      const Offset(-3, -4),
      0.7,
      Paint()..color = color.withAlpha(230),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RouteBirdPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.progress != progress ||
      oldDelegate.color != color;
}

class _Polyline {
  _Polyline(this.points) : lengths = _lengths(points);

  final List<Offset> points;
  final List<double> lengths;

  Offset pointAt(double progress) {
    final total = lengths.last;
    if (total <= 0) return points.first;
    var distance = progress.clamp(0.0, 1.0) * total;
    for (var index = 0; index < points.length - 1; index++) {
      final length = lengths[index + 1] - lengths[index];
      if (distance <= length || index == points.length - 2) {
        final local = length == 0 ? 0.0 : distance / length;
        return Offset.lerp(points[index], points[index + 1], local) ??
            points[index];
      }
      distance -= length;
    }
    return points.last;
  }

  static List<double> _lengths(List<Offset> points) {
    final lengths = <double>[0];
    for (var index = 1; index < points.length; index++) {
      lengths.add(lengths.last + (points[index] - points[index - 1]).distance);
    }
    return lengths;
  }
}
