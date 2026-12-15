import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'usage_time_zone.dart';

enum UsageTrendPeriod {
  today('today', '今天'),
  last24Hours('last:24h', '24 小时'),
  sevenDays('7d', '近 7 天'),
  thirtyDays('30d', '近 30 天');

  const UsageTrendPeriod(this.query, this.label);
  final String query;
  final String label;
}

enum UsageTrendSplit {
  model('model', '模型'),
  modelAt('modelAt', '模型 · 供应商'),
  provider('provider', '供应商'),
  agent('agent', 'Agent'),
  callerKey('callerKey', '网关密钥');

  const UsageTrendSplit(this.query, this.label);
  final String query;
  final String label;
}

enum UsageTrendMetric {
  tokens('Token', 'tokens'),
  cost('费用', 'cost'),
  calls('请求数', 'calls'),
  speed('吞吐', 'speed'),
  ttft('首字延迟', 'ttft'),
  traffic('流量', 'traffic');

  const UsageTrendMetric(this.label, this.query);
  final String label;
  final String query;
  bool get isMean => this == speed || this == ttft;
}

enum UsageTrendChartStyle { bars, line }

/// 只消费网关汇总，不以已下载账本页推算整个周期。
/// 非 optional 字段缺失时保留未知状态；omitempty 计数按 API 合同视为零。
@immutable
class UsageTrendTotals {
  UsageTrendTotals.fromJson(Map<String, dynamic> json)
    : _values = Map.unmodifiable({
        for (final key in _numericFields)
          if (json[key] case final num value)
            if (value.isFinite && value >= 0) key: value,
      }),
      speedRates = _rateBins(_map(json['rates'])['s']),
      floorRates = _rateBins(_map(json['rates'])['f']),
      hasRates = json['rates'] is Map;

  final Map<String, num> _values;
  final Map<int, int> speedRates;
  final Map<int, int> floorRates;
  final bool hasRates;
  int count(String key) => _values[key]?.toInt() ?? 0;
  bool has(String key) => _values.containsKey(key);
  int get calls => count('calls');
  int get errors => count('errors');
  int get loops => count('loops');
  int get retried => count('retried');
  int get canceled => count('canceled');
  int get input => count('input');
  int get output => count('output');
  int get cacheRead => count('cache_read');
  int get cacheWrite => count('cache_write');
  int get cacheUnknown => count('cache_unknown');
  int get cacheUnknownCalls => count('cache_unknown_calls');
  int get reasoning => count('reasoning');
  double get cost => _values['cost']?.toDouble() ?? 0;
  int get unpriced => count('unpriced');
  int get timed => count('timed');
  int get ttftMs => count('ttft_ms');
  int get decodeMs => count('decode_ms');
  int get decodeOut => count('decode_out');
  int get decodeN => count('decode_n');
  int get floorN => count('floor_n');
  int get upBytes => count('up_bytes');
  int get downBytes => count('down_bytes');
  int get credited => count('credited');
  double get credits => _values['credits']?.toDouble() ?? 0;
  int get tokens =>
      has('tokens') ? count('tokens') : input + output + cacheRead + cacheWrite;
  bool get hasTokens =>
      has('tokens') ||
      has('input') && has('output') && has('cache_read') && has('cache_write');
  int get trafficBytes => upBytes + downBytes;
  int get cachePrompt =>
      math.max(0, input + cacheRead + cacheWrite - cacheUnknown);
  double? get cacheHitRate =>
      has('input') && has('cache_read') && has('cache_write') && cachePrompt > 0
      ? cacheRead / cachePrompt
      : null;
  double? get averageTtftMs =>
      timed > 0 && has('ttft_ms') ? ttftMs / timed : null;

