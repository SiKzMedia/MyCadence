package de.mycadence.mycadence

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import java.util.Locale

/** Lets [MainActivity] continue once the capture foreground service runs. */
object AudioCaptureBridge {
    var onStarted: (() -> Unit)? = null
    var onFailed: (() -> Unit)? = null
}

/**
 * Foreground service of type `mediaProjection`. Android 14 and newer require
 * it before the app opens the audio playback capture with a MediaProjection.
 * It only runs while the Now Playing pulse analyses audio.
 */
class AudioCaptureService : Service() {
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val text = notificationText()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channel = NotificationChannel(
                CHANNEL_ID,
                text.first,
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = text.second
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        }
        val notification = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
            .setSmallIcon(R.drawable.ic_stat_mycadence)
            .setContentTitle(text.first)
            .setContentText(text.second)
            .setOngoing(true)
            .setShowWhen(false)
            .setOnlyAlertOnce(true)
            .build()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: Exception) {
            // Without the foreground service Android will refuse the capture.
            AudioCaptureBridge.onStarted = null
            val failed = AudioCaptureBridge.onFailed
            AudioCaptureBridge.onFailed = null
            failed?.invoke()
            stopSelf()
            return START_NOT_STICKY
        }
        val callback = AudioCaptureBridge.onStarted
        AudioCaptureBridge.onStarted = null
        AudioCaptureBridge.onFailed = null
        callback?.invoke()
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun notificationText(): Pair<String, String> {
        return when (Locale.getDefault().language) {
            "de" -> "Audioanalyse" to "Misst die Musik für den Hintergrund-Puls"
            "cs" -> "Analýza zvuku" to "Měří hudbu pro pulz na pozadí"
            "es" -> "Análisis de audio" to "Mide la música para el pulso de fondo"
            "it" -> "Analisi audio" to "Misura la musica per il battito di sfondo"
            "fr" -> "Analyse audio" to "Mesure la musique pour la pulsation en fond"
            else -> "Audio analysis" to "Measures the music for the background pulse"
        }
    }

    companion object {
        const val CHANNEL_ID = "mycadence_audio_analysis"
        const val NOTIFICATION_ID = 43833

        /** Starts the foreground service. */
        fun start(context: Context) {
            val intent = Intent(context, AudioCaptureService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        /** Stops the foreground service and removes its notification. */
        fun stop(context: Context) {
            context.stopService(Intent(context, AudioCaptureService::class.java))
        }
    }
}
