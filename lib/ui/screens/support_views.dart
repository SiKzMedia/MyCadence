import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../folder_dialog.dart';
import '../widgets/brand_mark.dart';
import '../widgets/controls.dart';
import '../widgets/cover_art.dart';
import 'layout_utils.dart';

/// Shown while the first library scan is running.
class LibraryLoadingView extends StatelessWidget {
  const LibraryLoadingView({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const BrandMark(size: 46),
            const SizedBox(height: 24),
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: AppColors.accent,
              ),
            ),
            const SizedBox(height: 22),
            Text(
              tr('Reading your music…', 'Deine Musik wird gelesen …'),
              textAlign: TextAlign.center,
              style: AppText.title,
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                'MyCadence scans your folders for tracks, albums and covers.',
                'MyCadence durchsucht deine Ordner nach Titeln, Alben und Covern.',
              ),
              textAlign: TextAlign.center,
              style: AppText.small.copyWith(fontSize: 13.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// First-run invitation and the state for folders without audio files.
class EmptyLibraryView extends StatelessWidget {
  const EmptyLibraryView({super.key, required this.onAddFolder});

  final VoidCallback onAddFolder;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final hasFolders = library.hasFolders;
    final error = library.scanError;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 960;
        final horizontal = contentPaddingFor(constraints.maxWidth);
        final copy = _EmptyCopy(
          hasFolders: hasFolders,
          error: error,
          onAddFolder: onAddFolder,
        );
        const vinyl = _VinylIllustration();

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(horizontal, 24, horizontal, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: wide
                  ? Row(
                      children: <Widget>[
                        Expanded(flex: 6, child: copy),
                        const SizedBox(width: 48),
                        const Expanded(flex: 5, child: Center(child: vinyl)),
                      ],
                    )
                  : Column(
                      children: <Widget>[
                        // On phones the button comes first so it is visible
                        // without scrolling; the illustration follows below.
                        copy,
                        const SizedBox(height: 24),
                        const _VinylIllustration(compact: true),
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _EmptyCopy extends StatelessWidget {
  const _EmptyCopy({
    required this.hasFolders,
    required this.error,
    required this.onAddFolder,
  });

  final bool hasFolders;
  final String? error;
  final VoidCallback onAddFolder;

  @override
  Widget build(BuildContext context) {
    final title = hasFolders
        ? tr('Nothing to hear here yet.', 'Hier ist noch nichts zu hören.')
        : tr('Your music belongs to you.', 'Deine Musik gehört dir.');
    final body = hasFolders
        ? tr(
            'Your folders contain no audio files that MyCadence can play. Choose another folder or add your music.',
            'In deinen Ordnern liegen keine Audiodateien, die MyCadence abspielen kann. Wähle einen anderen Ordner oder füge deine Musik hinzu.',
          )
        : tr(
            'Choose a folder with your songs. MyCadence reads tracks, albums and covers directly from your device – no account and no internet.',
            'Wähle einen Ordner mit deinen Songs. MyCadence liest Titel, Alben und Cover direkt von deinem Gerät – ohne Konto und ohne Internet.',
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: AppColors.accent.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(color: AppColors.accent.withValues(alpha: 0.2)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.offline_bolt_rounded,
                size: 15,
                color: AppColors.accent,
              ),
              const SizedBox(width: 7),
              Text(
                tr('Offline music player', 'Offline-Musikplayer'),
                style: TextStyle(
                  fontFamily: AppText.family,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.accent,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          title,
          style: AppText.display.copyWith(fontSize: 48, letterSpacing: -1.8),
        ),
        const SizedBox(height: 16),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Text(
            body,
            style: AppText.body.copyWith(
              fontSize: 15.5,
              height: 1.55,
              color: AppColors.muted,
            ),
          ),
        ),
        if (error != null) ...<Widget>[
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              const Icon(
                Icons.error_outline_rounded,
                size: 17,
                color: AppColors.danger,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  error!,
                  style: AppText.small.copyWith(color: AppColors.danger),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 26),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            PillButton(
              label: hasFolders
                  ? tr('Add folder', 'Ordner hinzufügen')
                  : tr('Choose music folder', 'Musikordner wählen'),
              icon: Icons.folder_open_rounded,
              onPressed: onAddFolder,
            ),
            if (hasFolders)
              PillButton(
                label: tr('Manage folders', 'Ordner verwalten'),
                icon: Icons.tune_rounded,
                primary: false,
                onPressed: () => showFolderDialog(context),
              ),
          ],
        ),
        const SizedBox(height: 30),
        Wrap(
          spacing: 20,
          runSpacing: 12,
          children: <Widget>[
            _Feature(
              icon: Icons.library_music_rounded,
              label: tr('MP3, FLAC, WAV & more', 'MP3, FLAC, WAV & mehr'),
            ),
            _Feature(
              icon: Icons.image_outlined,
              label: tr('Covers from your files', 'Cover aus deinen Dateien'),
            ),
            _Feature(
              icon: Icons.wifi_off_rounded,
              label: tr('Works fully offline', 'Läuft komplett offline'),
            ),
          ],
        ),
      ],
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 16, color: AppColors.accent),
        const SizedBox(width: 8),
        Text(
          label,
          style: AppText.smallStrong.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _VinylIllustration extends StatelessWidget {
  const _VinylIllustration({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 250.0 : 360.0;
    final label = size * 0.36;
    final hole = size * 0.032;
    return SizedBox(
      width: size + 40,
      height: size + 24,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Container(
            width: size + 20,
            height: size + 20,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: <Color>[
                  AppColors.accent.withValues(alpha: 0.16),
                  AppColors.accent.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
          Transform.rotate(
            angle: -0.18,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    Color(0xFF28322C),
                    Color(0xFF151B17),
                    Color(0xFF090C0A),
                  ],
                ),
                border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.6),
                    blurRadius: 48,
                    offset: const Offset(0, 26),
                    spreadRadius: -6,
                  ),
                ],
              ),
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  Positioned.fill(
                    child: CustomPaint(painter: _GroovePainter()),
                  ),
                  Container(
                    width: label,
                    height: label,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppColors.accent.withValues(alpha: 0.65),
                        width: 2,
                      ),
                      boxShadow: const <BoxShadow>[
                        BoxShadow(
                          color: Colors.black38,
                          blurRadius: 14,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: CoverArt(
                      seed: 'MyCadence:Offline:Vinyl',
                      borderRadius: BorderRadius.circular(999),
                      adaptShape: false,
                    ),
                  ),
                  Container(
                    width: hole,
                    height: hole,
                    decoration: BoxDecoration(
                      color: const Color(0xFF0B0F0C),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.25),
                        width: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 2,
            bottom: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceHigh,
                borderRadius: BorderRadius.circular(AppRadii.pill),
                border: Border.all(color: AppColors.line),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: Colors.black45,
                    blurRadius: 20,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.offline_bolt_rounded,
                    size: 15,
                    color: AppColors.accent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    tr('Ready for offline', 'Bereit für offline'),
                    style: TextStyle(
                      fontFamily: AppText.family,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDim,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroovePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final center = Offset(w / 2, w / 2);
    for (var i = 0; i < 9; i++) {
      final radius = w * (0.44 - i * 0.026);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.055)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1, w * 0.0035),
      );
    }
    final highlight = Rect.fromCircle(center: center, radius: w * 0.47);
    canvas.drawArc(
      highlight,
      -2.45,
      0.75,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.012
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawArc(
      highlight,
      0.55,
      0.45,
      false,
      Paint()
        ..color = AppColors.accent.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.008
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Shown when a detail page points to an item that no longer exists.
class MissingItemView extends StatelessWidget {
  const MissingItemView({
    super.key,
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.search_off_rounded,
                size: 28,
                color: AppColors.muted,
              ),
            ),
            const SizedBox(height: 18),
            Text(title, style: AppText.title, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                message,
                style: AppText.small.copyWith(fontSize: 13.5),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 22),
            PillButton(
              label: tr('Back', 'Zurück'),
              icon: Icons.arrow_back_rounded,
              dense: true,
              primary: false,
              onPressed: () {
                final navigation = context.read<NavigationController>();
                if (navigation.canGoBack) {
                  navigation.goBack();
                } else {
                  navigation.openSection(AppSection.home);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
