package com.ai.enhancer

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Rect
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.FloatBuffer
import java.util.Collections
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Real AI 4x Super-Resolution engine backed by ONNX Runtime CPU (multi-threaded, NO NNAPI).
 * Uses OOM-safe tiled inference (tileSize 128..192, overlap 8) drawing each upscaled tile
 * directly onto a native-backed output Bitmap via Canvas — zero full-frame FloatArray!
 */
object OnnxRealEsrganEngine {

    const val MODEL_FILENAME = "realesr-general-x4v3.onnx"
    const val MODEL_URL =
        "https://huggingface.co/Heliosoph/realesrgan-onnx/resolve/main/realesr-general-x4v3.onnx"
    const val EXPECTED_MIN_BYTES = 4_000_000L
    const val SCALE = 4
    private const val PREFS_NAME = "ai_enhancer_prefs"
    private const val KEY_MODEL_PATH = "aiModelPath"

    @Volatile
    private var ortEnv: OrtEnvironment? = null

    @Volatile
    private var ortSession: OrtSession? = null

    @Volatile
    private var loadedModelPath: String? = null

    private val sessionLock = Any()

    fun getModelFile(context: Context): File {
        val dir = File(context.filesDir, "models")
        if (!dir.exists()) dir.mkdirs()
        return File(dir, MODEL_FILENAME)
    }

    fun isModelReady(context: Context): Boolean {
        val f = getModelFile(context)
        return f.exists() && f.isFile && f.length() >= EXPECTED_MIN_BYTES
    }

    fun getModelStatus(context: Context): Map<String, Any> {
        val f = getModelFile(context)
        val ready = f.exists() && f.length() >= EXPECTED_MIN_BYTES
        return mapOf(
            "ready" to ready,
            "path" to f.absolutePath,
            "sizeBytes" to if (f.exists()) f.length() else 0L,
            "modelName" to MODEL_FILENAME,
            "modelUrl" to MODEL_URL
        )
    }

    fun deleteModel(context: Context): Boolean {
        releaseSession()
        val f = getModelFile(context)
        val ok = !f.exists() || f.delete()
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .remove(KEY_MODEL_PATH)
            .commit()
        return ok
    }

