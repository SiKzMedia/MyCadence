import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/l10n.dart';
import '../services/android_media.dart';
import '../state/library_controller.dart';
import 'folder_actions.dart';
import 'widgets/controls.dart';

/// Opens the folder management dialog.
Future<void> showFolderDialog(BuildContext context) {
  return showMotionDialog<void>(
    context,
    barrierLabel: tr('Close music folders', 'Musikordner schließen'),
    builder: (_) => const FolderDialog(),
  );
}

class FolderDialog extends StatefulWidget {
  const FolderDialog({super.key});

  @override
  State<FolderDialog> createState() => _FolderDialogState();
}

class _FolderDialogState extends State<FolderDialog> {
  String? _message;
  bool _picking = false;

  Future<void> _addFolder() async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _message = null;
    });
    final result = await pickFolderAndAdd(context);
    if (!mounted) return;
    setState(() {
      _picking = false;
      _message = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final working = library.isScanning;
    final folders = library.folders;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: SingleChildScrollView(
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppColors.panelTop,
              borderRadius: BorderRadius.circular(AppLook.panelRadius),
              border: AppLook.minimal
                  ? null
                  : Border.all(color: AppColors.line),
              boxShadow: AppLook.minimal
                  ? null
                  : <BoxShadow>[
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.55),
                        blurRadius: 60,
                        offset: const Offset(0, 24),
                      ),
                    ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(26, 24, 26, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              tr('Music folders', 'Musikordner'),
                              style: AppText.title,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              tr(
                                'MyCadence only reads from your device. Your files stay unchanged.',
                                'MyCadence liest nur von deinem Gerät. Deine Dateien bleiben unverändert.',
                              ),
                              style: AppText.small,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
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
                  const SizedBox(height: 20),
                  if (folders.isEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 22,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(AppLook.cardRadius),
                        border: Border.all(color: AppColors.lineSoft),
                      ),
                      child: Row(
                        children: <Widget>[
                          const Icon(
                            Icons.folder_off_outlined,
                            size: 22,
                            color: AppColors.faint,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              tr(
                                'No music folders added yet.',
                                'Noch keine Musikordner eingebunden.',
                              ),
                              style: AppText.small,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 310),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: folders.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final folder = folders[index];
                          final count = library.folderTrackCount(folder);
                          return Container(
                            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                            decoration: BoxDecoration(
                              color: AppColors.surface.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(
                                AppLook.cardRadius,
                              ),
                              border: Border.all(color: AppColors.lineSoft),
                            ),
                            child: Row(
                              children: <Widget>[
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: AppColors.accent.withValues(
                                      alpha: 0.09,
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.folder_rounded,
                                    size: 19,
                                    color: AppColors.accent,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        library.folderDisplayName(folder),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppText.bodyStrong,
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        trPlural(
                                          count,
                                          '{count} track · {folder}',
                                          '{count} tracks · {folder}',
                                          '{count} Titel · {folder}',
                                          '{count} Titel · {folder}',
                                          <String, Object?>{
                                            'count': formatCount(count),
                                            'folder': folder,
                                          },
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppText.small.copyWith(
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                AppIconButton(
                                  icon: Icons.delete_outline_rounded,
                                  tooltip: tr(
                                    'Remove folder',
                                    'Ordner entfernen',
                                  ),
                                  size: 34,
                                  iconSize: 19,
                                  color: AppColors.muted,
                                  onPressed: working
                                      ? null
                                      : () => unawaited(
                                          library.removeFolder(folder),
                                        ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  if (_message != null) ...<Widget>[
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: AppColors.danger,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _message!,
                            style: AppText.small.copyWith(
                              color: AppColors.danger,
                            ),
                          ),
                        ),
                        if (isAndroidAudioAccessMessage(_message!))
                          TextLink(
                            label: tr('Open settings', 'Einstellungen öffnen'),
                            onTap: () =>
                                unawaited(AndroidMedia().openAppSettings()),
                          ),
                      ],
                    ),
                  ],
                  if (working) ...<Widget>[
                    const SizedBox(height: 14),
                    Row(
                      children: <Widget>[
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.accent,
                          ),
                        ),
                        SizedBox(width: 9),
                        Text(
                          tr(
                            'Reading library…',
                            'Bibliothek wird eingelesen …',
                          ),
                          style: AppText.small,
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      OutlinedButton.icon(
                        onPressed: _picking ? null : _addFolder,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(tr('Add folder', 'Ordner hinzufügen')),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          TextLink(
                            label: tr('Rescan', 'Neu einlesen'),
                            onTap: () {
                              if (!working) unawaited(library.rescan());
                            },
                          ),
                          const SizedBox(width: 8),
                          PillButton(
                            label: tr('Done', 'Fertig'),
                            icon: Icons.check_rounded,
                            dense: true,
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
