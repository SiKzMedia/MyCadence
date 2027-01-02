package de.mycadence.mycadence

/** Texts of the short in-app notes shown before Android's capture prompts. */
internal data class CaptureNoteStrings(
    val audioTitle: String,
    val audioMessage: String,
    val screenTitle: String,
    val screenMessage: String,
    val continueLabel: String,
    val cancelLabel: String,
)

private val captureLanguages = setOf("en", "de", "cs", "es", "it", "fr")

/** Returns [raw] when it is an interface language MyCadence offers. */
internal fun normalizeCaptureLanguage(raw: String?): String? {
    val code = raw?.trim()?.lowercase() ?: return null
    return if (code in captureLanguages) code else null
}

/** Returns the note texts for [language]; other codes use English. */
internal fun captureNoteStrings(language: String): CaptureNoteStrings = when (language) {
    "de" -> CaptureNoteStrings(
        audioTitle = "Darf MyCadence dieses Telefon hören?",
        audioMessage = "Das Leuchten reagiert auf die Audio-Ausgabe dieses Telefons. " +
            "Android fragt dafür nach dem Mikrofonzugriff. Nichts wird aufgezeichnet oder gesendet.",
        screenTitle = "Bildschirmaufnahme erlauben?",
        screenMessage = "Android fragt nach einer Bildschirmaufnahme. MyCadence nutzt sie nur, " +
            "um die Audio-Ausgabe dieses Telefons zu hören. Nichts wird aufgezeichnet oder gesendet.",
        continueLabel = "Weiter",
        cancelLabel = "Nicht jetzt",
    )
    "cs" -> CaptureNoteStrings(
        audioTitle = "Smí MyCadence poslouchat tento telefon?",
        audioMessage = "Záře reaguje na zvuk, který tento telefon přehrává. Android se kvůli tomu " +
            "ptá na přístup k mikrofonu. Nic se nenahrává ani neodesílá.",
        screenTitle = "Povolit snímání obrazovky?",
        screenMessage = "Android se ptá na snímání obrazovky. MyCadence ho používá jen k poslechu " +
            "zvuku, který tento telefon přehrává. Nic se nenahrává ani neodesílá.",
        continueLabel = "Pokračovat",
        cancelLabel = "Teď ne",
    )
    "es" -> CaptureNoteStrings(
        audioTitle = "¿Permitir que MyCadence escuche este teléfono?",
        audioMessage = "El brillo reacciona al audio que reproduce este teléfono. Android pide " +
            "permiso al micrófono para esto. No se graba ni se envía nada.",
        screenTitle = "¿Permitir la captura de pantalla?",
        screenMessage = "Android pide capturar la pantalla. MyCadence solo la usa para escuchar " +
            "el audio que reproduce este teléfono. No se graba ni se envía nada.",
        continueLabel = "Continuar",
        cancelLabel = "Ahora no",
    )
    "it" -> CaptureNoteStrings(
        audioTitle = "Consentire a MyCadence di ascoltare questo telefono?",
        audioMessage = "Il bagliore reagisce all'audio riprodotto da questo telefono. Android " +
            "chiede il permesso al microfono per farlo. Nulla viene registrato o inviato.",
        screenTitle = "Consentire la cattura dello schermo?",
        screenMessage = "Android chiede di catturare lo schermo. MyCadence lo usa solo per " +
            "ascoltare l'audio riprodotto da questo telefono. Nulla viene registrato o inviato.",
        continueLabel = "Continua",
        cancelLabel = "Non ora",
    )
    "fr" -> CaptureNoteStrings(
        audioTitle = "Autoriser MyCadence à écouter ce téléphone ?",
        audioMessage = "La lueur réagit à l'audio diffusé par ce téléphone. Android demande " +
            "l'accès au micro pour cela. Rien n'est enregistré ni envoyé.",
        screenTitle = "Autoriser la capture d'écran ?",
        screenMessage = "Android demande à capturer l'écran. MyCadence l'utilise uniquement pour " +
            "écouter l'audio diffusé par ce téléphone. Rien n'est enregistré ni envoyé.",
        continueLabel = "Continuer",
        cancelLabel = "Pas maintenant",
    )
    else -> CaptureNoteStrings(
        audioTitle = "Let MyCadence hear this phone?",
        audioMessage = "The glow reacts to the audio this phone plays. Android asks for " +
            "microphone access for this. Nothing is recorded or sent.",
        screenTitle = "Allow screen capture?",
        screenMessage = "Android asks to capture the screen. MyCadence uses it only to hear the " +
            "audio this phone plays. Nothing is recorded or sent.",
        continueLabel = "Continue",
        cancelLabel = "Not now",
    )
}
