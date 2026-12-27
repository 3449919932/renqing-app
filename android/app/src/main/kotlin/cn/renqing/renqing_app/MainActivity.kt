package cn.renqing.renqing_app

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.view.WindowManager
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
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.Base64
import java.util.Locale

class MainActivity : FlutterActivity() {
    companion object {
        private const val EXPECTED_RELEASE_CERT_SHA256 =
            "4fddd1cbbe57ff2f28e36d975bb77d11ed93a9306cef88c5f828c365e42e603e"
        private val ALLOWED_UPDATE_HOSTS = setOf(
            "gitee.com",
            "github.com",
            "objects.githubusercontent.com",
            "raw.githubusercontent.com",
            "cdn.jsdelivr.net"
        )
    }

    private var tts: TextToSpeech? = null
    private var ttsInitDone = false
    private var ttsReady = false
    private var ttsInitError: String? = null
    private var speechRate: Float = 1.0f
    private var speechPitch: Float = 1.0f
    private val pendingSpeaks = mutableListOf<Pair<String, MethodChannel.Result>>()

    private var pendingOcrResult: MethodChannel.Result? = null
    private var pendingVoiceResult: MethodChannel.Result? = null
    private var cameraFile: File? = null
    private val reqCamera = 1001
    private val reqGallery = 1002
    private val reqVoice = 1003
    private val reqPhotoCamera = 1004
    private val reqPhotoGallery = 1005
    private val reqPickFile = 1006
    private val reqVideoCamera = 1007
    private val reqVideoGallery = 1008
    private val reqNotifPerm = 2001
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingPhotoResult: MethodChannel.Result? = null
    private var pendingVideoResult: MethodChannel.Result? = null
    private var photoCameraFile: File? = null
    private var downloadProgressChannel: MethodChannel? = null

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
        downloadProgressChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "renqing/download_progress")
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "renqing/native").setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val text = call.argument<String>("text") ?: ""
                    speechRate = (call.argument<Number>("rate")?.toFloat() ?: 1.0f).coerceIn(0.6f, 1.4f)
                    speechPitch = (call.argument<Number>("pitch")?.toFloat() ?: 1.0f).coerceIn(0.8f, 1.2f)
                    if (text.isBlank()) result.success(null) else speak(text, result)
                }
                "setSpeechStyle" -> {
                    speechRate = (call.argument<Number>("rate")?.toFloat() ?: 1.0f).coerceIn(0.6f, 1.4f)
                    speechPitch = (call.argument<Number>("pitch")?.toFloat() ?: 1.0f).coerceIn(0.8f, 1.2f)
                    result.success(null)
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
                "scheduleReminder" -> {
                    val id = call.argument<String>("id") ?: ""
                    val title = call.argument<String>("title") ?: "人情簿回礼提醒"
                    val body = call.argument<String>("body") ?: "记得回礼"
                    val millis = call.argument<Number>("millis")?.toLong() ?: 0L
                    if (id.isNotEmpty() && millis > 0) {
                        ensureNotifPermission()
                        try {
                            ReminderScheduler.schedule(this, id, title, body, millis)
                        } catch (_: Exception) {
                        }
                    }
                    result.success(null)
                }
                "cancelReminder" -> {
                    val id = call.argument<String>("id") ?: ""
                    if (id.isNotEmpty()) {
                        try {
                            ReminderScheduler.cancel(this, id)
                        } catch (_: Exception) {
                        }
                    }
                    result.success(null)
                }
                "pickPhoto" -> {
                    val source = call.argument<String>("source") ?: "camera"
                    startPickPhoto(source, result)
                }
                "pickVideo" -> {
                    val source = call.argument<String>("source") ?: "gallery"
                    startPickVideo(source, result)
                }
                "shareText" -> {
                    val text = call.argument<String>("text") ?: ""
                    val subject = call.argument<String>("subject") ?: "人情簿"
                    shareText(text, subject, result)
                }
                "shareFile" -> {
                    val fileName = call.argument<String>("fileName") ?: "renqing.csv"
                    val content = call.argument<String>("content") ?: ""
                    val mime = call.argument<String>("mime") ?: "text/csv"
                    shareFile(fileName, content, mime, result)
                }
                "shareBytes" -> {
                    val fileName = call.argument<String>("fileName") ?: "renqing.bin"
                    val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                    val mime = call.argument<String>("mime") ?: "application/octet-stream"
                    shareBytes(fileName, bytes, mime, result)
                }
                "pickFile" -> {
                    pickFile(result)
                }
                "downloadAndInstall" -> {
                    val url = call.argument<String>("url") ?: ""
                    val sha = call.argument<String>("sha256") ?: ""
                    val fileName = call.argument<String>("fileName") ?: "renqing-update.apk"
                    downloadAndInstall(url, sha, fileName, result)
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
        engine.setSpeechRate((0.9f * speechRate).coerceIn(0.3f, 2.0f))
        engine.setPitch(speechPitch.coerceIn(0.5f, 2.0f))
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

    private fun ensureNotifPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            try {
                if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), reqNotifPerm)
                }
            } catch (_: Exception) {
            }
        }
    }

    private fun startPickPhoto(source: String, result: MethodChannel.Result) {
        if (pendingPhotoResult != null) {
            result.error("BUSY", "正在选择照片，请稍候", null)
            return
        }
        pendingPhotoResult = result
        val intent: Intent
        val req: Int
        if (source == "gallery") {
            intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                type = "image/*"
                addCategory(Intent.CATEGORY_OPENABLE)
            }
            req = reqPhotoGallery
        } else {
            val file = File(cacheDir, "credential_${System.currentTimeMillis()}.jpg")
            photoCameraFile = file
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                putExtra(MediaStore.EXTRA_OUTPUT, uri)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            req = reqPhotoCamera
        }
        try {
            startActivityForResult(intent, req)
        } catch (e: Exception) {
            pendingPhotoResult = null
            result.error("NO_APP", "没有找到可用的相机或相册应用", e.message)
        }
    }

    private fun startPickVideo(source: String, result: MethodChannel.Result) {
        if (pendingVideoResult != null) {
            result.error("BUSY", "正在选择视频，请稍候", null)
            return
        }
        pendingVideoResult = result
        val intent: Intent
        val req: Int
        if (source == "gallery") {
            intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                type = "video/*"
                addCategory(Intent.CATEGORY_OPENABLE)
            }
            req = reqVideoGallery
        } else {
            intent = Intent(MediaStore.ACTION_VIDEO_CAPTURE).apply {
                putExtra(MediaStore.EXTRA_VIDEO_QUALITY, 0)
                putExtra(MediaStore.EXTRA_DURATION_LIMIT, 15)
            }
            req = reqVideoCamera
        }
        try {
            startActivityForResult(intent, req)
        } catch (e: Exception) {
            pendingVideoResult = null
            result.error("NO_APP", "没有找到可用的相机或相册应用", e.message)
        }
    }

    private fun compressPhoto(bitmap: Bitmap): String {
        var bmp = bitmap
        val maxSide = maxOf(bmp.width, bmp.height)
        if (maxSide > 1000) {
            val scale = 1000f / maxSide
            val nw = maxOf(1, (bmp.width * scale).toInt())
            val nh = maxOf(1, (bmp.height * scale).toInt())
            bmp = Bitmap.createScaledBitmap(bmp, nw, nh, true)
        }
        val baos = java.io.ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.JPEG, 58, baos)
        val bytes = baos.toByteArray()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            return Base64.getEncoder().encodeToString(bytes)
        }
        return android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP)
    }

    private fun shareText(text: String, subject: String, result: MethodChannel.Result) {
        try {
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_SUBJECT, subject)
                putExtra(Intent.EXTRA_TEXT, text)
            }
            startActivity(Intent.createChooser(send, "分享到"))
            result.success(null)
        } catch (e: Exception) {
            result.error("SHARE_FAIL", "没有找到可用的分享应用", e.message)
        }
    }

    private fun shareFile(fileName: String, content: String, mime: String, result: MethodChannel.Result) {
        try {
            val dir = File(cacheDir, "exports")
            if (!dir.exists()) dir.mkdirs()
            val safeName = fileName.replace("/", "_").replace("\\", "_")
            val f = File(dir, safeName)
            f.writeText(content, Charsets.UTF_8)
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", f)
            val send = Intent(Intent.ACTION_SEND).apply {
                type = mime
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(send, "分享清单"))
            result.success(null)
        } catch (e: Exception) {
            result.error("SHARE_FAIL", "生成清单失败：${e.message ?: "未知错误"}", e.message)
        }
    }

    private fun shareBytes(fileName: String, bytes: ByteArray, mime: String, result: MethodChannel.Result) {
        try {
            val dir = File(cacheDir, "exports")
            if (!dir.exists()) dir.mkdirs()
            val safeName = fileName.replace("/", "_").replace("\\", "_")
            val f = File(dir, safeName)
            f.writeBytes(bytes)
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", f)
            val send = Intent(Intent.ACTION_SEND).apply {
                type = mime
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(send, "分享文件"))
            result.success(null)
        } catch (e: Exception) {
            result.error("SHARE_FAIL", "生成文件失败：${e.message ?: "未知错误"}", e.message)
        }
    }

    private fun pickFile(result: MethodChannel.Result) {
        pendingPickResult?.success(null)
        pendingPickResult = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
            }
            startActivityForResult(intent, reqPickFile)
        } catch (e: Exception) {
            pendingPickResult = null
            result.error("PICK_FAIL", "没有找到文件选择器：${e.message}", e.message)
        }
    }

    private fun sha256Of(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buf = ByteArray(8192)
            while (true) {
                val n = input.read(buf)
                if (n <= 0) break
                md.update(buf, 0, n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    private fun sha256CertBytes(bytes: ByteArray): String {
        val md = MessageDigest.getInstance("SHA-256")
        return md.digest(bytes).joinToString("") { "%02x".format(it) }
    }

    private fun apkSignerSha256(apkFile: File): String? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val info = packageManager.getPackageArchiveInfo(
                    apkFile.absolutePath,
                    PackageManager.GET_SIGNING_CERTIFICATES
                ) ?: return null
                val signers = info.signingInfo?.apkContentsSigners ?: return null
                if (signers.isEmpty()) return null
                sha256CertBytes(signers[0].toByteArray())
            } else {
                @Suppress("DEPRECATION")
                val info = packageManager.getPackageArchiveInfo(
                    apkFile.absolutePath,
                    PackageManager.GET_SIGNATURES
                ) ?: return null
                @Suppress("DEPRECATION")
                val sigs = info.signatures ?: return null
                if (sigs.isEmpty()) return null
                sha256CertBytes(sigs[0].toByteArray())
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun setKeepScreenOn(enabled: Boolean) {
        runOnUiThread {
            try {
                if (enabled) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
            } catch (_: Exception) {
            }
        }
    }

    private fun downloadAndInstall(url: String, expectedSha: String, fileName: String, result: MethodChannel.Result) {
        if (url.isBlank()) {
            result.error("BAD_URL", "更新地址为空", null)
            return
        }
        if (expectedSha.isBlank()) {
            result.error("BAD_SHA", "更新信息缺少校验值，已拒绝下载", null)
            return
        }
        val startUri = Uri.parse(url)
        if (startUri.scheme != "https" || startUri.host?.lowercase() !in ALLOWED_UPDATE_HOSTS) {
            result.error("BAD_URL", "更新地址不在受信任列表中，已拒绝下载", null)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            try {
                val intent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                result.error("NEED_PERMISSION", "请先打开“允许安装未知应用”开关，返回后再点一次“立即更新”", null)
            } catch (e: Exception) {
                result.error("NEED_PERMISSION", "请在系统设置里允许本应用安装未知应用，再点一次“立即更新”", e.message)
            }
            return
        }
        setKeepScreenOn(true)
        Thread {
            var outFile: File? = null
            fun reportProgress(received: Long, total: Long) {
                val ch = downloadProgressChannel ?: return
                runOnUiThread {
                    try {
                        ch.invokeMethod("progress", mapOf("received" to received, "total" to total))
                    } catch (_: Exception) {
                    }
                }
            }
            try {
                val safeName = fileName.replace("/", "_").replace("\\", "_")
                val target = File(cacheDir, safeName)
                outFile = target
                try {
                    cacheDir.listFiles()?.forEach { f ->
                        if (f.isFile && f.name != safeName && f.name.startsWith("renqing-android-") && f.name.endsWith(".apk")) {
                            f.delete()
                        }
                    }
                } catch (_: Exception) {
                }
                var current = URL(url)
                var conn: HttpURLConnection? = null
                var redirects = 0
                while (redirects < 8) {
                    conn = (current.openConnection() as HttpURLConnection).apply {
                        instanceFollowRedirects = false
                        connectTimeout = 20000
                        readTimeout = 30000
                        setRequestProperty("User-Agent", "renqing-app")
                        setRequestProperty("Accept-Encoding", "identity")
                        setRequestProperty("Connection", "close")
                    }
                    val code = conn.responseCode
                    if (code in 300..399) {
                        val loc = conn.getHeaderField("Location")
                        conn.disconnect()
                        if (loc.isNullOrBlank()) throw Exception("下载地址跳转失败")
                        val nextUrl = URL(current, loc)
                        val nextUri = Uri.parse(nextUrl.toString())
                        if (nextUri.scheme != "https" || nextUri.host?.lowercase() !in ALLOWED_UPDATE_HOSTS) {
                            throw Exception("下载跳转地址不受信任，已中断")
                        }
                        current = nextUrl
                        redirects++
                        continue
                    }
                    if (code != 200) throw Exception("下载失败（HTTP $code）")
                    break
                }
                val c = conn ?: throw Exception("无法连接下载服务器")
                val totalBytes = c.getHeaderField("Content-Length")?.toLongOrNull() ?: -1L
                reportProgress(0L, totalBytes)
                var received = 0L
                var lastReport = 0L
                val buf = ByteArray(64 * 1024)
                c.inputStream.use { input ->
                    target.outputStream().use { output ->
                        while (true) {
                            val n = input.read(buf)
                            if (n <= 0) break
                            output.write(buf, 0, n)
                            received += n
                            val now = System.currentTimeMillis()
                            if (now - lastReport >= 200 || (totalBytes > 0 && received >= totalBytes)) {
                                lastReport = now
                                reportProgress(received, totalBytes)
                            }
                        }
                        output.flush()
                    }
                }
                c.disconnect()
                reportProgress(received, totalBytes)
                if (totalBytes > 0 && received < totalBytes) {
                    target.delete()
                    throw Exception("下载中断，已下载 ${received * 100 / totalBytes}%，请重试")
                }
                if (target.length() < 1024) {
                    throw Exception("下载的安装包不完整")
                }
                val actual = sha256Of(target)
                if (!actual.equals(expectedSha, ignoreCase = true)) {
                    target.delete()
                    throw Exception("安装包校验失败（SHA-256 不一致），已删除，请稍后重试")
                }
                val signer = apkSignerSha256(target)
                if (signer == null || !signer.equals(EXPECTED_RELEASE_CERT_SHA256, ignoreCase = true)) {
                    target.delete()
                    throw Exception("安装包签名校验失败（发布证书不一致），已拒绝安装")
                }
                runOnUiThread {
                    try {
                        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", target)
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        setKeepScreenOn(false)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("INSTALL_FAIL", "打开安装界面失败：${e.message}", null)
                    }
                }
            } catch (e: Exception) {
                try {
                    outFile?.delete()
                } catch (_: Exception) {
                }
                runOnUiThread {
                    val msg = if (e is java.net.SocketTimeoutException) {
                        "下载超时，请检查网络后重试"
                    } else {
                        e.message ?: "下载失败，请检查网络后重试"
                    }
                    setKeepScreenOn(false)
                    result.error("DOWNLOAD_FAIL", msg, null)
                }
            }
        }.start()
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
        if (requestCode == reqPhotoCamera || requestCode == reqPhotoGallery) {
            val result = pendingPhotoResult ?: return
            pendingPhotoResult = null
            if (resultCode != RESULT_OK) {
                result.success(null)
                return
            }
            val bitmap = try {
                if (requestCode == reqPhotoCamera) {
                    val f = photoCameraFile
                    if (f != null && f.exists()) {
                        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                        BitmapFactory.decodeFile(f.path, bounds)
                        val opts = BitmapFactory.Options().apply {
                            inSampleSize = sampleScale(bounds.outWidth, bounds.outHeight)
                        }
                        BitmapFactory.decodeFile(f.path, opts)
                    } else null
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
            try {
                val b64 = compressPhoto(bitmap)
                if (!bitmap.isRecycled) bitmap.recycle()
                result.success(b64)
            } catch (e: Exception) {
                result.error("COMPRESS_FAIL", "处理照片失败：${e.message}", null)
            }
            return
        }
        if (requestCode == reqVideoCamera || requestCode == reqVideoGallery) {
            val result = pendingVideoResult ?: return
            pendingVideoResult = null
            if (resultCode != RESULT_OK) {
                result.success(null)
                return
            }
            val uri = data?.data
            if (uri == null) {
                result.error("READ_FAIL", "没有选中视频", null)
                return
            }
            val mime = contentResolver.getType(uri) ?: "video/mp4"
            val ext = when {
                mime.contains("quicktime") -> "mov"
                mime.contains("3gpp") -> "3gp"
                mime.contains("mp4") -> "mp4"
                else -> "mp4"
            }
            Thread {
                try {
                    val dir = File(cacheDir, "album")
                    if (!dir.exists()) dir.mkdirs()
                    val out = File(dir, "pick_video_${System.currentTimeMillis()}.$ext")
                    contentResolver.openInputStream(uri)?.use { input ->
                        out.outputStream().use { output -> input.copyTo(output) }
                    } ?: throw Exception("无法打开视频文件")
                    runOnUiThread { result.success(out.absolutePath) }
                } catch (e: Exception) {
                    runOnUiThread {
                        result.error("READ_FAIL", "读取视频失败：${e.message}", e.message)
                    }
                }
            }.start()
            return
        }
        if (requestCode == reqPickFile) {
            val result = pendingPickResult ?: return
            pendingPickResult = null
            if (resultCode != RESULT_OK) {
                result.success(null)
                return
            }
            try {
                val uri = data?.data
                if (uri == null) {
                    result.error("PICK_FAIL", "没有选中文件", null)
                    return
                }
                val dir = File(cacheDir, "restore")
                if (!dir.exists()) dir.mkdirs()
                val out = File(dir, "restore_${System.currentTimeMillis()}.json")
                contentResolver.openInputStream(uri)?.use { input ->
                    out.outputStream().use { output -> input.copyTo(output) }
                } ?: throw Exception("无法打开文件")
                result.success(out.absolutePath)
            } catch (e: Exception) {
                result.error("PICK_FAIL", "读取文件失败：${e.message}", e.message)
            }
            return
        }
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
        try {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } catch (_: Exception) {
        }
        pendingSpeaks.clear()
        tts?.stop()
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }
}
