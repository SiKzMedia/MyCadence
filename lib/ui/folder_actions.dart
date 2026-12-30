import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../services/android_media.dart';
import '../state/library_controller.dart';

/// Opens the native folder picker and adds the chosen folder to the library.
/// Returns a message when the folder could not be added, otherwise `null`.
///
/// On Android the system picker hands out `content://` addresses. MyCadence turns
/// the picked folder into a normal path there and reads the music with the
/// audio permission the user granted.
Future<String?> pickFolderAndAdd(BuildContext context) async {
  final library = context.read<LibraryController>();
  if (Platform.isAndroid) return addAndroidFolder(library);
  final initial = library.folders.isNotEmpty ? library.folders.first : null;
  try {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: tr('Select music folder', 'Musikordner auswählen'),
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
    return tr(
      'The folder could not be opened.',
      'Der Ordner konnte nicht geöffnet werden.',
    );
  }
}

/// Asks for audio access, lets the user pick a folder in Android's system
/// folder picker and adds it to the library. Returns a message when the
/// folder could not be added, otherwise `null`.
Future<String?> addAndroidFolder(
  LibraryController library, {
  AndroidMedia? media,
}) async {
  final android = media ?? AndroidMedia();
  if (!await android.ensureAccess()) {
    return tr(
      'MyCadence needs access to your audio files. Allow it in the Android settings.',
      'MyCadence braucht Zugriff auf deine Audiodateien. Erlaube ihn in den Android-Einstellungen.',
    );
  }
  final pick = await android.pickFolder();
  switch (pick.status) {
    case AndroidFolderPickStatus.cancelled:
      return null;
    case AndroidFolderPickStatus.unsupported:
      return tr(
        'MyCadence can only read folders in the internal storage or on the SD card. Pick a folder there.',
        'MyCadence kann nur Ordner im internen Speicher oder auf der SD-Karte lesen. Wähle dort einen Ordner.',
      );
    case AndroidFolderPickStatus.root:
      return tr(
        'Pick a folder inside the storage, for example Music or Download.',
        'Wähle einen Ordner im Speicher, zum Beispiel Music oder Download.',
      );
    case AndroidFolderPickStatus.failed:
      return tr(
        'The folder could not be opened.',
        'Der Ordner konnte nicht geöffnet werden.',
      );
    case AndroidFolderPickStatus.picked:
      final path = pick.path;
      if (path == null || path.trim().isEmpty) return null;
      final result = await library.addFolder(path);
      if (result == AddFolderResult.added &&
          library.folderTrackCount(path) == 0) {
        // A folder without visible music is not kept, so the user can pick
        // another folder without leftovers in the folder list.
        await library.removeFolder(path);
        return tr(
          'No music files were found in this folder.',
          'In diesem Ordner wurden keine Musikdateien gefunden.',
        );
      }
      return result.message;
  }
}
