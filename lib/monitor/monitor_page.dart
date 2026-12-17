import 'dart:convert';

import 'package:flutter/rendering.dart'
    show RenderSliverToBoxAdapter, SliverGeometry;
import 'package:material_ui/material_ui.dart';

import '../app_copy.dart';
import '../app_theme.dart';
import '../connections/remote_instance.dart';
import 'dashboard_preferences.dart';
import '../routes/agent_visuals.dart';
import '../routes/route_attempt_path.dart';

import '../routes/route_monitor_state.dart';
import '../usage/quota_follow_preferences.dart';
import '../usage/token_format.dart';
import '../usage/usage_models.dart';
import '../usage/usage_trend.dart';
import '../usage/usage_trend_card.dart';

class MonitorPage extends StatelessWidget {
  const MonitorPage({
    super.key,
    required this.instance,
    required this.routeState,
    required this.summary,
    required this.quotas,
    required this.quotaObservedAt,
    required this.isSynchronizing,
    required this.isStale,
    required this.lastUpdatedAt,
    required this.onRefresh,
    required this.onRouteSelected,
    required this.onAddGateway,
    this.onOpenRecentRoutes,
    this.instances = const [],
    this.onSelectGateway,
    this.onManageGateways,
    this.onQuotas,
    this.onOpenUsage,
    this.trendCard,
    this.trend,
    this.trendPeriod = UsageTrendPeriod.today,
    this.trendSplit = UsageTrendSplit.model,
    this.trendMetric = UsageTrendMetric.tokens,
    this.trendChartStyle = UsageTrendChartStyle.bars,
    this.isTrendLoading = false,
    this.trendError,
    this.onTrendPeriodChanged,
    this.onTrendSplitChanged,
    this.onTrendMetricChanged,
    this.onTrendChartStyleChanged,
    this.onTrendRefresh,
    this.trendFilters = const {},
    this.onTrendFiltersChanged,
    this.trendRefreshSeconds = 5,
    this.onTrendRefreshSecondsChanged,
    this.showAddAction = false,
    this.dashboard = DashboardPreferences.defaults,
    this.follows = const QuotaFollowPreferences(),
    this.hideProviderAliases = false,
  });

  final RemoteInstance? instance;
  final List<RemoteInstance> instances;
  final RouteMonitorState routeState;
  final UsageSummary? summary;
  final List<ProviderQuota> quotas;
  final DateTime? quotaObservedAt;
  final bool isSynchronizing;
  final bool isStale;
  final DateTime? lastUpdatedAt;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onRouteSelected;
  final VoidCallback onAddGateway;
  final VoidCallback? onOpenRecentRoutes;
  final ValueChanged<String>? onSelectGateway;
  final VoidCallback? onManageGateways;
  final VoidCallback? onQuotas;
  final VoidCallback? onOpenUsage;
  final UsageTrendCard? trendCard;
  final UsageTrend? trend;
  final UsageTrendPeriod trendPeriod;
  final UsageTrendSplit trendSplit;
  final UsageTrendMetric trendMetric;
  final UsageTrendChartStyle trendChartStyle;
  final bool isTrendLoading;
  final Object? trendError;
  final ValueChanged<UsageTrendPeriod>? onTrendPeriodChanged;
  final ValueChanged<UsageTrendSplit>? onTrendSplitChanged;
  final ValueChanged<UsageTrendMetric>? onTrendMetricChanged;
  final ValueChanged<UsageTrendChartStyle>? onTrendChartStyleChanged;
  final Future<void> Function()? onTrendRefresh;
  final Map<String, String> trendFilters;
  final ValueChanged<Map<String, String>>? onTrendFiltersChanged;
  final int trendRefreshSeconds;
  final ValueChanged<int>? onTrendRefreshSecondsChanged;
  final bool showAddAction;
  final DashboardPreferences dashboard;
  final QuotaFollowPreferences follows;
  final bool hideProviderAliases;

