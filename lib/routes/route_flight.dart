part of 'route_attempt_path.dart';

// Adapted from Magpie's routing/client.js (curve, via, pose, FLIER) and
// routing.css (rtflow, rtflap, rtcome). See LICENSE, Copyright 2026 yetone.
class _PathLayout {
  _PathLayout(this.width, List<_Upstream> rows, double line, bool compact) {
    final agentWidth = math.min(
      compact ? 48.0 : 100.0,
      width * (compact ? .14 : .21),
    );
    final hubWidth = math.min(84.0, width * .19);
    final gap = math.min(46.0, width * .085);
    final right = agentWidth + gap + hubWidth + math.min(64.0, width * .135);
    final hubHeight = compact ? 39 + line : 48 + line * 2;
    final heights = [for (final row in rows) 14.0 + row.lines * line];
    final listHeight = heights.reduce((a, b) => a + b) + (rows.length - 1) * 7;
    height = math.max(hubHeight + 68, listHeight + 12);
    final cy = height / 2;
    agent = Rect.fromCenter(
      center: Offset(agentWidth / 2, cy),
      width: agentWidth,
      height: compact ? 42 : 40 + 3 * line,
    );
    hub = Rect.fromCenter(
      center: Offset(agentWidth + gap + hubWidth / 2, cy),
      width: hubWidth,
      height: hubHeight,
    );
    var y = (height - listHeight) / 2;
    for (var i = 0; i < rows.length; i++) {
      final id = rows[i].activity.attempt;
      boxes[id] = Rect.fromLTWH(right, y, width - right, heights[i]);
      y += heights[i] + 7;
      if (id > 0) branches[id] = _branch(id).computeMetrics().first;
    }
    incoming = _incoming().computeMetrics().first;
  }

  final double width;
  late final double height;
  late final Rect agent, hub;
  late final PathMetric incoming;
  final boxes = <int, Rect>{};
  final branches = <int, PathMetric>{};

  Path _incoming() => Path()
    ..moveTo(agent.right, agent.center.dy)
    ..lineTo(hub.left, hub.center.dy);

  Path _branch(int id, [Path? path]) {
    final end = boxes[id]!.centerLeft;
    final start = hub.centerRight;
    final mid = (start.dx + end.dx) / 2;
    return (path ?? (Path()..moveTo(start.dx, start.dy)))
      ..cubicTo(mid, start.dy, mid, end.dy, end.dx, end.dy);
  }

  PathMetric flightPath(int id, _Leg? leg) {
    final branch = branches[id];
    if (branch == null || leg == _Leg.toHub) return incoming;
    if (leg == null || leg == _Leg.retry || leg == _Leg.fromHub) return branch;
    // The invisible central arc clears the hub's top by eight pixels. The
    // visible wires and the flight use exactly the same branch geometry.
    final cy = (8 * (hub.top - 8) - 2 * hub.center.dy) / 6;
    final path = leg == _Leg.viaHub
        ? (Path()..moveTo(hub.left, hub.center.dy))
        : _incoming();
    path.cubicTo(hub.left, cy, hub.right, cy, hub.right, hub.center.dy);
    return _branch(id, path).computeMetrics().first;
  }
}

class _WirePainter extends CustomPainter {
  _WirePainter(
    this.layout,
    this.clock,
    this.target,
    this.accent,
    this.line,
    this.error,
    this.live,
    this.failed,
  ) : super(repaint: clock);

  final _PathLayout layout;
  final ValueNotifier<int> clock;
  final int target;
  final Color accent, line, error;
  final bool live, failed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    void wire(PathMetric metric, bool selected) {
      paint.color = selected ? (failed ? error : accent) : line;
      if (!selected || !live) {
        canvas.drawPath(metric.extractPath(0, metric.length), paint);
        return;
      }
      final shift = (clock.value % 700) / 700 * 8;
      for (var d = shift - 8; d < metric.length; d += 8) {
        if (d + 3 > 0) {
          canvas.drawPath(metric.extractPath(math.max(0, d), d + 3), paint);
        }
      }
    }

    wire(layout.incoming, true);
    for (final entry in layout.branches.entries) {
      if (entry.key != target) wire(entry.value, false);
    }
    final selected = layout.branches[target];
    if (selected != null) wire(selected, true);
  }

  @override
  bool shouldRepaint(_WirePainter oldDelegate) => true;
}

class _FlightPainter extends CustomPainter {
  _FlightPainter({
    required _PathLayout layout,
    required this.flight,
    required int target,
    required this.clock,
    required this.start,
    required this.ink,
    required this.paper,
    required this.color,
    required this.error,
    required this.still,
    required this.showBird,
  }) : path = layout.flightPath(target, flight?.leg),
       super(repaint: clock);

  final PathMetric path;
  final _Flight? flight;
  final ValueNotifier<int> clock;
  final int start;
  final Color ink, paper, color, error;
  final bool still, showBird;

