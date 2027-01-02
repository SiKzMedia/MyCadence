; Inno Setup script for the MyCadence Windows setup.
; Build with: powershell -ExecutionPolicy Bypass -File tool\build_installer.ps1
; Or directly: iscc /DMyAppVersion=1.0.0 /DMyAppBuild=1 installer\mycadence.iss

#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif
#ifndef MyAppBuild
  #define MyAppBuild "1"
#endif
#ifndef MyAppVersionQuad
  #define MyAppVersionQuad "1.0.0.1"
#endif

#define MyAppName "MyCadence"
#define MyAppPublisher "de.mycadence"
#define MyAppExeName "mycadence.exe"
#define MyAppURL "https://github.com/SiKzMedia/MyCadence"
#define MyAppBeta "BETA"

[Setup]
AppId={{6A42C585-6865-453B-9D77-EAC3E89B05F2}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion} ({#MyAppBeta})
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}/issues
AppUpdatesURL={#MyAppURL}/releases/latest
VersionInfoVersion={#MyAppVersionQuad}
VersionInfoCompany={#MyAppPublisher}
VersionInfoDescription=MyCadence Setup ({#MyAppBeta})
VersionInfoProductName={#MyAppName}
VersionInfoProductTextVersion={#MyAppVersion}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
DisableWelcomePage=yes
DisableDirPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=commandline
MinVersion=10.0
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build\dist
OutputBaseFilename=MyCadence-{#MyAppVersion}-windows-x64-setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName} ({#MyAppBeta})
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern dark hidebevels
WizardSizePercent=150,140
WizardBackColor=#0B0B0D
WizardImageFile=
WizardSmallImageFile=
ShowLanguageDialog=no
LanguageDetectionMethod=none
UsePreviousLanguage=no
AppMutex=Local\MyCadence.SingleInstance.v1
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "german"; MessagesFile: "compiler:Languages\German.isl"
Name: "czech"; MessagesFile: "compiler:Languages\Czech.isl"
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "italian"; MessagesFile: "compiler:Languages\Italian.isl"
Name: "french"; MessagesFile: "compiler:Languages\French.isl"

[CustomMessages]
english.VersionText=Version {#MyAppVersion}
english.WelcomeBadge=OFFLINE MUSIC PLAYER
english.WelcomeTagline=Your music. Your way.
english.WelcomeBody=A calm, offline music player for Windows and Android. Local library, YouTube and Spotify in one place.
english.WelcomePill1=Offline first
english.WelcomePill2=Windows & Android
english.WelcomePill3=No account
english.BtnGetStarted=Get started
english.BtnContinue=Continue
english.BtnBack=Back
english.BtnCancel=Cancel
english.BtnInstall=Install
english.LangLabel=Language
english.LangSwitchFailed=Could not restart Setup in the selected language.
english.FeedbackOpenFailed=Could not open the browser. Open this link manually: %1
english.FeedbackTitle=Your feedback matters
english.FeedbackBody=Found a bug or have an idea? Feedback is very welcome on GitHub.
english.F1Eyebrow=01 - LIBRARY
english.F1Title=Your library, in order
english.F1Subtitle=Everything local, indexed automatically and easy to find.
english.F2Eyebrow=02 - PLAYBACK
english.F2Title=Listen your way
english.F2Subtitle=The sound, the flow and the words — all in your hands.
english.F3Eyebrow=03 - ONLINE & EVERYWHERE
english.F3Title=More than local files
english.F3Subtitle=Your music from the web, on your desktop and on your phone.
english.F4Eyebrow=04 - MAKE IT YOURS
english.F4Title=Made to fit you
english.F4Subtitle=Looks, language, backups and privacy — your choices.
english.P1C1T=Local library
english.P1C1D=MP3, FLAC, M4A, WAV, OGG, OPUS, AAC, AIF, APE and WMA.
english.P1C2T=Tags & covers
english.P1C2D=Title, artist, album, year, genre and embedded artwork.
english.P1C3T=Live folders
english.P1C3D=New, changed and deleted files appear by themselves.
english.P1C4T=Discover
english.P1C4D=Recently added, most played, never played, genre and year.
english.P1C5T=Favorites & search
english.P1C5D=Mark favorites, count plays and search your whole library.
english.P1C6T=Playlists
english.P1C6D=Create, reorder and edit lists. Import and export M3U.
english.P2C1T=Gapless playback
english.P2C1D=Albums play track after track without gaps.
english.P2C2T=Queue & resume
english.P2C2D=Shuffle, repeat and reorder. Resumes where you stopped.
english.P2C3T=10-band equalizer
english.P2C3D=Bass, Treble, Vocals, Warm and your own sound.
english.P2C4T=Volume leveling
english.P2C4D=ReplayGain keeps every track at an even loudness.
english.P2C5T=Pitch & BPM
english.P2C5D=±12 semitones, 0.50×–1.50× tempo, Slowed and Nightcore.
english.P2C6T=Lyrics
english.P2C6D=Synced LRC lyrics show only the line being sung.
english.P3C1T=YouTube
english.P3C1D=Search or paste a link. Play, queue and save tracks.
english.P3C2T=Spotify
english.P3C2D=Connect your account, browse playlists and control playback.
english.P3C3T=Online covers
english.P3C3D=Missing artwork found through iTunes and Deezer.
english.P3C4T=Windows desktop
english.P3C4D=Tray, mini player, media keys, drag & drop and shortcuts.
english.P3C5T=Android app
english.P3C5D=Notification and lock-screen controls, background playback.
english.P3C6T=Device sync
english.P3C6D=Favorites, playlists, history and play counts in one shared folder.
english.P4C1T=Design & accents
english.P4C1D=Six accents, four backdrops, Minimal or Classic, cover shapes.
english.P4C2T=Music pulse
english.P4C2D=The cover pulses with the music, driven by live audio analysis.
english.P4C3T=Sleep timer & skip
english.P4C3D=Stop after 15–60 minutes or the track. Skip tracks that fail.
english.P4C4T=Languages
english.P4C4D=English, Deutsch, Čeština, Español, Italiano, Français.
english.P4C5T=Backup & error log
english.P4C5D=Export and restore data. Review problems stored on this device.
english.P4C6T=Local & private
english.P4C6D=No account, no telemetry. Last.fm keeps working when connected.
english.InstallEyebrow=INSTALLATION
english.InstallTitle=Choose where to install
english.InstallSubtitle=Pick a folder. MyCadence installs there in a few seconds.
english.InstallFolderLabel=INSTALL FOLDER
english.InstallBrowse=Browse...
english.InstallHint=Your settings, playlists and music folders stay untouched.
english.InstallDesktopShortcut=Create a desktop shortcut
english.InstallInfoTitle=Safe to try, easy to remove
english.InstallInfoBody=A Start Menu shortcut and an uninstaller are included. Settings, playlists and music stay when you uninstall.
english.InstallPathEmpty=Please enter an install folder.
english.InstallPathInvalid=Please enter a valid folder path, for example C:\Users\You\MyCadence.

german.VersionText=Version {#MyAppVersion}
german.WelcomeBadge=OFFLINE-MUSIKPLAYER
german.WelcomeTagline=Deine Musik. Dein Weg.
german.WelcomeBody=Ein ruhiger Offline-Musikplayer für Windows und Android. Lokale Bibliothek, YouTube und Spotify an einem Ort.
german.WelcomePill1=Offline zuerst
german.WelcomePill2=Windows & Android
german.WelcomePill3=Kein Konto
german.BtnGetStarted=Los geht's
german.BtnContinue=Weiter
german.BtnBack=Zurück
german.BtnCancel=Abbrechen
german.BtnInstall=Installieren
german.LangLabel=Sprache
german.LangSwitchFailed=Setup konnte nicht in der gewählten Sprache neu gestartet werden.
german.FeedbackOpenFailed=Der Browser konnte nicht geöffnet werden. Öffne diesen Link von Hand: %1
german.FeedbackTitle=Dein Feedback zählt
german.FeedbackBody=Fehler gefunden oder eine Idee? Über Feedback auf GitHub freuen wir uns sehr.
german.F1Eyebrow=01 - BIBLIOTHEK
german.F1Title=Deine Bibliothek, in Ordnung
german.F1Subtitle=Alles lokal, automatisch erfasst und schnell gefunden.
german.F2Eyebrow=02 - WIEDERGABE
german.F2Title=Hör zu, wie du willst
german.F2Subtitle=Klang, Ablauf und Text — alles in deiner Hand.
german.F3Eyebrow=03 - ONLINE & ÜBERALL
german.F3Title=Mehr als lokale Dateien
german.F3Subtitle=Deine Musik aus dem Netz, auf dem PC und auf dem Handy.
german.F4Eyebrow=04 - GANZ DEINS
german.F4Title=Gemacht für dich
german.F4Subtitle=Aussehen, Sprache, Backups und Privatsphäre — deine Wahl.
german.P1C1T=Lokale Bibliothek
german.P1C1D=MP3, FLAC, M4A, WAV, OGG, OPUS, AAC, AIF, APE und WMA.
german.P1C2T=Tags & Cover
german.P1C2D=Titel, Künstler, Album, Jahr, Genre und eingebettete Cover.
german.P1C3T=Live-Ordner
german.P1C3D=Neue, geänderte und gelöschte Dateien erscheinen von selbst.
german.P1C4T=Entdecken
german.P1C4D=Neu hinzugefügt, meistgespielt, nie gespielt, Genre und Jahr.
german.P1C5T=Favoriten & Suche
german.P1C5D=Favoriten markieren, Wiedergaben zählen und alles durchsuchen.
german.P1C6T=Wiedergabelisten
german.P1C6D=Listen erstellen, sortieren und bearbeiten. M3U importieren und exportieren.
german.P2C1T=Lückenlose Wiedergabe
german.P2C1D=Alben laufen Titel für Titel ohne Lücken.
german.P2C2T=Warteschlange & Fortsetzen
german.P2C2D=Zufall, Wiederholen und Sortieren. Macht dort weiter, wo du warst.
german.P2C3T=10-Band-Equalizer
german.P2C3D=Bass, Treble, Vocals, Warm und dein eigener Klang.
german.P2C4T=Lautstärkeausgleich
german.P2C4D=ReplayGain hält jeden Titel auf gleicher Lautstärke.
german.P2C5T=Tonhöhe & BPM
german.P2C5D=±12 Halbtöne, 0,50×–1,50× Tempo, Slowed und Nightcore.
german.P2C6T=Songtexte
german.P2C6D=Synchronisierte LRC-Texte zeigen nur die gesungene Zeile.
german.P3C1T=YouTube
german.P3C1D=Suchen oder Link einfügen. Abspielen, einreihen und speichern.
german.P3C2T=Spotify
german.P3C2D=Konto verbinden, Playlists ansehen und die Wiedergabe steuern.
german.P3C3T=Online-Cover
german.P3C3D=Fehlende Cover über iTunes und Deezer gefunden.
german.P3C4T=Windows-Desktop
german.P3C4D=Tray, Mini-Player, Medientasten, Drag & Drop und Tastenkürzel.
german.P3C5T=Android-App
german.P3C5D=Steuerung in Benachrichtigung und Sperrbildschirm, Hintergrundwiedergabe.
german.P3C6T=Geräte-Sync
german.P3C6D=Favoriten, Playlists, Verlauf und Wiedergabezahlen in einem geteilten Ordner.
german.P4C1T=Design & Akzente
german.P4C1D=Sechs Akzente, vier Hintergründe, Minimal oder Classic, Cover-Formen.
german.P4C2T=Musikpuls
german.P4C2D=Das Cover pulsiert mit der Musik, angetrieben durch Live-Audioanalyse.
german.P4C3T=Sleep-Timer & Überspringen
german.P4C3D=Nach 15–60 Minuten oder dem Titel stoppen. Fehlerhafte Titel überspringen.
german.P4C4T=Sprachen
german.P4C4D=Deutsch, English, Čeština, Español, Italiano, Français.
german.P4C5T=Backup & Fehlerprotokoll
german.P4C5D=Daten exportieren und wiederherstellen. Probleme lokal ansehen.
german.P4C6T=Lokal & privat
german.P4C6D=Kein Konto, keine Telemetrie. Last.fm läuft weiter, wenn verbunden.
german.InstallEyebrow=INSTALLATION
german.InstallTitle=Wähle den Installationsort
german.InstallSubtitle=Ordner wählen. MyCadence ist in wenigen Sekunden installiert.
german.InstallFolderLabel=INSTALLATIONSORDNER
german.InstallBrowse=Durchsuchen...
german.InstallHint=Einstellungen, Playlists und Musikordner bleiben unverändert.
german.InstallDesktopShortcut=Desktop-Verknüpfung erstellen
german.InstallInfoTitle=Einfach testen, sauber entfernen
german.InstallInfoBody=Startmenü-Verknüpfung und Deinstaller sind dabei. Einstellungen, Playlists und Musik bleiben beim Deinstallieren erhalten.
german.InstallPathEmpty=Bitte gib einen Installationsordner an.
german.InstallPathInvalid=Bitte gib einen gültigen Ordnerpfad an, z. B. C:\Users\Du\MyCadence.

czech.VersionText=Verze {#MyAppVersion}
czech.WelcomeBadge=OFFLINE HUDEBNÍ PŘEHRÁVAČ
czech.WelcomeTagline=Tvoje hudba. Tvoje pravidla.
czech.WelcomeBody=Klidný offline přehrávač hudby pro Windows a Android. Místní knihovna, YouTube a Spotify na jednom místě.
czech.WelcomePill1=Offline
czech.WelcomePill2=Windows a Android
czech.WelcomePill3=Bez účtu
czech.BtnGetStarted=Začít
czech.BtnContinue=Pokračovat
czech.BtnBack=Zpět
czech.BtnCancel=Zrušit
czech.BtnInstall=Instalovat
czech.LangLabel=Jazyk
czech.LangSwitchFailed=Instalaci se nepodařilo restartovat ve zvoleném jazyce.
czech.FeedbackOpenFailed=Prohlížeč se nepodařilo otevřít. Otevři tento odkaz ručně: %1
czech.FeedbackTitle=Tvá zpětná vazba má cenu
czech.FeedbackBody=Našel jsi chybu nebo máš nápad? Zpětná vazba na GitHubu je velmi vítaná.
czech.F1Eyebrow=01 - KNIHOVNA
czech.F1Title=Tvoje knihovna v pořádku
czech.F1Subtitle=Vše lokálně, automaticky načtené a snadno k nalezení.
czech.F2Eyebrow=02 - PŘEHRÁVÁNÍ
czech.F2Title=Poslouchej po svém
czech.F2Subtitle=Zvuk, tok i slova — vše ve tvých rukou.
czech.F3Eyebrow=03 - ONLINE A VŠUDE
czech.F3Title=Víc než místní soubory
czech.F3Subtitle=Hudba z internetu, na počítači i v telefonu.
czech.F4Eyebrow=04 - PODLE TEBE
czech.F4Title=Udělané pro tebe
czech.F4Subtitle=Vzhled, jazyk, zálohy a soukromí — tvoje volba.
czech.P1C1T=Místní knihovna
czech.P1C1D=MP3, FLAC, M4A, WAV, OGG, OPUS, AAC, AIF, APE a WMA.
czech.P1C2T=Tagy a obaly
czech.P1C2D=Název, interpret, album, rok, žánr a vložené obaly.
czech.P1C3T=Živé složky
czech.P1C3D=Nové, změněné i smazané soubory se objeví samy.
czech.P1C4T=Objevuj
czech.P1C4D=Nedávno přidané, nejhranější, nikdy nehrané, žánr a rok.
czech.P1C5T=Oblíbené a hledání
czech.P1C5D=Označ oblíbené, počítej přehrání a hledej všude.
czech.P1C6T=Playlisty
czech.P1C6D=Vytvářej, řaď a upravuj seznamy. Import a export M3U.
czech.P2C1T=Plynulé přehrávání
czech.P2C1D=Alba běží skladba za skladbou bez mezer.
czech.P2C2T=Fronta a pokračování
czech.P2C2D=Náhodně, opakovat a řadit. Pokračuje tam, kde jsi skončil.
czech.P2C3T=Desetipásmový ekvalizér
czech.P2C3D=Bass, Treble, Vocals, Warm a tvůj vlastní zvuk.
czech.P2C4T=Vyrovnání hlasitosti
czech.P2C4D=ReplayGain drží každou skladbu na stejné hlasitosti.
czech.P2C5T=Výška a BPM
czech.P2C5D=±12 půltónů, tempo 0,50×–1,50×, Slowed a Nightcore.
czech.P2C6T=Texty písní
czech.P2C6D=Synchronizované texty LRC ukazují jen aktuální řádek.
czech.P3C1T=YouTube
czech.P3C1D=Hledej nebo vlož odkaz. Přehraj, zařaď a ulož skladby.
czech.P3C2T=Spotify
czech.P3C2D=Připoj účet, procházej playlisty a ovládej přehrávání.
czech.P3C3T=Obaly online
czech.P3C3D=Chybějící obaly nalezeny přes iTunes a Deezer.
czech.P3C4T=Plocha Windows
czech.P3C4D=Tray, mini přehrávač, multimediální klávesy, drag & drop a zkratky.
czech.P3C5T=Aplikace Android
czech.P3C5D=Ovládání v oznámení a na zamčené obrazovce, přehrávání na pozadí.
czech.P3C6T=Synchronizace zařízení
czech.P3C6D=Oblíbené, playlisty, historie a počty přehrání ve sdílené složce.
czech.P4C1T=Design a barvy
czech.P4C1D=Šest akcentů, čtyři pozadí, Minimal nebo Classic, tvary obalů.
czech.P4C2T=Hudební puls
czech.P4C2D=Obal pulzuje s hudbou díky živé analýze zvuku.
czech.P4C3T=Časovač a přeskakování
czech.P4C3D=Zastavit po 15–60 minutách nebo skladbě. Vadné skladby přeskočit.
czech.P4C4T=Jazyky
czech.P4C4D=Čeština, English, Deutsch, Español, Italiano, Français.
czech.P4C5T=Záloha a protokol chyb
czech.P4C5D=Export a obnova dat. Prohlédni problémy uložené v tomto zařízení.
czech.P4C6T=Lokálně a soukromě
czech.P4C6D=Žádný účet ani telemetrie. Last.fm funguje, pokud je připojené.
czech.InstallEyebrow=INSTALACE
czech.InstallTitle=Vyber místo instalace
czech.InstallSubtitle=Vyber složku. MyCadence se nainstaluje za pár sekund.
czech.InstallFolderLabel=INSTALAČNÍ SLOŽKA
czech.InstallBrowse=Procházet...
czech.InstallHint=Nastavení, playlisty a hudební složky zůstávají nedotčené.
czech.InstallDesktopShortcut=Vytvořit zástupce na ploše
czech.InstallInfoTitle=Snadné vyzkoušení i odebrání
czech.InstallInfoBody=Zástupce v nabídce Start a odinstalace je součástí. Nastavení, playlisty a hudba zůstanou po odinstalování.
czech.InstallPathEmpty=Zadej prosím instalační složku.
czech.InstallPathInvalid=Zadej platnou cestu ke složce, např. C:\Users\Ty\MyCadence.

spanish.VersionText=Versión {#MyAppVersion}
spanish.WelcomeBadge=REPRODUCTOR SIN CONEXIÓN
spanish.WelcomeTagline=Tu música, a tu manera.
spanish.WelcomeBody=Un reproductor de música tranquilo y sin conexión para Windows y Android. Biblioteca local, YouTube y Spotify en un solo lugar.
spanish.WelcomePill1=Sin conexión
spanish.WelcomePill2=Windows y Android
spanish.WelcomePill3=Sin cuenta
spanish.BtnGetStarted=Empezar
spanish.BtnContinue=Continuar
spanish.BtnBack=Atrás
spanish.BtnCancel=Cancelar
spanish.BtnInstall=Instalar
spanish.LangLabel=Idioma
spanish.LangSwitchFailed=No se pudo reiniciar el programa de instalación en el idioma seleccionado.
spanish.FeedbackOpenFailed=No se pudo abrir el navegador. Abre este enlace manualmente: %1
spanish.FeedbackTitle=Tu opinión cuenta
spanish.FeedbackBody=¿Encontraste un error o tienes una idea? Tu opinión en GitHub es muy bienvenida.
spanish.F1Eyebrow=01 - BIBLIOTECA
spanish.F1Title=Tu biblioteca, en orden
spanish.F1Subtitle=Todo en local, indexado automáticamente y fácil de encontrar.
spanish.F2Eyebrow=02 - REPRODUCCIÓN
spanish.F2Title=Escucha a tu manera
spanish.F2Subtitle=El sonido, el flujo y la letra — en tus manos.
spanish.F3Eyebrow=03 - ONLINE Y A TODAS PARTES
spanish.F3Title=Más que archivos locales
spanish.F3Subtitle=Tu música de la web, en el ordenador y en el móvil.
spanish.F4Eyebrow=04 - A TU GUSTO
spanish.F4Title=Hecho a tu medida
spanish.F4Subtitle=Aspecto, idioma, copias y privacidad — tú decides.
spanish.P1C1T=Biblioteca local
spanish.P1C1D=MP3, FLAC, M4A, WAV, OGG, OPUS, AAC, AIF, APE y WMA.
spanish.P1C2T=Etiquetas y portadas
spanish.P1C2D=Título, artista, álbum, año, género y carátula integrada.
spanish.P1C3T=Carpetas en vivo
spanish.P1C3D=Los archivos nuevos, cambiados o borrados aparecen solos.
spanish.P1C4T=Descubrir
spanish.P1C4D=Recién añadido, más reproducido, nunca reproducido, género y año.
spanish.P1C5T=Favoritos y búsqueda
spanish.P1C5D=Marca favoritos, cuenta reproducciones y busca en toda la biblioteca.
spanish.P1C6T=Listas
spanish.P1C6D=Crea, reordena y edita listas. Importa y exporta M3U.
spanish.P2C1T=Reproducción sin pausas
spanish.P2C1D=Los álbumes suenan pista tras pista sin silencios.
spanish.P2C2T=Cola y reanudar
spanish.P2C2D=Aleatorio, repetir y reordenar. Sigue donde lo dejaste.
spanish.P2C3T=Ecualizador de 10 bandas
spanish.P2C3D=Bass, Treble, Vocals, Warm y tu propio sonido.
spanish.P2C4T=Nivelación de volumen
spanish.P2C4D=ReplayGain mantiene cada pista con la misma sonoridad.
spanish.P2C5T=Tono y BPM
spanish.P2C5D=±12 semitonos, tempo 0,50×–1,50×, Slowed y Nightcore.
spanish.P2C6T=Letras
spanish.P2C6D=Letras LRC sincronizadas muestran solo la línea que suena.
spanish.P3C1T=YouTube
spanish.P3C1D=Busca o pega un enlace. Reproduce, encola y guarda pistas.
spanish.P3C2T=Spotify
spanish.P3C2D=Conecta tu cuenta, explora listas y controla la reproducción.
spanish.P3C3T=Portadas online
spanish.P3C3D=Carátulas que faltan, encontradas con iTunes y Deezer.
spanish.P3C4T=Escritorio Windows
spanish.P3C4D=Bandeja, mini reproductor, teclas multimedia, arrastrar y soltar y atajos.
spanish.P3C5T=App Android
spanish.P3C5D=Controles en notificación y pantalla bloqueada, reproducción en segundo plano.
spanish.P3C6T=Sincronización
spanish.P3C6D=Favoritos, listas, historial y reproducciones en una carpeta compartida.
spanish.P4C1T=Diseño y acentos
spanish.P4C1D=Seis acentos, cuatro fondos, Minimal o Classic, formas de portada.
spanish.P4C2T=Pulso musical
spanish.P4C2D=La portada late con la música gracias al análisis de audio en vivo.
spanish.P4C3T=Temporizador y saltos
spanish.P4C3D=Parar a los 15–60 minutos o al acabar el tema. Saltar pistas con error.
spanish.P4C4T=Idiomas
spanish.P4C4D=Español, English, Deutsch, Čeština, Italiano, Français.
spanish.P4C5T=Copia y registro de errores
spanish.P4C5D=Exporta y restaura datos. Revisa problemas guardados en este equipo.
spanish.P4C6T=Local y privado
spanish.P4C6D=Sin cuenta ni telemetría. Last.fm sigue funcionando si está conectado.
spanish.InstallEyebrow=INSTALACIÓN
spanish.InstallTitle=Elige dónde instalar
spanish.InstallSubtitle=Elige una carpeta. MyCadence se instala en unos segundos.
spanish.InstallFolderLabel=CARPETA DE INSTALACIÓN
spanish.InstallBrowse=Examinar...
spanish.InstallHint=Tus ajustes, listas y carpetas de música no se tocan.
spanish.InstallDesktopShortcut=Crear un acceso directo en el escritorio
spanish.InstallInfoTitle=Fácil de probar y quitar
spanish.InstallInfoBody=Incluye acceso en el menú Inicio y desinstalador. Tus ajustes, listas y música se conservan al desinstalar.
spanish.InstallPathEmpty=Introduce una carpeta de instalación.
spanish.InstallPathInvalid=Introduce una ruta de carpeta válida, por ejemplo C:\Users\Tu\MyCadence.

italian.VersionText=Versione {#MyAppVersion}
italian.WelcomeBadge=LETTORE MUSICALE OFFLINE
italian.WelcomeTagline=La tua musica, a modo tuo.
italian.WelcomeBody=Un lettore musicale tranquillo e offline per Windows e Android. Libreria locale, YouTube e Spotify in un unico posto.
italian.WelcomePill1=Sempre offline
italian.WelcomePill2=Windows e Android
italian.WelcomePill3=Nessun account
italian.BtnGetStarted=Inizia
italian.BtnContinue=Continua
italian.BtnBack=Indietro
italian.BtnCancel=Annulla
italian.BtnInstall=Installa
italian.LangLabel=Lingua
italian.LangSwitchFailed=Impossibile riavviare il programma di installazione nella lingua selezionata.
italian.FeedbackOpenFailed=Impossibile aprire il browser. Apri questo link manualmente: %1
italian.FeedbackTitle=Il tuo parere conta
italian.FeedbackBody=Hai trovato un bug o hai un'idea? Il tuo feedback su GitHub è molto gradito.
italian.F1Eyebrow=01 - LIBRERIA
italian.F1Title=La tua libreria, in ordine
italian.F1Subtitle=Tutto in locale, indicizzato automaticamente e facile da trovare.
italian.F2Eyebrow=02 - RIPRODUZIONE
italian.F2Title=Ascolta a modo tuo
italian.F2Subtitle=Suono, flusso e testo: tutto nelle tue mani.
italian.F3Eyebrow=03 - ONLINE E OVUNQUE
italian.F3Title=Più dei file locali
italian.F3Subtitle=La tua musica dal web, su PC e smartphone.
italian.F4Eyebrow=04 - A MODO TUO
italian.F4Title=Fatto per te
italian.F4Subtitle=Aspetto, lingua, backup e privacy: scegli tu.
italian.P1C1T=Libreria locale
italian.P1C1D=MP3, FLAC, M4A, WAV, OGG, OPUS, AAC, AIF, APE e WMA.
italian.P1C2T=Tag e copertine
italian.P1C2D=Titolo, artista, album, anno, genere e copertina integrata.
italian.P1C3T=Cartelle live
italian.P1C3D=File nuovi, modificati o eliminati compaiono da soli.
italian.P1C4T=Scopri
italian.P1C4D=Aggiunti di recente, più ascoltati, mai ascoltati, genere e anno.
italian.P1C5T=Preferiti e ricerca
italian.P1C5D=Segna i preferiti, conta gli ascolti e cerca in tutta la libreria.
italian.P1C6T=Playlist
italian.P1C6D=Crea, riordina e modifica liste. Importa ed esporta M3U.
italian.P2C1T=Riproduzione senza pause
italian.P2C1D=Gli album suonano traccia dopo traccia senza pause.
italian.P2C2T=Coda e ripresa
italian.P2C2D=Casuale, ripeti e riordina. Riprende da dove avevi lasciato.
italian.P2C3T=Equalizzatore a 10 bande
italian.P2C3D=Bass, Treble, Vocals, Warm e il tuo suono.
italian.P2C4T=Livellamento del volume
italian.P2C4D=ReplayGain mantiene ogni brano allo stesso volume.
italian.P2C5T=Tono e BPM
italian.P2C5D=±12 semitoni, tempo 0,50×–1,50×, Slowed e Nightcore.
italian.P2C6T=Testi
italian.P2C6D=I testi LRC sincronizzati mostrano solo la riga che si canta.
italian.P3C1T=YouTube
italian.P3C1D=Cerca o incolla un link. Riproduci, accoda e salva i brani.
italian.P3C2T=Spotify
italian.P3C2D=Collega l'account, sfoglia le playlist e controlla la riproduzione.
italian.P3C3T=Copertine online
italian.P3C3D=Copertine mancanti trovate con iTunes e Deezer.
italian.P3C4T=Desktop Windows
italian.P3C4D=Tray, mini player, tasti multimediali, trascina e scorciatoie.
italian.P3C5T=App Android
italian.P3C5D=Controlli in notifica e schermata di blocco, riproduzione in background.
italian.P3C6T=Sincronizzazione
italian.P3C6D=Preferiti, playlist, cronologia e ascolti in una cartella condivisa.
italian.P4C1T=Design e accenti
italian.P4C1D=Sei accenti, quattro sfondi, Minimal o Classic, forme copertina.
italian.P4C2T=Pulsazione musicale
italian.P4C2D=La copertina pulsa con la musica grazie all'analisi audio dal vivo.
italian.P4C3T=Timer e salti
italian.P4C3D=Ferma dopo 15–60 minuti o il brano. Salta i brani che falliscono.
italian.P4C4T=Lingue
italian.P4C4D=Italiano, English, Deutsch, Čeština, Español, Français.
italian.P4C5T=Backup e registro errori
italian.P4C5D=Esporta e ripristina dati. Controlla i problemi salvati sul dispositivo.
italian.P4C6T=Locale e privato
italian.P4C6D=Nessun account, nessuna telemetria. Last.fm funziona se collegato.
italian.InstallEyebrow=INSTALLAZIONE
italian.InstallTitle=Scegli dove installare
italian.InstallSubtitle=Scegli una cartella. MyCadence si installa in pochi secondi.
italian.InstallFolderLabel=CARTELLA DI INSTALLAZIONE
italian.InstallBrowse=Sfoglia...
italian.InstallHint=Impostazioni, playlist e cartelle musicali restano intatte.
italian.InstallDesktopShortcut=Crea un collegamento sul desktop
italian.InstallInfoTitle=Facile da provare e rimuovere
italian.InstallInfoBody=Include collegamento nel menu Start e disinstallatore. Impostazioni, playlist e musica restano dopo la disinstallazione.
italian.InstallPathEmpty=Inserisci una cartella di installazione.
italian.InstallPathInvalid=Inserisci un percorso valido, ad esempio C:\Users\Tu\MyCadence.

french.VersionText=Version {#MyAppVersion}
french.WelcomeBadge=LECTEUR HORS LIGNE
french.WelcomeTagline=Votre musique, à votre façon.
french.WelcomeBody=Un lecteur de musique calme et hors ligne pour Windows et Android. Bibliothèque locale, YouTube et Spotify au même endroit.
french.WelcomePill1=Hors ligne
french.WelcomePill2=Windows et Android
french.WelcomePill3=Sans compte
french.BtnGetStarted=Commencer
french.BtnContinue=Continuer
french.BtnBack=Retour
french.BtnCancel=Annuler
french.BtnInstall=Installer
french.LangLabel=Langue
french.LangSwitchFailed=Impossible de redémarrer le programme d'installation dans la langue sélectionnée.
french.FeedbackOpenFailed=Impossible d'ouvrir le navigateur. Ouvrez ce lien manuellement : %1
french.FeedbackTitle=Votre avis compte
french.FeedbackBody=Un bug ou une idée ? Votre avis sur GitHub est très apprécié.
french.F1Eyebrow=01 - BIBLIOTHÈQUE
french.F1Title=Votre bibliothèque, bien rangée
french.F1Subtitle=Tout en local, indexé automatiquement et facile à trouver.
french.F2Eyebrow=02 - LECTURE
french.F2Title=Écoutez à votre façon
french.F2Subtitle=Le son, le rythme et les paroles — entre vos mains.
french.F3Eyebrow=03 - EN LIGNE PARTOUT
french.F3Title=Plus que vos fichiers
french.F3Subtitle=Votre musique du web, sur PC et sur téléphone.
french.F4Eyebrow=04 - À VOTRE IMAGE
french.F4Title=Fait pour vous
french.F4Subtitle=Apparence, langue, sauvegardes et confidentialité — vos choix.
french.P1C1T=Bibliothèque locale
french.P1C1D=MP3, FLAC, M4A, WAV, OGG, OPUS, AAC, AIF, APE et WMA.
french.P1C2T=Tags et pochettes
french.P1C2D=Titre, artiste, album, année, genre et pochette intégrée.
french.P1C3T=Dossiers suivis
french.P1C3D=Les fichiers ajoutés, modifiés ou supprimés apparaissent seuls.
french.P1C4T=Découvrir
french.P1C4D=Ajouts récents, les plus écoutés, jamais écoutés, genre et année.
french.P1C5T=Favoris et recherche
french.P1C5D=Marquez vos favoris, comptez les écoutes et cherchez partout.
french.P1C6T=Playlists
french.P1C6D=Créez, réordonnez et modifiez des listes. Import et export M3U.
french.P2C1T=Lecture sans coupure
french.P2C1D=Les albums s'enchaînent piste après piste, sans coupure.
french.P2C2T=File et reprise
french.P2C2D=Aléatoire, répétition et ordre. Reprend là où vous en étiez.
french.P2C3T=Égaliseur à 10 bandes
french.P2C3D=Bass, Treble, Vocals, Warm et votre propre son.
french.P2C4T=Égalisation du volume
french.P2C4D=ReplayGain garde chaque piste au même niveau sonore.
french.P2C5T=Hauteur et BPM
french.P2C5D=±12 demi-tons, tempo 0,50×–1,50×, Slowed et Nightcore.
french.P2C6T=Paroles
french.P2C6D=Les paroles LRC synchronisées affichent la ligne en cours.
french.P3C1T=YouTube
french.P3C1D=Cherchez ou collez un lien. Lisez, mettez en file et enregistrez.
french.P3C2T=Spotify
french.P3C2D=Connectez votre compte, parcourez les playlists et contrôlez la lecture.
french.P3C3T=Pochettes en ligne
french.P3C3D=Pochettes manquantes trouvées via iTunes et Deezer.
french.P3C4T=Bureau Windows
french.P3C4D=Zone de notification, mini-lecteur, touches média, glisser-déposer et raccourcis.
french.P3C5T=Application Android
french.P3C5D=Contrôles dans les notifications et sur l'écran verrouillé, lecture en arrière-plan.
french.P3C6T=Synchro des appareils
french.P3C6D=Favoris, playlists, historique et écoutes dans un dossier partagé.
french.P4C1T=Design et accents
french.P4C1D=Six accents, quatre fonds, Minimal ou Classic, formes de pochettes.
french.P4C2T=Pulsation musicale
french.P4C2D=La pochette pulse avec la musique grâce à l'analyse audio en direct.
french.P4C3T=Minuteur et sauts
french.P4C3D=Arrêt après 15–60 minutes ou la piste. Ignore les titres illisibles.
french.P4C4T=Langues
french.P4C4D=Français, English, Deutsch, Čeština, Español, Italiano.
french.P4C5T=Sauvegarde et journal
french.P4C5D=Exportez et restaurez vos données. Consultez les problèmes locaux.
french.P4C6T=Local et privé
french.P4C6D=Sans compte ni télémétrie. Last.fm continue si connecté.
french.InstallEyebrow=INSTALLATION
french.InstallTitle=Choisissez où installer
french.InstallSubtitle=Choisissez un dossier. MyCadence s'installe en quelques secondes.
french.InstallFolderLabel=DOSSIER D'INSTALLATION
french.InstallBrowse=Parcourir...
french.InstallHint=Vos réglages, playlists et dossiers de musique restent intacts.
french.InstallDesktopShortcut=Créer un raccourci sur le Bureau
french.InstallInfoTitle=Simple à essayer, facile à retirer
french.InstallInfoBody=Un raccourci Menu Démarrer et un désinstalleur sont inclus. Vos réglages, playlists et musique restent après la désinstallation.
french.InstallPathEmpty=Veuillez saisir un dossier d'installation.
french.InstallPathInvalid=Veuillez saisir un chemin valide, par exemple C:\Users\Vous\MyCadence.

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\assets\fonts\Manrope-Variable.ttf"; Flags: dontcopy noencryption
Source: "assets\bg_welcome.png"; Flags: dontcopy noencryption
Source: "assets\bg_features_1.png"; Flags: dontcopy noencryption
Source: "assets\bg_features_2.png"; Flags: dontcopy noencryption
Source: "assets\bg_features_3.png"; Flags: dontcopy noencryption
Source: "assets\bg_features_4.png"; Flags: dontcopy noencryption
Source: "assets\bg_install.png"; Flags: dontcopy noencryption
Source: "assets\btn_primary.png"; Flags: dontcopy noencryption
Source: "assets\btn_ghost.png"; Flags: dontcopy noencryption
Source: "assets\btn_browse.png"; Flags: dontcopy noencryption
Source: "assets\logo.png"; Flags: dontcopy noencryption
Source: "assets\logo_small.png"; Flags: dontcopy noencryption
Source: "assets\bg_feedback.png"; Flags: dontcopy noencryption

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Check: WantsDesktopShortcut

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#MyAppName}}"; Flags: nowait postinstall skipifsilent

[Code]
#ifdef UNICODE
  #define AW "W"
#else
  #define AW "A"
#endif

const
  FR_PRIVATE = $10;
  DesignWidth = 746;
  DesignHeight = 461;
  DesignClientHeight = 504;
  FooterTop = 459;

function AddFontResourceEx(lpszFilename: string; fl: DWORD; pdv: Cardinal): Integer;
  external 'AddFontResourceEx{#AW}@gdi32.dll stdcall';
function RemoveFontResourceEx(lpFileName: string; fl: DWORD; pdv: Cardinal): BOOL;
  external 'RemoveFontResourceEx{#AW}@gdi32.dll stdcall';
function ShellExecuteW(hWnd: HWND; lpOperation, lpFile, lpParameters, lpDirectory: String; nShowCmd: Integer): Integer;
  external 'ShellExecuteW@shell32.dll stdcall';
const
  GWL_EXSTYLE = -20;
  WS_EX_COMPOSITED = $02000000;
  SWP_NOSIZE = $0001;
  SWP_NOMOVE = $0002;
  SWP_NOZORDER = $0004;
  SWP_NOACTIVATE = $0010;
  SWP_FRAMECHANGED = $0020;

function GetWindowLongW(hWnd: HWND; nIndex: Integer): Longint;
  external 'GetWindowLongW@user32.dll stdcall';
function SetWindowLongW(hWnd: HWND; nIndex: Integer; dwNewLong: Longint): Longint;
  external 'SetWindowLongW@user32.dll stdcall';
function SetWindowPos(hWnd: HWND; hWndInsertAfter: HWND; X, Y, cx, cy: Integer; uFlags: DWORD): BOOL;
  external 'SetWindowPos@user32.dll stdcall';

var
  FontLoaded: Boolean;
  CreateDesktopShortcut: Boolean;
  WelcomePage: TWizardPage;
  FeaturePages: array[0..3] of TWizardPage;
  InstallPage: TWizardPage;
  BaseSW, BaseSH: Integer;
  FBtnCancel: TNewStaticText;
  FBtnBackImg: TBitmapImage;
  FBtnBackLbl: TNewStaticText;
  FBtnNextImg: TBitmapImage;
  FBtnNextLbl: TNewStaticText;
  InstallEdit: TNewEdit;
  InstallBrowseImg: TBitmapImage;
  InstallBrowseLbl: TNewStaticText;
  DesktopCheck: TNewCheckBox;
  LangCombo: TNewComboBox;
  LangSwitching: Boolean;
  FinBuilt: Boolean;
  OrigMainVisible: Boolean;
  OrigOuterL, OrigOuterT, OrigOuterW, OrigOuterH: Integer;
  OrigInnerL, OrigInnerT, OrigInnerW, OrigInnerH: Integer;

function ColText: TColor;
begin
  Result := StrToColor('#F3F1EA');
end;

function ColMuted: TColor;
begin
  Result := StrToColor('#A7A7B0');
end;

function ColPill: TColor;
begin
  Result := StrToColor('#CFCFD8');
end;

function ColAccent: TColor;
begin
  Result := StrToColor('#BEA8FD');
end;

function UiFont: String;
begin
  if FontLoaded then
    Result := 'Manrope'
  else
    Result := 'Segoe UI';
end;

function SX(V: Integer): Integer;
begin
  Result := MulDiv(V, BaseSW, DesignWidth);
end;

function SY(V: Integer): Integer;
begin
  Result := MulDiv(V, BaseSH, DesignHeight);
end;

function FX(V: Integer): Integer;
begin
  Result := MulDiv(V, WizardForm.ClientWidth, DesignWidth);
end;

function FY(V: Integer): Integer;
begin
  Result := MulDiv(V, WizardForm.ClientHeight, DesignClientHeight);
end;

procedure NextClick(Sender: TObject);
begin
  WizardForm.NextButton.OnClick(nil);
end;

procedure BackClick(Sender: TObject);
begin
  WizardForm.BackButton.OnClick(nil);
end;

procedure CancelClick(Sender: TObject);
begin
  WizardForm.CancelButton.Visible := True;
  WizardForm.CancelButton.OnClick(nil);
  WizardForm.CancelButton.Visible := False;
end;

function LanguageIndexFor(const Lang: String): Integer;
begin
  if CompareText(Lang, 'german') = 0 then Result := 1
  else if CompareText(Lang, 'czech') = 0 then Result := 2
  else if CompareText(Lang, 'spanish') = 0 then Result := 3
  else if CompareText(Lang, 'italian') = 0 then Result := 4
  else if CompareText(Lang, 'french') = 0 then Result := 5
  else Result := 0;
end;

function LanguageIdForIndex(Idx: Integer): String;
begin
  case Idx of
    1: Result := 'german';
    2: Result := 'czech';
    3: Result := 'spanish';
    4: Result := 'italian';
    5: Result := 'french';
  else
    Result := 'english';
  end;
end;

procedure CancelButtonClick(CurPageID: Integer; var Cancel, Confirm: Boolean);
begin
  if LangSwitching then
    Confirm := False;
end;

procedure OpenGitHub(Sender: TObject);
var
  ErrorCode: Integer;
begin
  if not ShellExecAsOriginalUser('open', '{#MyAppURL}', '', '', SW_SHOWNORMAL, ewNoWait, ErrorCode) then
    MsgBox(FmtMessage(CustomMessage('FeedbackOpenFailed'), ['{#MyAppURL}']), mbError, MB_OK);
end;

procedure LangComboChange(Sender: TObject);
var
  NewLang, Params, Arg: String;
  I, CurIdx: Integer;
begin
  if LangSwitching then Exit;
  NewLang := LanguageIdForIndex(LangCombo.ItemIndex);
  if CompareText(NewLang, ActiveLanguage) = 0 then Exit;
  Params := '';
  for I := 1 to ParamCount do
  begin
    Arg := ParamStr(I);
    if (CompareText(Copy(Arg, 1, 5), '/SL5=') = 0) or
       (CompareText(Copy(Arg, 1, 6), '/LANG=') = 0) or
       (CompareText(Copy(Arg, 1, 5), '/LOG=') = 0) then
      Continue;
    Params := Params + AddQuotes(Arg) + ' ';
  end;
  Params := Params + '/LANG=' + NewLang;
  if ShellExecuteW(0, 'open', ExpandConstant('{srcexe}'), Params, '', SW_SHOWNORMAL) > 32 then
  begin
    LangSwitching := True;
    WizardForm.CancelButton.Visible := True;
    WizardForm.CancelButton.OnClick(nil);
    WizardForm.CancelButton.Visible := False;
    LangSwitching := False;
  end
  else
  begin
    LangSwitching := True;
    CurIdx := LanguageIndexFor(ActiveLanguage);
    LangCombo.ItemIndex := CurIdx;
    LangSwitching := False;
    MsgBox(CustomMessage('LangSwitchFailed'), mbError, MB_OK);
  end;
end;

procedure BrowseClick(Sender: TObject);
var
  Dir: String;
begin
  Dir := InstallEdit.Text;
  if BrowseForFolder(SetupMessage(msgWizardSelectDir), Dir, False) then
    InstallEdit.Text := Dir;
end;

function WantsDesktopShortcut: Boolean;
begin
  Result := CreateDesktopShortcut;
end;

function IsValidInstallDir(const S: String): Boolean;
var
  I, P: Integer;
  Ch: Char;
begin
  Result := False;
  if Length(S) < 3 then Exit;
  if (S[2] = ':') and (S[3] = '\') then
  begin
    if Length(S) <= 3 then Exit;
    if not (((S[1] >= 'A') and (S[1] <= 'Z')) or ((S[1] >= 'a') and (S[1] <= 'z'))) then Exit;
  end
  else if Copy(S, 1, 2) = '\\' then
  begin
    P := Pos('\', Copy(S, 3, Length(S) - 2));
    if P <= 1 then Exit;
    if Length(S) <= P + 3 then Exit;
  end
  else
    Exit;
  for I := 1 to Length(S) do
  begin
    Ch := S[I];
    if (Ch = ':') and (I <> 2) then Exit;
    if (Ch < #32) or (Ch = '<') or (Ch = '>') or (Ch = '"') or (Ch = '|') or (Ch = '?') or (Ch = '*') then Exit;
  end;
  Result := True;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  Dir: String;
begin
  Result := True;
  if (CurPageID = InstallPage.ID) and (not WizardSilent) then
  begin
    Dir := Trim(InstallEdit.Text);
    if Dir = '' then
    begin
      MsgBox(CustomMessage('InstallPathEmpty'), mbError, MB_OK);
      WizardForm.ActiveControl := InstallEdit;
      Result := False;
      Exit;
    end;
    if not IsValidInstallDir(Dir) then
    begin
      MsgBox(CustomMessage('InstallPathInvalid'), mbError, MB_OK);
      WizardForm.ActiveControl := InstallEdit;
      Result := False;
      Exit;
    end;
    CreateDesktopShortcut := DesktopCheck.Checked;
    InstallEdit.Text := Dir;
    WizardForm.DirEdit.Text := Dir;
  end;
end;

procedure AddImage(Parent: TWinControl; const FileName: String; X0, Y0, W0, H0: Integer);
var
  Img: TBitmapImage;
begin
  Img := TBitmapImage.Create(WizardForm);
  Img.Parent := Parent;
  Img.Left := SX(X0);
  Img.Top := SY(Y0);
  Img.Width := SX(W0);
  Img.Height := SY(H0);
  Img.Stretch := True;
  Img.BackColor := clNone;
  Img.PngImage.LoadFromFile(ExpandConstant('{tmp}\') + FileName);
end;

procedure AddStatic(Parent: TWinControl; X0, Y0, W0, H0: Integer; Text: String; Size: Integer; Bold: Boolean; Color: TColor; Align: TAlignment; Wrap: Boolean);
var
  L: TNewStaticText;
begin
  L := TNewStaticText.Create(WizardForm);
  L.Parent := Parent;
  L.AutoSize := False;
  L.Left := SX(X0);
  L.Top := SY(Y0);
  L.Width := SX(W0);
  L.Height := SY(H0);
  L.Caption := Text;
  L.ShowAccelChar := False;
  L.WordWrap := Wrap;
  L.Alignment := Align;
  L.Font.Name := UiFont;
  L.Font.Size := Size;
  if Bold then L.Font.Style := [fsBold] else L.Font.Style := [];
  L.StyleElements := L.StyleElements - [seFont];
  L.Font.Color := Color;
end;

procedure AddGlyph(Parent: TWinControl; X0, Y0, W0, H0: Integer; Glyph: String; Color: TColor);
var
  L: TNewStaticText;
begin
  L := TNewStaticText.Create(WizardForm);
  L.Parent := Parent;
  L.AutoSize := False;
  L.Left := SX(X0);
  L.Top := SY(Y0);
  L.Width := SX(W0);
  L.Height := SY(H0);
  L.Caption := Glyph;
  L.ShowAccelChar := False;
  L.Alignment := taCenter;
  L.Font.Name := 'Segoe MDL2 Assets';
  L.Font.Size := 13;
  L.StyleElements := L.StyleElements - [seFont];
  L.Font.Color := Color;
end;

procedure StyleStaticText(L: TNewStaticText; Size: Integer; Bold: Boolean; Color: TColor; Align: TAlignment);
begin
  L.AutoSize := False;
  L.ShowAccelChar := False;
  L.Alignment := Align;
  L.Font.Name := UiFont;
  L.Font.Size := Size;
  if Bold then L.Font.Style := [fsBold] else L.Font.Style := [];
  L.StyleElements := L.StyleElements - [seFont];
  L.Font.Color := Color;
end;

function AccentFor(PageNo, Card: Integer): TColor;
var
  Idx: Integer;
begin
  Idx := (PageNo - 1) * 6 + Card;
  case Idx of
    0, 10, 23: Result := StrToColor('#BEA8FD');
    1, 6, 11, 16, 20, 22: Result := StrToColor('#7FE7C4');
    2, 8, 15, 17, 21: Result := StrToColor('#8EC5FF');
    3, 7, 14, 18: Result := StrToColor('#FFC56E');
    4, 9, 12, 19: Result := StrToColor('#FF9C8D');
    5, 13: Result := StrToColor('#8EC5FF');
  else
    Result := ColAccent;
  end;
end;

function GlyphFor(PageNo, Card: Integer): String;
var
  Idx: Integer;
begin
  Idx := (PageNo - 1) * 6 + Card;
  case Idx of
    0: Result := #$E8F1;
    1: Result := #$E8EC;
    2: Result := #$E838;
    3: Result := #$E8FD;
    4: Result := #$EB51;
    5: Result := #$EA37;
    6: Result := #$E768;
    7: Result := #$E8B1;
    8: Result := #$E9E9;
    9: Result := #$E995;
    10: Result := #$EC57;
    11: Result := #$ED1E;
    12: Result := #$E714;
    13: Result := #$E93E;
    14: Result := #$E91B;
    15: Result := #$E7F4;
    16: Result := #$E8EA;
    17: Result := #$E895;
    18: Result := #$E790;
    19: Result := #$EC4F;
    20: Result := #$E708;
    21: Result := #$E774;
    22: Result := #$E792;
    23: Result := #$E72E;
  else
    Result := #$E8F1;
  end;
end;

procedure AddCards(Page: TWizardPage; PageNo: Integer);
var
  I, CX, CY, ColIdx: Integer;
  AccentColor: TColor;
begin
  for I := 0 to 5 do
  begin
    ColIdx := I mod 2;
    if ColIdx = 0 then CX := 44 else CX := 379;
    CY := 146 + (I div 2) * 92;
    AccentColor := AccentFor(PageNo, I);
    AddGlyph(Page.Surface, CX + 14, CY + 31, 36, 22, GlyphFor(PageNo, I), AccentColor);
    AddStatic(Page.Surface, CX + 62, CY + 11, 249, 18,
      CustomMessage('P' + IntToStr(PageNo) + 'C' + IntToStr(I + 1) + 'T'),
      9, True, ColText, taLeftJustify, False);
    AddStatic(Page.Surface, CX + 62, CY + 30, 249, 46,
      CustomMessage('P' + IntToStr(PageNo) + 'C' + IntToStr(I + 1) + 'D'),
      8, False, ColMuted, taLeftJustify, True);
  end;
end;

procedure BuildWelcomePage;
var
  P: TWinControl;
begin
  WelcomePage := CreateCustomPage(wpWelcome, '', '');
  WelcomePage.Surface.ParentBackground := True;
  BaseSW := WelcomePage.SurfaceWidth;
  { Keep the page design scale independent of the notebook height. The page
    layout is designed for DesignHeight; the notebook ends 2px earlier so the
    footer buttons can start at FooterTop without being clipped. }
  BaseSH := MulDiv(DesignHeight, WizardForm.ClientHeight, DesignClientHeight);
  P := WelcomePage.Surface;

  AddImage(P, 'bg_welcome.png', 0, 0, 746, 461);
  AddImage(P, 'logo_small.png', 44, 27, 26, 26);
  AddStatic(P, 78, 31, 190, 20, 'MyCadence', 10, True, ColText, taLeftJustify, False);
  AddStatic(P, 164, 32, 60, 16, 'BETA', 8, True, ColAccent, taLeftJustify, False);
  AddStatic(P, 594, 31, 108, 16, CustomMessage('VersionText'), 8, False, ColMuted, taCenter, False);
  AddImage(P, 'logo.png', 48, 78, 82, 82);
  AddStatic(P, 48, 181, 178, 14, CustomMessage('WelcomeBadge'), 8, True, ColAccent, taCenter, False);
  AddStatic(P, 46, 197, 380, 56, 'MyCadence', 32, True, ColText, taLeftJustify, False);
  AddImage(P, 'btn_primary.png', 304, 214, 78, 24);
  AddStatic(P, 304, 218, 78, 16, 'BETA', 8, True, StrToColor('#17131F'), taCenter, False);
  AddStatic(P, 48, 251, 360, 24, CustomMessage('WelcomeTagline'), 13, True, ColText, taLeftJustify, False);
  AddStatic(P, 48, 278, 350, 58, CustomMessage('WelcomeBody'), 9, False, ColMuted, taLeftJustify, True);
  AddStatic(P, 48, 363, 104, 16, CustomMessage('WelcomePill1'), 8, False, ColPill, taCenter, False);
  AddStatic(P, 160, 363, 134, 16, CustomMessage('WelcomePill2'), 8, False, ColPill, taCenter, False);
  AddStatic(P, 302, 363, 104, 16, CustomMessage('WelcomePill3'), 8, False, ColPill, taCenter, False);

  AddStatic(P, 48, 401, 78, 16, CustomMessage('LangLabel'), 8, True, ColAccent, taLeftJustify, False);
  LangCombo := TNewComboBox.Create(WizardForm);
  LangCombo.Parent := P;
  LangCombo.Left := SX(132);
  LangCombo.Top := SY(396);
  LangCombo.Width := SX(170);
  LangCombo.Height := SY(26);
  LangCombo.Style := csDropDownList;
  LangCombo.Color := StrToColor('#17171D');
  LangCombo.Font.Name := UiFont;
  LangCombo.Font.Size := 9;
  LangCombo.StyleElements := LangCombo.StyleElements - [seFont];
  LangCombo.Font.Color := ColText;
  LangCombo.Items.Add('English');
  LangCombo.Items.Add('Deutsch');
  LangCombo.Items.Add('Čeština');
  LangCombo.Items.Add('Español');
  LangCombo.Items.Add('Italiano');
  LangCombo.Items.Add('Français');
  LangCombo.ItemIndex := LanguageIndexFor(ActiveLanguage);
  LangCombo.OnChange := @LangComboChange;
end;

procedure BuildFeaturePage(PageNo, AfterID: Integer);
var
  Page: TWizardPage;
  P: TWinControl;
  N: String;
begin
  Page := CreateCustomPage(AfterID, '', '');
  FeaturePages[PageNo - 1] := Page;
  Page.Surface.ParentBackground := True;
  P := Page.Surface;
  N := IntToStr(PageNo);

  AddImage(P, 'bg_features_' + N + '.png', 0, 0, 746, 461);
  AddImage(P, 'logo_small.png', 44, 27, 26, 26);
  AddStatic(P, 78, 31, 190, 20, 'MyCadence', 10, True, ColText, taLeftJustify, False);
  AddStatic(P, 164, 32, 60, 16, 'BETA', 8, True, ColAccent, taLeftJustify, False);
  AddStatic(P, 44, 62, 420, 14, CustomMessage('F' + N + 'Eyebrow'), 8, True, ColAccent, taLeftJustify, False);
  AddStatic(P, 44, 77, 640, 34, CustomMessage('F' + N + 'Title'), 21, True, ColText, taLeftJustify, False);
  AddStatic(P, 44, 112, 640, 18, CustomMessage('F' + N + 'Subtitle'), 9, False, ColMuted, taLeftJustify, False);
  AddCards(Page, PageNo);
end;

procedure BuildInstallPage(AfterID: Integer);
var
  Page: TWizardPage;
  P: TWinControl;
begin
  Page := CreateCustomPage(AfterID, '', '');
  InstallPage := Page;
  Page.Surface.ParentBackground := True;
  P := Page.Surface;

  AddImage(P, 'bg_install.png', 0, 0, 746, 461);
  AddImage(P, 'logo_small.png', 44, 27, 26, 26);
  AddStatic(P, 78, 31, 190, 20, 'MyCadence', 10, True, ColText, taLeftJustify, False);
  AddStatic(P, 164, 32, 60, 16, 'BETA', 8, True, ColAccent, taLeftJustify, False);
  AddStatic(P, 44, 62, 600, 14, CustomMessage('InstallEyebrow'), 8, True, ColAccent, taLeftJustify, False);
  AddStatic(P, 44, 77, 640, 34, CustomMessage('InstallTitle'), 21, True, ColText, taLeftJustify, False);
  AddStatic(P, 44, 112, 640, 18, CustomMessage('InstallSubtitle'), 9, False, ColMuted, taLeftJustify, False);
  AddStatic(P, 64, 161, 420, 14, CustomMessage('InstallFolderLabel'), 8, True, ColAccent, taLeftJustify, False);

  InstallEdit := TNewEdit.Create(WizardForm);
  InstallEdit.Parent := P;
  InstallEdit.Left := SX(64);
  InstallEdit.Top := SY(181);
  InstallEdit.Width := SX(472);
  InstallEdit.Height := SY(34);
  InstallEdit.Text := WizardForm.DirEdit.Text;
  InstallEdit.Font.Name := UiFont;
  InstallEdit.Font.Size := 10;

  InstallBrowseImg := TBitmapImage.Create(WizardForm);
  InstallBrowseImg.Parent := P;
  InstallBrowseImg.Left := SX(546);
  InstallBrowseImg.Top := SY(181);
  InstallBrowseImg.Width := SX(136);
  InstallBrowseImg.Height := SY(34);
  InstallBrowseImg.Stretch := True;
  InstallBrowseImg.BackColor := clNone;
  InstallBrowseImg.PngImage.LoadFromFile(ExpandConstant('{tmp}\btn_browse.png'));
  InstallBrowseImg.Cursor := crHand;
  InstallBrowseImg.OnClick := @BrowseClick;

  InstallBrowseLbl := TNewStaticText.Create(WizardForm);
  InstallBrowseLbl.Parent := P;
  StyleStaticText(InstallBrowseLbl, 9, True, ColText, taCenter);
  InstallBrowseLbl.Left := SX(546);
  InstallBrowseLbl.Top := SY(188);
  InstallBrowseLbl.Width := SX(136);
  InstallBrowseLbl.Height := SY(20);
  InstallBrowseLbl.Caption := CustomMessage('InstallBrowse');
  InstallBrowseLbl.Cursor := crHand;
  InstallBrowseLbl.OnClick := @BrowseClick;

  AddStatic(P, 64, 227, 618, 16, CustomMessage('InstallHint'), 8, False, ColMuted, taLeftJustify, False);

  DesktopCheck := TNewCheckBox.Create(WizardForm);
  DesktopCheck.Parent := P;
  DesktopCheck.Left := SX(64);
  DesktopCheck.Top := SY(254);
  DesktopCheck.Width := SX(430);
  DesktopCheck.Height := SY(22);
  DesktopCheck.Caption := CustomMessage('InstallDesktopShortcut');
  DesktopCheck.Font.Name := UiFont;
  DesktopCheck.Font.Size := 9;
  DesktopCheck.StyleElements := DesktopCheck.StyleElements - [seFont];
  DesktopCheck.Font.Color := ColText;
  DesktopCheck.Checked := CreateDesktopShortcut;

  AddGlyph(P, 64, 356, 40, 24, #$EA18, ColAccent);
  AddStatic(P, 118, 337, 540, 18, CustomMessage('InstallInfoTitle'), 9, True, ColText, taLeftJustify, False);
  AddStatic(P, 118, 357, 556, 40, CustomMessage('InstallInfoBody'), 8, False, ColMuted, taLeftJustify, True);
end;

procedure BuildFinishedExtras;
var
  P: TWinControl;
  NoteX, NoteW, NoteY, NoteH: Integer;
  Img: TBitmapImage;
  L: TNewStaticText;
begin
  if FinBuilt then Exit;
  FinBuilt := True;
  P := WizardForm.FinishedPage;
  NoteX := WizardForm.FinishedLabel.Left;
  NoteW := WizardForm.FinishedLabel.Width;
  if NoteW < SX(360) then NoteW := SX(430);
  NoteY := WizardForm.RunList.Top + SY(56);
  NoteH := SY(104);

  Img := TBitmapImage.Create(WizardForm);
  Img.Parent := P;
  Img.Left := SX(63);
  Img.Top := SY(168);
  Img.Width := SX(132);
  Img.Height := SY(132);
  Img.Stretch := True;
  Img.BackColor := clNone;
  Img.PngImage.LoadFromFile(ExpandConstant('{tmp}\logo.png'));

  L := TNewStaticText.Create(WizardForm);
  L.Parent := P;
  StyleStaticText(L, 14, True, ColText, taCenter);
  L.Left := SX(24);
  L.Top := SY(310);
  L.Width := SX(210);
  L.Height := SY(26);
  L.Caption := 'MyCadence';

  L := TNewStaticText.Create(WizardForm);
  L.Parent := P;
  StyleStaticText(L, 8, True, ColAccent, taCenter);
  L.Left := SX(24);
  L.Top := SY(340);
  L.Width := SX(210);
  L.Height := SY(16);
  L.Caption := 'BETA';

  Img := TBitmapImage.Create(WizardForm);
  Img.Parent := P;
  Img.Left := NoteX;
  Img.Top := NoteY;
  Img.Width := NoteW;
  Img.Height := NoteH;
  Img.Stretch := True;
  Img.BackColor := clNone;
  Img.PngImage.LoadFromFile(ExpandConstant('{tmp}\bg_feedback.png'));

  L := TNewStaticText.Create(WizardForm);
  L.Parent := P;
  StyleStaticText(L, 10, True, ColText, taLeftJustify);
  L.Left := NoteX + SX(20);
  L.Top := NoteY + SY(13);
  L.Width := NoteW - SX(40);
  L.Height := SY(18);
  L.Caption := CustomMessage('FeedbackTitle');

  L := TNewStaticText.Create(WizardForm);
  L.Parent := P;
  StyleStaticText(L, 9, False, ColMuted, taLeftJustify);
  L.WordWrap := True;
  L.Left := NoteX + SX(20);
  L.Top := NoteY + SY(38);
  L.Width := NoteW - SX(40);
  L.Height := SY(34);
  L.Caption := CustomMessage('FeedbackBody');

  L := TNewStaticText.Create(WizardForm);
  L.Parent := P;
  StyleStaticText(L, 9, True, ColAccent, taLeftJustify);
  L.Font.Style := [fsBold, fsUnderline];
  L.Left := NoteX + SX(20);
  L.Top := NoteY + SY(78);
  L.Width := NoteW - SX(40);
  L.Height := SY(18);
  L.Caption := Copy('{#MyAppURL}', 9, Length('{#MyAppURL}'));
  L.OnClick := @OpenGitHub;
end;

procedure BuildFooter;
begin
  FBtnCancel := TNewStaticText.Create(WizardForm);
  FBtnCancel.Parent := WizardForm;
  StyleStaticText(FBtnCancel, 10, True, ColMuted, taLeftJustify);
  FBtnCancel.Left := FX(44);
  FBtnCancel.Top := FY(FooterTop + 6);
  FBtnCancel.Width := FX(110);
  FBtnCancel.Height := FY(20);
  FBtnCancel.Caption := CustomMessage('BtnCancel');
  FBtnCancel.Cursor := crHand;
  FBtnCancel.OnClick := @CancelClick;

  FBtnBackImg := TBitmapImage.Create(WizardForm);
  FBtnBackImg.Parent := WizardForm;
  FBtnBackImg.Left := FX(444);
  FBtnBackImg.Top := FY(FooterTop);
  FBtnBackImg.Width := FX(92);
  FBtnBackImg.Height := FY(32);
  FBtnBackImg.Stretch := True;
  FBtnBackImg.BackColor := clNone;
  FBtnBackImg.PngImage.LoadFromFile(ExpandConstant('{tmp}\btn_ghost.png'));
  FBtnBackImg.Cursor := crHand;
  FBtnBackImg.OnClick := @BackClick;

  FBtnBackLbl := TNewStaticText.Create(WizardForm);
  FBtnBackLbl.Parent := WizardForm;
  StyleStaticText(FBtnBackLbl, 10, True, ColText, taCenter);
  FBtnBackLbl.Left := FX(444);
  FBtnBackLbl.Top := FY(FooterTop + 6);
  FBtnBackLbl.Width := FX(92);
  FBtnBackLbl.Height := FY(20);
  FBtnBackLbl.Caption := CustomMessage('BtnBack');
  FBtnBackLbl.Cursor := crHand;
  FBtnBackLbl.OnClick := @BackClick;

  FBtnNextImg := TBitmapImage.Create(WizardForm);
  FBtnNextImg.Parent := WizardForm;
  FBtnNextImg.Left := FX(546);
  FBtnNextImg.Top := FY(FooterTop);
  FBtnNextImg.Width := FX(156);
  FBtnNextImg.Height := FY(32);
  FBtnNextImg.Stretch := True;
  FBtnNextImg.BackColor := clNone;
  FBtnNextImg.PngImage.LoadFromFile(ExpandConstant('{tmp}\btn_primary.png'));
  FBtnNextImg.Cursor := crHand;
  FBtnNextImg.OnClick := @NextClick;

  FBtnNextLbl := TNewStaticText.Create(WizardForm);
  FBtnNextLbl.Parent := WizardForm;
  StyleStaticText(FBtnNextLbl, 10, True, StrToColor('#17131F'), taCenter);
  FBtnNextLbl.Left := FX(546);
  FBtnNextLbl.Top := FY(FooterTop + 6);
  FBtnNextLbl.Width := FX(156);
  FBtnNextLbl.Height := FY(20);
  FBtnNextLbl.Caption := CustomMessage('BtnContinue');
  FBtnNextLbl.Cursor := crHand;
  FBtnNextLbl.OnClick := @NextClick;
end;

procedure ShowCustomFooter(ShowBack: Boolean; const NextText: String);
begin
  FBtnCancel.Visible := True;
  FBtnNextImg.Visible := True;
  FBtnNextLbl.Visible := True;
  FBtnNextLbl.Caption := NextText;
  FBtnBackImg.Visible := ShowBack;
  FBtnBackLbl.Visible := ShowBack;
end;

procedure HideCustomFooter;
begin
  FBtnCancel.Visible := False;
  FBtnNextImg.Visible := False;
  FBtnNextLbl.Visible := False;
  FBtnBackImg.Visible := False;
  FBtnBackLbl.Visible := False;
end;

procedure ApplyCustomLayout;
var
  H: Integer;
begin
  { The footer buttons start at FooterTop. End the notebook at the same line:
    the button backgrounds are TBitmapImage controls (graphic controls), which
    Windows draws below windowed controls such as the notebook. A 2px overlap
    cut off the top edge of the buttons. }
  H := MulDiv(FooterTop, WizardForm.ClientHeight, DesignClientHeight);
  WizardForm.MainPanel.Visible := False;
  WizardForm.OuterNotebook.SetBounds(0, 0, WizardForm.ClientWidth, H);
  WizardForm.InnerNotebook.SetBounds(0, 0, WizardForm.ClientWidth, H);
end;

procedure RestoreBuiltinLayout;
begin
  WizardForm.MainPanel.Visible := OrigMainVisible;
  WizardForm.OuterNotebook.SetBounds(OrigOuterL, OrigOuterT, OrigOuterW, OrigOuterH);
  WizardForm.InnerNotebook.SetBounds(OrigInnerL, OrigInnerT, OrigInnerW, OrigInnerH);
end;

function IsCustomPage(PageID: Integer): Boolean;
begin
  Result := (PageID = WelcomePage.ID) or
            (PageID = FeaturePages[0].ID) or
            (PageID = FeaturePages[1].ID) or
            (PageID = FeaturePages[2].ID) or
            (PageID = FeaturePages[3].ID) or
            (PageID = InstallPage.ID);
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := (PageID = wpSelectTasks);
end;

function HasDesktopTaskParam: Boolean;
var
  I, P: Integer;
  Arg, List, Item: String;
begin
  Result := False;
  for I := 1 to ParamCount do
  begin
    Arg := ParamStr(I);
    if CompareText(Copy(Arg, 1, 7), '/TASKS=') = 0 then
    begin
      Result := False;
      List := Copy(Arg, 8, Length(Arg));
    end
    else if CompareText(Copy(Arg, 1, 12), '/MERGETASKS=') = 0 then
      List := Copy(Arg, 13, Length(Arg))
    else
      Continue;
    while List <> '' do
    begin
      P := Pos(',', List);
      if P = 0 then
      begin
        Item := List;
        List := '';
      end
      else
      begin
        Item := Copy(List, 1, P - 1);
        Delete(List, 1, P);
      end;
      Item := Trim(Item);
      if (CompareText(Item, 'desktopicon') = 0) or (CompareText(Item, '*desktopicon') = 0) then
        Result := True
      else if CompareText(Item, '!desktopicon') = 0 then
        Result := False;
    end;
  end;
end;

procedure InitializeWizard;
begin
  CreateDesktopShortcut := HasDesktopTaskParam;
  ExtractTemporaryFile('Manrope-Variable.ttf');
  FontLoaded := AddFontResourceEx(ExpandConstant('{tmp}\Manrope-Variable.ttf'), FR_PRIVATE, 0) > 0;

  ExtractTemporaryFile('bg_welcome.png');
  ExtractTemporaryFile('bg_features_1.png');
  ExtractTemporaryFile('bg_features_2.png');
  ExtractTemporaryFile('bg_features_3.png');
  ExtractTemporaryFile('bg_features_4.png');
  ExtractTemporaryFile('bg_install.png');
  ExtractTemporaryFile('btn_primary.png');
  ExtractTemporaryFile('btn_ghost.png');
  ExtractTemporaryFile('btn_browse.png');
  ExtractTemporaryFile('logo.png');
  ExtractTemporaryFile('logo_small.png');
  ExtractTemporaryFile('bg_feedback.png');

  OrigMainVisible := WizardForm.MainPanel.Visible;
  OrigOuterL := WizardForm.OuterNotebook.Left;
  OrigOuterT := WizardForm.OuterNotebook.Top;
  OrigOuterW := WizardForm.OuterNotebook.Width;
  OrigOuterH := WizardForm.OuterNotebook.Height;
  OrigInnerL := WizardForm.InnerNotebook.Left;
  OrigInnerT := WizardForm.InnerNotebook.Top;
  OrigInnerW := WizardForm.InnerNotebook.Width;
  OrigInnerH := WizardForm.InnerNotebook.Height;

  ApplyCustomLayout;
  BuildWelcomePage;
  BuildFeaturePage(1, WelcomePage.ID);
  BuildFeaturePage(2, FeaturePages[0].ID);
  BuildFeaturePage(3, FeaturePages[1].ID);
  BuildFeaturePage(4, FeaturePages[2].ID);
  BuildInstallPage(FeaturePages[3].ID);
  BuildFooter;

  SetWindowLongW(WizardForm.Handle, GWL_EXSTYLE,
    GetWindowLongW(WizardForm.Handle, GWL_EXSTYLE) or WS_EX_COMPOSITED);
  SetWindowPos(WizardForm.Handle, 0, 0, 0, 0, 0,
    SWP_NOSIZE or SWP_NOMOVE or SWP_NOZORDER or SWP_NOACTIVATE or SWP_FRAMECHANGED);
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if IsCustomPage(CurPageID) then
  begin
    ApplyCustomLayout;
    if not WizardSilent then
    begin
      WizardForm.BackButton.Visible := False;
      WizardForm.NextButton.Visible := False;
      WizardForm.CancelButton.Visible := False;
      if CurPageID = WelcomePage.ID then
        ShowCustomFooter(False, CustomMessage('BtnGetStarted'))
      else if CurPageID = InstallPage.ID then
        ShowCustomFooter(True, CustomMessage('BtnInstall'))
      else
        ShowCustomFooter(True, CustomMessage('BtnContinue'));
    end;
  end
  else
  begin
    HideCustomFooter;
    RestoreBuiltinLayout;
    if CurPageID = wpFinished then
      BuildFinishedExtras;
  end;
end;

procedure DeinitializeSetup;
begin
  if FontLoaded then
    RemoveFontResourceEx(ExpandConstant('{tmp}\Manrope-Variable.ttf'), FR_PRIVATE, 0);
end;
