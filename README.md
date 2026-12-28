# Rille – Musikplayer für Windows und Android

Rille ist ein ruhiger Musikplayer für lokale Audiodateien auf Windows und Android. Die Oberfläche ist an Spotify angelehnt, aber bewusst minimalistischer: dunkle Flächen, eine Limette-Akzentfarbe, klare Listen und keine Ablenkung. Kein Konto nötig, keine Telemetrie – deine Dateien bleiben unverändert auf dem Gerät. Online-Funktionen sind optional: Online-Cover lassen sich in den Einstellungen abschalten, YouTube wird nur genutzt, wenn du die YouTube-Seite öffnest und dort einen Titel startest oder einen Link einfügst, und Spotify nur, wenn du auf der Spotify-Seite dein eigenes Konto verbindest.

## Eindrücke

**Windows**

| Startseite | Jetzt läuft | Album |
| --- | --- | --- |
| ![Rille unter Windows: Startseite mit Schnellzugriff und Alben](docs/screenshots/windows-start.png) | ![Rille unter Windows: Jetzt läuft mit Cover, Fortschritt und Tasten](docs/screenshots/windows-now-playing.png) | ![Rille unter Windows: Albumseite mit Titelliste](docs/screenshots/windows-album.png) |

**Android**

| Startseite | Jetzt läuft | Entdecken |
| --- | --- | --- |
| ![Rille auf Android: Startseite im Handy-Layout](docs/screenshots/android-start.png) | ![Rille auf Android: Jetzt läuft](docs/screenshots/android-now-playing.png) | ![Rille auf Android: Entdecken mit Meistgespielt](docs/screenshots/android-discover.png) |

Die Bilder zeigen Rille mit einer Demo-Bibliothek. Die Windows-Bilder sind Bildschirmfotos der App. Die Android-Bilder zeigen das Handy-Layout, gerendert aus der App, ohne Android-Statusleiste; die Android-Fassung lief bisher auf keinem echten Gerät.

## Herunterladen

