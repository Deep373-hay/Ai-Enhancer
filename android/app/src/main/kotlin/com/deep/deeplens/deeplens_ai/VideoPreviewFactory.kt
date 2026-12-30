package com.deep.deeplens.deeplens_ai

import android.content.Context
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.SurfaceTexture
import android.media.MediaPlayer
import android.media.PlaybackParams
import android.os.Build
import android.view.Surface
import android.view.TextureView
import android.view.View
import android.widget.FrameLayout
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File

/**
 * Zero-dependency Flutter PlatformView wrapping Android TextureView + MediaPlayer
 * for silky smooth in-app video playback with live speed, mute, seek, and flip controls.
 */
class VideoPreviewFactory(private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<*, *>
        val path = params?.get("path") as? String ?: ""
        return VideoPreviewPlatformView(context, messenger, viewId, path)
    }
}

class VideoPreviewPlatformView(
    context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    private val initialPath: String
) : PlatformView, TextureView.SurfaceTextureListener, MethodChannel.MethodCallHandler {

    private val container = FrameLayout(context)
    private val textureView = TextureView(context)
    private val channel = MethodChannel(messenger, "com.deep.deeplens/video_view_$viewId")
    private var mediaPlayer: MediaPlayer? = null
    private var surface: Surface? = null
    private var isPrepared = false
    private var currentSpeed = 1.0f
    private var isMuted = false
    private var currentPath = initialPath
    private var videoW = 16
    private var videoH = 9

    init {
        textureView.surfaceTextureListener = this
        container.addView(
            textureView,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )
        container.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> updateMatrix() }
        channel.setMethodCallHandler(this)
    }

    override fun getView(): View = container

    override fun dispose() {
        channel.setMethodCallHandler(null)
        releasePlayer()
        try { surface?.release() } catch (_: Exception) {}
        surface = null
    }

    override fun onSurfaceTextureAvailable(st: SurfaceTexture, width: Int, height: Int) {
        surface = Surface(st)
        if (currentPath.isNotEmpty() && File(currentPath).exists()) {
            initPlayer(currentPath)
        }
    }

    override fun onSurfaceTextureSizeChanged(st: SurfaceTexture, width: Int, height: Int) {
        updateMatrix()
    }

    override fun onSurfaceTextureDestroyed(st: SurfaceTexture): Boolean {
        releasePlayer()
        try { surface?.release() } catch (_: Exception) {}
        surface = null
        return true
    }

    override fun onSurfaceTextureUpdated(st: SurfaceTexture) {}

    private fun initPlayer(path: String) {
        releasePlayer()
        val s = surface ?: return
        try {
            val mp = MediaPlayer()
            mp.setDataSource(path)
            mp.setSurface(s)
            mp.isLooping = true
            mp.setOnPreparedListener { player ->
                isPrepared = true
                videoW = player.videoWidth.coerceAtLeast(1)
                videoH = player.videoHeight.coerceAtLeast(1)
                updateMatrix()
                player.setVolume(if (isMuted) 0f else 1f, if (isMuted) 0f else 1f)
                applySpeed(currentSpeed)
                player.start()
                channel.invokeMethod(
                    "onPrepared",
                    mapOf("durationMs" to player.duration, "width" to videoW, "height" to videoH)
                )
            }
            mp.setOnErrorListener { _, what, extra ->
                channel.invokeMethod("onError", mapOf("what" to what, "extra" to extra))
                true
            }
            mp.prepareAsync()
            mediaPlayer = mp
        } catch (e: Exception) {
            channel.invokeMethod("onError", mapOf("message" to (e.message ?: "init failed")))
        }
    }

    private fun releasePlayer() {
        isPrepared = false
        try {
            mediaPlayer?.stop()
        } catch (_: Exception) {}
        try {
            mediaPlayer?.release()
        } catch (_: Exception) {}
        mediaPlayer = null
    }

    private fun updateMatrix() {
        val vw = textureView.width.toFloat()
        val vh = textureView.height.toFloat()
        if (vw <= 0 || vh <= 0 || videoW <= 0 || videoH <= 0) return
        val srcRatio = videoW.toFloat() / videoH.toFloat()
        val dstRatio = vw / vh
        val scaleX: Float
        val scaleY: Float
        if (srcRatio > dstRatio) {
            scaleX = 1f
            scaleY = dstRatio / srcRatio
        } else {
            scaleX = srcRatio / dstRatio
            scaleY = 1f
        }
        val matrix = android.graphics.Matrix()
        matrix.setScale(scaleX, scaleY, vw / 2f, vh / 2f)
        textureView.setTransform(matrix)
    }

    private fun applySpeed(speed: Float) {
        val mp = mediaPlayer ?: return
        if (!isPrepared) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                val pp = mp.playbackParams ?: PlaybackParams()
                pp.speed = speed.coerceIn(0.25f, 3.0f)
                mp.playbackParams = pp
            } catch (_: Exception) {}
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setSource" -> {
                val p = call.argument<String>("path") ?: ""
                currentPath = p
                if (surface != null && p.isNotEmpty() && File(p).exists()) {
                    initPlayer(p)
                }
                result.success(true)
            }
            "play" -> {
                try { if (isPrepared) mediaPlayer?.start() } catch (_: Exception) {}
                result.success(true)
            }
            "pause" -> {
                try { if (isPrepared) mediaPlayer?.pause() } catch (_: Exception) {}
                result.success(true)
            }
            "seekTo" -> {
                val ms = (call.argument<Number>("ms")?.toInt()) ?: 0
                try {
                    if (isPrepared) {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            mediaPlayer?.seekTo(ms.toLong(), MediaPlayer.SEEK_CLOSEST)
                        } else {
                            mediaPlayer?.seekTo(ms)
                        }
                    }
                } catch (_: Exception) {}
                result.success(true)
            }
            "setMuted" -> {
                isMuted = call.argument<Boolean>("muted") ?: false
                try {
                    mediaPlayer?.setVolume(if (isMuted) 0f else 1f, if (isMuted) 0f else 1f)
                } catch (_: Exception) {}
                result.success(true)
            }
            "setSpeed" -> {
                currentSpeed = (call.argument<Number>("speed")?.toFloat() ?: 1.0f).coerceIn(0.25f, 3.0f)
                applySpeed(currentSpeed)
                result.success(true)
            }
            "getPosition" -> {
                val pos = try { if (isPrepared) mediaPlayer?.currentPosition ?: 0 else 0 } catch (_: Exception) { 0 }
                val dur = try { if (isPrepared) mediaPlayer?.duration ?: 0 else 0 } catch (_: Exception) { 0 }
                val playing = try { if (isPrepared) mediaPlayer?.isPlaying ?: false else false } catch (_: Exception) { false }
                result.success(mapOf("positionMs" to pos, "durationMs" to dur, "isPlaying" to playing))
            }
            "setColorMatrix" -> {
                val arr = call.argument<List<Double>>("matrix")
                if (arr != null && arr.size == 20 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    // On API 31+ TextureView supports RenderEffect; safely ignore below 31 (Dart ColorFiltered covers preview!)
                    try {
                        val floats = FloatArray(20) { arr[it].toFloat() }
                        val effect = android.graphics.RenderEffect.createColorFilterEffect(
                            ColorMatrixColorFilter(ColorMatrix(floats))
                        )
                        textureView.setRenderEffect(effect)
                    } catch (_: Exception) {}
                }
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }
}