  @override
  Widget build(BuildContext context) {
    if (instance == null) return _GatewayEmptyState(onAddGateway: onAddGateway);
    final active = routeState.activeRoutes.values.toList()
      ..sort((a, b) {
        final left = a.current.time;
        final right = b.current.time;
        if (left == null || right == null) return 0;
        return right.compareTo(left);
      });
    final moduleContent = <DashboardModule, List<Widget>>{
      DashboardModule.activeRoutes: [
        _SectionHeading(
          title: AppCopy.active,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _CountIndicator(routeState.activeCount),
              if (onOpenRecentRoutes != null) ...[
                const SizedBox(width: 10),
                TextButton.icon(
                  onPressed: onOpenRecentRoutes,
                  icon: const Icon(Icons.history_rounded, size: 17),
                  label: const Text('最近路由'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(0, 36),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _RouteCards(
          key: ValueKey((instance!.id, instance!.secretVersion)),
          active: active,
          recent: routeState.recentRoutes,
          onSelected: onRouteSelected,
        ),
      ],
      DashboardModule.tokenUsage: [
        trendCard ??
            UsageTrendCard(
              key: ValueKey(
                'usage-trend:${instance!.id}:${instance!.secretVersion}',
              ),
              trend: trend,
              period: trendPeriod,
              split: trendSplit,
              metric: trendMetric,
              chartStyle: trendChartStyle,
              isLoading: isTrendLoading,
              error: trendError,
              summaryFallback: summary,
              onOpenUsage: onOpenUsage,
              onPeriodChanged: onTrendPeriodChanged ?? (_) {},
              onSplitChanged: onTrendSplitChanged ?? (_) {},
              onMetricChanged: onTrendMetricChanged ?? (_) {},
              onChartStyleChanged: onTrendChartStyleChanged ?? (_) {},
              onRefresh: onTrendRefresh ?? onRefresh,
              filters: trendFilters,
              onFiltersChanged: onTrendFiltersChanged,
              refreshSeconds: trendRefreshSeconds,
              onRefreshSecondsChanged: onTrendRefreshSecondsChanged,
            ),
      ],
      DashboardModule.quotas: [
        QuotaReadings(
          quotas: quotas,
          observedAt: quotaObservedAt,
          gatewayId: instance!.id,
          follows: follows,
          isStale: isStale,
          hideProviderAliases: hideProviderAliases,
          onRowTap: onQuotas,
        ),
        if (onQuotas != null && quotas.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: onQuotas, child: const Text('全部额度窗口')),
          ),
      ],
    };
    final visibleModules = dashboard.order
        .where(dashboard.isVisible)
        .toList(growable: false);
    return RefreshIndicator.adaptive(
      onRefresh: onRefresh,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          // A sliver correction has no scroll-end event. Persist the corrected
          // offset too, so returning from the usage tab restores the same view.
          if (notification.depth == 0) {
            final context = notification.context;
            PageStorage.maybeOf(context)
                ?.writeState(context, notification.metrics.pixels);
          }
          return false;
        },
        child: CustomScrollView(
          key: PageStorageKey(
            'monitor:${instance!.id}:${instance!.secretVersion}',
          ),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: _MonitorMasthead(
                  instance: instance!,
                  instances: instances,
                  isStale: isStale,
                  isSynchronizing: isSynchronizing,
                  lastUpdatedAt: lastUpdatedAt,
                  onSelectGateway: onSelectGateway,
                  onAddGateway: onAddGateway,
                  onManageGateways: onManageGateways,
                  showAddAction: showAddAction,
                ),
              ),
            ),
            // The dashboard has only three modules. Lay them out independently so
            // a burst of routes cannot evict the chart (and its reading state).
            for (final module in visibleModules)
              if (module == DashboardModule.activeRoutes)
                _RouteSliver(
                  key: ValueKey(module),
                  child: _DashboardSection(children: moduleContent[module]!),
                )
              else
                SliverToBoxAdapter(
                  key: ValueKey(module),
                  child: _DashboardSection(children: moduleContent[module]!),
                ),
            const SliverToBoxAdapter(child: SizedBox(height: 28)),
          ],
        ),
      ),
    );
  }
}

class _DashboardSection extends StatelessWidget {
  const _DashboardSection({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 26, 20, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class _RouteSliver extends SliverToBoxAdapter {
  const _RouteSliver({super.key, super.child});

  @override
  RenderSliverToBoxAdapter createRenderObject(BuildContext context) =>
      _RenderRouteSliver();
}

class _RenderRouteSliver extends RenderSliverToBoxAdapter {
  double? _extent;

  @override
  void performLayout() {
    super.performLayout();
    final previous = _extent;
    final current = _extent = geometry!.scrollExtent;
    // The reader has scrolled past the routes. Correct before paint, including
    // each intermediate frame of retries and returning flights. A post-frame
    // jump would first paint the displaced content and interrupt a drag.
    if (previous != null &&
        previous != current &&
        constraints.scrollOffset >= previous) {
      geometry = SliverGeometry(scrollOffsetCorrection: current - previous);
    }
  }
}

class _MonitorMasthead extends StatelessWidget {
  const _MonitorMasthead({
    required this.instance,
    required this.instances,
    required this.isStale,
    required this.isSynchronizing,
    required this.lastUpdatedAt,
    required this.onSelectGateway,
    required this.onAddGateway,
    required this.onManageGateways,
    required this.showAddAction,
  });

  final RemoteInstance instance;
  final List<RemoteInstance> instances;
  final bool isStale;
  final bool isSynchronizing;
  final DateTime? lastUpdatedAt;
  final ValueChanged<String>? onSelectGateway;
  final VoidCallback onAddGateway;
  final VoidCallback? onManageGateways;
  final bool showAddAction;

  void _openSwitcher(BuildContext context) {
    if (onSelectGateway == null || instances.isEmpty) {
      onManageGateways?.call();
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final palette = MagpieColors.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '切换网关',
                        style: Theme.of(sheetContext).textTheme.titleMedium,
                      ),
                    ),
                    if (onManageGateways != null)
                      TextButton(
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          onManageGateways!();
                        },
                        child: const Text('设置与诊断'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final gateway in instances)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: Icon(
                      gateway.id == instance.id
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: gateway.id == instance.id
                          ? palette.violet
                          : palette.secondary,
                    ),
                    title: Text(gateway.name),
                    subtitle: Text(
                      gateway.address,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      if (gateway.id != instance.id) {
                        onSelectGateway!(gateway.id);
                      }
                    },
                  ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    onAddGateway();
                  },
                  icon: const Icon(Icons.add_rounded),
                  label: const Text(AppCopy.addGateway),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 46),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    final status = isStale
        ? AppCopy.gatewayOffline
        : isSynchronizing
        ? AppCopy.reconnecting
        : AppCopy.connected;
    final statusColor = isStale || isSynchronizing
        ? palette.amber
        : palette.green;
    final canSwitch = onSelectGateway != null || onManageGateways != null;
    return Row(
      children: [
        Expanded(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: canSwitch ? () => _openSwitcher(context) : null,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppCopy.productName,
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 7,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: statusColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        Text(
                          status,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: statusColor,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text('·', style: theme.textTheme.bodySmall),
                        Text(instance.name, style: theme.textTheme.bodySmall),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      lastUpdatedAt == null
                          ? '等待首次读取'
                          : '更新于 ${formatRelativeTime(lastUpdatedAt!)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.quiet,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (canSwitch)
          IconButton(
            onPressed: () => _openSwitcher(context),
            tooltip: showAddAction ? '添加网关' : '切换网关',
            icon: const Icon(Icons.swap_horiz_rounded, size: 23),
            style: IconButton.styleFrom(
              foregroundColor: palette.secondary,
              backgroundColor: theme.colorScheme.surface,
              minimumSize: const Size(48, 48),
            ),
          ),
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 17),
      ),
      const Spacer(),
      ?trailing,
    ],
  );
}

class _CountIndicator extends StatelessWidget {
  const _CountIndicator(this.count);
  final int count;

