import 'dart:async';

import 'library_controller.dart';
import 'player_controller.dart';
import 'settings_controller.dart';

/// Applies the audio and library settings now and on every later change.
///
/// Keeps the non-visual side effects of [SettingsController] in one place:
/// the online cover switch and the playback equalizer.
void bindSettingsEffects({
  required SettingsController settings,
  required LibraryController library,
  required PlayerController player,
}) {
  void apply() {
    library.setOnlineCoversEnabled(settings.onlineCovers);
    unawaited(
      player.setEqualizer(
        enabled: settings.equalizerEnabled,
        gains: settings.equalizerBands,
      ),
    );
    unawaited(player.setNormalizeVolume(settings.normalizeVolume));
  }

  apply();
  settings.addListener(apply);
}
