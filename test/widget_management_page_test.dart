import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/app_theme.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/monitor/monitor_controller.dart';
import 'package:magpie_monitor/usage/quota_follow_preferences.dart';
import 'package:magpie_monitor/usage/usage_models.dart';
import 'package:magpie_monitor/usage/usage_repository.dart';
import 'package:magpie_monitor/widgets/widget_bridge.dart';
import 'package:magpie_monitor/widgets/widget_management_page.dart';

void main() {
  testWidgets(
    'lists installed cards and cancel leaves both bindings unchanged',
    (tester) async {
      _setViewport(tester, const Size(390, 844));
      final bridge = _FakeWidgetBridge([
        _binding(31, template: 'routes'),
        _binding(32, template: 'tokens', period: '7d'),
      ]);
      final controller = _FakeMonitorController(instances: [homeGateway]);
      final follows = ValueNotifier(const QuotaFollowPreferences());
      addTearDown(follows.dispose);

      await tester.pumpWidget(
        _managementApp(
          controller: controller,
          follows: follows,
          bridge: bridge,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('桌面卡片 1 · 活动路由'), findsOneWidget);
      expect(find.text('桌面卡片 2 · Token 用量'), findsOneWidget);
      expect(find.text('长按桌面卡片'), findsNothing);

      await tester.tap(find.byTooltip('编辑桌面卡片 1'));
      await tester.pumpAndSettle();

      expect(find.text('编辑桌面显示'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      expect(
        tester.widget<Image>(find.byType(Image)).semanticLabel,
        '桌面卡片真实预览',
      );
      expect(bridge.previewWidths, [320]);

      await tester.tap(find.text('取消').last);
      await tester.pumpAndSettle();

      expect(bridge.saved, isEmpty);
      expect(bridge.bindings.map((binding) => binding.widgetId), [31, 32]);
    },
  );

  testWidgets('appearance edits preview and save independently for one card', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 844));
    final bridge = _FakeWidgetBridge([
      _binding(41, template: 'overview'),
      _binding(42, template: 'routes'),
    ]);
    final follows = ValueNotifier(const QuotaFollowPreferences());
    addTearDown(follows.dispose);

    await tester.pumpWidget(
      _managementApp(
        controller: _FakeMonitorController(instances: [homeGateway]),
        follows: follows,
        bridge: bridge,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑桌面卡片 1'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('不是真正毛玻璃'),
      280,
      scrollable: _editorScrollable(),
    );
    expect(find.textContaining('不是真正毛玻璃'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, 500));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('浅色'),
      220,
      scrollable: _editorScrollable(),
    );

    await tester.ensureVisible(find.text('浅色'));
    await tester.pumpAndSettle();
    final lightChip = find.ancestor(
      of: find.text('浅色'),
      matching: find.byType(ChoiceChip),
    );
    tester.widget<ChoiceChip>(lightChip).onSelected!(true);
    await tester.pumpAndSettle();
    expect(bridge.previewed.last.backgroundColor, '#F5F2FF');
    await tester.scrollUntilVisible(
      find.byType(Slider),
      220,
      scrollable: _editorScrollable(),
    );
    await tester.drag(find.byType(Slider), const Offset(-80, 0));
    await tester.pumpAndSettle();
    final selectedOpacity = bridge.previewed.last.backgroundAlpha;
    expect(selectedOpacity, inInclusiveRange(0.35, 0.99));

    await tester.tap(find.text('保存卡片'));
    await tester.pumpAndSettle();
    expect(find.text('编辑桌面显示'), findsNothing);
    expect(bridge.saved.single.widgetId, 41);
    expect(bridge.saved.single.backgroundColor, '#F5F2FF');
    expect(bridge.saved.single.backgroundAlpha, selectedOpacity);
    final untouched = bridge.bindings.singleWhere((item) => item.widgetId == 42);
    expect(untouched.backgroundColor, isNull);
    expect(untouched.backgroundAlpha, 1);

    // Reopening the editor restores the saved background color and opacity.
    await tester.tap(find.byTooltip('编辑桌面卡片 1'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byType(Slider),
      260,
      scrollable: _editorScrollable(),
    );
    await tester.pumpAndSettle();
    final reopenedLight = tester.widget<ChoiceChip>(
      find.ancestor(of: find.text('浅色'), matching: find.byType(ChoiceChip)),
    );
    expect(reopenedLight.selected, isTrue);
    final reopenedSlider = tester.widget<Slider>(find.byType(Slider));
    expect(reopenedSlider.value, closeTo(selectedOpacity, 0.001));
    expect(find.text('${(selectedOpacity * 100).round()}%'), findsOneWidget);
  });

  testWidgets(
    'editor saves opacity cleanly even while an earlier preview call is still pending',
    (tester) async {
      _setViewport(tester, const Size(390, 844));
      final bridge = _FakeWidgetBridge([
        _binding(55, template: 'overview', widthDp: 225, heightDp: 520, sizeTier: 'large'),
      ]);
      final follows = ValueNotifier(const QuotaFollowPreferences());
      addTearDown(follows.dispose);

      await tester.pumpWidget(
        _managementApp(
          controller: _FakeMonitorController(instances: [homeGateway]),
          follows: follows,
          bridge: bridge,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('编辑桌面卡片 1'));
      await tester.pumpAndSettle();
      expect(bridge.previewHeights.last, 520);

      await tester.scrollUntilVisible(
        find.byType(Slider),
        280,
        scrollable: _editorScrollable(),
      );
      await tester.pumpAndSettle();

      final pendingPreview = Completer<Uint8List?>();
      bridge.delayedPreview = pendingPreview;
      final skyChip = find.ancestor(
        of: find.text('天空蓝'),
        matching: find.byType(ChoiceChip),
      );
      tester.widget<ChoiceChip>(skyChip).onSelected!(true);
      await tester.pump();

      final slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChanged!(0.80);
      await tester.pump();
      expect(find.text('80%'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('widget-editor-save-button')));
      await tester.pumpAndSettle();

      expect(find.text('编辑桌面显示'), findsNothing);
      expect(bridge.saved.single.widgetId, 55);
      expect(bridge.saved.single.backgroundColor, '#D7ECFF');
      expect(bridge.saved.single.backgroundAlpha, closeTo(0.80, 0.001));
      pendingPreview.complete(_previewPng);
      await tester.pump();
    },
  );

  testWidgets(
    'quota editor keeps its same-gateway legacy window and saves only that host ID',
    (tester) async {
      _setViewport(tester, const Size(390, 844));
      final quota = _quota(account: 'private-account');
      final bridge = _FakeWidgetBridge([
        _binding(71, template: 'quota', window: 'legacy-window-hash'),
        _binding(72, template: 'routes'),
      ]);
      final controller = _FakeMonitorController(
        instances: [homeGateway],
        quotasByGateway: {
          homeGateway.id: [quota],
        },
      );
      final follows = ValueNotifier(const QuotaFollowPreferences());
      var openedGatewayId = '';
      addTearDown(follows.dispose);

      await tester.pumpWidget(
        _managementApp(
          controller: controller,
          follows: follows,
          bridge: bridge,
          onOpenFollows: (gatewayId) async {
            openedGatewayId = gatewayId;
            follows.value = follows.value.replaceGateway(gatewayId, {
              QuotaFollowPreferences.identity(gatewayId, quota),
            });
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('编辑桌面卡片 1'));
      await tester.pumpAndSettle();
      expect(find.text('选择额度窗口'), findsNothing);
      expect(find.text('legacy-window-hash'), findsNothing);

      await tester.tap(find.text('活动路由'));
      await tester.pumpAndSettle();
      expect(bridge.previewed.last.template, 'routes');
      expect(bridge.previewed.last.window, isNull);

      await tester.scrollUntilVisible(
        find.text('关注额度'),
        260,
        scrollable: _editorScrollable(),
      );
      await tester.drag(find.byType(ListView).last, const Offset(0, -220));
      await tester.pumpAndSettle();
      await tester.tap(find.text('关注额度'));
      await tester.pumpAndSettle();
      expect(bridge.previewed.last.template, 'quota');
      expect(bridge.previewed.last.window, 'legacy-window-hash');
      await tester.scrollUntilVisible(
        find.text('管理'),
        260,
        scrollable: _editorScrollable(),
      );
      await tester.drag(find.byType(ListView).last, const Offset(0, -220));
      await tester.pumpAndSettle();
      expect(find.textContaining('已关注 0 个订阅账号'), findsOneWidget);

      await tester.tap(find.text('管理'));
      await tester.pumpAndSettle();
      expect(openedGatewayId, homeGateway.id);
      expect(find.textContaining('已关注 1 个订阅账号'), findsOneWidget);
      expect(bridge.previewed.last.template, 'quota');

      await tester.tap(find.text('保存卡片'));
      await tester.pumpAndSettle();

      expect(bridge.saved, hasLength(1));
      expect(bridge.saved.single.widgetId, 71);
      expect(bridge.saved.single.gatewayId, homeGateway.id);
      expect(bridge.saved.single.template, 'quota');
      expect(bridge.saved.single.window, 'legacy-window-hash');
      expect(
        bridge.bindings
            .singleWhere((binding) => binding.widgetId == 72)
            .template,
        'routes',
      );
    },
  );

  testWidgets('does not carry a legacy window hash to another gateway', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 844));
    final bridge = _FakeWidgetBridge([
      _binding(76, template: 'quota', window: 'legacy-window-hash'),
      _binding(77, template: 'routes'),
    ]);
    final follows = ValueNotifier(const QuotaFollowPreferences());
    addTearDown(follows.dispose);

    await tester.pumpWidget(
      _managementApp(
        controller: _FakeMonitorController(
          instances: [homeGateway, officeGateway],
        ),
        follows: follows,
        bridge: bridge,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑桌面卡片 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('办公网关'));
    await tester.pumpAndSettle();
    expect(bridge.previewed.last.gatewayId, officeGateway.id);
    expect(bridge.previewed.last.window, isNull);

    await tester.tap(find.text('保存卡片'));
    await tester.pumpAndSettle();

    expect(bridge.saved.single.widgetId, 76);
    expect(bridge.saved.single.gatewayId, officeGateway.id);
    expect(bridge.saved.single.window, isNull);
    expect(
      bridge.bindings
          .singleWhere((binding) => binding.widgetId == 77)
          .gatewayId,
      homeGateway.id,
    );
  });

  testWidgets('preview and save errors hide bridge details and allow retry', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 844));
    final bridge = _FakeWidgetBridge([
      _binding(81, template: 'routes'),
    ], returnNullPreview: true);
    final follows = ValueNotifier(const QuotaFollowPreferences());
    addTearDown(follows.dispose);

    await tester.pumpWidget(
      _managementApp(
        controller: _FakeMonitorController(instances: [homeGateway]),
        follows: follows,
        bridge: bridge,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑桌面卡片 1'));
    await tester.pumpAndSettle();

    expect(find.text('暂时无法生成预览。'), findsOneWidget);
    final preview = Completer<Uint8List?>();
    bridge.delayedPreview = preview;
    await tester.tap(find.text('重试预览'));
    preview.completeError(StateError('internal diagnostic'));
    await tester.pumpAndSettle();
    expect(bridge.previewed, hasLength(2));
    expect(find.text('暂时无法生成预览。'), findsOneWidget);
    expect(find.textContaining('internal diagnostic'), findsNothing);

    bridge.previewResult = _previewPng;
    await tester.tap(find.text('重试预览'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);

    bridge.saveError = StateError('internal diagnostic');
    await tester.tap(find.text('保存卡片'));
    await tester.pumpAndSettle();
    expect(find.text('卡片未保存，请重试。'), findsOneWidget);
    expect(find.textContaining('internal diagnostic'), findsNothing);
    expect(bridge.saved, isEmpty);

    bridge.saveError = null;
    await tester.tap(find.text('保存卡片'));
    await tester.pumpAndSettle();
    expect(bridge.saved.single.widgetId, 81);
  });

  testWidgets('ignores a stale preview after the draft changes', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 844));
    final bridge = _FakeWidgetBridge([_binding(91, template: 'routes')]);
    final oldPreview = Completer<Uint8List?>();
    bridge.delayedPreview = oldPreview;
    final follows = ValueNotifier(const QuotaFollowPreferences());
    addTearDown(follows.dispose);

    await tester.pumpWidget(
      _managementApp(
        controller: _FakeMonitorController(
          instances: [homeGateway, officeGateway],
        ),
        follows: follows,
        bridge: bridge,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑桌面卡片 1'));
    // Let the sheet enter without waiting for the intentionally pending preview.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(bridge.previewed, hasLength(1));
    expect(find.text('正在生成卡片预览…'), findsOneWidget);

    final office = find.widgetWithText(ChoiceChip, officeGateway.name);
    await tester.ensureVisible(office);
    await tester.tap(office.hitTestable());
    await tester.pumpAndSettle();
    expect(bridge.previewed, hasLength(2));
    expect(bridge.previewed.last.gatewayId, officeGateway.id);
    await tester.scrollUntilVisible(
      find.byType(Image),
      -200,
      scrollable: _editorScrollable(),
    );
    expect(find.byType(Image), findsOneWidget);

    oldPreview.complete(null);
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('暂时无法生成预览。'), findsNothing);
  });

  testWidgets('uses a responsive dark dialog on a wide display', (
    tester,
  ) async {
    _setViewport(tester, const Size(1200, 900));
    final bridge = _FakeWidgetBridge([_binding(101, template: 'routes')]);
    final follows = ValueNotifier(const QuotaFollowPreferences());
    addTearDown(follows.dispose);

    await tester.pumpWidget(
      _managementApp(
        brightness: Brightness.dark,
        controller: _FakeMonitorController(instances: [homeGateway]),
        follows: follows,
        bridge: bridge,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑桌面卡片 1'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('保存卡片'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('supports small, medium, and large card size tiers and overview template', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 844));
    final bridge = _FakeWidgetBridge([
      _binding(201, template: 'routes', widthDp: 150, heightDp: 140, sizeTier: 'small'),
      _binding(202, template: 'overview', widthDp: 320, heightDp: 140, sizeTier: 'medium'),
      _binding(203, template: 'overview', widthDp: 320, heightDp: 300, sizeTier: 'large'),
    ]);
    final follows = ValueNotifier(const QuotaFollowPreferences());
    addTearDown(follows.dispose);

    await tester.pumpWidget(
      _managementApp(
        controller: _FakeMonitorController(instances: [homeGateway]),
        follows: follows,
        bridge: bridge,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('小 · 2×2'), findsOneWidget);
    expect(find.textContaining('中 · 2×4'), findsOneWidget);
    expect(find.textContaining('大 · 4×4'), findsOneWidget);
    expect(find.text('桌面卡片 2 · 综合监控'), findsOneWidget);
    expect(find.text('桌面卡片 3 · 综合监控'), findsOneWidget);

    // Small 2x2 hides overview and requests a 150dp preview.
    await tester.tap(find.byTooltip('编辑桌面卡片 1'));
    await tester.pumpAndSettle();
    expect(bridge.previewWidths.last, 150);
    expect(find.text('综合监控'), findsNothing);
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();

    // Large 4x4 shows overview + quota follow summary.
    await tester.tap(find.byTooltip('编辑桌面卡片 3'));
    await tester.pumpAndSettle();
    expect(bridge.previewWidths.last, 320);
    expect(find.text('综合监控'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('管理'),
      260,
      scrollable: _editorScrollable(),
    );
    expect(find.text('额度只显示已关注的供应商'), findsOneWidget);
  });

  testWidgets('toggles live widget sync and triggers immediate refresh', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 844));
    final bridge = _FakeWidgetBridge([
      _binding(210, template: 'overview', widthDp: 320, heightDp: 140, sizeTier: 'medium'),
    ]);
    final follows = ValueNotifier(const QuotaFollowPreferences());
    addTearDown(follows.dispose);

    await tester.pumpWidget(
      _managementApp(
        controller: _FakeMonitorController(instances: [homeGateway]),
        follows: follows,
        bridge: bridge,
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('后台实时更新桌面卡片'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('后台实时更新桌面卡片'));
    await tester.pumpAndSettle();
    expect(bridge.liveSyncEnabled, isTrue);
    expect(find.text('去设置'), findsOneWidget);

    await tester.tap(find.text('立即刷新全部卡片'));
    await tester.pumpAndSettle();
    expect(bridge.refreshTriggers, 1);
  });
}

Finder _editorScrollable() => find.byType(Scrollable).last;

const homeGateway = RemoteInstance(
  id: 'gateway-home',
  name: '家中网关',
  address: 'https://gateway.invalid',
  secretReference: 'secret-ref',
  secretVersion: 1,
);

const officeGateway = RemoteInstance(
  id: 'gateway-office',
  name: '办公网关',
  address: 'https://office.invalid',
  secretReference: 'office-secret-ref',
  secretVersion: 1,
);

WidgetBinding _binding(
  int id, {
  required String template,
  String period = 'today',
  String? window,
  int? widthDp,
  int heightDp = 180,
  String? sizeTier,
}) => WidgetBinding(
  widgetId: id,
  gatewayId: homeGateway.id,
  template: template,
  period: period,
  window: window,
  widthDp: widthDp,
  heightDp: heightDp,
  sizeTier: sizeTier,
);

ProviderQuota _quota({required String account}) => ProviderQuota(
  provider: 'anthropic',
  name: '隐藏别名',
  account: account,
  from: 'subscription',
  plan: 'Team plan',
  kind: 'subscription',
  asOf: null,
  readAt: null,
  error: null,
  windows: const [],
);

Widget _managementApp({
  required _FakeMonitorController controller,
  required ValueListenable<QuotaFollowPreferences> follows,
  required _FakeWidgetBridge bridge,
  Future<void> Function(String gatewayId)? onOpenFollows,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  theme: buildMagpieTheme(brightness),
  home: WidgetManagementPage(
    controller: controller,
    follows: follows,
    onOpenFollows: onOpenFollows ?? (_) async {},
    bridge: bridge,
  ),
);

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

final _previewPng = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
  ),
);

class _FakeWidgetBridge extends WidgetBridge {
  _FakeWidgetBridge(
    this.bindings, {
    Uint8List? previewResult,
    bool returnNullPreview = false,
  }) : previewResult = returnNullPreview ? null : previewResult ?? _previewPng;

  List<WidgetBinding> bindings;
  Uint8List? previewResult;
  Object? saveError;
  Completer<Uint8List?>? delayedPreview;
  final List<WidgetBinding> saved = [];
  final List<WidgetBinding> previewed = [];
  final List<int> previewWidths = [];
  final List<int?> previewHeights = [];
  bool liveSyncEnabled = false;
  int refreshTriggers = 0;

  @override
  Future<LiveSyncStatus> liveSyncStatus() async => LiveSyncStatus(
    enabled: liveSyncEnabled,
    running: liveSyncEnabled,
    ignoringBatteryOptimizations: false,
  );

  @override
  Future<bool> setLiveSync(bool enabled) async {
    liveSyncEnabled = enabled;
    return enabled;
  }

  @override
  Future<void> triggerWidgetRefresh() async {
    refreshTriggers++;
  }

  @override
  Future<void> openBatterySettings() async {}

  @override
  Future<List<WidgetBinding>> widgetBindings() async => [...bindings];

  @override
  Future<void> saveWidgetBinding(WidgetBinding binding) async {
    if (saveError case final error?) throw error;
    saved.add(binding);
    bindings = [
      for (final current in bindings)
        if (current.widgetId == binding.widgetId) binding else current,
    ];
  }

  @override
  Future<Uint8List?> previewWidgetBinding(
    WidgetBinding binding, {
    required int widthDp,
    int? heightDp,
  }) {
    previewed.add(binding);
    previewWidths.add(widthDp);
    previewHeights.add(heightDp);
    final deferred = delayedPreview;
    if (deferred != null) {
      delayedPreview = null;
      return deferred.future;
    }
    return Future.value(previewResult);
  }
}

class _FakeMonitorController extends Fake implements MonitorController {
  _FakeMonitorController({
    required this.instances,
    Map<String, List<ProviderQuota>> quotasByGateway = const {},
  }) : _usage = _FakeUsageRepository(quotasByGateway);

  @override
  final List<RemoteInstance> instances;
  final _FakeUsageRepository _usage;

  @override
  UsageRepository get usage => _usage;

  @override
  RemoteInstance? get selectedInstance => instances.firstOrNull;

  @override
  List<ProviderQuota> get quotas => selectedInstance == null
      ? const []
      : _usage.quotasFor(selectedInstance!.id);

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

class _FakeUsageRepository extends Fake implements UsageRepository {
  _FakeUsageRepository(this.quotasByGateway);

  final Map<String, List<ProviderQuota>> quotasByGateway;

  @override
  List<ProviderQuota> quotasFor(String instanceId) =>
      quotasByGateway[instanceId] ?? const [];

  @override
  DateTime? quotaObservedAt(String instanceId) =>
      quotasByGateway.containsKey(instanceId)
      ? DateTime.utc(2026, 12, 11)
      : null;

  @override
  Future<List<ProviderQuota>> restoreQuotas(RemoteInstance instance) async =>
      quotasByGateway[instance.id] ?? const [];
}