  @override
  Widget build(BuildContext context) => Text(
    count.toString().padLeft(2, '0'),
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: MagpieColors.of(context).violet,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

class _IdleLine extends StatelessWidget {
  const _IdleLine();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(Icons.horizontal_rule_rounded, color: palette.quiet, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppCopy.idle, style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(AppCopy.noActiveRoutes, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RouteCards extends StatefulWidget {
  const _RouteCards({
    super.key,
    required this.active,
    required this.recent,
    required this.onSelected,
  });
  final List<ObservedRoute> active, recent;
  final ValueChanged<String> onSelected;

  @override
  State<_RouteCards> createState() => _RouteCardsState();
}

class _RouteCardsState extends State<_RouteCards> {
  // request_finished moves the route into recent immediately. Keep its keyed
  // card until the incoming reply lands, without changing the live count.
  final _returning = <String>{};

  // Keep outgoing cards in their old slots while they close. Resizing an
  // already empty column would leave a blank region above the chart.
  final _leaving = <String?>{};
  late List<({ObservedRoute? route, bool compact})> _slots = _currentSlots();
  bool _initial = true;
  bool _animate = false;

  List<({ObservedRoute? route, bool compact})> _currentSlots() {
    final cards = [
      ...widget.active,
      ...widget.recent.where((r) => _returning.contains(r.current.id)),
    ];
    return [
      if (cards.isEmpty) (route: null, compact: false),
      for (final (i, route) in cards.indexed) (route: route, compact: i != 0),
    ];
  }

  void _syncSlots() {
    final next = _currentSlots();
    _leaving.clear();
    if (_animate) {
      final ids = next.map((slot) => slot.route?.current.id).toSet();
      for (final (index, slot) in _slots.indexed) {
        final id = slot.route?.current.id;
        if (ids.contains(id)) continue;
        _leaving.add(id);
        next.insert(index.clamp(0, next.length), slot);
      }
    }
    _slots = next;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Re-enabling motion remounts the tweens for existing slots. Start them
    // at full height, just as on the first frame of the dashboard.
    if (!_animate) _initial = true;
    _animate =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (!_animate) _syncSlots();
  }

  @override
  void didUpdateWidget(_RouteCards oldWidget) {
    super.didUpdateWidget(oldWidget);
    _initial = false;
    final completed = widget.recent
        .where((r) => r.current.phase == 'done')
        .map((r) => r.current.id)
        .toSet();
    _returning.addAll(oldWidget.active.map((r) => r.current.id));
    _returning.retainAll(completed);
    _returning.removeAll(widget.active.map((r) => r.current.id));
    _syncSlots();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [for (final slot in _slots) _slot(slot.route, slot.compact)],
  );

  Widget _slot(ObservedRoute? route, bool compact) {
    final id = route?.current.id;
    final leaving = _leaving.contains(id);
    final child = route == null
        ? const _IdleLine()
        : _RouteCard(
            route: route,
            compact: compact,
            onTap: () => widget.onSelected(route.current.id),
            onFinished: () {
              if (_returning.remove(id)) setState(_syncSlots);
            },
          );
    if (!_animate) return KeyedSubtree(key: ValueKey(id), child: child);
    const duration = Duration(milliseconds: 220);
    return TweenAnimationBuilder<double>(
      key: ValueKey(id),
      tween: Tween(begin: _initial ? 1 : 0, end: leaving ? 0 : 1),
      duration: duration,
      curve: Curves.easeInOut,
      onEnd: () {
        if (_leaving.remove(id)) {
          setState(
            () => _slots.removeWhere((slot) => slot.route?.current.id == id),
          );
        }
      },
      builder: (context, value, child) => ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: value,
          child: child,
        ),
      ),
      child: IgnorePointer(
        ignoring: leaving,
        child: AnimatedSize(
          duration: duration,
          alignment: Alignment.topCenter,
          curve: Curves.easeInOut,
          child: child,
        ),
      ),
    );
  }
}

class _RouteCard extends StatelessWidget {
  const _RouteCard({
    required this.route,
    required this.compact,
    required this.onTap,
    required this.onFinished,
  });
  final ObservedRoute route;
  final bool compact;
  final VoidCallback onTap, onFinished;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: compact ? 8 : 0),
    child: Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (compact)
                Text(
                  route.current.agent,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w500),
                ),
              RouteAttemptPath(
                key: ValueKey(route.current.id),
                route: route,
                compact: compact,
                // The slot also resizes the compact heading.
                animateSize: false,
                onFlightFinished: onFinished,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class QuotaReadings extends StatelessWidget {
  const QuotaReadings({
    super.key,
    required this.quotas,
    required this.observedAt,
    required this.isStale,
    this.expanded = false,
    this.gatewayId,
    this.follows = const QuotaFollowPreferences(),
    this.hideProviderAliases = false,
    this.onRowTap,
  });
  final List<ProviderQuota> quotas;
  final DateTime? observedAt;
  final bool isStale;
  final bool expanded;
  final String? gatewayId;
  final QuotaFollowPreferences follows;
  final bool hideProviderAliases;
  final VoidCallback? onRowTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    final gateway = gatewayId;
    final watchedIds = gateway == null
        ? const <String>{}
        : follows.forGateway(gateway);
    final watched = <ProviderQuota>{
      if (gateway != null && watchedIds.isNotEmpty)
        for (final q in quotas)
          if (follows.isFollowed(gateway, q)) q,
    };
    final suppliers = _quotaSuppliers(quotas);
    final summaries =
        <
          ({
            String provider,
            String title,
            List<_QuotaReading> readings,
            bool followed,
          })
        >[];
    if (!expanded) {
      for (final supplier in suppliers) {
        final matching = supplier.quotas.where(watched.contains).toList();
        final candidates = matching.isEmpty ? supplier.quotas : matching;
        final readings = <_QuotaReading>[
          for (final quota in candidates) ..._quotaReadings(quota),
        ];
        if (readings.isEmpty) continue;
        summaries.add((
          provider: supplier.id,
          title: _quotaSupplierName(supplier.quotas.first, hideProviderAliases),
          readings: _orderedSummaryReadings(readings),
          followed: matching.isNotEmpty,
        ));
      }
      summaries.sort(
        (a, b) => a.followed == b.followed
            ? _compareQuotaTextOrder(a.provider, b.provider)
            : (a.followed ? -1 : 1),
      );
    }
    final sections = expanded && watched.isNotEmpty
        ? [
            (
              title: '已关注',
              suppliers: _quotaSuppliers(
                quotas.where(watched.contains).toList(),
              ),
            ),
            (
              title: '其他额度',
              suppliers: _quotaSuppliers(
                quotas.where((q) => !watched.contains(q)).toList(),
              ),
            ),
          ]
        : [(title: '', suppliers: suppliers)];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: _SectionHeading(title: AppCopy.quotas)),
            if (isStale)
              Text(
                '读数可能已过期',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.amber,
                ),
              )
            else if (observedAt != null)
              Text(
                '读取于 ${formatRelativeTime(observedAt!)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.quiet,
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (suppliers.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text('远端没有可用额度读数', style: theme.textTheme.bodySmall),
          )
        else if (!expanded)
          Material(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              onTap: onRowTap,
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Column(
                  children: [
                    for (var index = 0; index < summaries.length; index++) ...[
                      if (index > 0)
                        Divider(height: 1, color: theme.dividerColor),
                      _QuotaSupplierSummaryRow(
                        provider: summaries[index].provider,
                        title: summaries[index].title,
                        readings: summaries[index].readings,
                        hideProviderAlias: hideProviderAliases,
                        followed: summaries[index].followed,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          )
        else
          for (final section in sections) ...[
            if (section.title.isNotEmpty && section.suppliers.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 15),
                child: Text(section.title, style: theme.textTheme.titleMedium),
              ),
            for (final supplier in section.suppliers)
              _QuotaSupplierCard(
                supplier: supplier,
                hideProviderAliases: hideProviderAliases,
              ),
          ],
      ],
    );
  }
}

class _QuotaSupplierGroup {
  _QuotaSupplierGroup(this.id);

  final String id;
  final List<ProviderQuota> quotas = [];
}

class _QuotaAccountGroup {
  _QuotaAccountGroup(this.id, this.quota);

  final String id;
  final ProviderQuota quota;
  final List<_QuotaPoolGroup> pools = [];
  final List<_QuotaReading> unpooled = [];
}

class _QuotaPoolGroup {
  _QuotaPoolGroup(this.pool);

  final String pool;
  final List<_QuotaReading> readings = [];
}

class _QuotaReading {
  _QuotaReading(this.quota, this.window, {String? pool, String? label})
    : pool = pool ?? window.pool,
      label = label ?? _poolWindowLabel(window);

  final ProviderQuota quota;
  final QuotaWindow window;
  final String? pool;
  final String label;

  String get summaryLabel => pool == null
      ? window.name
      : label.isEmpty
      ? pool!
      : '$pool · $label';
}

List<_QuotaSupplierGroup> _quotaSuppliers(List<ProviderQuota> quotas) {
  final suppliers = <String, _QuotaSupplierGroup>{};
  for (final quota in quotas) {
    if (quota.windows.isEmpty) continue;
    final id = quota.provider.trim().isEmpty
        ? quota.name.trim()
        : quota.provider.trim();
    if (id.isEmpty) continue;
    suppliers.putIfAbsent(id, () => _QuotaSupplierGroup(id)).quotas.add(quota);
  }
  final ordered = suppliers.values.toList()
    ..sort((left, right) => _compareQuotaTextOrder(left.id, right.id));
  return ordered;
}

List<_QuotaAccountGroup> _quotaAccounts(_QuotaSupplierGroup supplier) {
  final accounts = <String, _QuotaAccountGroup>{};
  for (final quota in supplier.quotas) {
    final id = _quotaAccountIdentity(quota);
    final group = accounts.putIfAbsent(id, () => _QuotaAccountGroup(id, quota));
    for (final reading in _quotaReadings(quota)) {
      final pool = reading.pool?.trim();
      if (pool == null || pool.isEmpty) {
        group.unpooled.add(reading);
        continue;
      }
      var poolGroup = group.pools.cast<_QuotaPoolGroup?>().firstWhere(
        (entry) => entry!.pool == pool,
        orElse: () => null,
      );
      if (poolGroup == null) {
        poolGroup = _QuotaPoolGroup(pool);
        group.pools.add(poolGroup);
      }
      poolGroup.readings.add(reading);
    }
  }
  final ordered = accounts.values.toList()
    ..sort((left, right) => _compareQuotaTextOrder(left.id, right.id));
  for (final account in ordered) {
    final isAgy = _isAgyQuota(account.quota);
    account.pools.sort(
      (left, right) =>
          _compareQuotaPoolOrder(left.pool, right.pool, isAgy: isAgy),
    );
    account.unpooled.sort(_compareQuotaEntryOrder);
    for (final pool in account.pools) {
      pool.readings.sort(_compareQuotaEntryOrder);
    }
  }
  return ordered;
}

String _quotaAccountIdentity(ProviderQuota quota) {
  // Match the stable provider/source/account identity used by quota follows.
  // A gateway-provided pin distinguishes accounts whose display names or
  // emails happen to be the same.
  return jsonEncode(QuotaFollowPreferences.accountIdentityParts(quota));
}

bool _isAgyQuota(ProviderQuota quota) =>
    _agyProvider.hasMatch(quota.provider) || _agyProvider.hasMatch(quota.name);

final _agyProvider = RegExp(
  r'(?:^|[^a-z0-9])(?:agy|antigravity)(?:$|[^a-z0-9])',
  caseSensitive: false,
);
final _agyPoolLabel = RegExp(
  r'^(?:gemini|claude\s*(?:&|/|and|\+)\s*(?:gpt(?:-oss)?|codex))(?: models)?$',
  caseSensitive: false,
);
final _agyModel = RegExp(
  r'(?:^|[ /:_-])(gemini|claude|gpt|codex|opus|sonnet|haiku)(?=$|[^a-z])',
  caseSensitive: false,
);

String? _agyFamily(String name) {
  final match = _agyModel.firstMatch(name);
  if (match == null) return null;
  return match[1]!.toLowerCase() == 'gemini' ? 'Gemini' : 'Claude & GPT';
}

// Magpie's GUI has familyWindows in addition to poolWindows. The gateway's
// QuotaSpan omits model/family, even when it sends a model without a pool.
List<_QuotaReading> _agyReadings(ProviderQuota quota) {
  final others = <_QuotaReading>[];
  final shared = <(String, String), _QuotaReading>{};
  final models = <QuotaWindow>[];
  final pools = <String>{};
  for (final w in quota.windows) {
    if (w.lane.isNotEmpty || w.textOnly || w.unlimited) {
      others.add(_QuotaReading(quota, w));
      continue;
    }
    final parts = w.name.split(' · ');
    final label = parts.last.trim();
    final period = _quotaWindowPeriodLabel(label);
    final prefix = parts.length == 2 ? parts.first.trim() : null;
    final familyLabel = prefix != null && _agyPoolLabel.hasMatch(prefix);
    final pool = w.pool ?? (familyLabel ? _agyFamily(prefix) : null);
    // A model may have a period suffix of its own. Only a pool heading or
    // a bare period identifies an aggregate, even if the model has a pool.
    if (pool != null &&
        period != null &&
        (prefix == null
            ? _agyFamily(label) == null
            : prefix == pool || familyLabel)) {
      pools.add(pool);
      shared[(pool, period)] = _QuotaReading(
        quota,
        w,
        pool: pool,
        label: label,
      );
    } else {
      models.add(w);
    }
  }

  final fallback = <(String, String), _QuotaReading>{};
  for (final w in models) {
    final family = _agyFamily(w.pool ?? '') ?? _agyFamily(w.name);
    if (family == null) {
      others.add(_QuotaReading(quota, w));
      continue;
    }
    // Keep a separately reported model pool (e.g. Gemini 4 Argon). A
    // model's own name alone does not establish a separate allowance.
    final pool = pools.contains(w.pool)
        ? w.pool!
        : pools.firstWhere(
            (p) => !p.contains(RegExp(r'\d')) && _agyFamily(p) == family,
            orElse: () => family,
          );
    final named = _quotaWindowPeriodLabel(w.name);
    // As in PooledWindows, a model without a span reports its short
    // window. A reset that matches a reported week belongs to that week.
    final matching = shared.entries
        .where(
          (entry) =>
              entry.key.$1 == pool &&
              w.resetAt != null &&
              w.resetAt == entry.value.window.resetAt,
        )
        .firstOrNull;
    final period = named ?? matching?.key.$2 ?? '5h';
    final key = (pool, period);
    if (shared.containsKey(key)) continue;
    final reading = _QuotaReading(
      quota,
      w,
      pool: pool,
      label: named ?? (pools.contains(pool) ? '5 小时' : ''),
    );
    final previous = fallback[key];
    if (previous == null || _compareQuotaReadings(reading, previous) < 0) {
      fallback[key] = reading;
    }
  }
  return [...shared.values, ...fallback.values, ...others];
}

List<_QuotaReading> _quotaReadings(ProviderQuota quota) {
  if (_isAgyQuota(quota)) {
    return _agyReadings(quota);
  }
  final readings = <_QuotaReading>[];
  final pooled = <String, List<_QuotaReading>>{};
  final poolPeriods = <String, Set<String>>{};
  final modelReadings = <(String, String), _QuotaReading>{};

  for (final window in quota.windows) {
    final pool = window.pool?.trim();
    final reading = _QuotaReading(quota, window);
    if (pool == null || pool.isEmpty) {
      readings.add(reading);
      continue;
    }
    final period = _quotaWindowPeriod(quota, window);
    if (_isPoolWindow(window, pool)) {
      pooled.putIfAbsent(pool, () => []).add(reading);
      poolPeriods.putIfAbsent(pool, () => {}).add(period);
      continue;
    }
    final key = (pool, period);
    final previous = modelReadings[key];
    if (previous == null || _compareQuotaReadings(reading, previous) < 0) {
      modelReadings[key] = reading;
    }
  }

  for (final poolReadings in pooled.values) {
    readings.addAll(poolReadings);
  }
  for (final entry in modelReadings.entries) {
    final pool = entry.key.$1;
    final period = entry.key.$2;
    if (poolPeriods[pool]?.contains(period) != true) {
      readings.add(entry.value);
    }
  }
  return readings;
}

bool _isPoolWindow(QuotaWindow window, String pool) {
  final prefix = '$pool · ';
  return window.name.startsWith(prefix) ||
      window.aside && _quotaWindowPeriodLabel(window.name) != null;
}

String _quotaWindowPeriod(ProviderQuota quota, QuotaWindow window) {
  final label = _poolWindowLabel(window);
  final named = _quotaWindowPeriodLabel(label);
  if (named != null) return named;
  final readAt = quota.readAt ?? quota.asOf;
  final resetAt = window.resetAt;
  if (readAt != null && resetAt != null) {
    final remaining = resetAt.difference(readAt);
    if (remaining > Duration.zero && remaining <= const Duration(days: 1)) {
      return '5h';
    }
    if (remaining > const Duration(days: 1) &&
        remaining <= const Duration(days: 14)) {
      return '7d';
    }
    if (remaining > const Duration(days: 14) &&
        remaining <= const Duration(days: 45)) {
      return '30d';
    }
    if (remaining > const Duration(days: 45) &&
        remaining <= const Duration(days: 100)) {
      return '90d';
    }
  }
  return 'other';
}

String? _quotaWindowPeriodLabel(String label) {
  final localized = RegExp(r'(\d+)\s*(小时|天)').firstMatch(label);
  if (localized != null) {
    return '${localized[1]}${localized[2] == '小时' ? 'h' : 'd'}';
  }
  if (label == '每周' || label == '本周') return '7d';
  final hours = RegExp(
    r'\b(\d+)\s*(?:hours?|hrs?|h)\b',
    caseSensitive: false,
  ).firstMatch(label);
  if (hours != null) return '${hours.group(1)}h';
  final days = RegExp(
    r'\b(\d+)\s*(?:days?|d)\b',
    caseSensitive: false,
  ).firstMatch(label);
  if (days != null) return '${days.group(1)}d';
  final weeks = RegExp(
    r'\b(\d+)\s*(?:weeks?|w)\b',
    caseSensitive: false,
  ).firstMatch(label);
  if (weeks != null) return '${int.parse(weeks.group(1)!) * 7}d';
  final months = RegExp(
    r'\b(\d+)\s*(?:months?|mo)\b',
    caseSensitive: false,
  ).firstMatch(label);
  if (months != null) return '${int.parse(months.group(1)!) * 30}d';
  if (RegExp(r'\b(?:weekly|week)\b', caseSensitive: false).hasMatch(label)) {
    return '7d';
  }
  return null;
}

String _poolWindowLabel(QuotaWindow window) {
  final prefix = '${window.pool} · ';
  return window.name.startsWith(prefix)
      ? window.name.substring(prefix.length)
      : window.name;
}

int _compareQuotaReadings(_QuotaReading left, _QuotaReading right) {
  final a = left.window.remainingPercent;
  final b = right.window.remainingPercent;
  if (a == null) return b == null ? 0 : 1;
  if (b == null) return -1;
  return a.compareTo(b);
}

int _compareQuotaPoolOrder(String left, String right, {required bool isAgy}) {
  if (isAgy) {
    final leftFamily = _agyFamily(left);
    final rightFamily = _agyFamily(right);
    final leftOrder = switch (leftFamily) {
      'Gemini' => 0,
      'Claude & GPT' => 1,
      _ => 2,
    };
    final rightOrder = switch (rightFamily) {
      'Gemini' => 0,
      'Claude & GPT' => 1,
      _ => 2,
    };
    if (leftOrder != rightOrder) return leftOrder.compareTo(rightOrder);
  }
  return _compareQuotaTextOrder(left, right);
}

int _compareQuotaEntryOrder(_QuotaReading left, _QuotaReading right) {
  final leftAgy = _isAgyQuota(left.quota);
  final rightAgy = _isAgyQuota(right.quota);
  final isAgy = leftAgy || rightAgy;
  final leftPool = left.pool?.trim() ?? '';
  final rightPool = right.pool?.trim() ?? '';
  if (leftPool.isEmpty != rightPool.isEmpty) {
    return leftPool.isEmpty ? 1 : -1;
  }
  if (leftPool.isNotEmpty) {
    final poolOrder = _compareQuotaPoolOrder(leftPool, rightPool, isAgy: isAgy);
    if (poolOrder != 0) return poolOrder;
  }

  final leftLabel = left.label.trim();
  final rightLabel = right.label.trim();
  final leftPeriod = _quotaWindowPeriodLabel(leftLabel);
  final rightPeriod = _quotaWindowPeriodLabel(rightLabel);
  final periodOrder = _compareQuotaPeriods(leftPeriod, rightPeriod);
  if (periodOrder != 0) return periodOrder;

  final labelOrder = _compareQuotaTextOrder(leftLabel, rightLabel);
  if (labelOrder != 0) return labelOrder;
  final nameOrder = _compareQuotaTextOrder(left.window.name, right.window.name);
  if (nameOrder != 0) return nameOrder;
  final laneOrder = _compareQuotaTextOrder(left.window.lane, right.window.lane);
  if (laneOrder != 0) return laneOrder;
  if (left.window.aside != right.window.aside) {
    return left.window.aside ? 1 : -1;
  }
  if (left.window.textOnly != right.window.textOnly) {
    return left.window.textOnly ? 1 : -1;
  }
  if (left.window.unlimited != right.window.unlimited) {
    return left.window.unlimited ? 1 : -1;
  }
  return 0;
}

int _compareQuotaTextOrder(String left, String right) {
  final normalizedLeft = left.trim();
  final normalizedRight = right.trim();
  final caseInsensitiveOrder = normalizedLeft.toLowerCase().compareTo(
    normalizedRight.toLowerCase(),
  );
  return caseInsensitiveOrder != 0
      ? caseInsensitiveOrder
      : normalizedLeft.compareTo(normalizedRight);
}

int _compareQuotaPeriods(String? left, String? right) {
  int order(String? period) {
    if (period == null) return 1 << 30;
    final match = RegExp(r'^(\d+)(h|d)$').firstMatch(period);
    if (match == null) return 1 << 29;
    final amount = int.parse(match[1]!);
    return match[2] == 'd' ? amount * 24 : amount;
  }

  final leftOrder = order(left);
  final rightOrder = order(right);
  if (leftOrder != rightOrder) return leftOrder.compareTo(rightOrder);
  return (left ?? '').compareTo(right ?? '');
}

String _quotaSupplierName(ProviderQuota quota, bool hideAccount) {
  final name = quota.name.trim();
  if (name.isEmpty ||
      hideAccount && name == quota.account.trim() ||
      RegExp(r'[^\s·<>]+@[^\s·<>]+').hasMatch(name)) {
    return quota.provider.isEmpty ? '供应商' : quota.provider;
  }
  return name;
}

String _quotaAccountName(ProviderQuota quota, bool hideProviderAlias) {
  final account = quota.account.trim();
  if (account.isEmpty || account == quota.name.trim()) return '账号';
  return hideProviderAlias ? '账号已隐藏' : account;
}

String _remainingLabel(QuotaWindow window) {
  if (window.unlimited) return '不限量';
  if (window.textOnly) return window.display ?? '—';
  final remaining = window.remainingPercent;
  return remaining == null ? AppCopy.unknownQuota : '${remaining.round()}%';
}

class _QuotaSupplierCard extends StatelessWidget {
  const _QuotaSupplierCard({
    required this.supplier,
    required this.hideProviderAliases,
  });

  final _QuotaSupplierGroup supplier;
  final bool hideProviderAliases;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accounts = _quotaAccounts(supplier);
    final heading = Row(
      children: [
        if (providerIconSpec(supplier.id) != null) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, right: 6),
            child: ProviderBadgeIcon(provider: supplier.id, size: 16),
          ),
        ],
        Expanded(
          child: _QuotaGroupHeading(
            _quotaSupplierName(supplier.quotas.first, hideProviderAliases),
          ),
        ),
      ],
    );

