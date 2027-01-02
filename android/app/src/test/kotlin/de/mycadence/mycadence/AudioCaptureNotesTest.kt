package de.mycadence.mycadence

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AudioCaptureNotesTest {
    @Test
    fun everyLanguageHasCompleteNotes() {
        for (language in listOf("en", "de", "cs", "es", "it", "fr")) {
            val notes = captureNoteStrings(language)
            val texts = listOf(
                notes.audioTitle,
                notes.audioMessage,
                notes.screenTitle,
                notes.screenMessage,
                notes.continueLabel,
                notes.cancelLabel,
            )
            for (text in texts) {
                assertTrue("$language: empty note text", text.isNotBlank())
            }
        }
    }

    @Test
    fun normalizesOnlySupportedLanguageCodes() {
        assertEquals("de", normalizeCaptureLanguage(" DE "))
        assertEquals("fr", normalizeCaptureLanguage("fr"))
        assertNull(normalizeCaptureLanguage("pt"))
        assertNull(normalizeCaptureLanguage(null))
    }

    @Test
    fun unknownLanguageFallsBackToEnglish() {
        assertEquals(captureNoteStrings("en"), captureNoteStrings("xx"))
    }
}
