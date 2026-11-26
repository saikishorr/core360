package com.core360.core360.workout

/**
 * Pure helpers for the workout player's cues (JVM unit-tested). The Dart player decides *when* a cue happens from wall-clock
 * timestamps; Android only plays it.
 */
object WorkoutCues {
    const val MAX_SPEECH_CHARS = 200

    private val WHITESPACE = Regex("[ \t\r\n]+")

    /** Tone for a countdown second: short beeps at 3-2-1, a long tone on 0 (transition); nothing otherwise. */
    fun beepFor(remainingSeconds: Int): Beep? = when (remainingSeconds) {
        3, 2, 1 -> Beep.SHORT
        0 -> Beep.LONG
        else -> null
    }

    /** Vibration pattern (off/on milliseconds) per transition kind. */
    fun vibrationFor(kind: String): LongArray = when (kind) {
        "work" -> longArrayOf(0, 120, 80, 120)
        "rest" -> longArrayOf(0, 300)
        "done" -> longArrayOf(0, 200, 100, 200, 100, 400)
        else -> longArrayOf(0, 80)
    }

    /** Text handed to the on-device TTS engine: printable characters only, trimmed and length-limited. */
    fun speechText(raw: String?): String? {
        val cleaned = raw.orEmpty().filter { !it.isISOControl() || it.isWhitespace() }.replace(WHITESPACE, " ").trim()
        return if (cleaned.isEmpty()) null else cleaned.take(MAX_SPEECH_CHARS)
    }

    enum class Beep(val durationMs: Int) { SHORT(150), LONG(450) }
}
