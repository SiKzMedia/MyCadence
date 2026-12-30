import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/app_theme.dart';
import '../core/l10n.dart';
import '../services/android_media.dart';
import 'widgets/controls.dart';

/// One subfolder shown in the Android folder browser.
class FolderEntry {
  const FolderEntry({required this.name, required this.path});

  final String name;
  final String path;
}

/// Lists the subfolders of [path], sorted by name.
typedef FolderLister = Future<List<FolderEntry>> Function(String path);

/// Lists the folders directly inside [path] using the file system. Hidden
/// folders and files are skipped; unreadable folders throw and are reported
/// by the browser.
Future<List<FolderEntry>> listDeviceSubfolders(String path) async {
  final entries = <FolderEntry>[];
  await for (final entity in Directory(path).list(followLinks: false)) {
    if (entity is! Directory) continue;
    final name = p.posix.basename(entity.path);
    if (name.isEmpty || name.startsWith('.')) continue;
    entries.add(FolderEntry(name: name, path: entity.path));
  }
  entries.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return entries;
}

/// Opens the in-app folder browser for Android. It lists the folders of the
/// internal storage and SD cards, so any folder there can be picked, also
/// folders Android's system picker hides or blocks (for example Download).
Future<String?> showAndroidFolderBrowser(
  BuildContext context, {
  required List<String> roots,
  String? initial,
  FolderLister? lister,
}) {
  return showMotionDialog<String>(
    context,
    barrierLabel: tr('Close folder selection', 'Ordnerauswahl schließen'),
    builder: (_) => AndroidFolderBrowserDialog(
      roots: roots,
      initial: initial,
      lister: lister,
    ),
  );
}

class AndroidFolderBrowserDialog extends StatefulWidget {
  const AndroidFolderBrowserDialog({
    super.key,
    required this.roots,
    this.initial,
    this.lister,
  });

  final List<String> roots;
  final String? initial;
  final FolderLister? lister;

  @override
  State<AndroidFolderBrowserDialog> createState() =>
      _AndroidFolderBrowserDialogState();
}

