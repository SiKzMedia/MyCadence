import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/l10n.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../state/library_controller.dart';
import '../../state/navigation_controller.dart';
import '../../state/player_controller.dart';
import '../../state/playlist_controller.dart';
import '../widgets/add_to_playlist_button.dart';
import '../widgets/add_to_queue_button.dart';
import '../widgets/controls.dart';
import '../widgets/cover_art.dart';
import 'layout_utils.dart';
import 'support_views.dart';

/// One playlist with its tracks, reorderable by drag.
class PlaylistDetailScreen extends StatelessWidget {
  const PlaylistDetailScreen({super.key, required this.playlistId});

  final String playlistId;

  Future<void> _rename(BuildContext context, Playlist playlist) async {
    final controller = context.read<PlaylistController>();
    final name = await showPlaylistNameDialog(
      context,
      title: tr('Rename playlist', 'Wiedergabeliste umbenennen'),
      confirmLabel: tr('Save', 'Speichern'),
      initial: playlist.name,
    );
    if (name == null || !context.mounted) return;
    await controller.rename(playlist.id, name);
  }

  Future<void> _export(BuildContext context, Playlist playlist) async {
    final controller = context.read<PlaylistController>();
    final content = controller.buildM3uExport(playlist.id);
    if (content == null) {
      showAppSnack(
        context,
        tr(
          'This playlist has no local tracks.',
          'Die Liste enthält keine lokalen Titel.',
        ),
        error: true,
      );
      return;
    }
    try {
      final uri = await FilePicker.saveFile(
        fileName: '${_safeFileName(playlist.name)}.m3u',
        bytes: utf8.encoder.convert(content),
        mimeType: 'audio/x-mpegurl',
        dialogTitle: tr('Save M3U file', 'M3U-Datei speichern'),
      );
      if (uri == null || !context.mounted) return;
      showAppSnack(context, tr('M3U file saved.', 'M3U-Datei gespeichert.'));
    } catch (_) {
      if (context.mounted) {
        showAppSnack(
          context,
          tr(
            'The M3U file could not be saved.',
            'Die M3U-Datei konnte nicht gespeichert werden.',
          ),
          error: true,
        );
      }
    }
  }

  Future<void> _delete(BuildContext context, Playlist playlist) async {
    final controller = context.read<PlaylistController>();
    final navigation = context.read<NavigationController>();
    final confirmed = await showMotionDialog<bool>(
      context,
      barrierLabel: tr('Close dialog', 'Dialog schließen'),
      builder: (_) => _DeletePlaylistDialog(name: playlist.name),
    );
    if (confirmed != true || !context.mounted) return;
    await controller.delete(playlist.id);
    if (!context.mounted) return;
    if (navigation.canGoBack) {
      navigation.goBack();
    } else {
      navigation.openSection(AppSection.playlists);
    }
    showAppSnack(
      context,
      trf(
        '“{name}” was deleted.',
        '„{name}“ wurde gelöscht.',
        <String, Object?>{'name': playlist.name},
      ),
    );
  }

  String _safeFileName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return cleaned.isEmpty ? tr('Playlist', 'Wiedergabeliste') : cleaned;
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PlaylistController>();
    final library = context.watch<LibraryController>();
    final playlist = controller.playlistById(playlistId);
    if (playlist == null) {
      return MissingItemView(
        title: tr('Playlist not found', 'Wiedergabeliste nicht gefunden'),
        message: tr(
          'This playlist no longer exists.',
          'Diese Wiedergabeliste gibt es nicht mehr.',
        ),
      );
    }
    final player = context.read<PlayerController>();
    final playable = controller.resolveTracks(playlist, library.trackByPath);
    final entries = playlist.tracks;

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = contentPaddingFor(constraints.maxWidth);
        final narrow = constraints.maxWidth < 760;
        final listInset = (horizontal - 10).clamp(8.0, 100.0);

