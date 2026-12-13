import 'dart:math' as math;

import 'package:flutter/foundation.dart';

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

/// 保留 RFC3339 原始偏移，避免把网关日界线转换为手机日界线。
/// dayStart 是网关 dayzone 对真实时钟的偏移，不能再次更改 UTC instant。
@immutable
class UsageTrendInstant {
  const UsageTrendInstant._(this.utc, this.wall, this.offsetMinutes);
  final DateTime utc;
  final DateTime wall;
  final int? offsetMinutes;

  static UsageTrendInstant? parse(Object? source) {
    if (source is! String) return null;
    final utc = DateTime.tryParse(source);
    final match = RegExp(
      r'^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?)(Z|z|[+-]\d\d:\d\d)?$',
    ).firstMatch(source.trim());
    if (utc == null || match == null) return null;
    final wall = DateTime.tryParse('${match[1]}Z');
    if (wall == null) return null;
    final offset = _parseOffsetMinutes(match[2]);
    return UsageTrendInstant._(utc.toUtc(), wall, offset);
  }

  static int? _parseOffsetMinutes(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    if (raw == 'Z' || raw == 'z') return 0;
    final sign = raw.startsWith('-') ? -1 : 1;
    final hours = int.tryParse(raw.substring(1, 3));
    final minutes = int.tryParse(raw.substring(4, 6));
    if (hours == null || minutes == null) return null;
    return sign * (hours * 60 + minutes);
  }

  String get offsetLabel {
    final offset = offsetMinutes;
    if (offset == null) return '';
    if (offset == 0) return 'UTC';
    final sign = offset > 0 ? '+' : '-';
    final abs = offset.abs();
    final hours = abs ~/ 60;
    final minutes = abs % 60;
    return minutes == 0 ? 'UTC$sign$hours' : 'UTC$sign$hours:${_two(minutes)}';
  }

  DateTime clock(int dayStart) => wall.add(Duration(hours: dayStart));
  String format(int dayStart, {bool date = true, bool seconds = false}) {
    final value = clock(dayStart);
    return '${date ? '${value.year}-${_two(value.month)}-${_two(value.day)} ' : ''}'
        '${_two(value.hour)}:${_two(value.minute)}'
        '${seconds ? ':${_two(value.second)}' : ''}';
  }

