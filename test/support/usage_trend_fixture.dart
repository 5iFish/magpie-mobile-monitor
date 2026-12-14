import 'package:magpie_monitor/usage/usage_time_zone.dart';
import 'package:magpie_monitor/usage/usage_trend.dart';

// 固定离线测试的手机时区，不依赖开发机或 CI 的系统设置。
UsageLocalTime shanghaiTime(DateTime instant) {
  const offset = Duration(hours: 8);
  return UsageLocalTime(instant.add(offset), offset);
}

UsageTrend shanghaiTrend(Map<String, dynamic> json) =>
    UsageTrend.fromJson(json, local: shanghaiTime);

/// 仅用于测试入口的模拟网关响应。所有维度来自同一组虚构已结束请求。
Map<String, dynamic> usageTrendFixture(
  UsageTrendPeriod period, {
  Map<String, String> filters = const {},
  int modelCount = 8,
  bool empty = false,
  bool timed = true,
}) {
  final now = DateTime.utc(2026, 12, 13, 16, 30, 45);
  final today = DateTime.utc(2026, 12, 13, 4);
  final start = switch (period) {
    UsageTrendPeriod.today => today,
    UsageTrendPeriod.last24Hours => now.subtract(const Duration(hours: 24)),
    UsageTrendPeriod.sevenDays => today.subtract(const Duration(days: 6)),
    UsageTrendPeriod.thirtyDays => today.subtract(const Duration(days: 29)),
  };
  final hours =
      period == UsageTrendPeriod.today ||
      period == UsageTrendPeriod.last24Hours;
  final count = switch (period) {
    UsageTrendPeriod.today => 24,
    UsageTrendPeriod.last24Hours => 25,
    UsageTrendPeriod.sevenDays => 7,
    UsageTrendPeriod.thirtyDays => 30,
  };
  // Asia/Shanghai 日界线 04:00：dayzone wire 的时钟和偏移均向前平移四小时。
  String wire(DateTime realClock) =>
      '${realClock.subtract(const Duration(hours: 4)).toIso8601String().replaceFirst('Z', '')}+04:00';
  const names = [
    'Claude Sonnet',
    'GPT-6',
    'Gemini Flash',
    'Claude Opus',
    'GPT-6 Codex',
    'Gemini Pro',
    'DeepSeek V3',
    'Qwen Coder',
  ];
  const providers = ['Anthropic', 'OpenAI', 'Google'];
  const agents = ['Claude Code', 'Codex', 'Gemini CLI'];
  const keys = ['团队密钥', '移动客户端', '无网关密钥'];
  final dimensionNames = <String, Map<String, String>>{
    for (final split in UsageTrendSplit.values) split.query: {},
  };
  final allBy = <String, Map<String, Map<String, num>>>{
    for (final split in UsageTrendSplit.values) split.query: {},
  };
  final selectedBy = <String, Map<String, Map<String, num>>>{
    for (final split in UsageTrendSplit.values) split.query: {},
  };
  final total = _zero();
  final points = <Map<String, dynamic>>[];
  for (var bucket = 0; bucket < count; bucket++) {
    final clock = start.add(
      hours ? Duration(hours: bucket) : Duration(days: bucket),
    );
    final pointTotal = _zero();
    final by = <String, Map<String, Map<String, num>>>{
      for (final split in UsageTrendSplit.values) split.query: {},
    };
    final day =
        '${clock.year}-${clock.month.toString().padLeft(2, '0')}-${clock.day.toString().padLeft(2, '0')}';
    for (var model = 0; model < modelCount; model++) {
      final ids = {
        'model': 'model-$model',
        'modelAt': 'p${model % 3}/model-$model',
        'provider': 'p${model % 3}',
        'agent': 'a${model % 3}',
        'callerKey': model % 3 == 2 ? 'none' : 'k${model % 3}',
      };
      final name = model < names.length ? names[model] : '测试模型 $model';
      final labels = {
        'model': name,
        'modelAt': '$name · ${providers[model % 3]}',
        'provider': providers[model % 3],
        'agent': agents[model % 3],
        'callerKey': keys[model % 3],
      };
      for (final entry in ids.entries) {
        dimensionNames[entry.key]![entry.value] = labels[entry.key]!;
      }
      final signal = ((bucket + 4) * (model + 3) * 97) % 187;
      final failed = signal % 23 == 0;
      if (empty ||
          clock.isAfter(now) ||
          signal == 0 ||
          filters.entries.any(
            (e) => ids.containsKey(e.key) && ids[e.key] != e.value,
          ) ||
          filters['failed'] == '1' && !failed ||
          filters['via'] == 'direct' ||
          filters.containsKey('q') &&
              !name.toLowerCase().contains(filters['q']!.toLowerCase())) {
        continue;
      }
      final tokens = 400 + signal * 163;
      final input = (tokens * .36).round(), output = (tokens * .18).round();
      final cacheRead = (tokens * .44).round(),
          cacheWrite = tokens - input - output - cacheRead;
      final calls = 1 + signal % 3;
      final value = <String, num>{
        ..._zero(),
        'calls': calls,
        'errors': failed ? 1 : 0,
        'input': input,
        'output': output,
        'cache_read': cacheRead,
        'cache_write': cacheWrite,
        'reasoning': (output * .1).round(),
        'cost': tokens * .000002,
        if (timed) 'timed': calls,
        if (timed) 'ttft_ms': (250 + signal * 13) * calls,
        if (timed) 'decode_n': calls,
        if (timed) 'decode_ms': 25000 * calls,
        if (timed) 'decode_out': output,
        'up_bytes': tokens * 19,
        'down_bytes': tokens * 5,
      };
      _add(pointTotal, value);
      final keepDay = !filters.containsKey('day') || filters['day'] == day;
      if (keepDay) _add(total, value);
      for (final entry in ids.entries) {
        _add(by[entry.key]!.putIfAbsent(entry.value, _zero), value);
        _add(allBy[entry.key]!.putIfAbsent(entry.value, _zero), value);
        if (keepDay) {
          _add(selectedBy[entry.key]!.putIfAbsent(entry.value, _zero), value);
        }
      }
    }
    points.add({
      ...pointTotal,
      'label': hours
          ? clock.hour.toString().padLeft(2, '0')
          : '${clock.month}/${clock.day}',
      'time': wire(clock),
      'by': {
        for (final dimension in by.entries)
          dimension.key: {
            for (final entry in dimension.value.entries.take(24))
              entry.key: {
                'calls': entry.value['calls'],
                'tokens': _tokens(entry.value),
                'cost': entry.value['cost'],
                for (final key in [
                  'timed',
                  'ttft_ms',
                  'decode_ms',
                  'decode_out',
                  'up_bytes',
                  'down_bytes',
                ])
                  if (entry.value.containsKey(key)) key: entry.value[key],
              },
          },
      },
    });
  }
  Map<String, dynamic> shares(
    Map<String, Map<String, Map<String, num>>> source,
  ) => {
    for (final dimension in source.entries)
      dimension.key: [
        for (final entry in dimension.value.entries)
          {
            'id': entry.key,
            'name': dimensionNames[dimension.key]![entry.key],
            ...entry.value,
          },
      ],
  };
  return {
    'period': period.query,
    'bucket': hours ? 'hour' : 'day',
    'zone': 'Asia/Shanghai',
    'dayStart': 4,
    'since': wire(start),
    'until': wire(now),
    'total': total['calls'],
    'offset': 0,
    'rows': [],
    ...total,
    'series': points,
    'by': shares(selectedBy),
    if (filters['day'] != null) 'chartBy': shares(allBy),
    'day': filters['day'] ?? '',
    for (final entry in const {
      'agents': 'agent',
      'providers': 'provider',
      'callerKeys': 'callerKey',
    }.entries)
      entry.key: [
        for (final option in dimensionNames[entry.value]!.entries)
          {'id': option.key, 'name': option.value},
      ],
    'accounts': [],
    'computers': [],
    'purposes': ['chat'],
  };
}

Map<String, num> _zero() => {
  'calls': 0,
  'errors': 0,
  'input': 0,
  'output': 0,
  'cache_read': 0,
  'cache_write': 0,
  'reasoning': 0,
  'cost': 0,
  'unpriced': 0,
};
void _add(Map<String, num> to, Map<String, num> from) {
  for (final entry in from.entries) {
    to[entry.key] = (to[entry.key] ?? 0) + entry.value;
  }
}

int _tokens(Map<String, num> value) =>
    (value['input']! +
            value['output']! +
            value['cache_read']! +
            value['cache_write']!)
        .toInt();