  /// 与 Web ledSpeed 一致：2% 直方图中位数，单样本取精确值；
  /// 老网关没有 rates 时才采用 output / decode time 的兼容口径。
  double? get medianSpeed {
    if (hasRates && decodeN != 1) return usageRateMedian(speedRates);
    final tps = _values['tps']?.toDouble();
    if (tps != null && tps > 0) return tps;
    return decodeMs > 0 && decodeOut > 0 ? decodeOut * 1000 / decodeMs : null;
  }

  double? get medianFloor {
    if (hasRates && floorN != 1) return usageRateMedian(floorRates);
    final ms = count('floor_ms');
    return ms > 0 && count('floor_out') > 0
        ? count('floor_out') * 1000 / ms
        : null;
  }

  bool get usesFloor =>
      medianFloor != null && (medianSpeed == null || floorN > decodeN);
  double? get rankedSpeed => usesFloor ? medianFloor : medianSpeed;

  double? valueFor(UsageTrendMetric metric, {bool ranking = false}) =>
      switch (metric) {
        UsageTrendMetric.tokens => hasTokens ? tokens.toDouble() : null,
        UsageTrendMetric.cost => has('cost') ? cost : null,
        UsageTrendMetric.calls => has('calls') ? calls.toDouble() : null,
        UsageTrendMetric.speed => ranking ? rankedSpeed : medianSpeed,
        UsageTrendMetric.ttft => averageTtftMs,
        UsageTrendMetric.traffic =>
          has('up_bytes') || has('down_bytes') ? trafficBytes.toDouble() : null,
      };
}

const _numericFields = {
  'calls',
  'errors',
  'loops',
  'retried',
  'canceled',
  'input',
  'output',
  'cache_read',
  'cache_write',
  'cache_write_1h',
  'cache_unknown',
  'cache_unknown_calls',
  'reasoning',
  'cost',
  'unpriced',
  'timed',
  'ttft_ms',
  'decode_ms',
  'decode_out',
  'decode_n',
  'tps',
  'up_bytes',
  'down_bytes',
  'floor_out',
  'floor_ms',
  'floor_n',
  'credited',
  'credits',
  'tokens',
};

double? usageRateMedian(Map<int, int> histogram) {
  final count = histogram.values.fold<int>(0, (sum, n) => sum + n);
  if (count == 0) return null;
  final keys = histogram.keys.toList()..sort();
  final middle = [(count - 1) ~/ 2, count ~/ 2];
  var seen = 0;
  var sum = 0.0;
  for (final bin in keys) {
    for (final index in middle) {
      if (index >= seen && index < seen + histogram[bin]!) {
        sum += math.pow(1.02, bin - 399.5).toDouble();
      }
    }
    seen += histogram[bin]!;
  }
  return sum / 2;
}

class UsageTrendPart extends UsageTrendTotals {
  UsageTrendPart.fromJson(super.json) : super.fromJson();
  static final zero = UsageTrendPart.fromJson({
    'tokens': 0,
    'calls': 0,
    'cost': 0,
  });
}

class UsageTrendGroup extends UsageTrendTotals {
  UsageTrendGroup.fromJson(super.json)
    : id = _text(json['id']),
      name = _text(json['name']),
      super.fromJson();
  final String id;
  final String name;
  String get displayName => id == 'none' && name == 'No gateway key'
      ? '无网关密钥'
      : name.isEmpty
      ? (id.isEmpty ? '未记录' : id)
      : name;
}

/// RFC3339 已包含 dayzone 的偏移。原始日期仅用于网关 day 筛选。
@immutable
class UsageTrendInstant {
  const UsageTrendInstant._(this.utc, this.gatewayDay, this.offset);
  final Duration offset;
  final DateTime utc;
  final String gatewayDay;

  static UsageTrendInstant? parse(Object? source) {
    final utc = parseAbsoluteInstant(source);
    if (utc == null || source is! String) return null;
    final suffix = source.substring(source.length - 6);
    final offset = suffix[0] == '+' || suffix[0] == '-'
        ? Duration(
            minutes:
                (suffix[0] == '-' ? -1 : 1) *
                (int.parse(suffix.substring(1, 3)) * 60 +
                    int.parse(suffix.substring(4))),
          )
        : Duration.zero;
    return UsageTrendInstant._(utc, source.substring(0, 10), offset);
  }
}