    if (accounts.length > 1) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: heading,
            ),
            for (var index = 0; index < accounts.length; index++)
              _QuotaAccountCard(
                cardKey: ValueKey('quota-account-card-$index'),
                title: _quotaAccountName(
                  accounts[index].quota,
                  hideProviderAliases,
                ),
                children: _quotaAccountDetails(accounts[index]),
              ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading,
          for (final account in accounts) ...[
            _QuotaGroupHeading(
              _quotaAccountName(account.quota, hideProviderAliases),
              level: 1,
            ),
            ..._quotaAccountDetails(account),
          ],
        ],
      ),
    );
  }
}

List<Widget> _quotaAccountDetails(_QuotaAccountGroup account) => [
  _AccountQuotaObservation(account.quota),
  for (final pool in account.pools) ...[
    _QuotaGroupHeading(pool.pool, level: 2),
    for (final entry in pool.readings)
      _QuotaDetailLine(
        window: entry.window,
        title: entry.label.isEmpty ? '模型最低余量' : entry.label,
        showAside: entry.window.aside,
      ),
  ],
  for (final entry in account.unpooled)
    _QuotaDetailLine(
      window: entry.window,
      title: entry.window.name,
      showAside: entry.window.aside,
    ),
];

class _QuotaAccountCard extends StatelessWidget {
  const _QuotaAccountCard({
    required this.cardKey,
    required this.title,
    required this.children,
  });

