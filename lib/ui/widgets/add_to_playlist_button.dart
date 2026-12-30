import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../state/playlist_controller.dart';
import 'controls.dart';

/// Returns the playlist controller when the app provides one.
PlaylistController? maybePlaylistController(BuildContext context) {
  try {
    return Provider.of<PlaylistController>(context, listen: false);
  } on ProviderNotFoundException {
    return null;
  }
}

/// Round button that adds a song to a playlist.
class AddToPlaylistButton extends StatelessWidget {
  const AddToPlaylistButton({
    super.key,
    required this.track,
    this.size = 34,
    this.iconSize = 18,
    this.color = AppColors.faint,
    this.background,
  });

  final Track track;
  final double size;
  final double iconSize;
  final Color color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    if (maybePlaylistController(context) == null) {
      return const SizedBox.shrink();
    }
    return AppIconButton(
      icon: Icons.playlist_add_check_rounded,
      tooltip: tr('Add to playlist', 'Zu Wiedergabeliste hinzufügen'),
      size: size,
      iconSize: iconSize,
      color: color,
      background: background,
      onPressed: () => unawaited(showAddToPlaylistDialog(context, track)),
    );
  }
}

/// Result returned by the add-to-playlist dialog.
class PlaylistAddOutcome {
  const PlaylistAddOutcome({required this.playlistName, required this.added});

  final String playlistName;
  final bool added;
}

/// Lets the user pick a playlist for [track] or create a new one.
Future<void> showAddToPlaylistDialog(BuildContext context, Track track) async {
  final controller = maybePlaylistController(context);
  if (controller == null) return;
  final outcome = await showMotionDialog<PlaylistAddOutcome>(
    context,
    barrierLabel: tr('Close dialog', 'Dialog schließen'),
    builder: (_) => _AddToPlaylistDialog(controller: controller, track: track),
  );
  if (outcome == null || !context.mounted) return;
  showAppSnack(
    context,
    outcome.added
        ? trf(
            '“{title}” was added to “{playlist}”.',
            '„{title}“ wurde zu „{playlist}“ hinzugefügt.',
            <String, Object?>{
              'title': track.title,
              'playlist': outcome.playlistName,
            },
          )
        : trf(
            '“{title}” is already in “{playlist}”.',
            '„{title}“ ist schon in „{playlist}“.',
            <String, Object?>{
              'title': track.title,
              'playlist': outcome.playlistName,
            },
          ),
  );
}

/// Asks for a playlist name. Returns the trimmed name or null on cancel.
Future<String?> showPlaylistNameDialog(
  BuildContext context, {
  String? title,
  String? confirmLabel,
  String initial = '',
}) {
  return showMotionDialog<String>(
    context,
    barrierLabel: tr('Close dialog', 'Dialog schließen'),
    builder: (_) => _PlaylistNameDialog(
      title: title ?? tr('New playlist', 'Neue Wiedergabeliste'),
      confirmLabel: confirmLabel ?? tr('Create', 'Anlegen'),
      initial: initial,
    ),
  );
}

BoxDecoration _dialogDecoration() {
  return BoxDecoration(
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
  );
}

class _AddToPlaylistDialog extends StatefulWidget {
  const _AddToPlaylistDialog({required this.controller, required this.track});

  final PlaylistController controller;
  final Track track;

  @override
  State<_AddToPlaylistDialog> createState() => _AddToPlaylistDialogState();
}

class _AddToPlaylistDialogState extends State<_AddToPlaylistDialog> {
  final TextEditingController _name = TextEditingController();
  final FocusNode _nameFocus = FocusNode(debugLabel: 'playlist-name');
  bool _creating = false;
  bool _busy = false;

  @override
  void dispose() {
    _nameFocus.dispose();
    _name.dispose();
    super.dispose();
  }

