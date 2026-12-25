package cn.renqing.renqing_app

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.speech.RecognizerIntent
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
    private var ttsInitDone = false
    private var ttsReady = false
    private var ttsInitError: String? = null
    private val pendingSpeaks = mutableListOf<Pair<String, MethodChannel.Result>>()

    private var pendingOcrResult: MethodChannel.Result? = null
    private var pendingVoiceResult: MethodChannel.Result? = null
    private var cameraFile: File? = null
    private val reqCamera = 1001
    private val reqGallery = 1002
    private val reqVoice = 1003

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        initTts()
    }

    private fun initTts() {
        try {
            tts?.stop()
            tts?.shutdown()
        } catch (_: Exception) {
        }
        ttsInitDone = false
        ttsReady = false
        ttsInitError = null
        tts = TextToSpeech(this) { status -> handleTtsInit(status) }
        // 某些机型初始化回调很慢或永不回调：最多等 3 秒，先把失败反馈给界面
        Handler(Looper.getMainLooper()).postDelayed({
            if (!ttsInitDone && pendingSpeaks.isNotEmpty()) {
                val list = pendingSpeaks.toList()
                pendingSpeaks.clear()
                val msg = "手机文字转语音没有响应，请检查系统设置的“文字转语音设置”"
                list.forEach { it.second.error("TTS_INIT_TIMEOUT", msg, null) }
            }
        }, 3000)
    }

    private fun handleTtsInit(status: Int) {
        if (ttsInitDone) return
        ttsInitDone = true
        val pending = pendingSpeaks.toList()
        pendingSpeaks.clear()
        if (status != TextToSpeech.SUCCESS) {
            ttsInitError = "手机文字转语音初始化失败，请在系统设置检查“首选引擎”是否启用"
            pending.forEach { it.second.error("TTS_INIT_FAIL", ttsInitError, null) }
            return
        }
        val engine = tts
        if (engine == null) {
            ttsInitError = "手机文字转语音不可用"
            pending.forEach { it.second.error("TTS_INIT_FAIL", ttsInitError, null) }
            return
        }
        var lang = try {
            engine.setLanguage(Locale.SIMPLIFIED_CHINESE)
        } catch (e: Exception) {
            TextToSpeech.LANG_NOT_SUPPORTED
        }
        if (lang == TextToSpeech.LANG_MISSING_DATA || lang == TextToSpeech.LANG_NOT_SUPPORTED) {
            // 退一步用系统语言（ColorOS 的讯飞引擎通常按系统语言提供中文语音）
            lang = try {
                engine.setLanguage(Locale.getDefault())
            } catch (e: Exception) {
                TextToSpeech.LANG_NOT_SUPPORTED
            }
        }
        if (lang == TextToSpeech.LANG_MISSING_DATA || lang == TextToSpeech.LANG_NOT_SUPPORTED) {
            ttsInitError = "手机文字转语音不支持中文，请在系统设置里启用中文语音"
            pending.forEach { it.second.error("TTS_LANG_FAIL", ttsInitError, null) }
            return
        }
        ttsReady = true
        ttsInitError = null
        engine.setSpeechRate(0.9f)
        if (pending.isNotEmpty()) {
            pending.dropLast(1).forEach { it.second.success(null) }
            val last = pending.last()
            speakNow(last.first, last.second)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "renqing/native").setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val text = call.argument<String>("text") ?: ""
                    if (text.isBlank()) result.success(null) else speak(text, result)
                }
                "recognizeText" -> {
                    val source = call.argument<String>("source") ?: "camera"
                    startRecognize(source, result)
                }
                "stopSpeak" -> {
                    tts?.stop()
                    result.success(null)
                }
                "voiceSearch" -> {
                    startVoiceSearch(result)
                }
                "exitApp" -> {
                    result.success(null)
                    finishAndRemoveTask()
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun speak(text: String, result: MethodChannel.Result) {
        if (!ttsInitDone) {
            pendingSpeaks.add(text to result)
            if (pendingSpeaks.size > 1) {
                val old = pendingSpeaks.removeAt(0)
                old.second.success(null)
            }
            return
        }
        val err = ttsInitError
        if (err != null || !ttsReady) {
            // 之前初始化失败（例如当时引擎没启用）：先登记本次请求，再重试初始化一次
            pendingSpeaks.add(text to result)
            initTts()
            return
        }
        speakNow(text, result)
    }

    private fun speakNow(text: String, result: MethodChannel.Result) {
        val engine = tts
        if (engine == null) {
            result.error("TTS_INIT_FAIL", "手机文字转语音不可用", null)
            return
        }
        engine.setSpeechRate(0.9f)
        val code = try {
            engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "renqing_${System.currentTimeMillis()}")
        } catch (e: Exception) {
            TextToSpeech.ERROR
        }
        if (code == TextToSpeech.SUCCESS) {
            result.success(null)
        } else {
            result.error("TTS_SPEAK_FAIL", "朗读失败，请检查手机文字转语音设置或媒体音量", null)
        }
    }

    private fun startVoiceSearch(result: MethodChannel.Result) {
        if (pendingVoiceResult != null) {
            result.error("BUSY", "正在语音识别中，请稍候", null)
            return
        }
        pendingVoiceResult = result
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, "zh-CN")
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, "zh-CN")
            putExtra(RecognizerIntent.EXTRA_PROMPT, "请说姓名，比如：张三")
        }
        try {
            startActivityForResult(intent, reqVoice)
        } catch (e: Exception) {
            pendingVoiceResult = null
            result.error("NO_SPEECH", "当前手机没有可用的语音识别，请手动输入姓名", e.message)
        }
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
        if (requestCode == reqVoice) {
            val result = pendingVoiceResult ?: return
            pendingVoiceResult = null
            if (resultCode != RESULT_OK) {
                result.success(null)
                return
            }
            val texts = data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
            result.success(texts?.firstOrNull()?.trim() ?: "")
            return
        }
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
        pendingSpeaks.clear()
        tts?.stop()
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }
}
