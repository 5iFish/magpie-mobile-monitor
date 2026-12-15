import 'package:flutter/services.dart';

const _platformChannel = MethodChannel('magpie.mobile/platform');

Future<String> readDeviceTimeZone() async {
  try {
    return await _platformChannel.invokeMethod<String>('timeZone') ?? '';
  } on MissingPluginException {
    return '';
  } on PlatformException {
    return '';
  }
}

/// Only an explicit RFC 3339 offset identifies an instant. An unzoned label
/// must not be interpreted using whichever device zone happens to be active.
DateTime? parseAbsoluteInstant(Object? source) {
  if (source is! String ||
      !RegExp(
        r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?(?:[Zz]|[+-]\d\d:\d\d)$',
      ).hasMatch(source)) {
    return null;
  }
  return DateTime.tryParse(source);
}

/// 在展示时按每个时刻各自的系统规则读取日期和偏移，不缓存本地时间。
class UsageLocalTime {
  const UsageLocalTime(this.clock, this.offset);

  factory UsageLocalTime.device(DateTime instant) {
    final local = instant.toUtc().toLocal();
    return UsageLocalTime(local, local.timeZoneOffset);
  }

  final DateTime clock;
  final Duration offset;

  String get zone {
    if (offset == Duration.zero) return 'UTC';
    final minutes = offset.inMinutes.abs();
    final sign = offset.isNegative ? '-' : '+';
    final tail = minutes % 60 == 0 ? '' : ':${_two(minutes % 60)}';
    return 'UTC$sign${minutes ~/ 60}$tail';
  }

  String get date => '${clock.year}-${_two(clock.month)}-${_two(clock.day)}';

  String format({bool withDate = true, bool seconds = false}) =>
      '${withDate ? '$date ' : ''}${_two(clock.hour)}:${_two(clock.minute)}'
      '${seconds ? ':${_two(clock.second)}' : ''}';
}

String _two(int value) => value.toString().padLeft(2, '0');

/// 手机日历的今日起点。先试当前偏移，若午夜与当前偏移不同（如 DST
/// 切换日），在绝对时间轴上找当地日期开始的第一分钟，包含重复的午夜。
DateTime usageDayStart(
  DateTime instant, {
  UsageLocalTime Function(DateTime) local = UsageLocalTime.device,
}) {
  final now = instant.toUtc();
  final here = local(now);
  final date = here.clock;
  final guess = DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).subtract(here.offset);
  const minute = Duration(minutes: 1);
  bool today(DateTime t) {
    final d = local(t).clock;
    return d.year == date.year && d.month == date.month && d.day == date.day;
  }

  if (today(guess) && !today(guess.subtract(minute))) return guess;
  var hi = now.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute;
  var lo = hi - 36 * 60;
  DateTime at(int m) => DateTime.fromMillisecondsSinceEpoch(
    m * Duration.millisecondsPerMinute,
    isUtc: true,
  );
  while (lo + 1 < hi) {
    final mid = (lo + hi) ~/ 2;
    if (today(at(mid))) {
      hi = mid;
    } else {
      lo = mid;
    }
  }
  return at(hi);
}
