package com.ai.enhancer

import android.content.Context
import android.graphics.SurfaceTexture
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.opengl.Matrix
import android.view.Surface
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.FloatBuffer
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Upgraded video editing & super-resolution engine:
 * - Queries MediaCodecList(ALL_CODECS): hardware encoder first, software fallback
 *   (c2.android.hevc.encoder, c2.android.avc.encoder, OMX.google.*) for true 2K/4K output.
 * - BT.709 limited-range color tags (STANDARD_BT709, RANGE_LIMITED, TRANSFER_SDR_VIDEO)
 *   and BT.709 shader luminance so videos never look washed-out.
 * - Portrait videos encoded using landscape dimensions + -90f shader rotation
 *   + MediaMuxer.setOrientationHint(90) so output never squashes or tilts sideways.
 * - 2-Pass GPU Super-Resolution Shader (Catmull-Rom de-blocking FBO -> Anime4K Sobel + CAS).
 * - Saves directly to Movies/AiEnhancer/.
 */
object VideoEditEngine {

    data class VideoResult(
        val savedUri: String,
        val fileName: String,
        val width: Int,
        val height: Int,
        val inputWidth: Int,
        val inputHeight: Int,
        val durationMs: Long,
        val fileSizeBytes: Long,
        val mode: String,
        val elapsedMs: Long,
        val note: String,
        val engineUsed: String,
        val previewPath: String
    )

    data class SelectedEncoder(
        val codecName: String,
        val mimeType: String,
        val isSoftware: Boolean,
        val maxW: Int,
        val maxH: Int
    )

    private data class VideoAttempt(
        val enc: SelectedEncoder?,
        val w: Int,
        val h: Int,
        val dispW: Int,
        val dispH: Int,
        val colorTags: Boolean,
        val label: String
    )

    private fun isSoftwareCodecName(name: String): Boolean {
        val n = name.lowercase()
        return n.startsWith("c2.android.") || n.startsWith("omx.google.") || n.contains(".sw.")
    }

    /**
     * Picks best encoder from ALL_CODECS: hardware first when capable of target dims,
     * falling back to software HEVC/AVC encoders for true 2K/4K export.
     */
    fun selectBestEncoder(targetW: Int, targetH: Int): SelectedEncoder? {
        val encW = max(targetW, targetH)
        val encH = min(targetW, targetH)
        val hwMatches = ArrayList<SelectedEncoder>()
        val swMatches = ArrayList<SelectedEncoder>()
        var biggestAny: SelectedEncoder? = null

        try {
            val list = MediaCodecList(MediaCodecList.ALL_CODECS)
            for (info in list.codecInfos) {
                if (!info.isEncoder) continue
                val sw = isSoftwareCodecName(info.name)
                for (type in info.supportedTypes) {
                    val isAvc = type.equals(MediaFormat.MIMETYPE_VIDEO_AVC, true)
                    val isHevc = type.equals(MediaFormat.MIMETYPE_VIDEO_HEVC, true)
                    if (!isAvc && !isHevc) continue
                    val caps = try {
                        info.getCapabilitiesForType(type).videoCapabilities
                    } catch (_: Exception) { null } ?: continue
                    val maxW = caps.supportedWidths.upper
                    val maxH = caps.supportedHeights.upper
                    val candidate = SelectedEncoder(info.name, type, sw, maxW, maxH)
                    if (biggestAny == null || maxW.toLong() * maxH > biggestAny.maxW.toLong() * biggestAny.maxH) {
                        biggestAny = candidate
                    }
                    val supportsSize = try {
                        caps.isSizeSupported(encW, encH) || (encW <= maxW && encH <= maxH)
                    } catch (_: Exception) { encW <= maxW && encH <= maxH }
                    if (supportsSize) {
                        if (sw) swMatches.add(candidate) else hwMatches.add(candidate)
                    }
                }
            }
        } catch (_: Exception) {}

        // Prefer hardware AVC (most compatible) -> hardware HEVC
        hwMatches.firstOrNull { it.mimeType.equals(MediaFormat.MIMETYPE_VIDEO_AVC, true) }?.let { return it }
        hwMatches.firstOrNull { it.mimeType.equals(MediaFormat.MIMETYPE_VIDEO_HEVC, true) }?.let { return it }

        // Fallback to software encoders explicitly prioritized for 2K/4K export
        val swPriority = listOf("c2.android.hevc.encoder", "c2.android.avc.encoder")
        for (preferred in swPriority) {
            swMatches.firstOrNull { it.codecName.equals(preferred, true) }?.let { return it }
        }
        swMatches.firstOrNull { it.codecName.startsWith("OMX.google.", true) }?.let { return it }
        swMatches.firstOrNull()?.let { return it }

        return biggestAny
    }