Fertige Fassungen liegen unter [Releases](https://github.com/rjartz2015/rille/releases/latest) bereit, ohne dass du Rille selbst bauen musst:

- **Windows (64 Bit):** `Rille-<Version>-windows-x64.zip` herunterladen, entpacken und `rille.exe` starten. Der ganze entpackte Ordner gehört dazu.
- **Android:** `Rille-<Version>-android.apk` herunterladen und auf dem Handy installieren (siehe [Android (APK)](#android-apk)).

## Starten

Nach dem Selbstbauen liegt die fertige App unter:

```
build\windows\x64\runner\Release\rille.exe
```

Zum Starten reicht ein Doppelklick auf `rille.exe`. Der komplette Ordner `Release` gehört dazu (`rille.exe`, `flutter_windows.dll`, `libmpv-2.dll`, `mk_audio_plugin.dll`, `url_launcher_windows_plugin.dll`, `data/`), damit die Wiedergabe funktioniert.

Beim ersten Start bindet Rille automatisch `%USERPROFILE%\Music` ein, wenn dort Audiodateien liegen. Weitere Ordner kommen über **Ordner hinzufügen** dazu. Entfernte Ordner werden nicht erneut automatisch eingebunden. Rille läuft nur einmal: Ein zweiter Start holt das bereits offene Fenster nach vorn. Größe, Position und Maximierung merkt sich das Fenster über Neustarts hinweg.

## Android (APK)

Die Android-Fassung liegt als fertige, universelle APK unter:

```
build/app/outputs/flutter-apk/app-release.apk
```

Die APK ist mit dem Debug-Schlüssel signiert und damit zum Ausprobieren per Sideloading gedacht, nicht für den Play Store. Auf dem Handy: Datei übertragen, „Unbekannte Apps installieren“ für die Datei-App erlauben, APK öffnen. Beim ersten Start fragt Rille nach Zugriff auf Audiodateien und bindet die gefundenen Musikordner automatisch ein (über die Android-Mediathek: alle Ordner mit Titeln, die Android als Musik erkennt, ohne App-Ordner). **Ordner hinzufügen** sucht die Mediathek erneut ab, weil Android keinen frei wählbaren Ordnerzugriff auf die gemeinsame Ablage gibt. Nach neuen Dateien hilft **Neu einlesen**; kehrt Rille aus dem Hintergrund zurück, liest es neue Dateien von selbst nach. Auf Android 13 und neuer fragt Rille zusätzlich nach Zugriff auf Bilder, damit Ordner-Cover wie `cover.jpg` gelesen werden können (Musik funktioniert auch ohne).

Was auf Android geht: Bibliothek, Wiedergabe über libmpv (mit lückenloser Wiedergabe, Equalizer, ReplayGain, Sleep-Timer), Warteschlange, Favoriten, Verlauf, Wiedergabelisten samt M3U, Online-Cover, Einstellungen, Sicherung und Mediensteuerung in der Statusleiste. Unter 700 logischen Pixeln Breite und auf quer gehaltenen Handys (Höhe unter 540 Pixeln) wechselt die Oberfläche auf ein Handy-Layout: Seitenleiste als Schublade über das Menü-Symbol, schmale Kopfleiste, Zurück-Taste führt durch die App-Historie.

Was auf Android nicht geht: Drag & Drop, Windows-Mediensteuerung und Tastenkürzel. Die Spotify-Seite öffnet die Anmeldung im Browser und steuert wie am PC ein anderes Spotify-Gerät. Beim Abspielen lokaler Titel zeigt Rille eine Benachrichtigung in der Statusleiste mit Cover, Titel, Interpret und den Tasten Zurück, Abspielen/Pause und Weiter. Sie bleibt aktiv, wenn Rille im Hintergrund läuft (Vordergrunddienst), und Sperrbildschirm sowie Schnelleinstellungen nutzen dieselbe Medien-Sitzung. Die Medien-Sitzung zeigt Fortschritt und Dauer und lässt sich im Sperrbildschirm ziehen. Für lokale Titel hält sich Rille an die Audio-Regeln von Android: Anrufe und andere Unterbrechungen pausieren die Wiedergabe und setzen sie danach fort, Navigationsansagen ducken sie ab, und wenn Kopfhörer oder Bluetooth-Lautsprecher getrennt werden, pausiert Rille. Auf Android 13 und neuer fragt Rille beim ersten Abspielen nach der Benachrichtigungs-Berechtigung. YouTube-Titel laufen auf Android über einen eingebetteten YouTube-Player (offizieller IFrame-Player in einem unsichtbaren WebView, ohne yt-dlp). Das braucht Internet, nicht jedes Video erlaubt das Einbetten, und der Equalizer wirkt nur auf lokale Titel. Favoriten, Wiedergabelisten, Verlauf und Wiedergabezähler gleicht Rille über einen gemeinsamen Ordner mit Windows ab, Liedtexte, Entdecken, Spotify-Listen und Last.fm funktionieren wie am PC.

## Funktionen

- **Bibliothek**: liest die Ordner rekursiv, gruppiert Titel zu Alben (nach Album-Tag und Album-Interpret), erkennt Einzeltitel ohne Album-Tag und zeigt Künstler mit Alben und Titeln. Rille beobachtet die eingebundenen Ordner: Neue, geänderte und gelöschte Dateien erscheinen nach kurzer Zeit von selbst. Unveränderte Dateien werden beim erneuten Einlesen wiederverwendet, und verwaiste Cover-Dateien räumt Rille auf.
- **Metadaten**: Titel, Interpret, Album, Jahr, Titelnummer, Genre, Dauer und eingebettete Cover. Fehlen Tags, hilft der Dateiname; fehlt ein Cover, sucht Rille zuerst ein Cover-Bild im Musikordner (Namen wie `cover`, `folder`, `front`, der Albumname oder der Dateiname zählen, JPEG vor anderen Formaten) und zeichnet sonst ein deterministisches Ersatzcover.
- **Dateiendungen**: MP3, FLAC, M4A, WAV, OGG, OPUS, AAC, AIF/AIFF/AIFC, APE und WMA. Metadaten kommen von `audio_metadata_reader`, die Wiedergabe läuft über libmpv.
- **Wiedergabe**: Abspielen, Pause, vor/zurück, Ziehen im Fortschrittsbalken, Lautstärke und Stummschaltung über `media_kit` (libmpv). Folgt ein lokaler Titel, hängt Rille ihn direkt an die Engine an, sodass Alben ohne Pause durchlaufen (lückenlose Wiedergabe); YouTube-Titel und „Einen Titel wiederholen“ laufen wie gewohnt. In den Einstellungen lässt sich **Lautstärke angleichen** (ReplayGain) einschalten: Titel mit ReplayGain-Tags klingen gleich laut, Titel ohne Tags bleiben unverändert.
- **Warteschlange**: Zufallswiedergabe, Wiederholen (aus, alle, ein), Reihenfolge als Seitenleiste, Titel antippen zum Springen. Im Bereich „Als Nächstes“ lassen sich Titel am Griff per Ziehen umsortieren, über das X entfernen und per Antippen direkt abspielen. Über das Plus-Symbol in den Titellisten, in „Zuletzt gespielt“ und bei YouTube-Ergebnissen kommen Songs dazu: Jeder einzeln hinzugefügte Titel rückt ganz nach oben und läuft als Nächstes. Wartet ein Titel schon in der Warteschlange, wird er nach oben verschoben statt doppelt zu erscheinen. Ist noch nichts geladen, bleibt die Musik still: Der zuletzt hinzugefügte Titel steht oben und startet mit dem ersten Klick auf Abspielen. War „Einen Titel wiederholen“ aktiv, schaltet das Hinzufügen auf „ohne Wiederholung“ um, damit der neue Titel auch ankommt; die Bestätigung nennt das.
- **Fehlertoleranz**: Lässt sich ein Titel nicht öffnen oder bricht die Wiedergabe ab, überspringt Rille ihn nach kurzer Zeit und macht mit dem nächsten weiter. Bei YouTube versucht Rille vorher einmal eine frische Audio-Adresse. Scheitert die ganze Warteschlange, stoppt Rille und meldet den Fehler.
- **Wiedergabelisten**: Über „Wiedergabelisten“ in der Seitenleiste legst du eigene Listen an, benennst sie um, löschst sie und fügst Titel über das Listen-Symbol in den Titellisten hinzu. Innerhalb einer Liste lassen sich Titel per Ziehen umsortieren, entfernen und abspielen; fehlende lokale Titel bleiben markiert, YouTube-Titel bleiben erhalten. M3U-Dateien (`.m3u`, `.m3u8`) importierst und exportierst du in der App; Titel werden über ihren Pfad in der Bibliothek gefunden.
- **Sleep-Timer**: In „Jetzt läuft“ stoppst du die Wiedergabe nach 15, 30, 45 oder 60 Minuten oder nach dem aktuellen Titel. Eine Meldung bestätigt das Ende; der Timer gilt nur für die laufende Sitzung.
- **Equalizer**: Zehn Bänder von 31 Hz bis 16 kHz, jeweils ±12 dB, mit Klangbildern (Neutral, Bass, Höhen, V-Kurve, Stimme, Warm) und eigener Einstellung. Er wirkt sofort auf lokale Titel und YouTube, bleibt gespeichert und begrenzt Spitzen bei Anhebungen automatisch, damit nichts übersteuert.
- **Ansichten**: Start mit Schnellzugriff und Alben, Alben, Künstler, Titel (sortierbar, mit Favoritenfilter), Entdecken, Favoriten, Wiedergabelisten, YouTube, Spotify, Suche über Titel, Alben, Künstler, Genre und Jahr, Album-, Künstler- und Wiedergabelisten-Details, Vollbildansicht **Jetzt läuft**.
- **Weitermachen nach Neustart**: Rille merkt sich Warteschlange, Reihenfolge, aktuellen Titel und Position. Nach dem Start steht alles pausiert bereit; ein Klick auf Abspielen macht an der gemerkten Stelle weiter. Fehlende Dateien werden dabei übersprungen.
- **Zuletzt gespielt**: Die Seitenleiste zeigt die zuletzt gespielten Titel (lokal gespeichert, auch YouTube-Titel). Ein Klick spielt den Titel wieder ab, über das Symbol daneben lässt sich den Verlauf leeren. Titel, die es nicht mehr gibt, werden ausgeblendet.
- **Einklappbare Seitenleiste**: Über den Pfeil oben in der Seitenleiste wird sie zur schmalen Symbolleiste; der Zustand bleibt gespeichert.
- **Entdecken**: Seite in der Seitenleiste mit klugen Ansichten aus deiner Bibliothek: Zuletzt hinzugefügt, Meistgespielt (mit Wiedergabezähler), Nie gespielt sowie Filter nach Genre und Jahr. Jede Ansicht lässt sich abspielen, zufällig abspielen oder als normale Wiedergabeliste speichern. Die Zähler bleiben lokal und werden beim Abgleich zwischen Geräten zusammengeführt.
- **Liedtext**: In „Jetzt läuft“ öffnet **Liedtext** den Text zum aktuellen Titel. Rille sucht zuerst eine gleichnamige `.lrc`-Datei neben der Audiodatei (dann `.txt`), danach den Liedtext-Tag der Datei. Zeitgestempelte LRC-Zeilen laufen mit: die aktuelle Zeile wird hervorgehoben und rückt von selbst in die Mitte.
- **Abgleich Windows ↔ Android**: Unter Einstellungen → Abgleich wählst du auf beiden Geräten denselben Ordner (zum Beispiel einen Cloud- oder Syncthing-Ordner). Rille führt dort beide Stände in der Datei `rille-abgleich.json` zusammen, statt einen Stand zu ersetzen: Favoriten, Wiedergabelisten (gleiche Listen werden anhand ihrer Kennung vereinigt, gelöschte Listen bleiben gelöscht), Verlauf und Wiedergabezähler. Beide Geräte berechnen dasselbe Ergebnis, sodass die Datei nur bei echten Änderungen neu geschrieben wird. Abgeglichen wird beim Start, beim Zurückkehren in die App und einige Sekunden nach jeder Änderung. Musikordner und Dateien bleiben unberührt. Gelöschte Favoriten setzt der Abgleich allerdings nicht durch: Ein Favorit, der auf dem anderen Gerät noch steht, kommt zurück. Auf Android wählst du den Ordner über die Systemauswahl; Rille behält den Zugriff über Neustarts hinweg.
- **Last.fm (optional)**: Unter Einstellungen → Last.fm verbindest du ein eigenes Last.fm-Konto (API-Schlüssel und Geheimnis aus deinem Last.fm-API-Konto, Anmeldung im Browser). Danach sendet Rille „Jetzt läuft“ und zählt lokale Titel nach der Last.fm-Regel (mindestens 30 Sekunden lang, halbe Länge oder 4 Minuten). Ist Last.fm oder das Netz weg, warten die Titel in einer lokalen Liste und werden später nachgesendet; ein Abmelden löscht die Warteliste.
- **Einstellungen** (Regler-Symbol oben rechts): sechs Akzentfarben (Limette, Minze, Himmelblau, Amber, Koralle, Flieder), vier Hintergründe (Wald, Mitternacht, Graphit, Sand), Cover-Form (abgerundet, eckig, rund), Animationen an/aus, Tempo (Ruhig, Normal, Schnell), bewegter Hintergrund in „Jetzt läuft“, Equalizer und Lautstärke angleichen (Klang), Online-Cover, YouTube-Helfer, Abgleich (Favoriten, Wiedergabelisten, Verlauf und Wiedergabezähler über einen gemeinsamen Ordner zwischen Windows und Android), Last.fm sowie Sicherung.
- **Online-Cover**: Fehlende Cover von Alben und Einzeltiteln sucht Rille automatisch über die öffentliche iTunes-Suche und, als Rückfall, Deezer. Nur Treffer mit passendem Titel und Interpreten werden übernommen. Gefundene Cover liegen als `online_<hash>.jpg` im App-Ordner. Nur wenn beide Kataloge ausdrücklich nichts finden, merkt sich Rille das als Fehlschlag; dann versucht es **Jetzt suchen** in den Einstellungen erneut. Bei Netzproblemen bricht der Lauf ab und wird beim nächsten Start, Scan oder über **Jetzt suchen** wiederholt. Abschaltbar.
- **YouTube**: Eigene Seite in der Seitenleiste. Die Suche nutzt die öffentliche YouTube-Seite (ohne Konto, ohne API-Schlüssel); ein eingefügter Link (`youtube.com/watch`, `youtu.be`, Shorts, `music.youtube.com`) wird direkt geladen, ohne zu suchen. Ergebnisse lassen sich direkt in Rille abspielen oder zur Warteschlange hinzufügen, mit Favoriten und Verlauf. Beim ersten Abspielen lädt Rille einmalig den offiziellen Audio-Helfer `yt-dlp` von GitHub nach `%APPDATA%\de.rille\Rille\bin` und hält ihn selbst aktuell: einmal pro Tag sowie nach einem Fehlschlag beim Abspielen. Die Einstellungen zeigen Version und letzten Prüftag und bieten **Jetzt aktualisieren**. Live-Streams werden nicht unterstützt. Auf Android spielt Rille YouTube-Titel über einen eingebetteten YouTube-Player (offizieller IFrame-Player in einem unsichtbaren WebView); das braucht Internet, nicht jedes Video erlaubt das Einbetten, und der Equalizer wirkt nur auf lokale Titel.
- **Spotify**: Eigene Seite in der Seitenleiste (Opt-in). Verbinde dort dein eigenes Spotify-Konto über die offizielle Web-API: Du legst einmalig eine kostenlose App im Spotify-Entwickler-Dashboard an, trägst die Redirect-URI `http://127.0.0.1:43827/callback` ein und fügst die Client-ID in Rille ein. Die Anmeldung läuft im Browser über accounts.spotify.com (OAuth 2.0 mit PKCE, ohne Client-Secret); Client-ID und Anmelde-Token bleiben lokal auf dem Computer. Die Seite zeigt dein Profil, Playlists, gespeicherte Titel („Favoriten“) und die Spotify-Suche, jeweils mit Nachladen weiterer Seiten. Die App bleibt im Entwicklungsmodus; dort musst du unter „User Management“ die Spotify-Konten freigeben, die Rille nutzen dürfen. Die Wiedergabe steuert die aktive Spotify-App auf Handy, Computer oder Lautsprecher (Abspielen/Pause, vor/zurück, Gerätewechsel) und zeigt den laufenden Titel mit Fortschritt; dafür braucht dein Konto Spotify Premium. Rille spielt Spotify-Titel nicht selbst ab (die Streams sind geschützt). Jeder Titel hat „In Rille suchen“, um ihn in der lokalen Bibliothek zu finden. Auf jeder Spotify-Playlist gibt es **Als Rille-Liste speichern**: Rille sucht die Titel in deiner lokalen Bibliothek (Titel und Interpret, tolerant bei Zusätzen wie „Remastered“), legt eine neue Rille-Wiedergabeliste an und nennt, wie viele Titel fehlen. Mit Spotify Free funktionieren Playlists, Favoriten und Suche. Spotify liefert in Entwicklungs-Apps seit Februar 2026 kein `product`-Feld mehr; Rille liest das Abo deshalb nicht aus dem Profil, sondern lässt Spotify entscheiden: Lehnt Spotify einen Wiedergabe-Befehl mit „Premium required“ ab, zeigt Rille den Premium-Hinweis und sperrt weitere Befehle bis zum nächsten Aktualisieren des Kontos. Andere Ablehnungen erklärt Rille mit einem eigenen Hinweis (etwa ein offline geschaltetes Gerät).
- **Sicherung**: Unter Einstellungen → Sicherung schreibst du Favoriten, Verlauf, Wiedergabelisten sowie Einstellungen und Wiedergabe-Einstellungen in eine JSON-Datei und stellst sie daraus wieder her. Ordner und Musikdateien sind nicht Teil der Sicherung und bleiben unberührt.
- **Fenster, Drag & Drop, Windows-Mediensteuerung** (Windows): Rille merkt sich Fenstergröße und -position (`%APPDATA%\de.rille\Rille\window.ini`) und läuft nur einmal. Zieh Ordner, Audiodateien oder M3U-Listen aus dem Explorer auf das Fenster: Ordner werden eingebunden, Audiodateien oben in die Warteschlange gelegt, M3U-Listen als Wiedergabeliste importiert; Ordner außerhalb der Bibliothek werden dabei eingebunden. In den Windows-Mediensteuerungen (Lautstärke-Popup, Medientasten) erscheint Rille mit Titel, Interpret, Album, Cover und Zeitleiste; Abspielen/Pause, Weiter und Zurück wirken direkt. Rille hat außerdem ein Symbol im Infobereich der Taskleiste (Rechtsklick: Rille anzeigen, Abspielen/Pause, Weiter, Zurück, Beenden) und einen Mini-Player: Das Symbol oben rechts in der Kopfleiste schaltet auf ein kleines, immer im Vordergrund stehendes Fenster mit Cover, Titel, Tasten und Fortschrittsbalken um; es sitzt unten rechts im Arbeitsbereich. Das Vollbild-Symbol stellt das normale Fenster mit seiner alten Größe und Position wieder her.
- **Tastatur & Screenreader**: Album- und Künstlerkacheln haben Beschriftungen für Screenreader, lassen sich mit Tab fokussieren und mit Enter oder Leertaste öffnen; der Fokusrahmen ist sichtbar.
- **Offline-Speicher**: Einstellungen, letzte Sitzung, Verlauf, Favoriten, Wiedergabelisten, Ordnerliste, Lautstärke, Zufall, Wiederholung und ein Bibliotheks-Cache liegen lokal in `%APPDATA%\de.rille\Rille`. Die Musikordner werden nur gelesen. Für Spotify kommen Client-ID und Anmelde-Token dazu, für Last.fm API-Schlüssel, Geheimnis, Sitzung und die Warteliste offener Scrobbles; all das bleibt lokal. Wiedergabezähler, Abgleich-Ordner und Verlauf liegen ebenfalls dort. Auf Android liegt derselbe Speicher im App-Datenordner.

## Tastenkürzel

| Kürzel | Aktion |
| --- | --- |
| `Leertaste` | Abspielen / Pause |
| `Strg+K` | Suche fokussieren |
| `Esc` | Suche leeren (im Feld) bzw. „Jetzt läuft“ schließen |
| `Strg+←` / `Strg+→` | Vorheriger / nächster Titel |
| `Alt+←` | Zurück in der App-Historie |
| Medientasten | Abspielen / Pause, nächster, vorheriger Titel |
| `Tab`, `Enter` / `Leertaste` | Kacheln (Alben, Künstler) fokussieren und öffnen |

In Textfeldern (Suche, YouTube) lösen die globalen Kürzel keine Wiedergabe aus.

## Selbst bauen

Voraussetzungen: Flutter 3.50 oder neuer (Dart 3.14), Visual Studio mit Desktop-C++-Werkzeugen und dem Windows 10/11 SDK.

```powershell
flutter pub get
flutter build windows --release
```

Der erste Build lädt libmpv einmalig über das CMake-Skript in `third_party/mk_audio` herunter; dafür wird eine Internetverbindung benötigt. Die fertige App läuft danach vollständig offline; nur Online-Cover, YouTube und Spotify brauchen Internet.

Für Android kommen JDK 17 und das Android SDK dazu (Platform 37, Build-Tools, NDK; `android/local.properties` verweist auf das SDK, `JAVA_HOME` auf das JDK):

```powershell
flutter build apk --release
```

Die Android-Fassung nutzt `media_kit_libs_android_video` (libmpv für Android), `url_launcher` und `webview_flutter` (eingebetteter YouTube-Player). Die APK enthält libmpv für arm64-v8a, armeabi-v7a und x86_64 und ist deshalb rund 94 MB groß. Berechtigung und Mediathek laufen über den Kanal `rille/android` in `MainActivity.kt` statt über ein weiteres Plugin; `permission_handler` würde den Windows-Build am 260-Zeichen-Pfadlimit scheitern lassen.

Hinweise für die Entwicklung:

- Das Fenster startet mit 1480×920 logischen Pixeln, an Bildschirmgröße und DPI-Skalierung angepasst. Die Mindestgröße beträgt 860×560 logische Pixel. Auf kurzen Fensterhöhen scrollt die Seitenleiste, damit nichts abgeschnitten wird. Beim Schließen speichert der Runner die Fensterposition in `%APPDATA%\de.rille\Rille\window.ini` und stellt sie beim nächsten Start wieder her; ein Mutex (`Local\Rille.SingleInstance.v1`) verhindert doppelte Instanzen.
- Unter 700 logischen Pixeln Breite (Handy) zeigt `lib/ui/shell/app_shell.dart` die Seitenleiste als Schublade über das Menü-Symbol in `lib/ui/widgets/top_bar.dart`; die Zurück-Taste läuft über die App-Historie. Die Einstellungen und „Jetzt läuft“ ordnen ihre Zeilen auf schmalen Breiten untereinander an.
- Android-Medien: `lib/services/android_media.dart` holt die Berechtigung (Systemdialog) und die Musikordner über den Kanal `rille/android` (`android/app/src/main/kotlin/de/rille/rille/MainActivity.kt`) aus der Android-Mediathek. Beim ersten Start bindet `LibraryController` diese Ordner ein; `lib/ui/folder_actions.dart` nutzt denselben Weg für **Ordner hinzufügen**.
- Android-Mediensteuerung: `lib/services/android_media_notification.dart` schickt den Zustand lokaler Titel über den Kanal `rille/media_notification`; `android/app/src/main/kotlin/de/rille/rille/MediaPlaybackService.kt` zeigt die Benachrichtigung (MediaStyle mit `ic_stat_rille`) und hält die Wiedergabe als Vordergrunddienst am Leben. Tasten, Medien-Sitzung und Audio-Fokus schicken Befehle (`toggle`, `play`, `pause`, `next`, `previous`, `stop`, `seek`, `duck`, `unduck`) an Dart zurück; `AppShell` führt sie am `PlayerController` aus. Die Sitzung meldet Fortschritt und Dauer, `onSeekTo` wird durchgereicht. Der Dienst fordert Audio-Fokus an, pausiert bei Fokusverlust (und setzt nach kurzen Unterbrechungen fort), duckt bei `LOSS_TRANSIENT_CAN_DUCK` und pausiert über einen `ACTION_AUDIO_BECOMING_NOISY`-Empfänger, wenn Kopfhörer getrennt werden. Der Dienst stoppt, sobald der Flutter-Engine der Aktivität endet (App aus den letzten Apps gewischt).
- Abgleich auf Android: Kanal `rille/sync` in `MainActivity.kt` (Ordnerauswahl über `ACTION_OPEN_DOCUMENT_TREE` mit dauerhafter Berechtigung, Lesen/Schreiben von `rille-abgleich.json` über `DocumentsContract`). Auf Windows wählt `SyncController` einen normalen Pfad über `file_picker`.
- Liedtexte: `lib/services/lyrics_service.dart` liest `.lrc`/`.txt` neben der Datei oder den eingebetteten Liedtext-Tag in einem Isolate; `lib/ui/widgets/lyrics_panel.dart` zeigt sie an und hebt bei zeitgestempelten Zeilen die aktive hervor.
- Last.fm: `lib/services/lastfm_service.dart` (signierte 2.0-API, MD5-Signatur, Token- und Sitzungs-Anmeldung, `track.updateNowPlaying`, `track.scrobble` in Stapeln zu 50) und `lib/state/lastfm_controller.dart` (Schwelle, Warteschlange, Wiederholung nach einer Minute, Sitzungsende bei Fehler 9/26).
- Android-YouTube: `lib/state/android_youtube_engine.dart` leitet lokale Dateien an libmpv und YouTube-Titel (`rille-youtube:<id>`) an `WebViewYoutubePlayer` weiter; `AppShell` hängt die 1×1-WebView in die Oberfläche ein. Auf Windows bleibt es beim yt-dlp-Helfer.
- Taskleisten-Symbol und Mini-Player sitzen in `windows/runner/flutter_window.cpp` (`Shell_NotifyIcon`, `setMiniMode` auf `rille/windows`): Der Mini-Player setzt das Fenster auf 470×140 logische Pixel unten rechts im Arbeitsbereich, hält es oben (`HWND_TOPMOST`) und stellt beim Zurückwechseln Größe, Position und Maximierung wieder her.
- Mediensteuerung (SMTC), Drag & Drop (`WM_DROPFILES`) und Fensterzustand sitzen im C++-Runner (`windows/runner/flutter_window.cpp`, `window_state.cpp`, `main.cpp`) und sprechen über den Kanal `rille/windows` mit Dart (`lib/services/windows_integration.dart`).
- `media_kit_libs_windows_audio` wird als kleiner lokaler Fork unter `third_party/mk_audio` eingebunden. Der Plugin-Name ist `mk_audio`, das Custom-Target heißt `mk_audio_extract`. Grund: Der originale Custom-Target-Name ist so lang, dass der Windows-Build am 260-Zeichen-Pfadlimit scheitert.
- Die Schrift Manrope liegt unter `assets/fonts` (SIL Open Font License, siehe `OFL-Manrope.txt`).
- Das App-Icon unter `windows/runner/resources/app_icon.ico` zeigt das Rille-Zeichen; die Android-Icons unter `android/app/src/main/res/mipmap-*/ic_launcher.png` sind daraus erzeugt. Auf Android 8 und neuer kommt das adaptive Icon aus `android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml` mit dem dunklen Hintergrund `rille_canvas` und `ic_launcher_foreground.png` dazu.
- `yt-dlp` wird nicht mitgeliefert, sondern beim ersten YouTube-Titel von `https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe` geladen und danach aktuell gehalten (Tagesstempel als `yt-dlp.exe.checked` daneben). Die YouTube-Suche hängt von der HTML-Struktur von youtube.com ab und kann sich ändern.

## Prüfen

```powershell
flutter analyze
flutter test
```

Die 244 Tests decken Dateinamen-Parsing, Tag-Bereinigung, Bibliotheksindex, Formatierungen, Wiedergabelogik (Queue inklusive Hinzufügen nach oben, Entfernen, Umsortieren, Springen, Zufall, Wiederholung, Seek, Lautstärke, Equalizer, ReplayGain, Fehler, automatisches Überspringen, lückenlose Wiedergabe, Sleep-Timer, erneutes Laden nach Fehlern), Sitzungswiederherstellung, YouTube-Suche, Link-Eingabe, -Wiedergabe und Helfer-Verwaltung, Wiedergabelisten samt M3U und Oberfläche, Warteschlange mit Ziehen und Entfernen, Sleep-Timer-Dialog, Barrierefreiheit der Kacheln, Einstellungen, Theme-Umschaltung, Ordner-Cover, Cover-Abgleich und Online-Cover, Sicherung (Export/Import), Verlauf, Windows-Brücke, Spotify (PKCE, API-Parser, Loopback-Anmeldung, Konto- und Wiedergabesteuerung samt Oberfläche), die lokale Speicherung, die Android-Ordnererkennung samt erstem Start mit Mediathek-Ordnern das Handy-Layout bei 390×844 Pixeln (Schublade, Zurück-Taste, alle Seiten, „Jetzt läuft“, Einstellungen ohne Überlauf) die Android-Medienbenachrichtigung (Zustand, Berechtigungsabfrage, Tasten-Befehle, Springen, Ducken), den Abgleich (Zusammenführen, Konflikte, gelöschte Wiedergabelisten, Android-Brücke), Liedtexte (LRC, Seitendatei, Panel), Last.fm (Signatur, Anmeldung, Scrobbeln, Warteschlange), Entdecken, Spotify-Abgleich, den Android-YouTube-Umschalter, den Mini-Player sowie das Handy-Layout im Querformat und mit großer Schrift ab.

## Aufbau

```
lib/
  core/       Farben, Theme, Formatierungen, Bewegung/Konstanten
  models/     Track, Album, Artist, Bibliotheksindex, Einstellungen, Sitzung, Wiedergabeliste, Spotify-Modelle
  services/   Ordner-Scanner, Speicherung, Cover-Suche, YouTube-Helfer, Spotify-API, M3U, Android-Mediathek, Windows-Anbindung
  state/      Library-, Player-, Navigations-, YouTube-, Spotify-, Wiedergabelisten-, Einstellungs-, Abgleich-, Last.fm-Zustand
  ui/         Shell, Screens (inkl. Wiedergabelisten, Spotify und Entdecken), Einstellungen, Player-Dock, Warteschlange, Sleep-Timer, „Jetzt läuft“, Liedtext-Panel, Mini-Player
android/                Android-Projekt (Manifest, MainActivity mit Mediathek-, Medien- und Abgleich-Kanal, MediaPlaybackService, Icons, Startdesign)
third_party/mk_audio/   lokaler libmpv-Audio-Plugin-Fork
windows/runner/         Fenster, Fensterzustand, Mediensteuerung (SMTC), Drag & Drop, Icon, Produktdaten
test/                   Unit- und Widget-Tests
```
