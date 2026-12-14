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
