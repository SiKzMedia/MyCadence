package de.mycadence.mycadence

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.plugin.common.MethodChannel

/** Playback state shown in the media notification and system media controls. */
data class MediaNotificationState(
    val title: String,
    val artist: String,
    val album: String,
    val playing: Boolean,
    val coverPath: String?,
    val positionMs: Long = 0L,
    val durationMs: Long = 0L,
    // Interface language code of the app: en, de, cs, es, it or fr.
    val language: String = "en",
)

/** Texts of the media notification for an interface language. */
private data class NotificationStrings(
    val channelName: String,
    val channelDescription: String,
    val previousTrack: String,
    val play: String,
    val pause: String,
    val nextTrack: String,
)

private fun notificationStrings(language: String): NotificationStrings = when (language) {
    "de" -> NotificationStrings(
        "Wiedergabe", "Steuerung der lokalen Wiedergabe",
        "Vorheriger Titel", "Abspielen", "Pause", "Nächster Titel"
    )
    "cs" -> NotificationStrings(
        "Přehrávání", "Ovládání místního přehrávání",
        "Předchozí skladba", "Přehrát", "Pozastavit", "Další skladba"
    )
    "es" -> NotificationStrings(
        "Reproducción", "Control de la reproducción local",
        "Pista anterior", "Reproducir", "Pausa", "Pista siguiente"
    )
    "it" -> NotificationStrings(
        "Riproduzione", "Controllo della riproduzione locale",
        "Brano precedente", "Riproduci", "Pausa", "Brano successivo"
    )
    "fr" -> NotificationStrings(
        "Lecture", "Contrôle de la lecture locale",
        "Piste précédente", "Lire", "Pause", "Piste suivante"
    )
    else -> NotificationStrings(
        "Playback", "Control local playback",
        "Previous track", "Play", "Pause", "Next track"
    )
}

/**
 * Shared link between the Flutter side ([MainActivity]), the notification
 * service and the media session. All of them run in the same process.
 */
object MediaNotificationBridge {
    /** Channel back to Dart; null while no Flutter engine is attached. */
    var channel: MethodChannel? = null

    /** Latest state sent by Dart. */
    var state: MediaNotificationState? = null

    /**
     * Sends a control command (`toggle`, `play`, `pause`, `next`, `previous`,
     * `stop`, `duck`, `unduck`, `seek`) to Dart. Playback state lives in Dart,
     * so the buttons only ask Dart to act; Dart answers with a new [state]
     * and an update. `seek` carries the target position in milliseconds.
     */
    fun sendCommand(command: String, positionMs: Long? = null) {
        val channel = channel ?: return
        val payload = HashMap<String, Any?>()
        payload["command"] = command
        if (positionMs != null) payload["positionMs"] = positionMs
        Handler(Looper.getMainLooper()).post {
            try {
                channel.invokeMethod("onCommand", payload)
            } catch (_: Exception) {
                // The engine is gone; the service stops itself in that case.
            }
        }
    }
}

/**
 * Foreground service that keeps local playback alive in the background and
 * shows the media notification with previous, play/pause and next. It also
 * handles the phone's audio rules: calls, navigation and other apps pause or
 * duck MyCadence, and unplugging headphones pauses playback.
 */
class MediaPlaybackService : Service() {
    private lateinit var session: MediaSession
    private var foregroundStarted = false
    private var lastCoverPath: String? = null
    private var lastCover: Bitmap? = null

