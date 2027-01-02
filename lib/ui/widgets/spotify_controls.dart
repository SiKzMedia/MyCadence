import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../state/spotify_controller.dart';
import 'controls.dart';

/// Runs a Spotify command and shows a rejected command as a snackbar, so
/// errors are visible above the bar, on the Spotify page and in the now
/// playing view.
Future<void> runSpotifyCommand(
  BuildContext context,
  Future<void> Function() action,
) async {
  final spotify = context.read<SpotifyController>();
  await action();
  if (!context.mounted) return;
  final notice = spotify.notice;
  if (spotify.noticeIsError && notice != null) {
    showAppSnack(context, notice, error: true);
    return;
  }
  // An expired sign-in ends the session without a notice: say why the
  // command failed and the bar went back to MyCadence's player.
  final error = spotify.error;
  if (!spotify.isConnected && error != null) {
    showAppSnack(context, error, error: true);
  }
}

/// Volume slider for the active Spotify Connect device. Dragging moves the
/// thumb at once; Spotify is told when the drag ends.
class SpotifyVolumeSlider extends StatefulWidget {
  const SpotifyVolumeSlider({
    super.key,
    required this.spotify,
    this.showValue = false,
  });

  final SpotifyController spotify;

  /// Shows the volume as a percentage next to the slider.
  final bool showValue;

  @override
  State<SpotifyVolumeSlider> createState() => _SpotifyVolumeSliderState();
}

class _SpotifyVolumeSliderState extends State<SpotifyVolumeSlider> {
  double? _dragValue;

  void _commit(double value) {
    final percent = (value * 100).round().clamp(0, 100);
    setState(() => _dragValue = null);
    unawaited(
      runSpotifyCommand(
        context,
        () => widget.spotify.setPlaybackVolume(percent),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reported = widget.spotify.volumePercent;
    final enabled = widget.spotify.canSetVolume && reported != null;
    final valueWidth = MediaQuery.textScalerOf(context).scale(38);
    final volume = (_dragValue ?? ((reported ?? 0) / 100)).clamp(0.0, 1.0);
    final percent = (volume * 100).round();
    final icon = percent <= 0
        ? Icons.volume_off_rounded
        : percent < 45
        ? Icons.volume_down_rounded
        : Icons.volume_up_rounded;
    final up = (percent + 5).clamp(0, 100);
    final down = (percent - 5).clamp(0, 100);
    // Replace the Material slider semantics with percent steps, so a disabled
    // slider behind an open dialog cannot trip a semantics update.
    return Semantics(
      container: true,
      slider: true,
      enabled: enabled,
      focusable: enabled,
      label: tr('Spotify volume', 'Spotify-Lautstärke'),
      value: '$percent%',
      increasedValue: '$up%',
      decreasedValue: '$down%',
      onIncrease: enabled ? () => _commit(up / 100) : null,
      onDecrease: enabled ? () => _commit(down / 100) : null,
      child: ExcludeSemantics(
        child: Row(
          children: <Widget>[
            Icon(
              icon,
              size: 18,
              color: enabled ? AppColors.textDim : AppColors.faint,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 3,
                  activeTrackColor: enabled
                      ? AppColors.accent
                      : AppColors.faint,
                  inactiveTrackColor: AppColors.surfaceHigh,
                  disabledActiveTrackColor: AppColors.line,
                  disabledInactiveTrackColor: AppColors.lineSoft,
                  thumbColor: AppColors.text,
                  disabledThumbColor: Colors.transparent,
                  overlayColor: AppColors.accent.withValues(alpha: 0.14),
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 4.5,
                    disabledThumbRadius: 0,
                    elevation: 0,
                    pressedElevation: 0,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 11,
                  ),
                  trackShape: const RoundedRectSliderTrackShape(),
                ),
                child: Slider(
                  value: volume,
                  onChanged: enabled
                      ? (value) => setState(() => _dragValue = value)
                      : null,
                  onChangeEnd: enabled ? _commit : null,
                ),
              ),
            ),
            if (widget.showValue) ...<Widget>[
              const SizedBox(width: 8),
              SizedBox(
                width: valueWidth,
                child: Text(
                  '$percent%',
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  style: AppText.time.copyWith(fontSize: 11.5),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Rebuilds its child every second while Spotify plays, so the progress
/// moves smoothly between the five-second polls.
class SpotifyTicker extends StatefulWidget {
  const SpotifyTicker({
    super.key,
    required this.spotify,
    required this.builder,
  });

  final SpotifyController spotify;
  final Widget Function(
    BuildContext context,
    Duration position,
    Duration duration,
  )
  builder;

  @override
  State<SpotifyTicker> createState() => _SpotifyTickerState();
}

class _SpotifyTickerState extends State<SpotifyTicker> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant SpotifyTicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTimer();
  }

  void _syncTimer() {
    final playing = widget.spotify.playback?.isPlaying ?? false;
    if (playing && _timer == null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!playing && _timer != null) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playback = widget.spotify.playback;
    return widget.builder(
      context,
      widget.spotify.liveProgress,
      playback?.duration ?? Duration.zero,
    );
  }
}
