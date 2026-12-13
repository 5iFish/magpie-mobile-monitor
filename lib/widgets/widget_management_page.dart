import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../app_theme.dart';
import '../connections/remote_instance.dart';
import '../monitor/monitor_controller.dart';
import '../usage/quota_follow_preferences.dart';
import '../usage/usage_models.dart';
import 'widget_bridge.dart';

class WidgetManagementPage extends StatefulWidget {
  const WidgetManagementPage({
    super.key,
    required this.controller,
    required this.follows,
    required this.onOpenFollows,
    this.initialWidgetId,
    this.bridge,
  });

  final MonitorController controller;
  final ValueListenable<QuotaFollowPreferences> follows;
  final Future<void> Function(String gatewayId) onOpenFollows;
  final int? initialWidgetId;

  /// Allows the platform bridge to be replaced by a fake in widget tests.
  final WidgetBridge? bridge;

  @override
  State<WidgetManagementPage> createState() => _WidgetManagementPageState();
}

class _WidgetManagementPageState extends State<WidgetManagementPage>
    with WidgetsBindingObserver {
  late WidgetBridge _bridge;
  List<WidgetBinding> _bindings = const [];
  LiveSyncStatus _liveSync = LiveSyncStatus.disabled;
  bool _togglingLiveSync = false;
  bool _loading = true;
  String? _loadError;
  bool _initialEditHandled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bridge = widget.bridge ?? WidgetBridge();
    widget.controller.addListener(_onControllerChanged);
    unawaited(_loadBindings(showLoading: false));
    unawaited(_loadLiveSync());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_loadLiveSync());
    }
  }

  @override
  void didUpdateWidget(covariant WidgetManagementPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bridge != widget.bridge) {
      _bridge = widget.bridge ?? WidgetBridge();
      unawaited(_loadBindings());
      unawaited(_loadLiveSync());
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  Future<void> _loadLiveSync() async {
    final status = await _bridge.liveSyncStatus();
    if (mounted) setState(() => _liveSync = status);
  }

  Future<void> _toggleLiveSync(bool enabled) async {
    if (_togglingLiveSync) return;
    setState(() => _togglingLiveSync = true);
    try {
      await _bridge.setLiveSync(enabled);
      await _loadLiveSync();
      if (mounted) {
        _showMessage(
          enabled ? '已开启桌面卡片实时同步，切出应用后将持续更新。' : '已关闭实时同步，改回系统省电定时刷新。',
        );
      }
    } finally {
      if (mounted) setState(() => _togglingLiveSync = false);
    }
  }

  Future<void> _refreshWidgetsNow() async {
    await _bridge.triggerWidgetRefresh();
    if (mounted) _showMessage('已触发桌面卡片立即刷新');
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadBindings({bool showLoading = true}) async {
    if (showLoading && mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final bindings = await _bridge.widgetBindings();
      if (!mounted) return;
      final sorted = [...bindings]
        ..sort((left, right) => left.widgetId.compareTo(right.widgetId));
      setState(() {
        _bindings = sorted;
        _loading = false;
        _loadError = null;
      });
      _openInitialCardIfRequested();
    } on Object {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'failed';
      });
    }
  }

  void _openInitialCardIfRequested() {
    final id = widget.initialWidgetId;
    if (_initialEditHandled || id == null) return;
    final binding = _bindings.where((item) => item.widgetId == id).firstOrNull;
    if (binding == null) return;
    _initialEditHandled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_edit(binding));
    });
  }

  Future<void> _edit(WidgetBinding binding) async {
    if (widget.controller.instances.isEmpty) {
      _showMessage('请先到应用设置中添加网关，再编辑桌面卡片。');
      return;
    }

    final index = _bindings.indexWhere(
      (candidate) => candidate.widgetId == binding.widgetId,
    );
    final title = '桌面卡片 ${index < 0 ? '' : index + 1}'.trim();
    final media = MediaQuery.sizeOf(context);
    final bool saved;
    if (media.width >= 700) {
      saved =
          await showDialog<bool>(
            context: context,
            useSafeArea: true,
            barrierDismissible: true,
            builder: (context) => Dialog(
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 28,
                vertical: 24,
              ),
              constraints: const BoxConstraints(maxWidth: 760),
              child: SizedBox(
                width: (media.width - 80).clamp(280.0, 720.0).toDouble(),
                height: (media.height - 48).clamp(240.0, 860.0).toDouble(),
                child: _WidgetBindingEditor(
                  binding: binding,
                  title: title,
                  controller: widget.controller,
                  follows: widget.follows,
                  onOpenFollows: widget.onOpenFollows,
                  bridge: _bridge,
                ),
              ),
            ),
          ) ??
          false;
    } else {
      saved =
          await showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            backgroundColor: Colors.transparent,
            builder: (context) => FractionallySizedBox(
              heightFactor: .96,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                  child: _WidgetBindingEditor(
                    binding: binding,
                    title: title,
                    controller: widget.controller,
                    follows: widget.follows,
                    onOpenFollows: widget.onOpenFollows,
                    bridge: _bridge,
                  ),
                ),
              ),
            ),
          ) ??
          false;
    }
    if (saved && mounted) await _loadBindings();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final gateways = widget.controller.instances;
    return Scaffold(
      appBar: AppBar(title: const Text('桌面卡片')),
      body: SafeArea(
        top: false,
        child: RefreshIndicator.adaptive(
          onRefresh: _loadBindings,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '桌面上的 Magpie',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '点选一张已放置的卡片即可编辑；小卡默认显示活动路由，中卡和大卡默认显示综合监控。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '已安装卡片',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          if (!_loading && _loadError == null)
                            _CountPill(count: _bindings.length),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: '重新读取卡片',
                            onPressed: _loading ? null : _loadBindings,
                            icon: const Icon(Icons.refresh_rounded),
                          ),
                        ],
                      ),
                      if (_loading) ...[
                        const SizedBox(height: 7),
                        const LinearProgressIndicator(),
                        const SizedBox(height: 14),
                      ],
                      if (_loadError != null)
                        _InlineNotice(
                          icon: Icons.error_outline_rounded,
                          title: '无法读取桌面卡片',
                          message: '暂时无法读取已安装卡片，请稍后重试。',
                          actionLabel: '重试',
                          onAction: _loadBindings,
                          warning: true,
                        ),
                      if (!_loading && _loadError == null && _bindings.isEmpty)
                        const _EmptyCardsState(),
                      if (_bindings.isNotEmpty) ...[
                        for (var index = 0; index < _bindings.length; index++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _WidgetBindingTile(
                              binding: _bindings[index],
                              number: index + 1,
                              gateway: gateways
                                  .where(
                                    (item) =>
                                        item.id == _bindings[index].gatewayId,
                                  )
                                  .firstOrNull,
                              onTap: () => _edit(_bindings[index]),
                            ),
                          ),
                      ],
                      if (gateways.isEmpty) ...[
                        const SizedBox(height: 12),
                        const _InlineNotice(
                          icon: Icons.link_off_rounded,
                          title: '还没有配置网关',
                          message: '请先到应用设置添加网关。现有卡片不会被自动改动。',
                        ),
                      ],
                      const SizedBox(height: 22),
                      Text(
                        '卡片刷新方式',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      _LiveSyncCard(
                        status: _liveSync,
                        busy: _togglingLiveSync,
                        hasWidgets: _bindings.isNotEmpty,
                        onToggle: _toggleLiveSync,
                        onRefreshNow: _bindings.isEmpty
                            ? null
                            : _refreshWidgetsNow,
                        onOpenBattery: () => unawaited(_bridge.openBatterySettings()),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Text(
        '$count',
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: colors.onSecondaryContainer,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _EmptyCardsState extends StatelessWidget {
  const _EmptyCardsState();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: colors.secondaryContainer,
              borderRadius: BorderRadius.circular(19),
            ),
            child: Icon(
              Icons.widgets_outlined,
              size: 29,
              color: colors.onSecondaryContainer,
            ),
          ),
          const SizedBox(height: 15),
          Text('还没有桌面卡片', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            '在桌面空白处打开小组件列表，可选择 Magpie 小（2×2）、中（2×4）或大（4×4）卡片。',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _InlineNotice extends StatelessWidget {
  const _InlineNotice({
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.warning = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final palette = MagpieColors.of(context);
    final color = warning
        ? palette.amber
        : Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: .2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 3),
                Text(message, style: Theme.of(context).textTheme.bodySmall),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(height: 5),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: onAction,
                      child: Text(actionLabel!),
                    ),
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

class _WidgetBindingTile extends StatelessWidget {
  const _WidgetBindingTile({
    required this.binding,
    required this.number,
    required this.gateway,
    required this.onTap,
  });

  final WidgetBinding binding;
  final int number;
  final RemoteInstance? gateway;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (label, icon) = _templateInfo(binding.template);
    final details = <String>[
      binding.sizeLabel,
      gateway?.name ?? '网关未配置',
      if (binding.template == 'tokens') binding.period == '7d' ? '近七天' : '今天',
      if (binding.template == 'quota') '只显示已关注供应商',
      if (binding.template == 'overview') '路由 · 用量 · 关注额度',
    ].join(' · ');
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: colors.secondaryContainer,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(icon, color: colors.onSecondaryContainer),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '桌面卡片 $number · $label',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      details,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: '编辑桌面卡片 $number',
                onPressed: onTap,
                icon: Icon(Icons.tune_rounded, color: colors.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

(String, IconData) _templateInfo(String value) => switch (value) {
  'overview' => ('综合监控', Icons.dashboard_outlined),
  'routes' => ('活动路由', Icons.alt_route_rounded),
  'tokens' => ('Token 用量', Icons.data_usage_rounded),
  'quota' => ('关注额度', Icons.speed_rounded),
  'browser' => ('浏览器连接', Icons.language_rounded),
  'status' => ('网关状态', Icons.monitor_heart_rounded),
  _ => ('活动路由', Icons.alt_route_rounded),
};

class _WidgetBindingEditor extends StatefulWidget {
  const _WidgetBindingEditor({
    required this.binding,
    required this.title,
    required this.controller,
    required this.follows,
    required this.onOpenFollows,
    required this.bridge,
  });

  final WidgetBinding binding;
  final String title;
  final MonitorController controller;
  final ValueListenable<QuotaFollowPreferences> follows;
  final Future<void> Function(String gatewayId) onOpenFollows;
  final WidgetBridge bridge;

  @override
  State<_WidgetBindingEditor> createState() => _WidgetBindingEditorState();
}

class _WidgetBindingEditorState extends State<_WidgetBindingEditor> {
  static const _allTemplates = <(String, String, String, IconData)>[
    ('overview', '综合监控', '同屏展示实时路由、今日用量与关注额度', Icons.dashboard_outlined),
    ('routes', '活动路由', '显示当前处理阶段与路由摘要', Icons.alt_route_rounded),
    ('status', '网关状态', '查看连接状态与同步摘要', Icons.monitor_heart_rounded),
    ('tokens', 'Token 用量', '选择今天或近七天的汇总', Icons.data_usage_rounded),
    ('quota', '关注额度', '仅显示已关注订阅中的供应商', Icons.speed_rounded),
    ('browser', '浏览器连接', '远端暂未提供浏览器连接状态', Icons.language_rounded),
  ];

  bool get _supportsOverview => widget.binding.effectiveSizeTier != 'small';

  List<(String, String, String, IconData)> get _visibleTemplates => [
    for (final item in _allTemplates)
      if ((item.$1 != 'overview' || _supportsOverview || _template == 'overview') &&
          (item.$1 != 'browser' || _template == 'browser'))
        item,
  ];

  late String _gatewayId;
  late String _template;
  late String _period;
  late String? _backgroundColor;
  late double _backgroundAlpha;
  late final String? _legacyGatewayId;
  late final String? _legacyWindow;
  List<ProviderQuota> _quotas = const [];
  bool _quotaLoading = false;
  bool _saving = false;
  bool _previewLoading = true;
  Uint8List? _previewPng;
  String? _previewError;
  String? _saveError;
  int _previewRequest = 0;
  int _quotaRequest = 0;

  bool get _hasGateway =>
      widget.controller.instances.any((gateway) => gateway.id == _gatewayId);

  WidgetBinding get _draft => WidgetBinding(
    widgetId: widget.binding.widgetId,
    gatewayId: _gatewayId,
    template: _template,
    period: _period,
    backgroundColor: _backgroundColor,
    backgroundAlpha: _backgroundAlpha,
    window: _template == 'quota' && _gatewayId == _legacyGatewayId
        ? _legacyWindow
        : null,
    widthDp: widget.binding.widthDp,
    heightDp: widget.binding.heightDp,
    sizeTier: widget.binding.sizeTier,
  );

  @override
  void initState() {
    super.initState();
    final gateways = widget.controller.instances;
    _gatewayId = widget.binding.gatewayId.isNotEmpty
        ? widget.binding.gatewayId
        : gateways.length == 1
        ? gateways.single.id
        : '';
    _template = _allTemplates.any((item) => item.$1 == widget.binding.template)
        ? widget.binding.template
        : (_supportsOverview ? 'overview' : 'routes');
    _period = widget.binding.period == '7d' ? '7d' : 'today';
    _backgroundColor = widget.binding.backgroundColor;
    _backgroundAlpha = widget.binding.backgroundAlpha.isFinite
        ? widget.binding.backgroundAlpha.clamp(0.35, 1.0).toDouble()
        : 1.0;
    _legacyGatewayId = widget.binding.template == 'quota'
        ? widget.binding.gatewayId
        : null;
    _legacyWindow = _legacyGatewayId == null ? null : widget.binding.window;
    widget.follows.addListener(_onFollowsChanged);
    unawaited(_loadLocalQuotas(_gatewayId));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_requestPreview());
    });
  }

  @override
  void didUpdateWidget(covariant _WidgetBindingEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.follows != widget.follows) {
      oldWidget.follows.removeListener(_onFollowsChanged);
      widget.follows.addListener(_onFollowsChanged);
      if (_template == 'quota' || _template == 'overview') {
        unawaited(_requestPreview());
      }
    }
  }

  @override
  void dispose() {
    widget.follows.removeListener(_onFollowsChanged);
    _previewRequest++;
    _quotaRequest++;
    super.dispose();
  }

  void _onFollowsChanged() {
    if (!mounted) return;
    setState(() {});
    if (_template == 'quota' || _template == 'overview') {
      unawaited(_requestPreview());
    }
  }

  Future<void> _loadLocalQuotas(String gatewayId) async {
    final request = ++_quotaRequest;
    final gateway = widget.controller.instances
        .where((item) => item.id == gatewayId)
        .firstOrNull;
    if (gateway == null) {
      if (mounted && request == _quotaRequest) {
        setState(() {
          _quotas = const [];
          _quotaLoading = false;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _quotaLoading = true;
        _quotas = widget.controller.usage.quotasFor(gatewayId);
      });
    }
    try {
      final current = widget.controller.usage.quotasFor(gatewayId);
      final hasReading =
          current.isNotEmpty ||
          widget.controller.usage.quotaObservedAt(gatewayId) != null;
      final cached = hasReading
          ? current
          : await widget.controller.usage.restoreQuotas(gateway);
      if (!mounted || request != _quotaRequest) return;
      setState(() {
        _quotas = cached;
        _quotaLoading = false;
      });
    } on Object {
      if (!mounted || request != _quotaRequest) return;
      setState(() {
        _quotaLoading = false;
      });
    }
  }

  void _changeDraft({String? gatewayId, String? template, String? period}) {
    final previousGateway = _gatewayId;
    final nextGateway = gatewayId ?? _gatewayId;
    final nextTemplate = template ?? _template;
    final nextPeriod = period ?? _period;
    if (nextGateway == _gatewayId &&
        nextTemplate == _template &&
        nextPeriod == _period) {
      return;
    }
    setState(() {
      _gatewayId = nextGateway;
      _template = nextTemplate;
      _period = nextPeriod;
      _saveError = null;
    });
    if (nextGateway != previousGateway) {
      unawaited(_loadLocalQuotas(nextGateway));
    }
    unawaited(_requestPreview());
  }

  void _changeAppearance({
    String? color,
    double? alpha,
    bool resetColor = false,
    bool refreshPreview = true,
  }) {
    if (color == _backgroundColor && alpha == null && !resetColor) return;
    setState(() {
      if (resetColor) _backgroundColor = null;
      if (color != null) _backgroundColor = color;
      if (alpha != null) _backgroundAlpha = alpha.clamp(0.35, 1.0).toDouble();
      _saveError = null;
    });
    if (refreshPreview) unawaited(_requestPreview());
  }

  Future<void> _chooseCustomBackground() async {
    final controller = TextEditingController(text: _backgroundColor ?? '#');
    var invalid = false;
    try {
      final color = await showDialog<String>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('自定义背景色'),
            content: TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.text,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'Hex 颜色',
                hintText: '#6750A4',
                errorText: invalid ? '请输入 #RRGGBB 格式的颜色' : null,
              ),
              onChanged: (_) {
                if (invalid) setDialogState(() => invalid = false);
              },
              onSubmitted: (value) {
                if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value.trim())) {
                  Navigator.pop(dialogContext, value.trim().toUpperCase());
                } else {
                  setDialogState(() => invalid = true);
                }
              },
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  final value = controller.text.trim();
                  if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) {
                    Navigator.pop(dialogContext, value.toUpperCase());
                  } else {
                    setDialogState(() => invalid = true);
                  }
                },
                child: const Text('应用'),
              ),
            ],
          ),
        ),
      );
      if (color != null && mounted) _changeAppearance(color: color);
    } finally {
      controller.dispose();
    }
  }

  Future<void> _requestPreview() async {
    final request = ++_previewRequest;
    final draft = _draft;
    if (mounted) {
      setState(() {
        _previewLoading = true;
        _previewError = null;
      });
    }
    try {
      final png = await widget.bridge.previewWidgetBinding(
        draft,
        widthDp: widget.binding.effectiveWidthDp,
        heightDp: widget.binding.effectiveHeightDp,
      );
      if (!mounted || request != _previewRequest) return;
      setState(() {
        _previewLoading = false;
        _previewPng = png;
        _previewError = png == null ? '暂时无法生成预览。' : null;
      });
    } on Object {
      if (!mounted || request != _previewRequest) return;
      setState(() {
        _previewLoading = false;
        _previewPng = null;
        _previewError = '暂时无法生成预览。';
      });
    }
  }

  Future<void> _openFollows() async {
    if (!_hasGateway) return;
    await widget.onOpenFollows(_gatewayId);
  }

  Future<void> _save() async {
    if (_saving || !_hasGateway) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.bridge.saveWidgetBinding(_draft);
      if (mounted) Navigator.of(context).pop(true);
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = '卡片未保存，请重试。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _EditorHeader(
          title: widget.title,
          sizeLabel: widget.binding.sizeLabel,
          onClose: () => Navigator.pop(context),
        ),
        Expanded(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
            children: [
              Text(
                '只会更新这张卡片。更改不会影响桌面上的其他卡片。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              _PreviewPanel(
                png: _previewPng,
                loading: _previewLoading,
                error: _previewError,
                height: widget.binding.effectiveSizeTier == 'large' ? 270 : 190,
                onRetry: _requestPreview,
              ),
              const SizedBox(height: 21),
              _SectionHeading(title: '网关', helper: '选择这张卡片读取数据的网关'),
              const SizedBox(height: 9),
              if (widget.controller.instances.isEmpty)
                const _InlineNotice(
                  icon: Icons.link_off_rounded,
                  title: '尚未配置网关',
                  message: '请先到应用设置添加网关，再回来编辑卡片。',
                )
              else ...[
                if (!_hasGateway && _gatewayId.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 9),
                    child: _InlineNotice(
                      icon: Icons.warning_amber_rounded,
                      title: '原网关已不可用',
                      message: '请选择一个已配置网关；其他卡片不会被改动。',
                      warning: true,
                    ),
                  ),
                if (_gatewayId.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: Text(
                      '请选择网关后保存。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final gateway in widget.controller.instances)
                      ChoiceChip(
                        label: Text(gateway.name),
                        selected: _gatewayId == gateway.id,
                        onSelected: (_) => _changeDraft(gatewayId: gateway.id),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 23),
              _SectionHeading(title: '卡片内容', helper: '选择桌面卡片显示的信息'),
              const SizedBox(height: 9),
              LayoutBuilder(
                builder: (context, constraints) {
                  final twoColumns = constraints.maxWidth >= 520;
                  final tileWidth = twoColumns
                      ? (constraints.maxWidth - 10) / 2
                      : constraints.maxWidth;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final item in _visibleTemplates)
                        SizedBox(
                          width: tileWidth,
                          child: _TemplateCard(
                            id: item.$1,
                            label: item.$2,
                            description: item.$3,
                            icon: item.$4,
                            selected: _template == item.$1,
                            onTap: () => _changeDraft(template: item.$1),
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (_template == 'tokens') ...[
                const SizedBox(height: 20),
                _SectionHeading(title: '统计周期'),
                const SizedBox(height: 9),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'today', label: Text('今天')),
                    ButtonSegment(value: '7d', label: Text('近七天')),
                  ],
                  selected: {_period},
                  onSelectionChanged: (selection) =>
                      _changeDraft(period: selection.first),
                ),
              ],
              if (_template == 'quota' || _template == 'overview') ...[
                const SizedBox(height: 20),
                _QuotaFollowSummary(
                  follows: widget.follows.value,
                  gatewayId: _gatewayId,
                  quotas: _quotas,
                  loading: _quotaLoading,
                  onManage: _hasGateway ? _openFollows : null,
                ),
              ],
              const SizedBox(height: 22),
              _SectionHeading(
                title: '背景外观',
                helper: '仅更改这张卡片的背景，不会降低文字、图标和进度条的不透明度。',
              ),
              const SizedBox(height: 9),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('跟随系统'),
                    selected: _backgroundColor == null,
                    onSelected: (_) => _changeAppearance(resetColor: true),
                  ),
                  for (final preset in const <(String, String)>[
                    ('浅色', '#F5F2FF'),
                    ('深色', '#24232A'),
                    ('天空蓝', '#D7ECFF'),
                    ('薄荷绿', '#E3F0E5'),
                  ])
                    ChoiceChip(
                      avatar: CircleAvatar(
                        radius: 8,
                        backgroundColor: Color(
                          int.parse('FF${preset.$2.substring(1)}', radix: 16),
                        ),
                      ),
                      label: Text(preset.$1),
                      selected: _backgroundColor == preset.$2,
                      onSelected: (_) =>
                          _changeAppearance(color: preset.$2),
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.colorize_rounded, size: 17),
                    label: Text(
                      _backgroundColor == null ||
                              const ['#F5F2FF', '#24232A', '#D7ECFF', '#E3F0E5']
                                  .contains(_backgroundColor)
                          ? '自定义颜色'
                          : _backgroundColor!,
                    ),
                    onPressed: _chooseCustomBackground,
                  ),
                ],
              ),
              const SizedBox(height: 13),
              Row(
                children: [
                  const Expanded(child: Text('背景不透明度')),
                  Text('${(_backgroundAlpha * 100).round()}%'),
                ],
              ),
              Slider(
                value: _backgroundAlpha.clamp(0.35, 1.0),
                min: 0.35,
                max: 1,
                divisions: 13,
                label: '${(_backgroundAlpha * 100).round()}%',
                onChanged: (value) =>
                    _changeAppearance(alpha: value, refreshPreview: false),
                onChangeEnd: (value) => _changeAppearance(alpha: value),
              ),
              Text(
                '半透明仅透出桌面背景，形成玻璃感；Android 小组件不能跨启动器模糊壁纸，不是真正毛玻璃。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 13),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              border: Border(
                top: BorderSide(color: Theme.of(context).dividerColor),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_saveError != null) ...[
                  Text(
                    _saveError!,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                  const SizedBox(height: 7),
                ],
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.of(context).pop(false),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        key: const ValueKey('widget-editor-save-button'),
                        onPressed: _saving || !_hasGateway ? null : _save,
                        icon: _saving
                            ? const SizedBox.square(
                                dimension: 17,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.check_rounded),
                        label: const Text('保存卡片'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _EditorHeader extends StatelessWidget {
  const _EditorHeader({
    required this.title,
    required this.sizeLabel,
    required this.onClose,
  });

  final String title;
  final String sizeLabel;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 12, 12),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: colors.secondaryContainer,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              Icons.widgets_rounded,
              color: colors.onSecondaryContainer,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.secondaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        sizeLabel,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.onSecondaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                Text('编辑桌面显示', style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          IconButton(
            tooltip: '关闭编辑',
            onPressed: onClose,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}

class _PreviewPanel extends StatelessWidget {
  const _PreviewPanel({
    required this.png,
    required this.loading,
    required this.error,
    required this.height,
    required this.onRetry,
  });

  final Uint8List? png;
  final bool loading;
  final String? error;
  final double height;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      height: height,
      width: double.infinity,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: png != null
            ? Stack(
                alignment: Alignment.center,
                children: [
                  Opacity(
                    opacity: loading ? 0.55 : 1,
                    child: Image.memory(
                      png!,
                      width: double.infinity,
                      fit: BoxFit.contain,
                      semanticLabel: '桌面卡片真实预览',
                    ),
                  ),
                  if (loading)
                    const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                ],
              )
            : loading
            ? const _PreviewStatus(
                icon: Icons.hourglass_top_rounded,
                label: '正在生成卡片预览…',
                progress: true,
              )
            : _PreviewError(message: error ?? '预览不可用', onRetry: onRetry),
      ),
    );
  }
}

