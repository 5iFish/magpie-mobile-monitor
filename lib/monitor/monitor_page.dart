import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../app_copy.dart';
import '../app_theme.dart';
import '../connections/remote_instance.dart';
import 'dashboard_preferences.dart';
import '../routes/route_attempt_path.dart';

import '../routes/route_monitor_state.dart';
import '../usage/usage_models.dart';
import '../usage/quota_follow_preferences.dart';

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
    this.onManageGateways,
    this.onQuotas,
    this.showAddAction = false,
    this.dashboard = DashboardPreferences.defaults,
    this.follows = const QuotaFollowPreferences(),
    this.hideProviderAliases = false,
  });

  final RemoteInstance? instance;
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
  final VoidCallback? onManageGateways;
  final VoidCallback? onQuotas;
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
          trailing: _CountIndicator(routeState.activeCount),
        ),
        const SizedBox(height: 12),
        _RouteCards(
          key: ValueKey(instance!.id),
          active: active,
          recent: routeState.recentRoutes,
          onSelected: onRouteSelected,
        ),
      ],
      DashboardModule.tokenUsage: [
        _TokenReading(summary: summary, isSynchronizing: isSynchronizing),
      ],
      DashboardModule.quotas: [
        QuotaReadings(
          quotas: quotas,
          observedAt: quotaObservedAt,
          gatewayId: instance!.id,
          follows: follows,
          isStale: isStale,
          hideProviderAliases: hideProviderAliases,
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
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            sliver: SliverList.list(
              children: [
                _MonitorMasthead(
                  instance: instance!,
                  isStale: isStale,
                  isSynchronizing: isSynchronizing,
                  lastUpdatedAt: lastUpdatedAt,
                  onManageGateways: onManageGateways,
                  showAddAction: showAddAction,
                ),
                const SizedBox(height: 30),
                for (var index = 0; index < visibleModules.length; index++) ...[
                  if (index > 0) const SizedBox(height: 30),
                  ...moduleContent[visibleModules[index]]!,
                ],
                const SizedBox(height: 28),
                const _BrowserAvailabilityLine(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MonitorMasthead extends StatelessWidget {
  const _MonitorMasthead({
    required this.instance,
    required this.isStale,
    required this.isSynchronizing,
    required this.lastUpdatedAt,
    required this.onManageGateways,
    required this.showAddAction,
  });

  final RemoteInstance instance;
  final bool isStale;
  final bool isSynchronizing;
  final DateTime? lastUpdatedAt;
  final VoidCallback? onManageGateways;
  final bool showAddAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = isStale
        ? AppCopy.gatewayOffline
        : isSynchronizing
        ? AppCopy.reconnecting
        : AppCopy.connected;
    final statusColor = isStale || isSynchronizing
        ? AppColors.amber
        : AppColors.green;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(AppCopy.productName, style: theme.textTheme.titleLarge),
              const SizedBox(height: 10),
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
                    : '更新于 ${_relativeTime(lastUpdatedAt!)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.quiet,
                ),
              ),
            ],
          ),
        ),
        if (onManageGateways != null)
          IconButton(
            onPressed: onManageGateways,
            tooltip: showAddAction ? '添加网关' : '切换网关',
            icon: const Icon(Icons.swap_horiz_rounded, size: 23),
            style: IconButton.styleFrom(
              foregroundColor: AppColors.secondary,
              backgroundColor: Theme.of(context).brightness == Brightness.dark
                  ? AppColors.darkPaper
                  : AppColors.paper,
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
      color: AppColors.violet,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

class _IdleLine extends StatelessWidget {
  const _IdleLine();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.horizontal_rule_rounded,
            color: AppColors.quiet,
            size: 20,
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(AppCopy.idle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(AppCopy.noActiveRoutes, style: theme.textTheme.bodySmall),
            ],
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

  @override
  void didUpdateWidget(_RouteCards oldWidget) {
    super.didUpdateWidget(oldWidget);
    final completed = widget.recent
        .where((r) => r.current.phase == 'done')
        .map((r) => r.current.id)
        .toSet();
    _returning.addAll(oldWidget.active.map((r) => r.current.id));
    _returning.retainAll(completed);
    _returning.removeAll(widget.active.map((r) => r.current.id));
  }

  @override
  Widget build(BuildContext context) {
    final cards = [
      ...widget.active,
      ...widget.recent.where((r) => _returning.contains(r.current.id)),
    ];
    final recent = widget.recent
        .where((r) => !_returning.contains(r.current.id))
        .take(4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (cards.isEmpty) const _IdleLine(),
        for (final (index, route) in cards.indexed)
          _RouteCard(
            key: ValueKey(route.current.id),
            route: route,
            compact: index != 0,
            onTap: () => widget.onSelected(route.current.id),
            onFinished: () =>
                setState(() => _returning.remove(route.current.id)),
          ),
        if (recent.isNotEmpty) ...[
          const SizedBox(height: 28),
          const _SectionHeading(title: '最近请求'),
          const SizedBox(height: 8),
          for (final route in recent)
            _RecentRouteRow(
              route: route,
              onTap: () => widget.onSelected(route.current.id),
            ),
        ],
      ],
    );
  }
}

class _RouteCard extends StatelessWidget {
  const _RouteCard({
    super.key,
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
                onFlightFinished: onFinished,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _TokenReading extends StatelessWidget {
  const _TokenReading({required this.summary, required this.isSynchronizing});
  final UsageSummary? summary;
  final bool isSynchronizing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: _SectionHeading(title: AppCopy.todayTokens)),
            if (isSynchronizing)
              Text(
                AppCopy.syncPending,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.amber,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          summary == null ? '—' : _formatTokens(summary!.allTokens),
          style: theme.textTheme.headlineMedium?.copyWith(
            color: Theme.of(context).brightness == Brightness.dark
                ? Colors.white
                : AppColors.ink,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          semanticsLabel: summary == null
              ? '今日 Token 暂无读数'
              : '今日累计 ${summary!.allTokens} Token',
        ),
        const SizedBox(height: 13),
        if (summary == null)
          Text('连接后显示已结算用量', style: theme.textTheme.bodySmall)
        else
          Wrap(
            spacing: 18,
            runSpacing: 8,
            children: [
              _TokenPart(label: '输入', value: summary!.input),
              _TokenPart(label: '输出', value: summary!.output),
              _TokenPart(
                label: AppCopy.cacheTokens,
                value: summary!.cacheTokens,
              ),
            ],
          ),
      ],
    );
  }
}

class _TokenPart extends StatelessWidget {
  const _TokenPart({required this.label, required this.value});
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$label  ',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        TextSpan(
          text: _formatTokens(value),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: AppColors.ink,
            fontFeatures: const [FontFeature.tabularFigures()],
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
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
  });
  final List<ProviderQuota> quotas;
  final DateTime? observedAt;
  final bool isStale;
  final bool expanded;
  final String? gatewayId;
  final QuotaFollowPreferences follows;
  final bool hideProviderAliases;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gateway = gatewayId;
    final watchedIds = gateway == null
        ? const <String>{}
        : follows.forGateway(gateway);
    final watched = <ProviderQuota>{
      if (gateway != null && watchedIds.isNotEmpty)
        for (final q in quotas)
          if (watchedIds.contains(QuotaFollowPreferences.identity(gateway, q)))
            q,
    };
    final suppliers = _quotaSuppliers(quotas);
    final summaries =
        <
          ({
            String title,
            List<_QuotaReading> readings,
            bool followed,
            _QuotaReading strictest,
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
        final strictest = readings.reduce(
          (best, next) => _compareQuotaReadings(next, best) < 0 ? next : best,
        );
        summaries.add((
          title: _quotaSupplierName(supplier.quotas.first, hideProviderAliases),
          readings: _orderedSummaryReadings(readings),
          followed: matching.isNotEmpty,
          strictest: strictest,
        ));
      }
      summaries.sort(
        (a, b) => a.followed == b.followed
            ? _compareQuotaReadings(a.strictest, b.strictest)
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
                  color: AppColors.amber,
                ),
              )
            else if (observedAt != null)
              Text(
                '读取于 ${_relativeTime(observedAt!)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.quiet,
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (suppliers.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Text('远端没有可用额度读数', style: theme.textTheme.bodySmall),
          )
        else if (!expanded)
          for (var index = 0; index < summaries.length; index++) ...[
            if (index > 0) Divider(height: 1, color: theme.dividerColor),
            _QuotaSupplierSummaryRow(
              title: summaries[index].title,
              readings: summaries[index].readings,
              hideProviderAlias: hideProviderAliases,
              followed: summaries[index].followed,
            ),
          ]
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
  return suppliers.values.toList();
}

List<_QuotaAccountGroup> _quotaAccounts(_QuotaSupplierGroup supplier) {
  final accounts = <String, _QuotaAccountGroup>{};
  for (final quota in supplier.quotas) {
    final account = quota.account.trim();
    final id = jsonEncode([
      quota.provider.trim(),
      quota.kind,
      quota.from,
      account,
      if (account.isEmpty) identityHashCode(quota),
    ]);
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
  for (final account in accounts.values) {
    account.unpooled.sort(_compareQuotaReadings);
    for (final pool in account.pools) {
      pool.readings.sort(_compareQuotaReadings);
    }
  }
  return accounts.values.toList();
}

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
  if (_agyProvider.hasMatch(quota.provider) ||
      _agyProvider.hasMatch(quota.name)) {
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
          _QuotaGroupHeading(
            _quotaSupplierName(supplier.quotas.first, hideProviderAliases),
          ),
          for (final account in _quotaAccounts(supplier)) ...[
            _QuotaGroupHeading(
              _quotaAccountName(account.quota, hideProviderAliases),
              level: 1,
            ),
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
          ],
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
    final remaining = window.remainingPercent;
    final warning = remaining != null && remaining <= 20;
    final color = warning ? AppColors.amber : AppColors.violet;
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
                    color: warning ? AppColors.amber : null,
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
  Widget build(BuildContext context) => Padding(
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
                color: level == 2 ? AppColors.violet : AppColors.secondary,
                fontWeight: level == 0 ? FontWeight.w600 : FontWeight.w500,
              ),
    ),
  );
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
        '上游额度读取于 ${_relativeTime(readAt)}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}

List<_QuotaReading> _orderedSummaryReadings(List<_QuotaReading> readings) {
  final poolOrder = <String, int>{};
  for (final reading in readings) {
    final key = reading.pool?.trim() ?? '';
    poolOrder.putIfAbsent(key, () => poolOrder.length);
  }
  final ordered = List<_QuotaReading>.of(readings);
  ordered.sort((a, b) {
    final groupA = poolOrder[a.pool?.trim() ?? ''] ?? 0;
    final groupB = poolOrder[b.pool?.trim() ?? ''] ?? 0;
    if (groupA != groupB) return groupA.compareTo(groupB);
    return _compareQuotaReadings(a, b);
  });
  return ordered;
}

class _QuotaSupplierSummaryRow extends StatelessWidget {
  const _QuotaSupplierSummaryRow({
    required this.title,
    required this.readings,
    required this.hideProviderAlias,
    this.followed = false,
  });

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
    final accounts = <String>{
      for (final reading in readings)
        if (_accountLabel(reading.quota) != null) reading.quota.account.trim(),
    };
    final multipleAccounts = accounts.length > 1;
    final singleAccountLabel = !multipleAccounts && accounts.length == 1
        ? _accountLabel(readings.first.quota)
        : null;
    final leftSubtitle = [if (followed) '已关注', ?singleAccountLabel].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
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
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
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
                  _QuotaSummaryBar(
                    reading: readings[index],
                    accountLabel: multipleAccounts
                        ? _accountLabel(readings[index].quota)
                        : null,
                  ),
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
  const _QuotaSummaryBar({required this.reading, this.accountLabel});

  final _QuotaReading reading;
  final String? accountLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final window = reading.window;
    final remaining = window.remainingPercent;
    final warning = remaining != null && remaining <= 20;
    final progressColor = warning ? AppColors.amber : AppColors.violet;
    final label = [
      reading.summaryLabel,
      ?accountLabel,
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
                color: warning ? AppColors.amber : theme.colorScheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: remaining == null || window.unlimited || window.textOnly
                ? null
                : (remaining / 100).clamp(0, 1),
            minHeight: 4,
            backgroundColor: theme.dividerColor,
            color: progressColor,
          ),
        ),
        const SizedBox(height: 2),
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

class _RecentRouteRow extends StatelessWidget {
  const _RecentRouteRow({required this.route, required this.onTap});
  final ObservedRoute route;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = route.interrupted
        ? AppColors.quiet
        : route.failed
        ? AppColors.red
        : AppColors.green;
    final result = route.interrupted
        ? AppCopy.requestInterrupted
        : route.failed
        ? '失败'
        : '完成';
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Icon(
              route.interrupted
                  ? Icons.remove_circle_outline_rounded
                  : route.failed
                  ? Icons.error_outline_rounded
                  : Icons.check_circle_outline_rounded,
              color: color,
              size: 18,
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    route.current.agent,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    route.current.model ?? route.current.provider ?? '未提供模型信息',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Text(
              result,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _BrowserAvailabilityLine extends StatelessWidget {
  const _BrowserAvailabilityLine();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Icon(Icons.language_rounded, size: 17, color: AppColors.quiet),
      const SizedBox(width: 9),
      Text(
        AppCopy.browserUnavailable,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );
}

class _GatewayEmptyState extends StatelessWidget {
  const _GatewayEmptyState({required this.onAddGateway});
  final VoidCallback onAddGateway;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(AppCopy.productName, style: theme.textTheme.titleLarge),
            const SizedBox(height: 34),
            Container(width: 36, height: 2, color: AppColors.violet),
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
                color: AppColors.secondary,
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

String _formatTokens(int value) {
  if (value < 1000000) return _grouped(value);
  final millions = value / 1000000;
  return '${millions.toStringAsFixed(millions >= 10 ? 1 : 2)}M';
}

String _grouped(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) buffer.write(',');
    buffer.write(digits[index]);
  }
  return buffer.toString();
}

String _relativeTime(DateTime value) {
  final elapsed = DateTime.now().difference(value);
  if (elapsed.isNegative || elapsed.inSeconds < 5) return '刚刚';
  if (elapsed.inMinutes < 1) return '${elapsed.inSeconds} 秒前';
  if (elapsed.inHours < 1) return '${elapsed.inMinutes} 分钟前';
  if (elapsed.inDays < 1) return '${elapsed.inHours} 小时前';
  return '${elapsed.inDays} 天前';
}

String _resetLabel(DateTime value) {
  final remaining = value.difference(DateTime.now());
  if (remaining.isNegative) return '等待刷新';
  if (remaining.inDays > 0) return '${remaining.inDays} 天后重置';
  if (remaining.inHours > 0) return '${remaining.inHours} 小时后重置';
  if (remaining.inMinutes > 0) return '${remaining.inMinutes} 分钟后重置';
  return '即将重置';
}