  final Key cardKey;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: cardKey,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border.all(color: theme.dividerColor, width: 0.75),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (children.isNotEmpty) ...[const SizedBox(height: 3), ...children],
        ],
      ),
    );
  }
}

class _QuotaDetailLine extends StatelessWidget {
  const _QuotaDetailLine({
    required this.window,
    required this.title,
    this.showAside = false,
  });

  final QuotaWindow window;
  final String title;
  final bool showAside;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    final remaining = window.remainingPercent;
    final critical = remaining != null && remaining <= 5;
    final warning = remaining != null && remaining <= 20;
    final color = critical
        ? palette.red
        : warning
        ? palette.amber
        : palette.violet;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  _remainingLabel(window),
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: critical
                        ? palette.red
                        : warning
                        ? palette.amber
                        : null,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          if (remaining != null && !window.unlimited && !window.textOnly) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: (remaining / 100).clamp(0, 1),
                minHeight: 5,
                backgroundColor: theme.dividerColor,
                color: color,
              ),
            ),
            const SizedBox(height: 5),
          ] else
            const SizedBox(height: 5),
          Text(
            [
              if (showAside) '补充额度',
              window.resetAt == null ? '重置时间未知' : _resetLabel(window.resetAt!),
            ].join(' · '),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _QuotaGroupHeading extends StatelessWidget {
  const _QuotaGroupHeading(this.label, {this.level = 0});

  final String label;
  final int level;

  @override
  Widget build(BuildContext context) {
    final palette = MagpieColors.of(context);
    return Padding(
      padding: EdgeInsets.only(top: level == 2 ? 16 : 9, bottom: 3),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style:
            (level == 0
                    ? Theme.of(context).textTheme.titleSmall
                    : Theme.of(context).textTheme.bodySmall)
                ?.copyWith(
                  color: level == 2 ? palette.violet : palette.secondary,
                  fontWeight: level == 0 ? FontWeight.w600 : FontWeight.w500,
                ),
      ),
    );
  }
}