    private val audioManager by lazy {
        getSystemService(Context.AUDIO_SERVICE) as AudioManager
    }
    private var focusRequest: AudioFocusRequest? = null
    private var hasFocus = false
    private var focusLostTransient = false
    private var resumeOnFocusGain = false
    private var ducked = false
    private var noisyRegistered = false

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS -> {
                // Another app took over for good (for example Spotify).
                focusLostTransient = false
                resumeOnFocusGain = false
                hasFocus = false
                if (MediaNotificationBridge.state?.playing == true) {
                    MediaNotificationBridge.sendCommand("pause")
                }
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                // A call or another short interruption: pause and resume later.
                // Only while playing; an idle MyCadence just ignores the event.
                if (MediaNotificationBridge.state?.playing == true) {
                    focusLostTransient = true
                    resumeOnFocusGain = true
                    MediaNotificationBridge.sendCommand("pause")
                }
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                // Navigation prompts and short sounds: just turn MyCadence down.
                if (MediaNotificationBridge.state?.playing == true && !ducked) {
                    ducked = true
                    MediaNotificationBridge.sendCommand("duck")
                }
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                focusLostTransient = false
                if (ducked) {
                    ducked = false
                    MediaNotificationBridge.sendCommand("unduck")
                }
                if (resumeOnFocusGain) {
                    resumeOnFocusGain = false
                    if (MediaNotificationBridge.state?.playing != true) {
                        MediaNotificationBridge.sendCommand("play")
                    }
                }
            }
        }
    }

    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != AudioManager.ACTION_AUDIO_BECOMING_NOISY) return
            // Headphones or a Bluetooth speaker were unplugged: do not play
            // out of the phone speaker by surprise.
            if (MediaNotificationBridge.state?.playing == true) {
                MediaNotificationBridge.sendCommand("pause")
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
        createChannel(MediaNotificationBridge.state?.language ?: "en")
        session = MediaSession(this, "MyCadence").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() = MediaNotificationBridge.sendCommand("play")
                override fun onPause() = MediaNotificationBridge.sendCommand("pause")
                override fun onSkipToNext() = MediaNotificationBridge.sendCommand("next")
                override fun onSkipToPrevious() = MediaNotificationBridge.sendCommand("previous")
                override fun onStop() = MediaNotificationBridge.sendCommand("stop")
                override fun onSeekTo(pos: Long) =
                    MediaNotificationBridge.sendCommand("seek", pos)
            })
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_UPDATE -> {
                val state = MediaNotificationBridge.state
                if (state == null) {
                    stopPlayback()
                    return START_NOT_STICKY
                }
                show(state)
            }
            ACTION_TOGGLE -> MediaNotificationBridge.sendCommand("toggle")
            ACTION_PLAY -> MediaNotificationBridge.sendCommand("play")
            ACTION_PAUSE -> MediaNotificationBridge.sendCommand("pause")
            ACTION_NEXT -> MediaNotificationBridge.sendCommand("next")
            ACTION_PREVIOUS -> MediaNotificationBridge.sendCommand("previous")
            ACTION_STOP -> MediaNotificationBridge.sendCommand("stop")
            ACTION_DISMISS -> stopPlayback()
            else -> if (MediaNotificationBridge.state == null) {
                stopPlayback()
                return START_NOT_STICKY
            }
        }
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        if (instance === this) instance = null
        releaseFocus()
        if (noisyRegistered) {
            try {
                unregisterReceiver(noisyReceiver)
            } catch (_: Exception) {
                // Already unregistered.
            }
            noisyRegistered = false
        }
        session.isActive = false
        session.release()
        super.onDestroy()
    }

    private fun createChannel(language: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        // Creating the channel again with the same id updates its name and
        // description, so they follow the app language chosen in the settings.
        val text = notificationStrings(language)
        val channel = NotificationChannel(
            CHANNEL_ID,
            text.channelName,
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = text.channelDescription
            setShowBadge(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        manager.createNotificationChannel(channel)
    }

    /** Posts the notification and keeps the service in the foreground. */
    private fun show(state: MediaNotificationState) {
        createChannel(state.language)
        val text = notificationStrings(state.language)
        updateFocusForState(state.playing)
        val notification = buildNotification(state)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            foregroundStarted = true
        } catch (_: Exception) {
            // Android may refuse a foreground start from the background; the
            // notification is optional and playback keeps running.
        }
        updateSession(state)
    }

    /** Asks for audio focus while playing and gives it back when paused. */
    private fun updateFocusForState(playing: Boolean) {
        if (playing) {
            requestFocus()
            registerNoisyReceiver()
        } else if (!focusLostTransient) {
            // A pause caused by a call keeps focus so playback can resume.
            releaseFocus()
        }
    }

    private fun requestFocus() {
        if (hasFocus) return
        val result = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = focusRequest ?: AudioFocusRequest.Builder(
                AudioManager.AUDIOFOCUS_GAIN
            )
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                .setOnAudioFocusChangeListener(focusListener)
                .setWillPauseWhenDucked(false)
                .build()
                .also { focusRequest = it }
            audioManager.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(
                focusListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN
            )
        }
        hasFocus = result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    private fun releaseFocus() {
        if (hasFocus) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
            } else {
                @Suppress("DEPRECATION")
                audioManager.abandonAudioFocus(focusListener)
            }
            hasFocus = false
        }
        focusLostTransient = false
        resumeOnFocusGain = false
        if (ducked) {
            ducked = false
            MediaNotificationBridge.sendCommand("unduck")
        }
    }

    private fun registerNoisyReceiver() {
        if (noisyRegistered) return
        try {
            val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(noisyReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(noisyReceiver, filter)
            }
            noisyRegistered = true
        } catch (_: Exception) {
            // Without the receiver playback still works.
        }
    }

    private fun buildNotification(state: MediaNotificationState): Notification {
        val text = notificationStrings(state.language)
        val openApp = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        builder
            .setSmallIcon(R.drawable.ic_stat_mycadence)
            .setContentTitle(state.title)
            .setContentText(state.artist)
            .setSubText(state.album.takeIf { it.isNotEmpty() && it != state.artist })
            .setContentIntent(openApp)
            .setShowWhen(false)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(state.playing)
            // Swiping the paused notification away stops the service quietly.
            .setDeleteIntent(actionIntent(ACTION_DISMISS, REQUEST_DISMISS))
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(session.sessionToken)
                    .setShowActionsInCompactView(0, 1, 2)
            )
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_media_previous,
                    text.previousTrack,
                    actionIntent(ACTION_PREVIOUS, REQUEST_PREVIOUS)
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    if (state.playing) android.R.drawable.ic_media_pause
                    else android.R.drawable.ic_media_play,
                    if (state.playing) text.pause else text.play,
                    actionIntent(ACTION_TOGGLE, REQUEST_TOGGLE)
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_media_next,
                    text.nextTrack,
                    actionIntent(ACTION_NEXT, REQUEST_NEXT)
                ).build()
            )
        val cover = coverBitmap(state.coverPath)
        if (cover != null) builder.setLargeIcon(cover)
        return builder.build()
    }

    /** Keeps the system media controls (lock screen, quick settings) in step. */
    private fun updateSession(state: MediaNotificationState) {
        val actions = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SEEK_TO or
            PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_SKIP_TO_PREVIOUS or
            PlaybackState.ACTION_STOP
        val duration = state.durationMs.coerceAtLeast(0L)
        val position = if (duration > 0L) {
            state.positionMs.coerceIn(0L, duration)
        } else {
            state.positionMs.coerceAtLeast(0L)
        }
        session.setPlaybackState(
            PlaybackState.Builder()
                .setActions(actions)
                .setState(
                    if (state.playing) PlaybackState.STATE_PLAYING
                    else PlaybackState.STATE_PAUSED,
                    position,
                    // The speed lets the system move the progress bar by itself
                    // between updates.
                    if (state.playing) 1f else 0f
                )
                .build()
        )
        val metadata = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, state.title)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, state.artist)
            .putString(MediaMetadata.METADATA_KEY_ALBUM, state.album)
            .putLong(MediaMetadata.METADATA_KEY_DURATION, duration)
        val cover = coverBitmap(state.coverPath)
        if (cover != null) metadata.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, cover)
        session.setMetadata(metadata.build())
        session.isActive = true
    }

    /** Decodes the cover once per path, downscaled so the binder stays small. */
    private fun coverBitmap(path: String?): Bitmap? {
        if (path.isNullOrEmpty()) return null
        if (path == lastCoverPath) return lastCover
        lastCoverPath = path
        lastCover = try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
                null
            } else {
                var sample = 1
                while (bounds.outWidth / (sample * 2) >= 256 &&
                    bounds.outHeight / (sample * 2) >= 256
                ) {
                    sample *= 2
                }
                BitmapFactory.decodeFile(
                    path,
                    BitmapFactory.Options().apply { inSampleSize = sample }
                )
            }
        } catch (error: Exception) {
            null
        }
        return lastCover
    }

    private fun actionIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, MediaPlaybackService::class.java).setAction(action)
        return PendingIntent.getService(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun stopPlayback() {
        if (foregroundStarted) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            foregroundStarted = false
        }
        releaseFocus()
        session.isActive = false
        stopSelf()
    }

    companion object {
        const val CHANNEL_ID = "mycadence_playback"
        const val NOTIFICATION_ID = 43828

        const val ACTION_UPDATE = "de.mycadence.mycadence.action.UPDATE"
        const val ACTION_TOGGLE = "de.mycadence.mycadence.action.TOGGLE"
        const val ACTION_PLAY = "de.mycadence.mycadence.action.PLAY"
        const val ACTION_PAUSE = "de.mycadence.mycadence.action.PAUSE"
        const val ACTION_NEXT = "de.mycadence.mycadence.action.NEXT"
        const val ACTION_PREVIOUS = "de.mycadence.mycadence.action.PREVIOUS"
        const val ACTION_STOP = "de.mycadence.mycadence.action.STOP"
        const val ACTION_DISMISS = "de.mycadence.mycadence.action.DISMISS"

        private const val REQUEST_PREVIOUS = 1
        private const val REQUEST_TOGGLE = 2
        private const val REQUEST_NEXT = 3
        private const val REQUEST_DISMISS = 4

        /** The running service, or null when it is not started. */
        private var instance: MediaPlaybackService? = null

        /** Starts or updates the foreground service with the latest state. */
        fun update(context: Context, state: MediaNotificationState) {
            MediaNotificationBridge.state = state
            val running = instance
            if (running != null) {
                // Already running (also while the app is in the background):
                // refresh in place, no foreground-service start needed.
                Handler(Looper.getMainLooper()).post {
                    if (instance === running) running.show(state)
                }
                return
            }
            val intent = Intent(context, MediaPlaybackService::class.java)
                .setAction(ACTION_UPDATE)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (_: Exception) {
                // Android restricts foreground-service starts from the
                // background; the next update from the app tries again.
            }
        }

        /** Stops the service and removes the notification. */
        fun stop(context: Context) {
            instance = null
            MediaNotificationBridge.state = null
            context.stopService(Intent(context, MediaPlaybackService::class.java))
        }
    }
}
