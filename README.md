# MyCadence

MyCadence is a calm, offline music player for Windows and Android. Local library, YouTube and Spotify in one place. No account needed.

**Version 1.0.0 (BETA)** · Formerly Rille.

## Features

| Feature | What it does |
| --- | --- |
| **Library** | MP3, FLAC, M4A, WAV, OGG, OPUS, AAC, AIF, APE and WMA. Covers, search, favorites, playlists and M3U. |
| **Playback** | Gapless playback, 10-band equalizer, volume leveling, pitch and BPM, synced lyrics and a sleep timer. |
| **Design** | Minimal or Classic layout, 6 accent colors, 4 backgrounds, accent glow, cover shape, text size, list spacing, animation speed and music pulse. |
| **Album covers** | Uses cover images from your folders, draws a placeholder when none exists, and finds missing covers through iTunes and Deezer. |
| **YouTube and Spotify** | Search and play YouTube. Browse and control Spotify playback. |
| **Windows** | Tray icon, mini player, media keys, drag and drop and shortcuts. |
| **Android** | Background playback with notification and lock-screen controls. |
| **Sync** | Favorites, playlists, history and play counts across Windows and Android. |
| **Languages** | English, German, Czech, Spanish, Italian and French. |
| **Offline use** | Most of the app works without internet. Only YouTube, Spotify and online cover search need a connection. |

## Screenshots

| Windows | Android |
| :---: | :---: |
| <img src="docs/screenshots/windows-start.png" width="420" alt="Windows home"> | <img src="docs/screenshots/android-start.png" width="200" alt="Android home"> |
| <img src="docs/screenshots/windows-now-playing.png" width="420" alt="Windows now playing"> | <img src="docs/screenshots/android-discover.png" width="200" alt="Android discover"> |

Windows screenshots show the earlier app name Rille.

## Download

Get the latest files from [Releases](https://github.com/SiKzMedia/MyCadence/releases/latest): the Windows setup, the Windows ZIP or the Android APK.

The Windows setup installs for the current user without administrator rights. It adds a Start Menu entry, an optional desktop shortcut and an uninstaller. Settings, playlists and music folders stay in `%APPDATA%\de.mycadence\MyCadence` and remain after uninstall. Windows may show a SmartScreen warning because the setup is not code-signed.

The ZIP file contains the complete app folder. Unpack it and start `mycadence.exe`.


The Android APK is signed with a debug key and is for trying the app, not for the Play Store. Allow "Install unknown apps" for your file manager, then open the APK.

## Build from source

Requirements: Flutter 3.50 or newer (Dart 3.14) and, on Windows, Visual Studio with the desktop C++ tools and the Windows 10/11 SDK. For Android, install JDK 17 and the Android SDK and set `JAVA_HOME`.

```powershell
flutter pub get
flutter build windows --release
flutter build apk --release
```

The Windows app is in `build\windows\x64\runner\Release\mycadence.exe`. The complete `Release` folder belongs to it. The Android APK is in `build\app\outputs\flutter-apk\app-release.apk`.

To build the Windows setup, install [Inno Setup 6](https://jrsoftware.org/isdl.php) and run:

```powershell
powershell -ExecutionPolicy Bypass -File tool\build_installer.ps1
```

Run `flutter analyze` and `flutter test` for the checks.

More details on the features, architecture and tests are in [DEVELOPMENT.md](DEVELOPMENT.md).

## Feedback

Found a bug or have an idea? Open an [issue](https://github.com/SiKzMedia/MyCadence/issues).

## Checksums (SHA-256)

| File | SHA-256 |
| --- | --- |
| `MyCadence-1.0.0-windows-x64-setup.exe` | `91ceb16f91b0123f24ba2d312ad77cd0c7331ee02bacf5ff5792f13889c1812e` |
| `MyCadence-1.0.0-windows-x64.zip` | `17e3d7636e6fcdb7d123118898196a805b27c117bba7b484a7939d5311dcfe67` |
| `MyCadence-1.0.0-android.apk` | `8f1cbbf125f81794f52e2e3040f64449be9f4c07465ad2e530413fd500e3b45c` |
