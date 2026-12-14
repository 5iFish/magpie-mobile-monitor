import 'usage_time_zone.dart';

String formatTokens(int value) {
  if (value < 1000000) return formatGroupedInt(value);
  final millions = value / 1000000;
  return '${millions.toStringAsFixed(millions >= 10 ? 1 : 2)}M';
}

String formatGroupedInt(int value) {
  final negative = value < 0;
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  if (negative) buffer.write('-');
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) buffer.write(',');
    buffer.write(digits[index]);
  }
  return buffer.toString();
}

String formatRelativeTime(DateTime value, {DateTime? now}) {
  final elapsed = (now ?? DateTime.now()).difference(value);
  if (elapsed.isNegative || elapsed.inSeconds < 5) return '刚刚';
  if (elapsed.inMinutes < 1) return '${elapsed.inSeconds} 秒前';
  if (elapsed.inHours < 1) return '${elapsed.inMinutes} 分钟前';
  if (elapsed.inDays < 1) return '${elapsed.inHours} 小时前';
  return '${elapsed.inDays} 天前';
}

String formatShortTimestamp(DateTime value, {DateTime? now}) {
  final local = UsageLocalTime.device(value);
  final ref = UsageLocalTime.device(now ?? DateTime.now());
  final time = local.format(withDate: false);
  return local.date == ref.date ? time : '${local.date.substring(5)} $time';
}

String formatLocalTimestamp(DateTime value) {
  final local = UsageLocalTime.device(value);
  return '${local.format()} ${local.zone}';
}