class _PreviewStatus extends StatelessWidget {
  const _PreviewStatus({
    required this.icon,
    required this.label,
    this.progress = false,
  });

  final IconData icon;
  final String label;
  final bool progress;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (progress)
          const SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          )
        else
          Icon(icon, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 9),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );
}

class _PreviewError extends StatelessWidget {
  const _PreviewError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.image_not_supported_outlined,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: 6),
        Text(message, textAlign: TextAlign.center),
        TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('重试预览'),
        ),
      ],
    ),
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, this.helper});

  final String title;
  final String? helper;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleSmall),
      if (helper != null) ...[
        const SizedBox(height: 2),
        Text(helper!, style: Theme.of(context).textTheme.bodySmall),
      ],
    ],
  );
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({
    required this.id,
    required this.label,
    required this.description,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String id;
  final String label;
  final String description;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tint = selected ? colors.primary : colors.onSurfaceVariant;
    return Material(
      color: selected ? colors.primary.withValues(alpha: .08) : colors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          constraints: const BoxConstraints(minHeight: 86),
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? colors.primary : Theme.of(context).dividerColor,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: tint, size: 21),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      description,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                color: selected ? colors.primary : colors.outlineVariant,
                size: 19,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuotaFollowSummary extends StatelessWidget {
  const _QuotaFollowSummary({
    required this.follows,
    required this.gatewayId,
    required this.quotas,
    required this.loading,
    required this.onManage,
  });

  final QuotaFollowPreferences follows;
  final String gatewayId;
  final List<ProviderQuota> quotas;
  final bool loading;
  final VoidCallback? onManage;

  @override
  Widget build(BuildContext context) {
    final watched = follows.forGateway(gatewayId);
    final present = quotas
        .map((quota) => QuotaFollowPreferences.identity(gatewayId, quota))
        .toSet();
    final unresolved = watched.difference(present).length;
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(15, 14, 12, 12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: colors.secondaryContainer,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              Icons.bookmark_added_outlined,
              size: 20,
              color: colors.onSecondaryContainer,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '额度只显示已关注的供应商',
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  loading
                      ? '正在读取本地额度记录…'
                      : '已关注 ${watched.length} 个订阅账号 · 每张卡片最多显示 ${follows.maxItems} 组额度',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (unresolved > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    '$unresolved 个已关注订阅暂未出现在当前额度列表中，设置仍会保留。',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: MagpieColors.of(context).amber),
                  ),
                ],
              ],
            ),
          ),
          TextButton(onPressed: onManage, child: const Text('管理')),
        ],
      ),
    );
  }
}

