import 'package:material_ui/material_ui.dart';

import '../app_theme.dart';
import '../connections/remote_instance.dart';
import 'route_attempt_path.dart';
import '../routes/route_monitor_state.dart';
import '../usage/usage_models.dart';

class RouteListPage extends StatefulWidget {
  const RouteListPage({
    super.key,
    required this.instance,
    required this.state,
    required this.ledgerRows,
    required this.onRouteSelected,
    required this.onRefresh,
  });

  final RemoteInstance? instance;
  final RouteMonitorState state;
  final List<UsageLedgerRow> ledgerRows;
  final ValueChanged<String> onRouteSelected;
  final Future<void> Function() onRefresh;

  @override
  State<RouteListPage> createState() => _RouteListPageState();
}

class _RouteListPageState extends State<RouteListPage> {
  String _agent = '全部 Agent';
  String _provider = '全部 Provider';
  String _model = '全部模型';
  String _result = '全部结果';

  @override
  Widget build(BuildContext context) {
    final byId = <String, ObservedRoute>{
      for (final entry in widget.state.recentRoutes) entry.current.id: entry,
      for (final entry in widget.state.activeRoutes.values)
        entry.current.id: entry,
    };
    final routes = byId.values.toList()..sort(_newestFirst);
    final agents = routes.map((route) => route.current.agent).toSet().toList()
      ..sort();
    final providers =
        routes
            .map((route) => route.current.provider)
            .whereType<String>()
            .toSet()
            .toList()
          ..sort();
    final models =
        routes
            .map((route) => route.current.model)
            .whereType<String>()
            .toSet()
            .toList()
          ..sort();
    if (!agents.contains(_agent)) _agent = '全部 Agent';
    if (!providers.contains(_provider)) _provider = '全部 Provider';
    if (!models.contains(_model)) _model = '全部模型';
    final filtered = routes.where((route) {
      final current = route.current;
      if (_agent != '全部 Agent' && current.agent != _agent) return false;
      if (_provider != '全部 Provider' && current.provider != _provider) {
        return false;
      }
      if (_model != '全部模型' && current.model != _model) return false;
      if (_result == '处理中' &&
          !widget.state.activeRoutes.containsKey(current.id)) {
        return false;
      }
      if (_result == '失败' && !route.failed) return false;
      if (_result == '完成' &&
          (route.failed ||
              route.interrupted ||
              widget.state.activeRoutes.containsKey(current.id))) {
        return false;
      }
      return true;
    }).toList();
    return RefreshIndicator.adaptive(
      onRefresh: widget.onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
        children: [
          Text('路由活动', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            widget.instance == null
                ? '连接网关后显示实时路由'
                : '${widget.state.activeCount} 个请求处理中 · ${routes.length} 条本地观察',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 18),
          _FilterRow(
            label: 'Agent',
            value: _agent,
            values: ['全部 Agent', ...agents],
            onChanged: (value) => setState(() => _agent = value),
          ),
          _FilterRow(
            label: 'Provider',
            value: _provider,
            values: ['全部 Provider', ...providers],
            onChanged: (value) => setState(() => _provider = value),
          ),
          _FilterRow(
            label: '模型',
            value: _model,
            values: ['全部模型', ...models],
            onChanged: (value) => setState(() => _model = value),
          ),
          _FilterRow(
            label: '结果',
            value: _result,
            values: const ['全部结果', '处理中', '完成', '失败'],
            onChanged: (value) => setState(() => _result = value),
          ),
          const SizedBox(height: 14),
          if (filtered.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 34),
              child: Center(child: Text('当前没有符合条件的路由')),
            )
          else
            for (final route in filtered)
              _RouteRow(
                route: route,
                active: widget.state.activeRoutes.containsKey(route.current.id),
                ledgerRows: widget.ledgerRows,
                onTap: () => widget.onRouteSelected(route.current.id),
              ),
        ],
      ),
    );
  }

  int _newestFirst(ObservedRoute left, ObservedRoute right) {
    final leftTime = left.current.time;
    final rightTime = right.current.time;
    if (leftTime == null || rightTime == null) return 0;
    return rightTime.compareTo(leftTime);
  }
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({
    required this.label,
    required this.value,
    required this.values,
    required this.onChanged,
  });

  final String label;
  final String value;
  final List<String> values;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        SizedBox(
          width: 62,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(
          child: DropdownButtonFormField<String>(
            key: ValueKey(value),
            initialValue: value,
            isExpanded: true,
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            ),
            items: values
                .map(
                  (item) => DropdownMenuItem(
                    value: item,
                    child: Text(
                      item,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) onChanged(value);
            },
          ),
        ),
      ],
    ),
  );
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
        ? AppColors.red
        : route.interrupted
        ? AppColors.quiet
        : active
        ? AppColors.violet
        : AppColors.green;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 1.5),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    current.agent.isEmpty ? '未知 Agent' : current.agent,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  active
                      ? '处理中'
                      : route.failed
                      ? '失败'
                      : route.interrupted
                      ? '跟踪中断'
                      : '完成',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: color),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right_rounded, size: 20),
              ],
            ),
            if (attempts.isEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 18, top: 4),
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
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(left: 18, top: 9),
                child: RouteAttemptPath(
                  key: ValueKey(route.current.id),
                  route: route,
                  compact: true,
                ),
              ),
            if (current.status != null ||
                current.ttftMilliseconds != null ||
                tokens > 0)
              Padding(
                padding: const EdgeInsets.only(left: 18, top: 7),
                child: Text(
                  [
                    if (current.status != null) 'HTTP ${current.status}',
                    if (current.ttftMilliseconds != null)
                      '首段 ${(current.ttftMilliseconds! / 1000).toStringAsFixed(1)} 秒',
                    if (tokens > 0) '$tokens Token',
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            const Divider(height: 22),
          ],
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
    return Scaffold(
      appBar: AppBar(title: const Text('路由详情')),
      body: route == null && rows.isEmpty
          ? const Center(child: Text('当前快照没有这条路由'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [
                if (route == null) ...[
                  Text(
                    rows.firstOrNull?.agentName ?? '路由请求',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    [rows.firstOrNull?.provider, rows.firstOrNull?.model]
                        .whereType<String>()
                        .where((value) => value.isNotEmpty)
                        .join(' · '),
                  ),
                  const SizedBox(height: 18),
                  const Text('手机未观察到这次路由，以下用量来自请求账本。'),
                ] else ...[
                  Text('实时路径', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  RouteAttemptPath(
                    key: ValueKey(route.current.id),
                    route: route,
                  ),
                ],
                const SizedBox(height: 26),
                Text('已结算用量', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (rows.isEmpty)
                  const Text('本次用量未提供')
                else ...[
                  for (final row in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              row.model.isEmpty ? row.providerName : row.model,
                            ),
                          ),
                          Text('${row.attributableTokens} Token'),
                        ],
                      ),
                    ),
                ],
                if (rows.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      '本次合计 ${rows.fold<int>(0, (sum, row) => sum + row.attributableTokens)} Token',
                    ),
                  ),
              ],
            ),
    );
  }
}
