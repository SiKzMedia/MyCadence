import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/l10n.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../../state/player_controller.dart';
import '../widgets/artist_card.dart';
import '../widgets/controls.dart';
import 'layout_utils.dart';

/// All artists in a responsive grid.
class ArtistsScreen extends StatelessWidget {
  const ArtistsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final navigation = context.read<NavigationController>();
    final player = context.read<PlayerController>();
    final artists = library.artists;

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = contentPaddingFor(constraints.maxWidth);
        final contentWidth = constraints.maxWidth - horizontal * 2;
        final columns = gridColumnsFor(contentWidth);
        final itemWidth = gridItemWidthFor(contentWidth, columns);

        return CustomScrollView(
          key: const PageStorageKey<String>('artists-scroll'),
          slivers: <Widget>[
            SliverPadding(
              padding: EdgeInsets.fromLTRB(horizontal, 6, horizontal, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    PageHeading(
                      title: tr('Artists', 'Künstler'),
                      subtitle: trPlural(
                        artists.length,
                        '{count} artist in your library',
                        '{count} artists in your library',
                        '{count} Künstler in deiner Bibliothek',
                        '{count} Künstler in deiner Bibliothek',
                        <String, Object?>{'count': artists.length},
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 36),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: itemWidth + 56,
                  crossAxisSpacing: kGridSpacing,
                  mainAxisSpacing: 22,
                ),
                delegate: SliverChildBuilderDelegate((context, index) {
                  final artist = artists[index];
                  return ArtistCard(
                    artist: artist,
                    onOpen: () => navigation.openArtist(artist.name),
                    onPlay: () => unawaited(player.playTracks(artist.tracks)),
                  );
                }, childCount: artists.length),
              ),
            ),
          ],
        );
      },
    );
  }
}
