import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:magpie_monitor/app_theme.dart';
import 'package:magpie_monitor/widgets/primary_navigation_bar.dart';

void main() {
  testWidgets(
    'primary navigation contains monitoring, usage, and settings only',
    (tester) async {
      final selected = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMagpieTheme(Brightness.light),
          home: Scaffold(
            bottomNavigationBar: PrimaryNavigationBar(
              selectedIndex: 0,
              onDestinationSelected: selected.add,
            ),
          ),
        ),
      );

      final navigation = tester.widget<NavigationBar>(
        find.byType(NavigationBar),
      );
      expect(navigation.destinations, hasLength(3));
      for (final label in const ['监控', '用量', '设置']) {
        expect(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('路由'),
        ),
        findsNothing,
      );

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('用量'),
        ),
      );
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('设置'),
        ),
      );
      await tester.pump();

      expect(selected, [1, 2]);
    },
  );
}
