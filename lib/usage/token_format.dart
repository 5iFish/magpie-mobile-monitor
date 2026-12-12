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
  final local = value.toLocal();
  final ref = (now ?? DateTime.now()).toLocal();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  if (local.year == ref.year &&
      local.month == ref.month &&
      local.day == ref.day) {
    return '$hh:$mm';
  }
  final mon = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '$mon-$day $hh:$mm';
}
