import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../services/android_media.dart';
import '../state/library_controller.dart';
import 'android_folder_browser.dart';

String _androidAccessMessage() => tr(
  'MyCadence needs access to your audio files. Allow it in the Android settings.',
  'MyCadence braucht Zugriff auf deine Audiodateien. Erlaube ihn in den Android-Einstellungen.',
);

/// True when [message] is the notice that Android audio access is missing, so
/// the user can be offered the app settings to allow it again.
bool isAndroidAudioAccessMessage(String message) =>
    message == _androidAccessMessage();

/// Opens the folder picker and adds the chosen folder to the library.
/// Returns a message when the folder could not be added, otherwise `null`.
///
/// On Android the in-app folder browser lists the internal storage and SD
/// cards and hands out a normal folder path; the music is read with the
/// audio permission the user granted. If no storage is found, the system
/// folder picker is tried instead.
Future<String?> pickFolderAndAdd(BuildContext context) async {
  final library = context.read<LibraryController>();
  if (Platform.isAndroid) {
    final android = AndroidMedia();
    return addAndroidFolder(
      library,
      media: android,
      pick: () => _browseAndroidFolder(context, library, android),
    );
  }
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

/// Opens the Android folder browser and turns the picked folder into an
/// [AndroidFolderPick]. Starts in the first library folder when there is one.
Future<AndroidFolderPick> _browseAndroidFolder(
  BuildContext context,
  LibraryController library,
  AndroidMedia android,
) async {
  final known = <String>[...library.folders];
  try {
    known.addAll(await android.musicFolders());
  } catch (_) {
    // The media library only helps to find SD cards; browsing works without it.
  }
  final roots = await AndroidMedia.storageRoots(known);
  if (roots.isEmpty) return android.pickFolder();
  var initial = roots.first;
  for (final folder in library.folders) {
    if (roots.any((root) => folder == root || folder.startsWith('$root/'))) {
      initial = folder;
      break;
    }
  }
  if (!context.mounted) {
    return const AndroidFolderPick(AndroidFolderPickStatus.cancelled);
  }
  final path = await showAndroidFolderBrowser(
    context,
    roots: roots,
    initial: initial,
  );
  if (path == null || path.trim().isEmpty) {
    return const AndroidFolderPick(AndroidFolderPickStatus.cancelled);
  }
  return AndroidFolderPick(AndroidFolderPickStatus.picked, path: path);
}

/// Asks for audio access, lets the user pick a folder on Android and adds it
/// to the library. Returns a message when the folder could not be added,
/// otherwise `null`. Without [pick] the system folder picker is used.
Future<String?> addAndroidFolder(
  LibraryController library, {
  AndroidMedia? media,
  Future<AndroidFolderPick> Function()? pick,
}) async {
  final android = media ?? AndroidMedia();
  if (!await android.ensureAccess()) {
    return _androidAccessMessage();
  }
  AndroidFolderPick selected;
  try {
    selected = await (pick != null ? pick() : android.pickFolder());
  } catch (_) {
    return tr(
      'The folder could not be opened.',
      'Der Ordner konnte nicht geöffnet werden.',
    );
  }
  switch (selected.status) {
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
      final path = selected.path;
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
