import 'dart:convert';

import 'usage_trend.dart';

class UsageTrendPreferences {
  const UsageTrendPreferences({
    this.period = UsageTrendPeriod.today,
    this.metric = UsageTrendMetric.tokens,
    this.style = UsageTrendChartStyle.bars,
    this.refreshSeconds = 5,
  });
  static const storageKey = 'home_usage_chart';
  final UsageTrendPeriod period;
  final UsageTrendMetric metric;
  final UsageTrendChartStyle style;
  final int refreshSeconds;

  String encode() => jsonEncode({
    'period': period.query,
    'metric': metric.query,
    'style': style.name,
    'refreshSeconds': refreshSeconds,
  });

  factory UsageTrendPreferences.decode(String source) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const UsageTrendPreferences();
    }
    if (decoded is! Map<String, dynamic>) return const UsageTrendPreferences();
    final settings = decoded;
    return UsageTrendPreferences(
      period:
          UsageTrendPeriod.values
              .where((v) => v.query == settings['period'])
              .firstOrNull ??
          UsageTrendPeriod.today,
      metric:
          UsageTrendMetric.values
              .where((v) => v.query == settings['metric'])
              .firstOrNull ??
          UsageTrendMetric.tokens,
      style:
          UsageTrendChartStyle.values
              .where((v) => v.name == settings['style'])
              .firstOrNull ??
          UsageTrendChartStyle.bars,
      refreshSeconds:
          const [
                0,
                5,
                10,
                30,
                60,
                300,
                900,
                1800,
              ].contains(decoded['refreshSeconds']) &&
              decoded['refreshSeconds'] is int
          ? decoded['refreshSeconds'] as int
          : 5,
    );
  }
}
