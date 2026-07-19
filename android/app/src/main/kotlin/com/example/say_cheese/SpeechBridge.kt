package com.example.say_cheese

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class SpeechBridge(messenger: BinaryMessenger, private val context: Context) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler, RecognitionListener {
    private val methodChannel = MethodChannel(messenger, "say_cheese/speech")
    private val eventChannel = EventChannel(messenger, "say_cheese/speech_events")
    private var events: EventChannel.EventSink? = null
    private var recognizer: SpeechRecognizer? = null
    private val handler = Handler(Looper.getMainLooper())
    private var keepListening = false
    // Try fully-local, on-device recognition first (works with no internet
    // and does not depend on being tethered to a PC). If the device has no
    // offline language pack installed, Android reports ERROR_CLIENT/
    // ERROR_SERVER almost immediately — in that case we transparently retry
    // once with the cloud recognizer so voice capture still works.
    private var preferOffline = true
    private var offlineRetryUsed = false

    // Continuous-listening resilience: a single dropped frame, a busy
    // recognizer, or a transient network blip should never permanently
    // stop the mic — only a *sustained* run of failures (or a permission
    // problem, which no amount of retrying fixes) should surface as an
    // error and stop the session.
    private var consecutiveErrors = 0
    private val maxConsecutiveErrors = 6
    private var lastResultAt = 0L

    fun register() {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, eventSink: EventChannel.EventSink) { events = eventSink }
    override fun onCancel(arguments: Any?) { events = null }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> result.success(SpeechRecognizer.isRecognitionAvailable(context))
            "startListening" -> {
                if (!SpeechRecognizer.isRecognitionAvailable(context)) {
                    result.error("unavailable", "Android speech recognition is unavailable.", null)
                } else {
                    keepListening = true
                    preferOffline = true
                    offlineRetryUsed = false
                    consecutiveErrors = 0
                    startListening()
                    result.success(null)
                }
            }
            "stopListening" -> { keepListening = false; recognizer?.stopListening(); result.success(null) }
            "cancel" -> { keepListening = false; recognizer?.cancel(); result.success(null) }
            else -> result.notImplemented()
        }
    }

    private fun startListening() {
        recognizer?.destroy()
        recognizer = SpeechRecognizer.createSpeechRecognizer(context).also { it.setRecognitionListener(this) }
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            // Ask for a couple of alternates plus per-alternate confidence
            // so low-confidence noise/mumbling can be filtered on the Dart
            // side instead of blindly executing whatever came back first.
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 3)
            putExtra(RecognizerIntent.EXTRA_CONFIDENCE_SCORES, true)
            // Run fully on-device when the device has a local speech model
            // installed (Settings > System > Languages > On-device recognition),
            // so voice capture keeps working with no internet and no PC.
            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, preferOffline)
            // Distant/quiet speech takes longer to register as "speech" and
            // trails off more gradually than a close-up mic — give the
            // recognizer more patience before it decides the user is done
            // or that nothing was said, instead of cutting it off early.
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_MINIMUM_LENGTH_MILLIS, 15000)
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 2500)
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, 2500)
        }
        recognizer?.startListening(intent)
    }

    override fun onResults(results: Bundle?) {
        consecutiveErrors = 0
        lastResultAt = System.currentTimeMillis()
        emitBestResult(results, true)
        finishWindow()
    }
    override fun onPartialResults(results: Bundle?) {
        emitBestResult(results, false)
    }
    private fun emitBestResult(bundle: Bundle?, isFinal: Boolean) {
        val candidates = bundle?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
        val text = candidates?.firstOrNull()?.trim()
        if (text.isNullOrEmpty()) return
        val scores = bundle.getFloatArray(SpeechRecognizer.CONFIDENCE_SCORES)
        val confidence = scores?.firstOrNull()?.toDouble()
        val payload = mutableMapOf<String, Any>("type" to "result", "text" to text, "isFinal" to isFinal)
        if (confidence != null) payload["confidence"] = confidence
        events?.success(payload)
    }
    override fun onEndOfSpeech() = Unit
    override fun onReadyForSpeech(params: Bundle?) = Unit
    override fun onBeginningOfSpeech() = Unit
    override fun onRmsChanged(rmsdB: Float) = Unit
    override fun onBufferReceived(buffer: ByteArray?) = Unit
    override fun onEvent(eventType: Int, params: Bundle?) = Unit
    override fun onError(error: Int) {
        if (error == SpeechRecognizer.ERROR_NO_MATCH || error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT) {
            // Nothing understood in this window — perfectly normal for
            // continuous, wake-word-free listening (silence, background
            // noise). Just open a fresh window, no error surfaced.
            finishWindow()
            return
        }

        // No on-device speech model installed on this device — silently
        // retry once with the standard (cloud) recognizer instead of
        // showing the user an error for something they can't fix mid-command.
        val offlineUnavailable = preferOffline &&
            !offlineRetryUsed &&
            (error == SpeechRecognizer.ERROR_CLIENT || error == SpeechRecognizer.ERROR_SERVER ||
                error == SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE ||
                error == SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED)
        if (offlineUnavailable) {
            offlineRetryUsed = true
            preferOffline = false
            if (keepListening) startListening()
            return
        }

        // A permission problem can never be fixed by retrying — surface it
        // immediately rather than burning through the retry budget.
        if (error == SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS) {
            events?.success(mapOf("type" to "error", "message" to errorMessage(error)))
            keepListening = false
            return
        }

        // Everything else (audio glitches, recognizer busy, network blips,
        // server hiccups) is treated as transient: keep the continuous
        // session alive and just reopen a new listening window, the same
        // way a no-match/timeout is handled above. Only give up and surface
        // an error after several of these happen back-to-back with no
        // successful result in between, so a genuinely broken mic/device
        // still tells the user instead of silently spinning forever.
        consecutiveErrors += 1
        if (keepListening && consecutiveErrors < maxConsecutiveErrors) {
            // Small growing backoff so a persistently busy recognizer
            // doesn't hammer restart in a tight loop.
            val backoffMs = (150L * consecutiveErrors).coerceAtMost(2000L)
            handler.postDelayed({ if (keepListening) startListening() }, backoffMs)
            return
        }

        events?.success(mapOf("type" to "error", "message" to errorMessage(error)))
        keepListening = false
    }

    private fun finishWindow() {
        if (!keepListening) {
            events?.success(mapOf("type" to "done"))
            return
        }
        handler.postDelayed({
            if (keepListening) startListening()
        }, 150)
    }
    private fun errorMessage(error: Int) = when (error) {
        SpeechRecognizer.ERROR_AUDIO -> "Microphone audio error."
        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Microphone permission is required for voice commands."
        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "Speech service network error."
        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "Speech recognizer is busy. Please try again."
        SpeechRecognizer.ERROR_SERVER -> "Speech recognition service error."
        else -> "Speech recognition failed."
    }
}
