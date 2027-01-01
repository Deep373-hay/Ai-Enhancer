package com.ai.enhancer

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max

/**
 * ForegroundService wrapping single photo, batch photo, and video enhancement jobs
 * so Android does NOT kill exports when the user locks the screen or switches apps.
 * Displays live progress, ETA, a Cancel button, and a tap-to-open completion notification.
 */
class EnhancementService : Service() {

    private val executor = Executors.newSingleThreadExecutor()
    private val cancelFlag = AtomicBoolean(false)
    private var wakeLock: PowerManager.WakeLock? = null
    private var jobStartMs = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: ACTION_START_SINGLE
        if (action == ACTION_CANCEL) {
            cancelFlag.set(true)
            emitEvent("progress", mapOf("progress" to 0.0, "message" to "Cancelling job..."))
            stopSelf()
            return START_NOT_STICKY
        }

        cancelFlag.set(false)
        jobStartMs = System.currentTimeMillis()
        acquireWakeLock()

        val initialNote = buildProgressNotification("Preparing enhancement...", 2, "Estimating time...")
        val fgsType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROCESSING
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
        } else 0

        try {
            ServiceCompat.startForeground(this, NOTIF_ID, initialNote, fgsType)
        } catch (_: Exception) {
            // Safe fallback to DATA_SYNC on OEM builds that restrict MEDIA_PROCESSING
            val fallbackType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            } else 0
            ServiceCompat.startForeground(this, NOTIF_ID, initialNote, fallbackType)
        }

        val kind = intent?.getStringExtra(EXTRA_KIND) ?: "photo"
        val pathsJson = intent?.getStringExtra(EXTRA_PATHS_JSON) ?: "[]"
        val paramsJson = intent?.getStringExtra(EXTRA_PARAMS_JSON) ?: "{}"

        executor.execute {
            try {
                val paths = parsePaths(pathsJson)
                val params = jsonToMap(JSONObject(paramsJson))
                if (paths.isEmpty()) throw IllegalStateException("No input media selected.")

                when (kind) {
                    "video" -> {
                        val res = VideoEditEngine.processAndSave(
                            applicationContext, paths.first(), params, cancelFlag
                        ) { p, msg ->
                            val eta = formatEta(p)
                            updateNotification(msg, (p * 100).toInt().coerceIn(0, 100), eta)
                            emitEvent("progress", mapOf("progress" to p, "message" to "$msg${if (eta.isNotEmpty()) " • $eta" else ""}"))
                        }
                        showCompletedNotification(
                            "Video Enhanced (${res.width}×${res.height})",
                            "${res.engineUsed} • Movies/AiEnhancer",
                            res.savedUri,
                            "video/mp4"
                        )
                        emitEvent(
                            "done",
                            mapOf(
                                "isVideo" to true,
                                "savedUri" to res.savedUri,
                                "fileName" to res.fileName,
                                "width" to res.width,
                                "height" to res.height,
                                "inputWidth" to res.inputWidth,
                                "inputHeight" to res.inputHeight,
                                "durationMs" to res.durationMs,
                                "fileSizeBytes" to res.fileSizeBytes,
                                "mode" to res.mode,
                                "elapsedMs" to res.elapsedMs,
                                "note" to res.note,
                                "engineUsed" to res.engineUsed,
                                "previewPath" to res.previewPath
                            )
                        )
                    }
                    "batch" -> {
                        var lastRes: PhotoEditEngine.PhotoResult? = null
                        val savedUris = ArrayList<String>()
                        val total = paths.size
                        for ((i, path) in paths.withIndex()) {
                            if (cancelFlag.get()) throw InterruptedException("Batch cancelled")
                            val base = i.toDouble() / total.toDouble()
                            val span = 1.0 / total.toDouble()
                            val res = PhotoEditEngine.processAndSave(
                                applicationContext, path, params, cancelFlag
                            ) { p, msg ->
                                val overall = (base + p * span).coerceIn(0.0, 1.0)
                                val eta = formatEta(overall)
                                val label = "[${i + 1}/$total] $msg"
                                updateNotification(label, (overall * 100).toInt().coerceIn(0, 100), eta)
                                emitEvent("progress", mapOf("progress" to overall, "message" to "$label${if (eta.isNotEmpty()) " • $eta" else ""}"))
                            }
                            lastRes = res
                            savedUris.add(res.savedUri)
                        }
                        val lr = lastRes!!
                        showCompletedNotification(
                            "Batch Complete ($total photos)",
                            "Saved to Pictures/AiEnhancer • Tap to open",
                            lr.savedUri,
                            "image/jpeg"
                        )
                        emitEvent(
                            "done",
                            mapOf(
                                "isVideo" to false,
                                "batchCount" to savedUris.size,
                                "savedUri" to lr.savedUri,
                                "fileName" to lr.fileName,
                                "width" to lr.width,
                                "height" to lr.height,
                                "inputWidth" to lr.inputWidth,
                                "inputHeight" to lr.inputHeight,
                                "fileSizeBytes" to lr.fileSizeBytes,
                                "mode" to lr.mode,
                                "elapsedMs" to (System.currentTimeMillis() - jobStartMs),
                                "qualityPreset" to lr.qualityPreset,
                                "engineUsed" to lr.engineUsed,
                                "previewPath" to lr.previewPath
                            )
                        )
                    }
                    else -> {
                        val res = PhotoEditEngine.processAndSave(
                            applicationContext, paths.first(), params, cancelFlag
                        ) { p, msg ->
                            val eta = formatEta(p)
                            updateNotification(msg, (p * 100).toInt().coerceIn(0, 100), eta)
                            emitEvent("progress", mapOf("progress" to p, "message" to "$msg${if (eta.isNotEmpty()) " • $eta" else ""}"))
                        }
                        showCompletedNotification(
                            "Photo Enhanced (${res.width}×${res.height})",
                            "${res.engineUsed} • Saved to Pictures/AiEnhancer",
                            res.savedUri,
                            "image/jpeg"
                        )
                        emitEvent(
                            "done",
                            mapOf(
                                "isVideo" to false,
                                "savedUri" to res.savedUri,
                                "fileName" to res.fileName,
                                "width" to res.width,
                                "height" to res.height,
                                "inputWidth" to res.inputWidth,
                                "inputHeight" to res.inputHeight,
                                "fileSizeBytes" to res.fileSizeBytes,
                                "mode" to res.mode,
                                "elapsedMs" to res.elapsedMs,
                                "qualityPreset" to res.qualityPreset,
                                "engineUsed" to res.engineUsed,
                                "previewPath" to res.previewPath
                            )
                        )
                    }
                }
            } catch (e: InterruptedException) {
                emitEvent("cancelled", mapOf("message" to "Enhancement cancelled."))
                showSimpleNotification("Enhancement Cancelled", "Your original files are untouched.")
            } catch (e: Throwable) {
                val msg = e.message ?: "Enhancement failed."
                emitEvent("error", mapOf("message" to msg))
                showSimpleNotification("Enhancement Failed", msg)
            } finally {
                releaseWakeLock()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf(startId)
            }
        }

        return START_NOT_STICKY
    }

    override fun onDestroy() {
        cancelFlag.set(true)
        releaseWakeLock()
        executor.shutdownNow()
        super.onDestroy()
    }

    private fun acquireWakeLock() {
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "AiEnhancer::ExportWakeLock").apply {
                setReferenceCounted(false)
                acquire(30 * 60 * 1000L)
            }
        } catch (_: Exception) {}
    }

    private fun releaseWakeLock() {
        try {
            wakeLock?.let { if (it.isHeld) it.release() }
        } catch (_: Exception) {}
        wakeLock = null
    }

    private fun formatEta(progress: Double): String {
        if (progress < 0.06 || progress >= 0.99) return ""
        val elapsedSec = max(1.0, (System.currentTimeMillis() - jobStartMs) / 1000.0)
        val remainSec = ((elapsedSec / progress) * (1.0 - progress)).toInt().coerceAtLeast(1)
        return if (remainSec >= 60) "ETA ${remainSec / 60}m ${remainSec % 60}s" else "ETA ${remainSec}s"
    }

    private fun createChannel() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val ch = NotificationChannel(
            CHANNEL_ID,
            "Ai Enhancer Background Jobs",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Live progress and completion alerts for photo & video enhancement."
        }
        nm.createNotificationChannel(ch)

        val doneCh = NotificationChannel(
            DONE_CHANNEL_ID,
            "Ai Enhancer Completed Exports",
            NotificationManager.IMPORTANCE_DEFAULT
        ).apply {
            description = "Notifies when your enhanced photo or video is saved to Gallery."
        }
        nm.createNotificationChannel(doneCh)
    }

    private fun buildProgressNotification(text: String, percent: Int, eta: String): Notification {
        val cancelIntent = Intent(this, EnhancementService::class.java).apply { action = ACTION_CANCEL }
        val cancelPi = PendingIntent.getService(
            this, 101, cancelIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val openAppIntent = packageManager.getLaunchIntentForPackage(packageName)
        val openPi = PendingIntent.getActivity(
            this, 102, openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val sub = if (eta.isNotEmpty()) "$percent% • $eta" else "$percent%"
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_upload)
            .setContentTitle("Ai Enhancer Processing")
            .setContentText(text)
            .setSubText(sub)
            .setProgress(100, percent, percent <= 2)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openPi)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Cancel", cancelPi)
            .build()
    }

    private fun updateNotification(text: String, percent: Int, eta: String) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(NOTIF_ID, buildProgressNotification(text, percent, eta))
    }

    private fun showCompletedNotification(title: String, text: String, uriStr: String, mime: String) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val viewIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(Uri.parse(uriStr), mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val pi = PendingIntent.getActivity(
            this, 103, viewIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val n = NotificationCompat.Builder(this, DONE_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle(title)
            .setContentText(text)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .build()
        nm.notify(DONE_NOTIF_ID, n)
    }

    private fun showSimpleNotification(title: String, text: String) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val n = NotificationCompat.Builder(this, DONE_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_notify_error)
            .setContentTitle(title)
            .setContentText(text)
            .setAutoCancel(true)
            .build()
        nm.notify(DONE_NOTIF_ID, n)
    }

    private fun parsePaths(raw: String): List<String> {
        val arr = JSONArray(raw)
        return List(arr.length()) { arr.optString(it) }.filter { it.isNotBlank() }
    }

    private fun jsonToMap(obj: JSONObject): Map<String, Any?> {
        val map = LinkedHashMap<String, Any?>()
        val it = obj.keys()
        while (it.hasNext()) {
            val k = it.next()
            val v = obj.opt(k)
            if (v != JSONObject.NULL) map[k] = v
        }
        return map
    }

    companion object {
        const val CHANNEL_ID = "ai_enhancer_jobs"
        const val DONE_CHANNEL_ID = "ai_enhancer_done"
        const val NOTIF_ID = 7101
        const val DONE_NOTIF_ID = 7102
        const val ACTION_START_SINGLE = "com.ai.enhancer.START_ENHANCE"
        const val ACTION_CANCEL = "com.ai.enhancer.CANCEL_ENHANCE"
        const val EXTRA_KIND = "kind"
        const val EXTRA_PATHS_JSON = "paths_json"
        const val EXTRA_PARAMS_JSON = "params_json"

        @Volatile
        var eventListener: ((event: String, payload: Map<String, Any?>) -> Unit)? = null

        private fun emitEvent(event: String, payload: Map<String, Any?>) {
            eventListener?.invoke(event, payload)
        }

        fun startJob(context: Context, kind: String, paths: List<String>, params: Map<String, Any?>) {
            val intent = Intent(context, EnhancementService::class.java).apply {
                action = ACTION_START_SINGLE
                putExtra(EXTRA_KIND, kind)
                putExtra(EXTRA_PATHS_JSON, JSONArray(paths).toString())
                putExtra(EXTRA_PARAMS_JSON, JSONObject(params).toString())
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun cancelJob(context: Context) {
            val intent = Intent(context, EnhancementService::class.java).apply {
                action = ACTION_CANCEL
            }
            context.startService(intent)
        }
    }
}
