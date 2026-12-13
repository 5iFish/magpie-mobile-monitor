import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../app_copy.dart';
import '../app_theme.dart';
import 'agent_visuals.dart';
import 'route_feed_parser.dart';
import 'route_monitor_state.dart';

part 'route_flight.dart';

/// Only the upstream attempts actually observed on the remote feed are drawn.
class RouteAttemptPath extends StatefulWidget {
  const RouteAttemptPath({
    super.key,
    required this.route,
    this.compact = false,
    this.animateSize = true,
    this.onFlightFinished,
  });

  final ObservedRoute route;
  final bool compact;
  final bool animateSize;
  final VoidCallback? onFlightFinished;

  @override
  State<RouteAttemptPath> createState() => _RouteAttemptPathState();
}

// Magpie's routing/client.js play(): a request waits at the selected upstream
// through first_content. Only another attempt or request_finished sends it back.
enum _Leg {
  toHub(620),
  request(1400),
  viaHub(900),
  fromHub(900),
  retry(620),
  answer(1400),
  error(1350);

  const _Leg(this.ms);
  final int ms;
  bool get back => this == retry || this == answer || this == error;
  bool get failed => this == retry || this == error;
}

typedef _Flight = ({_Leg leg, int attempt});

class _RouteAttemptPathState extends State<RouteAttemptPath>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _clock = ValueNotifier<int>(0);
  final _flights = Queue<_Flight>();
  late final Ticker _ticker = createTicker(_tick);
  int _start = 0;
  bool _initialized = false;
  bool _foreground = true;
  bool _visible = false;
  bool _reduced = false;

  bool get _animate => _visible && _foreground && !_reduced;
  bool get _terminal => _ended(widget.route.current);
  bool _ended(RouteActivity a) => a.phase == 'done' || a.phase == 'dropped';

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
    _visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (!_initialized) {
      _initialized = true;
      _enter();
    }
    _syncClock();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    setState(() {
      _foreground = foreground;
      _syncClock();
    });
  }

  void _enter() {
    _flights.clear();
    final route = widget.route;
    if (route.startedFromSnapshot || _terminal) return;
    final attempt = route.current.attempt;
    _enqueue(attempt > 0 ? _Leg.request : _Leg.toHub, attempt);
  }

  void _enqueue(_Leg leg, int attempt) {
    if (!_animate) return;
    if (_flights.isEmpty) _start = _clock.value;
    _flights.add((leg: leg, attempt: attempt));
  }

  @override
  void didUpdateWidget(RouteAttemptPath oldWidget) {
    super.didUpdateWidget(oldWidget);
    final last = oldWidget.route.current;
    final next = widget.route.current;
    if (next.id != last.id) {
      _enter();
    } else if (next.phase == 'dropped' ||
        (!oldWidget.route.startedFromSnapshot &&
            widget.route.startedFromSnapshot)) {
      _flights.clear();
    } else if (!_ended(last)) {
      // The SSE feed can advance again before a flight lands. Finish the
      // previous leg and keep its destination, even after a fast fallback.
      if (next.attempt > last.attempt) {
        if (last.attempt > 0) _enqueue(_Leg.retry, last.attempt);
        _enqueue(last.attempt == 0 ? _Leg.viaHub : _Leg.fromHub, next.attempt);
      }
      if (next.phase == 'done') {
        _enqueue(next.failed ? _Leg.error : _Leg.answer, next.attempt);
      }
    }
    _syncClock();
  }

  void _syncClock() {
    if (_animate && (!_terminal || _flights.isNotEmpty)) {
      if (!_ticker.isActive) _ticker.start();
      return;
    }
    _flights.clear();
    _ticker.stop();
    _clock.value = 0;
    if (_terminal && widget.onFlightFinished != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _terminal) widget.onFlightFinished?.call();
      });
    }
  }

  void _tick(Duration elapsed) {
    final now = elapsed.inMilliseconds;
    // Like slowTick on the web, only repaint a resting packet at 15 fps.
    if (_flights.isEmpty && now - _clock.value < 66) return;
    var changed = false;
    while (_flights.isNotEmpty) {
      final ms = _flights.first.leg.ms + (_flights.length == 1 ? 450 : 0);
      if (now - _start < ms) break;
      _start += ms;
      _flights.removeFirst();
      changed = true;
    }
    _clock.value = now;
    if (changed) {
      setState(() {});
      if (_terminal && _flights.isEmpty) {
        _ticker.stop();
        widget.onFlightFinished?.call();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final current = route.current;
    final compact = widget.compact;
    final theme = Theme.of(context);
    final duration = _animate
        ? const Duration(milliseconds: 180)
        : Duration.zero;
    final attempts = route.attempts.toList()
      ..sort((a, b) => a.attempt.compareTo(b.attempt));
    final rows = [
      if (attempts.isEmpty) _Upstream(current, true, const []),
      for (final a in attempts)
        _Upstream(a, a.attempt == current.attempt, [
          if (a.status != null) 'HTTP ${a.status}',
          if (a.ttftMilliseconds != null)
            '首段 ${(a.ttftMilliseconds! / 1000).toStringAsFixed(1)} 秒',
          if (!compact && a.elapsedMilliseconds != null)
            '耗时 ${(a.elapsedMilliseconds! / 1000).toStringAsFixed(1)} 秒',
          if (!compact && route.observations[a.attempt] != null)
            '手机观察 ${TimeOfDay.fromDateTime(route.observations[a.attempt]!.toLocal()).format(context)}',
        ]),
    ];
    final color = agentRouteColor(
      current.agent,
      fallback: theme.colorScheme.primary,
    );
    final palette = MagpieColors.of(context);
    final flight = _flights.firstOrNull;
    final showBird =
        flight != null ||
        (_reduced && !_terminal && !route.startedFromSnapshot);
    final line =
        (MediaQuery.textScalerOf(context).scale(compact ? 12 : 13) * 1.35)
            .ceilToDouble();
    return _withSizeTransition(
      duration: duration,
      line: line,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final layout = _PathLayout(
            constraints.hasBoundedWidth ? constraints.maxWidth : 320,
            rows,
            line,
            compact,
          );
          final target = flight?.attempt ?? current.attempt;
          return SizedBox(
            width: layout.width,
            height: layout.height,
            child: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      key: const ValueKey('route-wires'),
                      painter: _WirePainter(
                        layout,
                        _clock,
                        target,
                        color,
                        theme.dividerColor,
                        palette.red,
                        _animate && (!_terminal || flight != null),
                        current.failed,
                      ),
                    ),
                  ),
                ),
                Positioned.fromRect(
                  rect: layout.agent,
                  child: _Station(
                    agent: current.agent,
                    color: color,
                    compact: compact,
                  ),
                ),
                Positioned.fromRect(
                  rect: layout.hub,
                  child: _Station(color: color, compact: compact),
                ),
                for (final row in rows)
                  Positioned.fromRect(
                    key: ValueKey((current.id, row.activity.attempt)),
                    rect: layout.boxes[row.activity.attempt]!,
                    child: row.build(context, compact, duration, color),
                  ),
                if (route.startedFromSnapshot)
                  Positioned(
                    left: 0,
                    bottom: 0,
                    width: layout.hub.right,
                    child: Text(
                      AppCopy.fromSnapshot,
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (!_terminal || flight != null)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          key: ValueKey(showBird ? 'route-bird' : 'route-held'),
                          painter: _FlightPainter(
                            layout: layout,
                            flight: flight,
                            target: target,
                            clock: _clock,
                            start: _start,
                            ink: theme.colorScheme.onSurface,
                            paper: theme.colorScheme.surface,
                            color: color,
                            error: theme.colorScheme.error,
                            still: !_animate,
                            showBird: showBird,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _withSizeTransition({
    required Duration duration,
    required double line,
    required Widget child,
  }) {
    if (!widget.animateSize || !_visible || !_foreground) return child;
    return AnimatedSize(
      // Reset to the new size immediately for reduced motion. Animating to it
      // with a zero duration would mark AnimatedSize dirty during layout.
      key: _reduced ? ValueKey((widget.route, widget.compact, line)) : null,
      duration: duration,
      alignment: Alignment.topLeft,
      curve: Curves.easeOut,
      child: child,
    );
  }
}

class _Station extends StatelessWidget {
  const _Station({this.agent, required this.color, required this.compact});
  final String? agent;
  final Color color;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final hub = agent == null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: hub ? ink : theme.dividerColor),
        borderRadius: BorderRadius.circular(10),
        boxShadow: hub
            ? [BoxShadow(color: ink.withAlpha(12), spreadRadius: 3)]
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (hub)
              Image.asset(
                'assets/magpie-bird.png',
                width: compact ? 23 : 28,
                height: compact ? 23 : 28,
                color: ink,
                excludeFromSemantics: true,
              )
            else
              AgentBadgeIcon(agent: agent!, size: 22, color: color),
            const SizedBox(height: 4),
            if (!compact || hub)
              Text(
                hub ? 'Magpie' : (agent!.isEmpty ? '未知 Agent' : agent!),
                textAlign: TextAlign.center,
                maxLines: hub ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 10 : 11,
                  height: 1.18,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
            if (!compact) ...[
              const SizedBox(height: 4),
              if (hub)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: ink,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    child: Text(
                      '网关',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        height: 1.2,
                        color: theme.colorScheme.surface,
                      ),
                    ),
                  ),
                )
              else
                Text(
                  'Agent',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, height: 1.2, color: color),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Upstream {
  const _Upstream(this.activity, this.current, this.metrics);
  final RouteActivity activity;
  final bool current;
  final List<String> metrics;

  bool get hasModel => activity.model?.isNotEmpty == true;
  int get lines =>
      activity.attempt == 0 ? 1 : 3 + (hasModel ? 1 : 0) + metrics.length;

  Widget build(
    BuildContext context,
    bool compact,
    Duration duration,
    Color agent,
  ) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    final a = activity;
    final waiting = a.attempt == 0;
    final status = _status(a, current);
    final ink = theme.colorScheme.onSurface;
    final color = a.phase == 'dropped' || a.status == 499
        ? theme.colorScheme.onSurfaceVariant
        : a.failed
        ? (current ? palette.red : palette.amber)
        : a.phase == 'done'
        ? palette.green
        : agent;
    final subtle = theme.colorScheme.onSurfaceVariant;
    Widget line(String value, {Color? tint, bool bold = false, Key? key}) =>
        Text(
          value,
          key: key,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: bold ? (compact ? 12 : 13) : (compact ? 10.5 : 11.5),
            height: 1.3,
            fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
            color: tint ?? subtle,
          ),
        );
    return AnimatedContainer(
      duration: duration,
      padding: EdgeInsets.symmetric(vertical: 5, horizontal: compact ? 6 : 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: current && !waiting ? ink : theme.dividerColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (!waiting) ...[
            Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(child: line('第 ${a.attempt} 次尝试')),
              ],
            ),
            Row(
              children: [
                if (providerIconSpec(a.provider) != null) ...[
                  ProviderBadgeIcon(provider: a.provider, size: compact ? 12 : 13),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: line(
                    a.provider?.isNotEmpty == true ? a.provider! : '供应商未提供',
                    bold: true,
                    tint: ink,
                  ),
                ),
              ],
            ),
            if (hasModel) line(a.model!),
          ],
          AnimatedSwitcher(
            duration: duration,
            child: line(status, tint: color, key: ValueKey(status)),
          ),
          for (final metric in metrics) line(metric),
        ],
      ),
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
    'started' when a.attempt == 0 => '等待首次尝试',
    'responding' => '响应中',
    'attempt_done' => '本次尝试已结束',
    _ => a.fallback ? '回退尝试中' : '尝试中',
  };
}