    private fun findSoftwareEncoder(preferHevc: Boolean = true): SelectedEncoder? {
        val names = if (preferHevc) {
            listOf("c2.android.hevc.encoder", "c2.android.avc.encoder", "OMX.google.h264.encoder")
        } else {
            listOf("c2.android.avc.encoder", "OMX.google.h264.encoder", "c2.android.hevc.encoder")
        }
        try {
            val list = MediaCodecList(MediaCodecList.ALL_CODECS)
            for (target in names) {
                val info = list.codecInfos.firstOrNull { it.isEncoder && it.name.equals(target, true) } ?: continue
                val mime = info.supportedTypes.firstOrNull {
                    it.equals(MediaFormat.MIMETYPE_VIDEO_AVC, true) || it.equals(MediaFormat.MIMETYPE_VIDEO_HEVC, true)
                } ?: continue
                val caps = try { info.getCapabilitiesForType(mime).videoCapabilities } catch (_: Exception) { null }
                return SelectedEncoder(
                    info.name,
                    mime,
                    true,
                    caps?.supportedWidths?.upper ?: 3840,
                    caps?.supportedHeights?.upper ?: 2160
                )
            }
        } catch (_: Exception) {}
        return null
    }

    fun queryMaxEncoderSize(): Pair<Int, Int> {
        var maxW = 1920
        var maxH = 1080
        try {
            val list = MediaCodecList(MediaCodecList.ALL_CODECS)
            for (info in list.codecInfos) {
                if (!info.isEncoder) continue
                for (type in info.supportedTypes) {
                    if (type.equals(MediaFormat.MIMETYPE_VIDEO_AVC, true) ||
                        type.equals(MediaFormat.MIMETYPE_VIDEO_HEVC, true)
                    ) {
                        val caps = info.getCapabilitiesForType(type).videoCapabilities ?: continue
                        val w = caps.supportedWidths.upper
                        val h = caps.supportedHeights.upper
                        if (w.toLong() * h > maxW.toLong() * maxH) {
                            maxW = w
                            maxH = h
                        }
                    }
                }
            }
        } catch (_: Exception) {}
        return maxW to maxH
    }

