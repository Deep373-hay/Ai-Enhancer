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

    /**
     * Full-resolution strip-streamed Real-ESRGAN 2x / 4x upscaling straight into [encoder].
     *
     * Never downscales the source image first. Processes one horizontal tile-row at a time
     * (step is always divisible by 16 for tileSize 128/160/192 and overlap 8) so peak RAM
     * stays under ~40 MB even at 8K / 16K! Leaves RGB colors 100% untouched (zero color boost).
     */
    fun upscaleAndStreamToJpeg(
        context: Context,
        src: Bitmap,
        outputFactor: Int, // 2 (supersampled from 4x!) or 4 (native Real-ESRGAN 4x!)
        tileSizeRequested: Int = 160,
        tileOverlap: Int = 8,
        jpegQuality: Int = 94,
        outStream: java.io.OutputStream,
        previewOutFile: File? = null,
        cancelFlag: AtomicBoolean? = null,
        onProgress: (Double, String) -> Unit = { _, _ -> }
    ): Pair<Int, Int> {
        val factor = if (outputFactor == 2) 2 else 4
        val session = ensureSession(context)
        val env = ortEnv ?: OrtEnvironment.getEnvironment()
        val inputName = session.inputNames.firstOrNull() ?: "input"

        @Suppress("UNUSED_PARAMETER") val unusedOverlap = tileOverlap
        val srcW = src.width
        val srcH = src.height
        val dstW = even(srcW * factor)
        val dstH = even(srcH * factor)

        // Snap tile size to {128, 160, 192} so step = (112, 144, 176) aligns cleanly to 16-row JPEG strips!
        // Cap to 128px tiles for >8K widths so bandBuffer stays under ~28 MB RAM.
        val tileSize = when {
            dstW > 8192 || tileSizeRequested <= 140 -> 128
            tileSizeRequested <= 176 -> 160
            else -> 192
        }
        val overlap = 8
        val step = tileSize - overlap * 2 // 112, 144, or 176 (all multiples of 16!)

        val encoder = StreamingJpegEncoder(outStream, dstW, dstH, jpegQuality)
        val bandMaxRows = step * factor
        val bandBuffer = IntArray(dstW * bandMaxRows)
        val stripBuffer = IntArray(dstW * 16)

        // Real AI Before/After preview (max 2048px long edge, built strictly from AI output pixels!)
        val prevScale = min(1.0, 2048.0 / max(dstW, dstH).toDouble())
        val prevW = max(1, (dstW * prevScale).roundToInt())
        val prevH = max(1, (dstH * prevScale).roundToInt())
        val prevBmp = if (previewOutFile != null) Bitmap.createBitmap(prevW, prevH, Bitmap.Config.ARGB_8888) else null
        val prevPixels = prevBmp?.let { IntArray(prevW * prevH) }

        val tilesX = max(1, (srcW + step - 1) / step)
        val tilesY = max(1, (srcH + step - 1) / step)
        val totalTiles = tilesX * tilesY
        var doneTiles = 0

        try {
            var gy = 0
            while (gy < srcH) {
                if (cancelFlag?.get() == true) throw InterruptedException("AI enhancement cancelled")

                val coreH = min(step, srcH - gy)
                val outBandH = min(coreH * factor, dstH - gy * factor)
                val inY0 = (gy - overlap).coerceAtLeast(0)
                val inY1 = (gy + coreH + overlap).coerceAtMost(srcH)
                val inH = inY1 - inY0

                var gx = 0
                while (gx < srcW) {
                    if (cancelFlag?.get() == true) throw InterruptedException("AI enhancement cancelled")

                    val coreW = min(step, srcW - gx)
                    val outCoreW = min(coreW * factor, dstW - gx * factor)
                    val inX0 = (gx - overlap).coerceAtLeast(0)
                    val inX1 = (gx + coreW + overlap).coerceAtMost(srcW)
                    val inW = inX1 - inX0

                    val tileCount = inW * inH
                    val tilePixels = IntArray(tileCount)
                    src.getPixels(tilePixels, 0, inW, inX0, inY0, inW, inH)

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
                    OnnxTensor.createTensor(env, nchw, shape).use { t ->
                        session.run(Collections.singletonMap(inputName, t)).use { res ->
                            val outTensor = res[0] as OnnxTensor
                            val outInfo = outTensor.info.shape
                            val modelOutH = outInfo[2].toInt()
                            val modelOutW = outInfo[3].toInt()
                            val outPlane = modelOutW * modelOutH
                            val fb = outTensor.floatBuffer

                            val cropX0 = (gx - inX0) * SCALE
                            val cropY0 = (gy - inY0) * SCALE
                            val dstX0 = gx * factor

                            if (factor == 4) {
                                // Direct 4x copy — pure Real-ESRGAN colors untouched!
                                for (r in 0 until outBandH) {
                                    val sy = (cropY0 + r).coerceIn(0, modelOutH - 1) * modelOutW
                                    val dRow = r * dstW + dstX0
                                    for (c in 0 until outCoreW) {
                                        val si = sy + (cropX0 + c).coerceIn(0, modelOutW - 1)
                                        val rr = (fb.get(si).coerceIn(0f, 1f) * 255f).roundToInt()
                                        val gg = (fb.get(outPlane + si).coerceIn(0f, 1f) * 255f).roundToInt()
                                        val bb = (fb.get(outPlane * 2 + si).coerceIn(0f, 1f) * 255f).roundToInt()
                                        bandBuffer[dRow + c] = (0xFF shl 24) or (rr shl 16) or (gg shl 8) or bb
                                    }
                                }
                            } else {
                                // 2x supersampled box-average from native 4x Real-ESRGAN output (ultra-crisp, zero ringing!)
                                for (r in 0 until outBandH) {
                                    val sy0 = (cropY0 + r * 2).coerceIn(0, modelOutH - 1) * modelOutW
                                    val sy1 = (cropY0 + r * 2 + 1).coerceIn(0, modelOutH - 1) * modelOutW
                                    val dRow = r * dstW + dstX0
                                    for (c in 0 until outCoreW) {
                                        val sx0 = (cropX0 + c * 2).coerceIn(0, modelOutW - 1)
                                        val sx1 = (cropX0 + c * 2 + 1).coerceIn(0, modelOutW - 1)
                                        val i00 = sy0 + sx0
                                        val i10 = sy0 + sx1
                                        val i01 = sy1 + sx0
                                        val i11 = sy1 + sx1
                                        val rr = (((fb.get(i00) + fb.get(i10) + fb.get(i01) + fb.get(i11)) * 0.25f).coerceIn(0f, 1f) * 255f).roundToInt()
                                        val gg = (((fb.get(outPlane + i00) + fb.get(outPlane + i10) + fb.get(outPlane + i01) + fb.get(outPlane + i11)) * 0.25f).coerceIn(0f, 1f) * 255f).roundToInt()
                                        val bb = (((fb.get(outPlane * 2 + i00) + fb.get(outPlane * 2 + i10) + fb.get(outPlane * 2 + i01) + fb.get(outPlane * 2 + i11)) * 0.25f).coerceIn(0f, 1f) * 255f).roundToInt()
                                        bandBuffer[dRow + c] = (0xFF shl 24) or (rr shl 16) or (gg shl 8) or bb
                                    }
                                }
                            }
                        }
                    }

                    doneTiles++
                    onProgress(
                        0.06 + 0.88 * (doneTiles.toDouble() / totalTiles.toDouble()),
                        "Real-ESRGAN ${factor}× AI tile $doneTiles/$totalTiles (${dstW}×${dstH})"
                    )
                    gx += step
                }

                // Stream completed horizontal tile row straight to JPEG in 16-row strips
                val outBandY0 = gy * factor
                var by = 0
                while (by < outBandH) {
                    val valid = min(16, outBandH - by)
                    System.arraycopy(bandBuffer, by * dstW, stripBuffer, 0, valid * dstW)
                    encoder.writeStrip(stripBuffer, valid)
                    by += 16
                }

                // Sample this band into the real Before/After preview buffer (guard against truncation gaps)
                if (prevPixels != null) {
                    val pyStart = (((outBandY0.toDouble() / dstH) * prevH).toInt() - 1).coerceIn(0, prevH)
                    val pyEnd = ((((outBandY0 + outBandH).toDouble() / dstH) * prevH).toInt() + 1).coerceIn(pyStart, prevH)
                    val bandEndY = outBandY0 + outBandH
                    for (py in pyStart until pyEnd) {
                        val globalY = ((py.toDouble() / prevH) * dstH).toInt()
                        if (globalY < outBandY0 || globalY >= bandEndY) continue
                        val localY = (globalY - outBandY0).coerceIn(0, outBandH - 1)
                        val bRow = localY * dstW
                        val pRow = py * prevW
                        for (px in 0 until prevW) {
                            val bx = ((px.toDouble() / prevW) * dstW).toInt().coerceIn(0, dstW - 1)
                            prevPixels[pRow + px] = bandBuffer[bRow + bx]
                        }
                    }
                }

                gy += step
            }

            encoder.finish()

            // Save genuine AI-upscaled preview JPEG for the Before/After wipe slider
            if (prevBmp != null && prevPixels != null && previewOutFile != null) {
                prevBmp.setPixels(prevPixels, 0, prevW, 0, 0, prevW, prevH)
                FileOutputStream(previewOutFile).use { fos ->
                    prevBmp.compress(Bitmap.CompressFormat.JPEG, 92, fos)
                }
            }
        } finally {
            prevBmp?.recycle()
        }

        return dstW to dstH
    }

    private fun even(v: Int): Int = if (v % 2 == 0) v else v - 1
}