  String formatDate(int dayStart) {
    final value = clock(dayStart);
    return '${value.year}-${_two(value.month)}-${_two(value.day)}';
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
  DateTime? get since => sinceInstant?.utc;
  DateTime? get until => untilInstant?.utc;
  bool get hasBounds => zone.isNotEmpty && since != null && until != null;

  int get _inferredDayStart {
    if (hasBounds) return dayStart;
    if (bucket != 'hour' || series.isEmpty) return 0;
    final first = series.first;
    final instant = first.instant;
    final labelHour = int.tryParse(first.label);
    if (instant == null ||
        labelHour == null ||
        labelHour < 0 ||
        labelHour > 23) {
      return 0;
    }
    return (labelHour - instant.wall.hour + 24) % 24;
  }

  String _offsetLabelFor(UsageTrendInstant? instant, {int? shiftHours}) {
    final raw = instant?.offsetMinutes;
    if (raw == null) return '';
    final effective = raw + (shiftHours ?? _inferredDayStart) * 60;
    if (effective == 0) return 'UTC';
    final sign = effective > 0 ? '+' : '-';
    final abs = effective.abs();
    final hours = abs ~/ 60;
    final minutes = abs % 60;
    return minutes == 0 ? 'UTC$sign$hours' : 'UTC$sign$hours:${_two(minutes)}';
  }

  String get _seriesOffsetLabel {
    if (series.isEmpty) return '';
    final shift = _inferredDayStart;
    final offsets = <String>{
      for (final point in series)
        if (_offsetLabelFor(point.instant, shiftHours: shift) case final label
            when label.isNotEmpty)
          label,
    };
    if (offsets.length == 1) return offsets.single;
    return _offsetLabelFor(series.last.instant, shiftHours: shift);
  }

  String get rangeLabel {
    final prefix = period == 'last:24h' ? '滚动 24 小时' : '统计范围';
    if (hasBounds) {
      return '$prefix ${sinceInstant!.format(dayStart, seconds: true)} — '
          '${untilInstant!.format(dayStart, seconds: true)}';
    }
    if (series.isEmpty) return '';
    final first = series.first.instant;
    final last = series.last.instant;
    if (first == null || last == null) return '';
    final shift = _inferredDayStart;
    final offset = _seriesOffsetLabel;
    final suffix = offset.isEmpty ? '' : '（$offset）';
    if (bucket == 'hour') {
      final firstClock = first.clock(shift);
      final lastClock = last.clock(shift);
      final sameDay =
          firstClock.year == lastClock.year &&
          firstClock.month == lastClock.month &&
          firstClock.day == lastClock.day;
      final endText = sameDay
          ? last.format(shift, date: false)
          : last.format(shift);
      return '$prefix ${first.format(shift)} — $endText$suffix';
    }
    final startDate = first.formatDate(0);
    final endDate = last.formatDate(0);
    if (startDate == endDate) return '$prefix $startDate$suffix';
    return '$prefix $startDate — $endDate$suffix';
  }

  String get zoneLabel {
    if (zone.isNotEmpty) {
      return '${zone == 'Local' ? '网关本地时区' : zone} · 日界线 ${_two(dayStart)}:00';
    }
    final shift = _inferredDayStart;
    if (shift > 0) {
      final offset = _seriesOffsetLabel;
      final prefix = offset.isEmpty ? '按网关时间' : offset;
      return '$prefix · 日界线 ${_two(shift)}:00';
    }
    return '';
  }

  String tick(UsageTrendPoint point) {
    final instant = point.instant;
    if (!hasBounds && point.label.isNotEmpty) {
      if (bucket == 'hour') {
        return '${point.label}:${_two(instant?.wall.minute ?? 0)}';
      }
      if (instant != null) {
        return '${instant.wall.month}/${instant.wall.day}';
      }
      return point.label;
    }
    if (bucket == 'hour' && instant != null) {
      return instant.format(dayStart, date: false);
    }
    if (instant != null) {
      final value = instant.clock(dayStart);
      return '${value.month}/${value.day}';
    }
    return point.label;
  }

  ({String date, String time, String zone}) pointStamp(UsageTrendPoint point) {
    final instant = point.instant;
    if (instant == null) return (date: point.label, time: '', zone: '');
    final shift = _inferredDayStart;
    return (
      date: instant.formatDate(shift),
      time: hasBounds || bucket == 'hour'
          ? instant.format(shift, date: false, seconds: period == 'last:24h')
          : '',
      zone: hasBounds ? zone : _offsetLabelFor(instant, shiftHours: shift),
    );
  }

  String pointLabel(UsageTrendPoint point) {
    final stamp = pointStamp(point);
    return [
      stamp.date,
      stamp.time,
      stamp.zone,
    ].where((s) => s.isNotEmpty).join(' ');
  }

  bool hasStarted(UsageTrendPoint point) =>
      until == null || !point.time!.isAfter(until!);

  // 有些网关会预填今天剩余的整点。保留原始响应，只向图表和明细开放已开始的时段。
  int get startedCount => series.takeWhile(hasStarted).length;

  // 只用实际相邻的整小时边界，或网关明确给出的截止时间。
  // 无法确定终点时显示起点，避免把缺口或未结束的小时画成完整时段。
  String pointRange(UsageTrendPoint point) {
    if (bucket != 'hour') return dayKey(point);
    final start = point.instant!;
    final shift = _inferredDayStart;
    final rolling = period == 'last:24h';
    final withDate =
        rolling ||
        start.formatDate(shift) !=
            (sinceInstant ?? series.first.instant!).formatDate(shift);
    final from = start.format(shift, date: withDate, seconds: rolling);
    if (!hasStarted(point)) return '$from 未开始';
    final index = series.indexOf(point);
    final next = index >= 0 && index + 1 < series.length
        ? series[index + 1].instant
        : null;
    final end = next == null || until != null && next.utc.isAfter(until!)
        ? untilInstant
        : next;
    if (end == null ||
        !end.utc.isAfter(start.utc) ||
        end.utc.difference(start.utc) > const Duration(hours: 1)) {
      return from;
    }
    final to = end.format(shift, date: false, seconds: rolling);
    if (start.offsetMinutes != end.offsetMinutes) {
      return '$from ${_offsetLabelFor(start)}–$to ${_offsetLabelFor(end)}';
    }
    if (!rolling && start.format(shift, date: false) == to) return '$from 起';
    return '$from–$to';
  }

  String dayKey(UsageTrendPoint point) {
    final wall = point.instant?.wall;
    return wall == null
        ? ''
        : '${wall.year}-${_two(wall.month)}-${_two(wall.day)}';
  }

  factory UsageTrend.fromJson(Map<String, dynamic> json) {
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
    return UsageTrend(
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
      by: _groups(json['by']),
      chartBy: _groups(json['chartBy']),
      options: Map.unmodifiable({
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
String _two(int value) => value.toString().padLeft(2, '0');
