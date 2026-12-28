import 'dart:io';

import 'package:url_launcher/url_launcher.dart';

/// Opens [url] in the user's default browser. Returns false when that fails.
Future<bool> openUrlExternally(Uri url) async {
  try {
    if (Platform.isAndroid || Platform.isIOS) {
      return await launchUrl(url, mode: LaunchMode.externalApplication);
    }
    if (Platform.isWindows) {
      await Process.start('rundll32', <String>[
        'url.dll,FileProtocolHandler',
        url.toString(),
      ], mode: ProcessStartMode.detached);
      return true;
    }
    if (Platform.isMacOS) {
      await Process.start('open', <String>[url.toString()]);
      return true;
    }
    await Process.start('xdg-open', <String>[url.toString()]);
    return true;
  } catch (_) {
    return false;
  }
}