class UsageTrendPoint extends UsageTrendTotals {
  UsageTrendPoint.fromJson(super.json)
    : label = _text(json['label']),
      instant = UsageTrendInstant.parse(json['time']),
      by = Map.unmodifiable({
        for (final entry in _map(json['by']).entries)
          entry.key: Map<String, UsageTrendPart>.unmodifiable({
            for (final part in _map(entry.value).entries)
              part.key: UsageTrendPart.fromJson(_map(part.value)),
          }),
      }),
      super.fromJson();

  final String label;
  final UsageTrendInstant? instant;
  DateTime? get time => instant?.utc;
  final Map<String, Map<String, UsageTrendPart>> by;

  double? partValue(UsageTrendSplit split, String id, UsageTrendMetric metric) {
    final parts = by[split.query];
    if (parts == null) return null;
    final part = parts[id];
    // 加法指标中，没有该系列的已返回时间桶为零；计时无样本是空缺。
    if (part == null) return metric.isMean ? null : 0;
    return part.valueFor(metric);
  }
}

@immutable
class UsageTrend {
  const UsageTrend({
    required this.period,
    required this.bucket,
    required this.total,
    required this.series,
    required this.by,
    this.chartBy = const {},
    this.options = const {},
    this.zone = '',
    this.dayStart = 0,
    this.sinceInstant,
    this.untilInstant,
    this.day = '',
    this.localToday = false,
    this._local = UsageLocalTime.device,
  });

  final String period;
  final String bucket;
  final UsageTrendTotals total;
  final List<UsageTrendPoint> series;
  final Map<String, List<UsageTrendGroup>> by;
  final Map<String, List<UsageTrendGroup>> chartBy;
  final Map<String, List<UsageTrendOption>> options;
  final String zone;
  final int dayStart;
  final UsageTrendInstant? sinceInstant;
  final UsageTrendInstant? untilInstant;
  final String day;
  final bool localToday;
  final UsageLocalTime Function(DateTime) _local;
  DateTime? get since => sinceInstant?.utc;
  DateTime? get until => untilInstant?.utc;
  bool get hasBounds => since != null && until != null;
  bool get _rolling => period == 'last:24h';

  // 手机今天用已核实的查询截止时刻。其他周期仅采用网关显式返回的 until。
  DateTime? get _rangeEnd => until;

  String get rangeLabel {
    final firstBucket = series.firstOrNull?.time;
    final start = since;
    final end = until;
    final prefix = _rolling ? '滚动 24 小时' : '统计范围';
    if (start == null) {
      if (firstBucket == null) {
        return end == null
            ? ''
            : '$prefix 起点未提供；截至 ${_local(end).format(seconds: true)}';
      }
      final first = _local(firstBucket).format(seconds: _rolling);
      final tail = end == null
          ? '截止时间未提供'
          : '截至 ${_local(end).format(seconds: true)}';
      return '$prefix 起点未提供；首个网关时段 $first；$tail';
    }
    final from = _local(start);
    final text = from.format(seconds: _rolling || since != null);
    if (end == null) return '$prefix $text 起，截止时间未提供';
    final to = _local(end);
    final finish = to.format(seconds: true);
    if (from.offset != to.offset) {
      return '$prefix $text ${from.zone} — $finish ${to.zone}';
    }
    return '$prefix $text — $finish';
  }

  String get zoneLabel {
    final start = since ?? series.firstOrNull?.time;
    final end = _rangeEnd ?? series.lastOrNull?.time;
    final zones = {
      if (start != null) _local(start).zone,
      if (end != null) _local(end).zone,
    };
    final offset = zones.isEmpty ? '' : '（${zones.join(' / ')}）';
    if (localToday) return '手机时间$offset · 按手机日历统计';
    return '手机时间$offset · ${_rolling ? '网关滚动统计' : '按网关日统计'}';
  }

