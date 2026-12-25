package cn.renqing.renqing_app

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Bundle
import android.provider.MediaStore
import android.speech.tts.TextToSpeech
import androidx.core.content.FileProvider
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale

class MainActivity : FlutterActivity() {
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var pendingSpeak: String? = null

    private var pendingOcrResult: MethodChannel.Result? = null
    private var cameraFile: File? = null
    private val reqCamera = 1001
    private val reqGallery = 1002

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        tts = TextToSpeech(this) { status ->
            if (status == TextToSpeech.SUCCESS) {
                tts?.language = Locale.SIMPLIFIED_CHINESE
                ttsReady = true
                pendingSpeak?.let { speakNow(it) }
                pendingSpeak = null
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "renqing/native").setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val text = call.argument<String>("text") ?: ""
                    if (text.isNotBlank()) speak(text)
                    result.success(null)
                }
                "recognizeText" -> {
                    val source = call.argument<String>("source") ?: "camera"
                    startRecognize(source, result)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun speak(text: String) {
        if (ttsReady) speakNow(text) else pendingSpeak = text
    }

    private fun speakNow(text: String) {
        tts?.setSpeechRate(0.9f)
        tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "renqing_${System.currentTimeMillis()}")
    }

    private fun startRecognize(source: String, result: MethodChannel.Result) {
        if (pendingOcrResult != null) {
            result.error("BUSY", "正在识别中，请稍候", null)
            return
        }
        pendingOcrResult = result
        val intent: Intent
        val req: Int
        if (source == "gallery") {
            intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                type = "image/*"
                addCategory(Intent.CATEGORY_OPENABLE)
            }
            req = reqGallery
        } else {
            val file = File(cacheDir, "ocr_${System.currentTimeMillis()}.jpg")
            cameraFile = file
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                putExtra(MediaStore.EXTRA_OUTPUT, uri)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            req = reqCamera
        }
        try {
            startActivityForResult(intent, req)
        } catch (e: Exception) {
            pendingOcrResult = null
            result.error("NO_APP", "没有找到可用的相机或相册应用", e.message)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != reqCamera && requestCode != reqGallery) return
        val result = pendingOcrResult ?: return
        pendingOcrResult = null
        if (resultCode != RESULT_OK) {
            result.success(null)
            return
        }
        val bitmap = try {
            if (requestCode == reqCamera) {
                val f = cameraFile
                if (f != null && f.exists()) decodeFileScaled(f.path) else null
            } else {
                data?.data?.let { decodeUriScaled(it) }
            }
        } catch (e: Exception) {
            null
        }
        if (bitmap == null) {
            result.error("READ_FAIL", "读取照片失败，请重试", null)
            return
        }
        recognize(bitmap, result)
    }

    private fun decodeFileScaled(path: String): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        val opts = BitmapFactory.Options().apply { inSampleSize = sampleScale(bounds.outWidth, bounds.outHeight) }
        return BitmapFactory.decodeFile(path, opts)
    }

    private fun decodeUriScaled(uri: Uri): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        val opts = BitmapFactory.Options().apply { inSampleSize = sampleScale(bounds.outWidth, bounds.outHeight) }
        return contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, opts) }
    }

    private fun sampleScale(w: Int, h: Int): Int {
        var scale = 1
        while (w / scale > 1800 || h / scale > 1800) scale *= 2
        return scale
    }

    private fun recognize(bitmap: Bitmap, result: MethodChannel.Result) {
        val recognizer = TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build())
        val image = InputImage.fromBitmap(bitmap, 0)
        recognizer.process(image)
            .addOnSuccessListener { text -> result.success(text.text) }
            .addOnFailureListener { e -> result.error("OCR_FAIL", e.message ?: "识别失败", null) }
            .addOnCompleteListener {
                recognizer.close()
                bitmap.recycle()
            }
    }

    override fun onDestroy() {
        tts?.stop()
        tts?.shutdown()
        super.onDestroy()
    }
}
