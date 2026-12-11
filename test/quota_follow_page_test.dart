import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/app_theme.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/settings/quota_follow_page.dart';
import 'package:magpie_monitor/usage/quota_follow_preferences.dart';
import 'package:magpie_monitor/usage/usage_models.dart';

void main() {
  testWidgets(
    'subscription accounts are individually watchable and searchable',
    (tester) async {
      _setViewport(tester, const Size(390, 844));
      final quotas = [
        _quota(
          provider: 'anthropic',
          account: 'private-alpha@example.invalid',
          plan: 'Team plan',
        ),
        _quota(
          provider: 'anthropic',
          account: 'private-beta@example.invalid',
          plan: 'Team plan',
          displayName: 'private-label@example.invalid',
        ),
        _quota(
          provider: 'openai',
          account: 'private-openai@example.invalid',
          plan: 'Studio plan',
          displayName: 'ChatGPT',
        ),
      ];
      final preferences = const QuotaFollowPreferences();

      await _openFollowPage(
        tester,
        quotas: quotas,
        preferences: preferences,
        hideAliases: true,
      );

      final search = find.byType(TextField);
      // Match rendered headings, not the focused search field's EditableText.
      Finder heading(String name) => find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == name,
      );
      expect(heading('anthropic'), findsOneWidget);
      expect(heading('ChatGPT'), findsOneWidget);
      expect(find.text('账号1'), findsOneWidget);
      expect(find.text('账号2'), findsOneWidget);
      expect(find.textContaining('private-'), findsNothing);

      await tester.enterText(search, 'private-');
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的供应商或套餐'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);

      await tester.tap(find.byTooltip('清除搜索'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      for (final query in ['ChatGPT', 'openai', 'Studio']) {
        await tester.enterText(search, query);
        await tester.pumpAndSettle();
        expect(heading('ChatGPT'), findsOneWidget);
        expect(heading('anthropic'), findsNothing);
      }

      await tester.enterText(search, 'anthropic');
      await tester.pumpAndSettle();
      expect(heading('anthropic'), findsOneWidget);
      expect(heading('ChatGPT'), findsNothing);
      expect(find.text('账号1'), findsOneWidget);
      expect(find.text('账号2'), findsOneWidget);

      await tester.tap(find.text('保存关注设置'));
      await tester.pumpAndSettle();
      final result = _lastFollowResult(tester);
      expect(result.forGateway(gateway.id), isEmpty);
    },
  );

  testWidgets('save returns account-level follows and caps display at five', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 844));
    final alpha = _quota(
      provider: 'anthropic',
      account: 'alpha@example.invalid',
      plan: 'Team plan',
    );
    final beta = _quota(
      provider: 'anthropic',
      account: 'beta@example.invalid',
      plan: 'Team plan',
    );

    await _openFollowPage(
      tester,
      quotas: [alpha, beta],
      preferences: const QuotaFollowPreferences(),
      hideAliases: false,
    );

    expect(find.text('2 家'), findsOneWidget);
    // The subscription rows are separate even when they share one supplier.
    expect(find.text('alpha@example.invalid'), findsOneWidget);
    expect(find.text('beta@example.invalid'), findsOneWidget);
    await tester.tap(find.text('1').first);
    await tester.tap(find.text('alpha@example.invalid'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2').first);
    await tester.tap(find.text('beta@example.invalid'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 个已关注 · 1 家供应商'), findsOneWidget);

    await tester.tap(find.text('5').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存关注设置'));
    await tester.pumpAndSettle();

    final result = _lastFollowResult(tester);
    expect(result.maxItems, 5);
    expect(result.forGateway(gateway.id), {
      QuotaFollowPreferences.identity(gateway.id, alpha),
      QuotaFollowPreferences.identity(gateway.id, beta),
    });
    expect(result.forGateway('another-gateway'), isEmpty);
  });

  testWidgets('cancel discards edits and preserves the previous preferences', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 844));
    final quota = _quota(
      provider: 'anthropic',
      account: 'alpha@example.invalid',
      plan: 'Team plan',
    );
    final initial = const QuotaFollowPreferences()
        .toggle(gateway.id, quota)
        .setMaxItems(4);

    await _openFollowPage(
      tester,
      quotas: [quota],
      preferences: initial,
      hideAliases: false,
    );
    await tester.tap(find.byType(Checkbox).first);
    await tester.tap(find.text('1').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(find.text('未保存'), findsOneWidget);
    expect(_lastFollowResult(tester), same(initial));
    expect(_lastFollowResult(tester).isFollowed(gateway.id, quota), isTrue);
    expect(_lastFollowResult(tester).maxItems, 4);
  });

  testWidgets('retains unresolved watch IDs until explicitly cleared', (
    tester,
  ) async {
    _setViewport(tester, const Size(390, 844));
    final missing = _quota(
      provider: 'gone-provider',
      account: 'gone-seat',
      plan: 'Legacy plan',
    );
    final identity = QuotaFollowPreferences.identity(gateway.id, missing);
    final preferences = const QuotaFollowPreferences().replaceGateway(
      gateway.id,
      {identity},
    );

    await _openFollowPage(
      tester,
      quotas: const [],
      preferences: preferences,
      hideAliases: true,
    );

    expect(find.text('1 个已关注订阅当前未出现在列表中'), findsOneWidget);
    expect(find.textContaining(identity), findsNothing);
    await tester.scrollUntilVisible(
      find.text('暂时没有可用订阅列表'),
      220,
      scrollable: _followScrollable(),
    );
    expect(find.text('暂时没有可用订阅列表'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('清除缺失项'),
      180,
      scrollable: _followScrollable(),
    );
    await tester.tap(find.text('清除缺失项'));
    await tester.pumpAndSettle();
    expect(find.text('1 个已关注订阅当前未出现在列表中'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('当前没有可关注的订阅额度'),
      220,
      scrollable: _followScrollable(),
    );
    expect(find.text('当前没有可关注的订阅额度'), findsOneWidget);

    await tester.tap(find.text('保存关注设置'));
    await tester.pumpAndSettle();
    expect(_lastFollowResult(tester).forGateway(gateway.id), isEmpty);
  });

  testWidgets(
    'non-subscription balances are hidden; unreadable subscriptions cannot be newly watched',
    (tester) async {
      _setViewport(tester, const Size(390, 844));
      final noWindow = _quota(
        provider: 'anthropic',
        account: 'no-window-seat',
        plan: 'Team plan',
        readable: false,
      );
      final balance = ProviderQuota(
        provider: 'credit-balance',
        name: 'Credit',
        account: 'balance-seat',
        from: 'balance',
        plan: null,
        kind: 'balance',
        asOf: null,
        readAt: null,
        error: null,
        windows: const [],
      );

      await _openFollowPage(
        tester,
        quotas: [noWindow, balance],
        preferences: const QuotaFollowPreferences(),
        hideAliases: true,
      );

      expect(find.text('anthropic'), findsOneWidget);
      expect(find.text('credit-balance'), findsNothing);
      await tester.scrollUntilVisible(
        find.textContaining('当前无可读额度窗口'),
        220,
        scrollable: _followScrollable(),
      );
      expect(find.textContaining('当前无可读额度窗口'), findsOneWidget);
      expect(find.text('账号1'), findsOneWidget);
      final rowCheckbox = tester.widget<CheckboxListTile>(
        find.ancestor(
          of: find.text('账号1'),
          matching: find.byType(CheckboxListTile),
        ),
      );
      expect(rowCheckbox.onChanged, isNull);

      await tester.tap(find.text('保存关注设置'));
      await tester.pumpAndSettle();
      expect(_lastFollowResult(tester).forGateway(gateway.id), isEmpty);
    },
  );

  testWidgets(
    'a previously watched subscription without current readings can be unchecked',
    (tester) async {
      _setViewport(tester, const Size(390, 844));
      final quota = _quota(
        provider: 'anthropic',
        account: 'old-seat',
        plan: 'Team plan',
        readable: false,
      );
      final initial = const QuotaFollowPreferences().toggle(gateway.id, quota);

      await _openFollowPage(
        tester,
        quotas: [quota],
        preferences: initial,
        hideAliases: true,
      );

      expect(find.text('账号1'), findsOneWidget);
      final rowFinder = find.ancestor(
        of: find.text('账号1'),
        matching: find.byType(CheckboxListTile),
      );
      expect(tester.widget<CheckboxListTile>(rowFinder).onChanged, isNotNull);
      await tester.tap(rowFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存关注设置'));
      await tester.pumpAndSettle();

      expect(_lastFollowResult(tester).forGateway(gateway.id), isEmpty);
    },
  );
}

const gateway = RemoteInstance(
  id: 'gateway-follow',
  name: '测试网关',
  address: 'https://quota.invalid',
  secretReference: 'secret-reference',
  secretVersion: 1,
);

ProviderQuota _quota({
  required String provider,
  required String account,
  required String plan,
  String? displayName,
  bool readable = true,
}) => ProviderQuota(
  provider: provider,
  name: displayName ?? account,
  account: account,
  from: 'subscription',
  plan: plan,
  kind: 'subscription',
  asOf: DateTime.utc(2026, 12, 11),
  readAt: DateTime.utc(2026, 12, 11),
  error: null,
  windows: readable
      ? [
          const QuotaWindow(
            name: '5 小时',
            usedPercent: 40,
            remainingPercent: 60,
            resetAt: null,
            unlimited: false,
            textOnly: false,
            display: '60% 剩余',
            notReadSince: null,
          ),
        ]
      : const [],
);

Future<void> _openFollowPage(
  WidgetTester tester, {
  required List<ProviderQuota> quotas,
  required QuotaFollowPreferences preferences,
  required bool hideAliases,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildMagpieTheme(Brightness.light),
      home: _FollowHost(
        gateway: gateway,
        quotas: quotas,
        preferences: preferences,
        hideAliases: hideAliases,
      ),
    ),
  );
  await tester.tap(find.text('打开关注'));
  await tester.pumpAndSettle();
}

Finder _followScrollable() => find.byType(Scrollable).last;

QuotaFollowPreferences _lastFollowResult(WidgetTester tester) {
  final state = tester.state<_FollowHostState>(find.byType(_FollowHost));
  return state.result ?? state.initialPreferences;
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

class _FollowHost extends StatefulWidget {
  const _FollowHost({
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
  State<_FollowHost> createState() => _FollowHostState();
}

class _FollowHostState extends State<_FollowHost> {
  QuotaFollowPreferences? result;
  late QuotaFollowPreferences initialPreferences = widget.preferences;

  Future<void> _open() async {
    final value = await Navigator.of(context).push<QuotaFollowPreferences>(
      MaterialPageRoute(
        builder: (_) => QuotaFollowPage(
          gateway: widget.gateway,
          quotas: widget.quotas,
          preferences: widget.preferences,
          hideAliases: widget.hideAliases,
        ),
      ),
    );
    if (value != null && mounted) setState(() => result = value);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ElevatedButton(onPressed: _open, child: const Text('打开关注')),
          Text(result == null ? '未保存' : '返回 ${result!.maxItems}'),
        ],
      ),
    ),
  );
}