class _LiveSyncCard extends StatelessWidget {
  const _LiveSyncCard({
    required this.status,
    required this.busy,
    required this.hasWidgets,
    required this.onToggle,
    required this.onRefreshNow,
    required this.onOpenBattery,
  });

  final LiveSyncStatus status;
  final bool busy;
  final bool hasWidgets;
  final ValueChanged<bool> onToggle;
  final VoidCallback? onRefreshNow;
  final VoidCallback onOpenBattery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = MagpieColors.of(context);
    return Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: theme.dividerColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('后台实时更新桌面卡片'),
              subtitle: const Text(
                '开启后使用静音常驻通知保持轻量同步，切回桌面也能实时更新路由、用量、额度与时间戳；息屏自动暂停以省电。',
              ),
              value: status.enabled,
              onChanged: busy ? null : onToggle,
            ),
            if (status.enabled && !status.ignoringBatteryOptimizations) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                decoration: BoxDecoration(
                  color: palette.amber.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.battery_saver_rounded,
                      size: 18,
                      color: palette.amber,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '系统省电策略可能会延迟后台刷新，建议设为“无限制”。',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    TextButton(
                      onPressed: onOpenBattery,
                      child: const Text('去设置'),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: onRefreshNow,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('立即刷新全部卡片'),
                ),
                if (status.enabled)
                  Text(
                    status.running
                        ? '实时服务运行中'
                        : hasWidgets
                        ? '退出应用后自动接管'
                        : '放置卡片后自动启用',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: status.running ? palette.green : palette.quiet,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
