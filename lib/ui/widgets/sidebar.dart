import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/l10n.dart';
import '../../models/track.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../../state/player_controller.dart';
import '../../state/playlist_controller.dart';
import 'add_to_queue_button.dart';
import 'brand_mark.dart';
import 'controls.dart';
import 'cover_art.dart';

/// Left navigation with sections, history, folders and an offline note.
class Sidebar extends StatelessWidget {
  const Sidebar({
    super.key,
    required this.expanded,
    required this.onAddFolder,
    required this.onManageFolders,
    required this.onNavigate,
    required this.onToggleExpanded,
  });

  final bool expanded;
  final VoidCallback onAddFolder;
  final VoidCallback onManageFolders;
  final ValueChanged<AppSection> onNavigate;
  final VoidCallback onToggleExpanded;

  @override
  Widget build(BuildContext context) {
    final navigation = context.watch<NavigationController>();
    final library = context.watch<LibraryController>();
    final playerState = context
        .select<PlayerController, ({String? path, bool playing})>(
          (player) =>
              (path: player.currentTrack?.path, playing: player.playing),
        );
    final currentSection = navigation.current.section;
    final playlistCount = _playlistCount(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (!expanded) {
          return _buildRail(
            currentSection,
            library,
            playlistCount,
            constraints.maxHeight,
          );
        }
        return _buildExpanded(
          context,
          currentSection,
          library,
          playlistCount,
          playerState,
          constraints.maxHeight,
        );
      },
    );
  }

  /// Playlist count without requiring the provider in isolated widget tests.
  int _playlistCount(BuildContext context) {
    try {
      return Provider.of<PlaylistController>(context).playlists.length;
    } on ProviderNotFoundException {
      return 0;
    }
  }

  Widget _playlistsNav(AppSection currentSection, int count) {
    return _navItem(
      section: AppSection.playlists,
      currentSection: currentSection,
      icon: Icons.queue_music_outlined,
      activeIcon: Icons.queue_music_rounded,
      label: tr('Playlists', 'Wiedergabelisten'),
      trailing: count > 0 ? '$count' : null,
    );
  }

  Widget _navItem({
    required AppSection section,
    required AppSection currentSection,
    required IconData icon,
    required IconData activeIcon,
    required String label,
    String? trailing,
  }) {
    return _SidebarNavItem(
      icon: icon,
      activeIcon: activeIcon,
      label: label,
      expanded: expanded,
      selected: currentSection == section,
      trailing: trailing,
      onTap: () => onNavigate(section),
    );
  }

  List<Widget> _mainNav(AppSection currentSection) {
    return <Widget>[
      _navItem(
        section: AppSection.home,
        currentSection: currentSection,
        icon: Icons.home_outlined,
        activeIcon: Icons.home_rounded,
        label: tr('Home', 'Start'),
      ),
      const SizedBox(height: 4),
      _navItem(
        section: AppSection.albums,
        currentSection: currentSection,
        icon: Icons.album_outlined,
        activeIcon: Icons.album_rounded,
        label: tr('Albums', 'Alben'),
      ),
      const SizedBox(height: 4),
      _navItem(
        section: AppSection.artists,
        currentSection: currentSection,
        icon: Icons.people_alt_outlined,
        activeIcon: Icons.people_alt_rounded,
        label: tr('Artists', 'Künstler'),
      ),
      const SizedBox(height: 4),
      _navItem(
        section: AppSection.songs,
        currentSection: currentSection,
        icon: Icons.library_music_outlined,
        activeIcon: Icons.library_music_rounded,
        label: tr('Tracks', 'Titel'),
      ),
      const SizedBox(height: 4),
      _navItem(
        section: AppSection.discover,
        currentSection: currentSection,
        icon: Icons.explore_outlined,
        activeIcon: Icons.explore_rounded,
        label: tr('Discover', 'Entdecken'),
      ),
      const SizedBox(height: 4),
      _navItem(
        section: AppSection.youtube,
        currentSection: currentSection,
        icon: Icons.ondemand_video_outlined,
        activeIcon: Icons.ondemand_video_rounded,
        label: 'YouTube',
      ),
      const SizedBox(height: 4),
      _navItem(
        section: AppSection.spotify,
        currentSection: currentSection,
        icon: Icons.headphones_outlined,
        activeIcon: Icons.headphones_rounded,
        label: 'Spotify',
      ),
    ];
  }

  Widget _favoritesNav(AppSection currentSection, LibraryController library) {
    return _navItem(
      section: AppSection.favorites,
      currentSection: currentSection,
      icon: Icons.favorite_border_rounded,
      activeIcon: Icons.favorite_rounded,
      label: tr('Favorites', 'Favoriten'),
      trailing: library.favoriteCount > 0 ? '${library.favoriteCount}' : null,
    );
  }

  Widget _buildRail(
    AppSection currentSection,
    LibraryController library,
    int playlistCount,
    double height,
  ) {
    // The full rail needs about 650 px including padding. Shorter windows
    // scroll instead, so no control is clipped when the window is resized.
    final spacious = height >= 650;
    final content = Column(
      mainAxisSize: spacious ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        const Center(child: BrandMark(size: 34)),
        const SizedBox(height: 8),
        AppIconButton(
          icon: Icons.keyboard_double_arrow_right_rounded,
          tooltip: tr('Expand sidebar', 'Seitenleiste ausklappen'),
          size: 32,
          iconSize: 19,
          onPressed: onToggleExpanded,
        ),
        const SizedBox(height: 12),
        ..._mainNav(currentSection),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Container(height: 1, color: AppColors.lineSoft),
        ),
        const SizedBox(height: 14),
        _favoritesNav(currentSection, library),
        const SizedBox(height: 4),
        _playlistsNav(currentSection, playlistCount),
        if (spacious) const Spacer() else const SizedBox(height: 16),
        Tooltip(
          message: tr('Manage music folders', 'Musikordner verwalten'),
          child: _RailFolderButton(onTap: onManageFolders),
        ),
        const SizedBox(height: 8),
        AppIconButton(
          icon: Icons.add_rounded,
          tooltip: tr('Add folder', 'Ordner hinzufügen'),
          size: 40,
          iconSize: 20,
          background: AppColors.surface,
          onPressed: onAddFolder,
        ),
        const SizedBox(height: 12),
        Tooltip(
          message: tr('Fully offline', 'Ganz offline'),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.offline_bolt_rounded,
              size: 19,
              color: AppColors.accent,
            ),
          ),
        ),
      ],
    );

    return Container(
      color: AppColors.sidebar,
      padding: const EdgeInsets.fromLTRB(14, 20, 14, 14),
      child: spacious ? content : SingleChildScrollView(child: content),
    );
  }

  Widget _buildExpanded(
    BuildContext context,
    AppSection currentSection,
    LibraryController library,
    int playlistCount,
    ({String? path, bool playing}) playerState,
    double height,
  ) {
    // Below 540 px the sidebar content scrolls as a whole. The offline card
    // only appears when there is room for it below the scrolling lists.
    final spacious = height >= 540;
    final showOffline = height >= 770;

    final recent = library.recentTracks;
    void playRecent(Track track) {
      unawaited(
        context.read<PlayerController>().playTrack(track, queue: recent),
      );
    }

    final header = Row(
      children: <Widget>[
        const BrandMark(size: 30),
        const SizedBox(width: 10),
        const Expanded(
          child: Text(
            'MyCadence',
            style: TextStyle(
              fontFamily: AppText.family,
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.9,
              color: AppColors.text,
            ),
          ),
        ),
        AppIconButton(
          icon: Icons.keyboard_double_arrow_left_rounded,
          tooltip: tr('Collapse sidebar', 'Seitenleiste einklappen'),
          size: 28,
          iconSize: 18,
          onPressed: onToggleExpanded,
        ),
      ],
    );

    final fixedTop = <Widget>[
      header,
      const SizedBox(height: 18),
      ..._mainNav(currentSection),
      const SizedBox(height: 14),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Container(height: 1, color: AppColors.lineSoft),
      ),
      const SizedBox(height: 12),
      _favoritesNav(currentSection, library),
      const SizedBox(height: 4),
      _playlistsNav(currentSection, playlistCount),
    ];

    final recentSection = _RecentSection(
      recent: recent,
      currentPath: playerState.path,
      playing: playerState.playing,
      onPlay: playRecent,
      onClear: library.clearRecent,
    );

    final foldersSection = _FoldersSection(
      library: library,
      onManageFolders: onManageFolders,
      onAddFolder: onAddFolder,
    );

    final offline = Padding(
      padding: const EdgeInsets.only(top: 12),
      child: _OfflineCard(library: library),
    );

    if (spacious) {
      return Container(
        color: AppColors.sidebar,
        padding: const EdgeInsets.fromLTRB(18, 20, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ...fixedTop,
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(top: 12),
                children: <Widget>[
                  recentSection,
                  const SizedBox(height: 18),
                  foldersSection,
                ],
              ),
            ),
            if (showOffline) offline,
          ],
        ),
      );
    }

    return Container(
      color: AppColors.sidebar,
      padding: const EdgeInsets.fromLTRB(18, 20, 16, 14),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ...fixedTop,
            const SizedBox(height: 14),
            recentSection,
            const SizedBox(height: 16),
            foldersSection,
            offline,
          ],
        ),
      ),
    );
  }
}