  @override
  void paint(Canvas canvas, Size size) {
    final leg = flight?.leg;
    final back = leg?.back ?? false;
    final failed = leg?.failed ?? false;
    final ms = math.max(0, clock.value - start);
    final k = leg == null ? 1.0 : math.min(1.0, ms / leg.ms);
    final eased = (1 - math.cos(math.pi * k)) / 2;
    final edge = math.min(6.0, path.length / 4);
    final distance =
        edge + (path.length - 2 * edge) * (back ? 1 - eased : eased);
    final tangent = path.getTangentForOffset(distance);
    if (tangent == null) return;
    final point = tangent.position;
    if (showBird) {
      final arrive = still
          ? 1.0
          : Curves.easeOut.transform(math.min(1.0, ms / 300));
      final leave = leg == null
          ? 0.0
          : const Cubic(
              .3,
              0,
              .2,
              1,
            ).transform(((ms - leg.ms) / 450).clamp(0.0, 1.0));
      final vector = tangent.vector * (back ? -1 : 1);
      final tilt = math
          .atan2(vector.dy, vector.dx.abs())
          .clamp(-math.pi / 7.5, math.pi / 7.5);
      canvas.save();
      canvas.translate(point.dx, point.dy);
      if (back) canvas.scale(-1, 1);
      canvas.rotate(tilt);
      canvas.translate(
        14 * leave - 6 * (1 - arrive),
        -16 * leave - 10 * (1 - arrive),
      );
      final scale =
          math.min(1.2, size.width / 265) * (.85 + .15 * arrive - .2 * leave);
      canvas.scale(scale, scale);
      canvas.translate(-6.5, 3.2);
      _bird(canvas, still ? 0 : ms, arrive * (1 - leave));
      canvas.restore();
    }
    final held = leg == null && !still;
    final opacity = held
        ? .725 + .275 * math.cos(2 * math.pi * clock.value / 1200)
        : 1.0;
    final ring = failed ? error : color;
    canvas.drawCircle(
      point,
      6,
      Paint()
        ..color = ring.withValues(alpha: opacity * .25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(
      point,
      back ? 4 : 4.5,
      Paint()
        ..color = (back && !failed ? paper : color).withValues(alpha: opacity),
    );
    if (back) {
      canvas.drawCircle(
        point,
        4,
        Paint()
          ..color = ring
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.25,
      );
    }
  }

  // The two shoulders are fixed. The far wing leads the near one by 30 ms.
  void _bird(Canvas canvas, int ms, double alpha) {
    final body = Paint()..color = ink.withValues(alpha: alpha);
    final light = Paint()..color = paper.withValues(alpha: alpha);
    void shoulder(double x, double y, int offset) {
      final t = ((ms + offset) % 420) / 420;
      final beat = const Cubic(
        .45,
        0,
        .3,
        1,
      ).transform(t < .55 ? t / .55 : (1 - t) / .45);
      canvas.save();
      canvas.translate(x, y);
      canvas.scale(1, 1 - 1.62 * beat);
      canvas.skew(-.14 * beat, 0);
      canvas.translate(-x, -y);
    }

    shoulder(-12, -3.2, 30);
    canvas.drawPath(_far, Paint()..color = ink.withValues(alpha: alpha * .45));
    canvas.restore();
    canvas.drawPath(_tail, body);
    canvas.drawOval(const Rect.fromLTRB(-19.8, -5.3, -4.6, 2.5), body);
    canvas.drawOval(const Rect.fromLTRB(-17.1, -1.2, -8.5, 2), light);
    canvas.drawCircle(const Offset(-4.9, -3.7), 3.1, body);
    canvas.drawPath(_beak, body);
    shoulder(-12.5, -2.8, 0);
    canvas.drawPath(_near, body);
    canvas.drawPath(
      _bar,
      light
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  static final _far = Path()
    ..moveTo(-14.5, -3.4)
    ..cubicTo(-16.5, -9.5, -14.2, -15, -8.6, -18.6)
    ..cubicTo(-9.4, -12.6, -9.6, -7.4, -9.2, -3.2)
    ..close();
  static final _tail = Path()
    ..moveTo(-31.5, 3.1)
    ..lineTo(-18.6, -1.8)
    ..lineTo(-17.4, 1.2)
    ..lineTo(-30.8, 4.6)
    ..close();
  static final _beak = Path()
    ..moveTo(-2.3, -4.8)
    ..lineTo(1.4, -3.3)
    ..lineTo(-2.3, -2.2)
    ..close();
  static final _near = Path()
    ..moveTo(-15.6, -3.2)
    ..cubicTo(-17.8, -10.2, -15.2, -16.4, -8.4, -20.4)
    ..cubicTo(-9.3, -13.6, -9.4, -7.8, -8.8, -2.8)
    ..close();
  static final _bar = Path()
    ..moveTo(-14.6, -5.6)
    ..cubicTo(-15.4, -10.4, -13.8, -14.4, -10.4, -17.2);

  @override
  bool shouldRepaint(_FlightPainter oldDelegate) => true;
}
