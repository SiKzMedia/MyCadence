import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/l10n.dart';
import '../../models/track.dart';
import '../../state/player_controller.dart';
import '../../state/youtube_controller.dart';
import '../widgets/add_to_queue_button.dart';
import '../widgets/controls.dart';
import '../widgets/cover_art.dart';
import 'layout_utils.dart';

/// Search YouTube and play the audio in MyCadence's own player.
class YoutubeScreen extends StatefulWidget {
  const YoutubeScreen({super.key});

  @override
  State<YoutubeScreen> createState() => _YoutubeScreenState();
}

class _YoutubeScreenState extends State<YoutubeScreen> {
  final TextEditingController _queryController = TextEditingController();
  final FocusNode _focusNode = FocusNode(debugLabel: 'youtube-search');
  bool _focused = false;
  bool _synced = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_synced) return;
    _synced = true;
    final saved = context.read<YoutubeController>().query;
    if (saved.isNotEmpty) _queryController.text = saved;
  }

  void _onFocusChanged() {
    if (!mounted) return;
    if (_focused != _focusNode.hasFocus) {
      setState(() => _focused = _focusNode.hasFocus);
    }
  }

  void _submit([String? value]) {
    final query = (value ?? _queryController.text).trim();
    if (query.isEmpty) return;
    _focusNode.unfocus();
    unawaited(context.read<YoutubeController>().search(query));
  }

  void _searchSuggestion(String query) {
    _queryController.text = query;
    _queryController.selection = TextSelection.collapsed(offset: query.length);
    _submit(query);
  }

  void _clear() {
    _queryController.clear();
    context.read<YoutubeController>().clear();
    _focusNode.requestFocus();
    setState(() {});
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final youtube = context.watch<YoutubeController>();
    final playerState = context
        .select<
          PlayerController,
          ({String? path, bool playing, bool preparing})
        >(
          (player) => (
            path: player.currentTrack?.path,
            playing: player.playing,
            preparing: player.preparing,
          ),
        );

    void playResult(Track track) {
      final player = context.read<PlayerController>();
      if (playerState.path == track.path) {
        if (!playerState.preparing) unawaited(player.togglePlay());
      } else {
        unawaited(player.playTrack(track, queue: youtube.results));
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = contentPaddingFor(constraints.maxWidth);
        final contentWidth = constraints.maxWidth - horizontal * 2;
        final narrow = contentWidth < 700;
        final listInset = (horizontal - 8).clamp(4.0, 100.0);
        final slivers = <Widget>[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(horizontal, 6, horizontal, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  PageHeading(
                    title: 'YouTube',
                    subtitle: tr(
                      'Search YouTube, paste a YouTube link and play it right in MyCadence. Needs internet.',
                      'In YouTube suchen, YouTube-Link einfügen und direkt in MyCadence abspielen. Benötigt Internet.',
                    ),
                  ),
                  const SizedBox(height: 18),
                  _SearchRow(
                    controller: _queryController,
                    focusNode: _focusNode,
                    focused: _focused,
                    searching: youtube.searching,
                    onChanged: (_) => setState(() {}),
                    onSubmit: _submit,
                    onClear: _clear,
                  ),
                  const SizedBox(height: 22),
                ],
              ),
            ),
          ),
        ];

        if (youtube.searching) {
          slivers.add(
            SliverFillRemaining(
              hasScrollBody: false,
              child: _StatusView(
                icon: youtube.isLink
                    ? Icons.link_rounded
                    : Icons.search_rounded,
                spinner: true,
                title: youtube.isLink
                    ? tr('Loading YouTube link…', 'YouTube-Link wird geladen …')
                    : tr('Searching YouTube…', 'YouTube wird durchsucht …'),
                message: youtube.isLink
                    ? tr(
                        'MyCadence reads the title and channel of the video.',
                        'MyCadence liest Titel und Kanal des Videos.',
                      )
                    : trf(
                        'Searching for “{query}”.',
                        'Die Suche nach „{query}“ läuft.',
                        <String, Object?>{'query': youtube.query},
                      ),
              ),
            ),
          );
        } else if (youtube.error != null) {
          slivers.add(
            SliverFillRemaining(
              hasScrollBody: false,
              child: _StatusView(
                icon: Icons.wifi_off_rounded,
                title: tr('Search not possible', 'Suche nicht möglich'),
                message: youtube.error!,
                actionLabel: tr('Try again', 'Erneut versuchen'),
                actionIcon: Icons.refresh_rounded,
                onAction: youtube.retry,
              ),
            ),
          );
        } else if (!youtube.hasSearched) {
          slivers.add(
            SliverPadding(
              padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 36),
              sliver: SliverToBoxAdapter(
                child: _IntroCard(
                  onSuggestion: _searchSuggestion,
                  narrow: narrow,
                ),
              ),
            ),
          );
        } else if (youtube.results.isEmpty) {
          slivers.add(
            SliverFillRemaining(
              hasScrollBody: false,
              child: _StatusView(
                icon: Icons.video_library_outlined,
                title: tr('No videos found', 'Keine Videos gefunden'),
                message: trf(
                  'YouTube returned no playable results for “{query}”. Try another search term.',
                  'Für „{query}“ hat YouTube keine abspielbaren Treffer geliefert. Versuche einen anderen Begriff.',
                  <String, Object?>{'query': youtube.query},
                ),
                actionLabel: tr('Clear search', 'Suche leeren'),
                actionIcon: Icons.close_rounded,
                onAction: _clear,
              ),
            ),
          );
        } else {
          slivers.add(
            SliverPadding(
              padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 0),
              sliver: SliverToBoxAdapter(
                child: SectionHeader(
                  title: youtube.isLink
                      ? tr('Video from your link', 'Video aus deinem Link')
                      : tr('Results', 'Ergebnisse'),
                  subtitle: youtube.isLink
                      ? tr(
                          '1 video · tap to play',
                          '1 Video · antippen zum Abspielen',
                        )
                      : narrow
                      ? trPlural(
                          youtube.results.length,
                          '{count} video · tap to play',
                          '{count} videos · tap to play',
                          '{count} Video · antippen zum Abspielen',
                          '{count} Videos · antippen zum Abspielen',
                          <String, Object?>{'count': youtube.results.length},
                        )
                      : trPlural(
                          youtube.results.length,
                          '{count} video for “{query}” · tap to play',
                          '{count} videos for “{query}” · tap to play',
                          '{count} Video für „{query}“ · antippen zum Abspielen',
                          '{count} Videos für „{query}“ · antippen zum Abspielen',
                          <String, Object?>{
                            'count': youtube.results.length,
                            'query': youtube.query,
                          },
                        ),
                ),
              ),
            ),
          );
          slivers.add(
            SliverPadding(
              padding: EdgeInsets.fromLTRB(listInset, 12, listInset, 36),
              sliver: SliverList.builder(
                itemCount: youtube.results.length,
                itemBuilder: (context, index) {
                  final track = youtube.results[index];
                  final active = playerState.path == track.path;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: _YoutubeResultTile(
                      track: track,
                      index: index + 1,
                      active: active,
                      playing: active && playerState.playing,
                      preparing: active && playerState.preparing,
                      narrow: narrow,
                      onTap: () => playResult(track),
                    ),
                  );
                },
              ),
            ),
          );
        }

        return CustomScrollView(
          key: const PageStorageKey<String>('youtube-scroll'),
          slivers: slivers,
        );
      },
    );
  }
}

