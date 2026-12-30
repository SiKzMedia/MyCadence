import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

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
