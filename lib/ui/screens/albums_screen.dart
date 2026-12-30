import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../../state/player_controller.dart';
import '../widgets/album_card.dart';
import '../widgets/controls.dart';
import 'layout_utils.dart';

enum _AlbumFilter { all, albums, singles }

/// All albums and singles in a responsive grid.
class AlbumsScreen extends StatefulWidget {
  const AlbumsScreen({super.key});

  @override
  State<AlbumsScreen> createState() => _AlbumsScreenState();
}

class _AlbumsScreenState extends State<AlbumsScreen> {
  _AlbumFilter _filter = _AlbumFilter.all;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final navigation = context.read<NavigationController>();
    final player = context.read<PlayerController>();

    final all = library.albums;
    final albumsOnly = all.where((album) => !album.isSingle).toList();
    final singlesOnly = all.where((album) => album.isSingle).toList();
    final visible = switch (_filter) {
      _AlbumFilter.all => all,
      _AlbumFilter.albums => albumsOnly,
      _AlbumFilter.singles => singlesOnly,
    };

    final subtitle = switch (_filter) {
      _AlbumFilter.all => trf(
        '{albums} and {singles}',
        '{albums} und {singles}',
        <String, Object?>{
          'albums': trPlural(
            albumsOnly.length,
            '{count} album',
            '{count} albums',
            '{count} Album',
            '{count} Alben',
            <String, Object?>{'count': albumsOnly.length},
          ),
          'singles': trPlural(
            singlesOnly.length,
            '{count} single track',
            '{count} single tracks',
            '{count} Einzeltitel',
            '{count} Einzeltitel',
            <String, Object?>{'count': singlesOnly.length},
          ),
        },
      ),
      _AlbumFilter.albums => trPlural(
        albumsOnly.length,
        '{count} album in your library',
        '{count} albums in your library',
        '{count} Album in deiner Bibliothek',
        '{count} Alben in deiner Bibliothek',
        <String, Object?>{'count': albumsOnly.length},
      ),
      _AlbumFilter.singles => trPlural(
        singlesOnly.length,
        '{count} single track in your library',
        '{count} single tracks in your library',
        '{count} Einzeltitel in deiner Bibliothek',
        '{count} Einzeltitel in deiner Bibliothek',
        <String, Object?>{'count': singlesOnly.length},
      ),
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = contentPaddingFor(constraints.maxWidth);
        final contentWidth = constraints.maxWidth - horizontal * 2;
        final columns = gridColumnsFor(contentWidth);
        final itemWidth = gridItemWidthFor(contentWidth, columns);
        final narrow = contentWidth < 700;
        final filters = Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            FilterPill(
              label: tr('All', 'Alle'),
              selected: _filter == _AlbumFilter.all,
              onTap: () => setState(() => _filter = _AlbumFilter.all),
            ),
            FilterPill(
              label: tr('Albums', 'Alben'),
              selected: _filter == _AlbumFilter.albums,
              onTap: () => setState(() => _filter = _AlbumFilter.albums),
            ),
            FilterPill(
              label: 'Singles',
              selected: _filter == _AlbumFilter.singles,
              onTap: () => setState(() => _filter = _AlbumFilter.singles),
            ),
          ],
        );

        return CustomScrollView(
          key: const PageStorageKey<String>('albums-scroll'),
          slivers: <Widget>[
            SliverPadding(
              padding: EdgeInsets.fromLTRB(horizontal, 6, horizontal, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (narrow) ...<Widget>[
                      PageHeading(
                        title: tr('Albums', 'Alben'),
                        subtitle: subtitle,
                      ),
                      const SizedBox(height: 16),
                      filters,
                    ] else
                      PageHeading(
                        title: tr('Albums', 'Alben'),
                        subtitle: subtitle,
                        trailing: filters,
                      ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
            if (visible.isEmpty)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: horizontal),
                sliver: SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Text(
                      _filter == _AlbumFilter.singles
                          ? tr(
                              'All tracks have an album tag. Single tracks appear here when an album is missing.',
                              'Alle Titel haben ein Album-Tag. Einzeltitel erscheinen hier, sobald ein Album fehlt.',
                            )
                          : tr(
                              'No entries in this view.',
                              'Keine Einträge in dieser Ansicht.',
                            ),
                      style: AppText.small,
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 36),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: itemWidth + 62,
                    crossAxisSpacing: kGridSpacing,
                    mainAxisSpacing: 24,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final album = visible[index];
                    return AlbumCard(
                      album: album,
                      onOpen: () => navigation.openAlbum(album.id),
                      onPlay: () => unawaited(player.playTracks(album.tracks)),
                    );
                  }, childCount: visible.length),
                ),
              ),
          ],
        );
      },
    );
  }
}