class _SearchRow extends StatelessWidget {
  const _SearchRow({
    required this.controller,
    required this.focusNode,
    required this.focused,
    required this.searching,
    required this.onChanged,
    required this.onSubmit,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool focused;
  final bool searching;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmit;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final hasText = controller.text.trim().isNotEmpty;
    return Row(
      children: <Widget>[
        Expanded(
          child: AnimatedContainer(
            duration: AppMotion.duration(160),
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadii.pill),
              border: Border.all(
                color: focused
                    ? AppColors.accent.withValues(alpha: 0.5)
                    : AppColors.lineSoft,
              ),
            ),
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              onChanged: onChanged,
              onSubmitted: onSubmit,
              textInputAction: TextInputAction.search,
              style: const TextStyle(
                fontFamily: AppText.family,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
              ),
              cursorColor: AppColors.accent,
              cursorWidth: 1.6,
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 13),
                hintText: tr(
                  'Search or paste a YouTube link',
                  'Suchen oder YouTube-Link einfügen',
                ),
                hintStyle: AppText.small.copyWith(
                  color: AppColors.faint,
                  fontSize: 13.5,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 20,
                  color: AppColors.muted,
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 44,
                  minHeight: 44,
                ),
                suffixIcon: hasText
                    ? Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: AppIconButton(
                          icon: Icons.close_rounded,
                          tooltip: tr('Clear search', 'Suche leeren'),
                          size: 30,
                          iconSize: 16,
                          onPressed: onClear,
                        ),
                      )
                    : null,
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 0,
                  minHeight: 0,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        PillButton(
          label: searching
              ? tr('Searching…', 'Sucht …')
              : tr('Search', 'Suchen'),
          icon: Icons.search_rounded,
          onPressed: searching ? null : () => onSubmit(controller.text),
        ),
      ],
    );
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard({required this.onSuggestion, required this.narrow});

