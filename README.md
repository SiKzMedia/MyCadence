# MyCadence – Music player for Windows and Android

MyCadence is a Offline Musicplayer for Windows and Android with Focus on Customization and Native Youtube Music & Spotify Support

**MyCadence was called Rille before.** On Windows, the first start takes over your data from the old app automatically, and backups and sync files from Rille builds still work. On Android, MyCadence installs as a new app next to Rille and starts with empty app data. Details are in the note **Changed name from Rille** under Features.


## Screenshots

**Windows**

| Home | Now playing | Album |
| --- | --- | --- |
| ![Windows home screen with quick access and albums (captured before the rename, shows Rille)](docs/screenshots/windows-start.png) | ![Windows now playing with cover, progress and controls (captured before the rename, shows Rille)](docs/screenshots/windows-now-playing.png) | ![Windows album page with track list (captured before the rename, shows Rille)](docs/screenshots/windows-album.png) |

**Android**

| Home | Now playing | Discover |
| --- | --- | --- |
| ![MyCadence on Android: home screen in the phone layout](docs/screenshots/android-start.png) | ![MyCadence on Android: now playing](docs/screenshots/android-now-playing.png) | ![MyCadence on Android: discover with most played](docs/screenshots/android-discover.png) |

The screenshots show the app with a demo library. They were taken before the rename, so the three Windows captures still show the earlier name Rille in the window title and sidebar. The Android screenshots show the phone layout, rendered from the app without the Android status bar; the Android build has not run on a real device yet.

## Download