    /**
     * Downloads realesr-general-x4v3.onnx (~4.9 MB) into permanent filesDir/models/
     * with live byte progress and atomic rename.
     */
    fun downloadModel(
        context: Context,
        cancelFlag: AtomicBoolean? = null,
        onProgress: (downloadedBytes: Long, totalBytes: Long, message: String) -> Unit
    ): File {
        val dest = getModelFile(context)
        if (dest.exists() && dest.length() >= EXPECTED_MIN_BYTES) {
            persistModelPath(context, dest.absolutePath)
            onProgress(dest.length(), dest.length(), "Real-ESRGAN 4x model already ready.")
            return dest
        }

        val part = File(dest.parentFile, "$MODEL_FILENAME.part")
        if (part.exists()) part.delete()

        var conn: HttpURLConnection? = null
        try {
            var currentUrl = MODEL_URL
            var redirects = 0
            while (redirects < 6) {
                conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 20_000
                    readTimeout = 30_000
                    instanceFollowRedirects = true
                    setRequestProperty("User-Agent", "Ai Enhancer-Android")
                }
                val code = conn.responseCode
                if (code in 300..399) {
                    val loc = conn.getHeaderField("Location")
                        ?: throw IllegalStateException("Redirect missing Location header")
                    conn.disconnect()
                    currentUrl = loc
                    redirects++
                    continue
                }
                if (code != HttpURLConnection.HTTP_OK) {
                    throw IllegalStateException("Model download failed (HTTP $code)")
                }
                break
            }
            val activeConn = conn ?: throw IllegalStateException("Connection failed")
            val total = activeConn.contentLengthLong.let { if (it > 0L) it else 4_871_181L }
            var downloaded = 0L

            activeConn.inputStream.use { inp ->
                FileOutputStream(part).use { out ->
                    val buf = ByteArray(32 * 1024)
                    var lastEmit = 0L
                    while (true) {
                        if (cancelFlag?.get() == true) {
                            throw InterruptedException("Model download cancelled")
                        }
                        val n = inp.read(buf)
                        if (n < 0) break
                        out.write(buf, 0, n)
                        downloaded += n
                        val now = System.currentTimeMillis()
                        if (now - lastEmit > 120 || downloaded >= total) {
                            lastEmit = now
                            val dlMb = downloaded / (1024.0 * 1024.0)
                            val totMb = total / (1024.0 * 1024.0)
                            onProgress(
                                downloaded,
                                total,
                                String.format("Downloading Real-ESRGAN 4x... %.2f / %.2f MB", dlMb, totMb)
                            )
                        }
                    }
                    out.fd.sync()
                }
            }

            if (part.length() < EXPECTED_MIN_BYTES) {
                part.delete()
                throw IllegalStateException("Downloaded model is incomplete (${part.length()} bytes)")
            }
            if (dest.exists()) dest.delete()
            if (!part.renameTo(dest)) {
                part.copyTo(dest, overwrite = true)
                part.delete()
            }
            persistModelPath(context, dest.absolutePath)
            onProgress(dest.length(), dest.length(), "Real-ESRGAN 4x model saved permanently.")
            return dest
        } catch (e: Exception) {
            try { if (part.exists()) part.delete() } catch (_: Exception) {}
            throw e
        } finally {
            try { conn?.disconnect() } catch (_: Exception) {}
        }
    }

    private fun persistModelPath(context: Context, path: String) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_MODEL_PATH, path)
            .commit()
    }

    private fun ensureSession(context: Context): OrtSession {
        val modelFile = getModelFile(context)
        if (!modelFile.exists() || modelFile.length() < EXPECTED_MIN_BYTES) {
            throw IllegalStateException("Real-ESRGAN model not downloaded yet.")
        }
        synchronized(sessionLock) {
            val existing = ortSession
            if (existing != null && loadedModelPath == modelFile.absolutePath) {
                return existing
            }
            releaseSessionLocked()
            val env = ortEnv ?: OrtEnvironment.getEnvironment().also { ortEnv = it }
            val opts = OrtSession.SessionOptions().apply {
                val cores = Runtime.getRuntime().availableProcessors()
                setIntraOpNumThreads(cores.coerceIn(2, 4))
                setInterOpNumThreads(1)
                setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
                // Strictly CPU execution — avoid NNAPI hangs/crashes on budget GPUs.
            }
            val session = env.createSession(modelFile.absolutePath, opts)
            ortSession = session
            loadedModelPath = modelFile.absolutePath
            return session
        }
    }

    fun releaseSession() {
        synchronized(sessionLock) {
            releaseSessionLocked()
        }
    }

    private fun releaseSessionLocked() {
        try { ortSession?.close() } catch (_: Exception) {}
        ortSession = null
        loadedModelPath = null
    }

    /**
     * Upscales [input] by 4x using tiled CPU ONNX inference and paints each tile directly
     * into a native-backed output Bitmap via Canvas (zero full-frame FloatArray).
     *
     * To keep memory safe on all phones, if [input] * 4 would exceed [maxOutputLongEdge],
     * [input] is first pre-scaled down gently so the 4x neural output lands cleanly at [maxOutputLongEdge].
     */
    fun upscaleBitmap4x(
        context: Context,
        input: Bitmap,
        tileSizeRequested: Int = 160,
        tileOverlap: Int = 8,
        maxOutputLongEdge: Int = 4096,
        cancelFlag: AtomicBoolean? = null,
        onProgress: (Double, String) -> Unit = { _, _ -> }
    ): Bitmap {
        val session = ensureSession(context)
        val env = ortEnv ?: OrtEnvironment.getEnvironment()
        val inputName = session.inputNames.firstOrNull() ?: "input"
        val tileSize = tileSizeRequested.coerceIn(128, 192)
        val overlap = tileOverlap.coerceIn(4, 16)

        // Ensure source dimensions * 4 stay safely within native Bitmap budget
        val maxSrcLong = max(128, maxOutputLongEdge / SCALE)
        var ownedScaledSrc: Bitmap? = null
        val src = if (max(input.width, input.height) > maxSrcLong) {
            val s = maxSrcLong.toFloat() / max(input.width, input.height).toFloat()
            val nw = (input.width * s).roundToInt().coerceAtLeast(16)
            val nh = (input.height * s).roundToInt().coerceAtLeast(16)
            Bitmap.createScaledBitmap(input, nw, nh, true).also { ownedScaledSrc = it }
        } else input

        val srcW = src.width
        val srcH = src.height
        val dstW = srcW * SCALE
        val dstH = srcH * SCALE
        val outBmp = Bitmap.createBitmap(dstW, dstH, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(outBmp)

        val step = tileSize - overlap * 2
        val tilesX = max(1, (srcW + step - 1) / step)
        val tilesY = max(1, (srcH + step - 1) / step)
        val totalTiles = tilesX * tilesY
        var doneTiles = 0

        try {
            var ty = 0
            var gy = 0
            while (gy < srcH) {
                val coreH = min(step, srcH - gy)
                val inY0 = (gy - overlap).coerceAtLeast(0)
                val inY1 = (gy + coreH + overlap).coerceAtMost(srcH)
                val inH = inY1 - inY0

                var tx = 0
                var gx = 0
                while (gx < srcW) {
                    if (cancelFlag?.get() == true) {
                        outBmp.recycle()
                        throw InterruptedException("AI enhancement cancelled")
                    }

                    val coreW = min(step, srcW - gx)
                    val inX0 = (gx - overlap).coerceAtLeast(0)
                    val inX1 = (gx + coreW + overlap).coerceAtMost(srcW)
                    val inW = inX1 - inX0

                    val tileCount = inW * inH
                    val tilePixels = IntArray(tileCount)
                    src.getPixels(tilePixels, 0, inW, inX0, inY0, inW, inH)

                    // Pack NCHW float32 [0..1] for just this tiny tile
                    val nchw = FloatBuffer.allocate(3 * tileCount)
                    val planeG = tileCount
                    val planeB = tileCount * 2
                    for (i in 0 until tileCount) {
                        val p = tilePixels[i]
                        nchw.put(i, ((p ushr 16) and 0xFF) / 255.0f)
                        nchw.put(planeG + i, ((p ushr 8) and 0xFF) / 255.0f)
                        nchw.put(planeB + i, (p and 0xFF) / 255.0f)
                    }
                    nchw.rewind()

                    val shape = longArrayOf(1L, 3L, inH.toLong(), inW.toLong())
                    val tensor = OnnxTensor.createTensor(env, nchw, shape)
                    var tileOutBmp: Bitmap? = null
                    try {
                        tensor.use { t ->
                            session.run(Collections.singletonMap(inputName, t)).use { res ->
                                val outTensor = res[0] as OnnxTensor
                                val outInfo = outTensor.info.shape
                                val outH = outInfo[2].toInt()
                                val outW = outInfo[3].toInt()
                                val outPlane = outW * outH
                                val fb = outTensor.floatBuffer
                                val outPixels = IntArray(outPlane)
                                for (i in 0 until outPlane) {
                                    val r = (fb.get(i).coerceIn(0f, 1f) * 255f).roundToInt()
                                    val g = (fb.get(outPlane + i).coerceIn(0f, 1f) * 255f).roundToInt()
                                    val b = (fb.get(outPlane * 2 + i).coerceIn(0f, 1f) * 255f).roundToInt()
                                    outPixels[i] = (0xFF shl 24) or (r shl 16) or (g shl 8) or b
                                }
                                tileOutBmp = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888).apply {
                                    setPixels(outPixels, 0, outW, 0, 0, outW, outH)
                                }

                                // Crop overlap border so seams blend invisibly, draw directly onto native Canvas
                                val cropLeft = (gx - inX0) * SCALE
                                val cropTop = (gy - inY0) * SCALE
                                val cropW = coreW * SCALE
                                val cropH = coreH * SCALE
                                val srcRect = Rect(cropLeft, cropTop, (cropLeft + cropW).coerceAtMost(outW), (cropTop + cropH).coerceAtMost(outH))
                                val dstRect = Rect(gx * SCALE, gy * SCALE, gx * SCALE + cropW, gy * SCALE + cropH)
                                canvas.drawBitmap(tileOutBmp!!, srcRect, dstRect, null)
                            }
                        }
                    } finally {
                        tileOutBmp?.recycle()
                    }

                    doneTiles++
                    onProgress(
                        doneTiles.toDouble() / totalTiles.toDouble(),
                        "Real-ESRGAN tile $doneTiles/$totalTiles (${tileSize}px)"
                    )

                    gx += step
                    tx++
                }
                gy += step
                ty++
            }
        } finally {
            ownedScaledSrc?.recycle()
        }

        return outBmp
    }
}