  final ValueChanged<String> onSuggestion;
  final bool narrow;

  static List<String> get _suggestions => <String>[
    'Lofi Beats',
    'Jazz',
    tr('Classical', 'Klassik'),
    tr('80s Hits', '80er Hits'),
    'Podcasts',
    tr('Live concerts', 'Live-Konzerte'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(narrow ? 18 : 24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            AppColors.surface.withValues(alpha: 0.72),
            AppColors.panelBottom.withValues(alpha: 0.85),
          ],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.lineSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.11),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.ondemand_video_rounded,
              size: 24,
              color: AppColors.accent,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            tr(
              'What do you want to hear on YouTube?',
              'Was möchtest du auf YouTube hören?',
            ),
            style: AppText.title.copyWith(fontSize: narrow ? 22 : 26),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: Text(
              tr(
                'Search for songs, mixes or podcasts, or paste a YouTube link. MyCadence fetches the audio track and plays it in your player, with queue, favorites and history.',
                'Suche nach Songs, Mixes oder Podcasts oder füge einen YouTube-Link ein. MyCadence holt die Audiospur und spielt sie in deinem Player ab – mit Warteschlange, Favoriten und Verlauf.',
              ),
              style: AppText.body.copyWith(color: AppColors.muted, height: 1.5),
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final label in _suggestions)
                FilterPill(
                  label: label,
                  selected: false,
                  onTap: () => onSuggestion(label),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 15,
                  color: AppColors.faint,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr(
                    'Search uses the public YouTube page and needs no account. On the first play, MyCadence downloads a small helper (yt-dlp) once and keeps it up to date. Live streams are not supported.',
                    'Die Suche nutzt die öffentliche YouTube-Seite und braucht kein Konto. Beim ersten Abspielen lädt MyCadence einmalig einen kleinen Helfer (yt-dlp) herunter und hält ihn selbst aktuell. Live-Streams werden nicht unterstützt.',
                  ),
                  style: AppText.small.copyWith(fontSize: 11.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusView extends StatelessWidget {
  const _StatusView({
    required this.icon,
    required this.title,
    required this.message,
    this.spinner = false,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool spinner;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 64),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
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
                child: spinner
                    ? Center(
                        child: SizedBox(
                          width: 26,
                          height: 26,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: AppColors.accent,
                          ),
                        ),
                      )
                    : Icon(icon, size: 28, color: AppColors.muted),
              ),
              const SizedBox(height: 18),
              Text(title, textAlign: TextAlign.center, style: AppText.title),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center, style: AppText.small),
              if (actionLabel != null && onAction != null) ...<Widget>[
                const SizedBox(height: 20),
                PillButton(
                  label: actionLabel!,
                  icon: actionIcon ?? Icons.refresh_rounded,
                  dense: true,
                  primary: false,
                  onPressed: onAction,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _YoutubeResultTile extends StatelessWidget {
  const _YoutubeResultTile({
    required this.track,
    required this.index,
    required this.active,
    required this.playing,
    required this.preparing,
    required this.narrow,
    required this.onTap,
  });

  final Track track;
  final int index;
  final bool active;
  final bool playing;
  final bool preparing;
  final bool narrow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final thumbWidth = narrow ? 124.0 : 164.0;
    final thumbHeight = narrow ? 70.0 : 92.0;
    return HoverBuilder(
      builder: (context, hovered) {
        return AnimatedContainer(
          duration: AppMotion.duration(130),
          decoration: BoxDecoration(
            color: active
                ? AppColors.accent.withValues(alpha: 0.075)
                : hovered
                ? Colors.white.withValues(alpha: 0.05)
                : AppColors.surface.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: active
                  ? AppColors.accent.withValues(alpha: 0.2)
                  : hovered
                  ? AppColors.line.withValues(alpha: 0.7)
                  : AppColors.lineSoft.withValues(alpha: 0.7),
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onTap,
              hoverColor: Colors.transparent,
              splashColor: Colors.white.withValues(alpha: 0.05),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: thumbWidth,
                      height: thumbHeight,
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          CoverArt(
                            seed: track.coverSeed,
                            imageUrl: track.imageUrl,
                            borderRadius: BorderRadius.circular(11),
                            adaptShape: false,
                          ),
                          AnimatedOpacity(
                            opacity: hovered || active ? 1 : 0,
                            duration: AppMotion.duration(140),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.38),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Center(
                                child: active && preparing
                                    ? const SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.4,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Icon(
                                        active && playing
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        size: 34,
                                        color: Colors.white,
                                      ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 6,
                            top: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '$index',
                                style: const TextStyle(
                                  fontFamily: AppText.family,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            right: 6,
                            bottom: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                formatDuration(track.duration),
                                style: const TextStyle(
                                  fontFamily: AppText.family,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                  fontFeatures: <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            track.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.bodyStrong.copyWith(
                              fontSize: 15,
                              height: 1.3,
                              color: active ? AppColors.accent : AppColors.text,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.small.copyWith(
                              color: AppColors.textDim,
                              fontSize: 12.5,
                            ),
                          ),
                          if (active) ...<Widget>[
                            const SizedBox(height: 5),
                            Text(
                              preparing
                                  ? tr(
                                      'Loading audio track…',
                                      'Audiospur wird geladen …',
                                    )
                                  : playing
                                  ? tr(
                                      'Playing in MyCadence',
                                      'Läuft gerade in MyCadence',
                                    )
                                  : tr('Paused', 'Pausiert'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.small.copyWith(
                                color: AppColors.accent,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    AddToQueueButton(
                      track: track,
                      size: 38,
                      iconSize: 20,
                      color: AppColors.textDim,
                      background: AppColors.surface,
                    ),
                    const SizedBox(width: 6),
                    if (active && preparing)
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: AppColors.accentInk,
                            ),
                          ),
                        ),
                      )
                    else
                      AppIconButton(
                        icon: active && playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        tooltip: active && playing
                            ? 'Pause'
                            : tr('Play in MyCadence', 'In MyCadence abspielen'),
                        size: 38,
                        iconSize: 21,
                        background: active
                            ? AppColors.accent
                            : AppColors.surface,
                        color: active ? AppColors.accentInk : AppColors.textDim,
                        onPressed: onTap,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