    fun getVideoInfo(path: String): Map<String, Any> {
        val mmr = MediaMetadataRetriever()
        return try {
            mmr.setDataSource(path)
            val w = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            val h = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            val rot = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            val dur = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            val bitrate = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)?.toLongOrNull() ?: 0L
            val file = File(path)
            mapOf(
                "width" to if (rot == 90 || rot == 270) h else w,
                "height" to if (rot == 90 || rot == 270) w else h,
                "rotation" to rot,
                "durationMs" to dur,
                "bitrate" to bitrate,
                "fileSize" to file.length()
            )
        } finally {
            try { mmr.release() } catch (_: Exception) {}
        }
    }

    fun processAndSave(
        context: Context,
        inputPath: String,
        params: Map<String, Any?>,
        cancelFlag: AtomicBoolean? = null,
        onProgress: (Double, String) -> Unit
    ): VideoResult {
        val startWall = System.currentTimeMillis()
        val aiMode = (params["aiMode"] as? String ?: "argon").lowercase()
        val resPreset = (params["resolution"] as? String ?: "4k").lowercase()
        val mute = params["mute"] as? Boolean ?: false
        val speed = ((params["speed"] as? Number)?.toDouble() ?: 1.0).coerceIn(0.25, 3.0)
        val trimStartMs = ((params["trimStartMs"] as? Number)?.toLong() ?: 0L).coerceAtLeast(0L)
        val trimEndMsRaw = (params["trimEndMs"] as? Number)?.toLong() ?: 0L
        val extraRot = ((params["rotation"] as? Number)?.toInt() ?: 0) % 360
        val flipH = params["flipH"] as? Boolean ?: false

        val info = getVideoInfo(inputPath)
        val srcW = (info["width"] as Int).coerceAtLeast(16)
        val srcH = (info["height"] as Int).coerceAtLeast(16)
        val durationMs = (info["durationMs"] as Long).coerceAtLeast(1L)
        val trimEndMs = if (trimEndMsRaw in (trimStartMs + 200)..durationMs) trimEndMsRaw else durationMs

        val effectiveSwap = extraRot == 90 || extraRot == 270
        val baseW = if (effectiveSwap) srcH else srcW
        val baseH = if (effectiveSwap) srcW else srcH
        val baseLong = max(baseW, baseH)
        val requestedLong = when (resPreset) {
            "2x" -> min(7680, baseLong * 2)
            "4x" -> min(7680, baseLong * 4)
            "2k" -> 2560
            "4k" -> 3840
            "8k" -> 7680
            "16k" -> 7680
            else -> baseLong
        }
        val scale = requestedLong.toDouble() / baseLong.toDouble()
        var displayW = even((baseW * scale).toInt().coerceAtLeast(128))
        var displayH = even((baseH * scale).toInt().coerceAtLeast(128))

        val selected = selectBestEncoder(displayW, displayH)
        val maxSide = selected?.let { max(it.maxW, it.maxH) } ?: 3840
        var note = ""
        if (max(displayW, displayH) > maxSide) {
            val s = maxSide.toDouble() / max(displayW, displayH).toDouble()
            displayW = even((displayW * s).toInt().coerceAtLeast(128))
            displayH = even((displayH * s).toInt().coerceAtLeast(128))
            note = "Capped to encoder max (${displayW}×${displayH})"
        } else if (selected?.isSoftware == true) {
            note = "Software ${selected.codecName} enabled for ${displayW}×${displayH}"
        } else if (resPreset == "16k") {
            note = "Mobile video encoders cap at 8K/4K; exported at ${displayW}×${displayH}"
        }

        val isPortrait = displayH > displayW
        val encW = if (isPortrait) displayH else displayW
        val encH = if (isPortrait) displayW else displayH
        val orientationHint = if (isPortrait) 90 else 0
        // +90f CCW puts portrait TOP onto LEFT edge; MediaMuxer orientationHint(90) CW brings LEFT back to TOP!
        val shaderRotation = if (isPortrait) (extraRot + 90f) else extraRot.toFloat()

        val tempOut = File(context.cacheDir, "ai_enhancer_vid_${System.currentTimeMillis()}.mp4")
        onProgress(0.06, "Preparing 2-pass GPU BT.709 video pipeline...")

        val attempts = ArrayList<VideoAttempt>()
        attempts.add(VideoAttempt(selected, encW, encH, displayW, displayH, true, if (selected?.isSoftware == true) "2-Pass GPU • SW ${selected.codecName}" else "2-Pass GPU • HW BT.709"))
        attempts.add(VideoAttempt(selected, encW, encH, displayW, displayH, false, "2-Pass GPU • Compat"))
        val swAlt = findSoftwareEncoder(preferHevc = resPreset == "8k" || resPreset == "16k")
        if (swAlt != null && swAlt.codecName != selected?.codecName) {
            val sScale = min(1.0, max(swAlt.maxW, swAlt.maxH).toDouble() / max(encW, encH).toDouble())
            val swW = even((encW * sScale).toInt().coerceAtLeast(128))
            val swH = even((encH * sScale).toInt().coerceAtLeast(128))
            val swDispW = if (isPortrait) swH else swW
            val swDispH = if (isPortrait) swW else swH
            attempts.add(VideoAttempt(swAlt, swW, swH, swDispW, swDispH, false, "2-Pass GPU • SW ${swAlt.codecName}"))
        }
        // Safe 1080p GPU-enhanced fallback so users still get real sharpening instead of unenhanced remux
        if (max(encW, encH) > 1920) {
            val s1080 = 1920.0 / max(encW, encH).toDouble()
            val fW = even((encW * s1080).toInt().coerceAtLeast(128))
            val fH = even((encH * s1080).toInt().coerceAtLeast(128))
            val fDispW = if (isPortrait) fH else fW
            val fDispH = if (isPortrait) fW else fH
            attempts.add(VideoAttempt(null, fW, fH, fDispW, fDispH, false, "2-Pass GPU • 1080p Safe"))
        }

        var finalNote = note
        var finalW = displayW
        var finalH = displayH
        var engineUsed = "2-Pass GPU Super-Res"
        var succeeded = false
        var lastErr: Exception? = null

        for ((idx, a) in attempts.withIndex()) {
            try {
                if (tempOut.exists()) tempOut.delete()
                if (idx > 0) {
                    onProgress(0.08, "Retrying video encoder (${a.label})...")
                }
                transcodeWithTwoPassGpu(
                    inputPath, tempOut.absolutePath,
                    srcW, srcH, a.w, a.h, shaderRotation, orientationHint, flipH,
                    trimStartMs, trimEndMs, speed, mute, params, aiMode, a.enc, a.colorTags,
                    cancelFlag, onProgress
                )
                finalW = a.dispW
                finalH = a.dispH
                engineUsed = a.label
                if (idx > 0) {
                    finalNote = "Exported via ${a.label} (${finalW}×${finalH})"
                }
                succeeded = true
                break
            } catch (e: InterruptedException) {
                try { if (tempOut.exists()) tempOut.delete() } catch (_: Exception) {}
                throw e
            } catch (e: Exception) {
                lastErr = e
            }
        }

        if (!succeeded) {
            try {
                if (tempOut.exists()) tempOut.delete()
                onProgress(0.55, "Switching to safe fast-remux mode...")
                remuxVideoFast(inputPath, tempOut.absolutePath, trimStartMs, trimEndMs, mute, cancelFlag)
                finalW = srcW
                finalH = srcH
                engineUsed = "Safe Remux (Original Video)"
                finalNote = "Encoder fallback (${lastErr?.message ?: "unsupported codec"}) — original track copied."
            } catch (e2: Exception) {
                throw IllegalStateException("Video export failed: ${e2.message}", e2)
            }
        }

        // Extract real poster frame thumbnail from the generated MP4 for the Result Card
        val previewPath = saveVideoPoster(context, tempOut)

        val fileName = "AiEnhancer_VID_${aiMode.uppercase()}_${System.currentTimeMillis()}.mp4"
        onProgress(0.94, "Saving MP4 to Movies/AiEnhancer...")
        val (savedUri, fileSize) = PhotoEditEngine.writeToMediaStore(context, fileName, "video/mp4") { out ->
            FileInputStream(tempOut).use { inp -> inp.copyTo(out, 65536) }
        }
        try { tempOut.delete() } catch (_: Exception) {}

        val outDur = ((trimEndMs - trimStartMs) / speed).toLong().coerceAtLeast(1L)
        onProgress(1.0, "Generated ${finalW}×${finalH} video!")
        return VideoResult(
            savedUri = savedUri,
            fileName = fileName,
            width = finalW,
            height = finalH,
            inputWidth = srcW,
            inputHeight = srcH,
            durationMs = outDur,
            fileSizeBytes = fileSize,
            mode = aiMode,
            elapsedMs = System.currentTimeMillis() - startWall,
            note = finalNote,
            engineUsed = engineUsed,
            previewPath = previewPath
        )
    }

    private fun saveVideoPoster(context: Context, videoFile: File): String {
        val mmr = MediaMetadataRetriever()
        return try {
            val files = context.cacheDir.listFiles()
            if (files != null) {
                for (f in files) {
                    if (f.name.startsWith("gen_preview_")) f.delete()
                }
            }
            val dest = File(context.cacheDir, "gen_preview_${System.currentTimeMillis()}.jpg")
            mmr.setDataSource(videoFile.absolutePath)
            val bmp = mmr.getFrameAtTime(300_000L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: mmr.getFrameAtTime(0L)
            if (bmp != null) {
                java.io.FileOutputStream(dest).use { fos ->
                    bmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 90, fos)
                }
                bmp.recycle()
                dest.absolutePath
            } else ""
        } catch (_: Exception) {
            ""
        } finally {
            try { mmr.release() } catch (_: Exception) {}
        }
    }

    private fun even(v: Int): Int = if (v % 2 == 0) v else v - 1

    private fun remuxVideoFast(
        inputPath: String,
        outputPath: String,
        trimStartMs: Long,
        trimEndMs: Long,
        mute: Boolean,
        cancelFlag: AtomicBoolean?
    ) {
        val extractor = MediaExtractor()
        val muxer = MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        try {
            extractor.setDataSource(inputPath)
            val trackMap = HashMap<Int, Int>()
            var maxBuf = 2 * 1024 * 1024
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("video/") || (!mute && mime.startsWith("audio/"))) {
                    val outIdx = muxer.addTrack(fmt)
                    trackMap[i] = outIdx
                    extractor.selectTrack(i)
                    if (fmt.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                        maxBuf = max(maxBuf, fmt.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE))
                    }
                }
            }
            muxer.start()
            val startUs = trimStartMs * 1000L
            val endUs = trimEndMs * 1000L
            if (startUs > 0) extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            val buf = ByteBuffer.allocate(maxBuf)
            val info = MediaCodec.BufferInfo()
            while (true) {
                if (cancelFlag?.get() == true) throw InterruptedException("Video export cancelled")
                val idx = extractor.sampleTrackIndex
                if (idx < 0) break
                val timeUs = extractor.sampleTime
                if (endUs > startUs && timeUs > endUs) break
                if (timeUs >= startUs) {
                    val size = extractor.readSampleData(buf, 0)
                    if (size < 0) break
                    info.offset = 0
                    info.size = size
                    info.presentationTimeUs = (timeUs - startUs).coerceAtLeast(0L)
                    info.flags = extractor.sampleFlags
                    trackMap[idx]?.let { muxer.writeSampleData(it, buf, info) }
                }
                extractor.advance()
            }
        } finally {
            try { extractor.release() } catch (_: Exception) {}
            try { muxer.stop() } catch (_: Exception) {}
            try { muxer.release() } catch (_: Exception) {}
        }
    }

    private fun transcodeWithTwoPassGpu(
        inputPath: String,
        outputPath: String,
        srcW: Int,
        srcH: Int,
        encW: Int,
        encH: Int,
        shaderRotation: Float,
        orientationHint: Int,
        flipH: Boolean,
        trimStartMs: Long,
        trimEndMs: Long,
        speed: Double,
        mute: Boolean,
        params: Map<String, Any?>,
        aiMode: String,
        selected: SelectedEncoder?,
        includeColorTags: Boolean,
        cancelFlag: AtomicBoolean?,
        onProgress: (Double, String) -> Unit
    ) {
        val extractor = MediaExtractor()
        extractor.setDataSource(inputPath)
        var videoTrack = -1
        var audioTrack = -1
        var videoFormat: MediaFormat? = null
        var audioFormat: MediaFormat? = null
        for (i in 0 until extractor.trackCount) {
            val fmt = extractor.getTrackFormat(i)
            val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
            if (videoTrack < 0 && mime.startsWith("video/")) {
                videoTrack = i
                videoFormat = fmt
            } else if (audioTrack < 0 && mime.startsWith("audio/")) {
                audioTrack = i
                audioFormat = fmt
            }
        }
        if (videoTrack < 0 || videoFormat == null) {
            extractor.release()
            throw IllegalStateException("No video track found")
        }

        val vMime = videoFormat.getString(MediaFormat.KEY_MIME)!!
        val fps = if (videoFormat.containsKey(MediaFormat.KEY_FRAME_RATE)) {
            videoFormat.getInteger(MediaFormat.KEY_FRAME_RATE).coerceIn(15, 60)
        } else 30
        val bitrate = (encW.toLong() * encH.toLong() * fps * when (aiMode) {
            "helium" -> 0.14
            "argon" -> 0.10
            else -> 0.08
        }).toInt().coerceIn(2_500_000, 65_000_000)

        val encMime = selected?.mimeType ?: MediaFormat.MIMETYPE_VIDEO_AVC
        val encFmt = MediaFormat.createVideoFormat(encMime, encW, encH).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            if (includeColorTags) {
                // BT.709 limited-range SDR tags prevent washed-out colors in players
                setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709)
                setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
                setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
            }
        }

        val encoder = if (selected != null) {
            try {
                MediaCodec.createByCodecName(selected.codecName)
            } catch (_: Exception) {
                MediaCodec.createEncoderByType(encMime)
            }
        } else {
            MediaCodec.createEncoderByType(encMime)
        }

        encoder.configure(encFmt, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        val inputSurface = encoder.createInputSurface()
        encoder.start()

        val egl = TwoPassGpuVideoRenderer(
            inputSurface, srcW, srcH, encW, encH, params, aiMode, flipH, shaderRotation
        )
        val decoderSurface = Surface(egl.surfaceTexture)
        val decoder = MediaCodec.createDecoderByType(vMime)
        decoder.configure(videoFormat, decoderSurface, null, 0)
        decoder.start()

        val muxer = MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        if (orientationHint != 0) {
            muxer.setOrientationHint(orientationHint)
        }
        var muxerStarted = false
        var muxVideoTrack = -1
        var muxAudioTrack = -1
        val keepAudio = !mute && audioTrack >= 0 && audioFormat != null && abs(speed - 1.0) < 0.02

        extractor.selectTrack(videoTrack)
        val startUs = trimStartMs * 1000L
        val endUs = trimEndMs * 1000L
        if (startUs > 0) extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)

        val decInfo = MediaCodec.BufferInfo()
        val encInfo = MediaCodec.BufferInfo()
        var inputDone = false
        var outputDone = false
        var eosSignaled = false
        var eosSpinCount = 0
        val spanUs = max(1L, endUs - startUs)

        try {
            while (!outputDone) {
                if (cancelFlag?.get() == true) throw InterruptedException("Video export cancelled")

                if (!inputDone) {
                    val inIdx = decoder.dequeueInputBuffer(10_000)
                    if (inIdx >= 0) {
                        val buf = decoder.getInputBuffer(inIdx)!!
                        val sampleSize = extractor.readSampleData(buf, 0)
                        val pts = extractor.sampleTime
                        if (sampleSize < 0 || (endUs > startUs && pts > endUs)) {
                            decoder.queueInputBuffer(inIdx, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            decoder.queueInputBuffer(inIdx, 0, sampleSize, pts, 0)
                            extractor.advance()
                        }
                    }
                }

                // Drain encoder
                var drainedAny = false
                while (true) {
                    val encIdx = encoder.dequeueOutputBuffer(encInfo, if (eosSignaled) 10_000L else 0L)
                    if (encIdx == MediaCodec.INFO_TRY_AGAIN_LATER) break
                    drainedAny = true
                    if (encIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        muxVideoTrack = muxer.addTrack(encoder.outputFormat)
                        if (keepAudio && audioFormat != null) {
                            muxAudioTrack = try {
                                muxer.addTrack(audioFormat)
                            } catch (_: Exception) {
                                -1 // Skip unsupported audio codec (e.g., opus/amr) instead of failing video!
                            }
                        }
                        muxer.start()
                        muxerStarted = true
                    } else if (encIdx >= 0) {
                        val outBuf = encoder.getOutputBuffer(encIdx)!!
                        if ((encInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) {
                            encInfo.size = 0
                        }
                        if (encInfo.size > 0 && muxerStarted) {
                            outBuf.position(encInfo.offset)
                            outBuf.limit(encInfo.offset + encInfo.size)
                            muxer.writeSampleData(muxVideoTrack, outBuf, encInfo)
                        }
                        encoder.releaseOutputBuffer(encIdx, false)
                        if ((encInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            outputDone = true
                            break
                        }
                    }
                }

                if (eosSignaled && !drainedAny) {
                    eosSpinCount++
                    if (eosSpinCount > 1500) break
                } else if (drainedAny) {
                    eosSpinCount = 0
                }

                // Drain decoder
                if (!eosSignaled) {
                    val decIdx = decoder.dequeueOutputBuffer(decInfo, 10_000)
                    if (decIdx >= 0) {
                        val eos = (decInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                        val inRange = decInfo.presentationTimeUs >= startUs
                        val render = decInfo.size != 0 && inRange
                        decoder.releaseOutputBuffer(decIdx, render)
                        if (render) {
                            val relUs = (decInfo.presentationTimeUs - startUs).coerceAtLeast(0L)
                            val scaledUs = (relUs / speed).toLong()
                            egl.drawFrame(scaledUs * 1000L)
                            val frac = (relUs.toDouble() / spanUs.toDouble()).coerceIn(0.0, 1.0)
                            onProgress(
                                0.10 + frac * 0.80,
                                "Enhancing video ${(frac * 100).toInt()}% (${if (selected?.isSoftware == true) "SW" else "HW"} ${encW}×${encH})..."
                            )
                        }
                        if (eos) {
                            eosSignaled = true
                            encoder.signalEndOfInputStream()
                        }
                    }
                }
            }

            if (keepAudio && muxerStarted && muxAudioTrack >= 0) {
                val aExt = MediaExtractor()
                try {
                    aExt.setDataSource(inputPath)
                    aExt.selectTrack(audioTrack)
                    if (startUs > 0) aExt.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                    val aBuf = ByteBuffer.allocate(512 * 1024)
                    val aInfo = MediaCodec.BufferInfo()
                    while (true) {
                        if (cancelFlag?.get() == true) break
                        val t = aExt.sampleTime
                        if (t < 0 || (endUs > startUs && t > endUs)) break
                        val sz = aExt.readSampleData(aBuf, 0)
                        if (sz < 0) break
                        if (t >= startUs) {
                            aInfo.offset = 0
                            aInfo.size = sz
                            aInfo.presentationTimeUs = (t - startUs).coerceAtLeast(0L)
                            aInfo.flags = aExt.sampleFlags
                            muxer.writeSampleData(muxAudioTrack, aBuf, aInfo)
                        }
                        aExt.advance()
                    }
                } finally {
                    try { aExt.release() } catch (_: Exception) {}
                }
            }
        } finally {
            try { extractor.release() } catch (_: Exception) {}
            try { decoder.stop(); decoder.release() } catch (_: Exception) {}
            try { decoderSurface.release() } catch (_: Exception) {}
            try { egl.release() } catch (_: Exception) {}
            try { encoder.stop(); encoder.release() } catch (_: Exception) {}
            try { inputSurface.release() } catch (_: Exception) {}
            if (muxerStarted) {
                try { muxer.stop() } catch (_: Exception) {}
            }
            try { muxer.release() } catch (_: Exception) {}
        }
    }

    /**
     * Two-pass EGL14 + GLES20 FBO renderer:
     * Pass 1: 16-tap Catmull-Rom bicubic + edge-preserving de-blocking -> FBO
     * Pass 2: Anime4K-style Sobel edge reconstruction + luma-only CAS + BT.709 color grading -> Surface
     */
    private class TwoPassGpuVideoRenderer(
        outputSurface: Surface,
        private val srcW: Int,
        private val srcH: Int,
        private val width: Int,
        private val height: Int,
        params: Map<String, Any?>,
        aiMode: String,
        flipH: Boolean,
        shaderRotationDeg: Float
    ) : SurfaceTexture.OnFrameAvailableListener {

        private val eglDisplay: EGLDisplay
        private val eglContext: EGLContext
        private val eglSurface: EGLSurface
        val surfaceTexture: SurfaceTexture
        private val oesTexId: Int
        private val fboTexId: Int
        private val fboId: Int
        private val prog1: Int
        private val prog2: Int
        private val stMatrix = FloatArray(16)
        private val mvpMatrix = FloatArray(16)
        private val frameSync = Object()
        private var frameAvailable = false

        private val quadBuf: FloatBuffer
        private val uvBuf: FloatBuffer

        private val colorLock = params["colorLock"] as? Boolean ?: false
        private val uExposure = if (colorLock) 0f else ((params["exposure"] as? Number)?.toFloat() ?: 0f) / 100f
        private val uBrightness = if (colorLock) 0f else ((params["brightness"] as? Number)?.toFloat() ?: 0f) / 100f
        private val uContrast = if (colorLock) 0f else ((params["contrast"] as? Number)?.toFloat() ?: 0f) / 100f
        private val uSaturation = if (colorLock) 0f else ((params["saturation"] as? Number)?.toFloat() ?: 0f) / 100f
        private val uWarmth = if (colorLock) 0f else ((params["warmth"] as? Number)?.toFloat() ?: 0f) / 100f
        private val uTint = if (colorLock) 0f else ((params["tint"] as? Number)?.toFloat() ?: 0f) / 100f
        private val uVignette = if (colorLock) 0f else ((params["vignette"] as? Number)?.toFloat() ?: 0f) / 100f
        private val uFade = if (colorLock) 0f else ((params["fade"] as? Number)?.toFloat() ?: 0f) / 100f
        private val uSepia = if (colorLock) 0f else ((params["sepia"] as? Number)?.toFloat() ?: 0f) / 100f
        private val uGray = if (colorLock) 0f else if (params["grayscale"] as? Boolean == true) 1f else 0f
        private val uSharp = (((params["sharpness"] as? Number)?.toFloat() ?: 58f) / 100f).coerceIn(0.35f, 1.2f)
        private val uDeblock = (((params["denoise"] as? Number)?.toFloat() ?: 26f) / 100f).coerceIn(0.1f, 0.85f)
        private val uLine = when (aiMode) {
            "helium" -> 0.68f
            "argon" -> 0.54f
            else -> 0.36f
        }

        init {
            eglDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            val vers = IntArray(2)
            EGL14.eglInitialize(eglDisplay, vers, 0, vers, 1)

            val attribs = intArrayOf(
                EGL14.EGL_RED_SIZE, 8,
                EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                EGLExt.EGL_RECORDABLE_ANDROID, 1,
                EGL14.EGL_NONE
            )
            val configs = arrayOfNulls<EGLConfig>(1)
            val numConfigs = IntArray(1)
            EGL14.eglChooseConfig(eglDisplay, attribs, 0, configs, 0, 1, numConfigs, 0)

            val ctxAttribs = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE)
            eglContext = EGL14.eglCreateContext(eglDisplay, configs[0], EGL14.EGL_NO_CONTEXT, ctxAttribs, 0)
            eglSurface = EGL14.eglCreateWindowSurface(eglDisplay, configs[0], outputSurface, intArrayOf(EGL14.EGL_NONE), 0)
            EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)

            val tex = IntArray(2)
            GLES20.glGenTextures(2, tex, 0)
            oesTexId = tex[0]
            GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, oesTexId)
            GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)

            // Intermediate FBO texture matching encoder surface size
            fboTexId = tex[1]
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, fboTexId)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexImage2D(
                GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, width, height, 0,
                GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null
            )

            val fbos = IntArray(1)
            GLES20.glGenFramebuffers(1, fbos, 0)
            fboId = fbos[0]
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, fboId)
            GLES20.glFramebufferTexture2D(
                GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0,
                GLES20.GL_TEXTURE_2D, fboTexId, 0
            )
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)

            surfaceTexture = SurfaceTexture(oesTexId)
            surfaceTexture.setOnFrameAvailableListener(this)

            Matrix.setIdentityM(mvpMatrix, 0)
            if (abs(shaderRotationDeg) > 0.1f) Matrix.rotateM(mvpMatrix, 0, shaderRotationDeg, 0f, 0f, 1f)
            if (flipH) Matrix.scaleM(mvpMatrix, 0, -1f, 1f, 1f)

            quadBuf = GpuSuperResShader.makeFloatBuffer(floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f))
            uvBuf = GpuSuperResShader.makeFloatBuffer(floatArrayOf(0f, 0f, 1f, 0f, 0f, 1f, 1f, 1f))

            prog1 = GpuSuperResShader.buildProgram(
                GpuSuperResShader.VERTEX_OES_MVP,
                GpuSuperResShader.PASS1_CATMULL_DEBLOCK_OES
            )
            prog2 = GpuSuperResShader.buildProgram(
                GpuSuperResShader.VERTEX_PASSTHROUGH,
                GpuSuperResShader.PASS2_ANIME4K_CAS_GRADE_2D
            )
        }

        override fun onFrameAvailable(st: SurfaceTexture?) {
            synchronized(frameSync) {
                frameAvailable = true
                frameSync.notifyAll()
            }
        }

        fun drawFrame(presentationTimeNs: Long) {
            synchronized(frameSync) {
                val deadline = System.currentTimeMillis() + 3000
                while (!frameAvailable) {
                    val left = deadline - System.currentTimeMillis()
                    if (left <= 0) break
                    frameSync.wait(left)
                }
                frameAvailable = false
            }
            surfaceTexture.updateTexImage()
            surfaceTexture.getTransformMatrix(stMatrix)

            // PASS 1: 16-tap Catmull-Rom + edge-preserving de-blocking -> FBO
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, fboId)
            GLES20.glViewport(0, 0, width, height)
            GLES20.glUseProgram(prog1)
            val aPos1 = GLES20.glGetAttribLocation(prog1, "aPosition")
            val aTex1 = GLES20.glGetAttribLocation(prog1, "aTextureCoord")
            GLES20.glEnableVertexAttribArray(aPos1)
            GLES20.glVertexAttribPointer(aPos1, 2, GLES20.GL_FLOAT, false, 0, quadBuf)
            GLES20.glEnableVertexAttribArray(aTex1)
            GLES20.glVertexAttribPointer(aTex1, 2, GLES20.GL_FLOAT, false, 0, uvBuf)
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, oesTexId)
            GLES20.glUniformMatrix4fv(GLES20.glGetUniformLocation(prog1, "uMVPMatrix"), 1, false, mvpMatrix, 0)
            GLES20.glUniformMatrix4fv(GLES20.glGetUniformLocation(prog1, "uSTMatrix"), 1, false, stMatrix, 0)
            GLES20.glUniform2f(GLES20.glGetUniformLocation(prog1, "uSrcSize"), srcW.toFloat(), srcH.toFloat())
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog1, "uDeblock"), uDeblock)
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)

            // PASS 2: Anime4K gradient line reconstruction + luma-only CAS + BT.709 color grade -> Encoder
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
            GLES20.glViewport(0, 0, width, height)
            GLES20.glUseProgram(prog2)
            val aPos2 = GLES20.glGetAttribLocation(prog2, "aPosition")
            val aTex2 = GLES20.glGetAttribLocation(prog2, "aTextureCoord")
            GLES20.glEnableVertexAttribArray(aPos2)
            GLES20.glVertexAttribPointer(aPos2, 2, GLES20.GL_FLOAT, false, 0, quadBuf)
            GLES20.glEnableVertexAttribArray(aTex2)
            GLES20.glVertexAttribPointer(aTex2, 2, GLES20.GL_FLOAT, false, 0, uvBuf)
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, fboTexId)
            GLES20.glUniform1i(GLES20.glGetUniformLocation(prog2, "uTex"), 0)
            GLES20.glUniform2f(GLES20.glGetUniformLocation(prog2, "uTexel"), 1f / width.toFloat(), 1f / height.toFloat())
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog2, "uSharp"), uSharp)
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog2, "uLine"), uLine)
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog2, "uExposure"), uExposure)
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog2, "uBrightness"), uBrightness)
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog2, "uContrast"), uContrast)
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog2, "uSaturation"), uSaturation)
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog2, "uWarmth"), uWarmth)
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog2, "uTint"), uTint)
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog2, "uVignette"), uVignette)
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog2, "uFade"), uFade)
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog2, "uSepia"), uSepia)
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog2, "uGray"), uGray)

            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
            EGLExt.eglPresentationTimeANDROID(eglDisplay, eglSurface, presentationTimeNs)
            EGL14.eglSwapBuffers(eglDisplay, eglSurface)
        }

        fun release() {
            try { surfaceTexture.release() } catch (_: Exception) {}
            try { GLES20.glDeleteProgram(prog1) } catch (_: Exception) {}
            try { GLES20.glDeleteProgram(prog2) } catch (_: Exception) {}
            try { GLES20.glDeleteFramebuffers(1, intArrayOf(fboId), 0) } catch (_: Exception) {}
            try { GLES20.glDeleteTextures(2, intArrayOf(oesTexId, fboTexId), 0) } catch (_: Exception) {}
            try { EGL14.eglDestroySurface(eglDisplay, eglSurface) } catch (_: Exception) {}
            try { EGL14.eglDestroyContext(eglDisplay, eglContext) } catch (_: Exception) {}
            try { EGL14.eglReleaseThread() } catch (_: Exception) {}
            try { EGL14.eglTerminate(eglDisplay) } catch (_: Exception) {}
        }
    }
}
