import 'package:material_ui/material_ui.dart';

import '../app_theme.dart';
import '../connections/remote_instance.dart';
import '../usage/quota_follow_preferences.dart';
import '../usage/usage_models.dart';

class QuotaFollowPage extends StatefulWidget {
  const QuotaFollowPage({
    super.key,
    required this.gateway,
    required this.quotas,
    required this.preferences,
    required this.hideAliases,
  });

  final RemoteInstance gateway;
  final List<ProviderQuota> quotas;
  final QuotaFollowPreferences preferences;
  final bool hideAliases;

  @override
  State<QuotaFollowPage> createState() => _QuotaFollowPageState();
}

class _QuotaFollowPageState extends State<QuotaFollowPage> {
  late Set<String> _watched;
  late int _maxItems;
  final TextEditingController _searchController = TextEditingController();
  String _search = '';

  Set<String> get _knownIdentities =>
      _entries().map((entry) => entry.identity).toSet();

  Set<String> get _unresolvedIdentities =>
      _watched.difference(_knownIdentities);

  @override
  void initState() {
    super.initState();
    _watched = Set<String>.of(widget.preferences.forGateway(widget.gateway.id));
    _maxItems = widget.preferences.maxItems.clamp(1, 5).toInt();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<_QuotaEntry> _entries() {
    final seen = <String>{};
    final quotas = <(String, ProviderQuota)>[];
    for (final quota in widget.quotas) {
      if (!_isSubscription(quota)) continue;
      final identity = QuotaFollowPreferences.identity(
        widget.gateway.id,
        quota,
      );
      if (seen.add(identity)) quotas.add((identity, quota));
    }
    quotas.sort((left, right) {
      final providerOrder = _providerLabel(left.$2)
          .toLowerCase()
          .compareTo(_providerLabel(right.$2).toLowerCase());
      if (providerOrder != 0) return providerOrder;
      if (widget.hideAliases) return left.$1.compareTo(right.$1);
      return _visibleAccount(left.$2)
          .toLowerCase()
          .compareTo(_visibleAccount(right.$2).toLowerCase());
    });

    return [
      for (final (index, pair) in quotas.indexed)
        _QuotaEntry(
          identity: pair.$1,
          quota: pair.$2,
          accountLabel: widget.hideAliases
              ? '账号${index + 1}'
              : _visibleAccount(pair.$2),
          readable: _hasReadableWindow(pair.$2),
        ),
    ];
  }

  List<_QuotaEntry> _filteredEntries(List<_QuotaEntry> entries) {
    final query = _search.trim().toLowerCase();
    if (query.isEmpty) return entries;
    return entries.where((entry) {
      final fields = <String>[
        _providerLabel(entry.quota),
        entry.quota.plan?.trim() ?? '',
        _visibleSupplier(entry.quota),
        if (!widget.hideAliases) entry.accountLabel,
      ];
      return fields.any((value) => value.toLowerCase().contains(query));
    }).toList();
  }

  void _toggle(String identity, bool selected) {
    setState(() {
      if (selected) {
        _watched.add(identity);
      } else {
        _watched.remove(identity);
      }
    });
  }

  void _clearUnresolved() {
    setState(() => _watched.removeAll(_unresolvedIdentities));
  }

  void _save() {
    final updated = widget.preferences
        .replaceGateway(widget.gateway.id, Set<String>.unmodifiable(_watched))
        .setMaxItems(_maxItems);
    Navigator.of(context).pop(updated);
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries();
    final visibleEntries = _filteredEntries(entries);
    final groups = <String, List<_QuotaEntry>>{};
    for (final entry in visibleEntries) {
      groups.putIfAbsent(_providerLabel(entry.quota), () => []).add(entry);
    }
    final followedProviders = entries
        .where((entry) => _watched.contains(entry.identity))
        .map((entry) => _providerLabel(entry.quota))
        .toSet();
    final unresolved = _unresolvedIdentities.length;
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 14, 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '返回',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  Expanded(
                    child: Text(
                      '关注订阅额度',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    children: [
                      Text(
                        widget.gateway.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '每个订阅账号可单独关注。桌面卡片只显示已关注的供应商，同一供应商最多占一行。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 19),
                      _SectionCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '桌面显示上限',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall,
                                  ),
                                ),
                                Text(
                                  '$_maxItems 组',
                                  style: Theme.of(context).textTheme.labelLarge
                                      ?.copyWith(color: colors.primary),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '此设置限制桌面卡片显示的额度组数。可关注任意数量的订阅账号。',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 13),
                            SegmentedButton<int>(
                              segments: const [
                                ButtonSegment(value: 1, label: Text('1')),
                                ButtonSegment(value: 2, label: Text('2')),
                                ButtonSegment(value: 3, label: Text('3')),
                                ButtonSegment(value: 4, label: Text('4')),
                                ButtonSegment(value: 5, label: Text('5')),
                              ],
                              selected: {_maxItems},
                              onSelectionChanged: (selection) =>
                                  setState(() => _maxItems = selection.first),
                            ),
                          ],
                        ),
                      ),
                      if (unresolved > 0) ...[
                        const SizedBox(height: 12),
                        _UnresolvedNotice(
                          count: unresolved,
                          onClear: _clearUnresolved,
                        ),
                      ],
                      const SizedBox(height: 21),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '订阅账号',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          Text(
                            '${_watched.length} 个已关注 · ${followedProviders.length} 家供应商',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _searchController,
                        onChanged: (value) => setState(() => _search = value),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search_rounded),
                          hintText: '搜索供应商或套餐',
                          suffixIcon: _search.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: '清除搜索',
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _search = '');
                                  },
                                  icon: const Icon(Icons.close_rounded),
                                ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (entries.isEmpty)
                        _EmptySubscriptions(
                          hasUnresolved: unresolved > 0,
                          colors: colors,
                        )
                      else if (visibleEntries.isEmpty)
                        const _NoSearchResults()
                      else
                        for (final group in groups.entries) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(2, 12, 2, 7),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _visibleSupplier(group.value.first.quota),
                                    softWrap: true,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                                Text(
                                  '${group.value.where((entry) => _watched.contains(entry.identity)).length}/${group.value.length}',
                                  style: Theme.of(context).textTheme.labelMedium
                                      ?.copyWith(
                                        color: colors.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          _SectionCard(
                            child: Column(
                              children: [
                                for (
                                  var index = 0;
                                  index < group.value.length;
                                  index++
                                ) ...[
                                  if (index > 0)
                                    Divider(
                                      height: 1,
                                      color: Theme.of(context).dividerColor,
                                    ),
                                  _SubscriptionTile(
                                    entry: group.value[index],
                                    watched: _watched.contains(
                                      group.value[index].identity,
                                    ),
                                    onChanged: (selected) => _toggle(
                                      group.value[index].identity,
                                      selected,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      const SizedBox(height: 10),
                      Text(
                        '关注的是订阅账号，不是单个额度窗口。账户切换或额度读数暂时缺失时，现有关注会保留。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 13),
                    child: FilledButton.icon(
                      onPressed: _save,
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('保存关注设置'),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

bool _isSubscription(ProviderQuota quota) {
  final source = '${quota.kind} ${quota.from}'.toLowerCase();
  final plan = quota.plan?.trim() ?? '';
  return source.contains('subscription') || plan.isNotEmpty;
}

bool _hasReadableWindow(ProviderQuota quota) => quota.windows.any((window) {
  final name = window.name.trim();
  final display = window.display?.trim() ?? '';
  return name.isNotEmpty &&
      (display.isNotEmpty ||
          window.remainingPercent != null ||
          window.usedPercent != null ||
          window.unlimited);
});

String _providerLabel(ProviderQuota quota) {
  final provider = quota.provider.trim();
  return provider.isEmpty ? '未知供应商' : provider;
}

String _visibleAccount(ProviderQuota quota) {
  final account = quota.account.trim();
  if (account.isNotEmpty) return account;
  final name = quota.name.trim();
  return name.isNotEmpty ? name : '订阅账号';
}

String _visibleSupplier(ProviderQuota quota) {
  final name = quota.name.trim();
  // An account alias belongs on the account row, never in a supplier heading.
  if (name.isEmpty ||
      name.toLowerCase() == quota.account.trim().toLowerCase() ||
      name.contains('@')) {
    return _providerLabel(quota);
  }
  return name;
}

class _QuotaEntry {
  const _QuotaEntry({
    required this.identity,
    required this.quota,
    required this.accountLabel,
    required this.readable,
  });

  final String identity;
  final ProviderQuota quota;
  final String accountLabel;
  final bool readable;
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: Theme.of(context).dividerColor),
    ),
    child: child,
  );
}

class _SubscriptionTile extends StatelessWidget {
  const _SubscriptionTile({
    required this.entry,
    required this.watched,
    required this.onChanged,
  });

  final _QuotaEntry entry;
  final bool watched;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = MagpieColors.of(context);
    final plan = entry.quota.plan?.trim() ?? '';
    return Material(
      color: Colors.transparent,
      child: CheckboxListTile.adaptive(
        value: watched,
        onChanged: !entry.readable && !watched
            ? null
            : (value) => onChanged(value ?? false),
        contentPadding: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(entry.accountLabel, softWrap: true),
        subtitle: Text(
          [
            if (plan.isNotEmpty) plan,
            if (!entry.readable) '当前无可读额度窗口',
          ].join(' · '),
          softWrap: true,
        ),
        secondary: Icon(
          watched ? Icons.bookmark_rounded : Icons.person_outline_rounded,
          color: watched
              ? palette.violet
              : Theme.of(context).colorScheme.outline,
          size: 20,
        ),
      ),
    );
  }
}

class _UnresolvedNotice extends StatelessWidget {
  const _UnresolvedNotice({required this.count, required this.onClear});

  final int count;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final palette = MagpieColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 9, 9),
      decoration: BoxDecoration(
        color: palette.amber.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.amber.withValues(alpha: .25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, color: palette.amber),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$count 个已关注订阅当前未出现在列表中',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '可能是暂时没有读数或订阅已移除。未清除前会继续保留，不会显示任何账号标识。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: onClear,
                    child: const Text('清除缺失项'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptySubscriptions extends StatelessWidget {
  const _EmptySubscriptions({
    required this.hasUnresolved,
    required this.colors,
  });

  final bool hasUnresolved;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: colors.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: Theme.of(context).dividerColor),
    ),
    child: Column(
      children: [
        Icon(
          hasUnresolved ? Icons.cloud_off_outlined : Icons.inbox_outlined,
          size: 27,
          color: colors.onSurfaceVariant,
        ),
        const SizedBox(height: 9),
        Text(
          hasUnresolved ? '暂时没有可用订阅列表' : '当前没有可关注的订阅额度',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        Text(
          hasUnresolved
              ? '现有关注会保留；额度数据恢复后可继续调整。'
              : '只有订阅套餐会显示在这里；没有可读额度窗口的订阅暂不可关注。',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );
}

class _NoSearchResults extends StatelessWidget {
  const _NoSearchResults();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28),
    child: Column(
      children: [
        Icon(
          Icons.search_off_rounded,
          size: 27,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: 8),
        const Text('没有匹配的供应商或套餐'),
      ],
    ),
  );
}