class _AndroidFolderBrowserDialogState
    extends State<AndroidFolderBrowserDialog> {
  late String _current;
  List<FolderEntry> _entries = const <FolderEntry>[];
  bool _loading = true;
  bool _failed = false;
  int _token = 0;

  FolderLister get _lister => widget.lister ?? listDeviceSubfolders;

  @override
  void initState() {
    super.initState();
    _current = _initialFolder();
    if (_current.isNotEmpty) unawaited(_load(_current));
  }

  String _initialFolder() {
    final initial = widget.initial;
    if (initial != null) {
      for (final root in widget.roots) {
        if (initial == root || initial.startsWith('$root/')) return initial;
      }
    }
    return widget.roots.isEmpty ? '' : widget.roots.first;
  }

  bool get _atRoot => widget.roots.contains(_current);

  String? get _rootOfCurrent {
    for (final root in widget.roots) {
      if (_current == root || _current.startsWith('$root/')) return root;
    }
    return null;
  }

  Future<void> _load(String path) async {
    final token = ++_token;
    setState(() {
      _loading = true;
      _failed = false;
      _entries = const <FolderEntry>[];
    });
    try {
      final entries = await _lister(path);
      if (!mounted || token != _token) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || token != _token) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  void _open(String path) {
    if (path == _current || path.isEmpty) return;
    setState(() => _current = path);
    unawaited(_load(path));
  }

  void _goUp() {
    if (_atRoot) return;
    final parent = p.posix.dirname(_current);
    if (parent == _current || parent.isEmpty || parent == '.') return;
    _open(parent);
  }

  String _rootLabel(String root) {
    if (root == kAndroidInternalStorage) {
      return tr('Internal storage', 'Interner Speicher');
    }
    final name = p.posix.basename(root);
    return trf('SD card · {name}', 'SD-Karte · {name}', <String, Object?>{
      'name': name,
    });
  }

  String _displayPath() {
    final root = _rootOfCurrent;
    if (root == null) return _current;
    final label = _rootLabel(root);
    if (_current == root) return label;
    final relative = _current.substring(root.length + 1);
    return '$label / ${relative.replaceAll('/', ' / ')}';
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final canChoose = !_loading && !_failed && !_atRoot && _current.isNotEmpty;
    void close() => Navigator.of(context).pop();

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 460,
          maxHeight: screen.height * 0.82,
        ),
        child: Container(
          key: const ValueKey<String>('android-folder-browser'),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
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
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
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
                            tr('Choose music folder', 'Musikordner wählen'),
                            style: AppText.title,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            tr(
                              'Open a folder inside the storage, for example Music or Download, then tap “Use this folder”.',
                              'Öffne einen Ordner im Speicher, zum Beispiel Music oder Download, und tippe auf „Diesen Ordner wählen“.',
                            ),
                            style: AppText.small,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    AppIconButton(
                      icon: Icons.close_rounded,
                      tooltip: tr(
                        'Close folder selection',
                        'Ordnerauswahl schließen',
                      ),
                      size: 34,
                      iconSize: 19,
                      background: AppColors.surface,
                      onPressed: close,
                    ),
                  ],
                ),
                if (widget.roots.length > 1) ...<Widget>[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final root in widget.roots)
                        FilterPill(
                          key: ValueKey<String>('android-folder-root-$root'),
                          label: _rootLabel(root),
                          selected: _rootOfCurrent == root,
                          onTap: () => _open(root),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
                  decoration: BoxDecoration(
                    color: AppColors.surface.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(AppLook.cardRadius),
                    border: Border.all(color: AppColors.lineSoft),
                  ),
                  child: Row(
                    children: <Widget>[
                      AppIconButton(
                        key: const ValueKey<String>('android-folder-up'),
                        icon: Icons.arrow_upward_rounded,
                        tooltip: tr('Up one folder', 'Eine Ebene höher'),
                        size: 34,
                        iconSize: 18,
                        background: Colors.transparent,
                        onPressed: _atRoot ? null : _goUp,
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.folder_open_rounded,
                        size: 17,
                        color: AppColors.accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _displayPath(),
                          key: const ValueKey<String>('android-folder-path'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.bodyStrong.copyWith(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Flexible(child: _buildList()),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    PillButton(
                      label: tr('Cancel', 'Abbrechen'),
                      icon: Icons.close_rounded,
                      primary: false,
                      dense: true,
                      onPressed: close,
                    ),
                    PillButton(
                      key: const ValueKey<String>('android-folder-choose'),
                      label: tr('Use this folder', 'Diesen Ordner wählen'),
                      icon: Icons.check_rounded,
                      dense: true,
                      onPressed: canChoose
                          ? () => Navigator.of(context).pop(_current)
                          : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildList() {
    if (_loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: AppColors.accent,
            ),
          ),
        ),
      );
    }
    if (_failed) {
      return _message(
        Icons.lock_outline_rounded,
        tr(
          'This folder cannot be read. Choose another one.',
          'Dieser Ordner kann nicht gelesen werden. Wähle einen anderen.',
        ),
      );
    }
    if (_entries.isEmpty) {
      return _message(
        Icons.folder_off_outlined,
        tr('No subfolders here.', 'Keine Unterordner vorhanden.'),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      itemCount: _entries.length,
      separatorBuilder: (_, _) => const SizedBox(height: 4),
      itemBuilder: (context, index) {
        final entry = _entries[index];
        return Material(
          color: AppColors.surface.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(AppLook.cardRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey<String>('android-folder-entry-${entry.name}'),
            onTap: () => _open(entry.path),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: <Widget>[
                  Icon(Icons.folder_rounded, size: 19, color: AppColors.accent),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong.copyWith(fontSize: 13.5),
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: AppColors.faint,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _message(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 22),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(icon, size: 19, color: AppColors.faint),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              text,
              style: AppText.small.copyWith(color: AppColors.muted),
            ),
          ),
        ],
      ),
    );
  }
}
