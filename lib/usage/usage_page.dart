import 'package:material_ui/material_ui.dart';

import '../app_copy.dart';
import '../app_theme.dart';
import '../connections/remote_instance.dart';
import '../routes/agent_visuals.dart';
import 'token_format.dart';
import 'usage_models.dart';
import 'usage_trend_card.dart';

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
    this.trendCard,
    this.ledgerKey,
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
  final UsageTrendCard? trendCard;
  final Key? ledgerKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    final visibleRows = ledgerRowsForPeriod(
      rows,
      period,
      now: summary?.until ?? DateTime.now(),
      periodStart: summary?.since,
    );
    final shownCount = showLedger
        ? visibleRows.length
        : visibleRows.length.clamp(0, 8);
    final s = summary;

    return RefreshIndicator.adaptive(
      onRefresh: onRefresh,
      child: CustomScrollView(
        key: PageStorageKey('usage:${instance?.id}:${instance?.secretVersion}'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (instance == null) ...[
                    Text('用量趋势', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 6),
                  ],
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
                            '添加远端 Magpie 网关后，可查看用量趋势、Token 组成及请求账本。',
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
                  if (instance != null) ...[
                    const SizedBox(height: 12),
                    ?trendCard,
                    const SizedBox(height: 22),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('结算明细', style: theme.textTheme.titleMedium),
                            const SizedBox(width: 8),
                            SizedBox.square(
                              dimension: 16,
                              child: isSynchronizing
                                  ? const CircularProgressIndicator(
                                      strokeWidth: 2,
                                      semanticsLabel: '正在同步网关摘要和请求账本',
                                    )
                                  : null,
                            ),
                          ],
                        ),
                        DropdownButton<UsagePeriod>(
                          value: period,
                          items: [
                            for (final choice in UsagePeriod.values)
                              DropdownMenuItem(
                                value: choice,
                                child: Text(choice.label),
                              ),
                          ],
                          onChanged: (value) {
                            if (value != null && value != period) {
                              onPeriodChanged(value);
                            }
                          },
                        ),
                      ],
                    ),
                    Text(
                      'Token 组成和请求账本共用独立的明细周期，不应用趋势筛选。',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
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
                      key: ledgerKey,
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
                    Text(
                      '明细周期 · ${period.label}，不应用趋势筛选',
                      style: theme.textTheme.bodySmall,
                    ),
                    Text(
                      period == UsagePeriod.today
                          ? summary?.until == null
                              ? '统计口径 · 按手机日历统计，今日汇总暂不可用，账本显示已同步记录'
                              : '统计口径 · 按手机日历统计，从当日零点至 ${formatLocalTimestamp(summary!.until!)}，账本显示已同步记录'
                          : summary?.since == null
                          ? '统计口径 · 按网关周期；未收到可定位的绝对起点，列表回退到手机日历起点，截止按手机时钟过滤'
                          : '统计口径 · 按网关周期；起点 ${formatLocalTimestamp(summary!.since!)}；接口未提供截止时刻，明细按手机当前时刻过滤',
                      style: theme.textTheme.bodySmall,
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
                ],
              ),
            ),
          ),
          if (instance != null && visibleRows.isNotEmpty)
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
          if (instance != null && visibleRows.length > 8)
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
