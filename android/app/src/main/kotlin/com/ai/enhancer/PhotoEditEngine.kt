package com.ai.enhancer

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Typeface
import android.media.ExifInterface
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import java.io.File
import java.io.FileOutputStream
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Memory-safe, high-speed photo enhancer & editor supporting output up to 8K (7680px)
 * and 16K (15360px) using row-strip progressive resampling + StreamingJpegEncoder.
 */
object PhotoEditEngine {

    data class PhotoResult(
        val savedUri: String,
        val fileName: String,
        val width: Int,
        val height: Int,
        val inputWidth: Int,
        val inputHeight: Int,
        val fileSizeBytes: Long,
        val mode: String,
        val elapsedMs: Long,
        val qualityPreset: String,
        val engineUsed: String,
        val previewPath: String
    )

    fun processAndSave(
        context: Context,
        inputPath: String,
        params: Map<String, Any?>,
        cancelFlag: java.util.concurrent.atomic.AtomicBoolean? = null,
        onProgress: (Double, String) -> Unit
    ): PhotoResult {
        val startMs = System.currentTimeMillis()
        val aiMode = (params["aiMode"] as? String ?: "argon").lowercase()
        val resPreset = (params["resolution"] as? String ?: "4x").lowercase()
        val engineChoice = (params["enhancerEngine"] as? String ?: "ai").lowercase()
        val tileSize = ((params["aiTileSize"] as? Number)?.toInt() ?: 160).coerceIn(128, 192)
        val colorLock = params["colorLock"] as? Boolean ?: false

        onProgress(0.04, "Decoding full-resolution source...")
        var src = decodeWithExif(inputPath)
            ?: throw IllegalStateException("Could not decode image file")

        if (cancelFlag?.get() == true) throw InterruptedException("Enhancement cancelled")

        // Apply rotation & flips before aspect crop
        val rotation = ((params["rotation"] as? Number)?.toInt() ?: 0) % 360
        val flipH = params["flipH"] as? Boolean ?: false
        val flipV = params["flipV"] as? Boolean ?: false
        if (rotation != 0 || flipH || flipV) {
            val m = Matrix()
            if (rotation != 0) m.postRotate(rotation.toFloat())
            if (flipH || flipV) m.postScale(if (flipH) -1f else 1f, if (flipV) -1f else 1f)
            val rotated = Bitmap.createBitmap(src, 0, 0, src.width, src.height, m, true)
            if (rotated !== src) src.recycle()
            src = rotated
        }

        // Aspect ratio crop
        val aspect = params["aspectRatio"] as? String ?: "original"
        src = cropToAspect(src, aspect)

        val origInputW = src.width
        val origInputH = src.height

        // Read color grading & enhancement sliders (-100..100 or 0..100 normalized)
        val exposure = if (colorLock) 0f else ((params["exposure"] as? Number)?.toFloat() ?: 0f) / 100f
        val brightness = if (colorLock) 0f else ((params["brightness"] as? Number)?.toFloat() ?: 0f) / 100f
        val contrast = if (colorLock) 0f else ((params["contrast"] as? Number)?.toFloat() ?: 0f) / 100f
        val saturation = if (colorLock) 0f else ((params["saturation"] as? Number)?.toFloat() ?: 0f) / 100f
        val vibrance = if (colorLock) 0f else ((params["vibrance"] as? Number)?.toFloat() ?: 0f) / 100f
        val warmth = if (colorLock) 0f else ((params["warmth"] as? Number)?.toFloat() ?: 0f) / 100f
        val tint = if (colorLock) 0f else ((params["tint"] as? Number)?.toFloat() ?: 0f) / 100f
        val highlights = if (colorLock) 0f else ((params["highlights"] as? Number)?.toFloat() ?: 0f) / 100f
        val shadows = if (colorLock) 0f else ((params["shadows"] as? Number)?.toFloat() ?: 0f) / 100f
        val sharpness = ((params["sharpness"] as? Number)?.toFloat() ?: 0f) / 100f
        val clarity = if (colorLock) 0f else ((params["clarity"] as? Number)?.toFloat() ?: 0f) / 100f
        val denoise = ((params["denoise"] as? Number)?.toFloat() ?: 0f) / 100f
        val vignette = if (colorLock) 0f else ((params["vignette"] as? Number)?.toFloat() ?: 0f) / 100f
        val fade = if (colorLock) 0f else ((params["fade"] as? Number)?.toFloat() ?: 0f) / 100f
        val sepia = if (colorLock) 0f else ((params["sepia"] as? Number)?.toFloat() ?: 0f) / 100f
        val grayscale = if (colorLock) false else (params["grayscale"] as? Boolean ?: false)
        val hueShift = if (colorLock) 0f else (params["hueShift"] as? Number)?.toFloat() ?: 0f
        val grain = if (colorLock) 0f else ((params["grain"] as? Number)?.toFloat() ?: 0f) / 100f
        val watermarkText = (params["watermarkText"] as? String ?: "").trim()
        val jpegQuality = ((params["quality"] as? Number)?.toInt() ?: when (aiMode) {
            "helium" -> 95
            "argon" -> 93
            else -> 90
        }).coerceIn(75, 98)

        val hasColorEdits = abs(exposure) > 0.005f ||
            abs(brightness) > 0.005f ||
            abs(contrast) > 0.005f ||
            abs(saturation) > 0.005f ||
            abs(vibrance) > 0.005f ||
            abs(warmth) > 0.005f ||
            abs(tint) > 0.005f ||
            abs(highlights) > 0.005f ||
            abs(shadows) > 0.005f ||
            abs(fade) > 0.005f ||
            abs(sepia) > 0.005f ||
            abs(hueShift) > 0.5f ||
            grayscale ||
            vignette > 0.01f ||
            grain > 0.01f

        // Compute true target dimensions (2x, 4x multipliers + 2K/4K/8K/16K targets)
        val maxSideHardCap = 15360
        val (dstW, dstH) = when (resPreset) {
            "2x" -> computeTargetDims(src.width, src.height, min(maxSideHardCap, max(src.width, src.height) * 2))
            "4x" -> computeTargetDims(src.width, src.height, min(maxSideHardCap, max(src.width, src.height) * 4))
            "2k" -> computeTargetDims(src.width, src.height, 2560)
            "4k" -> computeTargetDims(src.width, src.height, 3840)
            "8k" -> computeTargetDims(src.width, src.height, 7680)
            "16k" -> computeTargetDims(src.width, src.height, 15360)
            else -> computeTargetDims(src.width, src.height, max(src.width, src.height))
        }

        // Unique timestamped preview file prevents stale Flutter image cache
        cleanupOldPreviews(context)
        val previewFile = File(context.cacheDir, "gen_preview_${System.currentTimeMillis()}.jpg")
        val modelReady = OnnxRealEsrganEngine.isModelReady(context)
        val useRealAi = engineChoice == "ai" && modelReady

        // Fast exact path ONLY for small/mid-res images (<= 1080px long edge) so huge 16MP photos
        // never stall for 1,200+ CPU tiles!
        if (useRealAi && !hasColorEdits && watermarkText.isEmpty() &&
            (resPreset == "2x" || resPreset == "4x") && max(src.width, src.height) <= 1080
        ) {
            val factor = if (resPreset == "2x") 2 else 4
            val fileName = "AiEnhancer_${factor}X_REALESRGAN_${System.currentTimeMillis()}.jpg"
            var outDims = dstW to dstH
            val (savedUri, fileSize) = writeToMediaStore(context, fileName, "image/jpeg") { out ->
                outDims = OnnxRealEsrganEngine.upscaleAndStreamToJpeg(
                    context = context,
                    src = src,
                    outputFactor = factor,
                    tileSizeRequested = tileSize,
                    tileOverlap = 8,
                    jpegQuality = jpegQuality,
                    outStream = out,
                    previewOutFile = previewFile,
                    cancelFlag = cancelFlag,
                    onProgress = onProgress
                )
            }
            src.recycle()
            val elapsed = System.currentTimeMillis() - startMs
            onProgress(1.0, "Generated ${outDims.first}×${outDims.second} (${factor}× AI)!")
            return PhotoResult(
                savedUri = savedUri,
                fileName = fileName,
                width = outDims.first,
                height = outDims.second,
                inputWidth = origInputW,
                inputHeight = origInputH,
                fileSizeBytes = fileSize,
                mode = aiMode,
                elapsedMs = elapsed,
                qualityPreset = resPreset.uppercase(),
                engineUsed = "Real-ESRGAN ${factor}× AI",
                previewPath = if (previewFile.exists()) previewFile.absolutePath else ""
            )
        }

        // Keep an exact-color reference bitmap (capped <= 3600px) so Real-ESRGAN restores sharp
        // edges while preserving 100% authentic original colors and true texture!
        val modeBoost = when (aiMode) {
            "helium" -> 1.25f
            "argon" -> 1.0f
            else -> 0.78f
        }
        val origLong = max(src.width, src.height)
        val masterMaxLong = when (aiMode) {
            "helium" -> 3840
            "argon" -> 3600
            else -> 3200
        }
        var refBmp: Bitmap? = null

        val usedAi = useRealAi
        if (usedAi) {
            // For soft high-MP phone photos (e.g. 3766x4247), scale restoration base gently so lens blur
            // shrinks into Real-ESRGAN's 3x3 receptive field AND inference finishes in ~10-20s!
            val restoreBaseLong = when (aiMode) {
                "helium" -> 1080
                "argon" -> 960
                else -> 800
            }
            var aiInput = src
            var ownAiInput = false
            if (origLong > restoreBaseLong) {
                val (rw, rh) = computeTargetDims(src.width, src.height, min(masterMaxLong, origLong))
                refBmp = if (rw == src.width && rh == src.height) {
                    src.copy(Bitmap.Config.ARGB_8888, false)
                } else {
                    Bitmap.createScaledBitmap(src, rw, rh, true)
                }
                val (bw, bh) = computeTargetDims(src.width, src.height, restoreBaseLong)
                aiInput = Bitmap.createScaledBitmap(src, bw, bh, true)
                ownAiInput = true
            } else {
                val (rw, rh) = computeTargetDims(src.width, src.height, min(masterMaxLong, origLong * 4))
                refBmp = Bitmap.createScaledBitmap(src, rw, rh, true)
            }

            onProgress(0.08, "Generating Real-ESRGAN AI detail (${aiInput.width}×${aiInput.height} base)...")
            val aiBmp = OnnxRealEsrganEngine.upscaleBitmap4x(
                context = context,
                input = aiInput,
                tileSizeRequested = tileSize,
                tileOverlap = 8,
                maxOutputLongEdge = if (origLong > restoreBaseLong) min(masterMaxLong, restoreBaseLong * 4) else min(4096, max(dstW, dstH)),
                cancelFlag = cancelFlag
            ) { p, msg ->
                onProgress(0.08 + p * 0.36, msg)
            }
            if (ownAiInput && aiInput !== src) aiInput.recycle()
            if (aiBmp !== src) src.recycle()
            src = aiBmp
        } else {
            val gpuLong = min(max(dstW, dstH), 4096).coerceAtLeast(min(origLong, 4096))
            val (gpuW, gpuH) = computeTargetDims(src.width, src.height, gpuLong)
            if (max(gpuW, gpuH) >= origLong || gpuLong >= 1280) {
                onProgress(0.14, "Running 2-pass GPU super-resolution shader...")
                val sharpIn = (((params["sharpness"] as? Number)?.toFloat() ?: 58f) / 100f).coerceIn(0.35f, 1.1f)
                val deblockIn = (((params["denoise"] as? Number)?.toFloat() ?: 26f) / 100f).coerceIn(0.12f, 0.75f)
                val lineIn = when (aiMode) {
                    "helium" -> 0.62f
                    "argon" -> 0.48f
                    else -> 0.34f
                }
                val gpuBmp = GpuSuperResShader.upscaleBitmap(src, gpuW, gpuH, sharpIn, deblockIn, lineIn)
                if (gpuBmp !== src) src.recycle()
                src = gpuBmp
            }
        }

        if (cancelFlag?.get() == true) {
            refBmp?.recycle()
            src.recycle()
            throw InterruptedException("Enhancement cancelled")
        }

        // Fuse AI-restored sharp structure with original true pixels & lock exact original colors
        var srcW = src.width
        var srcH = src.height
        if (srcW * srcH > 16_000_000) {
            val s = sqrt(16_000_000.0 / (srcW.toDouble() * srcH.toDouble()))
            val nw = max(64, (srcW * s).roundToInt())
            val nh = max(64, (srcH * s).roundToInt())
            val shrunk = Bitmap.createScaledBitmap(src, nw, nh, true)
            if (shrunk !== src) src.recycle()
            src = shrunk
            srcW = src.width
            srcH = src.height
        }
        val srcPixels = IntArray(srcW * srcH)
        src.getPixels(srcPixels, 0, srcW, 0, 0, srcW, srcH)
        src.recycle()

        if (usedAi && refBmp != null) {
            onProgress(0.45, "Fusing high-frequency detail & locking original colors...")
            val alignedRef = if (refBmp.width == srcW && refBmp.height == srcH) {
                refBmp
            } else {
                Bitmap.createScaledBitmap(refBmp, srcW, srcH, true).also { refBmp.recycle() }
            }
            val refPixels = IntArray(srcW * srcH)
            alignedRef.getPixels(refPixels, 0, srcW, 0, 0, srcW, srcH)
            alignedRef.recycle()
            val keepOrigWeight = if (origLong > 1400) 0.34f else 0.14f
            fuseDetailAndLockColor(srcPixels, refPixels, srcW, srcH, keepOrigWeight)
        } else {
            refBmp?.recycle()
        }

        // Always apply crisp Luma-Only multi-scale detail restoration (ZERO hue/saturation shift!)
        val fineBase = if (usedAi) 0.42f else (sharpness.coerceAtLeast(0.48f) * 0.78f)
        val microBase = if (usedAi) 0.24f else 0.34f
        val userScale = if (sharpness > 0.05f) (0.65f + sharpness * 0.7f) else 1.0f
        onProgress(0.48, "Enhancing edge crispness & micro-detail...")
        applyLumaDetailRestore(
            srcPixels, srcW, srcH,
            fineAmount = (fineBase * modeBoost * userScale).coerceIn(0.22f, 1.15f),
            microAmount = (microBase * modeBoost).coerceIn(0.14f, 0.58f)
        )

        if (!usedAi && !colorLock) {
            val effectiveDenoise = (denoise * modeBoost).coerceIn(0f, 0.8f)
            if (effectiveDenoise > 0.12f && srcW * srcH <= 4_500_000) {
                applyEdgeAwareDenoise(srcPixels, srcW, srcH, effectiveDenoise * 0.65f, passes = 1)
            }
        }

        val effectiveClarity = if (colorLock) 0f else (clarity * modeBoost).coerceIn(-0.5f, 1.0f)
        if (abs(effectiveClarity) > 0.05f && srcW * srcH <= 9_000_000) {
            applyLocalClarity(srcPixels, srcW, srcH, effectiveClarity * (if (usedAi) 0.32f else 0.5f))
        }

        // STRICT COLOR LOCK: only grade pixels when user explicitly changed color sliders in AI Studio!
        if (hasColorEdits) {
            onProgress(0.50, "Grading color & dynamic range...")
            applyColorGrading(
                srcPixels, srcW, srcH,
                exposure, brightness, contrast, saturation, vibrance,
                warmth, tint, highlights, shadows, fade, sepia, grayscale, hueShift
            )
        }

        // Save crisp real enhanced preview JPEG (unique filename, max 2560px)
        val prevBmp = Bitmap.createBitmap(srcW, srcH, Bitmap.Config.ARGB_8888).apply {
            setPixels(srcPixels, 0, srcW, 0, 0, srcW, srcH)
        }
        savePreviewBitmap(prevBmp, previewFile)
        prevBmp.recycle()

        var wmBitmap: Bitmap? = null
        var wmDstX = 0
        var wmDstY = 0
        if (watermarkText.isNotEmpty()) {
            wmBitmap = renderWatermarkBitmap(watermarkText, dstW, dstH)
            wmDstX = (dstW - wmBitmap.width - (dstW * 0.032f).toInt()).coerceAtLeast(0)
            wmDstY = (dstH - wmBitmap.height - (dstH * 0.032f).toInt()).coerceAtLeast(0)
        }
        val wmPixels = wmBitmap?.let {
            val arr = IntArray(it.width * it.height)
            it.getPixels(arr, 0, it.width, 0, 0, it.width, it.height)
            arr
        }
        val wmW = wmBitmap?.width ?: 0
        val wmH = wmBitmap?.height ?: 0
        wmBitmap?.recycle()

        val useCubic = aiMode != "neon"
        val tag = if (usedAi) "REALESRGAN_HD" else "GPU2PASS_HD"
        val engineLabel = if (usedAi) "Real-ESRGAN + Luma HD" else "2-Pass GPU + Luma HD"
        val fileName = "AiEnhancer_${resPreset.uppercase()}_${tag}_${System.currentTimeMillis()}.jpg"
        onProgress(0.52, "Streaming ${dstW}×${dstH} ${resPreset.uppercase()} JPEG...")

        val (savedUri, fileSize) = writeToMediaStore(context, fileName, "image/jpeg") { out ->
            val encoder = StreamingJpegEncoder(out, dstW, dstH, jpegQuality)
            val stripBuffer = IntArray(dstW * 16)
            val xScale = (srcW - 1).toFloat() / max(1, dstW - 1).toFloat()
            val yScale = (srcH - 1).toFloat() / max(1, dstH - 1).toFloat()

            // Precompute horizontal coordinate tables for speed
            val xIdx = IntArray(dstW) { (it * xScale).toInt().coerceIn(0, srcW - 1) }
            val xFrac = FloatArray(dstW) { (it * xScale) - xIdx[it] }

            val halfW = dstW * 0.5f
            val halfH = dstH * 0.5f
            val invRad = 1.0f / sqrt(halfW * halfW + halfH * halfH).coerceAtLeast(1f)
            val hasVignette = vignette > 0.01f
            val hasGrain = grain > 0.01f
            val grainAmp = grain * 18f
            // Inline luma-only CAS edge crispness when streaming above master resolution (4K/8K/16K)
            val microSharp = if (dstW > srcW && dstW >= 3200) (0.28f * modeBoost).coerceIn(0.18f, 0.42f) else 0f

            var seed = 0x5A3C91F7

            var y = 0
            while (y < dstH) {
                if (cancelFlag?.get() == true) throw InterruptedException("Enhancement cancelled")
                val validRows = min(16, dstH - y)
                for (r in 0 until validRows) {
                    val outY = y + r
                    val syF = outY * yScale
                    val sy = syF.toInt().coerceIn(0, srcH - 1)
                    val fy = syF - sy
                    val rowOff = r * dstW
                    val dyNorm = (outY - halfH) * invRad
                    val dy2 = dyNorm * dyNorm

                    if (useCubic) {
                        val y0 = (sy - 1).coerceAtLeast(0) * srcW
                        val y1 = sy * srcW
                        val y2 = (sy + 1).coerceAtMost(srcH - 1) * srcW
                        val y3 = (sy + 2).coerceAtMost(srcH - 1) * srcW

                        val wy0 = cubicWeight(1f + fy)
                        val wy1 = cubicWeight(fy)
                        val wy2 = cubicWeight(1f - fy)
                        val wy3 = cubicWeight(2f - fy)
                        val rOffs = intArrayOf(y0, y1, y2, y3)
                        val wys = floatArrayOf(wy0, wy1, wy2, wy3)

                        for (x in 0 until dstW) {
                            val sx = xIdx[x]
                            val fx = xFrac[x]
                            val x0 = (sx - 1).coerceAtLeast(0)
                            val x1 = sx
                            val x2 = (sx + 1).coerceAtMost(srcW - 1)
                            val x3 = (sx + 2).coerceAtMost(srcW - 1)

                            val wx0 = cubicWeight(1f + fx)
                            val wx1 = cubicWeight(fx)
                            val wx2 = cubicWeight(1f - fx)
                            val wx3 = cubicWeight(2f - fx)

                            var rr = 0f
                            var gg = 0f
                            var bb = 0f

                            // Inline 4x4 Catmull-Rom with zero inner allocations
                            for (j in 0 until 4) {
                                val ro = rOffs[j]
                                val wy = wys[j]
                                val p0 = srcPixels[ro + x0]
                                val p1 = srcPixels[ro + x1]
                                val p2 = srcPixels[ro + x2]
                                val p3 = srcPixels[ro + x3]

                                val cr = ((p0 ushr 16) and 0xFF) * wx0 +
                                    ((p1 ushr 16) and 0xFF) * wx1 +
                                    ((p2 ushr 16) and 0xFF) * wx2 +
                                    ((p3 ushr 16) and 0xFF) * wx3
                                val cg = ((p0 ushr 8) and 0xFF) * wx0 +
                                    ((p1 ushr 8) and 0xFF) * wx1 +
                                    ((p2 ushr 8) and 0xFF) * wx2 +
                                    ((p3 ushr 8) and 0xFF) * wx3
                                val cb = (p0 and 0xFF) * wx0 +
                                    (p1 and 0xFF) * wx1 +
                                    (p2 and 0xFF) * wx2 +
                                    (p3 and 0xFF) * wx3

                                rr += cr * wy
                                gg += cg * wy
                                bb += cb * wy
                            }

                            if (hasVignette) {
                                val dxNorm = (x - halfW) * invRad
                                val d2 = dxNorm * dxNorm + dy2
                                val vig = (1f - vignette * 0.85f * (d2 * d2).coerceAtMost(1.2f)).coerceIn(0.15f, 1f)
                                rr *= vig; gg *= vig; bb *= vig
                            }
                            if (hasGrain) {
                                seed = seed * 1664525 + 1013904223
                                val n = (((seed ushr 24) and 0xFF) / 127.5f - 1f) * grainAmp
                                rr += n; gg += n; bb += n
                            }
                            val ir = rr.roundToInt().coerceIn(0, 255)
                            val ig = gg.roundToInt().coerceIn(0, 255)
                            val ib = bb.roundToInt().coerceIn(0, 255)
                            stripBuffer[rowOff + x] = (0xFF shl 24) or (ir shl 16) or (ig shl 8) or ib
                        }
                    } else {
                        val y1 = sy * srcW
                        val y2 = (sy + 1).coerceAtMost(srcH - 1) * srcW
                        val invFy = 1f - fy
                        for (x in 0 until dstW) {
                            val sx = xIdx[x]
                            val fx = xFrac[x]
                            val invFx = 1f - fx
                            val x2 = (sx + 1).coerceAtMost(srcW - 1)

                            val p00 = srcPixels[y1 + sx]
                            val p10 = srcPixels[y1 + x2]
                            val p01 = srcPixels[y2 + sx]
                            val p11 = srcPixels[y2 + x2]

                            val w00 = invFx * invFy
                            val w10 = fx * invFy
                            val w01 = invFx * fy
                            val w11 = fx * fy

                            var rr = ((p00 ushr 16) and 0xFF) * w00 + ((p10 ushr 16) and 0xFF) * w10 +
                                ((p01 ushr 16) and 0xFF) * w01 + ((p11 ushr 16) and 0xFF) * w11
                            var gg = ((p00 ushr 8) and 0xFF) * w00 + ((p10 ushr 8) and 0xFF) * w10 +
                                ((p01 ushr 8) and 0xFF) * w01 + ((p11 ushr 8) and 0xFF) * w11
                            var bb = (p00 and 0xFF) * w00 + (p10 and 0xFF) * w10 +
                                (p01 and 0xFF) * w01 + (p11 and 0xFF) * w11

                            if (hasVignette) {
                                val dxNorm = (x - halfW) * invRad
                                val d2 = dxNorm * dxNorm + dy2
                                val vig = (1f - vignette * 0.85f * (d2 * d2).coerceAtMost(1.2f)).coerceIn(0.15f, 1f)
                                rr *= vig; gg *= vig; bb *= vig
                            }
                            if (hasGrain) {
                                seed = seed * 1664525 + 1013904223
                                val n = (((seed ushr 24) and 0xFF) / 127.5f - 1f) * grainAmp
                                rr += n; gg += n; bb += n
                            }

                            val ir = rr.roundToInt().coerceIn(0, 255)
                            val ig = gg.roundToInt().coerceIn(0, 255)
                            val ib = bb.roundToInt().coerceIn(0, 255)
                            stripBuffer[rowOff + x] = (0xFF shl 24) or (ir shl 16) or (ig shl 8) or ib
                        }
                    }

                    // Inline luma-only edge boost inside 16-row strip so 4K/8K/16K stays razor-sharp with 0% color shift
                    if (microSharp > 0f) {
                        for (x in 1 until dstW - 1) {
                            val idx = rowOff + x
                            val c = stripBuffer[idx]
                            val l = stripBuffer[idx - 1]
                            val rt = stripBuffer[idx + 1]
                            val cr = (c ushr 16) and 0xFF
                            val cg = (c ushr 8) and 0xFF
                            val cb = c and 0xFF
                            val lc = (cr * 54 + cg * 183 + cb * 19) ushr 8
                            val ll = (((l ushr 16) and 0xFF) * 54 + ((l ushr 8) and 0xFF) * 183 + (l and 0xFF) * 19) ushr 8
                            val lr = (((rt ushr 16) and 0xFF) * 54 + ((rt ushr 8) and 0xFF) * 183 + (rt and 0xFF) * 19) ushr 8
                            val diff = lc - ((ll + lr) ushr 1)
                            if (abs(diff) < 3) continue
                            val dy = (diff * microSharp).roundToInt().coerceIn(-18, 18)
                            val nr = (cr + dy).coerceIn(0, 255)
                            val ng = (cg + dy).coerceIn(0, 255)
                            val nb = (cb + dy).coerceIn(0, 255)
                            stripBuffer[idx] = (0xFF shl 24) or (nr shl 16) or (ng shl 8) or nb
                        }
                    }

                    // Alpha-blend watermark overlay onto matching strip row
                    if (wmPixels != null && outY >= wmDstY && outY < wmDstY + wmH) {
                        val wy = (outY - wmDstY) * wmW
                        for (wx in 0 until wmW) {
                            val dx = wmDstX + wx
                            if (dx >= dstW) break
                            val wp = wmPixels[wy + wx]
                            val a = (wp ushr 24) and 0xFF
                            if (a > 0) {
                                val fa = a / 255f
                                val invA = 1f - fa
                                val bg = stripBuffer[rowOff + dx]
                                val rr = (((wp ushr 16) and 0xFF) * fa + ((bg ushr 16) and 0xFF) * invA).roundToInt().coerceIn(0, 255)
                                val gg = (((wp ushr 8) and 0xFF) * fa + ((bg ushr 8) and 0xFF) * invA).roundToInt().coerceIn(0, 255)
                                val bb = ((wp and 0xFF) * fa + (bg and 0xFF) * invA).roundToInt().coerceIn(0, 255)
                                stripBuffer[rowOff + dx] = (0xFF shl 24) or (rr shl 16) or (gg shl 8) or bb
                            }
                        }
                    }
                }

                encoder.writeStrip(stripBuffer, validRows)
                y += 16
                if ((y / 16) % 8 == 0 || y >= dstH) {
                    val pct = 0.52 + 0.46 * (min(y, dstH).toDouble() / dstH.toDouble())
                    onProgress(pct.coerceIn(0.52, 0.98), "Generating ${resPreset.uppercase()} ${min(y, dstH)}/$dstH px...")
                }
            }
            encoder.finish()
        }

        val elapsed = System.currentTimeMillis() - startMs
        onProgress(1.0, "Generated ${dstW}×${dstH} ${resPreset.uppercase()}!")
        return PhotoResult(
            savedUri = savedUri,
            fileName = fileName,
            width = dstW,
            height = dstH,
            inputWidth = origInputW,
            inputHeight = origInputH,
            fileSizeBytes = fileSize,
            mode = aiMode,
            elapsedMs = elapsed,
            qualityPreset = resPreset.uppercase(),
            engineUsed = engineLabel,
            previewPath = if (previewFile.exists()) previewFile.absolutePath else ""
        )
    }

