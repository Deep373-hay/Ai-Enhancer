package com.ai.enhancer

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.util.Base64
import android.view.WindowManager
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Main FlutterFragmentActivity host (API 26–36+):
 * - Zero raw requestCode (uses ActivityResultContracts launchers).
 * - Synchronous SharedPreferences .commit() for permanent settings/API keys.
 * - ForegroundService job orchestration (photo, batch, video).
 * - Real-ESRGAN ONNX model download/status/delete (stored permanently in filesDir/models/).
 * - Silent auto in-app updater with signature verification.
 */
class MainActivity : FlutterFragmentActivity() {

    private val CHANNEL = "com.ai.enhancer/native"
    private val PROGRESS_CHANNEL = "com.ai.enhancer/progress"
    private val PREFS_NAME = "ai_enhancer_prefs"

    private val executor = Executors.newCachedThreadPool()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val modelCancelFlag = AtomicBoolean(false)

    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingBatchResult: MethodChannel.Result? = null
    private var progressSink: EventChannel.EventSink? = null
    private var incomingSharedUri: Uri? = null
    private var incomingSharedMime: String? = null
    private var lastDownloadedApk: File? = null

    private lateinit var singlePickerLauncher: ActivityResultLauncher<Intent>
    private lateinit var batchPickerLauncher: ActivityResultLauncher<Intent>
    private lateinit var notifPermLauncher: ActivityResultLauncher<String>

    override fun onCreate(savedInstanceState: Bundle?) {
        // Register ActivityResult launchers BEFORE super.onCreate completion (no raw requestCode)
        singlePickerLauncher = registerForActivityResult(
            ActivityResultContracts.StartActivityForResult()
        ) { res ->
            val pending = pendingPickResult
            pendingPickResult = null
            if (pending == null) return@registerForActivityResult
            val uri = res.data?.data
            if (res.resultCode != Activity.RESULT_OK || uri == null) {
                pending.success(null)
                return@registerForActivityResult
            }
            val hintMime = res.data?.type
            executor.execute {
                try {
                    val info = copyUriToCacheAndInspect(uri, hintMime)
                    mainHandler.post { pending.success(info) }
                } catch (e: Exception) {
                    mainHandler.post { pending.error("READ_ERR", e.message, null) }
                }
            }
        }

        batchPickerLauncher = registerForActivityResult(
            ActivityResultContracts.StartActivityForResult()
        ) { res ->
            val pending = pendingBatchResult
            pendingBatchResult = null
            if (pending == null) return@registerForActivityResult
            if (res.resultCode != Activity.RESULT_OK || res.data == null) {
                pending.success(emptyList<Map<String, Any>>())
                return@registerForActivityResult
            }
            val uris = ArrayList<Uri>()
            val clip = res.data?.clipData
            if (clip != null) {
                for (i in 0 until clip.itemCount) {
                    clip.getItemAt(i).uri?.let { uris.add(it) }
                }
            } else {
                res.data?.data?.let { uris.add(it) }
            }
            executor.execute {
                val items = ArrayList<Map<String, Any>>()
                for (u in uris) {
                    try {
                        items.add(copyUriToCacheAndInspect(u, null))
                    } catch (_: Exception) {}
                }
                mainHandler.post { pending.success(items) }
            }
        }

        notifPermLauncher = registerForActivityResult(
            ActivityResultContracts.RequestPermission()
        ) { /* Permission granted or denied; service runs safely either way */ }

        super.onCreate(savedInstanceState)

        // Wire ForegroundService live callbacks into EventChannel
        EnhancementService.eventListener = { event, payload ->
            val msg = HashMap<String, Any?>(payload)
            msg["event"] = event
            emitEvent(msg)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        try {
            window.addFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                window.attributes.layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        } catch (_: Exception) {}

        captureIncomingShare(intent)

        flutterEngine.platformViewsController.registry.registerViewFactory(
            "com.ai.enhancer/video_preview",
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

    private fun emitEvent(map: Map<String, Any?>) {
        mainHandler.post { progressSink?.success(map) }
    }

    private fun requestNotifPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                this, Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                try { notifPermLauncher.launch(Manifest.permission.POST_NOTIFICATIONS) } catch (_: Exception) {}
            }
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
                    } catch (_: Exception) {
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
                    singlePickerLauncher.launch(intent)
                } catch (e: Exception) {
                    pendingPickResult = null
                    result.error("PICK_ERR", e.message, null)
                }
            }

