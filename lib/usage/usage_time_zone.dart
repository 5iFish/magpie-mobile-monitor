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
