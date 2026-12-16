import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:magpie_monitor/app_theme.dart';
import 'package:magpie_monitor/connections/remote_instance.dart';
import 'package:magpie_monitor/monitor/dashboard_preferences.dart';
import 'package:magpie_monitor/monitor/monitor_page.dart';
import 'package:magpie_monitor/routes/route_detail_page.dart';
import 'package:magpie_monitor/routes/route_feed_parser.dart';
import 'package:magpie_monitor/routes/route_monitor_state.dart';

void main() {
  testWidgets('the home route module opens the secondary Recent routes page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = _state(
      active: [_activity('live-home', 'Home Agent', phase: 'responding')],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMagpieTheme(Brightness.light),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(
            builder: (context) => Scaffold(
              body: MonitorPage(
                instance: _instance,
                routeState: state,
                summary: null,
                quotas: const [],
                quotaObservedAt: null,
                isSynchronizing: false,
                isStale: false,
                lastUpdatedAt: DateTime.utc(2026, 12, 16),
                onRefresh: () async {},
                onRouteSelected: (_) {},
                onOpenRecentRoutes: () {
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => RouteListPage(
                        instance: _instance,
                        state: state,
                        ledgerRows: const [],
                        isSynchronizing: false,
                        isStale: false,
                        lastSuccessfulReadAt: DateTime.utc(2026, 12, 16),
                        onRouteSelected: (_) {},
                        onRefresh: () async {},
                      ),
                    ),
                  );
                },
                onAddGateway: () {},
                dashboard: const DashboardPreferences(
                  order: dashboardModules,
                  hidden: {DashboardModule.tokenUsage, DashboardModule.quotas},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('最近路由'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('本机最近观察'), findsOneWidget);
    expect(find.textContaining('不能代表服务器完整历史'), findsOneWidget);
  });

  testWidgets('separates active routes from capped local observations', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = _state(
      active: [_activity('live1', 'Live Agent', phase: 'responding')],
      recent: [_activity('done1', 'Completed Agent', phase: 'done')],
    );

    await tester.pumpWidget(_app(state));
    await tester.pumpAndSettle();

    expect(find.text('最近路由'), findsOneWidget);
    expect(find.text('本机最近观察'), findsOneWidget);
    expect(find.textContaining('本机最近 20 条'), findsOneWidget);
    expect(find.textContaining('不能代表服务器完整历史'), findsOneWidget);
    expect(find.textContaining('请求账本为准'), findsOneWidget);
    expect(find.text('Live Agent'), findsWidgets);
    expect(find.text('Completed Agent'), findsWidgets);
    expect(
      tester.getTopLeft(find.text('处理中').last).dy,
      lessThan(tester.getTopLeft(find.text('本机最近观察')).dy),
    );
  });

  testWidgets('shows reconnecting and stale states from controller flags', (
    tester,
  ) async {
    final lastRead = DateTime.utc(2026, 12, 16, 10, 20);
    await tester.pumpWidget(
      _app(
        RouteMonitorState.empty(),
        isSynchronizing: true,
        isStale: true,
        lastSuccessfulReadAt: lastRead,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('重新连接中'), findsOneWidget);
    expect(find.textContaining('最近成功读取'), findsOneWidget);

    await tester.pumpWidget(
      _app(
        RouteMonitorState.empty(),
        isSynchronizing: false,
        isStale: true,
        lastSuccessfulReadAt: lastRead,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('数据可能已过期'), findsOneWidget);
  });

  testWidgets(
    'labels cancelled and interrupted routes separately from success',
    (tester) async {
      final state = _state(
        recent: [
          _activity('cancel1', 'Cancelled Agent', phase: 'done', status: 499),
          _activity('drop1', 'Interrupted Agent', phase: 'dropped'),
        ],
      );
      await tester.pumpWidget(_app(state));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, '已取消'));
      await tester.pumpAndSettle();
      expect(find.text('Cancelled Agent'), findsWidgets);
      expect(find.text('Interrupted Agent'), findsNothing);
      final cancelledRow = find
          .ancestor(
            of: find.text('Cancelled Agent').first,
            matching: find.byType(InkWell),
          )
          .first;
      expect(
        find.descendant(of: cancelledRow, matching: find.text('已取消')),
        findsWidgets,
      );

      await tester.tap(find.widgetWithText(ChoiceChip, '跟踪中断'));
      await tester.pumpAndSettle();
      expect(find.text('Interrupted Agent'), findsWidgets);
      expect(find.text('Cancelled Agent'), findsNothing);
      final interruptedRow = find
          .ancestor(
            of: find.text('Interrupted Agent').first,
            matching: find.byType(InkWell),
          )
          .first;
      expect(
        find.descendant(
          of: interruptedRow,
          matching: find.text('跟踪中断'),
        ),
        findsWidgets,
      );

      await tester.tap(find.widgetWithText(ChoiceChip, '完成'));
      await tester.pumpAndSettle();
      expect(find.text('Cancelled Agent'), findsNothing);
      expect(find.text('Interrupted Agent'), findsNothing);
    },
  );

  testWidgets(
    'agent filters and route-attempt detail navigation remain available',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final state = _state(
        active: [_activity('live2', 'Agent Alpha', phase: 'responding')],
        recent: [
          _activity(
            'recent2',
            'Agent Beta',
            phase: 'done',
            elapsedMilliseconds: 9876,
            ttftMilliseconds: 1200,
          ),
        ],
      );
      String? openedId;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMagpieTheme(Brightness.light),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Builder(
              builder: (context) => RouteListPage(
                instance: _instance,
                state: state,
                ledgerRows: const [],
                isSynchronizing: false,
                isStale: false,
                lastSuccessfulReadAt: DateTime.utc(2026, 12, 16),
                onRouteSelected: (id) {
                  openedId = id;
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => RouteDetailPage(
                        routeId: id,
                        state: state,
                        ledgerRows: const [],
                      ),
                    ),
                  );
                },
                onRefresh: () async {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Agent'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agent Beta').last);
      await tester.pumpAndSettle();
      expect(find.text('Agent Alpha'), findsNothing);
      expect(find.text('Agent Beta'), findsWidgets);

      await tester.tap(find.text('Agent Beta').last);
      await tester.pumpAndSettle();
      expect(openedId, 'recent2');
      expect(find.text('路由详情'), findsOneWidget);
      expect(find.text('实时路径'), findsOneWidget);
      expect(find.textContaining('耗时'), findsNothing);
      expect(find.textContaining('首段 1.2 秒'), findsWidgets);
    },
  );
}

