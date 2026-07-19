package com.example.say_cheese

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val binaryMessenger = flutterEngine.dartExecutor.binaryMessenger

        // Gesture classification does real decode + MediaPipe inference work
        // per call (see GestureBridge.classify). MethodChannels dispatch on
        // the platform/UI thread by default, which would block camera
        // preview rendering, touch handling, and animations for the
        // duration of every single frame's inference — exactly the
        // "buffering"/stutter symptom this app was seeing. Running the
        // handler on a background TaskQueue (Flutter's supported mechanism
        // for expensive platform-channel work) keeps all of that off the
        // UI thread; GestureBridge itself has no UI-thread dependencies.
        val backgroundTaskQueue = binaryMessenger.makeBackgroundTaskQueue()
        MethodChannel(
            binaryMessenger,
            "say_cheese/gesture",
            StandardMethodCodec.INSTANCE,
            backgroundTaskQueue
        ).setMethodCallHandler(GestureBridge(this))

        SpeechBridge(binaryMessenger, this).register()
    }
}
