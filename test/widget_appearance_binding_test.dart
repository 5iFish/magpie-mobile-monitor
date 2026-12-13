import 'package:flutter_test/flutter_test.dart';
import 'package:magpie_monitor/widgets/widget_bridge.dart';

void main() {
  test('old binding records keep the default appearance after upgrade', () {
    final binding = WidgetBinding.fromMap({
      'widgetId': 12,
      'id': 'gateway-id',
      'template': 'overview',
      'period': 'today',
    });

    expect(binding.backgroundColor, isNull);
    expect(binding.backgroundAlpha, 1);
    expect(binding.toMap()['backgroundColor'], isNull);
    expect(binding.toMap()['backgroundAlpha'], 1);
  });

  test('appearance serialization preserves a custom color and bounded opacity', () {
    final binding = WidgetBinding.fromMap({
      'widgetId': 12,
      'id': 'gateway-id',
      'template': 'overview',
      'backgroundColor': '#aBc123',
      'backgroundAlpha': 0.65,
    });

    expect(binding.backgroundColor, '#ABC123');
    expect(binding.backgroundAlpha, 0.65);
    expect(binding.toMap()['backgroundColor'], '#ABC123');
    expect(binding.toMap()['backgroundAlpha'], 0.65);
  });

  test('malformed colors and opacity values fall back to safe defaults', () {
    for (final invalid in ['red', '#12', '#12345g', ' #123456 ']) {
      final binding = WidgetBinding.fromMap({
        'widgetId': 12,
        'id': 'gateway-id',
        'template': 'overview',
        'backgroundColor': invalid,
        'backgroundAlpha': double.nan,
      });
      expect(binding.backgroundColor, isNull);
      expect(binding.backgroundAlpha, 1);
    }
  });

  test('opacity values are clamped into the readable UI range', () {
    final tooTransparent = WidgetBinding.fromMap({
      'widgetId': 12,
      'id': 'gateway-id',
      'template': 'overview',
      'backgroundAlpha': -5,
    });
    final tooOpaque = WidgetBinding.fromMap({
      'widgetId': 13,
      'id': 'gateway-id',
      'template': 'overview',
      'backgroundAlpha': 5,
    });

    expect(tooTransparent.backgroundAlpha, 0.35);
    expect(tooOpaque.backgroundAlpha, 1);
  });
}
