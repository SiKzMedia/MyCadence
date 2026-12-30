import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/l10n.dart';
import '../../models/track.dart';
import '../../state/library_controller.dart';
import '../../state/player_controller.dart';
import '../../state/playlist_controller.dart';
import '../widgets/controls.dart';
import '../widgets/track_row.dart';
import 'layout_utils.dart';

/// Smart views built from the library: newest additions, most played tracks,
/// never played tracks and genre or year filters. Any view can be saved as a
/// normal playlist.
enum DiscoverMode { recent, mostPlayed, neverPlayed, genres, years }

extension _DiscoverModeLabel on DiscoverMode {
  String get label => switch (this) {
    DiscoverMode.recent => tr('Recently added', 'Zuletzt hinzugefügt'),
    DiscoverMode.mostPlayed => tr('Most played', 'Meistgespielt'),
    DiscoverMode.neverPlayed => tr('Never played', 'Nie gespielt'),
    DiscoverMode.genres => 'Genres',
    DiscoverMode.years => tr('Years', 'Jahre'),
  };
}

class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  DiscoverMode _mode = DiscoverMode.recent;
  String? _genre;
  int? _year;
  bool _saving = false;

  Future<void> _savePlaylist(String title, List<Track> tracks) async {
    if (_saving || tracks.isEmpty) return;
    final playlists = Provider.of<PlaylistController?>(context, listen: false);
    if (playlists == null) return;
    setState(() => _saving = true);
    try {
      final base = title.trim().isEmpty
          ? tr('Discover', 'Entdecken')
          : trf('Discover: {title}', 'Entdecken: {title}', <String, Object?>{
              'title': title,
            });
      final existing = playlists.playlists
          .map((item) => item.name.toLowerCase())
          .toSet();
      var name = base;
      var suffix = 2;
      while (existing.contains(name.toLowerCase())) {
        name = '$base ($suffix)';
        suffix++;
      }
      final created = await playlists.create(name, tracks: tracks);
      if (!mounted || created == null) return;
      showAppSnack(
        context,
        trPlural(
          tracks.length,
          'Playlist “{name}” saved with {count} track.',
          'Playlist “{name}” saved with {count} tracks.',
          'Wiedergabeliste „{name}“ mit {count} Titel gespeichert.',
          'Wiedergabeliste „{name}“ mit {count} Titeln gespeichert.',
          <String, Object?>{'name': name, 'count': tracks.length},
        ),
      );
    } catch (_) {
      if (mounted) {
        showAppSnack(
          context,
          tr(
            'The playlist could not be saved.',
            'Die Wiedergabeliste konnte nicht gespeichert werden.',
          ),
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final player = context.read<PlayerController>();

    final genres = _mode == DiscoverMode.genres
        ? library.genreTracks()
        : const <String, List<Track>>{};
    final years = _mode == DiscoverMode.years
        ? library.yearTracks()
        : const <int, List<Track>>{};
    if (_genre != null && !genres.containsKey(_genre)) _genre = null;
    if (_year != null && !years.containsKey(_year)) _year = null;

    final List<Track> tracks;
    String viewTitle;
    String emptyText;
    switch (_mode) {
      case DiscoverMode.recent:
        tracks = library.recentlyAddedTracks();
        viewTitle = tr('Recently added', 'Zuletzt hinzugefügt');
        emptyText = tr(
          'No tracks in your library.',
          'Keine Titel in deiner Bibliothek.',
        );
      case DiscoverMode.mostPlayed:
        tracks = library.mostPlayedTracks();
        viewTitle = tr('Most played', 'Meistgespielt');
        emptyText = tr(
          'No play counts yet. Play some tracks and they will show up here.',
          'Noch keine Wiedergabezähler. Spiele Titel ab, dann erscheinen sie hier.',
        );
      case DiscoverMode.neverPlayed:
        tracks = library.neverPlayedTracks();
        viewTitle = tr('Never played', 'Nie gespielt');
        emptyText = tr(
          'You have already played every track at least once.',
          'Du hast schon jeden Titel mindestens einmal gespielt.',
        );
      case DiscoverMode.genres:
        final selected = _genre;
        tracks = selected == null
            ? const <Track>[]
            : genres[selected] ?? const <Track>[];
        viewTitle = selected == null ? 'Genres' : 'Genre: $selected';
        emptyText = selected == null
            ? tr(
                'Pick a genre to see its tracks.',
                'Wähle ein Genre, um seine Titel zu sehen.',
              )
            : tr('No tracks in this genre.', 'Keine Titel in diesem Genre.');
      case DiscoverMode.years:
        final selected = _year;
        tracks = selected == null
            ? const <Track>[]
            : years[selected] ?? const <Track>[];
        viewTitle = selected == null
            ? tr('Years', 'Jahre')
            : trf('Year: {year}', 'Jahr: {year}', <String, Object?>{
                'year': selected,
              });
        emptyText = selected == null
            ? tr(
                'Pick a year to see its tracks.',
                'Wähle ein Jahr, um seine Titel zu sehen.',
              )
            : tr('No tracks from this year.', 'Keine Titel aus diesem Jahr.');
    }
    final hasFilterChoices =
        (_mode == DiscoverMode.genres && genres.isNotEmpty) ||
        (_mode == DiscoverMode.years && years.isNotEmpty);
    if (_mode == DiscoverMode.genres && genres.isEmpty) {
      emptyText = tr(
        'No genre tags in your tracks.',
        'Keine Genre-Angaben in deinen Titeln.',
      );
    }
    if (_mode == DiscoverMode.years && years.isEmpty) {
      emptyText = tr(
        'No year tags in your tracks.',
        'Keine Jahres-Angaben in deinen Titeln.',
      );
    }

    final totalDuration = tracks.fold(
      Duration.zero,
      (sum, track) => sum + track.duration,
    );
    final durationText = formatTotalDuration(totalDuration);
    final subtitle = library.tracks.isEmpty
        ? tr(
            'No tracks in your library yet',
            'Noch keine Titel in deiner Bibliothek',
          )
        : trPlural(
            library.tracks.length,
            '{count} track · Recently added, Most played, Never played, Genres and Years',
            '{count} tracks · Recently added, Most played, Never played, Genres and Years',
            '{count} Titel · Zuletzt hinzugefügt, Meistgespielt, Nie gespielt, Genres und Jahre',
            '{count} Titel · Zuletzt hinzugefügt, Meistgespielt, Nie gespielt, Genres und Jahre',
            <String, Object?>{'count': library.tracks.length},
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = contentPaddingFor(constraints.maxWidth);
        final listInset = (horizontal - 10).clamp(8.0, 100.0);
        return CustomScrollView(
          key: const PageStorageKey<String>('discover-scroll'),
          slivers: <Widget>[
            SliverPadding(
              padding: EdgeInsets.fromLTRB(horizontal, 6, horizontal, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    PageHeading(
                      title: tr('Discover', 'Entdecken'),
                      subtitle: subtitle,
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (final mode in DiscoverMode.values)
                          FilterPill(
                            key: ValueKey<String>('discover-mode-${mode.name}'),
                            label: mode.label,
                            selected: _mode == mode,
                            onTap: () => setState(() => _mode = mode),
                          ),
                      ],
                    ),
                    if (hasFilterChoices) ...<Widget>[
                      const SizedBox(height: 14),
                      if (_mode == DiscoverMode.genres)
                        _ChoiceWrap(
                          children: <Widget>[
                            for (final entry in genres.entries)
                              FilterPill(
                                label: '${entry.key} (${entry.value.length})',
                                selected: _genre == entry.key,
                                onTap: () => setState(() {
                                  _genre = _genre == entry.key
                                      ? null
                                      : entry.key;
                                }),
                              ),
                          ],
                        )
                      else
                        _ChoiceWrap(
                          children: <Widget>[
                            for (final entry in years.entries)
                              FilterPill(
                                label: '${entry.key} (${entry.value.length})',
                                selected: _year == entry.key,
                                onTap: () => setState(() {
                                  _year = _year == entry.key ? null : entry.key;
                                }),
                              ),
                          ],
                        ),
                    ],
                    const SizedBox(height: 18),
                    if (tracks.isNotEmpty)
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          PillButton(
                            label: tr('Play', 'Abspielen'),
                            icon: Icons.play_arrow_rounded,
                            dense: true,
                            onPressed: () =>
                                unawaited(player.playTracks(tracks)),
                          ),
                          AppIconButton(
                            icon: Icons.shuffle_rounded,
                            tooltip: tr('Shuffle play', 'Zufällig abspielen'),
                            size: 38,
                            iconSize: 19,
                            color: AppColors.textDim,
                            background: AppColors.surface,
                            onPressed: () => unawaited(
                              player.playTracks(tracks, shuffle: true),
                            ),
                          ),
                          PillButton(
                            key: const ValueKey<String>('discover-save'),
                            label: _saving
                                ? tr('Saving…', 'Speichert …')
                                : tr(
                                    'Save as playlist',
                                    'Als Wiedergabeliste speichern',
                                  ),
                            icon: Icons.playlist_add_rounded,
                            dense: true,
                            primary: false,
                            onPressed: _saving
                                ? null
                                : () => unawaited(
                                    _savePlaylist(viewTitle, tracks),
                                  ),
                          ),
                        ],
                      ),
                    if (tracks.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 16),
                      SectionHeader(
                        title: viewTitle,
                        subtitle: trPlural(
                          tracks.length,
                          '{count} track · {duration}',
                          '{count} tracks · {duration}',
                          '{count} Titel · {duration}',
                          '{count} Titel · {duration}',
                          <String, Object?>{
                            'count': tracks.length,
                            'duration': durationText,
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
            if (tracks.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _DiscoverEmpty(text: emptyText),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(listInset, 0, listInset, 36),
                sliver: SliverList.builder(
                  itemCount: tracks.length,
                  itemBuilder: (context, index) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: TrackRow(
                        key: ValueKey<String>('discover-${tracks[index].path}'),
                        track: tracks[index],
                        queue: tracks,
                        index: index + 1,
                        showCover: true,
                        showArtist: true,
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

class _ChoiceWrap extends StatelessWidget {
  const _ChoiceWrap({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (var i = 0; i < children.length; i++) ...<Widget>[
            children[i],
            if (i < children.length - 1) const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

class _DiscoverEmpty extends StatelessWidget {
  const _DiscoverEmpty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 64),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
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
                child: Icon(
                  Icons.explore_outlined,
                  size: 27,
                  color: AppColors.accent,
                ),
              ),
              const SizedBox(height: 18),
              Text(text, textAlign: TextAlign.center, style: AppText.small),
            ],
          ),
        ),
      ),
    );
  }
}
