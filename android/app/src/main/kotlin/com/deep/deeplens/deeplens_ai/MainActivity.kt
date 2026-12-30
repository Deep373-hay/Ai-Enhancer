package com.deep.deeplens.deeplens_ai

import android.app.Activity
import android.app.ActivityManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.util.Base64
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {

    private val CHANNEL = "com.deep.deeplens/native"
    private val PROGRESS_CHANNEL = "com.deep.deeplens/progress"
    private val PICK_MEDIA_CODE = 4201
    private val PREFS_NAME = "deeplens_ai_prefs"

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingPickResult: MethodChannel.Result? = null
    private var progressSink: EventChannel.EventSink? = null
    private var incomingSharedUri: Uri? = null
    private var incomingSharedMime: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Keep window edge-to-edge & smooth 120Hz capable on supported displays
        try {
            window.addFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                window.attributes.layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        } catch (_: Exception) {}

        captureIncomingShare(intent)

        // Register native TextureView video preview PlatformView
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "com.deep.deeplens/video_preview",
            VideoPreviewFactory(flutterEngine.dartExecutor.binaryMessenger)
        )

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, PROGRESS_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    progressSink = events
                }

                override fun onCancel(arguments: Any?) {
                    progressSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result -> handleMethod(call, result) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureIncomingShare(intent)
    }

    private fun captureIncomingShare(intent: Intent?) {
        if (intent == null) return
        if (intent.action == Intent.ACTION_SEND) {
            @Suppress("DEPRECATION")
            val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            if (uri != null) {
                incomingSharedUri = uri
                incomingSharedMime = intent.type
            }
        }
    }

    private fun emitProgress(progress: Double, message: String) {
        mainHandler.post {
            progressSink?.success(mapOf("progress" to progress, "message" to message))
        }
    }

    private fun handleMethod(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "consumeSharedMedia" -> {
                val uri = incomingSharedUri
                val mime = incomingSharedMime
                incomingSharedUri = null
                incomingSharedMime = null
                if (uri == null) {
                    result.success(null)
                    return
                }
                executor.execute {
                    try {
                        val info = copyUriToCacheAndInspect(uri, mime)
                        mainHandler.post { result.success(info) }
                    } catch (e: Exception) {
                        mainHandler.post { result.success(null) }
                    }
                }
            }

            "pickMedia" -> {
                val kind = call.argument<String>("type") ?: "any"
                if (pendingPickResult != null) {
                    result.error("BUSY", "Picker already open", null)
                    return
                }
                pendingPickResult = result
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    when (kind) {
                        "image" -> type = "image/*"
                        "video" -> type = "video/*"
                        else -> {
                            type = "*/*"
                            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/*", "video/*"))
                        }
                    }
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                try {
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, PICK_MEDIA_CODE)
                } catch (e: Exception) {
                    pendingPickResult = null
                    result.error("PICK_ERR", e.message, null)
                }
            }

            "saveBytesToCache" -> {
                val bytes = call.argument<ByteArray>("bytes")
                val name = call.argument<String>("name") ?: "demo_${System.currentTimeMillis()}.jpg"
                if (bytes == null) {
                    result.error("BAD_ARGS", "Missing bytes", null)
                    return
                }
                executor.execute {
                    try {
                        val out = File(cacheDir, name)
                        FileOutputStream(out).use { it.write(bytes) }
                        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                        BitmapFactory.decodeFile(out.absolutePath, bounds)
                        val info = mapOf(
                            "path" to out.absolutePath,
                            "name" to name,
                            "mimeType" to "image/jpeg",
                            "isVideo" to false,
                            "width" to bounds.outWidth,
                            "height" to bounds.outHeight,
                            "durationMs" to 0L,
                            "fileSize" to out.length()
                        )
                        mainHandler.post { result.success(info) }
                    } catch (e: Exception) {
                        mainHandler.post { result.error("CACHE_ERR", e.message, null) }
                    }
                }
            }

            "enhanceAndExportPhoto" -> {
                val path = call.argument<String>("path") ?: ""
                @Suppress("UNCHECKED_CAST")
                val params = (call.argument<Map<String, Any?>>("params")) ?: emptyMap()
                if (path.isEmpty() || !File(path).exists()) {
                    result.error("NO_FILE", "Photo file not found", null)
                    return
                }
                executor.execute {
                    try {
                        val res = PhotoEditEngine.processAndSave(applicationContext, path, params) { p, msg ->
                            emitProgress(p, msg)
                        }
                        mainHandler.post {
                            result.success(
                                mapOf(
                                    "savedUri" to res.savedUri,
                                    "fileName" to res.fileName,
                                    "width" to res.width,
                                    "height" to res.height,
                                    "fileSizeBytes" to res.fileSizeBytes,
                                    "mode" to res.mode,
                                    "elapsedMs" to res.elapsedMs,
                                    "qualityPreset" to res.qualityPreset
                                )
                            )
                        }
                    } catch (e: Throwable) {
                        mainHandler.post {
                            result.error("PHOTO_EXPORT_ERR", e.message ?: "Photo export failed", null)
                        }
                    }
                }
            }

            "editAndExportVideo" -> {
                val path = call.argument<String>("path") ?: ""
                @Suppress("UNCHECKED_CAST")
                val params = (call.argument<Map<String, Any?>>("params")) ?: emptyMap()
                if (path.isEmpty() || !File(path).exists()) {
                    result.error("NO_FILE", "Video file not found", null)
                    return
                }
                executor.execute {
                    try {
                        val res = VideoEditEngine.processAndSave(applicationContext, path, params) { p, msg ->
                            emitProgress(p, msg)
                        }
                        mainHandler.post {
                            result.success(
                                mapOf(
                                    "savedUri" to res.savedUri,
                                    "fileName" to res.fileName,
                                    "width" to res.width,
                                    "height" to res.height,
                                    "durationMs" to res.durationMs,
                                    "fileSizeBytes" to res.fileSizeBytes,
                                    "mode" to res.mode,
                                    "elapsedMs" to res.elapsedMs,
                                    "note" to res.note
                                )
                            )
                        }
                    } catch (e: Throwable) {
                        mainHandler.post {
                            result.error("VIDEO_EXPORT_ERR", e.message ?: "Video export failed", null)
                        }
                    }
                }
            }

            "getVisionThumbnailBase64" -> {
                val path = call.argument<String>("path") ?: ""
                val isVideo = call.argument<Boolean>("isVideo") ?: false
                executor.execute {
                    try {
                        val bmp = if (isVideo) {
                            val mmr = MediaMetadataRetriever()
                            try {
                                mmr.setDataSource(path)
                                mmr.getFrameAtTime(500_000L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                            } finally {
                                try { mmr.release() } catch (_: Exception) {}
                            }
                        } else {
                            val b = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                            BitmapFactory.decodeFile(path, b)
                            var sample = 1
                            while (maxOf(b.outWidth / sample, b.outHeight / sample) > 768) sample *= 2
                            BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
                        }
                        if (bmp == null) {
                            mainHandler.post { result.success(null) }
                            return@execute
                        }
                        val maxSide = 512
                        val scale = minOf(1f, maxSide.toFloat() / maxOf(bmp.width, bmp.height).toFloat())
                        val scaled = if (scale < 1f) {
                            Bitmap.createScaledBitmap(bmp, (bmp.width * scale).toInt().coerceAtLeast(1), (bmp.height * scale).toInt().coerceAtLeast(1), true)
                        } else bmp
                        val baos = ByteArrayOutputStream()
                        scaled.compress(Bitmap.CompressFormat.JPEG, 72, baos)
                        if (scaled !== bmp) scaled.recycle()
                        bmp.recycle()
                        val b64 = Base64.encodeToString(baos.toByteArray(), Base64.NO_WRAP)
                        mainHandler.post { result.success(b64) }
                    } catch (_: Exception) {
                        mainHandler.post { result.success(null) }
                    }
                }
            }

            "shareUri" -> {
                val uriStr = call.argument<String>("uri") ?: ""
                val mime = call.argument<String>("mimeType") ?: "image/*"
                val pkg = call.argument<String>("packageName")
                val caption = call.argument<String>("caption")
                try {
                    if (caption != null && caption.isNotEmpty()) {
                        copyText(caption)
                    }
                    val uri = Uri.parse(uriStr)
                    val sendIntent = Intent(Intent.ACTION_SEND).apply {
                        type = mime
                        putExtra(Intent.EXTRA_STREAM, uri)
                        if (caption != null && caption.isNotEmpty()) {
                            putExtra(Intent.EXTRA_TEXT, caption)
                        }
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        if (!pkg.isNullOrEmpty()) setPackage(pkg)
                    }
                    val launch = if (!pkg.isNullOrEmpty()) sendIntent else Intent.createChooser(sendIntent, "Open / Share with...")
                    startActivity(launch)
                    result.success(true)
                } catch (_: Exception) {
                    // Fallback to generic chooser if specific app isn't installed
                    try {
                        val fallback = Intent(Intent.ACTION_SEND).apply {
                            type = mime
                            putExtra(Intent.EXTRA_STREAM, Uri.parse(uriStr))
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(Intent.createChooser(fallback, "App not installed — choose editor"))
                        result.success(false)
                    } catch (e2: Exception) {
                        result.error("SHARE_ERR", e2.message, null)
                    }
                }
            }

            "copyAndOpenUrl" -> {
                val url = call.argument<String>("url") ?: ""
                val textToCopy = call.argument<String>("copyText") ?: ""
                if (textToCopy.isNotEmpty()) copyText(textToCopy)
                try {
                    if (url.isNotEmpty()) {
                        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                    }
                    result.success(true)
                } catch (e: Exception) {
                    result.error("OPEN_ERR", e.message, null)
                }
            }

            "copyText" -> {
                copyText(call.argument<String>("text") ?: "")
                result.success(true)
            }

            "openAppOrStore" -> {
                val pkg = call.argument<String>("packageName") ?: ""
                val webFallback = call.argument<String>("fallbackUrl") ?: ""
                val launched = try {
                    val launchIntent = packageManager.getLaunchIntentForPackage(pkg)
                    if (launchIntent != null) {
                        startActivity(launchIntent)
                        true
                    } else false
                } catch (_: Exception) { false }
                if (!launched && webFallback.isNotEmpty()) {
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(webFallback)))
                    } catch (_: Exception) {}
                }
                result.success(launched)
            }

            "checkInstalledApps" -> {
                val packages = call.argument<List<String>>("packages") ?: emptyList()
                val installed = packages.filter { pkg ->
                    try {
                        packageManager.getLaunchIntentForPackage(pkg) != null
                    } catch (_: Exception) { false }
                }
                result.success(installed)
            }

            "savePrefs" -> {
                val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
                @Suppress("UNCHECKED_CAST")
                val map = call.argument<Map<String, Any?>>("values") ?: emptyMap()
                for ((k, v) in map) {
                    when (v) {
                        is String -> prefs.putString(k, v)
                        is Boolean -> prefs.putBoolean(k, v)
                        is Int -> prefs.putInt(k, v)
                        is Double -> prefs.putFloat(k, v.toFloat())
                        is Float -> prefs.putFloat(k, v)
                        is Long -> prefs.putLong(k, v)
                    }
                }
                prefs.apply()
                result.success(true)
            }

            "loadPrefs" -> {
                val all = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).all
                result.success(all)
            }

            "getDeviceDiagnostics" -> {
                val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                val mem = ActivityManager.MemoryInfo()
                am.getMemoryInfo(mem)
                val (maxW, maxH) = VideoEditEngine.queryMaxEncoderSize()
                val maxHeapMb = Runtime.getRuntime().maxMemory() / (1024 * 1024)
                val totalRamMb = mem.totalMem / (1024 * 1024)
                val availRamMb = mem.availMem / (1024 * 1024)
                result.success(
                    mapOf(
                        "device" to "${Build.MANUFACTURER} ${Build.MODEL}",
                        "android" to "Android ${Build.VERSION.RELEASE} (SDK ${Build.VERSION.SDK_INT})",
                        "abi" to (Build.SUPPORTED_ABIS.firstOrNull() ?: "arm64-v8a"),
                        "totalRamMb" to totalRamMb,
                        "availRamMb" to availRamMb,
                        "maxHeapMb" to maxHeapMb,
                        "maxVideoEncoder" to "${maxW}×${maxH}",
                        "photo16kPipeline" to "Streaming 16-row YCbCr JPEG (<24 MB RAM)",
                        "appVersion" to "1.0.0",
                        "developer" to "Deep"
                    )
                )
            }

            else -> result.notImplemented()
        }
    }

    private fun copyText(text: String) {
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        cm.setPrimaryClip(ClipData.newPlainText("DeepLens AI", text))
    }

    private fun copyUriToCacheAndInspect(uri: Uri, hintMime: String?): Map<String, Any> {
        val cr = contentResolver
        val mime = cr.getType(uri) ?: hintMime ?: "image/jpeg"
        val isVideo = mime.startsWith("video/")
        var displayName = if (isVideo) "video.mp4" else "photo.jpg"
        try {
            cr.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val n = c.getString(0)
                    if (!n.isNullOrBlank()) displayName = n
                }
            }
        } catch (_: Exception) {}

        val safeName = displayName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        val ext = if (safeName.contains('.')) "" else if (isVideo) ".mp4" else ".jpg"
        val outFile = File(cacheDir, "input_${System.currentTimeMillis()}_$safeName$ext")
        cr.openInputStream(uri)?.use { inp ->
            FileOutputStream(outFile).use { out -> inp.copyTo(out, 65536) }
        } ?: throw IllegalStateException("Cannot read selected file")

        return if (isVideo) {
            val vInfo = VideoEditEngine.getVideoInfo(outFile.absolutePath)
            mapOf(
                "path" to outFile.absolutePath,
                "name" to displayName,
                "mimeType" to mime,
                "isVideo" to true,
                "width" to (vInfo["width"] ?: 0),
                "height" to (vInfo["height"] ?: 0),
                "durationMs" to (vInfo["durationMs"] ?: 0L),
                "fileSize" to outFile.length()
            )
        } else {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(outFile.absolutePath, bounds)
            mapOf(
                "path" to outFile.absolutePath,
                "name" to displayName,
                "mimeType" to mime,
                "isVideo" to false,
                "width" to bounds.outWidth,
                "height" to bounds.outHeight,
                "durationMs" to 0L,
                "fileSize" to outFile.length()
            )
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_MEDIA_CODE) {
            val pending = pendingPickResult
            pendingPickResult = null
            if (pending == null) return
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                pending.success(null)
                return
            }
            val uri = data.data!!
            executor.execute {
                try {
                    val info = copyUriToCacheAndInspect(uri, data.type)
                    mainHandler.post { pending.success(info) }
                } catch (e: Exception) {
                    mainHandler.post { pending.error("READ_ERR", e.message, null) }
                }
            }
        }
    }

    override fun onDestroy() {
        executor.shutdownNow()
        super.onDestroy()
    }
}