            "pickBatchPhotos" -> {
                if (pendingBatchResult != null) {
                    result.error("BUSY", "Picker already open", null)
                    return
                }
                pendingBatchResult = result
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "image/*"
                    putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                try {
                    batchPickerLauncher.launch(intent)
                } catch (e: Exception) {
                    pendingBatchResult = null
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

            // ForegroundService job launch (never killed when screen turns off)
            "startEnhancementJob" -> {
                val kind = call.argument<String>("kind") ?: "photo"
                val paths = call.argument<List<String>>("paths") ?: emptyList()
                @Suppress("UNCHECKED_CAST")
                val params = (call.argument<Map<String, Any?>>("params")) ?: emptyMap()
                if (paths.isEmpty()) {
                    result.error("NO_FILE", "No media selected", null)
                    return
                }
                requestNotifPermissionIfNeeded()
                try {
                    EnhancementService.startJob(applicationContext, kind, paths, params)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("FGS_ERR", e.message, null)
                }
            }

            "cancelEnhancementJob" -> {
                try {
                    EnhancementService.cancelJob(applicationContext)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("CANCEL_ERR", e.message, null)
                }
            }

            // Real-ESRGAN ONNX Model management (saved permanently in filesDir/models/)
            "getAiModelStatus" -> {
                result.success(OnnxRealEsrganEngine.getModelStatus(applicationContext))
            }

            "downloadAiModel" -> {
                modelCancelFlag.set(false)
                executor.execute {
                    try {
                        val file = OnnxRealEsrganEngine.downloadModel(applicationContext, modelCancelFlag) { dl, total, msg ->
                            emitEvent(
                                mapOf(
                                    "event" to "model_progress",
                                    "downloadedBytes" to dl,
                                    "totalBytes" to total,
                                    "progress" to if (total > 0) dl.toDouble() / total.toDouble() else 0.0,
                                    "message" to msg
                                )
                            )
                        }
                        mainHandler.post {
                            result.success(
                                mapOf(
                                    "ready" to true,
                                    "path" to file.absolutePath,
                                    "sizeBytes" to file.length()
                                )
                            )
                        }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("MODEL_ERR", e.message ?: "Model download failed", null)
                        }
                    }
                }
            }

            "cancelAiModelDownload" -> {
                modelCancelFlag.set(true)
                result.success(true)
            }

            "deleteAiModel" -> {
                result.success(OnnxRealEsrganEngine.deleteModel(applicationContext))
            }

            // Auto in-app updater (NO Chrome, verifies PK magic + size > 1 MB + matching signature)
            "getAppVersion" -> {
                val (vName, vCode) = AppUpdater.getCurrentVersionInfo(applicationContext)
                result.success(mapOf("versionName" to vName, "versionCode" to vCode))
            }

            "checkForUpdate" -> {
                executor.execute {
                    val info = AppUpdater.checkForUpdate(applicationContext)
                    mainHandler.post { result.success(info) }
                }
            }

            "downloadUpdateApk" -> {
                val apkUrl = call.argument<String>("apkUrl") ?: ""
                val fallbackUrl = call.argument<String>("downloadUrl")
                executor.execute {
                    try {
                        val apk = AppUpdater.downloadApk(applicationContext, apkUrl, fallbackUrl) { dl, total ->
                            emitEvent(
                                mapOf(
                                    "event" to "update_progress",
                                    "downloadedBytes" to dl,
                                    "totalBytes" to total,
                                    "progress" to if (total > 0) dl.toDouble() / total.toDouble() else 0.0
                                )
                            )
                        }
                        lastDownloadedApk = apk
                        val canInstall = AppUpdater.canInstallPackages(applicationContext)
                        mainHandler.post {
                            result.success(
                                mapOf(
                                    "ok" to true,
                                    "path" to apk.absolutePath,
                                    "sizeBytes" to apk.length(),
                                    "canInstall" to canInstall
                                )
                            )
                        }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error(
                                "UPDATE_ERR",
                                e.message ?: "Update build is still uploading on GitHub. Please try again in 1–2 minutes.",
                                null
                            )
                        }
                    }
                }
            }

            "launchDownloadedUpdate" -> {
                val apk = lastDownloadedApk ?: File(cacheDir, "updates/update.apk")
                if (!AppUpdater.canInstallPackages(applicationContext)) {
                    AppUpdater.openInstallPermissionSettings(applicationContext)
                    result.success(mapOf("launched" to false, "needsPermission" to true))
                    return
                }
                try {
                    AppUpdater.launchInstaller(applicationContext, apk)
                    result.success(mapOf("launched" to true, "needsPermission" to false))
                } catch (e: Exception) {
                    result.error("INSTALL_ERR", e.message ?: "Could not launch installer", null)
                }
            }