Ready-made builds are available under [Releases](https://github.com/rjartz2015/rille/releases/latest), so you do not need to build MyCadence yourself:

- **Windows (64-bit):** download `MyCadence-<version>-windows-x64.zip`, unpack it and start `mycadence.exe`. The whole unpacked folder belongs to the app.
- **Android:** download `MyCadence-<version>-android.apk` and install it on your phone (see [Android (APK)](#android-apk)).

## Run

After building it yourself, the app is in:

```
build\windows\x64\runner\Release\mycadence.exe
```

Double-click `mycadence.exe` to start it. The complete `Release` folder belongs to it (`mycadence.exe`, `flutter_windows.dll`, `libmpv-2.dll`, `mk_audio_plugin.dll`, `url_launcher_windows_plugin.dll`, `data/`) so playback works.

On first start, MyCadence adds `%USERPROFILE%\Music` automatically when audio files are in it. Add more folders via **Add folder**. Removed folders are not added automatically again. MyCadence runs only once: a second start brings the open window to the front. The window remembers its size, position and maximized state across restarts.

## Android (APK)

The Android build is available as a ready-made, universal APK at:

```
build/app/outputs/flutter-apk/app-release.apk
```

The APK is signed with the debug key and is meant for sideloading and trying it out, not for the Play Store. On the phone: transfer the file, allow "Install unknown apps" for the file manager, open the APK. On first start, MyCadence asks for access to audio files and adds the music folders it finds automatically (through the Android media library: all folders with tracks that Android recognizes as music, without app folders). **Add folder** opens an in-app folder browser that lists the internal storage and the SD card, so you can pick any folder there, for example Music or Download. Android's own folder picker hides or blocks several folders, so MyCadence browses the storage itself. If audio access was denied for good, the notice offers **Open settings** to allow it again. If a folder has no music, MyCadence says so and does not keep it. After new files, use **Rescan**; when MyCadence returns from the background, it picks up new files in its folders by itself, and folders you removed stay removed. On Android 13 and newer, MyCadence also asks for access to images so folder covers such as `cover.jpg` can be read (music works without it).

What works on Android: library, playback through libmpv (with gapless playback, equalizer, ReplayGain, pitch, BPM and reverb effects, sleep timer), queue, favorites, history, playlists including M3U, online covers, settings, backup and media controls in the notification bar. Below 700 logical pixels of width and on phones held in landscape (height under 540 pixels), the interface switches to a phone layout: the sidebar becomes a drawer behind the menu icon, the top bar is narrow, and the back button walks through the app history.

What does not work on Android: drag & drop, Windows media controls and keyboard shortcuts, and lyrics from `.lrc`/`.txt` files next to the track (Android hides these files from apps; lyrics stored in the audio tags and online lyrics work). The Spotify page opens the login in the browser and controls another Spotify device like on the PC; the player bar at the bottom also shows and controls the Spotify playback. When local tracks play, MyCadence shows a notification in the status bar with cover, title, artist and Previous, Play/Pause and Next buttons. It stays active while MyCadence runs in the background (foreground service), and the lock screen and quick settings use the same media session. The media session shows progress and duration and can be scrubbed on the lock screen. For local tracks, MyCadence follows the audio rules of Android: calls and other interruptions pause playback and resume it afterwards, navigation prompts duck it, and MyCadence pauses when headphones or a Bluetooth speaker disconnect. On Android 13 and newer, MyCadence asks for notification permission the first time a track plays. YouTube tracks play on Android through an embedded YouTube player (the official IFrame player in an invisible WebView, without yt-dlp). That needs internet, not every video allows embedding, and the equalizer only affects local tracks. Favorites, playlists, history and play counts sync with Windows through a shared folder; lyrics stored in the audio tags, Discover, Spotify lists and Last.fm work like on the PC.

## Features

- **Library**: reads the folders recursively, groups tracks into albums (by album tag and album artist), recognizes single tracks without an album tag and shows artists with albums and tracks. MyCadence watches the added folders: new, changed and deleted files appear by themselves after a short time. Unchanged files are reused on the next scan, and MyCadence cleans up orphaned cover files.
- **Metadata**: title, artist, album, year, track number, genre, duration and embedded covers. When tags are missing, the file name helps; when a cover is missing, MyCadence first looks for a cover image in the music folder (names like `cover`, `folder`, `front`, the album name or the file name count, JPEG before other formats) and otherwise draws a deterministic placeholder cover.
- **File types**: MP3, FLAC, M4A, WAV, OGG, OPUS, AAC, AIF/AIFF/AIFC, APE and WMA. Metadata comes from `audio_metadata_reader`, playback runs through libmpv.
- **Playback**: play, pause, next/previous, dragging in the progress bar, volume and mute through `media_kit` (libmpv). When a local track follows, MyCadence appends it to the engine directly so albums play without gaps (gapless playback); YouTube tracks and "repeat one track" work as usual. In the settings you can turn on **Volume leveling** (ReplayGain): tracks with ReplayGain tags sound equally loud, tracks without tags stay unchanged. In the player bar, the button with the sliders icon opens the **Pitch & BPM** panel: pitch from -12 to +12 semitones, tempo (BPM) from 0.50× to 1.50× and reverb, plus the presets **Slowed & reverb** and **Nightcore**. Changes apply live; the panel can be moved freely with the mouse by its header and closes with a click next to it. Pitch, BPM and reverb are kept only for the current session and reset on restart; Spotify playback is not affected. On Android they apply to local tracks only, because YouTube tracks play in the embedded web player.
- **Queue**: shuffle, repeat (off, all, one), order as a side panel, tap a track to jump. In the "Up next" area, tracks can be reordered by dragging the handle, removed with the X and played directly by tapping. Use the plus icon in track lists, in "Recently played" and on YouTube results to add songs: every single added track moves to the top and plays next. If a track is already waiting in the queue, it moves to the top instead of appearing twice. When nothing is loaded yet, the music stays silent: the last added track sits on top and starts with the first click on Play. If "Repeat one track" was on, adding switches to "no repeat" so the new track actually plays; the confirmation says so.
- **Fault tolerance**: when a track cannot be opened or playback stops, MyCadence skips it after a short time and continues with the next one. On YouTube, MyCadence first tries a fresh audio URL once. If the whole queue fails, MyCadence stops and reports the error.
- **Playlists**: via "Playlists" in the sidebar you create your own lists, rename and delete them, and add tracks through the list icon in track lists. Inside a list, tracks can be reordered by dragging, removed and played; missing local tracks stay marked, YouTube tracks stay in the list. M3U files (`.m3u`, `.m3u8`) can be imported and exported in the app; tracks are found in the library by their path.
- **Sleep timer**: in "Now playing" you stop playback after 15, 30, 45 or 60 minutes or after the current track. A notice confirms the end; the timer applies only to the current session.
- **Equalizer**: ten bands from 31 Hz to 16 kHz, ±12 dB each, with sound profiles (Neutral, Bass, Treble, V-shape, Vocals, Warm) and a custom setting. It affects local tracks and YouTube instantly, stays saved and limits peaks on boosts automatically so nothing clips.
- **Views**: Home with quick access and albums, Albums, Artists, Tracks (sortable, with a favorites filter), Discover, Favorites, Playlists, YouTube, Spotify, search across tracks, albums, artists, genre and year, album, artist and playlist details, the full-window **Now playing** view for local music, YouTube and Spotify.
- **Continue after a restart**: MyCadence remembers the queue, order, current track and position. After a start, everything is ready and paused; one click on Play continues where it left off. Missing files are skipped.
- **Recently played**: the sidebar shows the recently played tracks (stored locally, including YouTube tracks). A click plays the track again; the icon next to it clears the history. Tracks that no longer exist are hidden.
- **Collapsible sidebar**: the arrow at the top of the sidebar turns it into a narrow icon bar; the state stays saved.
- **Discover**: page in the sidebar with smart views from your library: Recently added, Most played (with play counts), Never played, and filters by genre and year. Every view can be played, played shuffled or saved as a normal playlist. The counts stay local and are merged during sync between devices.
- **Lyrics**: in "Now playing", **Lyrics** opens the text for the current track. MyCadence first looks for a matching `.lrc` file next to the audio file (then `.txt`), then for the lyrics tag of the file. Timestamped LRC lines scroll along: the current line is highlighted and moves to the center by itself.
- **Windows ↔ Android sync**: in Settings → Sync you choose the same folder on both devices (for example a cloud or Syncthing folder). MyCadence merges both states in the file `mycadence-abgleich.json` instead of replacing one: favorites, playlists (the same lists are combined by their ID, deleted lists stay deleted), history and play counts. Both devices compute the same result, so the file is only rewritten on real changes. Sync runs at start, when returning to the app and a few seconds after every change. Music folders and files stay untouched. Deleted favorites are not enforced by sync, though: a favorite that is still set on the other device comes back. On Android you pick the folder through the system picker; MyCadence keeps access across restarts.
- **Last.fm (optional)**: the Last.fm section was removed from the settings. An account connected in an earlier version keeps working: MyCadence still sends "Now playing" and scrobbles local tracks by the Last.fm rule (at least 30 seconds long, half the length or 4 minutes). When Last.fm or the network is down, tracks wait in a local list and are sent later.
- **Settings** (sliders icon at the top right): language (English, Deutsch), six accent colors (Lime, Mint, Sky blue, Amber, Coral, Lilac), four backgrounds (Forest, Midnight, Graphite, Sand), design (Minimal or Classic), accent glow, text size (Small, Standard, Large), list spacing (Comfortable, Compact), cover shape (rounded, square, round), animations on/off, speed (Calm, Normal, Fast), equalizer and volume leveling (Sound), online covers, YouTube helper, sync (favorites, playlists, history and play counts through a shared folder between Windows and Android) and backup. The **Minimal** design (the default) is flat and very round: wide rounded corners on the sidebar, cards, dialogs, player bar and buttons, muted colours that tone the background palette towards grey while the accent colour stays, no shadows, and a flat, calm **Now playing** view. The **Classic** design keeps the opaque dark panels with thinner lines. The settings window can be dragged by its header with the mouse and always stays inside the app window.
- **Online covers**: MyCadence searches missing covers of albums and single tracks automatically through the public iTunes search and, as a fallback, Deezer. A hit with a fitting title and artist is used first. When no catalogue lists the exact song or album, the search picks the most plausible cover from the same artist: the closest song hit (its artwork is the album cover) or the artist's closest album. Covers from other artists, including tribute and karaoke acts, are never used. Found covers are stored as `online_<hash>.jpg` in the app folder. Only when both catalogs explicitly find nothing does MyCadence remember that as a miss; **Search now** in the settings tries again. On network problems the run stops and repeats at the next start, scan or via **Search now**. Can be turned off.
- **YouTube**: its own page in the sidebar. Search uses the public YouTube page (no account, no API key); a pasted link (`youtube.com/watch`, `youtu.be`, Shorts, `music.youtube.com`) loads directly without searching. Results can be played directly in MyCadence or added to the queue, with favorites and history. Like local tracks, a playing video opens the full-window **Now playing** view from the cover in the player bar, with its thumbnail, title, channel, seek bar and controls. On the first play, MyCadence downloads the official audio helper `yt-dlp` from GitHub to `%APPDATA%\de.mycadence\MyCadence\bin` once and keeps it up to date: once a day and after a failed play. The settings show the version and last check date and offer **Update now**. Live streams are not supported. On Android, MyCadence plays YouTube tracks through an embedded YouTube player (the official IFrame player in an invisible WebView); that needs internet, not every video allows embedding, and the equalizer only affects local tracks.
- **Spotify**: its own page in the sidebar (opt-in). Connect your own Spotify account there through the official Web API: you create a free app in the Spotify developer dashboard once, enter the redirect URI `http://127.0.0.1:43827/callback` and paste the client ID into MyCadence. Login runs in the browser via accounts.spotify.com (OAuth 2.0 with PKCE, no client secret); the client ID and login token stay local on the computer. The page shows your profile, playlists, saved tracks ("Favorites") and Spotify search, each with loading more pages. The app stays in development mode; there you must allow the Spotify accounts that may use MyCadence under "User Management". Playback controls the active Spotify app on phone, computer or speaker (play/pause, next/previous, seek, shuffle, repeat, device switch) and shows the current track with progress; your account needs Spotify Premium for that. While Spotify is connected, the player bar at the bottom shows the Spotify track with cover, title, artist, device and progress, and the buttons there control Spotify: play/pause, previous/next, seek, shuffle, repeat and device switch (on the phone layout: play/pause and previous/next, plus a progress line). The cover in the bar opens the full-window **Now playing** view for Spotify, like the one for MyCadence's own playback: big cover, title, artist, album, seek bar, shuffle, previous, play/pause, next, repeat, the device switch and a button to the Spotify page; the now playing card on the Spotify page opens the same view. When nothing is playing there, the view offers to start Spotify on the device. When nothing is playing on Spotify yet, the play button in the bar and on the Spotify page still works: it starts playback on the active device or on the device picked in the device menu, without pressing play in the Spotify app first; the Spotify app only has to be open on a device so it is listed. MyCadence's own playback stops when Spotify starts from the bar. The bar follows whatever starts playing: local playback in MyCadence takes it over, Spotify takes it over while MyCadence is idle, and when Spotify playback ends completely the bar returns to MyCadence if a local track is loaded. A switch on the right of the bar picks either source by hand. MyCadence does not play Spotify tracks itself (the streams are protected). Every track has "Search in MyCadence" to find it in the local library. Every Spotify playlist has **Save as MyCadence playlist**: MyCadence searches the tracks in your local library (title and artist, tolerant of additions like "Remastered"), creates a new MyCadence playlist and says how many tracks are missing. With Spotify Free, playlists, favorites and search work. Since February 2026, Spotify no longer sends a `product` field in development apps; MyCadence therefore does not read the subscription from the profile but lets Spotify decide: if Spotify rejects a playback command with "Premium required", MyCadence shows the Premium notice and blocks further commands until the account is refreshed. Other rejections are explained with their own notice (for example a device switched offline).
- **Backup**: in Settings → Backup you write favorites, history, playlists as well as settings and playback settings to a JSON file and restore them from it. Folders and music files are not part of the backup and stay untouched.
- **Window, drag & drop, Windows media controls** (Windows): MyCadence remembers window size and position (`%APPDATA%\de.mycadence\MyCadence\window.ini`) and runs only once. Drag folders, audio files or M3U lists from Explorer onto the window: folders are added, audio files go to the top of the queue, M3U lists are imported as a playlist; folders outside the library are added on the way. In the Windows media controls (volume popup, media keys), MyCadence appears with title, artist, album, cover and timeline; play/pause, next and previous work directly. MyCadence also has a tray icon in the taskbar (right-click: Show MyCadence, Play/Pause, Next, Previous, Quit; the labels follow the app language) and a mini player: the icon at the top right of the top bar switches to a small window that stays on top with cover, title, controls and progress bar; it sits at the bottom right of the workspace. The full-window icon restores the normal window with its old size and position.
- **Keyboard & screen readers**: album and artist tiles have labels for screen readers, can be focused with Tab and opened with Enter or Space; the focus ring is visible.
- **Offline storage**: settings, last session, history, favorites, playlists, folder list, volume, shuffle, repeat and a library cache are stored locally in `%APPDATA%\de.mycadence\MyCadence`. Music folders are only read. For Spotify, the client ID and login token are added; for Last.fm, API key, secret, session and the waiting list of open scrobbles; all of it stays local. Play counts, sync folder and history are stored there as well. On Android, the same storage is in the app data folder.
- **Changed name from Rille**: on Windows, the first start merges the old data folder `%APPDATA%\de.rille\Rille` into `%APPDATA%\de.mycadence\MyCadence`: files that are missing under the new name (covers, the downloaded YouTube helper, `window.ini`) and stored values that are missing are taken over, and existing new values win, so settings, folders, favorites, playlists, history and the like stay. The window size and position from the old `window.ini` are read once until the new file exists. Stored values move from the old key prefix to the new one. Backups and sync files from Rille builds are still read: a backup with `"app": "Rille"` imports, and a sync folder with `rille-abgleich.json` is merged once and then saved as `mycadence-abgleich.json`. On Android, MyCadence has a new package name (`de.mycadence.mycadence`) and installs as a new app next to Rille with empty app data, because Android does not let one app read the private data of another. To keep your lists and settings on Android, export a backup in the old Rille app under Settings → Backup and import it in MyCadence (Rille backups still import); folders and the sync folder are set up again there.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| `Space` | Play / pause (MyCadence or Spotify, whichever the player bar shows) |
| `Ctrl+K` | Focus search |
| `Esc` | Clear search (in the field) or close "Now playing" |
| `Ctrl+←` / `Ctrl+→` | Previous / next track (MyCadence or Spotify, whichever the player bar shows) |
| `Alt+←` | Back in the app history |
| Media keys | Play / pause, next, previous track (MyCadence's own player) |
| `Tab`, `Enter` / `Space` | Focus and open tiles (albums, artists) |

In text fields (search, YouTube), the global shortcuts do not trigger playback.

## Build it yourself

Requirements: Flutter 3.50 or newer (Dart 3.14), Visual Studio with desktop C++ tools and the Windows 10/11 SDK.

```powershell
flutter pub get
flutter build windows --release
```

The first build downloads libmpv once through the CMake script in `third_party/mk_audio`; an internet connection is needed for that. The finished app then runs fully offline; only online covers, YouTube and Spotify need internet.

For Android, JDK 17 and the Android SDK are added (Platform 37, build tools, NDK; `android/local.properties` points to the SDK, `JAVA_HOME` to the JDK):

```powershell
flutter build apk --release
```

The Android build uses `media_kit_libs_android_video` (libmpv for Android), `url_launcher` and `webview_flutter` (embedded YouTube player). The APK contains libmpv for arm64-v8a, armeabi-v7a and x86_64 and is therefore about 94 MB. Permission and media library go through the channel `mycadence/android` in `MainActivity.kt` instead of another plugin; `permission_handler` would make the Windows build fail at the 260-character path limit.

Notes for development:

- The window starts at 1480×920 logical pixels, adjusted to screen size and DPI scaling. The minimum size is 860×560 logical pixels. At short window heights the sidebar scrolls so nothing is cut off. On close, the runner saves the window position to `%APPDATA%\de.mycadence\MyCadence\window.ini` and restores it on the next start; a mutex (`Local\MyCadence.SingleInstance.v1`) prevents duplicate instances.
- Below 700 logical pixels of width (phone), `lib/ui/shell/app_shell.dart` shows the sidebar as a drawer behind the menu icon in `lib/ui/widgets/top_bar.dart`; the back button runs through the app history. The settings and "Now playing" stack their rows on narrow widths.
- Android media: `lib/services/android_media.dart` gets the permission (system dialog), the music folders from the Android media library and the system folder picker through the channel `mycadence/android` (`android/app/src/main/kotlin/de/mycadence/mycadence/MainActivity.kt`). On first start, `LibraryController` adds the discovered folders. **Add folder** (`lib/ui/folder_actions.dart`) opens the picker (`ACTION_OPEN_DOCUMENT_TREE`); `FolderPickPaths.kt` (JVM unit tests in `android/app/src/test`) turns the picked folder into a normal path for the internal storage, an SD card or the Download folder, and answers `unsupported_folder` for cloud folders and `root_folder` for the top of a storage volume. When MyCadence returns to the foreground, it only rescans the library folders. The manifest sets `requestLegacyExternalStorage` so Android 10 can read music by path; Android 11 and newer ignore it.
- Android media controls: `lib/services/android_media_notification.dart` sends the state of local tracks through the channel `mycadence/media_notification`; `android/app/src/main/kotlin/de/mycadence/mycadence/MediaPlaybackService.kt` shows the notification (MediaStyle with `ic_stat_mycadence`) and keeps playback alive as a foreground service. Buttons, media session and audio focus send commands (`toggle`, `play`, `pause`, `next`, `previous`, `stop`, `seek`, `duck`, `unduck`) back to Dart; `AppShell` runs them on the `PlayerController`. The session reports progress and duration, and `onSeekTo` is passed through. The service requests audio focus, pauses on focus loss (and resumes after short interruptions), ducks on `LOSS_TRANSIENT_CAN_DUCK` and pauses through an `ACTION_AUDIO_BECOMING_NOISY` receiver when headphones disconnect. The service stops when the Flutter engine of the activity ends (app swiped from the recent apps).
- Sync on Android: channel `mycadence/sync` in `MainActivity.kt` (folder picker through `ACTION_OPEN_DOCUMENT_TREE` with persistent permission, reading/writing `mycadence-abgleich.json` through `DocumentsContract`; if only `rille-abgleich.json` from a Rille build exists, it is read once and the next write creates the new file). On Windows, `SyncController` picks a normal path through `file_picker` and falls back to the old file name in the same way.
- Lyrics: `lib/services/lyrics_service.dart` reads `.lrc`/`.txt` next to the file or the embedded lyrics tag in an isolate; `lib/ui/widgets/lyrics_panel.dart` shows them and highlights the active line in timestamped files.
- Last.fm: `lib/services/lastfm_service.dart` (signed 2.0 API, MD5 signature, token and session login, `track.updateNowPlaying`, `track.scrobble` in batches of 50) and `lib/state/lastfm_controller.dart` (threshold, queue, retry after a minute, session end on error 9/26).
- Android YouTube: `lib/state/android_youtube_engine.dart` passes local files to libmpv and YouTube tracks (`mycadence-youtube:<id>`) to `WebViewYoutubePlayer`; `AppShell` embeds the 1×1 WebView in the interface. On Windows, the yt-dlp helper stays.
- Tray icon and mini player are in `windows/runner/flutter_window.cpp` (`Shell_NotifyIcon`, `setMiniMode` on `mycadence/windows`): the mini player sets the window to 470×140 logical pixels at the bottom right of the workspace, keeps it on top (`HWND_TOPMOST`) and restores size, position and maximized state when switching back.
- Media controls (SMTC), drag & drop (`WM_DROPFILES`) and window state are in the C++ runner (`windows/runner/flutter_window.cpp`, `window_state.cpp`, `main.cpp`) and talk to Dart through the channel `mycadence/windows` (`lib/services/windows_integration.dart`).
- `media_kit_libs_windows_audio` is included as a small local fork under `third_party/mk_audio`. The plugin name is `mk_audio`, the custom target is named `mk_audio_extract`. Reason: the original custom target name is so long that the Windows build fails at the 260-character path limit.
- The Manrope font is in `assets/fonts` (SIL Open Font License, see `OFL-Manrope.txt`).
- The app icon in `windows/runner/resources/app_icon.ico` shows the MyCadence mark; the Android icons in `android/app/src/main/res/mipmap-*/ic_launcher.png` are generated from it. On Android 8 and newer, the adaptive icon from `android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml` with the dark background `mycadence_canvas` and `ic_launcher_foreground.png` is added.
- `yt-dlp` is not shipped; it is downloaded on the first YouTube track from `https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe` and kept up to date afterwards (a day stamp as `yt-dlp.exe.checked` next to it). YouTube search depends on the HTML structure of youtube.com and can change.

## Testing

```powershell
flutter analyze
flutter test
```

The 9 JVM unit tests for the Android folder picker mapping run with the Android toolchain:

```powershell
cd android
./gradlew :app:testDebugUnitTest
```

The 341 tests cover file name parsing, tag cleanup, the library index, formatting, playback logic (queue including adding to the top, removing, reordering, jumping, shuffle, repeat, seek, volume, equalizer, ReplayGain, pitch, BPM and reverb effects (filters, engine speed, presets, draggable panel), errors, automatic skipping, gapless playback, sleep timer, reloading after errors), session restore, YouTube search, link input, playback and helper management, playlists including M3U and the UI, the queue with dragging and removing, the sleep timer dialog, tile accessibility, settings, theme switching, the design settings (Minimal and Classic design, dragging the settings window, accent glow, text size, list spacing, Last.fm section removed), the name change from Rille (copying the old data folder, merging old settings, old backups and sync files), folder covers, cover matching and online covers (including the fallback to the artist's closest album when the exact song is missing), backup (export/import), history, the Windows bridge, Spotify (PKCE, API parsers, loopback login, account and playback control including the UI, seek, shuffle and repeat, starting playback when nothing is playing yet, picking a device for the next play, skipping stale devices, the active-device fallback when the device list fails), the player bar (Spotify display and controls, starting Spotify from idle, source switch, device menu, rejected and expired sessions, automatic source switch, local playback stops when Spotify starts from the bar, phone layout with large text), the full-window Now playing view (opening from the bar cover and the Spotify page card, Spotify controls, device switch, shortcuts, idle state, phone layout from the compact bar with long album and device names, YouTube tracks, local playback next to a connected Spotify, YouTube lyrics note), the seek bar's screen-reader semantics, local storage, Android folder discovery including the first start with media library folders and skipped storage roots, the Android folder picker (picked folder in the internal storage and on an SD card, folder without music, cancel, missing permission, cloud folder, storage root, picker failure, folder already in the library), the in-app Android folder browser (storage roots, browsing into folders and up again, SD card switch, choice, locked folders, cancel, phone layout), opening the Android app settings after denied audio access, the phone layout at 390×844 pixels (drawer, back button, every page, "Now playing", settings without overflow, the Minimal design with large text and compact rows), the Android media notification (state, permission request, button commands, seeking, ducking), sync (merging, conflicts, deleted playlists, Android bridge), lyrics (LRC, sidecar file, panel), Last.fm (signature, login, scrobbling, queue), Discover, Spotify matching, the Android YouTube switch, the mini player, and the phone layout in landscape and with large text. The localization tests cover the English default, the German second language, persistence of the language setting and switching the language live in the settings dialog.

## Project layout

```
lib/
  core/       colors, theme, formatters, localization, motion/constants
  models/     Track, Album, Artist, library index, settings, session, playlist, Spotify models
  services/   folder scanner, storage, cover search, YouTube helper, Spotify API, M3U, Android media library, Windows integration
  state/      library, player, navigation, YouTube, Spotify, playlist, settings, sync and Last.fm state
  ui/         shell, screens (including playlists, Spotify and Discover), settings, player dock, queue, sleep timer, "Now playing", lyrics panel, mini player
android/                Android project (manifest, MainActivity with media library, media and sync channel, MediaPlaybackService, icons, launch screen)
third_party/mk_audio/   local libmpv audio plugin fork
windows/runner/         window, window state, media controls (SMTC), drag & drop, icon, product data
test/                   unit and widget tests
```
