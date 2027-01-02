package de.mycadence.mycadence

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    private val channelName = "mycadence/android"
    private val mediaChannelName = "mycadence/media_notification"
    private val syncChannelName = "mycadence/sync"
    private val audioChannelName = "mycadence/audio"

    /** Channel for the Now Playing pulse audio levels. */
    private var audioChannel: MethodChannel? = null

    /** True while the pulse asks for audio analysis. */
    private var captureWanted = false

    /**
     * Set after the user denied audio access or screen capture for this run.
     * It stays set across pauses and Now Playing sessions until the user taps
     * retry in the Music pulse settings or allows the microphone again in the
     * app settings.
     */
    private var captureDenied = false

    /** True while [captureDenied] comes from the microphone permission. */
    private var captureDeniedByPermission = false

    /** True when Android will not show the microphone prompt again. */
    private var capturePermissionPermanentlyDenied = false

    /** True while a note, permission or screen capture dialog is open. */
    private var projectionRequested = false

    /** Interface language of the app for the in-app capture notes. */
    private var captureLanguage = "en"

    /** In-app note shown before a permission or screen capture prompt. */
    private var captureNoteDialog: AlertDialog? = null

    /** True while the capture foreground service runs. */
    private var captureServiceStarted = false

    private var audioCapture: AudioLevelCapture? = null
    private var mediaProjection: MediaProjection? = null
    private var projectionManager: MediaProjectionManager? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val releaseProjectionRunnable = Runnable { releaseProjection() }

    /** Answers `ensureAudioAccess` once the system permission dialog closes. */
    private var pendingPermissionResult: MethodChannel.Result? = null

    /** Answers `ensureNotificationPermission` once the dialog closes. */
    private var pendingNotificationPermissionResult: MethodChannel.Result? = null

    /** Answers `pickFolder` on the sync channel once the folder picker closes. */
    private var pendingSyncFolderResult: MethodChannel.Result? = null

    /** Answers `pickFolder` for music folders once the folder picker closes. */
    private var pendingMusicFolderResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "ensureAudioAccess" -> ensureAudioAccess(result)
                    "audioFolders" -> {
                        // MediaStore queries can take a moment on large libraries,
                        // so the work runs off the UI thread and answers on it.
                        Thread {
                            try {
                                val folders = audioFolders()
                                runOnUiThread { result.success(folders) }
                            } catch (error: Exception) {
                                runOnUiThread {
                                    result.error(
                                        "audio_folders_failed",
                                        error.message,
                                        null
                                    )
                                }
                            }
                        }.start()
                    }
                    "pickFolder" -> pickMusicFolder(result)
                    "openAppSettings" -> openAppSettings(result)
                    else -> result.notImplemented()
                }
            }

        // Media notification: Dart sends the playback state and receives the
        // button presses of the notification and the system media controls.
        val mediaChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, mediaChannelName)
        mediaChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.error("bad_args", "Missing playback state.", null)
                    } else {
                        val state = MediaNotificationState(
                            title = args["title"]?.toString()?.takeIf { it.isNotBlank() }
                                ?: "MyCadence",
                            artist = args["artist"]?.toString() ?: "",
                            album = args["album"]?.toString() ?: "",
                            playing = args["playing"] == true,
                            coverPath = args["coverPath"]?.toString(),
                            positionMs = (args["positionMs"] as? Number)?.toLong() ?: 0L,
                            durationMs = (args["durationMs"] as? Number)?.toLong() ?: 0L,
                            language = args["language"]?.toString() ?: "en",
                        )
                        MediaPlaybackService.update(applicationContext, state)
                        result.success(null)
                    }
                }
                "stop" -> {
                    MediaPlaybackService.stop(applicationContext)
                    result.success(null)
                }
                "ensureNotificationPermission" -> ensureNotificationPermission(result)
                else -> result.notImplemented()
            }
        }
        MediaNotificationBridge.channel = mediaChannel

        // Audio levels for the Now Playing pulse. On Android the app captures
        // playback with a MediaProjection after the user consents once.
        val audio = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, audioChannelName)
        audio.setMethodCallHandler { call, result ->
            when (call.method) {
                "startAudioLevelMonitor" -> {
                    applyCaptureLanguage(call.argument<String>("language"))
                    startAudioCapture()
                    result.success(true)
                }
                "stopAudioLevelMonitor" -> {
                    stopAudioCapture()
                    result.success(true)
                }
                "audioCaptureAccess" -> result.success(audioCaptureAccess())
                "retryAudioCaptureAccess" -> {
                    applyCaptureLanguage(call.argument<String>("language"))
                    retryAudioCaptureAccess()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        audioChannel = audio

        // Sync folder: Dart picks a shared folder once and then reads and
        // writes the sync file there through Android's document provider.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, syncChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickFolder" -> pickSyncFolder(result)
                    "readFile" -> {
                        val folder = call.argument<String>("folder")
                        if (folder == null) {
                            result.error("bad_args", "Missing folder.", null)
                        } else {
                            Thread {
                                try {
                                    val text = readSyncFile(folder)
                                    runOnUiThread { result.success(text) }
                                } catch (error: Exception) {
                                    runOnUiThread {
                                        result.error(
                                            "sync_read_failed",
                                            "The folder is no longer reachable. Select it again.",
                                            null
                                        )
                                    }
                                }
                            }.start()
                        }
                    }
                    "writeFile" -> {
                        val folder = call.argument<String>("folder")
                        val content = call.argument<String>("content")
                        if (folder == null || content == null) {
                            result.error("bad_args", "Missing folder or content.", null)
                        } else {
                            Thread {
                                try {
                                    writeSyncFile(folder, content)
                                    runOnUiThread { result.success(true) }
                                } catch (error: Exception) {
                                    runOnUiThread {
                                        result.error(
                                            "sync_write_failed",
                                            "The sync file could not be written.",
                                            null
                                        )
                                    }
                                }
                            }.start()
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        // The activity and its Flutter engine are gone (task swiped away or
        // the system destroyed it): playback cannot continue, so the
        // notification and its foreground service go too.
        MediaNotificationBridge.channel = null
        audioChannel = null
        captureWanted = false
        dismissCaptureNote()
        projectionRequested = false
        AudioCaptureBridge.onStarted = null
        AudioCaptureBridge.onFailed = null
        clearCaptureDenial()
        releaseProjection()
        MediaPlaybackService.stop(applicationContext)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        captureWanted = false
        dismissCaptureNote()
        projectionRequested = false
        AudioCaptureBridge.onStarted = null
        AudioCaptureBridge.onFailed = null
        clearCaptureDenial()
        releaseProjection()
        // A picker still open cannot answer the destroyed activity anymore.
        pendingMusicFolderResult = null
        pendingSyncFolderResult = null
        pendingPermissionResult = null
        pendingNotificationPermissionResult = null
        super.onDestroy()
    }

    override fun onResume() {
        super.onResume()
        // The user may have allowed the microphone in the app settings.
        if (captureDenied && captureDeniedByPermission &&
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            clearCaptureDenial()
            if (captureWanted) {
                maybeStartAudioCapture()
            } else {
                notifyAudioCaptureStatus()
            }
        }
    }

    /**
     * Opens the system settings page of MyCadence. Used when the user denied
     * audio access for good and the permission dialog no longer appears.
     */
    private fun openAppSettings(result: MethodChannel.Result) {
        try {
            val intent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null)
            )
            startActivity(intent)
            result.success(true)
        } catch (error: Exception) {
            result.error("settings_failed", error.message, null)
        }
    }

    /** `READ_MEDIA_AUDIO` from Android 13, `READ_EXTERNAL_STORAGE` before. */
    private fun audioPermission(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }

    private fun imagesPermissionAsked(): Boolean =
        getSharedPreferences("mycadence", Context.MODE_PRIVATE)
            .getBoolean("imagesPermissionAsked", false)

    private fun markImagesPermissionAsked() {
        getSharedPreferences("mycadence", Context.MODE_PRIVATE)
            .edit()
            .putBoolean("imagesPermissionAsked", true)
            .apply()
    }

    /**
     * Answers whether MyCadence may read audio files. Shows the system permission
     * dialog when needed; a denied dialog answers `false`, and the next call
     * asks again (or succeeds right away after the user allowed it in the
     * system settings). On Android 13 and newer the image permission is
     * requested in the same step so folder covers such as `cover.jpg` can be
     * read; a denied image permission does not block music.
     */
    private fun ensureAudioAccess(result: MethodChannel.Result) {
        if (checkSelfPermission(audioPermission()) == PackageManager.PERMISSION_GRANTED) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                checkSelfPermission(Manifest.permission.READ_MEDIA_IMAGES) !=
                PackageManager.PERMISSION_GRANTED &&
                !imagesPermissionAsked() &&
                pendingPermissionResult == null
            ) {
                // Ask once for folder covers (existing installs and denials).
                markImagesPermissionAsked()
                pendingPermissionResult = result
                requestPermissions(
                    arrayOf(Manifest.permission.READ_MEDIA_IMAGES),
                    IMAGES_PERMISSION_REQUEST
                )
                return
            }
            result.success(true)
            return
        }
        if (pendingPermissionResult != null) {
            result.error("permission_pending", "The permission dialog is already open.", null)
            return
        }
        pendingPermissionResult = result
        val permissions = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            arrayOf(Manifest.permission.READ_MEDIA_AUDIO, Manifest.permission.READ_MEDIA_IMAGES)
        } else {
            arrayOf(audioPermission())
        }
        requestPermissions(permissions, AUDIO_PERMISSION_REQUEST)
    }

    /**
     * Asks for the notification permission on Android 13 and newer, which the
     * media controls in the status bar need. Older versions answer `true`
     * right away.
     */
    private fun ensureNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (pendingNotificationPermissionResult != null) {
            result.error("permission_pending", "The permission dialog is already open.", null)
            return
        }
        pendingNotificationPermissionResult = result
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            NOTIFICATION_PERMISSION_REQUEST
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        when (requestCode) {
            AUDIO_PERMISSION_REQUEST -> {
                val result = pendingPermissionResult ?: return
                pendingPermissionResult = null
                val index = permissions.indexOf(audioPermission())
                val granted = index >= 0 &&
                    index < grantResults.size &&
                    grantResults[index] == PackageManager.PERMISSION_GRANTED
                result.success(granted)
            }
            RECORD_AUDIO_REQUEST -> {
                projectionRequested = false
                val index = permissions.indexOf(Manifest.permission.RECORD_AUDIO)
                val granted = index >= 0 &&
                    index < grantResults.size &&
                    grantResults[index] == PackageManager.PERMISSION_GRANTED
                if (granted) {
                    notifyAudioCaptureStatus()
                    maybeStartAudioCapture()
                } else {
                    denyCapture(byPermission = true)
                    notifyAudioCaptureStatus()
                }
            }
            IMAGES_PERMISSION_REQUEST -> {
                val result = pendingPermissionResult ?: return
                pendingPermissionResult = null
                // Music access was already granted; covers are optional.
                result.success(true)
            }
            NOTIFICATION_PERMISSION_REQUEST -> {
                val result = pendingNotificationPermissionResult ?: return
                pendingNotificationPermissionResult = null
                val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
                result.success(granted)
            }
        }
    }

    /**
     * Opens Android's system folder picker so the user can choose a music
     * folder in the internal storage or on an SD card. The picked folder is
     * answered as a normal file path; cloud folders have no such path and
     * answer with `unsupported_folder`.
     */
    private fun pickMusicFolder(result: MethodChannel.Result) {
        if (pendingMusicFolderResult != null) {
            result.error("picker_pending", "The folder picker is already open.", null)
            return
        }
        pendingMusicFolderResult = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION
            )
            startActivityForResult(intent, MUSIC_FOLDER_REQUEST)
        } catch (error: Exception) {
            pendingMusicFolderResult = null
            result.error(
                "picker_failed",
                "The folder picker could not be opened.",
                null
            )
        }
    }

    /**
     * Answers the folder picked in the system picker with a readable folder
     * path, or with an error for cloud folders and the top of a storage
     * volume. The mapping itself lives in [FolderPickPaths].
     */
    private fun finishMusicFolderPick(resultCode: Int, uri: Uri?) {
        val result = pendingMusicFolderResult ?: return
        pendingMusicFolderResult = null
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        val external = Environment.getExternalStorageDirectory()
        val picked = try {
            FolderPickPaths.resolve(
                authority = uri.authority,
                docId = DocumentsContract.getTreeDocumentId(uri),
                externalStorage = external.absolutePath,
                downloads = File(external, Environment.DIRECTORY_DOWNLOADS).absolutePath,
                volumeRoot = ::volumeRoot,
                isDirectory = { File(it).isDirectory }
            )
        } catch (_: Exception) {
            FolderPickPaths.Result.Unsupported
        }
        when (picked) {
            is FolderPickPaths.Result.Folder -> result.success(picked.path)
            is FolderPickPaths.Result.Root -> result.error(
                "root_folder",
                "Pick a folder inside the storage.",
                null
            )
            FolderPickPaths.Result.Unsupported -> result.error(
                "unsupported_folder",
                "This folder is not on the device's storage.",
                null
            )
        }
    }

    /** Mount point of a storage volume from the system folder picker. */
    private fun volumeRoot(volume: String): String? {
        if (volume.equals("primary", ignoreCase = true)) {
            return Environment.getExternalStorageDirectory().absolutePath
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val directory = getSystemService(StorageManager::class.java)
                    ?.storageVolumes
                    ?.firstOrNull { it.uuid?.equals(volume, ignoreCase = true) == true }
                    ?.directory
                if (directory != null && directory.isDirectory) {
                    return directory.absolutePath
                }
            } catch (_: Exception) {
                // Falls back to the usual mount point below.
            }
        }
        val fallback = File("/storage/$volume")
        return if (fallback.isDirectory) fallback.absolutePath else null
    }

    private fun pickSyncFolder(result: MethodChannel.Result) {
        if (pendingSyncFolderResult != null) {
            result.error("picker_pending", "The folder picker is already open.", null)
            return
        }
        pendingSyncFolderResult = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
            )
            startActivityForResult(intent, SYNC_FOLDER_REQUEST)
        } catch (error: Exception) {
            pendingSyncFolderResult = null
            result.error(
                "picker_failed",
                "The folder picker could not be opened.",
                null
            )
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == MEDIA_PROJECTION_REQUEST) {
            finishScreenCaptureConsent(resultCode, data)
            return
        }
        if (requestCode == MUSIC_FOLDER_REQUEST) {
            finishMusicFolderPick(resultCode, data?.data)
            return
        }
        if (requestCode != SYNC_FOLDER_REQUEST) return
        val result = pendingSyncFolderResult ?: return
        pendingSyncFolderResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        try {
            val flags = (data.flags and (
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                )) or Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            contentResolver.takePersistableUriPermission(uri, flags)
        } catch (_: Exception) {
            // The folder works for this session even without a stored grant.
        }
        result.success(uri.toString())
    }

    /** Finds a named document inside the chosen sync folder, if present. */
    private fun findSyncDocument(treeUri: Uri, fileName: String): Uri? {
        val resolver = contentResolver
        val parentId = DocumentsContract.getTreeDocumentId(treeUri)
        val childrenUri =
            DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME
        )
        resolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
            while (cursor.moveToNext()) {
                val name = cursor.getString(1)
                if (name == fileName) {
                    return DocumentsContract.buildDocumentUriUsingTree(
                        treeUri,
                        cursor.getString(0)
                    )
                }
            }
        }
        return null
    }

    private fun readSyncFile(folder: String): String? {
        val treeUri = Uri.parse(folder)
        // Builds named Rille wrote the sync document under the old file name.
        val document = findSyncDocument(treeUri, SYNC_FILE_NAME)
            ?: findSyncDocument(treeUri, LEGACY_SYNC_FILE_NAME) ?: return null
        return contentResolver.openInputStream(document)?.use { stream ->
            stream.readBytes().toString(Charsets.UTF_8)
        }
    }

    private fun writeSyncFile(folder: String, content: String) {
        val resolver: ContentResolver = contentResolver
        val treeUri = Uri.parse(folder)
        var document = findSyncDocument(treeUri, SYNC_FILE_NAME)
        if (document == null) {
            val parentId = DocumentsContract.getTreeDocumentId(treeUri)
            val parent = DocumentsContract.buildDocumentUriUsingTree(treeUri, parentId)
            document = DocumentsContract.createDocument(
                resolver,
                parent,
                "application/json",
                SYNC_FILE_NAME
            )
        }
        if (document == null) throw IOException("document missing")
        val stream = resolver.openOutputStream(document, "wt")
            ?: throw IOException("stream missing")
        stream.use { output ->
            output.write(content.toByteArray(Charsets.UTF_8))
            output.flush()
        }
    }

    /**
     * Folder paths of every music file in Android's media database. MyCadence scans
     * these folders itself with the audio permission the user granted.
     */
    private fun audioFolders(): List<String> {
        val folders = LinkedHashSet<String>()
        val resolver: ContentResolver = contentResolver
        val projection = arrayOf(MediaStore.Audio.Media.DATA)
        val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0"
        val cursor = resolver.query(
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
            projection,
            selection,
            null,
            null
        ) ?: return emptyList()
        cursor.use {
            val column = it.getColumnIndexOrThrow(MediaStore.Audio.Media.DATA)
            while (it.moveToNext()) {
                val path = it.getString(column) ?: continue
                val slash = path.lastIndexOf('/')
                if (slash > 0) folders.add(path.substring(0, slash))
            }
        }
        return folders.toList()
    }

    /**
     * Starts audio analysis for the pulse. Before Android asks for the
     * microphone permission or the screen capture consent, a short in-app
     * note explains why. While one is open or after a denial, further start
     * calls do nothing until the user retries in the settings.
     */
    private fun startAudioCapture() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            notifyAudioCaptureStatus()
            return
        }
        captureWanted = true
        mainHandler.removeCallbacks(releaseProjectionRunnable)
        maybeStartAudioCapture()
    }

    /**
     * Current capture access for the Music pulse settings: `listening` while
     * capture runs, `ready` when a granted projection is held, `needsAccess`
     * before Android asks for the microphone, `needsConsent` when only the
     * screen capture consent is missing, `denied` or `deniedPermanently`
     * after a denial, and `unavailable` on Android 9 and older.
     */
    private fun audioCaptureAccess(): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return "unavailable"
        if (captureDenied) {
            return if (capturePermissionPermanentlyDenied) {
                "deniedPermanently"
            } else {
                "denied"
            }
        }
        if (audioCapture?.isRunning == true) return "listening"
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return "needsAccess"
        }
        return if (mediaProjection != null) "ready" else "needsConsent"
    }

    /** Records a denial; [byPermission] for a system microphone denial. */
    private fun denyCapture(byPermission: Boolean) {
        captureDenied = true
        captureDeniedByPermission = byPermission
        capturePermissionPermanentlyDenied = byPermission &&
            !shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO)
    }

    /** Clears any recorded denial. */
    private fun clearCaptureDenial() {
        captureDenied = false
        captureDeniedByPermission = false
        capturePermissionPermanentlyDenied = false
    }

    /** Sends the current capture access to Dart; ignored without an engine. */
    private fun notifyAudioCaptureStatus() {
        val channel = audioChannel ?: return
        try {
            channel.invokeMethod(
                "onAudioCaptureStatus",
                hashMapOf<String, Any>("status" to audioCaptureAccess())
            )
        } catch (_: Exception) {
            // The Flutter engine is gone.
        }
    }

    /** Keeps the note language in step with the app's interface language. */
    private fun applyCaptureLanguage(raw: String?) {
        val code = normalizeCaptureLanguage(raw) ?: return
        captureLanguage = code
    }

    /** Clears a denial and opens the capture access flow again. */
    private fun retryAudioCaptureAccess() {
        if (projectionRequested) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            notifyAudioCaptureStatus()
            return
        }
        clearCaptureDenial()
        notifyAudioCaptureStatus()
        if (captureWanted) {
            maybeStartAudioCapture()
            return
        }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            // Ask for the microphone now; the screen capture consent comes
            // with its note when capture starts for music.
            showCaptureNote(audio = true) { requestAudioPermission() }
        }
    }

    private fun maybeStartAudioCapture() {
        if (!captureWanted || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        if (audioCapture?.isRunning == true || captureDenied || projectionRequested) return
        val projection = mediaProjection
        if (projection != null) {
            if (startLevelCapture(projection)) return
            // The granted capture could not be reused; ask for a fresh one.
            releaseProjection()
            captureWanted = true
        }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            showCaptureNote(audio = true) { requestAudioPermission() }
            return
        }
        requestScreenCaptureConsent()
    }

    private fun requestAudioPermission() {
        try {
            requestPermissions(
                arrayOf(Manifest.permission.RECORD_AUDIO),
                RECORD_AUDIO_REQUEST
            )
        } catch (_: Exception) {
            projectionRequested = false
            denyCapture(byPermission = false)
            notifyAudioCaptureStatus()
        }
    }

    private fun requestScreenCaptureConsent() {
        if (projectionRequested) return
        val manager = getSystemService(MediaProjectionManager::class.java)
        if (manager == null) {
            denyCapture(byPermission = false)
            notifyAudioCaptureStatus()
            return
        }
        projectionManager = manager
        showCaptureNote(audio = false) { launchScreenCaptureConsent() }
    }

    private fun launchScreenCaptureConsent() {
        val manager = projectionManager
            ?: getSystemService(MediaProjectionManager::class.java)
        if (manager == null) {
            projectionRequested = false
            denyCapture(byPermission = false)
            notifyAudioCaptureStatus()
            return
        }
        projectionManager = manager
        try {
            startActivityForResult(manager.createScreenCaptureIntent(), MEDIA_PROJECTION_REQUEST)
        } catch (_: Exception) {
            projectionRequested = false
            denyCapture(byPermission = false)
            notifyAudioCaptureStatus()
        }
    }

    /**
     * Shows the short in-app note before a system prompt. "Not now", the back
     * gesture and a tap outside count as a denial, so the settings can offer a
     * retry.
     */
    private fun showCaptureNote(audio: Boolean, onContinue: () -> Unit) {
        if (projectionRequested) return
        projectionRequested = true
        val strings = captureNoteStrings(captureLanguage)
        val title = if (audio) strings.audioTitle else strings.screenTitle
        val message = if (audio) strings.audioMessage else strings.screenMessage
        var settled = false
        fun decline() {
            if (settled) return
            settled = true
            captureNoteDialog = null
            projectionRequested = false
            denyCapture(byPermission = false)
            notifyAudioCaptureStatus()
        }
        try {
            val dialog = AlertDialog.Builder(this)
                .setTitle(title)
                .setMessage(message)
                .setPositiveButton(strings.continueLabel) { _, _ ->
                    if (!settled) {
                        settled = true
                        captureNoteDialog = null
                        onContinue()
                    }
                }
                .setNegativeButton(strings.cancelLabel) { _, _ -> decline() }
                .setOnCancelListener { decline() }
                .show()
            captureNoteDialog = dialog
        } catch (_: Exception) {
            projectionRequested = false
            denyCapture(byPermission = false)
            notifyAudioCaptureStatus()
        }
    }

    /** Dismisses an open note without treating it as a denial. */
    private fun dismissCaptureNote() {
        val dialog = captureNoteDialog
        captureNoteDialog = null
        if (dialog != null) {
            dialog.setOnCancelListener(null)
            try {
                dialog.dismiss()
            } catch (_: Exception) {
                // Already dismissed.
            }
        }
    }

    /** Handles the system screen capture dialog. */
    private fun finishScreenCaptureConsent(resultCode: Int, data: Intent?) {
        if (!captureWanted || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            projectionRequested = false
            notifyAudioCaptureStatus()
            return
        }
        if (resultCode != Activity.RESULT_OK || data == null) {
            projectionRequested = false
            denyCapture(byPermission = false)
            notifyAudioCaptureStatus()
            return
        }
        val manager = projectionManager
            ?: getSystemService(MediaProjectionManager::class.java)
        if (manager == null) {
            projectionRequested = false
            denyCapture(byPermission = false)
            notifyAudioCaptureStatus()
            return
        }
        // projectionRequested stays true until the service callback runs, so
        // a pulse retry cannot open the note a second time in between.
        val started = startCaptureService {
            projectionRequested = false
            if (!captureWanted) {
                stopCaptureService()
                notifyAudioCaptureStatus()
                return@startCaptureService
            }
            val projection = try {
                manager.getMediaProjection(resultCode, data)
            } catch (_: Exception) {
                null
            }
            if (projection == null) {
                stopCaptureService()
                denyCapture(byPermission = false)
                notifyAudioCaptureStatus()
                return@startCaptureService
            }
            mediaProjection = projection
            projection.registerCallback(object : MediaProjection.Callback() {
                override fun onStop() {
                    if (mediaProjection === projection) releaseProjection()
                }
            }, mainHandler)
            if (!startLevelCapture(projection)) {
                releaseProjection()
                denyCapture(byPermission = false)
                notifyAudioCaptureStatus()
            }
        }
        if (!started) {
            projectionRequested = false
            denyCapture(byPermission = false)
            notifyAudioCaptureStatus()
        }
    }

    private fun startLevelCapture(projection: MediaProjection): Boolean {
        val capture = audioCapture
            ?: AudioLevelCapture { frame -> emitAudioFrame(frame) }.also {
                audioCapture = it
            }
        val started = capture.start(projection)
        if (started) notifyAudioCaptureStatus()
        return started
    }

    private fun emitAudioFrame(frame: AudioLevelFrame) {
        val channel = audioChannel ?: return
        try {
            channel.invokeMethod(
                "onAudioLevel",
                hashMapOf<String, Any>("level" to frame.level, "bass" to frame.bass)
            )
        } catch (_: Exception) {
            // The Flutter engine is gone.
        }
    }

    /**
     * Stops audio analysis. The capture consent stays valid for a short pause
     * so resuming playback does not show the system dialog again. A denial
     * stays until the user retries in the Music pulse settings.
     */
    private fun stopAudioCapture() {
        captureWanted = false
        if (captureNoteDialog != null) {
            dismissCaptureNote()
            projectionRequested = false
        }
        audioCapture?.stop()
        notifyAudioCaptureStatus()
        if (mediaProjection == null) {
            stopCaptureService()
            return
        }
        mainHandler.removeCallbacks(releaseProjectionRunnable)
        mainHandler.postDelayed(releaseProjectionRunnable, PROJECTION_GRACE_MS)
    }

    /** Ends the capture session, its foreground service and the projection. */
    private fun releaseProjection() {
        mainHandler.removeCallbacks(releaseProjectionRunnable)
        audioCapture?.stop()
        val projection = mediaProjection
        mediaProjection = null
        if (projection != null) {
            try {
                projection.stop()
            } catch (_: Exception) {
                // Already stopped by the system.
            }
        }
        stopCaptureService()
        notifyAudioCaptureStatus()
    }

    /** Starts the capture service and runs [onStarted] once it is in front. */
    private fun startCaptureService(onStarted: () -> Unit): Boolean {
        if (captureServiceStarted) {
            onStarted()
            return true
        }
        return try {
            AudioCaptureBridge.onStarted = onStarted
            AudioCaptureBridge.onFailed = {
                captureServiceStarted = false
                projectionRequested = false
                denyCapture(byPermission = false)
                notifyAudioCaptureStatus()
            }
            captureServiceStarted = true
            AudioCaptureService.start(applicationContext)
            true
        } catch (_: Exception) {
            AudioCaptureBridge.onStarted = null
            AudioCaptureBridge.onFailed = null
            captureServiceStarted = false
            false
        }
    }

    private fun stopCaptureService() {
        if (!captureServiceStarted) return
        captureServiceStarted = false
        AudioCaptureService.stop(applicationContext)
    }

    companion object {
        private const val AUDIO_PERMISSION_REQUEST = 43827
        private const val NOTIFICATION_PERMISSION_REQUEST = 43829
        private const val IMAGES_PERMISSION_REQUEST = 43830
        private const val SYNC_FOLDER_REQUEST = 43831
        private const val MUSIC_FOLDER_REQUEST = 43832
        private const val RECORD_AUDIO_REQUEST = 43834
        private const val MEDIA_PROJECTION_REQUEST = 43835

        /** How long a granted capture consent is kept after a pause. */
        private const val PROJECTION_GRACE_MS = 10_000L
        private const val SYNC_FILE_NAME = "mycadence-abgleich.json"
        private const val LEGACY_SYNC_FILE_NAME = "rille-abgleich.json"
    }
}
