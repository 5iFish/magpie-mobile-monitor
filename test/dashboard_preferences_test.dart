import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/monitor/dashboard_preferences.dart';

void main() {
  test('stores module order and visibility without dropping defaults', () {
    final preferences = DashboardPreferences.defaults
        .reorder(from: 2, to: 0)
        .setVisible(DashboardModule.tokenUsage, false);

    final restored = DashboardPreferences.decode(preferences.encode());

    expect(restored.order, [
      DashboardModule.quotas,
      DashboardModule.activeRoutes,
      DashboardModule.tokenUsage,
    ]);
    expect(restored.hidden, {DashboardModule.tokenUsage});
    expect(restored.isVisible(DashboardModule.quotas), isTrue);
  });

  test('repairs unknown and incomplete stored preferences', () {
    final restored = DashboardPreferences.decode(
      '{"order":["tokenUsage","unknown","tokenUsage"],"hidden":["invalid"]}',
    );

    expect(restored.order, [
      DashboardModule.tokenUsage,
      DashboardModule.activeRoutes,
      DashboardModule.quotas,
    ]);
    expect(restored.hidden, isEmpty);
  });
}