    private fun cleanupOldPreviews(context: Context) {
        try {
            val files = context.cacheDir.listFiles() ?: return
            for (f in files) {
                if (f.name.startsWith("gen_preview_") || f.name == "last_enhanced_preview.jpg") {
                    f.delete()
                }
            }
        } catch (_: Exception) {}
    }

    /**
     * Fuses Real-ESRGAN's crisp denoised structure with genuine original high-frequency texture,
     * then locks global brightness & chroma back to the original reference (0% color drift).
     */
    private fun fuseDetailAndLockColor(
        aiPx: IntArray,
        refPx: IntArray,
        w: Int,
        h: Int,
        keepOrigWeight: Float
    ) {
        val total = (w * h).toLong().coerceAtLeast(1L)
        var sumAiR = 0L; var sumAiG = 0L; var sumAiB = 0L
        var sumRefR = 0L; var sumRefG = 0L; var sumRefB = 0L
        var step = 1
        while ((total / step) > 250_000L) step *= 2
        var samples = 0L
        var i = 0
        while (i < aiPx.size) {
            val a = aiPx[i]
            val r = refPx[i]
            sumAiR += (a ushr 16) and 0xFF
            sumAiG += (a ushr 8) and 0xFF
            sumAiB += a and 0xFF
            sumRefR += (r ushr 16) and 0xFF
            sumRefG += (r ushr 8) and 0xFF
            sumRefB += r and 0xFF
            samples++
            i += step
        }
        val n = max(1L, samples).toFloat()
        val biasR = ((sumRefR - sumAiR) / n).coerceIn(-18f, 18f)
        val biasG = ((sumRefG - sumAiG) / n).coerceIn(-18f, 18f)
        val biasB = ((sumRefB - sumAiB) / n).coerceIn(-18f, 18f)

        val wOrig = keepOrigWeight.coerceIn(0.05f, 0.45f)
        val wAi = 1f - wOrig
        for (idx in aiPx.indices) {
            val a = aiPx[idx]
            val r = refPx[idx]
            val ar = (((a ushr 16) and 0xFF) + biasR).coerceIn(0f, 255f)
            val ag = (((a ushr 8) and 0xFF) + biasG).coerceIn(0f, 255f)
            val ab = ((a and 0xFF) + biasB).coerceIn(0f, 255f)

            val rr = ((r ushr 16) and 0xFF).toFloat()
            val rg = ((r ushr 8) and 0xFF).toFloat()
            val rb = (r and 0xFF).toFloat()

            // Blend AI sharpness with authentic original pixel detail
            val lumAi = 0.2126f * ar + 0.7152f * ag + 0.0722f * ab
            val lumRef = 0.2126f * rr + 0.7152f * rg + 0.0722f * rb
            val lumMix = lumAi * wAi + lumRef * wOrig

            // Lock chroma tightly to original so skin tone, sky, and clothes never shift color
            val refDr = rr - lumRef
            val refDg = rg - lumRef
            val refDb = rb - lumRef
            val outR = (lumMix + refDr).roundToInt().coerceIn(0, 255)
            val outG = (lumMix + refDg).roundToInt().coerceIn(0, 255)
            val outB = (lumMix + refDb).roundToInt().coerceIn(0, 255)
            aiPx[idx] = (0xFF shl 24) or (outR shl 16) or (outG shl 8) or outB
        }
    }

