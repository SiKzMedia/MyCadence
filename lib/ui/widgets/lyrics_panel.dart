import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../models/track.dart';
import '../../services/lyrics_service.dart';
import '../../state/player_controller.dart';
import 'controls.dart';

/// Opens the lyrics of the current track in a panel.
Future<void> showLyricsPanel(BuildContext context) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Close lyrics', 'Liedtext schließen'),
    barrierColor: Colors.black.withValues(alpha: 0.62),
    transitionDuration: AppMotion.dialog,
    pageBuilder: (_, _, _) => const LyricsPanel(),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Shows lyrics from a sidecar `.lrc`/`.txt` file or the embedded tag. Timed
/// lyrics follow the playback and keep the current line in view.
class LyricsPanel extends StatefulWidget {
  const LyricsPanel({super.key, this.loader});

  /// Loads lyrics for a track path; replaceable in tests.
  final Future<Lyrics?> Function(String path)? loader;

  @override
  State<LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<LyricsPanel> {
  PlayerController? _player;
  String? _trackPath;
  bool _loading = false;
  Lyrics? _lyrics;
  int _token = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_player != null) return;
    final player = context.read<PlayerController>();
    _player = player;
    player.addListener(_onPlayerChanged);
    _load(player.currentTrack);
  }

  @override
  void dispose() {
    _player?.removeListener(_onPlayerChanged);
    super.dispose();
  }

  void _onPlayerChanged() {
    final track = _player?.currentTrack;
    if (track?.path == _trackPath) return;
    _load(track);
  }

  void _load(Track? track) {
    final path = track?.path;
    _trackPath = path;
    final token = ++_token;
    if (track == null || path == null || path.isEmpty || track.isYouTube) {
      setState(() {
        _loading = false;
        _lyrics = null;
      });
      return;
    }
    final loader = widget.loader ?? const LyricsService().load;
    setState(() {
      _loading = true;
      _lyrics = null;
    });
    unawaited(
      loader(path).then(
        (lyrics) {
          if (!mounted || token != _token) return;
          setState(() {
            _loading = false;
            _lyrics = lyrics;
          });
        },
        onError: (Object _) {
          if (!mounted || token != _token) return;
          setState(() {
            _loading = false;
            _lyrics = null;
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final track = context.select<PlayerController, Track?>(
      (controller) => controller.currentTrack,
    );
    final maxHeight = math.max(320.0, MediaQuery.sizeOf(context).height - 80.0);
    final lyrics = _lyrics;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.panelTop,
            borderRadius: BorderRadius.circular(AppLook.panelRadius),
            border: AppLook.minimal ? null : Border.all(color: AppColors.line),
            boxShadow: AppLook.minimal
                ? null
                : <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.55),
                      blurRadius: 60,
                      offset: const Offset(0, 24),
                    ),
                  ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 14, 12),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.lyrics_rounded,
                      size: 20,
                      color: AppColors.accent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(tr('Lyrics', 'Liedtext'), style: AppText.title),
                          if (track != null) ...<Widget>[
                            const SizedBox(height: 3),
                            Text(
                              '${track.title} · ${track.artist}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.small,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AppIconButton(
                      icon: Icons.close_rounded,
                      tooltip: tr('Close lyrics', 'Liedtext schließen'),
                      size: 34,
                      iconSize: 19,
                      background: AppColors.surface,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Container(height: 1, color: AppColors.lineSoft),
              Flexible(child: _buildBody(player, lyrics)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(PlayerController player, Lyrics? lyrics) {
    if (_loading) {
      return SizedBox(
        height: 220,
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.accent,
            ),
          ),
        ),
      );
    }
    if (lyrics == null || lyrics.isEmpty) {
      // YouTube tracks stream from the web and have no audio file or tag to
      // read lyrics from.
      final isYouTube = player.currentTrack?.isYouTube ?? false;
      return Padding(
        padding: const EdgeInsets.fromLTRB(28, 26, 28, 34),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.lyrics_outlined, size: 36, color: AppColors.faint),
            const SizedBox(height: 14),
            Text(
              isYouTube
                  ? tr(
                      'No lyrics for YouTube videos.',
                      'Kein Liedtext für YouTube-Videos.',
                    )
                  : tr('No lyrics found.', 'Kein Liedtext gefunden.'),
              style: AppText.bodyStrong,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              isYouTube
                  ? tr(
                      'MyCadence shows lyrics for local music with an .lrc file or a lyrics tag.',
                      'Liedtexte zeigt MyCadence für lokale Musik mit .lrc-Datei oder Liedtext-Tag.',
                    )
                  : tr(
                      'Place an .lrc file with the same name next to the audio file, or store the text in the lyrics tag of the track.',
                      'Lege eine .lrc-Datei mit demselben Namen neben die Audiodatei oder speichere den Text im Liedtext-Tag des Titels.',
                    ),
              textAlign: TextAlign.center,
              style: AppText.small.copyWith(height: 1.45),
            ),
          ],
        ),
      );
    }
    if (lyrics.synced) {
      return _SyncedLyrics(lyrics: lyrics, player: player);
    }
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 30),
      children: <Widget>[
        for (final line in lyrics.lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              line.text,
              textAlign: TextAlign.center,
              style: AppText.body.copyWith(
                fontSize: 15,
                height: 1.4,
                color: AppColors.textDim,
              ),
            ),
          ),
      ],
    );
  }
}

class _SyncedLyrics extends StatefulWidget {
  const _SyncedLyrics({required this.lyrics, required this.player});

  final Lyrics lyrics;
  final PlayerController player;

  @override
  State<_SyncedLyrics> createState() => _SyncedLyricsState();
}

class _SyncedLyricsState extends State<_SyncedLyrics> {
  final Map<int, GlobalKey> _keys = <int, GlobalKey>{};
  int _lastActive = -2;

  GlobalKey _keyFor(int index) => _keys.putIfAbsent(index, GlobalKey.new);

  void _scrollTo(int index) {
    if (index == _lastActive) return;
    _lastActive = index;
    if (index < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final lineContext = _keys[index]?.currentContext;
      if (lineContext == null) return;
      unawaited(
        Scrollable.ensureVisible(
          lineContext,
          alignment: 0.38,
          duration: AppMotion.duration(240),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    // Only the active line index rebuilds the list while playback advances.
    final active = context.select<PlayerController, int>(
      (player) => widget.lyrics.indexAt(player.position),
    );
    _scrollTo(active);
    final lines = widget.lyrics.lines;
    return ListView.builder(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 34),
      itemCount: lines.length,
      itemBuilder: (context, index) {
        final isActive = index == active;
        return Padding(
          key: _keyFor(index),
          padding: const EdgeInsets.only(bottom: 12),
          child: AnimatedDefaultTextStyle(
            duration: AppMotion.duration(160),
            style: TextStyle(
              fontFamily: AppText.family,
              fontSize: isActive ? 19 : 16,
              fontWeight: isActive ? FontWeight.w800 : FontWeight.w500,
              height: 1.35,
              color: isActive ? AppColors.accent : AppColors.textDim,
            ),
            child: Text(lines[index].text, textAlign: TextAlign.center),
          ),
        );
      },
    );
  }
}