            "getVisionThumbnailBase64" -> {
                val path = call.argument<String>("path") ?: ""
                val isVideo = call.argument<Boolean>("isVideo") ?: false
                val reqMaxSide = (call.argument<Number>("maxSide")?.toInt() ?: 512).coerceIn(256, 1600)
                val reqQuality = (call.argument<Number>("quality")?.toInt() ?: 72).coerceIn(50, 95)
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
                            while (maxOf(b.outWidth / sample, b.outHeight / sample) > reqMaxSide * 2) sample *= 2
                            BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
                        }
                        if (bmp == null) {
                            mainHandler.post { result.success(null) }
                            return@execute
                        }
                        val scale = minOf(1f, reqMaxSide.toFloat() / maxOf(bmp.width, bmp.height).toFloat())
                        val scaled = if (scale < 1f) {
                            Bitmap.createScaledBitmap(bmp, (bmp.width * scale).toInt().coerceAtLeast(1), (bmp.height * scale).toInt().coerceAtLeast(1), true)
                        } else bmp
                        val baos = ByteArrayOutputStream()
                        scaled.compress(Bitmap.CompressFormat.JPEG, reqQuality, baos)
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
                    if (!caption.isNullOrEmpty()) copyText(caption)
                    val uri = Uri.parse(uriStr)
                    val sendIntent = Intent(Intent.ACTION_SEND).apply {
                        type = mime
                        putExtra(Intent.EXTRA_STREAM, uri)
                        if (!caption.isNullOrEmpty()) putExtra(Intent.EXTRA_TEXT, caption)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        if (!pkg.isNullOrEmpty()) setPackage(pkg)
                    }
                    val launch = if (!pkg.isNullOrEmpty()) sendIntent else Intent.createChooser(sendIntent, "Open / Share with...")
                    startActivity(launch)
                    result.success(true)
                } catch (_: Exception) {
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
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        })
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
                    try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(webFallback))) } catch (_: Exception) {}
                }
                result.success(launched)
            }

            "checkInstalledApps" -> {
                val packages = call.argument<List<String>>("packages") ?: emptyList()
                val installed = packages.filter { pkg ->
                    try { packageManager.getLaunchIntentForPackage(pkg) != null } catch (_: Exception) { false }
                }
                result.success(installed)
            }

            "savePrefs" -> {
                val editor = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
                @Suppress("UNCHECKED_CAST")
                val map = call.argument<Map<String, Any?>>("values") ?: emptyMap()
                for ((k, v) in map) {
                    when (v) {
                        is String -> editor.putString(k, v)
                        is Boolean -> editor.putBoolean(k, v)
                        is Int -> editor.putInt(k, v)
                        is Double -> editor.putFloat(k, v.toFloat())
                        is Float -> editor.putFloat(k, v)
                        is Long -> editor.putLong(k, v)
                    }
                }
                // Synchronous commit ensures API keys and preferences persist immediately to disk
                val committed = editor.commit()
                result.success(committed)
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
                val (vName, vCode) = AppUpdater.getCurrentVersionInfo(applicationContext)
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
                        "aiModelReady" to OnnxRealEsrganEngine.isModelReady(applicationContext),
                        "aiModelPath" to OnnxRealEsrganEngine.getModelFile(applicationContext).absolutePath,
                        "photo16kPipeline" to "ONNX Real-ESRGAN 4x + 2-Pass GPU + 16-row JPEG",
                        "appVersion" to "$vName ($vCode)",
                        "developer" to "Deep"
                    )
                )
            }

            else -> result.notImplemented()
        }
    }

    private fun copyText(text: String) {
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        cm.setPrimaryClip(ClipData.newPlainText("Ai Enhancer", text))
    }

    private fun copyUriToCacheAndInspect(uri: Uri, hintMime: String?): Map<String, Any> {
        val cr = contentResolver
        val rawMime = cr.getType(uri) ?: hintMime ?: ""
        var displayName = "media"
        try {
            cr.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val n = c.getString(0)
                    if (!n.isNullOrBlank()) displayName = n
                }
            }
        } catch (_: Exception) {}
        val lowerName = displayName.lowercase()
        val isVideoExt = lowerName.endsWith(".mp4") || lowerName.endsWith(".mov") ||
            lowerName.endsWith(".mkv") || lowerName.endsWith(".webm") ||
            lowerName.endsWith(".3gp") || lowerName.endsWith(".m4v") || lowerName.endsWith(".avi")
        val isVideo = rawMime.startsWith("video/") || isVideoExt
        val mime = when {
            rawMime.startsWith("video/") || rawMime.startsWith("image/") -> rawMime
            isVideo -> "video/mp4"
            else -> "image/jpeg"
        }
        if (displayName == "media") displayName = if (isVideo) "video.mp4" else "photo.jpg"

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

    override fun onDestroy() {
        EnhancementService.eventListener = null
        modelCancelFlag.set(true)
        executor.shutdownNow()
        super.onDestroy()
    }
}