        return CustomScrollView(
          key: PageStorageKey<String>('playlist-${playlist.id}'),
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: _PlaylistHeader(
                playlist: playlist,
                playable: playable,
                horizontal: horizontal,
                narrow: narrow,
                onPlay: () => unawaited(player.playTracks(playable)),
                onShuffle: () =>
                    unawaited(player.playTracks(playable, shuffle: true)),
                onRename: () => unawaited(_rename(context, playlist)),
                onExport: () => unawaited(_export(context, playlist)),
                onDelete: () => unawaited(_delete(context, playlist)),
              ),
            ),
            if (entries.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(horizontal, 14, horizontal, 40),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 22,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surface.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.lineSoft),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.playlist_add_rounded,
                          size: 22,
                          color: AppColors.accent,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            tr(
                              'This playlist is still empty. Add tracks through “Add to playlist” in the lists.',
                              'Diese Wiedergabeliste ist noch leer. Füge Titel über „Zu Wiedergabeliste hinzufügen“ in den Listen hinzu.',
                            ),
                            style: AppText.small,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else ...<Widget>[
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
                              width: 126,
                              child: Text('#', style: AppText.label),
                            ),
                            Expanded(
                              child: Text(
                                tr('Title', 'Titel'),
                                style: AppText.label,
                              ),
                            ),
                            SizedBox(
                              width: 72,
                              child: Text(
                                tr('Duration', 'Dauer'),
                                textAlign: TextAlign.right,
                                style: AppText.label,
                              ),
                            ),
                            const SizedBox(width: 44),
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
                padding: EdgeInsets.fromLTRB(listInset, 8, listInset, 36),
                sliver: SliverReorderableList(
                  itemCount: entries.length,
                  onReorderItem: (oldIndex, newIndex) {
                    // onReorderItem already removed the old slot; moveTrack
                    // expects the index from before the removal.
                    final target = newIndex >= oldIndex
                        ? newIndex + 1
                        : newIndex;
                    unawaited(
                      controller.moveTrack(playlist.id, oldIndex, target),
                    );
                  },
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    final libraryTrack = entry.isYouTube
                        ? entry
                        : library.trackByPath(entry.path);
                    final available = libraryTrack != null;
                    return Padding(
                      key: ValueKey<String>('playlist-entry-${entry.path}'),
                      padding: const EdgeInsets.only(bottom: 2),
                      child: _PlaylistTrackRow(
                        entry: libraryTrack ?? entry,
                        index: index,
                        available: available,
                        onPlay: available
                            ? () => unawaited(
                                player.playTrack(libraryTrack, queue: playable),
                              )
                            : null,
                        onRemove: () => unawaited(
                          controller.removeTrackAt(playlist.id, index),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _PlaylistHeader extends StatelessWidget {
  const _PlaylistHeader({
    required this.playlist,
    required this.playable,
    required this.horizontal,
    required this.narrow,
    required this.onPlay,
    required this.onShuffle,
    required this.onRename,
    required this.onExport,
    required this.onDelete,
  });

  final Playlist playlist;
  final List<Track> playable;
  final double horizontal;
  final bool narrow;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final VoidCallback onRename;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = coverThemeFor(playlist.seed).palette;
    final tint = Color.lerp(palette.colors[0], AppColors.heroShade, 0.5)!;
    final coverSize = narrow ? 196.0 : 212.0;
    final coverRadius = AppLook.circular(18);
    final count = playlist.tracks.length;
    final duration = playlist.tracks.fold(
      Duration.zero,
      (sum, track) => sum + track.duration,
    );
    final meta = duration > Duration.zero
        ? trPlural(
            count,
            '{count} track · {duration}',
            '{count} tracks · {duration}',
            '{count} Titel · {duration}',
            '{count} Titel · {duration}',
            <String, Object?>{
              'count': count,
              'duration': formatTotalDuration(duration),
            },
          )
        : trPlural(
            count,
            '{count} track',
            '{count} tracks',
            '{count} Titel',
            '{count} Titel',
            <String, Object?>{'count': count},
          );
    final canPlay = playable.isNotEmpty;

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
      child: CoverArt(seed: playlist.seed, borderRadius: coverRadius),
    );

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        MetaBadge(
          label: tr('Playlist', 'Wiedergabeliste'),
          icon: Icons.queue_music_rounded,
          foreground: AppColors.accent,
          background: AppColors.accent.withValues(alpha: 0.1),
        ),
        const SizedBox(height: 14),
        Text(
          playlist.name,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: AppText.display.copyWith(
            fontSize: narrow ? 31 : 46,
            height: 1.05,
            letterSpacing: narrow ? -1.1 : -1.7,
          ),
        ),
        const SizedBox(height: 12),
        Text(meta, style: AppText.small.copyWith(fontSize: 13)),
        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            PillButton(
              label: tr('Play', 'Abspielen'),
              icon: Icons.play_arrow_rounded,
              onPressed: canPlay ? onPlay : null,
            ),
            AppIconButton(
              icon: Icons.shuffle_rounded,
              tooltip: tr('Shuffle play', 'Zufällig abspielen'),
              size: 46,
              iconSize: 22,
              color: AppColors.text,
              background: AppColors.surface.withValues(alpha: 0.8),
              onPressed: canPlay ? onShuffle : null,
            ),
            AddTracksToQueueButton(
              key: const ValueKey<String>('playlist-add-to-queue'),
              tracks: playable,
              name: playlist.name,
              background: AppColors.surface.withValues(alpha: 0.8),
            ),
            const SizedBox(width: 2),
            AppIconButton(
              icon: Icons.drive_file_rename_outline_rounded,
              tooltip: tr('Rename', 'Umbenennen'),
              size: 46,
              iconSize: 21,
              color: AppColors.text,
              background: AppColors.surface.withValues(alpha: 0.8),
              onPressed: onRename,
            ),
            AppIconButton(
              icon: Icons.download_rounded,
              tooltip: tr('Export as M3U', 'Als M3U exportieren'),
              size: 46,
              iconSize: 21,
              color: AppColors.text,
              background: AppColors.surface.withValues(alpha: 0.8),
              onPressed: onExport,
            ),
            AppIconButton(
              icon: Icons.delete_outline_rounded,
              tooltip: tr('Delete playlist', 'Wiedergabeliste löschen'),
              size: 46,
              iconSize: 21,
              color: AppColors.danger,
              background: AppColors.danger.withValues(alpha: 0.1),
              onPressed: onDelete,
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

class _PlaylistTrackRow extends StatelessWidget {
  const _PlaylistTrackRow({
    required this.entry,
    required this.index,
    required this.available,
    required this.onPlay,
    required this.onRemove,
  });

  final Track entry;
  final int index;
  final bool available;
  final VoidCallback? onPlay;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) {
        final color = available ? AppColors.text : AppColors.faint;
        return AnimatedContainer(
          duration: AppMotion.duration(130),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: hovered
                ? Colors.white.withValues(alpha: 0.055)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(11),
              onTap: onPlay,
              hoverColor: Colors.transparent,
              highlightColor: Colors.transparent,
              splashColor: Colors.white.withValues(alpha: 0.05),
              child: SizedBox(
                height: 58,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: <Widget>[
                      ReorderableDragStartListener(
                        index: index,
                        child: Tooltip(
                          message: tr(
                            'Drag to reorder',
                            'Zum Umsortieren ziehen',
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Icon(
                              Icons.drag_indicator_rounded,
                              size: 18,
                              color: hovered
                                  ? AppColors.textDim
                                  : AppColors.faint,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 30,
                        child: Center(
                          child: Text(
                            '${index + 1}',
                            style: AppText.time.copyWith(
                              fontSize: 12.5,
                              color: available ? null : AppColors.faint,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 42,
                        height: 42,
                        child: Opacity(
                          opacity: available ? 1 : 0.4,
                          child: CoverArt(
                            seed: entry.coverSeed,
                            imagePath: entry.coverPath,
                            imageUrl: entry.imageUrl,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              entry.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.bodyStrong.copyWith(
                                color: color,
                                fontSize: 14.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              available
                                  ? entry.artist
                                  : tr(
                                      'No longer in your library',
                                      'Nicht mehr in deiner Bibliothek',
                                    ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.small,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 48,
                        child: Text(
                          formatDuration(entry.duration),
                          textAlign: TextAlign.right,
                          style: AppText.time.copyWith(
                            color: available ? null : AppColors.faint,
                          ),
                        ),
                      ),
                      if (available)
                        AddToQueueButton(
                          track: entry,
                          color: hovered ? AppColors.textDim : AppColors.faint,
                        )
                      else
                        const SizedBox(width: 34),
                      AppIconButton(
                        icon: Icons.close_rounded,
                        tooltip: tr(
                          'Remove from playlist',
                          'Aus Wiedergabeliste entfernen',
                        ),
                        size: 34,
                        iconSize: 17,
                        color: hovered ? AppColors.textDim : AppColors.faint,
                        onPressed: onRemove,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DeletePlaylistDialog extends StatelessWidget {
  const _DeletePlaylistDialog({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
          decoration: BoxDecoration(
            color: AppColors.panelTop,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.line),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 60,
                offset: const Offset(0, 24),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                tr('Delete playlist?', 'Wiedergabeliste löschen?'),
                style: AppText.title,
              ),
              const SizedBox(height: 10),
              Text(
                trf(
                  '“{name}” will be deleted permanently. The music files stay on your device.',
                  '„{name}“ wird dauerhaft gelöscht. Die Musikdateien bleiben auf deinem Gerät.',
                  <String, Object?>{'name': name},
                ),
                style: AppText.small.copyWith(fontSize: 13),
              ),
              const SizedBox(height: 18),
              Row(
                children: <Widget>[
                  TextLink(
                    label: tr('Cancel', 'Abbrechen'),
                    onTap: () => Navigator.of(context).pop(false),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).pop(true),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: Text(tr('Delete', 'Löschen')),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      foregroundColor: AppColors.danger,
                      backgroundColor: AppColors.danger.withValues(alpha: 0.12),
                      side: BorderSide(
                        color: AppColors.danger.withValues(alpha: 0.45),
                      ),
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(
                        fontFamily: AppText.family,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
