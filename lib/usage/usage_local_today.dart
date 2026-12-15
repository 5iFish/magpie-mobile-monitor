import '../connections/remote_instance.dart';
import 'usage_time_zone.dart';
import 'usage_trend.dart';

/// /v1/magpie/usage/requests 的 today 和分钟范围都使用网关的有效时区
/// （包括 dayStart）。这里仅缓存构造查询所需的偏移，每次都重新校验结果。
class UsageTodayReader {
  UsageTodayReader({required this._clock, required this._local});

  final DateTime Function() _clock;
  final UsageLocalTime Function(DateTime) _local;
  (String, int, String, DateTime)? _key;
  Duration? _startOffset;
  Duration? _endOffset;

  Future<UsageTrend> read(
    RemoteInstance instance,
    String zone,
    Map<String, String> filters,
    Future<Map<String, dynamic>> Function(String period) request,
  ) async {
    final start = usageDayStart(_clock(), local: _local);
    final key = (instance.id, instance.secretVersion, zone, start);
    var from = key == _key ? _startOffset : null;
    var to = key == _key ? _endOffset : null;
    // 首次探测可直接复用日界线一致的 today。跨网关日用一次显式查询，
    // 若起止偏移不同（如网关夏令时）再按返回的绝对时刻校准一次。
    for (var attempt = 0; attempt < 3; attempt++) {
      final now = _clock().toUtc();
      final end = DateTime.utc(
        now.year,
        now.month,
        now.day,
        now.hour,
        now.minute + 1,
      );
      final period = from == null
          ? 'today'
          : '${_minute(start, from)}..${_minute(end, to!)}';
      final body = await request(period);
      final received = _clock().toUtc();
      if (received.isBefore(now) ||
          usageDayStart(received, local: _local) != start) {
        break;
      }
      // 查询跨分钟时重新限定右端，避免漏掉下一分钟已结算的请求。
      if (from != null && !received.isBefore(end)) continue;
      final series = body['series'];
      if (body['bucket'] != 'hour' ||
          series is! List ||
          series.isEmpty ||
          (body['day'] != null && body['day'] != '')) {
        throw const FormatException('网关未提供可核对的逐小时统计，无法计算手机今天的用量。');
      }
      final points = <(UsageTrendInstant, Map<String, dynamic>)>[];
      for (final point in series) {
        if (point is! Map<String, dynamic>) {
          throw const FormatException('网关小时数据格式无效。');
        }
        final instant = UsageTrendInstant.parse(point['time']);
        if (instant == null) throw const FormatException('网关缺少可定位的小时起点。');
        points.add((instant, point));
      }
      points.sort((a, b) => a.$1.utc.compareTo(b.$1.utc));
      final first = points.first.$1;
      final latest = points
          .lastWhere(
            (p) => !p.$1.utc.isAfter(received),
            orElse: () => points.first,
          )
          .$1;
      final since = parseAbsoluteInstant(body['since']);
      final until = parseAbsoluteInstant(body['until']);
      if (body['until'] != null && (until == null || until.isBefore(now))) {
        throw const FormatException('网关未覆盖手机今天的当前时段。');
      }
      final cutoff = until != null && until.isBefore(received)
          ? until
          : received;
      // 原版 timeline 将分钟范围的展示时间向下取整，而 request_cells
      // 从精确的 p.Since 起每经过一小时分桶。仅对核实的分钟查询修正桶起点。
      final minutes = from == null ? 0 : start.add(from).minute;
      final count = cutoff.difference(start).inHours + 1;
      final matches =
          first.utc.add(Duration(minutes: minutes)) == start &&
          (body['since'] == null || since == start) &&
          (from == null
              ? since == start || first.utc.add(first.offset).hour == 0
              : from == first.offset && latest.offset == to) &&
          points.length >= count;
      if (!matches) {
        final nextFrom = first.offset;
        final nextTo = latest.offset;
        if (period != 'today' && nextFrom == from && nextTo == to) break;
        from = nextFrom;
        to = nextTo;
        continue;
      }
      for (final (i, point) in points.indexed) {
        if (point.$1.utc != first.utc.add(Duration(hours: i))) {
          throw const FormatException('网关缺少小时数据，无法准确统计手机今天的用量。');
        }
      }
      final trend = UsageTrend.fromJson(
        {
          ...body,
          'period': 'today',
          'since': start.toIso8601String(),
          'until': cutoff.toIso8601String(),
          'series': [
            for (final (instant, data) in points.take(count))
              if (minutes == 0)
                data
              else
                {
                  ...data,
                  'time': instant.utc
                      .add(Duration(minutes: minutes))
                      .toIso8601String(),
                },
          ],
        },
        local: _local,
        localToday: true,
        filters: filters,
      );
      _checkRows(body, trend);
      _checkHours(trend);
      _key = key;
      _startOffset = from;
      _endOffset = to;
      return trend;
    }
    _key = null;
    throw const FormatException('网关未完整覆盖手机今天的小时范围，无法准确统计。');
  }

  String _minute(DateTime instant, Duration offset) =>
      instant.add(offset).toIso8601String().substring(0, 16);

  // 分钟范围右端开区间需包含当前分钟。原版 rows 按 t 倒序，limit=1
  // 只用来核实没有未来记录，绝不拿这一页推算整个周期。
  void _checkRows(Map<String, dynamic> body, UsageTrend trend) {
    final rows = body['rows'];
    final total = body['total'];
    if (total == 0 &&
        rows is List &&
        rows.isEmpty &&
        trend.total.calls == 0 &&
        trend.total.tokens == 0) {
      return;
    }
    final newest = rows is List && rows.isNotEmpty && rows.first is Map
        ? parseAbsoluteInstant(rows.first['t'])
        : null;
    if (total == 0 ||
        newest == null ||
        newest.isBefore(trend.since!) ||
        newest.isAfter(trend.until!)) {
      throw const FormatException('无法核实最新请求的时间，请检查网关和手机时钟。');
    }
  }

  void _checkHours(UsageTrend trend) {
    final points = trend.series;
    for (final item in [trend.total, ...points]) {
      if (item.tokens !=
          item.input + item.output + item.cacheRead + item.cacheWrite) {
        throw const FormatException('网关 Token 总量与组成不符。');
      }
    }
    for (final key in [
      'input',
      'output',
      'cache_read',
      'cache_write',
      'calls',
    ]) {
      if (!trend.total.has(key) ||
          points.any((point) => !point.has(key)) ||
          points.fold<int>(0, (sum, point) => sum + point.count(key)) !=
              trend.total.count(key)) {
        throw const FormatException('小时数据不完整或与合计不符，无法准确统计手机今天的用量。');
      }
    }
  }
}
