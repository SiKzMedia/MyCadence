import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../models/artist.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../../state/player_controller.dart';
import '../widgets/album_card.dart';
import '../widgets/controls.dart';
import '../widgets/cover_art.dart';
import '../widgets/track_row.dart';
import 'layout_utils.dart';
import 'support_views.dart';

/// Artist page with portrait, tracks and albums.
class ArtistDetailScreen extends StatelessWidget {
  const ArtistDetailScreen({super.key, required this.artistName});

  final String artistName;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final artist = library.artistByName(artistName);
    if (artist == null) {
      return MissingItemView(
        title: tr('Artist not found', 'Künstler nicht gefunden'),
        message: tr(
          'This artist is no longer in your library.',
          'Dieser Künstler ist nicht mehr in deiner Bibliothek.',
        ),
      );
    }
    final navigation = context.read<NavigationController>();
    final player = context.read<PlayerController>();

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = contentPaddingFor(constraints.maxWidth);
        final contentWidth = constraints.maxWidth - horizontal * 2;
        final listInset = (horizontal - 10).clamp(8.0, 100.0);
        final narrow = constraints.maxWidth < 760;
        final columns = gridColumnsFor(contentWidth);
        final itemWidth = gridItemWidthFor(contentWidth, columns);

        return CustomScrollView(
          key: PageStorageKey<String>('artist-$artistName'),
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: _ArtistHeader(
                artist: artist,
                horizontal: horizontal,
                narrow: narrow,
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(horizontal, 22, horizontal, 0),
              sliver: SliverToBoxAdapter(
                child: SectionHeader(
                  title: tr('Tracks', 'Titel'),
                  subtitle: trPlural(
                    artist.tracks.length,
                    '{count} track',
                    '{count} tracks',
                    '{count} Titel',
                    '{count} Titel',
                    <String, Object?>{'count': artist.tracks.length},
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(listInset, 10, listInset, 0),
              sliver: SliverList.builder(
                itemCount: artist.tracks.length,
                itemBuilder: (context, index) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: TrackRow(
                      track: artist.tracks[index],
                      queue: artist.tracks,
                      index: index + 1,
                      showArtist: false,
                      showAlbum: true,
                    ),
                  );
                },
              ),
            ),
            if (artist.albums.isNotEmpty) ...<Widget>[
              SliverPadding(
                padding: EdgeInsets.fromLTRB(horizontal, 28, horizontal, 0),
                sliver: SliverToBoxAdapter(
                  child: SectionHeader(
                    title: tr('Albums', 'Alben'),
                    subtitle: trPlural(
                      artist.albums.length,
                      '{count} release',
                      '{count} releases',
                      '{count} Veröffentlichung',
                      '{count} Veröffentlichungen',
                      <String, Object?>{'count': artist.albums.length},
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 36),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: itemWidth + 62,
                    crossAxisSpacing: kGridSpacing,
                    mainAxisSpacing: 24,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final album = artist.albums[index];
                    return AlbumCard(
                      album: album,
                      onOpen: () => navigation.openAlbum(album.id),
                      onPlay: () => unawaited(player.playTracks(album.tracks)),
                    );
                  }, childCount: artist.albums.length),
                ),
              ),
            ] else
              const SliverToBoxAdapter(child: SizedBox(height: 36)),
          ],
        );
      },
    );
  }
}

class _ArtistHeader extends StatelessWidget {
  const _ArtistHeader({
    required this.artist,
    required this.horizontal,
    required this.narrow,
  });

  final Artist artist;
  final double horizontal;
  final bool narrow;

  @override
  Widget build(BuildContext context) {
    final palette = coverThemeFor(artist.seed).palette;
    final tint = Color.lerp(palette.colors[0], AppColors.heroShade, 0.5)!;
    final player = context.read<PlayerController>();
    final avatarSize = narrow ? 148.0 : 176.0;

    final avatar = Container(
      width: avatarSize,
      height: avatarSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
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
        seed: artist.seed,
        imagePath: artist.coverPath,
        borderRadius: BorderRadius.circular(999),
        adaptShape: false,
      ),
    );

    final albumCount = artist.albums.length;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        MetaBadge(
          label: tr('Artist', 'Künstler'),
          icon: Icons.person_rounded,
          foreground: AppColors.accent,
          background: AppColors.accent.withValues(alpha: 0.1),
        ),
        const SizedBox(height: 14),
        Text(
          artist.name,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: AppText.display.copyWith(
            fontSize: narrow ? 31 : 44,
            height: 1.05,
            letterSpacing: narrow ? -1.1 : -1.6,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          trf('{tracks} · {albums}', '{tracks} · {albums}', <String, Object?>{
            'tracks': trPlural(
              artist.tracks.length,
              '{count} track',
              '{count} tracks',
              '{count} Titel',
              '{count} Titel',
              <String, Object?>{'count': artist.tracks.length},
            ),
            'albums': trPlural(
              albumCount,
              '{count} album',
              '{count} albums',
              '{count} Album',
              '{count} Alben',
              <String, Object?>{'count': albumCount},
            ),
          }),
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
              onPressed: () => unawaited(player.playTracks(artist.tracks)),
            ),
            AppIconButton(
              icon: Icons.shuffle_rounded,
              tooltip: tr('Shuffle play', 'Zufällig abspielen'),
              size: 46,
              iconSize: 22,
              color: AppColors.text,
              background: AppColors.surface.withValues(alpha: 0.8),
              onPressed: () =>
                  unawaited(player.playTracks(artist.tracks, shuffle: true)),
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
      padding: EdgeInsets.fromLTRB(horizontal, 10, horizontal, 24),
      child: narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[avatar, const SizedBox(height: 20), details],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                avatar,
                const SizedBox(width: 28),
                Expanded(child: details),
              ],
            ),
    );
  }
}