Widget _app(
  RouteMonitorState state, {
  bool isSynchronizing = false,
  bool isStale = false,
  DateTime? lastSuccessfulReadAt,
}) => MaterialApp(
  theme: buildMagpieTheme(Brightness.light),
  home: MediaQuery(
    data: const MediaQueryData(disableAnimations: true),
    child: RouteListPage(
      instance: _instance,
      state: state,
      ledgerRows: const [],
      isSynchronizing: isSynchronizing,
      isStale: isStale,
      lastSuccessfulReadAt: lastSuccessfulReadAt,
      onRouteSelected: (_) {},
      onRefresh: () async {},
    ),
  ),
);

RouteMonitorState _state({
  List<RouteActivity> active = const [],
  List<RouteActivity> recent = const [],
}) {
  var state = RouteMonitorState.empty();
  var cursor = 0;
  for (final route in active) {
    state = state.applyMessage(
      RouteChanged(
        cursor: 'test:${cursor++}',
        kind: 'attempt_started',
        active: active.length,
        route: route,
      ),
      observedAt: DateTime.utc(2026, 12, 16, 10),
    );
  }
  for (final route in recent) {
    state = state.applyMessage(
      RouteChanged(
        cursor: 'test:${cursor++}',
        kind: 'request_finished',
        active: active.length,
        route: route,
      ),
      observedAt: DateTime.utc(2026, 12, 16, 10, cursor),
    );
  }
  return state;
}

RouteActivity _activity(
  String id,
  String agent, {
  required String phase,
  int? status,
  int? elapsedMilliseconds,
  int? ttftMilliseconds,
}) => RouteActivity(
  id: id,
  agent: agent,
  provider: 'fixture-provider',
  model: 'fixture-model',
  attempt: 1,
  phase: phase,
  status: status,
  elapsedMilliseconds: elapsedMilliseconds,
  ttftMilliseconds: ttftMilliseconds,
  time: DateTime.utc(2026, 12, 16, 9),
);

const _instance = RemoteInstance(
  id: 'fixture',
  name: 'Fixture gateway',
  address: 'http://fixture.invalid',
  secretReference: '',
  secretVersion: 1,
);
