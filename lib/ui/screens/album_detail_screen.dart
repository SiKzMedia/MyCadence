import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/l10n.dart';
import '../../models/album.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../../state/player_controller.dart';
import '../widgets/add_to_queue_button.dart';
import '../widgets/controls.dart';
import '../widgets/cover_art.dart';
import '../widgets/track_row.dart';
import 'layout_utils.dart';
import 'support_views.dart';

/// Album page with a tinted header and its track list.
class AlbumDetailScreen extends StatelessWidget {
  const AlbumDetailScreen({super.key, required this.albumId});

  final String albumId;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final album = library.albumById(albumId);
    if (album == null) {
      return MissingItemView(
        title: tr('Album not found', 'Album nicht gefunden'),
        message: tr(
          'This album is no longer in your library.',
          'Dieses Album ist nicht mehr in deiner Bibliothek.',
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = contentPaddingFor(constraints.maxWidth);
        final narrow = constraints.maxWidth < 760;
        final listInset = (horizontal - 10).clamp(8.0, 100.0);
        final distinctArtists = album.tracks
            .map((track) => track.artist)
            .toSet();
        final manyArtists = distinctArtists.length > 1;

        return CustomScrollView(
          key: PageStorageKey<String>('album-$albumId'),
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: _AlbumHeader(
                album: album,
                horizontal: horizontal,
                narrow: narrow,
              ),
            ),
            if (album.tracks.length > 1)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(listInset, 8, listInset, 0),
                sliver: SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Column(
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            const SizedBox(
                              width: 36,
                              child: Text('#', style: AppText.label),
                            ),
                            Expanded(
                              child: Text(
                                tr('Title', 'Titel'),
                                style: AppText.label,
                              ),
                            ),
                            const SizedBox(width: 106),
                            SizedBox(
                              width: 72,
                              child: Text(
                                tr('Duration', 'Dauer'),
                                textAlign: TextAlign.right,
                                style: AppText.label,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        Container(height: 1, color: AppColors.lineSoft),
                      ],
                    ),
                  ),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                listInset,
                album.tracks.length > 1 ? 8 : 10,
                listInset,
                36,
              ),
              sliver: SliverList.builder(
                itemCount: album.tracks.length,
                itemBuilder: (context, index) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: TrackRow(
                      track: album.tracks[index],
                      queue: album.tracks,
                      index: index + 1,
                      showCover: false,
                      showArtist: manyArtists,
                      showAlbum: false,
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AlbumHeader extends StatelessWidget {
  const _AlbumHeader({
    required this.album,
    required this.horizontal,
    required this.narrow,
  });

  final Album album;
  final double horizontal;
  final bool narrow;

  @override
  Widget build(BuildContext context) {
    final palette = coverThemeFor(album.seed).palette;
    final tint = Color.lerp(palette.colors[0], AppColors.heroShade, 0.5)!;
    final coverSize = narrow ? 200.0 : 212.0;
    final coverRadius = AppLook.circular(18);

    final cover = Container(
      width: coverSize,
      height: coverSize,
      decoration: BoxDecoration(
        borderRadius: coverRadius,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 38,
            spreadRadius: -8,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: CoverArt(
        seed: album.seed,
        imagePath: album.coverPath,
        borderRadius: coverRadius,
      ),
    );

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            MetaBadge(
              label: album.kindLabel,
              icon: album.isSingle
                  ? Icons.music_note_rounded
                  : Icons.album_rounded,
              foreground: AppColors.accent,
              background: AppColors.accent.withValues(alpha: 0.1),
            ),
            if (album.year != null && album.year! > 0)
              MetaBadge(label: '${album.year}'),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          album.title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: AppText.display.copyWith(
            fontSize: narrow ? 31 : 46,
            height: 1.05,
            letterSpacing: narrow ? -1.1 : -1.7,
          ),
        ),
        const SizedBox(height: 14),
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () =>
                context.read<NavigationController>().openArtist(album.artist),
            hoverColor: Colors.white.withValues(alpha: 0.06),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(2, 2, 8, 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    width: 27,
                    height: 27,
                    child: CoverArt(
                      seed: 'artist:${album.artist}',
                      imagePath: album.coverPath,
                      borderRadius: BorderRadius.circular(999),
                      adaptShape: false,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Flexible(
                    child: Text(
                      album.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong.copyWith(fontSize: 14.5),
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: AppColors.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          trPlural(
            album.tracks.length,
            '{count} track · {duration}',
            '{count} tracks · {duration}',
            '{count} Titel · {duration}',
            '{count} Titel · {duration}',
            <String, Object?>{
              'count': album.tracks.length,
              'duration': album.tracks.length == 1
                  ? formatDuration(album.duration)
                  : formatTotalDuration(album.duration),
            },
          ),
          style: AppText.small.copyWith(fontSize: 13),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            PillButton(
              label: tr('Play', 'Abspielen'),
              icon: Icons.play_arrow_rounded,
              onPressed: () => unawaited(
                context.read<PlayerController>().playTracks(album.tracks),
              ),
            ),
            AppIconButton(
              icon: Icons.shuffle_rounded,
              tooltip: tr('Shuffle play', 'Zufällig abspielen'),
              size: 46,
              iconSize: 22,
              color: AppColors.text,
              background: AppColors.surface.withValues(alpha: 0.8),
              onPressed: () => unawaited(
                context.read<PlayerController>().playTracks(
                  album.tracks,
                  shuffle: true,
                ),
              ),
            ),
            AddTracksToQueueButton(
              key: const ValueKey<String>('album-add-to-queue'),
              tracks: album.tracks,
              name: album.title,
              background: AppColors.surface.withValues(alpha: 0.8),
            ),
          ],
        ),
      ],
    );

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const <double>[0, 0.55, 1],
          colors: <Color>[
            Color.lerp(AppColors.panelTop, tint, 0.72)!,
            Color.lerp(AppColors.panelTop, tint, 0.34)!,
            AppColors.panelTop.withValues(alpha: 0),
          ],
        ),
      ),
      padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, 24),
      child: narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[cover, const SizedBox(height: 20), details],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                cover,
                const SizedBox(width: 26),
                Expanded(child: details),
              ],
            ),
    );
  }
}
