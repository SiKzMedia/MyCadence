package de.mycadence.mycadence

import android.annotation.SuppressLint
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.projection.MediaProjection
import android.os.Handler
import android.os.Looper
import kotlin.math.max

/**
 * Captures the audio other apps (and MyCadence) play through Android's
 * playback capture API and emits 40 ms level windows. The caller must hold the
 * RECORD_AUDIO permission and an active [MediaProjection].
 */
internal class AudioLevelCapture(
    private val onFrame: (AudioLevelFrame) -> Unit,
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var record: AudioRecord? = null
    private var thread: Thread? = null
    @Volatile
    private var running = false

    val isRunning: Boolean
        get() = running

    /** Starts capture with [projection]. Returns false when no capture starts. */
    @SuppressLint("MissingPermission") // The activity checks RECORD_AUDIO first.
    fun start(projection: MediaProjection): Boolean {
        stop()
        var sampleRate = 48000
        var audioRecord = createRecord(projection, sampleRate)
        if (audioRecord == null) {
            sampleRate = 44100
            audioRecord = createRecord(projection, sampleRate)
        }
        val record = audioRecord ?: return false
        if (record.state != AudioRecord.STATE_INITIALIZED) {
            record.release()
            return false
        }
        try {
            record.startRecording()
        } catch (_: Exception) {
            record.release()
            return false
        }
        this.record = record
        val frames = AudioLevelFrames(sampleRate)
        val buffer = ShortArray(max(sampleRate / 25, 1024))
        running = true
        thread = Thread({
            while (running) {
                val read = try {
                    record.read(buffer, 0, buffer.size)
                } catch (_: Exception) {
                    -1
                }
                if (read < 0) break
                if (read == 0) continue
                for (i in 0 until read) {
                    val frame = frames.add(buffer[i] / 32768.0) ?: continue
                    if (!running) break
                    mainHandler.post { if (running) onFrame(frame) }
                }
            }
        }, "MyCadenceAudioLevel").apply {
            isDaemon = true
            start()
        }
        return true
    }

    /** Stops capture and releases the audio record. */
    fun stop() {
        running = false
        val currentRecord = record
        record = null
        val currentThread = thread
        thread = null
        try {
            currentRecord?.stop()
        } catch (_: Exception) {
            // Already stopped.
        }
        if (currentThread != null && currentThread !== Thread.currentThread()) {
            try {
                currentThread.join(500)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
        }
        try {
            currentRecord?.release()
        } catch (_: Exception) {
            // Nothing to release.
        }
    }

    @SuppressLint("MissingPermission")
    private fun createRecord(projection: MediaProjection, sampleRate: Int): AudioRecord? {
        return try {
            val config = AudioPlaybackCaptureConfiguration.Builder(projection)
                .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                .addMatchingUsage(AudioAttributes.USAGE_GAME)
                .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
                .build()
            val format = AudioFormat.Builder()
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(sampleRate)
                .setChannelMask(AudioFormat.CHANNEL_IN_MONO)
                .build()
            val minBuffer = AudioRecord.getMinBufferSize(
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
            )
            if (minBuffer <= 0) return null
            val bufferBytes = max(minBuffer, (sampleRate / 25) * 2 * 2)
            AudioRecord.Builder()
                .setAudioFormat(format)
                .setBufferSizeInBytes(bufferBytes)
                .setAudioPlaybackCaptureConfig(config)
                .build()
        } catch (_: Exception) {
            null
        }
    }
}
