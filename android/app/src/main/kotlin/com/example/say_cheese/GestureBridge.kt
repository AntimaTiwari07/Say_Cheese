// android/app/src/main/kotlin/com/example/say_cheese/GestureBridge.kt

package com.example.say_cheese

import android.content.Context
import android.graphics.Bitmap
import androidx.annotation.NonNull
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.core.ImageProcessingOptions
import com.google.mediapipe.tasks.vision.gesturerecognizer.GestureRecognizer
import com.google.mediapipe.tasks.vision.gesturerecognizer.GestureRecognizerResult
import com.google.mediapipe.tasks.components.containers.NormalizedLandmark
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.sqrt

class GestureBridge(private val context: Context) : MethodChannel.MethodCallHandler {

    private var recognizer: GestureRecognizer? = null
    private var currentDetectionConfidence = 0.4f
    private var currentTrackingConfidence = 0.4f
    private var currentPresenceConfidence = 0.4f

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "initialize" -> {
                try {
                    // Initialize with defaults first
                    initRecognizer(0.4f, 0.4f, 0.4f)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("INIT_FAILED", e.message, null)
                }
            }
            "classifyFrame" -> {
                try {
                    val gesture = classify(call)
                    result.success(gesture)
                } catch (e: Exception) {
                    result.error("CLASSIFY_FAILED", e.message, null)
                }
            }
            "dispose" -> {
                recognizer?.close()
                recognizer = null
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun initRecognizer(detectionConf: Float, trackingConf: Float, presenceConf: Float) {
        if (recognizer != null && 
            detectionConf == currentDetectionConfidence && 
            trackingConf == currentTrackingConfidence && 
            presenceConf == currentPresenceConfidence) {
            return
        }

        recognizer?.close()
        currentDetectionConfidence = detectionConf
        currentTrackingConfidence = trackingConf
        currentPresenceConfidence = presenceConf

        val baseOptions = BaseOptions.builder()
            .setModelAssetPath("gesture_recognizer.task")
            .build()
        val options = GestureRecognizer.GestureRecognizerOptions.builder()
            .setBaseOptions(baseOptions)
            .setRunningMode(RunningMode.VIDEO)
            .setMinHandDetectionConfidence(detectionConf)
            .setMinTrackingConfidence(trackingConf)
            .setMinHandPresenceConfidence(presenceConf)
            .build()
        recognizer = GestureRecognizer.createFromOptions(context, options)
    }

    private fun classify(call: MethodCall): String? {
        val detectionConf = call.argument<Double>("minHandDetectionConfidence")?.toFloat() ?: 0.4f
        val trackingConf = call.argument<Double>("minHandTrackingConfidence")?.toFloat() ?: 0.4f
        val presenceConf = call.argument<Double>("minPresenceConfidence")?.toFloat() ?: 0.4f
        
        initRecognizer(detectionConf, trackingConf, presenceConf)
        val rec = recognizer ?: throw IllegalStateException("Recognizer not initialized")

        val y = call.argument<ByteArray>("y")!!
        val u = call.argument<ByteArray>("u")!!
        val v = call.argument<ByteArray>("v")!!
        val width = call.argument<Int>("width")!!
        val height = call.argument<Int>("height")!!
        val yRowStride = call.argument<Int>("yRowStride")!!
        val uvRowStride = call.argument<Int>("uvRowStride") ?: 0
        val uvPixelStride = call.argument<Int>("uvPixelStride") ?: 1
        val rotationDegrees = call.argument<Int>("rotationDegrees") ?: 0
        val timestamp = call.argument<Number>("timestamp")!!.toLong()

        val bitmap = yuv420ToBitmap(y, u, v, width, height, yRowStride, uvRowStride, uvPixelStride)
        val mpImage = BitmapImageBuilder(bitmap).build()

        val imageProcessingOptions = ImageProcessingOptions.builder()
            .setRotationDegrees(rotationDegrees)
            .build()

        val res: GestureRecognizerResult = rec.recognizeForVideo(mpImage, imageProcessingOptions, timestamp)
        
        // 1. Try to get default MediaPipe classification result
        val gestures = res.gestures()
        if (gestures.isNotEmpty() && gestures[0].isNotEmpty()) {
            val category = gestures[0][0].categoryName()
            if (category != "None" && category.isNotEmpty()) {
                return category
            }
        }

        // 2. Fallback to Geometric Landmark Classifier
        val landmarkList = res.landmarks()
        if (landmarkList.isNotEmpty() && landmarkList[0].isNotEmpty()) {
            val hand = landmarkList[0]
            if (hand.size >= 21) {
                return classifyGeometrically(hand)
            }
        }

        return null
    }

    private fun dist(a: NormalizedLandmark, b: NormalizedLandmark): Float {
        val dx = a.x() - b.x()
        val dy = a.y() - b.y()
        val dz = a.z() - b.z()
        return sqrt((dx * dx + dy * dy + dz * dz).toDouble()).toFloat()
    }

    private fun classifyGeometrically(hand: List<NormalizedLandmark>): String? {
        val wrist = hand[0]
        val thumbMcp = hand[2]
        val thumbTip = hand[4]
        val indexMcp = hand[5]
        val indexPip = hand[6]
        val indexTip = hand[8]
        val middleMcp = hand[9]
        val middlePip = hand[10]
        val middleTip = hand[12]
        val ringMcp = hand[13]
        val ringPip = hand[14]
        val ringTip = hand[16]
        val pinkyMcp = hand[17]
        val pinkyPip = hand[18]
        val pinkyTip = hand[20]

        // A finger is extended if tip is further from wrist than PIP joint
        val indexExtended = dist(wrist, indexTip) > dist(wrist, indexPip) * 1.05f
        val middleExtended = dist(wrist, middleTip) > dist(wrist, middlePip) * 1.05f
        val ringExtended = dist(wrist, ringTip) > dist(wrist, ringPip) * 1.05f
        val pinkyExtended = dist(wrist, pinkyTip) > dist(wrist, pinkyPip) * 1.05f
        
        // Thumb is extended if its tip is far from the middle knuckle (center of palm) compared to thumb knuckle
        val thumbExtended = dist(thumbTip, middleMcp) > dist(thumbMcp, middleMcp) * 1.15f

        return when {
            // Pointing Up: Index extended, others folded
            indexExtended && !middleExtended && !ringExtended && !pinkyExtended -> "Pointing_Up"
            
            // Thumb Up: Thumb extended, others folded
            thumbExtended && !indexExtended && !middleExtended && !ringExtended && !pinkyExtended -> "Thumb_Up"
            
            // I Love You: Thumb, Index, Pinky extended; Middle, Ring folded
            thumbExtended && indexExtended && pinkyExtended && !middleExtended && !ringExtended -> "ILoveYou"
            
            // Closed Fist: All folded
            !indexExtended && !middleExtended && !ringExtended && !pinkyExtended -> "Closed_Fist"
            
            else -> null
        }
    }

    /// Converts a YUV_420_888 camera frame straight to an ARGB_8888
    /// [Bitmap] for MediaPipe. The previous implementation packed the
    /// planes into NV21 and then ran them through `YuvImage.compressToJpeg`
    /// followed immediately by `BitmapFactory.decodeByteArray` just to get
    /// a `Bitmap` — i.e. a full JPEG *encode* (DCT + entropy coding) and
    /// *decode* pass on every single classified frame, purely to throw the
    /// compressed bytes away a few lines later. That's one of the most
    /// expensive things you can do to a CPU on a hot path and was almost
    /// certainly the single biggest contributor to jank/"buffering" while
    /// Gesture Camera was active. This does the YUV->RGB math directly, no
    /// codec involved.
    private fun yuv420ToBitmap(
        y: ByteArray, u: ByteArray, v: ByteArray,
        width: Int, height: Int, yRowStride: Int,
        uvRowStride: Int, uvPixelStride: Int
    ): Bitmap {
        val pixels = IntArray(width * height)
        for (row in 0 until height) {
            val yRowOffset = row * yRowStride
            val uvRowOffset = (row / 2) * uvRowStride
            var pixelIndex = row * width
            for (col in 0 until width) {
                val yValue = (y[yRowOffset + col].toInt() and 0xFF)
                val uvOffset = uvRowOffset + (col / 2) * uvPixelStride
                val uValue = if (uvOffset < u.size) (u[uvOffset].toInt() and 0xFF) - 128 else 0
                val vValue = if (uvOffset < v.size) (v[uvOffset].toInt() and 0xFF) - 128 else 0

                val r = (yValue + 1.370705f * vValue).toInt().coerceIn(0, 255)
                val g = (yValue - 0.337633f * uValue - 0.698001f * vValue).toInt().coerceIn(0, 255)
                val b = (yValue + 1.732446f * uValue).toInt().coerceIn(0, 255)

                pixels[pixelIndex++] = (0xFF shl 24) or (r shl 16) or (g shl 8) or b
            }
        }
        return Bitmap.createBitmap(pixels, width, height, Bitmap.Config.ARGB_8888)
    }
}
