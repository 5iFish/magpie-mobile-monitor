import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_copy.dart';
import '../app_theme.dart';
import '../connections/remote_instance.dart';
import 'agent_visuals.dart';
import 'route_attempt_path.dart';
import 'route_monitor_state.dart';
import '../usage/token_format.dart';
import '../usage/usage_models.dart';

class RouteListPage extends StatefulWidget {
  const RouteListPage({
    super.key,
    required this.instance,
    required this.state,
    required this.ledgerRows,
    required this.isSynchronizing,
    required this.isStale,
    required this.lastSuccessfulReadAt,
    required this.onRouteSelected,
    required this.onRefresh,
    this.onAddGateway,
  });

  final RemoteInstance? instance;
  final RouteMonitorState state;
  final List<UsageLedgerRow> ledgerRows;
  final bool isSynchronizing;
  final bool isStale;
  final DateTime? lastSuccessfulReadAt;
  final ValueChanged<String> onRouteSelected;
  final Future<void> Function() onRefresh;
  final VoidCallback? onAddGateway;

  @override
  State<RouteListPage> createState() => _RouteListPageState();
}

class _RouteListPageState extends State<RouteListPage> {
  static const _allAgents = '全部 Agent';
  static const _allProviders = '全部 Provider';
  static const _allModels = '全部模型';
  static const _allResults = '全部结果';
  static const _processing = '处理中';
  static const _completed = '完成';
  static const _failed = '失败';
  static const _cancelled = '已取消';
  static const _interrupted = '跟踪中断';

  String _agent = _allAgents;
  String _provider = _allProviders;
  String _model = _allModels;
  String _result = _allResults;

  bool get _hasActiveFilters =>
      _agent != _allAgents ||
      _provider != _allProviders ||
      _model != _allModels ||
      _result != _allResults;

  void _resetFilters() {
    setState(() {
      _agent = _allAgents;
      _provider = _allProviders;
      _model = _allModels;
      _result = _allResults;
    });
  }

