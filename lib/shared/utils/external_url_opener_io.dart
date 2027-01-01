import 'dart:io';

import 'package:flutter/services.dart';

const MethodChannel _externalUrlChannel =
    MethodChannel('com.orientabarsanti.action_gem/external_url');

Future<bool> openExternalUrl(String url) async {
  if (Platform.isAndroid) {
    final launched = await _externalUrlChannel.invokeMethod<bool>(
      'openUrl',
      <String, dynamic>{'url': url},
    );
    return launched ?? false;
  }

  if (Platform.isWindows) {
    final result = await Process.run(
      'rundll32',
      <String>['url.dll,FileProtocolHandler', url],
    );
    return result.exitCode == 0;
  }

  if (Platform.isMacOS) {
    final result = await Process.run('open', <String>[url]);
    return result.exitCode == 0;
  }

  if (Platform.isLinux) {
    final result = await Process.run('xdg-open', <String>[url]);
    return result.exitCode == 0;
  }

  return false;
}