class _AccountQuotaObservation extends StatelessWidget {
  const _AccountQuotaObservation(this.quota);
  final ProviderQuota quota;

  @override
  Widget build(BuildContext context) {
    final readAt = quota.readAt ?? quota.asOf;
    if (readAt == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 12, top: 2, bottom: 4),
      child: Text(
        '上游额度读取于 ${formatRelativeTime(readAt)}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}

List<_QuotaReading> _orderedSummaryReadings(List<_QuotaReading> readings) {
  final accounts = <String, List<_QuotaReading>>{};
  for (final reading in readings) {
    accounts
        .putIfAbsent(_quotaAccountIdentity(reading.quota), () => [])
        .add(reading);
  }
  final ordered = <_QuotaReading>[];
  final accountOrder = accounts.keys.toList()..sort(_compareQuotaTextOrder);
  for (final accountId in accountOrder) {
    final accountReadings = accounts[accountId]!;
    accountReadings.sort(_compareQuotaEntryOrder);
    ordered.addAll(accountReadings);
  }
  return ordered;
}

class _QuotaSupplierSummaryRow extends StatelessWidget {
  const _QuotaSupplierSummaryRow({
    required this.provider,
    required this.title,
    required this.readings,
    required this.hideProviderAlias,
    this.followed = false,
  });

  final String provider;
  final String title;
  final List<_QuotaReading> readings;
  final bool hideProviderAlias;
  final bool followed;

  String? _accountLabel(ProviderQuota quota) {
    final account = quota.account.trim();
    if (account.isEmpty || account == quota.name.trim()) return null;
    return hideProviderAlias ? '账号已隐藏' : account;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accountReadings = <String, List<_QuotaReading>>{};
    for (final reading in readings) {
      accountReadings
          .putIfAbsent(_quotaAccountIdentity(reading.quota), () => [])
          .add(reading);
    }
    final accountIds = accountReadings.keys.toList()
      ..sort(_compareQuotaTextOrder);
    final multipleAccounts = accountIds.length > 1;
    final singleAccountLabel = accountIds.length == 1
        ? _accountLabel(readings.first.quota)
        : null;
    final leftSubtitle = [if (followed) '已关注', ?singleAccountLabel].join(' · ');

    if (multipleAccounts) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (providerIconSpec(provider) != null) ...[
                  ProviderBadgeIcon(provider: provider, size: 14),
                  const SizedBox(width: 5),
                ],
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (followed) ...[
                  const SizedBox(width: 8),
                  Text('已关注', style: theme.textTheme.bodySmall),
                ],
              ],
            ),
            for (var index = 0; index < accountIds.length; index++)
              _QuotaAccountCard(
                cardKey: ValueKey('quota-account-card-$index'),
                title: _quotaAccountName(
                  accountReadings[accountIds[index]]!.first.quota,
                  hideProviderAlias,
                ),
                children: [
                  for (
                    var readingIndex = 0;
                    readingIndex < accountReadings[accountIds[index]]!.length;
                    readingIndex++
                  ) ...[
                    if (readingIndex > 0) const SizedBox(height: 10),
                    _QuotaSummaryBar(
                      reading:
                          accountReadings[accountIds[index]]![readingIndex],
                    ),
                  ],
                ],
              ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.only(top: 1, right: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (providerIconSpec(provider) != null) ...[
                        ProviderBadgeIcon(provider: provider, size: 14),
                        const SizedBox(width: 5),
                      ],
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (leftSubtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      leftSubtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ),
          Expanded(
            flex: 7,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var index = 0; index < readings.length; index++) ...[
                  if (index > 0) const SizedBox(height: 10),
                  _QuotaSummaryBar(reading: readings[index]),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuotaSummaryBar extends StatelessWidget {
  const _QuotaSummaryBar({required this.reading});

  final _QuotaReading reading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    final window = reading.window;
    final remaining = window.remainingPercent;
    final hasProgress =
        remaining != null && !window.unlimited && !window.textOnly;
    final critical = hasProgress && remaining <= 5;
    final warning = hasProgress && remaining <= 20;
    final progressColor = critical
        ? palette.red
        : warning
        ? palette.amber
        : palette.violet;
    final label = [
      reading.summaryLabel,
      if (window.aside) '补充额度',
    ].where((value) => value.isNotEmpty).join(' · ');
    final resetText = window.resetAt == null
        ? '重置时间未知'
        : _resetLabel(window.resetAt!);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _remainingLabel(window),
              style: theme.textTheme.bodySmall?.copyWith(
                color: critical
                    ? palette.red
                    : warning
                    ? palette.amber
                    : theme.colorScheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        if (hasProgress) ...[
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: (remaining / 100).clamp(0, 1),
              minHeight: 4,
              backgroundColor: theme.dividerColor,
              color: progressColor,
            ),
          ),
        ],
        const SizedBox(height: 3),
        Text(
          resetText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
        ),
      ],
    );
  }
}

class _GatewayEmptyState extends StatelessWidget {
  const _GatewayEmptyState({required this.onAddGateway});
  final VoidCallback onAddGateway;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(AppCopy.productName, style: theme.textTheme.titleLarge),
            const SizedBox(height: 34),
            Container(width: 36, height: 2, color: palette.violet),
            const SizedBox(height: 22),
            Text(
              '把远端 Magpie 带到手边',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w500,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '连上网关，查看正在运行的路由、已结算 Token 和套餐余量。',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: palette.secondary,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onAddGateway,
              icon: const Icon(Icons.add_rounded),
              label: const Text(AppCopy.addGateway),
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 48),
                backgroundColor: AppColors.violet,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _resetLabel(DateTime value) {
  final remaining = value.difference(DateTime.now());
  if (remaining.isNegative) return '等待刷新';
  if (remaining.inDays > 0) return '${remaining.inDays} 天后重置';
  if (remaining.inHours > 0) return '${remaining.inHours} 小时后重置';
  if (remaining.inMinutes > 0) return '${remaining.inMinutes} 分钟后重置';
  return '即将重置';
}
