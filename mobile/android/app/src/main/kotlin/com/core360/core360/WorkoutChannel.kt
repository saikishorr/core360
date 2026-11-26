package com.core360.core360

import android.app.Activity
import android.content.Context
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.speech.tts.TextToSpeech
import android.view.WindowManager
import com.core360.core360.workout.WorkoutCues
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * Workout player cues: on-device text-to-speech, 3-2-1 beeps, vibration and keep-screen-on. Nothing leaves the device.
 * Channel `core360/workout`: speak · beep · vibrate · keepScreenOn · stop.
 */
class WorkoutChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var tone: ToneGenerator? = null

    init {
        MethodChannel(messenger, "core360/workout").setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    speak(call.argument<String>("text"))
                    result.success(null)
                }
                "beep" -> {
                    beep(call.argument<Int>("remaining") ?: 0)
                    result.success(null)
                }
                "vibrate" -> {
                    vibrate(call.argument<String>("kind") ?: "tick")
                    result.success(null)
                }
                "keepScreenOn" -> {
                    val on = call.argument<Boolean>("on") ?: false
                    activity.runOnUiThread {
                        if (on) activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        else activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(null)
                }
                "stop" -> {
                    tts?.stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun speak(raw: String?) {
        val text = WorkoutCues.speechText(raw) ?: return
        val engine = tts
        if (engine == null) {
            // Lazily bound to the device's own TTS engine; the first announcement is spoken once it is ready.
            tts = TextToSpeech(activity.applicationContext) { status ->
                ttsReady = status == TextToSpeech.SUCCESS
                if (ttsReady) {
                    tts?.language = Locale.getDefault()
                    tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "core360-workout")
                }
            }
            return
        }
        if (ttsReady) engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "core360-workout")
    }

    private fun beep(remaining: Int) {
        val b = WorkoutCues.beepFor(remaining) ?: return
        try {
            val gen = tone ?: ToneGenerator(AudioManager.STREAM_NOTIFICATION, 80).also { tone = it }
            gen.startTone(if (b == WorkoutCues.Beep.LONG) ToneGenerator.TONE_PROP_ACK else ToneGenerator.TONE_PROP_BEEP, b.durationMs)
        } catch (_: RuntimeException) {
            // Audio focus or hardware unavailable – the visual countdown still shows.
        }
    }

    private fun vibrate(kind: String) {
        val pattern = WorkoutCues.vibrationFor(kind)
        val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (activity.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            activity.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
        if (vibrator?.hasVibrator() != true) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createWaveform(pattern, -1))
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(pattern, -1)
        }
    }

    fun dispose() {
        tts?.shutdown()
        tts = null
        tone?.release()
        tone = null
    }
}