  String tick(UsageTrendPoint point) {
    final local = _local(point.time!);
    final index = series.indexOf(point);
    bool changesDay(UsageTrendPoint adjacent) =>
        _local(adjacent.time!).date != local.date;
    final adjacentChangesDay =
        index > 0 && changesDay(series[index - 1]) ||
        index + 1 < series.length && changesDay(series[index + 1]);
    final wallClock = local.format(withDate: true);
    final repeated = series.any((other) {
      if (identical(other, point)) return false;
      final candidate = _local(other.time!);
      return candidate.format(withDate: true) == wallClock &&
          candidate.offset != local.offset;
    });
    final clock = bucket == 'hour'
        ? local.format(withDate: adjacentChangesDay)
        : '${local.clock.month}/${local.clock.day}';
    return repeated ? '$clock ${local.zone}' : clock;
  }

  ({String date, String time, String zone}) pointStamp(UsageTrendPoint point) {
    final local = _local(point.time!);
    return (
      date: local.date,
      time: local.format(withDate: false, seconds: _rolling),
      zone: local.zone,
    );
  }

  String pointLabel(UsageTrendPoint point) {
    final stamp = pointStamp(point);
    return '${stamp.date} ${stamp.time} ${stamp.zone}';
  }

  bool hasStarted(UsageTrendPoint point) =>
      until == null || !point.time!.isAfter(until!);

  // 有些网关会预填今天剩余的整点。保留原始响应，只向图表和明细开放已开始的时段。
  int get startedCount => series.takeWhile(hasStarted).length;

  // 只采用真实相邻的桶边界或网关截止时间。自然日可能跨越夏令时变化。
  String pointRange(UsageTrendPoint point) {
    final start = point.time!;
    final index = series.indexOf(point);
    final next = index >= 0 && index + 1 < series.length
        ? series[index + 1].time
        : null;
    final end = next == null || until != null && next.isAfter(until!)
        ? until
        : next;
    final maxSpan = Duration(hours: bucket == 'hour' ? 1 : 26);
    final from = _local(start);
    final to =
        end != null && end.isAfter(start) && end.difference(start) <= maxSpan
        ? _local(end)
        : null;
    final crossesDay = to != null && to.date != from.date;
    final withDate =
        bucket != 'hour' ||
        _rolling ||
        crossesDay ||
        from.date != _local(since ?? series.first.time!).date;
    final text = from.format(withDate: withDate, seconds: _rolling);
    if (!hasStarted(point)) return '$text 未开始';
    if (to == null) return bucket == 'hour' ? text : '$text 起';
    final finish = to.format(withDate: crossesDay, seconds: _rolling);
    if (from.offset != to.offset) {
      return '$text ${from.zone}–$finish ${to.zone}';
    }
    if (!crossesDay &&
        from.format(withDate: false, seconds: _rolling) == finish) {
      return '$text 起';
    }
    return '$text–$finish';
  }

  String dayKey(UsageTrendPoint point) => point.instant!.gatewayDay;

  String get selectedDayRange {
    final point = series.where((p) => dayKey(p) == day).firstOrNull;
    return point == null ? '网关日 $day' : pointRange(point);
  }