    /**
     * Multi-scale BT.709 Luma-Only detail restoration:
     * - Fine radius-1 unsharp mask brings back hair strands, eyelashes & fabric texture.
     * - Medium radius-3 local micro-contrast removes camera haze/softness without touching colors.
     */
    private fun applyLumaDetailRestore(
        px: IntArray,
        w: Int,
        h: Int,
        fineAmount: Float,
        microAmount: Float
    ) {
        val len = px.size
        val lum = IntArray(len)
        for (i in 0 until len) {
            val c = px[i]
            val r = (c ushr 16) and 0xFF
            val g = (c ushr 8) and 0xFF
            val b = c and 0xFF
            lum[i] = (r * 54 + g * 183 + b * 19) ushr 8
        }
        val blur1 = IntArray(len)
        val blur3 = IntArray(len)
        val tmp = IntArray(len)
        boxBlurLuma(lum, blur1, tmp, w, h, radius = 1)
        boxBlurLuma(lum, blur3, tmp, w, h, radius = 3)

        for (i in 0 until len) {
            val y = lum[i]
            val dFine = y - blur1[i]
            val dMicro = y - blur3[i]
            // Noise coring suppresses flat ISO grain while keeping real edges crisp
            val fine = if (abs(dFine) <= 2) 0f else dFine * fineAmount
            val micro = if (abs(dMicro) <= 2) 0f else dMicro * microAmount
            val dy = (fine + micro).roundToInt().coerceIn(-30, 30)
            if (dy == 0) continue
            val c = px[i]
            val nr = (((c ushr 16) and 0xFF) + dy).coerceIn(0, 255)
            val ng = (((c ushr 8) and 0xFF) + dy).coerceIn(0, 255)
            val nb = ((c and 0xFF) + dy).coerceIn(0, 255)
            px[i] = (0xFF shl 24) or (nr shl 16) or (ng shl 8) or nb
        }
    }