  Future<void> _pickFilter({
    required String title,
    required String current,
    required List<String> options,
    required ValueChanged<String> onSelected,
  }) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final palette = MagpieColors.of(sheetContext);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.6,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    title,
                    style: Theme.of(sheetContext).textTheme.titleMedium,
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                    children: [
                      for (final option in options)
                        ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          title: Text(
                            option,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: option == current
                              ? Icon(Icons.check_rounded, color: palette.violet)
                              : null,
                          onTap: () => Navigator.pop(sheetContext, option),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (chosen != null && mounted) onSelected(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final activeRoutes = widget.state.activeRoutes.values.toList()
      ..sort(_newestFirst);
    final activeIds = activeRoutes.map((route) => route.current.id).toSet();
    final recentRoutes =
        widget.state.recentRoutes
            .where((route) => !activeIds.contains(route.current.id))
            .toList()
          ..sort(_newestFirst);
    final allRoutes = [...activeRoutes, ...recentRoutes];
    final active = activeRoutes
        .where((route) => _matches(route, active: true))
        .toList();
    final recent = recentRoutes
        .where((route) => _matches(route, active: false))
        .toList();
    final agents =
        allRoutes.map((route) => route.current.agent).toSet().toList()..sort();
    final providers =
        allRoutes
            .map((route) => route.current.provider)
            .whereType<String>()
            .toSet()
            .toList()
          ..sort();
    final models =
        allRoutes
            .map((route) => route.current.model)
            .whereType<String>()
            .toSet()
            .toList()
          ..sort();
    if (!agents.contains(_agent)) _agent = _allAgents;
    if (!providers.contains(_provider)) _provider = _allProviders;
    if (!models.contains(_model)) _model = _allModels;
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppCopy.recentRoutes),
        actions: [
          IconButton(
            tooltip: '刷新路由',
            onPressed: () => unawaited(widget.onRefresh()),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: widget.onRefresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              sliver: SliverToBoxAdapter(
                child: _RouteFreshness(
                  isSynchronizing: widget.isSynchronizing,
                  isStale: widget.isStale,
                  lastSuccessfulReadAt: widget.lastSuccessfulReadAt,
                ),
              ),
            ),
            if (widget.instance == null)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                sliver: SliverToBoxAdapter(
                  child: _NoGatewayCard(
                    message: '添加远端 Magpie 网关后，可查看本机观察到的路由尝试。',
                    onAddGateway: widget.onAddGateway,
                  ),
                ),
              )
            else ...[
              SliverToBoxAdapter(
                child: _buildFilters(agents, providers, models),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 8)),
              _sectionHeading('处理中', active.length),
              if (active.isEmpty)
                _emptySection('当前筛选条件下没有观察到处理中路由')
              else
                _routeRows(active, isActive: true),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                  child: Divider(color: Theme.of(context).dividerColor),
                ),
              ),
              _sectionHeading('本机最近观察', recent.length),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Text(
                    '这里只保留本机最近 20 条已观察记录。断连期间或本地数据清理后可能缺失，不能代表服务器完整历史。已结算请求和 Token 明细以「用量」中的请求账本为准。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
              if (recent.isEmpty)
                _emptySection('当前筛选条件下没有本机最近观察')
              else
                _routeRows(recent, isActive: false),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 26),
                  child: Text(
                    '标记为已取消的观察记录对应 HTTP 499；「跟踪中断」表示本机记录中断，无法据此确认请求结果。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFilters(
    List<String> agents,
    List<String> providers,
    List<String> models,
  ) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
    child: Row(
      children: [
        for (final status in const [
          _allResults,
          _processing,
          _completed,
          _failed,
          _cancelled,
          _interrupted,
        ]) ...[
          ChoiceChip(
            label: Text(status == _allResults ? '全部' : status),
            selected: _result == status,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => setState(() => _result = status),
          ),
          const SizedBox(width: 8),
        ],
        if (agents.isNotEmpty) ...[
          _DropdownFilterChip(
            label: _agent == _allAgents ? 'Agent' : _agent,
            active: _agent != _allAgents,
            onTap: () => _pickFilter(
              title: '按 Agent 筛选',
              current: _agent,
              options: [_allAgents, ...agents],
              onSelected: (value) => setState(() => _agent = value),
            ),
          ),
          const SizedBox(width: 8),
        ],
        if (providers.isNotEmpty) ...[
          _DropdownFilterChip(
            label: _provider == _allProviders ? 'Provider' : _provider,
            active: _provider != _allProviders,
            onTap: () => _pickFilter(
              title: '按 Provider 筛选',
              current: _provider,
              options: [_allProviders, ...providers],
              onSelected: (value) => setState(() => _provider = value),
            ),
          ),
          const SizedBox(width: 8),
        ],
        if (models.isNotEmpty) ...[
          _DropdownFilterChip(
            label: _model == _allModels ? '模型' : _model,
            active: _model != _allModels,
            onTap: () => _pickFilter(
              title: '按模型筛选',
              current: _model,
              options: [_allModels, ...models],
              onSelected: (value) => setState(() => _model = value),
            ),
          ),
          const SizedBox(width: 8),
        ],
        if (_hasActiveFilters)
          ActionChip(
            avatar: const Icon(Icons.close_rounded, size: 16),
            label: const Text('重置'),
            visualDensity: VisualDensity.compact,
            onPressed: _resetFilters,
          ),
      ],
    ),
  );

  bool _matches(ObservedRoute route, {required bool active}) {
    final current = route.current;
    if (_agent != _allAgents && current.agent != _agent) return false;
    if (_provider != _allProviders && current.provider != _provider) {
      return false;
    }
    if (_model != _allModels && current.model != _model) return false;
    return switch (_result) {
      _allResults => true,
      _processing => active,
      _completed =>
        !active && !route.failed && !route.interrupted && !route.cancelled,
      _failed => !active && route.failed,
      _cancelled => !active && route.cancelled,
      _interrupted => !active && route.interrupted,
      _ => true,
    };
  }

  SliverToBoxAdapter _sectionHeading(
    String title,
    int count,
  ) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          Text(count.toString(), style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    ),
  );

  SliverPadding _emptySection(String message) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
    sliver: SliverToBoxAdapter(
      child: Text(message, style: Theme.of(context).textTheme.bodySmall),
    ),
  );

  SliverPadding _routeRows(
    List<ObservedRoute> routes, {
    required bool isActive,
  }) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
    sliver: SliverList.builder(
      itemCount: routes.length,
      itemBuilder: (context, index) {
        final route = routes[index];
        return _RouteRow(
          route: route,
          active: isActive,
          ledgerRows: widget.ledgerRows,
          onTap: () => widget.onRouteSelected(route.current.id),
        );
      },
    ),
  );

  int _newestFirst(ObservedRoute left, ObservedRoute right) {
    final leftTime = left.current.time;
    final rightTime = right.current.time;
    if (leftTime == null || rightTime == null) return 0;
    return rightTime.compareTo(leftTime);
  }
}

