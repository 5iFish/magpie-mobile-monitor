import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/app_theme.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/monitor/monitor_page.dart';
import 'package:magpie_monitor/monitor/dashboard_preferences.dart';
import 'package:magpie_monitor/routes/route_attempt_path.dart';
import 'package:magpie_monitor/routes/route_feed_parser.dart';
import 'package:magpie_monitor/routes/route_monitor_state.dart';
import 'package:magpie_monitor/usage/usage_models.dart';
import 'package:magpie_monitor/usage/quota_follow_preferences.dart';

void main() {
  test(
    'round-trips provider pool metadata and rejects private pool labels',
    () {
      final quota = ProviderQuota.fromJson({
        'provider': 'agy-cpa',
        'name': 'agy-cpa',
        'user': 'first@example.invalid',
        'from': 'subscription',
        'kind': 'subscription',
        'windows': [
          _liveQuotaWindow(
            '5 hours',
            pool: 'Gemini',
            remaining: 80,
            resetsAt: '2026-12-11T18:00:00Z',
            aside: true,
          ),
        ],
      });
      final cached = ProviderQuota.fromJson(quota.toJson()).windows.single;

      expect(cached.pool, 'Gemini');
      expect(cached.aside, isTrue);
      expect(cached.toJson()['pool'], 'Gemini');
      expect(cached.toJson()['aside'], isTrue);
      expect(
        QuotaWindow.fromJson({
          'name': '5 hours',
          'pool': 'private@example.invalid',
        }).pool,
        isNull,
      );
      expect(
        QuotaWindow.fromJson({
          'name': '5 hours',
          'pool': 'https://private.example.invalid/path',
        }).pool,
        isNull,
      );
      final keyLikeLabel = ['sk', List.filled(32, 'x').join()].join('-');
      expect(
        QuotaWindow.fromJson({'name': '5 hours', 'pool': keyLikeLabel}).pool,
        isNull,
      );
      final serializedWindow = jsonEncode(cached.toJson());
      expect(serializedWindow, contains('Gemini'));
      expect(serializedWindow, isNot(contains('@')));
      expect(serializedWindow, isNot(contains('https://')));
      expect(serializedWindow, isNot(contains(keyLikeLabel)));
    },
  );

  testWidgets(
    'watched subscriptions lead both views without hiding other providers or borrowing another seat',
    (tester) async {
      final other = _quota('Other', 'weekly', 1, account: 'low');
      final first = _quota('Same', 'weekly', 2, account: 'unwatched');
      final watched = _quota('Same', 'daily', 70, account: 'chosen');
      final prefs = const QuotaFollowPreferences().toggle('g', watched);
      Future<void> show(bool expanded) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [
                  QuotaReadings(
                    gatewayId: 'g',
                    follows: prefs,
                    quotas: [other, first, watched],
                    observedAt: null,
                    isStale: false,
                    expanded: expanded,
                  ),
                ],
              ),
            ),
          ),
        );
      }

      await show(false);
      expect(
        tester.getTopLeft(find.text('Same')).dy,
        lessThan(tester.getTopLeft(find.text('Other')).dy),
      );
      expect(find.text('70%'), findsOneWidget);
      expect(find.text('2%'), findsNothing);
      expect(find.textContaining('已关注'), findsOneWidget);
      await show(true);
      expect(
        tester.getTopLeft(find.text('chosen')).dy,
        lessThan(tester.getTopLeft(find.text('其他额度')).dy),
      );
      expect(find.text('1%'), findsOneWidget);
      expect(find.text('2%'), findsOneWidget);
    },
  );

  testWidgets(
    'interleaved Agy quota rows stay contiguous and ordered the same in each account',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 2800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final quotas = [
        _quota('agy-cpa', 'Claude & GPT · 5 hours', 45, account: 'beta-seat'),
        _quota('agy-cpa', 'Claude & GPT · 5 hours', 40, account: 'alpha-seat'),
        _quota('agy-cpa', 'Claude & GPT · 7 days', 41, account: 'beta-seat'),
        _quota('agy-cpa', 'Gemini · 7 days', 42, account: 'alpha-seat'),
        _quota('agy-cpa', 'Gemini · 5 hours', 43, account: 'beta-seat'),
        _quota('agy-cpa', 'Gemini · 5 hours', 44, account: 'alpha-seat'),
        _quota('agy-cpa', 'Gemini · 7 days', 46, account: 'beta-seat'),
        _quota('agy-cpa', 'Claude & GPT · 7 days', 47, account: 'alpha-seat'),
      ];

      for (final sourceRows in [quotas, quotas.reversed.toList()]) {
        for (final expanded in [true, false]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: ListView(
                  children: [
                    QuotaReadings(
                      quotas: sourceRows,
                      observedAt: null,
                      isStale: false,
                      expanded: expanded,
                    ),
                  ],
                ),
              ),
            ),
          );

          double y(Finder finder) => tester.getTopLeft(finder).dy;
          const percentages = [
            '44%',
            '42%',
            '40%',
            '47%',
            '43%',
            '46%',
            '45%',
            '41%',
          ];
          for (var index = 0; index < percentages.length - 1; index++) {
            expect(
              y(find.text(percentages[index])),
              lessThan(y(find.text(percentages[index + 1]))),
              reason: expanded
                  ? 'expanded quota entries must be grouped by account and ordered consistently'
                  : 'summary quota entries must be grouped by account and ordered consistently',
            );
          }

          final alphaFirst = expanded
              ? y(find.text('alpha-seat'))
              : y(find.textContaining('alpha-seat').first);
          final alphaLast = expanded
              ? alphaFirst
              : y(find.textContaining('alpha-seat').last);
          final betaFirst = expanded
              ? y(find.text('beta-seat'))
              : y(find.textContaining('beta-seat').first);
          final betaLast = expanded
              ? betaFirst
              : y(find.textContaining('beta-seat').last);
          expect(alphaFirst, lessThan(betaFirst));
          expect(alphaLast, lessThan(betaFirst));
          expect(betaFirst, lessThanOrEqualTo(betaLast));
        }
      }
    },
  );

  testWidgets(
    'same account labels retain separate stable identities in both quota views',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final quotas = [
        _quota(
          'agy-cpa',
          'Gemini · 5 hours',
          40,
          account: 'shared-seat',
          from: 'oauth',
        ),
        _quota(
          'agy-cpa',
          'Claude & GPT · 5 hours',
          42,
          account: 'shared-seat',
          from: 'api',
        ),
        _quota(
          'agy-cpa',
          'Claude & GPT · 5 hours',
          41,
          account: 'shared-seat',
          from: 'oauth',
        ),
        _quota(
          'agy-cpa',
          'Gemini · 5 hours',
          43,
          account: 'shared-seat',
          from: 'api',
        ),
      ];

      for (final expanded in [true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [
                  QuotaReadings(
                    quotas: quotas,
                    observedAt: null,
                    isStale: false,
                    expanded: expanded,
                  ),
                ],
              ),
            ),
          ),
        );

        const percentages = ['43%', '42%', '40%', '41%'];
        for (var index = 0; index < percentages.length - 1; index++) {
          expect(
            tester.getTopLeft(find.text(percentages[index])).dy,
            lessThan(tester.getTopLeft(find.text(percentages[index + 1])).dy),
          );
        }
        expect(
          expanded
              ? find.text('shared-seat')
              : find.textContaining('shared-seat'),
          findsNWidgets(2),
        );
      }
    },
  );

  testWidgets(
    'separates multiple accounts with themed cards in both quota views',
    (tester) async {
      tester.view.physicalSize = const Size(320, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final quotas = [
        _quota('claude', '5 hours', 30, account: 'alpha-seat'),
        _quota('claude', '5 hours', 70, account: 'beta-seat'),
      ];

      for (final brightness in [Brightness.light, Brightness.dark]) {
        final theme = buildMagpieTheme(brightness);
        for (final expanded in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              themeAnimationDuration: Duration.zero,
              home: Scaffold(
                body: ListView(
                  children: [
                    QuotaReadings(
                      quotas: quotas,
                      observedAt: null,
                      isStale: false,
                      expanded: expanded,
                    ),
                  ],
                ),
              ),
            ),
          );

          final firstCard = find.byKey(const ValueKey('quota-account-card-0'));
          final secondCard = find.byKey(const ValueKey('quota-account-card-1'));
          expect(firstCard, findsOneWidget);
          expect(secondCard, findsOneWidget);
          expect(
            find.descendant(of: firstCard, matching: find.text('alpha-seat')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: firstCard, matching: find.text('30%')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: secondCard, matching: find.text('beta-seat')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: secondCard, matching: find.text('70%')),
            findsOneWidget,
          );
          expect(
            tester.getTopLeft(firstCard).dy,
            lessThan(tester.getTopLeft(secondCard).dy),
          );

          final card = tester.widget<Container>(firstCard);
          final decoration = card.decoration! as BoxDecoration;
          expect(decoration.color, theme.colorScheme.surfaceContainerLow);
          expect(decoration.border, isA<Border>());
          expect((decoration.border! as Border).top.width, 0.75);
          expect(decoration.borderRadius, BorderRadius.circular(14));
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'keeps same-provider accounts separate when their visible email matches',
    (tester) async {
      tester.view.physicalSize = const Size(320, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final quotas = [
        ProviderQuota.fromJson({
          'provider': 'codex',
          'name': 'Codex',
          'user': 'shared@example.invalid',
          'pin': 'codex/account-a',
          'kind': 'subscription',
          'windows': [
            {'name': '5 hours', 'remaining': 28},
            {'name': '7 days', 'remaining': 42},
          ],
        }),
        ProviderQuota.fromJson({
          'provider': 'codex',
          'name': 'Codex',
          'user': 'shared@example.invalid',
          'pin': 'codex/account-b',
          'kind': 'subscription',
          'windows': [
            {'name': '5 hours', 'remaining': 74},
            {'name': '7 days', 'remaining': 19},
          ],
        }),
      ];

      for (final expanded in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [
                  QuotaReadings(
                    quotas: quotas,
                    observedAt: null,
                    isStale: false,
                    expanded: expanded,
                  ),
                ],
              ),
            ),
          ),
        );

        final firstCard = find.byKey(const ValueKey('quota-account-card-0'));
        final secondCard = find.byKey(const ValueKey('quota-account-card-1'));
        expect(firstCard, findsOneWidget);
        expect(secondCard, findsOneWidget);
        expect(
          find.descendant(of: firstCard, matching: find.text('28%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: firstCard, matching: find.text('42%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: secondCard, matching: find.text('74%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: secondCard, matching: find.text('19%')),
          findsOneWidget,
        );
        expect(
          tester.getTopLeft(firstCard).dy,
          lessThan(tester.getTopLeft(secondCard).dy),
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('shows a clear empty state when accounts have no quota readings', (
    tester,
  ) async {
    final quota = ProviderQuota.fromJson({
      'provider': 'codex',
      'name': 'ChatGPT',
      'user': 'shared@example.invalid',
      'pin': 'codex/account-a',
      'kind': 'subscription',
      'windows': const [],
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QuotaReadings(
            quotas: [quota],
            observedAt: DateTime(2026, 12, 10, 12),
            isStale: true,
            expanded: true,
          ),
        ),
      ),
    );

    expect(find.text('远端没有可用额度读数'), findsOneWidget);
    expect(find.text('读数可能已过期'), findsOneWidget);
    expect(find.byKey(const ValueKey('quota-account-card-0')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'keeps a single account in the compact layout without an account card',
    (tester) async {
      final quota = _quota('claude', '5 hours', 64, account: 'single-seat');
      for (final expanded in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [
                  QuotaReadings(
                    quotas: [quota],
                    observedAt: null,
                    isStale: false,
                    expanded: expanded,
                  ),
                ],
              ),
            ),
          ),
        );

        expect(
          find.byKey(const ValueKey('quota-account-card-0')),
          findsNothing,
        );
        expect(find.text('claude'), findsOneWidget);
        expect(find.textContaining('single-seat'), findsOneWidget);
        if (!expanded) {
          expect(find.text('64%'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      }
    },
  );

  test('quota readings preserve their widget key', () {
    final key = UniqueKey();
    final widget = QuotaReadings(
      key: key,
      quotas: const [],
      observedAt: null,
      isStale: false,
    );

    expect(widget.key, same(key));
  });

  testWidgets(
    'a non-email account alias stays hidden in both supplier headings',
    (tester) async {
      final quota = ProviderQuota.fromJson({
        'provider': 'supplier-id',
        'name': 'Private Seat',
        'windows': [
          {'name': 'week', 'remaining': 64},
        ],
      });
      for (final expanded in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: QuotaReadings(
                quotas: [quota],
                observedAt: null,
                isStale: false,
                expanded: expanded,
                hideProviderAliases: true,
              ),
            ),
          ),
        );
        expect(find.text('Private Seat'), findsNothing);
        expect(find.text('supplier-id'), findsOneWidget);
      }
    },
  );

  testWidgets('uses a warning color while the gateway is reconnecting', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MonitorPage(
          instance: const RemoteInstance(
            id: 'home',
            name: '家中网关',
            address: 'https://magpie.example',
            secretReference: 'home-key',
            secretVersion: 1,
          ),
          routeState: RouteMonitorState.empty(),
          summary: null,
          quotas: const [],
          quotaObservedAt: null,
          isSynchronizing: true,
          isStale: false,
          lastUpdatedAt: null,
          onRefresh: () async {},
          onRouteSelected: (_) {},
          onAddGateway: () {},
        ),
      ),
    );

    final status = tester.widget<Text>(find.text('重新连接中'));
    expect(status.style?.color, AppColors.amber);
  });

  testWidgets('shows the provider account alias when privacy hiding is off', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              QuotaReadings(
                quotas: [
                  _quota('claude', '5 小时', 18, account: 'alice@example.com'),
                ],
                observedAt: DateTime(2026, 12, 10, 12),
                isStale: false,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.textContaining('alice@example.com'), findsOneWidget);
  });

  testWidgets('hides the provider account alias when privacy hiding is on', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              QuotaReadings(
                quotas: [
                  _quota('claude', '5 小时', 18, account: 'alice@example.com'),
                ],
                observedAt: DateTime(2026, 12, 10, 12),
                isStale: false,
                hideProviderAliases: true,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.textContaining('alice@example.com'), findsNothing);
    expect(find.textContaining('账号已隐藏'), findsOneWidget);
  });

  final now = DateTime(2026, 12, 10, 12);
  const instance = RemoteInstance(
    id: 'home',
    name: '家中网关',
    address: 'https://magpie.example',
    secretReference: 'home-key',
    secretVersion: 1,
  );

  testWidgets('shows a fallback route and only confirmed Token usage', (
    tester,
  ) async {
    final route = _route(
      id: 'r1',
      agent: 'Claude Code',
      provider: 'anthropic',
      model: 'claude-sonnet-5-5',
      phase: 'responding',
      attempt: 2,
      ttft: 1200,
    );
    final state = RouteMonitorState.empty()
        .applyMessage(
          RouteChanged(
            cursor: 'boot:1',
            kind: 'attempt_started',
            active: 1,
            route: _route(
              id: 'r1',
              agent: 'Claude Code',
              provider: 'openai',
              model: 'gpt-6',
              phase: 'attempt',
              attempt: 1,
              status: 429,
              failed: true,
              fallback: true,
            ),
          ),
          observedAt: now,
        )
        .applyMessage(
          RouteChanged(
            cursor: 'boot:2',
            kind: 'first_content',
            active: 1,
            route: route,
          ),
          observedAt: now,
        );

    await tester.pumpWidget(
      MaterialApp(
        home: MonitorPage(
          instance: instance,
          routeState: state,
          summary: _summary(),
          quotas: const [],
          quotaObservedAt: null,
          isSynchronizing: false,
          isStale: false,
          lastUpdatedAt: now,
          onRefresh: () async {},
          onRouteSelected: (_) {},
          onAddGateway: () {},
        ),
      ),
    );

    final path = find.byType(RouteAttemptPath);
    expect(
      find.descendant(of: path, matching: find.text('Magpie')),
      findsOneWidget,
    );
    final images = tester
        .widgetList<Image>(
          find.descendant(of: path, matching: find.byType(Image)),
        )
        .map((widget) => (widget.image as AssetImage).assetName)
        .toList();
    expect(images, contains('assets/magpie-bird.png'));
    expect(images, contains('assets/icons/claudecode-color.png'));
    expect(find.text('Claude Code'), findsOneWidget);
    expect(find.text('openai'), findsOneWidget);
    expect(find.text('已回退'), findsOneWidget);
    expect(find.text('HTTP 429'), findsOneWidget);
    expect(find.text('1.28M'), findsOneWidget);
    expect(find.textContaining('生成中'), findsNothing);
    expect(find.textContaining('1,294'), findsNothing);
  });

  testWidgets(
    'shows a restrained empty state when there are no active routes',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MonitorPage(
            instance: instance,
            routeState: RouteMonitorState.empty(),
            summary: _summary(),
            quotas: const [],
            quotaObservedAt: null,
            isSynchronizing: false,
            isStale: false,
            lastUpdatedAt: now,
            onRefresh: () async {},
            onRouteSelected: (_) {},
            onAddGateway: () {},
          ),
        ),
      );

      expect(find.text('现在空闲'), findsOneWidget);
      expect(find.text('没有正在处理的请求'), findsOneWidget);
    },
  );

  testWidgets(
    'shows compact route paths for additional active homepage cards',
    (tester) async {
      tester.view.physicalSize = const Size(400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final routeState = RouteMonitorState.empty()
          .applyMessage(
            RouteChanged(
              cursor: 'home:1',
              kind: 'attempt_started',
              active: 1,
              route: _route(
                id: 'r1',
                agent: 'Claude Code',
                provider: 'claude',
                model: 'claude-sonnet',
                phase: 'attempt',
                attempt: 1,
              ),
            ),
            observedAt: now,
          )
          .applyMessage(
            RouteChanged(
              cursor: 'home:2',
              kind: 'attempt_started',
              active: 2,
              route: _route(
                id: 'r2',
                agent: 'Codex',
                provider: 'openai',
                model: 'gpt-5',
                phase: 'attempt',
                attempt: 1,
              ),
            ),
            observedAt: now,
          );
      await tester.pumpWidget(
        MaterialApp(
          home: MonitorPage(
            instance: instance,
            routeState: routeState,
            summary: null,
            quotas: const [],
            quotaObservedAt: null,
            isSynchronizing: false,
            isStale: false,
            lastUpdatedAt: now,
            onRefresh: () async {},
            onRouteSelected: (_) {},
            onAddGateway: () {},
          ),
        ),
      );

      await tester.pump();
      final paths = tester
          .widgetList<RouteAttemptPath>(find.byType(RouteAttemptPath))
          .toList();
      expect(paths, hasLength(2));
      expect(paths.where((path) => path.compact), hasLength(1));
      expect(find.byKey(const ValueKey('route-bird')), findsNWidgets(2));
      expect(find.text('Codex'), findsOneWidget);
    },
  );

  testWidgets('home shows a short live request but no recent route section', (
    tester,
  ) async {
    var state = RouteMonitorState.empty();
    Future<void> update(String phase) async {
      state = state.applyMessage(
        RouteChanged(
          cursor: phase,
          kind: phase == 'done' ? 'request_finished' : 'attempt_started',
          active: phase == 'done' ? 0 : 1,
          route: _route(
            id: 'live',
            agent: 'ZCode',
            provider: 'codex',
            model: 'gpt',
            phase: phase,
            attempt: 1,
          ),
        ),
        observedAt: now,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MonitorPage(
              instance: instance,
              routeState: state,
              summary: null,
              quotas: const [],
              quotaObservedAt: null,
              isSynchronizing: false,
              isStale: false,
              lastUpdatedAt: now,
              onRefresh: () async {},
              onRouteSelected: (_) {},
              onAddGateway: () {},
            ),
          ),
        ),
      );
    }

    await update('attempt');
    await tester.pump(const Duration(milliseconds: 80));
    await update('done');
    expect(state.activeCount, 0);
    await tester.pump(const Duration(milliseconds: 1800));
    expect(find.byKey(const ValueKey('route-bird')), findsOneWidget);
    expect(find.text('最近请求'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(RouteAttemptPath), findsNothing);
    expect(find.text('最近请求'), findsNothing);
    expect(find.text('现在空闲'), findsOneWidget);
  });

  testWidgets(
    'Agy model-only readings collapse to two families in both views',
    (tester) async {
      final quota = quotasFromJson({
        'data': [
          {
            'provider': 'plugin:agy-cpa',
            'name': 'Agy',
            'user': 'seat',
            'windows': [
              {'name': 'Gemini 3.8 Flash (High)', 'remaining': 81},
              {'name': 'gemini-2.5-flash-lite', 'remaining': 26},
              {
                'name': 'Gemini 3.8 Flash (Low)',
                'remaining': 75,
                'pool': 'Gemini 3.8 Flash',
              },
              {'name': 'Claude Opus 4.6 (Thinking)', 'remaining': 43},
              {'name': 'claude-sonnet-4-6', 'remaining': 56},
              {'name': 'GPT-OSS 120B (Medium)', 'remaining': 12},
              {'name': 'gpt-5-codex', 'remaining': 40},
            ],
          },
        ],
      }).single;
      for (final expanded in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: QuotaReadings(
                quotas: [ProviderQuota.fromJson(quota.toJson())],
                observedAt: null,
                isStale: false,
                expanded: expanded,
              ),
            ),
          ),
        );
        expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
        expect(find.textContaining('Gemini'), findsOneWidget);
        expect(find.textContaining('Claude & GPT'), findsOneWidget);
        expect(find.text('26%'), findsOneWidget);
        expect(find.text('12%'), findsOneWidget);
        for (final window in quota.windows) {
          expect(find.textContaining(window.name), findsNothing);
        }
      }
    },
  );

  testWidgets(
    'Agy keeps periods distinct when model names include the duration',
    (tester) async {
      final quotas = quotasFromJson([
        {
          'provider': 'plugin:agy-cli',
          'name': 'Agy',
          'windows': [
            {'name': 'Gemini 3 Flash · 5 hours', 'remaining': 20},
            {'name': 'Gemini 3 Pro · 5 hours', 'remaining': 70},
            {'name': 'Gemini 3 Flash · 7 days', 'remaining': 13},
            {'name': 'Gemini 3 Pro · 7 days', 'remaining': 55},
            {'name': 'Claude Opus 5.5 · 5 小时', 'remaining': 2},
            {'name': 'Claude/GPT · 5 小时', 'remaining': 61},
          ],
        },
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuotaReadings(
              quotas: quotas,
              observedAt: null,
              isStale: false,
            ),
          ),
        ),
      );
      expect(find.byType(LinearProgressIndicator), findsNWidgets(3));
      expect(find.text('20%'), findsOneWidget);
      expect(find.text('13%'), findsOneWidget);
      expect(find.text('61%'), findsOneWidget);
      expect(find.textContaining('Flash'), findsNothing);
    },
  );

  testWidgets('Agy uses pool readings even if the API omits pool on models', (
    tester,
  ) async {
    final quotas = quotasFromJson([
      {
        'provider': 'antigravity',
        'windows': [
          {'name': 'Gemini 3 Pro', 'remaining': 1},
          {'name': 'Gemini · 5 hours', 'remaining': 76},
          {'name': 'Gemini · 7 days', 'pool': 'Gemini', 'remaining': 34},
          {'name': 'Claude Sonnet 4.6', 'remaining': 2},
          {'name': 'GPT-OSS 120B', 'remaining': 3},
          {
            'name': 'Claude & GPT · 5 hours',
            'pool': 'Claude & GPT',
            'remaining': 52,
          },
          {'name': 'Credits', 'remaining': 17},
        ],
      },
      {
        'provider': 'other',
        'windows': [
          {'name': 'Gemini 3 Pro', 'remaining': 91},
          {'name': 'Gemini 3 Flash', 'remaining': 92},
        ],
      },
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              QuotaReadings(quotas: quotas, observedAt: null, isStale: false),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(LinearProgressIndicator), findsNWidgets(6));
    for (final n in [76, 34, 52, 17, 91, 92]) {
      expect(find.text('$n%'), findsOneWidget);
    }
    expect(find.textContaining('Gemini 3 Pro'), findsOneWidget);
    expect(find.textContaining('Gemini 3 Flash'), findsOneWidget);
  });

  testWidgets(
    'shows each shared pool window and one strictest model fallback per account',
    (tester) async {
      final firstAccount = _agyQuotaFixture();
      final secondAccount = ProviderQuota.fromJson({
        ..._agyQuotaFixture().toJson(),
        'name': 'agy-cpa seat',
        'user': 'second@example.invalid',
        'windows': [
          _liveQuotaWindow(
            'Gemini model 01',
            pool: 'Gemini',
            remaining: 2,
            resetsAt: '2026-12-11T18:00:00Z',
          ),
        ],
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                QuotaReadings(
                  quotas: [firstAccount, secondAccount],
                  observedAt: DateTime.utc(2026, 12, 11),
                  isStale: false,
                  hideProviderAliases: true,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('agy-cpa'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(7));
      expect(find.text('2%'), findsOneWidget);
      expect(find.text('80%'), findsNWidgets(2));
      expect(find.text('70%'), findsNWidgets(4));
      expect(find.textContaining('Gemini model 01'), findsNothing);
      expect(find.textContaining('Gemini model 18'), findsNothing);
      expect(find.text('账号已隐藏'), findsNWidgets(2));
      expect(find.textContaining('first@example.invalid'), findsNothing);
      expect(find.textContaining('second@example.invalid'), findsNothing);
    },
  );

  testWidgets(
    'shows shared Agy pool windows instead of duplicate model windows',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 2800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                QuotaReadings(
                  quotas: [
                    _agyQuotaFixture(),
                    ProviderQuota.fromJson({
                      ..._agyQuotaFixture().toJson(),
                      'user': 'second@example.invalid',
                      'windows': [
                        _liveQuotaWindow(
                          'Gemini model 02',
                          pool: 'Gemini',
                          remaining: 80,
                          resetsAt: '2026-12-11T18:00:00Z',
                        ),
                      ],
                    }),
                  ],
                  observedAt: DateTime.utc(2026, 12, 11),
                  isStale: false,
                  expanded: true,
                  hideProviderAliases: true,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('5 hours'), findsNWidgets(3));
      expect(find.text('7 days'), findsNWidgets(3));
      expect(find.text('Gemini model 18'), findsNothing);
      expect(find.text('Gemini model 02'), findsNothing);
      expect(find.text('模型最低余量'), findsOneWidget);
      expect(find.text('4%'), findsNothing);
      expect(find.text('80%'), findsNWidgets(3));
      expect(find.text('70%'), findsNWidgets(4));
      expect(find.text('Claude & GPT'), findsOneWidget);
      expect(find.text('Claude & GPT-OSS'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(7));
      expect(find.textContaining('补充额度'), findsNWidgets(6));
      expect(find.text('账号已隐藏'), findsNWidgets(2));
      expect(find.textContaining('first@example.invalid'), findsNothing);
      expect(find.textContaining('second@example.invalid'), findsNothing);
    },
  );

  testWidgets(
    'shows one model fallback for each pool period without a shared window',
    (tester) async {
      final quota = ProviderQuota.fromJson({
        'provider': 'agy-cpa',
        'name': 'agy-cpa',
        'user': 'first@example.invalid',
        'readAt': '2026-12-11T12:00:00Z',
        'windows': [
          _liveQuotaWindow(
            'Gemini model Alpha',
            pool: 'Gemini',
            remaining: 80,
            resetsAt: '2026-12-11T18:00:00Z',
          ),
          _liveQuotaWindow(
            'Gemini model Beta',
            pool: 'Gemini',
            remaining: 12,
            resetsAt: '2026-12-11T18:00:00Z',
          ),
          _liveQuotaWindow(
            'Gemini · 7 days',
            pool: 'Gemini',
            remaining: 65,
            resetsAt: '2026-12-16T12:00:00Z',
            aside: true,
          ),
        ],
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                QuotaReadings(
                  quotas: [quota],
                  observedAt: DateTime.utc(2026, 12, 11),
                  isStale: false,
                  expanded: true,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Gemini model Alpha'), findsNothing);
      expect(find.text('Gemini model Beta'), findsNothing);
      expect(find.text('5 小时'), findsOneWidget);
      expect(find.text('Gemini · 7 days'), findsNothing);
      expect(find.text('12%'), findsOneWidget);
      expect(find.text('65%'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
    },
  );

  testWidgets(
    'keeps pool-prefixed periods side by side even when both read the same',
    (tester) async {
      final quota = ProviderQuota.fromJson({
        'provider': 'a',
        'name': 'A',
        'windows': [
          for (final period in ['5 hours', '7 days'])
            _liveQuotaWindow(
              'Gemini · $period',
              pool: 'Gemini',
              remaining: 100,
              resetsAt: '2026-12-11T18:00:00Z',
              aside: true,
            ),
        ],
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuotaReadings(
              quotas: [quota],
              observedAt: null,
              isStale: false,
              expanded: true,
            ),
          ),
        ),
      );
      final five = find.text('5 hours');
      final week = find.text('7 days');
      expect(five, findsOneWidget);
      expect(week, findsOneWidget);
      expect(tester.getTopLeft(five).dy, isNot(tester.getTopLeft(week).dy));
      expect(find.text('100%'), findsNWidgets(2));
      expect(find.textContaining('个模型共享'), findsNothing);
    },
  );

  testWidgets('shows 18 percent remaining and keeps unknown windows unknown', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MonitorPage(
          instance: instance,
          routeState: RouteMonitorState.empty(),
          summary: _summary(),
          quotas: [
            _quota(
              'claude',
              '5 小时',
              18,
              resetAt: now.add(const Duration(hours: 2)),
            ),
            _quota('codex', '每周', null),
          ],
          quotaObservedAt: now,
          isSynchronizing: false,
          isStale: false,
          lastUpdatedAt: now,
          onRefresh: () async {},
          onRouteSelected: (_) {},
          onAddGateway: () {},
        ),
      ),
    );
    expect(find.text('家中网关'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('18%'),
      320,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.text('18%'), findsOneWidget);
    expect(find.text('暂无读数'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets(
    'uses readable dark-mode token colors and hides indeterminate quota bars',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMagpieTheme(Brightness.dark),
          home: MonitorPage(
            instance: instance,
            routeState: RouteMonitorState.empty(),
            summary: _summary(),
            quotas: [
              ProviderQuota(
                provider: 'unlimited-provider',
                name: 'Unlimited',
                plan: null,
                kind: 'subscription',
                asOf: now,
                readAt: now,
                error: null,
                windows: const [
                  QuotaWindow(
                    name: '无限额度',
                    usedPercent: null,
                    remainingPercent: null,
                    resetAt: null,
                    unlimited: true,
                    textOnly: false,
                    display: null,
                    notReadSince: null,
                  ),
                ],
              ),
            ],
            quotaObservedAt: now,
            isSynchronizing: false,
            isStale: false,
            lastUpdatedAt: now,
            onRefresh: () async {},
            onRouteSelected: (_) {},
            onAddGateway: () {},
          ),
        ),
      );
      final total = tester.widget<Text>(find.text('1.28M'));
      expect(total.style?.color, MagpieColors.dark.ink);
      await tester.scrollUntilVisible(
        find.text('不限量'),
        320,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('不限量'), findsOneWidget);
    },
  );

  testWidgets('applies the saved module order and visibility', (tester) async {
    tester.view.physicalSize = const Size(400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dashboard = DashboardPreferences.defaults
        .reorder(from: 2, to: 0)
        .setVisible(DashboardModule.activeRoutes, false);
    await tester.pumpWidget(
      MaterialApp(
        home: MonitorPage(
          instance: instance,
          routeState: RouteMonitorState.empty(),
          summary: _summary(),
          quotas: const [],
          quotaObservedAt: null,
          isSynchronizing: false,
          isStale: false,
          lastUpdatedAt: now,
          onRefresh: () async {},
          onRouteSelected: (_) {},
          onAddGateway: () {},
          dashboard: dashboard,
        ),
      ),
    );

    expect(find.text('正在处理'), findsNothing);
    expect(
      tester.getTopLeft(find.text('额度')).dy,
      lessThan(tester.getTopLeft(find.text('用量趋势')).dy),
    );
  });
}

RouteActivity _route({
  required String id,
  required String agent,
  required String provider,
  required String model,
  required String phase,
  required int attempt,
  int? status,
  bool failed = false,
  bool fallback = false,
  int? ttft,
}) => RouteActivity(
  id: id,
  agent: agent,
  provider: provider,
  model: model,
  phase: phase,
  attempt: attempt,
  status: status,
  failed: failed,
  fallback: fallback,
  ttftMilliseconds: ttft,
);

UsageSummary _summary() => UsageSummary.fromJson({
  'period': 'today',
  'input': 940000,
  'output': 210000,
  'cache_read': 100000,
  'cache_write': 30000,
  'series': [],
});

ProviderQuota _agyQuotaFixture() {
  final windows = <Map<String, Object?>>[];
  for (var index = 0; index < 17; index++) {
    windows.add(
      _liveQuotaWindow(
        'Gemini model ${index + 1}',
        pool: 'Gemini',
        remaining: 80,
        resetsAt: '2026-12-11T18:00:00Z',
      ),
    );
  }
  windows.add(
    _liveQuotaWindow(
      'Gemini model 18',
      pool: 'Gemini',
      remaining: 4,
      resetsAt: '2026-12-11T18:00:00Z',
    ),
  );
  windows.addAll([
    _liveQuotaWindow(
      'Gemini · 5 hours',
      pool: 'Gemini',
      remaining: 80,
      resetsAt: '2026-12-11T18:00:00Z',
      aside: true,
    ),
    _liveQuotaWindow(
      'Gemini · 7 days',
      pool: 'Gemini',
      remaining: 80,
      resetsAt: '2026-12-16T12:00:00Z',
      aside: true,
    ),
    for (final pool in ['Claude & GPT', 'Claude & GPT-OSS'])
      _liveQuotaWindow(
        '$pool · 5 hours',
        pool: pool,
        remaining: 70,
        resetsAt: '2026-12-11T18:00:00Z',
        aside: true,
      ),
    for (final pool in ['Claude & GPT', 'Claude & GPT-OSS'])
      _liveQuotaWindow(
        '$pool · 7 days',
        pool: pool,
        remaining: 70,
        resetsAt: '2026-12-16T12:00:00Z',
        aside: true,
      ),
  ]);
  assert(windows.length == 24);
  return ProviderQuota.fromJson({
    'provider': 'agy-cpa',
    'name': 'agy-cpa',
    'user': 'first@example.invalid',
    'from': 'subscription',
    'kind': 'subscription',
    'readAt': '2026-12-11T12:00:00Z',
    'windows': windows,
  });
}

Map<String, Object?> _liveQuotaWindow(
  String name, {
  required String pool,
  required double remaining,
  required String resetsAt,
  bool aside = false,
}) => {
  'name': name,
  'pool': pool,
  'aside': aside,
  'used': 100 - remaining,
  'remaining': remaining,
  'resetsAt': resetsAt,
  'unlimited': false,
  'text': false,
  'display': null,
  'notReadSince': null,
};

ProviderQuota _quota(
  String provider,
  String window,
  double? remaining, {
  DateTime? resetAt,
  String account = '',
  String pin = '',
  String kind = 'subscription',
  String from = '',
}) => ProviderQuota(
  provider: provider,
  name: provider,
  account: account,
  pin: pin,
  from: from,
  plan: null,
  kind: kind,
  asOf: DateTime(2026, 12, 10, 12),
  readAt: DateTime(2026, 12, 10, 12),
  error: null,
  windows: [
    QuotaWindow(
      name: window,
      usedPercent: remaining == null ? null : 100 - remaining,
      remainingPercent: remaining,
      resetAt: resetAt,
      unlimited: false,
      textOnly: false,
      display: null,
      notReadSince: null,
    ),
  ],
);