  factory UsageTrend.fromJson(
    Map<String, dynamic> json, {
    UsageLocalTime Function(DateTime) local = UsageLocalTime.device,
    bool localToday = false,
    Map<String, String> filters = const {},
  }) {
    if (json['series'] is! List || json['by'] is! Map) {
      throw const FormatException('网关未提供分时用量和拆分统计，请更新 Magpie。');
    }
    final points = <UsageTrendPoint>[];
    final seen = <DateTime>{};
    for (final value in json['series'] as List) {
      final point = UsageTrendPoint.fromJson(_map(value));
      if (point.time == null || !seen.add(point.time!)) {
        throw const FormatException('网关返回的时段缺少有效时间或存在重复时间。');
      }
      points.add(point);
    }
    points.sort((a, b) => a.time!.compareTo(b.time!));
    final since = UsageTrendInstant.parse(json['since']);
    final until = UsageTrendInstant.parse(json['until']);
    if (since != null && until != null && since.utc.isAfter(until.utc)) {
      throw const FormatException('网关返回的统计范围结束时间早于开始时间。');
    }
    final groups = _groups(json['by']);
    return UsageTrend(
      local: local,
      localToday: localToday,
      period: _text(json['period']),
      bucket: _text(json['bucket']),
      zone: _text(json['zone']),
      dayStart: json['dayStart'] is int
          ? (json['dayStart'] as int).clamp(0, 23)
          : 0,
      sinceInstant: since,
      untilInstant: until,
      day: _text(json['day']),
      total: UsageTrendTotals.fromJson(json),
      series: List.unmodifiable(points),
      by: _matchingGroups(groups, filters),
      chartBy: _matchingGroups(_groups(json['chartBy']), filters),
      options: Map.unmodifiable({
        if (filters.isNotEmpty)
          'model': List<UsageTrendOption>.unmodifiable([
            for (final group in groups['model'] ?? <UsageTrendGroup>[])
              UsageTrendOption(group.id, group.displayName),
          ]),
        for (final entry in const {
          'agent': 'agents',
          'provider': 'providers',
          'callerKey': 'callerKeys',
          'account': 'accounts',
          'computer': 'computers',
          'purpose': 'purposes',
        }.entries)
          entry.key: List<UsageTrendOption>.unmodifiable([
            for (final item
                in json[entry.value] is List
                    ? json[entry.value] as List
                    : const [])
              if (item is String)
                UsageTrendOption(item, item)
              else if (item is Map<String, dynamic>)
                UsageTrendOption(_text(item['id']), _text(item['name'])),
          ]),
      }),
    );
  }
}

@immutable
class UsageTrendOption {
  const UsageTrendOption(this.id, this.name);
  final String id;
  final String name;
  String get label => name.isEmpty ? id : name;
}

Map<String, List<UsageTrendGroup>> _groups(Object? raw) => Map.unmodifiable({
  for (final entry in _map(raw).entries)
    if (entry.value is List)
      entry.key: List<UsageTrendGroup>.unmodifiable(
        (entry.value as List).whereType<Map<String, dynamic>>().map(
          UsageTrendGroup.fromJson,
        ),
      ),
});

// 网关 by 在当前维度上取消筛选以保留菜单候选。排名和图例只用
// 匹配项，modelAt 是 provider/model，其中模型名本身还可能包含 /。
Map<String, List<UsageTrendGroup>> _matchingGroups(
  Map<String, List<UsageTrendGroup>> groups,
  Map<String, String> filters,
) {
  if (filters.isEmpty) return groups;
  bool matches(String key, String id) {
    if (key != 'modelAt') return filters[key] == null || filters[key] == id;
    if (filters['model'] == null && filters['provider'] == null) return true;
    final slash = id.indexOf('/');
    return slash >= 0 &&
        matches('provider', id.substring(0, slash)) &&
        matches('model', id.substring(slash + 1));
  }

  return Map.unmodifiable({
    for (final entry in groups.entries)
      entry.key: List<UsageTrendGroup>.unmodifiable(
        entry.value.where((g) => matches(entry.key, g.id)),
      ),
  });
}

Map<int, int> _rateBins(Object? value) => Map.unmodifiable({
  for (final entry in _map(value).entries)
    if (int.tryParse(entry.key) case final int bin)
      if (bin >= 0 &&
          bin <= 35000 &&
          entry.value is num &&
          (entry.value as num).isFinite &&
          (entry.value as num) > 0)
        bin: (entry.value as num).toInt(),
});

Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : const {};
String _text(Object? value) => value is String ? value : '';