class _SidebarNavItem extends StatelessWidget {
  const _SidebarNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.expanded,
    required this.selected,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool expanded;
  final bool selected;
  final VoidCallback onTap;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final item = HoverBuilder(
      builder: (context, hovered) {
        final background = selected
            ? AppColors.navSelected
            : hovered
            ? Colors.white.withValues(alpha: 0.045)
            : Colors.transparent;
        return AnimatedContainer(
          duration: AppMotion.duration(130),
          height: 44,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(AppLook.minimal ? 22 : 12),
            border: selected && !AppLook.minimal
                ? Border.all(color: AppColors.lineSoft)
                : null,
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppLook.minimal ? 22 : 12),
              onTap: onTap,
              hoverColor: Colors.transparent,
              splashColor: Colors.white.withValues(alpha: 0.05),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: expanded ? 12 : 0),
                child: Row(
                  mainAxisAlignment: expanded
                      ? MainAxisAlignment.start
                      : MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(
                      selected ? activeIcon : icon,
                      size: 20,
                      color: selected ? AppColors.accent : AppColors.muted,
                    ),
                    if (expanded) ...<Widget>[
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppText.family,
                            fontSize: 14,
                            fontWeight: selected
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: selected
                                ? AppColors.text
                                : AppColors.textDim,
                          ),
                        ),
                      ),
                      if (selected)
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: AppColors.accent,
                            shape: BoxShape.circle,
                          ),
                        )
                      else if (trailing != null)
                        Text(
                          trailing!,
                          style: AppText.time.copyWith(
                            color: AppColors.faint,
                            fontSize: 11,
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    if (expanded) return item;
    return Tooltip(message: label, child: item);
  }
}

