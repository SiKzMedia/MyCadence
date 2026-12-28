import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../services/android_media.dart';
import '../state/library_controller.dart';

/// Opens the native folder picker and adds the chosen folder to the library.
/// Returns a message when the folder could not be added, otherwise `null`.
///
/// On Android the system folder picker only hands out `content://` addresses
/// that the scanner cannot read. There Rille asks for audio access and adds
/// the music folders from Android's media database instead.
Future<String?> pickFolderAndAdd(BuildContext context) async {
  final library = context.read<LibraryController>();
  if (Platform.isAndroid) return _addAndroidFolders(library);
  final initial = library.folders.isNotEmpty ? library.folders.first : null;
  try {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: 'Musikordner auswählen',
      initialDirectory: initial,
    );
    if (uri == null) return null;
    final path = uri.scheme == 'file'
        ? uri.toFilePath(windows: Platform.isWindows)
        : uri.path;
    if (path.trim().isEmpty) return null;
    final result = await library.addFolder(path);
    return result.message;
  } catch (_) {
    return 'Der Ordner konnte nicht geöffnet werden.';
  }
}

Future<String?> _addAndroidFolders(LibraryController library) async {
  final media = AndroidMedia();
  if (!await media.ensureAccess()) {
    return 'Rille braucht Zugriff auf deine Audiodateien. Erlaube ihn in den Android-Einstellungen.';
  }
  final folders = await media.musicFolders();
  if (folders.isEmpty) {
    return 'Keine Musik gefunden. Kopiere Musik auf dein Gerät, zum Beispiel in den Ordner Music.';
  }
  for (final folder in folders) {
    await library.addFolder(folder);
  }
  return null;
}
