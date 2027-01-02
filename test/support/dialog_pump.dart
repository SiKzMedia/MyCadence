import 'package:flutter_test/flutter_test.dart';

/// Pumps fixed frames while a dialog with the live pulse preview is open.
/// The preview keeps animating, so pumpAndSettle would never return.
Future<void> pumpDialogFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 90));
  }
}
