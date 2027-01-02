package de.mycadence.mycadence

import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.sqrt

/** One short analysis window of the audio output. Values are RMS from 0 to 1. */
data class AudioLevelFrame(val level: Double, val bass: Double)

/**
 * Splits mono PCM samples into short windows and measures the full-band level
 * and the bass level (below about 140 Hz). Mirrors the Windows loopback
 * monitor (`windows/runner/audio_level_monitor.cpp`) so both systems send the
 * same kind of values to Dart. Kept free of Android APIs so it runs in JVM
 * unit tests.
 */
internal class AudioLevelFrames(
    sampleRate: Int,
    bassCutoffHz: Double = 140.0,
    windowsPerSecond: Int = 25,
) {
    private val windowSamples: Int = max(1, sampleRate / windowsPerSecond)
    private val alpha: Double = 1.0 - exp(-2.0 * PI * bassCutoffHz / sampleRate)
    private var low1 = 0.0
    private var low2 = 0.0
    private var sumAll = 0.0
    private var sumBass = 0.0
    private var fill = 0

    /** Adds one sample (-1..1) and returns a frame when a window is full. */
    fun add(sample: Double): AudioLevelFrame? {
        // Two cascaded low passes keep the bass band near the cutoff.
        low1 += alpha * (sample - low1)
        low2 += alpha * (low1 - low2)
        sumAll += sample * sample
        sumBass += low2 * low2
        fill++
        if (fill < windowSamples) return null
        val divisor = fill.toDouble()
        val frame = AudioLevelFrame(
            level = sqrt(sumAll / divisor),
            bass = sqrt(sumBass / divisor),
        )
        sumAll = 0.0
        sumBass = 0.0
        fill = 0
        return frame
    }

    /** Drops a partial window and the filter state. */
    fun reset() {
        low1 = 0.0
        low2 = 0.0
        sumAll = 0.0
        sumBass = 0.0
        fill = 0
    }
}
