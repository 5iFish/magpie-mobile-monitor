import 'package:material_ui/material_ui.dart';

import '../app_theme.dart';
import '../connections/remote_instance.dart';
import '../monitor/dashboard_preferences.dart';
import '../monitor/monitor_controller.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.controller,
    required this.onAddGateway,
    required this.onEditGateway,
    required this.onRefresh,
    required this.onClearLocalData,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.dashboard,
    required this.onDashboardChanged,
    required this.hideProviderAliases,
    required this.onHideProviderAliasesChanged,
    this.onManageWidgets,
    this.onManageFollows,
    this.followCount = 0,
  });

  final VoidCallback? onManageWidgets;
  final VoidCallback? onManageFollows;
  final int followCount;
  final MonitorController controller;
  final VoidCallback onAddGateway;
  final ValueChanged<RemoteInstance> onEditGateway;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onClearLocalData;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final DashboardPreferences dashboard;
  final ValueChanged<DashboardPreferences> onDashboardChanged;
  final bool hideProviderAliases;
  final ValueChanged<bool> onHideProviderAliasesChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    final selected = controller.selectedInstance;
    final checks = controller.connectionChecks;
    final visibleCount = dashboard.order.where(dashboard.isVisible).length;
    return RefreshIndicator.adaptive(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
        children: [
          Text('网关与连接', style: theme.textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            '管理远端地址、密钥和手机上的显示方式',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  '已配置网关',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              TextButton.icon(
                onPressed: onAddGateway,
                icon: const Icon(Icons.add_rounded),
                label: const Text('添加'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _SettingsCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: controller.instances.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 4),
                    child: Text('还没有配置网关。添加远端地址和只读密钥即可开始监控。'),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < controller.instances.length; i++) ...[
                        if (i > 0) Divider(height: 1, color: theme.dividerColor),
                        _GatewayLine(
                          instance: controller.instances[i],
                          selected: selected?.id == controller.instances[i].id,
                          onSelect: () => controller.selectGateway(
                            controller.instances[i].id,
                          ),
                          onEdit: () => onEditGateway(controller.instances[i]),
                        ),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: 12),
          _SettingsCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Column(
              children: [
                if (onManageWidgets != null) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    leading: const Icon(Icons.widgets_outlined),
                    title: const Text('桌面卡片'),
                    subtitle: const Text('管理已放置的小/中/大卡片，预览并选择显示内容'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: onManageWidgets,
                  ),
                  Divider(height: 1, color: theme.dividerColor),
                ],
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  leading: const Icon(Icons.star_border_rounded),
                  title: const Text('关注的订阅额度'),
                  subtitle: Text(
                    selected == null
                        ? '先添加网关'
                        : '已关注 $followCount 项 · 管理额度排序和卡片显示数量',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: onManageFollows,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text('监控首页', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            '调整模块顺序，关闭不需要显示的内容。',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          _SettingsCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Column(
              children: [
                for (var index = 0; index < dashboard.order.length; index++) ...[
                  if (index > 0) Divider(height: 1, color: theme.dividerColor),
                  _DashboardModuleLine(
                    module: dashboard.order[index],
                    visible: dashboard.isVisible(dashboard.order[index]),
                    canToggleOff: visibleCount > 1,
                    canMoveUp: index > 0,
                    canMoveDown: index < dashboard.order.length - 1,
                    onMoveUp: () => onDashboardChanged(
                      dashboard.reorder(from: index, to: index - 1),
                    ),
                    onMoveDown: () => onDashboardChanged(
                      dashboard.reorder(from: index, to: index + 2),
                    ),
                    onVisibilityChanged: (visible) => onDashboardChanged(
                      dashboard.setVisible(dashboard.order[index], visible),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text('连接诊断', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          _SettingsCard(
            child: selected == null
                ? Text(
                    '选择或添加一个网关后运行诊断。',
                    style: theme.textTheme.bodySmall,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        selected.address,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      for (final check in checks)
                        _DiagnosticLine(
                          label: _endpointName(check.endpoint),
                          result: check.message,
                          status: check.statusCode,
                        ),
                      if (checks.isEmpty)
                        Text(
                          controller.checkingConnection
                              ? '正在检查四项只读接口…'
                              : '尚未完成连接检查。点击下方按钮或下拉刷新以读取四项只读接口。',
                          style: theme.textTheme.bodySmall,
                        ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed:
                            controller.isSynchronizing ||
                                controller.checkingConnection
                            ? null
                            : onRefresh,
                        icon: controller.checkingConnection
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh_rounded),
                        label: Text(
                          controller.checkingConnection ? '正在检查连接…' : '重新检查连接',
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 46),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '浏览器连接 · 远端未提供',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.quiet,
                        ),
                      ),
                    ],
                  ),
          ),
          if (onManageWidgets == null) ...[
            const SizedBox(height: 14),
            Text(
              '桌面小组件可以在系统组件库中添加和编辑。',
              style: theme.textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 20),
          Text('外观', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(
                value: ThemeMode.system,
                label: Text('跟随系统'),
                icon: Icon(Icons.brightness_auto_outlined),
              ),
              ButtonSegment(
                value: ThemeMode.light,
                label: Text('浅色'),
                icon: Icon(Icons.light_mode_outlined),
              ),
              ButtonSegment(
                value: ThemeMode.dark,
                label: Text('深色'),
                icon: Icon(Icons.dark_mode_outlined),
              ),
            ],
            selected: {themeMode},
            onSelectionChanged: (selection) =>
                onThemeModeChanged(selection.first),
          ),
          const SizedBox(height: 20),
          Text('隐私与本地数据', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          _SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('隐藏 Provider 账号别名'),
                  subtitle: const Text('在额度列表中隐藏账号别名。桌面卡片不会保存账号别名。'),
                  value: hideProviderAliases,
                  onChanged: onHideProviderAliasesChanged,
                ),
                const SizedBox(height: 6),
                Text(
                  '密钥保存在 iOS Keychain 或 Android Keystore 加密存储中。共享给桌面小组件的内容只包含路由摘要、汇总 Token 与额度读数。',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: selected == null
                      ? null
                      : () => _confirmClear(context),
                  icon: const Icon(Icons.delete_sweep_outlined),
                  label: const Text('清除本地缓存和账本'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.secondary,
                    minimumSize: const Size(48, 46),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final clear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清除本地数据'),
        content: const Text('移除此网关已缓存的用量汇总、请求账本和同步游标。远端数据不会改变。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (clear == true) await onClearLocalData();
  }

  String _endpointName(String endpoint) {
    if (endpoint.contains('route-events')) return '路由事件';
    if (endpoint.contains('/usage?')) return '用量汇总';
    if (endpoint.contains('/requests')) return '请求账本';
    if (endpoint.contains('/quotas')) return '套餐额度';
    return endpoint;
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.child,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

class _DashboardModuleLine extends StatelessWidget {
  const _DashboardModuleLine({
    required this.module,
    required this.visible,
    required this.canToggleOff,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onVisibilityChanged,
  });

  final DashboardModule module;
  final bool visible;
  final bool canToggleOff;
  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final ValueChanged<bool> onVisibilityChanged;

  @override
  Widget build(BuildContext context) {
    final palette = MagpieColors.of(context);
    final (label, icon) = switch (module) {
      DashboardModule.activeRoutes => ('活动路由', Icons.alt_route_outlined),
      DashboardModule.tokenUsage => ('Token 用量', Icons.data_usage_outlined),
      DashboardModule.quotas => ('额度窗口', Icons.speed_outlined),
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: palette.secondary),
      title: Text(label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: canMoveUp ? onMoveUp : null,
            tooltip: '上移 $label',
            icon: const Icon(Icons.keyboard_arrow_up_rounded),
          ),
          IconButton(
            onPressed: canMoveDown ? onMoveDown : null,
            tooltip: '下移 $label',
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
          ),
          Switch.adaptive(
            value: visible,
            onChanged: visible && !canToggleOff ? null : onVisibilityChanged,
          ),
        ],
      ),
    );
  }
}

class _GatewayLine extends StatelessWidget {
  const _GatewayLine({
    required this.instance,
    required this.selected,
    required this.onSelect,
    required this.onEdit,
  });

  final RemoteInstance instance;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        IconButton(
          onPressed: onSelect,
          tooltip: selected ? '已选择' : '选择网关',
          icon: Icon(
            selected ? Icons.radio_button_checked : Icons.radio_button_off,
          ),
        ),
        Expanded(
          child: InkWell(
            onTap: onSelect,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    instance.name,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w500),
                  ),
                  Text(
                    instance.address,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: onEdit,
          tooltip: '编辑 ${instance.name}',
          icon: const Icon(Icons.edit_outlined),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        ),
      ],
    ),
  );
}

class _DiagnosticLine extends StatelessWidget {
  const _DiagnosticLine({
    required this.label,
    required this.result,
    required this.status,
  });

  final String label;
  final String result;
  final int? status;

  @override
  Widget build(BuildContext context) {
    final palette = MagpieColors.of(context);
    final okay = status != null && status! >= 200 && status! < 300;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            okay
                ? Icons.check_circle_outline_rounded
                : Icons.info_outline_rounded,
            size: 18,
            color: okay ? palette.green : palette.amber,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(result, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          if (status != null)
            Text(
              status.toString(),
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}
