package de.mycadence.mycadence

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.sin

class AudioLevelFramesTest {
    @Test
    fun emitsOneFramePerWindowWithRmsLevel() {
        val frames = AudioLevelFrames(sampleRate = 1000, windowsPerSecond = 25)
        for (i in 0 until 39) {
            assertNull(frames.add(0.5))
        }
        val frame = frames.add(0.5)!!
        assertEquals(0.5, frame.level, 0.0001)
        // The bass filter starts empty, so the bass band is lower at first.
        assertTrue(frame.bass < frame.level)

        // The next window is independent again.
        var next: AudioLevelFrame? = null
        for (i in 0 until 40) {
            next = frames.add(0.5)
        }
        assertEquals(0.5, next!!.level, 0.0001)
    }

    @Test
    fun silenceProducesZeroLevels() {
        val frames = AudioLevelFrames(sampleRate = 1000)
        var last: AudioLevelFrame? = null
        for (i in 0 until 200) {
            last = frames.add(0.0) ?: last
        }
        assertEquals(0.0, last!!.level, 0.0)
        assertEquals(0.0, last.bass, 0.0)
    }

    @Test
    fun splitsBassBelowTheCutoffFromHigherTones() {
        val sampleRate = 8000
        val window = sampleRate / 25
        fun measure(frequency: Double): AudioLevelFrame {
            val frames = AudioLevelFrames(sampleRate = sampleRate)
            var sumLevel = 0.0
            var sumBass = 0.0
            var count = 0
            // Skip the first window so the bass filter settles.
            for (i in 0 until window * 6) {
                val sample = 0.5 * sin(2.0 * PI * frequency * i / sampleRate)
                val frame = frames.add(sample)
                if (frame != null && i >= window * 2) {
                    sumLevel += frame.level
                    sumBass += frame.bass
                    count++
                }
            }
            return AudioLevelFrame(sumLevel / count, sumBass / count)
        }

        val low = measure(80.0)
        val high = measure(2000.0)
        assertEquals(0.5 / kotlin.math.sqrt(2.0), low.level, 0.03)
        assertEquals(low.level, high.level, 0.03)
        assertTrue(low.bass > high.bass * 3)
        assertTrue(high.bass < high.level * 0.3)
    }
}