class _RouteFreshness extends StatelessWidget {
  const _RouteFreshness({
    required this.isSynchronizing,
    required this.isStale,
    required this.lastSuccessfulReadAt,
  });

  final bool isSynchronizing;
  final bool isStale;
  final DateTime? lastSuccessfulReadAt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    final label = isStale
        ? isSynchronizing
              ? AppCopy.reconnecting
              : '数据可能已过期'
        : isSynchronizing
        ? AppCopy.syncPending
        : lastSuccessfulReadAt == null
        ? '等待首次读取'
        : '观察流已同步';
    final color = isStale || isSynchronizing ? palette.amber : palette.violet;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.sync_rounded, color: color, size: 19),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  lastSuccessfulReadAt == null
                      ? '尚无成功读取记录'
                      : '最近成功读取 ${formatShortTimestamp(lastSuccessfulReadAt!)}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DropdownFilterChip extends StatelessWidget {
  const _DropdownFilterChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MagpieColors.of(context);
    return InputChip(
      label: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 140),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      selected: active,
      showCheckmark: false,
      deleteIcon: Icon(
        Icons.keyboard_arrow_down_rounded,
        size: 18,
        color: active ? palette.violet : palette.secondary,
      ),
      onDeleted: onTap,
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
    );
  }
}

class _NoGatewayCard extends StatelessWidget {
  const _NoGatewayCard({required this.message, this.onAddGateway});

  final String message;
  final VoidCallback? onAddGateway;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message, style: theme.textTheme.bodySmall),
          if (onAddGateway != null) ...[
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: onAddGateway,
              icon: const Icon(Icons.add_rounded),
              label: const Text(AppCopy.addGateway),
            ),
          ],
        ],
      ),
    );
  }
}

class _RouteRow extends StatelessWidget {
  const _RouteRow({
    required this.route,
    required this.active,
    required this.ledgerRows,
    required this.onTap,
  });