    private fun boxBlurLuma(src: IntArray, dst: IntArray, tmp: IntArray, w: Int, h: Int, radius: Int) {
        val denom = radius * 2 + 1
        // Horizontal sliding-window sum for O(w*h) speed
        for (y in 0 until h) {
            val yo = y * w
            var sum = 0
            for (k in -radius..radius) {
                sum += src[yo + k.coerceIn(0, w - 1)]
            }
            for (x in 0 until w) {
                tmp[yo + x] = sum / denom
                val removeX = (x - radius).coerceIn(0, w - 1)
                val addX = (x + radius + 1).coerceIn(0, w - 1)
                sum += src[yo + addX] - src[yo + removeX]
            }
        }
        // Vertical sliding-window sum
        for (x in 0 until w) {
            var sum = 0
            for (k in -radius..radius) {
                sum += tmp[k.coerceIn(0, h - 1) * w + x]
            }
            for (y in 0 until h) {
                dst[y * w + x] = sum / denom
                val removeY = (y - radius).coerceIn(0, h - 1)
                val addY = (y + radius + 1).coerceIn(0, h - 1)
                sum += tmp[addY * w + x] - tmp[removeY * w + x]
            }
        }
    }

    private fun savePreviewBitmap(bmp: Bitmap, dest: File) {
        try {
            val scale = min(1.0, 2560.0 / max(bmp.width, bmp.height).toDouble())
            val out = if (scale < 1.0) {
                Bitmap.createScaledBitmap(
                    bmp,
                    max(1, (bmp.width * scale).roundToInt()),
                    max(1, (bmp.height * scale).roundToInt()),
                    true
                )
            } else bmp
            FileOutputStream(dest).use { fos ->
                out.compress(Bitmap.CompressFormat.JPEG, 92, fos)
            }
            if (out !== bmp) out.recycle()
        } catch (_: Exception) {}
    }