  void _startCreating() {
    setState(() => _creating = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nameFocus.requestFocus();
    });
  }

  Future<void> _add(Playlist playlist) async {
    if (_busy) return;
    setState(() => _busy = true);
    final added = await widget.controller.addTrack(playlist.id, widget.track);
    if (!mounted) return;
    Navigator.of(context)
        .pop(PlaylistAddOutcome(playlistName: playlist.name, added: added > 0));
  }

  Future<void> _createAndAdd() async {
    if (_busy) return;
    final name = _name.text.trim();
    if (name.isEmpty) return;
    setState(() => _busy = true);
    final playlist = await widget.controller.create(name);
    if (playlist == null) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final added = await widget.controller.addTrack(playlist.id, widget.track);
    if (!mounted) return;
    Navigator.of(context)
        .pop(PlaylistAddOutcome(playlistName: playlist.name, added: added > 0));
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
          decoration: _dialogDecoration(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      tr('Add to playlist', 'Zu Wiedergabeliste hinzufügen'),
                      style: AppText.title,
                    ),
                  ),
                  const SizedBox(width: 10),
                  AppIconButton(
                    icon: Icons.close_rounded,
                    tooltip: tr('Close dialog', 'Dialog schließen'),
                    size: 34,
                    iconSize: 19,
                    background: AppColors.surface,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                trf(
                  '“{title}” · {artist}',
                  '„{title}“ · {artist}',
                  <String, Object?>{
                    'title': widget.track.title,
                    'artist': widget.track.artist,
                  },
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.small,
              ),
              const SizedBox(height: 16),
              Flexible(
                child: ListenableBuilder(
                  listenable: widget.controller,
                  builder: (context, _) {
                    final playlists = widget.controller.playlists;
                    if (playlists.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Text(
                          tr(
                            'No playlists yet. Create the first one below.',
                            'Noch keine Wiedergabeliste. Lege unten die erste an.',
                          ),
                          style: AppText.small,
                        ),
                      );
                    }
                    return ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 270),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: playlists.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final playlist = playlists[index];
                          final count = playlist.tracks.length;
                          return Material(
                            color: AppColors.surface.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(12),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: _busy ? null : () => _add(playlist),
                              hoverColor: AppColors.surfaceHigh,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: <Widget>[
                                    Icon(
                                      Icons.queue_music_rounded,
                                      size: 19,
                                      color: AppColors.accent,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        playlist.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppText.bodyStrong,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      trPlural(
                                        count,
                                        '{count} track',
                                        '{count} tracks',
                                        '{count} Titel',
                                        '{count} Titel',
                                        <String, Object?>{'count': count},
                                      ),
                                      style: AppText.small.copyWith(
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              if (_creating) ...<Widget>[
                TextField(
                  controller: _name,
                  focusNode: _nameFocus,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _createAndAdd(),
                  style: const TextStyle(
                    fontFamily: AppText.family,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text,
                  ),
                  cursorColor: AppColors.accent,
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.surface,
                    hintText: tr('Playlist name', 'Name der Wiedergabeliste'),
                    hintStyle: AppText.small.copyWith(color: AppColors.faint),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: AppColors.lineSoft),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: AppColors.accent.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    TextLink(
                      label: tr('Cancel', 'Abbrechen'),
                      onTap: () => setState(() => _creating = false),
                    ),
                    const Spacer(),
                    PillButton(
                      label: tr('Create', 'Anlegen'),
                      icon: Icons.check_rounded,
                      dense: true,
                      onPressed: _busy || _name.text.trim().isEmpty
                          ? null
                          : _createAndAdd,
                    ),
                  ],
                ),
              ] else
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _startCreating,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(tr('New playlist…', 'Neue Wiedergabeliste…')),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 40),
                      foregroundColor: AppColors.text,
                      backgroundColor: AppColors.surface,
                      side: BorderSide(color: AppColors.line),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({
    required this.title,
    required this.confirmLabel,
    required this.initial,
  });

  final String title;
  final String confirmLabel;
  final String initial;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.initial)
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: widget.initial.length,
        );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _name.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
          decoration: _dialogDecoration(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(child: Text(widget.title, style: AppText.title)),
                  const SizedBox(width: 10),
                  AppIconButton(
                    icon: Icons.close_rounded,
                    tooltip: tr('Close dialog', 'Dialog schließen'),
                    size: 34,
                    iconSize: 19,
                    background: AppColors.surface,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _name,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
                style: const TextStyle(
                  fontFamily: AppText.family,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text,
                ),
                cursorColor: AppColors.accent,
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: AppColors.surface,
                  hintText: tr('Playlist name', 'Name der Wiedergabeliste'),
                  hintStyle: AppText.small.copyWith(color: AppColors.faint),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.lineSoft),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: AppColors.accent.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  TextLink(
                    label: tr('Cancel', 'Abbrechen'),
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  PillButton(
                    label: widget.confirmLabel,
                    icon: Icons.check_rounded,
                    dense: true,
                    onPressed: _name.text.trim().isEmpty ? null : _submit,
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