class _RecentSection extends StatelessWidget {
  const _RecentSection({
    required this.recent,
    required this.currentPath,
    required this.playing,
    required this.onPlay,
    required this.onClear,
  });

  final List<Track> recent;
  final String? currentPath;
  final bool playing;
  final ValueChanged<Track> onPlay;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 10, right: 2),
          child: Row(
            children: <Widget>[
              const Icon(
                Icons.history_rounded,
                size: 14,
                color: AppColors.faint,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr('Recently played', 'Zuletzt gespielt'),
                  style: const TextStyle(
                    fontFamily: AppText.family,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted,
                  ),
                ),
              ),
              if (recent.isNotEmpty)
                AppIconButton(
                  icon: Icons.playlist_remove_rounded,
                  tooltip: tr('Clear history', 'Verlauf leeren'),
                  size: 26,
                  iconSize: 16,
                  color: AppColors.faint,
                  onPressed: onClear,
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        if (recent.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 8, 8),
            child: Text(
              tr('Nothing played yet.', 'Noch nichts gespielt.'),
              style: AppText.small,
            ),
          )
        else
          for (final track in recent)
            _RecentTile(
              track: track,
              active: currentPath == track.path,
              playing: playing,
              onTap: () => onPlay(track),
            ),
      ],
    );
  }
}

class _RecentTile extends StatelessWidget {
  const _RecentTile({
    required this.track,
    required this.active,
    required this.playing,
    required this.onTap,
  });