  final ObservedRoute route;
  final bool active;
  final List<UsageLedgerRow> ledgerRows;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    final current = route.current;
    final attempts = route.attempts;
    final tokens = ledgerRows
        .where(
          (row) =>
              row.origin == 'gateway' &&
              row.routeId != null &&
              row.routeId == int.tryParse(current.id, radix: 36),
        )
        .fold<int>(0, (sum, row) => sum + row.attributableTokens);
    final color = route.failed
        ? palette.red
        : route.interrupted
        ? palette.quiet
        : route.cancelled
        ? palette.amber
        : active
        ? palette.violet
        : palette.green;
    final meta = [
      if (current.time != null) formatShortTimestamp(current.time!),
      if (current.status != null) 'HTTP ${current.status}',
      if (current.ttftMilliseconds != null)
        '首段 ${(current.ttftMilliseconds! / 1000).toStringAsFixed(1)} 秒',
      if (tokens > 0) '${formatTokens(tokens)} Token',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AgentBadgeIcon(agent: current.agent, size: 20),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        current.agent.isEmpty ? '未知 Agent' : current.agent,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      active
                          ? '处理中'
                          : route.failed
                          ? '失败'
                          : route.interrupted
                          ? AppCopy.requestInterrupted
                          : route.cancelled
                          ? '已取消'
                          : '完成',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 19,
                      color: palette.quiet,
                    ),
                  ],
                ),
                if (attempts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 29, top: 4),
                    child: Text(
                      [current.provider, current.model]
                              .whereType<String>()
                              .where((part) => part.isNotEmpty)
                              .join(' · ')
                              .isEmpty
                          ? '远端未提供模型信息'
                          : [current.provider, current.model]
                                .whereType<String>()
                                .where((part) => part.isNotEmpty)
                                .join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: RouteAttemptPath(
                      key: ValueKey(route.current.id),
                      route: route,
                      compact: true,
                    ),
                  ),
                if (meta.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 2, top: 8),
                    child: Text(
                      meta.join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RouteDetailPage extends StatelessWidget {
  const RouteDetailPage({
    super.key,
    required this.routeId,
    required this.state,
    required this.ledgerRows,
  });

  final String routeId;
  final RouteMonitorState state;
  final List<UsageLedgerRow> ledgerRows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    final route =
        state.activeRoutes[routeId] ??
        state.recentRoutes
            .where((entry) => entry.current.id == routeId)
            .firstOrNull;
    final routeNumber = int.tryParse(routeId, radix: 36);
    final rows = routeNumber == null
        ? const <UsageLedgerRow>[]
        : ledgerRows
              .where(
                (row) => row.origin == 'gateway' && row.routeId == routeNumber,
              )
              .toList();
    final totalTokens = rows.fold<int>(
      0,
      (sum, row) => sum + row.attributableTokens,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('路由详情')),
      body: route == null && rows.isEmpty
          ? const Center(child: Text('当前快照没有这条路由'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [
                if (route == null) ...[
                  Row(
                    children: [
                      if (rows.firstOrNull != null) ...[
                        AgentBadgeIcon(
                          agent: rows.first.agentName.isNotEmpty
                              ? rows.first.agentName
                              : rows.first.agent,
                          size: 26,
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Text(
                          rows.firstOrNull?.agentName.isNotEmpty == true
                              ? rows.first.agentName
                              : rows.firstOrNull?.agent ?? '路由请求',
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    [rows.firstOrNull?.provider, rows.firstOrNull?.model]
                        .whereType<String>()
                        .where((value) => value.isNotEmpty)
                        .join(' · '),
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '手机未观察到这次路由，以下用量来自请求账本。',
                    style: theme.textTheme.bodySmall,
                  ),
                ] else ...[
                  Text('实时路径', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: RouteAttemptPath(
                      key: ValueKey(route.current.id),
                      route: route,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: Text('已结算用量', style: theme.textTheme.titleMedium),
                    ),
                    if (rows.isNotEmpty)
                      Text(
                        '${formatTokens(totalTokens)} Token',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: palette.violet,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (rows.isEmpty)
                  Text('本次用量未提供', style: theme.textTheme.bodySmall)
                else ...[
                  for (final row in rows)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (providerIconSpec(row.provider) != null) ...[
                                ProviderBadgeIcon(
                                  provider: row.provider,
                                  size: 16,
                                ),
                                const SizedBox(width: 7),
                              ],
                              Expanded(
                                child: Text(
                                  row.model.isEmpty
                                      ? (row.providerName.isNotEmpty
                                            ? row.providerName
                                            : row.provider)
                                      : row.model,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${formatTokens(row.attributableTokens)} Token',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 14,
                            runSpacing: 4,
                            children: [
                              _DetailPart(label: '输入', value: row.input),
                              _DetailPart(label: '输出', value: row.output),
                              if (row.cacheRead > 0)
                                _DetailPart(label: '缓存读', value: row.cacheRead),
                              if (row.cacheWrite > 0)
                                _DetailPart(
                                  label: '缓存写',
                                  value: row.cacheWrite,
                                ),
                            ],
                          ),
                          if (row.time != null ||
                              row.status != null && row.status! > 0 ||
                              row.failed) ...[
                            const SizedBox(height: 6),
                            Text(
                              [
                                if (row.providerName.isNotEmpty)
                                  row.providerName
                                else if (row.provider.isNotEmpty)
                                  row.provider,
                                if (row.status != null && row.status! > 0)
                                  'HTTP ${row.status}',
                                if (row.failed) '失败',
                                if (row.time != null)
                                  formatShortTimestamp(row.time!),
                              ].join(' · '),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: row.failed ? palette.red : palette.quiet,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
                if (rows.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '本次合计 ${formatTokens(totalTokens)} Token',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _DetailPart extends StatelessWidget {
  const _DetailPart({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final palette = MagpieColors.of(context);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label ',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          TextSpan(
            text: formatTokens(value),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: palette.ink,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