    private fun cubicWeight(xRaw: Float): Float {
        val x = abs(xRaw)
        val a = -0.5f // Catmull-Rom spline for crisp detail without overshoot ringing
        return when {
            x <= 1f -> (a + 2f) * x * x * x - (a + 3f) * x * x + 1f
            x < 2f -> a * x * x * x - 5f * a * x * x + 8f * a * x - 4f * a
            else -> 0f
        }
    }

    private fun decodeWithExif(path: String): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        // Preserve full native resolution up to 4096px long edge for real 2x/4x AI upscaling
        var sample = 1
        while (max(bounds.outWidth / sample, bounds.outHeight / sample) > 4096) {
            sample *= 2
        }
        val opts = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        var bmp = BitmapFactory.decodeFile(path, opts) ?: return null
        try {
            val exif = ExifInterface(path)
            val orientation = exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
            val m = Matrix()
            when (orientation) {
                ExifInterface.ORIENTATION_ROTATE_90 -> m.postRotate(90f)
                ExifInterface.ORIENTATION_ROTATE_180 -> m.postRotate(180f)
                ExifInterface.ORIENTATION_ROTATE_270 -> m.postRotate(270f)
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> m.postScale(-1f, 1f)
                ExifInterface.ORIENTATION_FLIP_VERTICAL -> m.postScale(1f, -1f)
                else -> return bmp
            }
            val rotated = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
            if (rotated !== bmp) bmp.recycle()
            bmp = rotated
        } catch (_: Exception) {
        }
        return bmp
    }

    private fun cropToAspect(src: Bitmap, aspect: String): Bitmap {
        val targetRatio = when (aspect) {
            "1:1" -> 1f
            "4:5" -> 4f / 5f
            "9:16" -> 9f / 16f
            "16:9" -> 16f / 9f
            "21:9" -> 21f / 9f
            else -> return src
        }
        val srcRatio = src.width.toFloat() / src.height.toFloat()
        if (abs(srcRatio - targetRatio) < 0.01f) return src
        val cropW: Int
        val cropH: Int
        if (srcRatio > targetRatio) {
            cropH = src.height
            cropW = (cropH * targetRatio).roundToInt().coerceIn(1, src.width)
        } else {
            cropW = src.width
            cropH = (cropW / targetRatio).roundToInt().coerceIn(1, src.height)
        }
        val x = ((src.width - cropW) / 2).coerceAtLeast(0)
        val y = ((src.height - cropH) / 2).coerceAtLeast(0)
        val out = Bitmap.createBitmap(src, x, y, cropW, cropH)
        if (out !== src) src.recycle()
        return out
    }

    private fun computeTargetDims(srcW: Int, srcH: Int, longEdge: Int): Pair<Int, Int> {
        val curLong = max(srcW, srcH)
        if (curLong == longEdge) return even(srcW) to even(srcH)
        val scale = longEdge.toDouble() / curLong.toDouble()
        val w = (srcW * scale).roundToInt().coerceIn(64, 15360)
        val h = (srcH * scale).roundToInt().coerceIn(64, 15360)
        return even(w) to even(h)
    }

    private fun even(v: Int): Int = if (v % 2 == 0) v else v - 1

    private fun applyEdgeAwareDenoise(px: IntArray, w: Int, h: Int, strength: Float, passes: Int) {
        val tmp = IntArray(px.size)
        val sigmaColor = 18f + strength * 42f
        val inv2Sig2 = 1f / (2f * sigmaColor * sigmaColor)

        repeat(passes) {
            System.arraycopy(px, 0, tmp, 0, px.size)
            for (y in 1 until h - 1) {
                val yo = y * w
                for (x in 1 until w - 1) {
                    val idx = yo + x
                    val c = tmp[idx]
                    val cr = (c ushr 16) and 0xFF
                    val cg = (c ushr 8) and 0xFF
                    val cb = c and 0xFF

                    var sumR = cr.toFloat()
                    var sumG = cg.toFloat()
                    var sumB = cb.toFloat()
                    var wSum = 1f

                    for (dy in -1..1) {
                        val no = (y + dy) * w
                        for (dx in -1..1) {
                            if (dx == 0 && dy == 0) continue
                            val n = tmp[no + x + dx]
                            val nr = (n ushr 16) and 0xFF
                            val ng = (n ushr 8) and 0xFF
                            val nb = n and 0xFF
                            val diff2 = ((nr - cr) * (nr - cr) + (ng - cg) * (ng - cg) + (nb - cb) * (nb - cb)).toFloat() * 0.333f
                            val weight = exp((-diff2 * inv2Sig2).toDouble()).toFloat() * 0.65f
                            sumR += nr * weight
                            sumG += ng * weight
                            sumB += nb * weight
                            wSum += weight
                        }
                    }

                    val outR = (cr + ((sumR / wSum) - cr) * strength).roundToInt().coerceIn(0, 255)
                    val outG = (cg + ((sumG / wSum) - cg) * strength).roundToInt().coerceIn(0, 255)
                    val outB = (cb + ((sumB / wSum) - cb) * strength).roundToInt().coerceIn(0, 255)
                    px[idx] = (0xFF shl 24) or (outR shl 16) or (outG shl 8) or outB
                }
            }
        }
    }

    private fun applyLocalClarity(px: IntArray, w: Int, h: Int, amount: Float) {
        val blur = IntArray(px.size)
        boxBlur3x3(px, blur, w, h, radius = 3)
        for (i in px.indices) {
            val c = px[i]
            val b = blur[i]
            val cr = (c ushr 16) and 0xFF
            val cg = (c ushr 8) and 0xFF
            val cb = c and 0xFF
            val lum = (0.299f * cr + 0.587f * cg + 0.114f * cb) / 255f
            // Focus clarity on midtones for natural HDR depth
            val midMask = 1f - abs(lum - 0.5f) * 1.4f
            val k = amount * midMask.coerceIn(0.2f, 1f)
            val nr = (cr + (cr - ((b ushr 16) and 0xFF)) * k).roundToInt().coerceIn(0, 255)
            val ng = (cg + (cg - ((b ushr 8) and 0xFF)) * k).roundToInt().coerceIn(0, 255)
            val nb = (cb + (cb - (b and 0xFF)) * k).roundToInt().coerceIn(0, 255)
            px[i] = (0xFF shl 24) or (nr shl 16) or (ng shl 8) or nb
        }
    }

    private fun applyUnsharpMask(px: IntArray, w: Int, h: Int, amount: Float) {
        val blur = IntArray(px.size)
        boxBlur3x3(px, blur, w, h, radius = 1)
        for (i in px.indices) {
            val c = px[i]
            val b = blur[i]
            val cr = (c ushr 16) and 0xFF
            val cg = (c ushr 8) and 0xFF
            val cb = c and 0xFF
            val dr = cr - ((b ushr 16) and 0xFF)
            val dg = cg - ((b ushr 8) and 0xFF)
            val db = cb - (b and 0xFF)
            // Soft threshold avoids boosting flat noise
            val mag = abs(dr) + abs(dg) + abs(db)
            if (mag < 5) continue
            val nr = (cr + dr * amount).roundToInt().coerceIn(0, 255)
            val ng = (cg + dg * amount).roundToInt().coerceIn(0, 255)
            val nb = (cb + db * amount).roundToInt().coerceIn(0, 255)
            px[i] = (0xFF shl 24) or (nr shl 16) or (ng shl 8) or nb
        }
    }

    private fun boxBlur3x3(src: IntArray, dst: IntArray, w: Int, h: Int, radius: Int) {
        System.arraycopy(src, 0, dst, 0, src.size)
        val tmp = IntArray(src.size)
        val denom = radius * 2 + 1
        // Horizontal
        for (y in 0 until h) {
            val yo = y * w
            for (x in 0 until w) {
                var sr = 0; var sg = 0; var sb = 0
                for (dx in -radius..radius) {
                    val p = src[yo + (x + dx).coerceIn(0, w - 1)]
                    sr += (p ushr 16) and 0xFF
                    sg += (p ushr 8) and 0xFF
                    sb += p and 0xFF
                }
                tmp[yo + x] = (0xFF shl 24) or ((sr / denom) shl 16) or ((sg / denom) shl 8) or (sb / denom)
            }
        }
        // Vertical
        for (y in 0 until h) {
            val yo = y * w
            for (x in 0 until w) {
                var sr = 0; var sg = 0; var sb = 0
                for (dy in -radius..radius) {
                    val p = tmp[(y + dy).coerceIn(0, h - 1) * w + x]
                    sr += (p ushr 16) and 0xFF
                    sg += (p ushr 8) and 0xFF
                    sb += p and 0xFF
                }
                dst[yo + x] = (0xFF shl 24) or ((sr / denom) shl 16) or ((sg / denom) shl 8) or (sb / denom)
            }
        }
    }

    private fun applyColorGrading(
        px: IntArray,
        w: Int,
        h: Int,
        exposure: Float,
        brightness: Float,
        contrast: Float,
        saturation: Float,
        vibrance: Float,
        warmth: Float,
        tint: Float,
        highlights: Float,
        shadows: Float,
        fade: Float,
        sepia: Float,
        grayscale: Boolean,
        hueShift: Float
    ) {
        val expMul = 2.0.pow(exposure.toDouble() * 1.6).toFloat()
        val conMul = (1f + contrast * 0.9f).coerceIn(0.2f, 2.2f)
        val satMul = if (grayscale) 0f else (1f + saturation).coerceIn(0f, 2.5f)
        val hueRad = (hueShift * PI / 180.0).toFloat()
        val cosH = cos(hueRad)
        val sinH = sin(hueRad)
        val hasHue = abs(hueShift) > 0.5f

        for (i in 0 until w * h) {
            val p = px[i]
            var r = ((p ushr 16) and 0xFF) / 255f
            var g = ((p ushr 8) and 0xFF) / 255f
            var b = (p and 0xFF) / 255f

            // Exposure & brightness
            r = r * expMul + brightness * 0.35f
            g = g * expMul + brightness * 0.35f
            b = b * expMul + brightness * 0.35f

            // Shadows / Highlights tone recovery
            val lum = (0.299f * r + 0.587f * g + 0.114f * b).coerceIn(0f, 1f)
            if (shadows != 0f) {
                val sMask = (1f - lum) * (1f - lum)
                val shift = shadows * 0.35f * sMask
                r += shift; g += shift; b += shift
            }
            if (highlights != 0f) {
                val hMask = lum * lum
                val shift = highlights * 0.35f * hMask
                r += shift; g += shift; b += shift
            }

            // Warmth & Tint
            r += warmth * 0.16f + tint * 0.04f
            g -= tint * 0.10f
            b -= warmth * 0.16f - tint * 0.04f

            // Contrast around mid-gray
            r = (r - 0.5f) * conMul + 0.5f
            g = (g - 0.5f) * conMul + 0.5f
            b = (b - 0.5f) * conMul + 0.5f

            // Saturation + Vibrance
            val curLum = 0.299f * r + 0.587f * g + 0.114f * b
            val curSat = (max(r, max(g, b)) - min(r, min(g, b))).coerceIn(0f, 1f)
            val vibBoost = if (grayscale) 0f else vibrance * (1f - curSat) * 0.9f
            val totalSat = (satMul + vibBoost).coerceIn(0f, 2.8f)
            r = curLum + (r - curLum) * totalSat
            g = curLum + (g - curLum) * totalSat
            b = curLum + (b - curLum) * totalSat

            // Optional Hue rotation
            if (hasHue && !grayscale) {
                val u = 0.299f
                val v = 0.587f
                val z = 0.114f
                val m00 = u + cosH * (1f - u) + sinH * (-u)
                val m01 = v + cosH * (-v) + sinH * 0.143f
                val m02 = z + cosH * (-z) + sinH * (-(1f - z))
                val m10 = u + cosH * (-u) + sinH * (-0.283f)
                val m11 = v + cosH * (1f - v) + sinH * 0.140f
                val m12 = z + cosH * (-z) + sinH * z
                val m20 = u + cosH * (-u) + sinH * (1f - u)
                val m21 = v + cosH * (-v) + sinH * (-0.283f)
                val m22 = z + cosH * (1f - z) + sinH * 0.313f
                val nr = r * m00 + g * m01 + b * m02
                val ng = r * m10 + g * m11 + b * m12
                val nb = r * m20 + g * m21 + b * m22
                r = nr; g = ng; b = nb
            }

            // Sepia blend
            if (sepia > 0.01f) {
                val sr = 0.393f * r + 0.769f * g + 0.189f * b
                val sg = 0.349f * r + 0.686f * g + 0.168f * b
                val sb = 0.272f * r + 0.534f * g + 0.131f * b
                val t = sepia.coerceIn(0f, 1f)
                r = r * (1f - t) + sr * t
                g = g * (1f - t) + sg * t
                b = b * (1f - t) + sb * t
            }

            // Fade / matte lifted blacks
            if (fade > 0.01f) {
                val lift = fade * 0.18f
                r = r * (1f - lift) + lift
                g = g * (1f - lift) + lift
                b = b * (1f - lift) + lift
            }

            val ir = (r * 255f).roundToInt().coerceIn(0, 255)
            val ig = (g * 255f).roundToInt().coerceIn(0, 255)
            val ib = (b * 255f).roundToInt().coerceIn(0, 255)
            px[i] = (0xFF shl 24) or (ir shl 16) or (ig shl 8) or ib
        }
    }

    private fun renderWatermarkBitmap(text: String, dstW: Int, dstH: Int): Bitmap {
        val textSize = (min(dstW, dstH) * 0.032f).coerceIn(22f, 220f)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(215, 255, 255, 255)
            this.textSize = textSize
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            setShadowLayer(textSize * 0.22f, 0f, textSize * 0.08f, Color.argb(170, 0, 0, 0))
        }
        val pad = (textSize * 0.65f).toInt()
        val textW = paint.measureText(text).toInt().coerceAtLeast(16)
        val fm = paint.fontMetrics
        val textH = (fm.descent - fm.ascent).toInt().coerceAtLeast(16)
        val bmp = Bitmap.createBitmap(textW + pad * 2, textH + pad * 2, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(95, 10, 12, 22)
        }
        val radius = (textH + pad * 2) * 0.5f
        canvas.drawRoundRect(0f, 0f, bmp.width.toFloat(), bmp.height.toFloat(), radius, radius, bgPaint)
        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(110, 255, 255, 255)
            style = Paint.Style.STROKE
            strokeWidth = (textSize * 0.045f).coerceAtLeast(1.5f)
        }
        canvas.drawRoundRect(1f, 1f, bmp.width - 1f, bmp.height - 1f, radius, radius, borderPaint)
        canvas.drawText(text, pad.toFloat(), pad - fm.ascent, paint)
        return bmp
    }

    internal fun writeToMediaStore(
        context: Context,
        fileName: String,
        mimeType: String,
        writer: (java.io.OutputStream) -> Unit
    ): Pair<String, Long> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val isVideo = mimeType.startsWith("video/")
            val collection = if (isVideo) {
                MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            } else {
                MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            }
            val relPath = if (isVideo) {
                "${Environment.DIRECTORY_MOVIES}/AiEnhancer"
            } else {
                "${Environment.DIRECTORY_PICTURES}/AiEnhancer"
            }
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relPath)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = context.contentResolver.insert(collection, values)
                ?: throw IllegalStateException("MediaStore insert failed")
            try {
                context.contentResolver.openOutputStream(uri)?.use { out ->
                    writer(out)
                } ?: throw IllegalStateException("Cannot open MediaStore output stream")
                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                context.contentResolver.update(uri, values, null, null)
                val size = try {
                    context.contentResolver.openFileDescriptor(uri, "r")?.use { it.statSize } ?: 0L
                } catch (_: Exception) { 0L }
                uri.toString() to size
            } catch (e: Exception) {
                context.contentResolver.delete(uri, null, null)
                throw e
            }
        } else {
            val dir = File(
                context.getExternalFilesDir(
                    if (mimeType.startsWith("video/")) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
                ),
                "AiEnhancer"
            ).apply { mkdirs() }
            val outFile = File(dir, fileName)
            FileOutputStream(outFile).use { out -> writer(out) }
            android.net.Uri.fromFile(outFile).toString() to outFile.length()
        }
    }
}
