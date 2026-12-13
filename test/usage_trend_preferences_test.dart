import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/usage/usage_time_zone.dart';
import 'package:magpie_monitor/usage/usage_trend.dart';
import 'package:magpie_monitor/usage/usage_trend_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'remembers range metric style and refresh interval without storing filters',
    () {
      const selected = UsageTrendPreferences(
        period: UsageTrendPeriod.last24Hours,
        metric: UsageTrendMetric.cost,
        style: UsageTrendChartStyle.line,
        refreshSeconds: 30,
      );
      final restored = UsageTrendPreferences.decode(selected.encode());
      expect(restored.period, selected.period);
      expect(restored.metric, selected.metric);
      expect(restored.style, selected.style);
      expect(restored.refreshSeconds, 30);
      expect(selected.encode(), isNot(contains('secret')));
    },
  );
  test('unknown or damaged preferences fall back to safe defaults', () {
    for (final value in [
      'broken',
      '[]',
      '{"period":"oops","refreshSeconds":-1}',
      '{"refreshSeconds":5.0}',
    ]) {
      final settings = UsageTrendPreferences.decode(value);
      expect(settings.period, UsageTrendPeriod.today);
      expect(settings.style, UsageTrendChartStyle.bars);
      expect(settings.refreshSeconds, 5);
    }
  });
  test(
    'reads native IANA name and handles unsupported platform explicitly',
    () async {
      const channel = MethodChannel('magpie.mobile/platform');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'timeZone');
        return 'America/Los_Angeles';
      });
      expect(await readDeviceTimeZone(), 'America/Los_Angeles');
      messenger.setMockMethodCallHandler(channel, null);
      expect(await readDeviceTimeZone(), '');
    },
  );
}