  final Track track;
  final bool active;
  final bool playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: track.isYouTube
          ? '${track.title} · ${track.artist} · YouTube'
          : '${track.title} · ${track.artist}',
      waitDuration: const Duration(milliseconds: 700),
      child: HoverBuilder(
        builder: (context, hovered) {
          return AnimatedContainer(
            duration: AppMotion.duration(120),
            margin: const EdgeInsets.only(bottom: 2),
            height: 46,
            decoration: BoxDecoration(
              color: active
                  ? AppColors.accent.withValues(alpha: 0.08)
                  : hovered
                  ? Colors.white.withValues(alpha: 0.045)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onTap,
                hoverColor: Colors.transparent,
                splashColor: Colors.white.withValues(alpha: 0.04),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 32,
                        height: 32,
                        child: CoverArt(
                          seed: track.coverSeed,
                          imagePath: track.coverPath,
                          imageUrl: track.imageUrl,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppText.family,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                height: 1.25,
                                color: active
                                    ? AppColors.accent
                                    : AppColors.text,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.small.copyWith(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      AddToQueueButton(
                        track: track,
                        size: 28,
                        iconSize: 16,
                        color: hovered ? AppColors.textDim : AppColors.faint,
                      ),
                      const SizedBox(width: 2),
                      SizedBox(
                        width: 30,
                        child: Center(
                          child: active
                              ? Icon(
                                  playing
                                      ? Icons.graphic_eq_rounded
                                      : Icons.pause_rounded,
                                  size: 15,
                                  color: AppColors.accent,
                                )
                              : hovered
                              ? Icon(
                                  Icons.play_arrow_rounded,
                                  size: 17,
                                  color: AppColors.textDim,
                                )
                              : Text(
                                  formatDuration(track.duration),
                                  style: AppText.time.copyWith(
                                    fontSize: 10.5,
                                    color: AppColors.faint,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _FoldersSection extends StatelessWidget {
  const _FoldersSection({
    required this.library,
    required this.onManageFolders,
    required this.onAddFolder,
  });

  final LibraryController library;
  final VoidCallback onManageFolders;
  final VoidCallback onAddFolder;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 10, right: 2),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  tr('Folders', 'Ordner'),
                  style: const TextStyle(
                    fontFamily: AppText.family,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted,
                  ),
                ),
              ),
              AppIconButton(
                icon: Icons.add_rounded,
                tooltip: tr('Add folder', 'Ordner hinzufügen'),
                size: 28,
                iconSize: 17,
                background: AppColors.surface,
                onPressed: onAddFolder,
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        if (library.folders.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            child: Text(
              tr('No folders added yet.', 'Noch keine Ordner eingebunden.'),
              style: AppText.small,
            ),
          )
        else
          for (final folder in library.folders)
            _FolderRow(
              name: library.folderDisplayName(folder),
              path: folder,
              count: library.folderTrackCount(folder),
              onTap: onManageFolders,
            ),
      ],
    );
  }
}

class _FolderRow extends StatelessWidget {
  const _FolderRow({
    required this.name,
    required this.path,
    required this.count,
    required this.onTap,
  });

  final String name;
  final String path;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: path,
      waitDuration: const Duration(milliseconds: 700),
      child: HoverBuilder(
        builder: (context, hovered) {
          return AnimatedContainer(
            duration: AppMotion.duration(120),
            margin: const EdgeInsets.only(bottom: 2),
            decoration: BoxDecoration(
              color: hovered
                  ? Colors.white.withValues(alpha: 0.045)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: onTap,
                hoverColor: Colors.transparent,
                splashColor: Colors.white.withValues(alpha: 0.04),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Row(
                    children: <Widget>[
                      const Icon(
                        Icons.folder_open_rounded,
                        size: 16,
                        color: AppColors.faint,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.smallStrong.copyWith(
                            fontWeight: FontWeight.w600,
                            color: AppColors.textDim,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        formatCount(count),
                        style: AppText.time.copyWith(
                          color: AppColors.faint,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RailFolderButton extends StatelessWidget {
  const _RailFolderButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        hoverColor: AppColors.surfaceHigh,
        child: const SizedBox(
          width: 40,
          height: 40,
          child: Icon(
            Icons.folder_open_rounded,
            size: 19,
            color: AppColors.muted,
          ),
        ),
      ),
    );
  }
}

class _OfflineCard extends StatelessWidget {
  const _OfflineCard({required this.library});

  final LibraryController library;

  @override
  Widget build(BuildContext context) {
    final summary = library.isScanning && library.tracks.isEmpty
        ? tr('Reading files…', 'Wird eingelesen …')
        : trPlural(
            library.tracks.length,
            '{count} track · {size}',
            '{count} tracks · {size}',
            '{count} Titel · {size}',
            '{count} Titel · {size}',
            <String, Object?>{
              'count': formatCount(library.tracks.length),
              'size': formatBytes(library.totalSizeBytes),
            },
          );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: AppColors.lineSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 27,
                height: 27,
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.11),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.offline_bolt_rounded,
                  size: 15,
                  color: AppColors.accent,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  tr('Fully offline', 'Ganz offline'),
                  style: const TextStyle(
                    fontFamily: AppText.family,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.15,
                    color: AppColors.text,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            tr(
              'Your music stays on this device. No account, no telemetry.',
              'Deine Musik bleibt auf diesem Gerät. Kein Konto, keine Telemetrie.',
            ),
            style: const TextStyle(
              fontFamily: AppText.family,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.42,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            summary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.time.copyWith(
              color: AppColors.textDim,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}
