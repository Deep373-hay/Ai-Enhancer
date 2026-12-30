package com.ai.enhancer

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import org.json.JSONObject
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL

/**
 * In-app silent auto-updater fetching remote.json from GitHub API (with raw.githubusercontent
 * and releases/latest fallbacks), verifying HTTP 200 + size > 1 MB + ZIP/APK magic bytes ("PK"),
 * and launching the system installer via FileProvider — zero Chrome needed!
 */
object AppUpdater {

    private const val OWNER = "Deep373-hay"
    private const val REPO = "Ai-Enhancer"
    private const val API_REMOTE_JSON = "https://api.github.com/repos/$OWNER/$REPO/contents/remote.json"
    private const val RAW_REMOTE_JSON = "https://raw.githubusercontent.com/$OWNER/$REPO/main/remote.json"
    private const val API_LATEST_RELEASE = "https://api.github.com/repos/$OWNER/$REPO/releases/latest"
    private const val USER_AGENT = "Ai Enhancer-Android"
    private const val STILL_UPLOADING_MSG =
        "Update build is still uploading on GitHub. Please try again in 1–2 minutes."

    fun getCurrentVersionInfo(context: Context): Pair<String, Long> {
        return try {
            val pi = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(
                    context.packageName,
                    PackageManager.PackageInfoFlags.of(0)
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(context.packageName, 0)
            }
            val name = pi.versionName ?: "1.0.0"
            val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pi.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                pi.versionCode.toLong()
            }
            name to code
        } catch (_: Exception) {
            "1.0.0" to 1L
        }
    }

    fun checkForUpdate(context: Context): Map<String, Any?> {
        val (curName, curCode) = getCurrentVersionInfo(context)

        // 1. Primary: GitHub Contents API (no CDN staleness)
        val jsonText = fetchText(
            API_REMOTE_JSON,
            mapOf(
                "Accept" to "application/vnd.github.raw+json",
                "Cache-Control" to "no-cache",
                "User-Agent" to USER_AGENT
            )
        ) ?: fetchText(
            // 2. Fallback: raw.githubusercontent.com
            "$RAW_REMOTE_JSON?t=${System.currentTimeMillis()}",
            mapOf(
                "Cache-Control" to "no-cache",
                "User-Agent" to USER_AGENT
            )
        )

        if (jsonText != null) {
            try {
                val obj = JSONObject(jsonText.trim())
                val latestVersion = obj.optString("latestVersion", curName)
                val latestCode = obj.optLong("latestVersionCode", curCode)
                val releaseNotes = obj.optString("releaseNotes", "").replace("\\n", "\n")
                val apkUrl = obj.optString("apkUrl", "").ifBlank { obj.optString("downloadUrl", "") }
                val downloadUrl = obj.optString("downloadUrl", apkUrl)
                val hasUpdate = latestCode > curCode && apkUrl.isNotBlank()
                return mapOf(
                    "hasUpdate" to hasUpdate,
                    "currentVersion" to curName,
                    "currentVersionCode" to curCode,
                    "latestVersion" to latestVersion,
                    "latestVersionCode" to latestCode,
                    "releaseNotes" to releaseNotes,
                    "apkUrl" to apkUrl,
                    "downloadUrl" to downloadUrl,
                    "source" to "remote.json"
                )
            } catch (_: Exception) {
            }
        }

        // 3. Fallback: GitHub releases/latest API
        val relText = fetchText(
            API_LATEST_RELEASE,
            mapOf(
                "Accept" to "application/vnd.github+json",
                "Cache-Control" to "no-cache",
                "User-Agent" to USER_AGENT
            )
        )
        if (relText != null) {
            try {
                val rel = JSONObject(relText)
                val tag = rel.optString("tag_name", "").removePrefix("v")
                val body = rel.optString("body", "")
                val assets = rel.optJSONArray("assets")
                var apkUrl = ""
                if (assets != null) {
                    for (i in 0 until assets.length()) {
                        val a = assets.getJSONObject(i)
                        val name = a.optString("name", "")
                        if (name.endsWith(".apk", ignoreCase = true)) {
                            apkUrl = a.optString("browser_download_url", "")
                            if (name.contains("latest", ignoreCase = true)) break
                        }
                    }
                }
                val isNewer = tag.isNotBlank() && compareVersions(tag, curName) > 0 && apkUrl.isNotBlank()
                return mapOf(
                    "hasUpdate" to isNewer,
                    "currentVersion" to curName,
                    "currentVersionCode" to curCode,
                    "latestVersion" to tag.ifBlank { curName },
                    "latestVersionCode" to if (isNewer) curCode + 1 else curCode,
                    "releaseNotes" to body,
                    "apkUrl" to apkUrl,
                    "downloadUrl" to apkUrl,
                    "source" to "releases/latest"
                )
            } catch (_: Exception) {
            }
        }

        return mapOf(
            "hasUpdate" to false,
            "currentVersion" to curName,
            "currentVersionCode" to curCode,
            "error" to "Could not reach GitHub right now. Please try again shortly."
        )
    }

    /**
     * Downloads APK silently to cacheDir/updates/update.apk, verifies HTTP 200,
     * size > 1_000_000 bytes, and PK (0x50 0x4B) magic bytes.
     */
    fun downloadApk(
        context: Context,
        apkUrl: String,
        fallbackUrl: String?,
        onProgress: (downloadedBytes: Long, totalBytes: Long) -> Unit
    ): File {
        val updatesDir = File(context.cacheDir, "updates").apply { if (!exists()) mkdirs() }
        val outFile = File(updatesDir, "update.apk")
        if (outFile.exists()) outFile.delete()

        val candidates = listOfNotNull(apkUrl.takeIf { it.isNotBlank() }, fallbackUrl?.takeIf { it.isNotBlank() && it != apkUrl })
        var lastError = STILL_UPLOADING_MSG

        for (url in candidates) {
            var conn: HttpURLConnection? = null
            try {
                var currentUrl = url
                var redirects = 0
                while (redirects < 8) {
                    conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                        connectTimeout = 20_000
                        readTimeout = 45_000
                        instanceFollowRedirects = true
                        setRequestProperty("User-Agent", USER_AGENT)
                        setRequestProperty("Cache-Control", "no-cache")
                    }
                    val code = conn.responseCode
                    if (code in 300..399) {
                        val loc = conn.getHeaderField("Location") ?: break
                        conn.disconnect()
                        currentUrl = loc
                        redirects++
                        continue
                    }
                    if (code != HttpURLConnection.HTTP_OK) {
                        lastError = STILL_UPLOADING_MSG
                        conn.disconnect()
                        conn = null
                        break
                    }
                    break
                }
                val activeConn = conn ?: continue
                val total = activeConn.contentLengthLong.coerceAtLeast(0L)
                var downloaded = 0L

                activeConn.inputStream.use { inp ->
                    FileOutputStream(outFile).use { out ->
                        val buf = ByteArray(64 * 1024)
                        var lastEmit = 0L
                        while (true) {
                            val n = inp.read(buf)
                            if (n < 0) break
                            out.write(buf, 0, n)
                            downloaded += n
                            val now = System.currentTimeMillis()
                            if (now - lastEmit > 120 || (total > 0 && downloaded >= total)) {
                                lastEmit = now
                                onProgress(downloaded, total)
                            }
                        }
                        out.fd.sync()
                    }
                }

                // Strictly verify size > 1_000_000 bytes and APK/ZIP magic bytes 0x50 0x4B ("PK")
                if (!verifyApkFile(outFile)) {
                    outFile.delete()
                    lastError = STILL_UPLOADING_MSG
                    continue
                }
                return outFile
            } catch (_: Exception) {
                try { if (outFile.exists()) outFile.delete() } catch (_: Exception) {}
                lastError = STILL_UPLOADING_MSG
            } finally {
                try { conn?.disconnect() } catch (_: Exception) {}
            }
        }
        throw IllegalStateException(lastError)
    }

    private fun verifyApkFile(file: File): Boolean {
        if (!file.exists() || file.length() <= 1_000_000L) return false
        return try {
            FileInputStream(file).use { fis ->
                val magic = ByteArray(2)
                val read = fis.read(magic)
                read == 2 && magic[0] == 0x50.toByte() && magic[1] == 0x4B.toByte()
            }
        } catch (_: Exception) {
            false
        }
    }

    fun canInstallPackages(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.packageManager.canRequestPackageInstalls()
        } else true
    }

    fun openInstallPermissionSettings(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${context.packageName}")
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
        }
    }

    fun launchInstaller(context: Context, apkFile: File) {
        if (!verifyApkFile(apkFile)) {
            throw IllegalStateException(STILL_UPLOADING_MSG)
        }
        if (!verifyMatchingSignature(context, apkFile)) {
            try { apkFile.delete() } catch (_: Exception) {}
            throw IllegalStateException(
                "Update signature mismatch: the downloaded APK was not signed with the same key as the installed app. Install aborted to protect your data."
            )
        }
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", apkFile)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(intent)
    }

    /**
     * Checks that the downloaded archive's signing certificate SHA-256 matches the
     * currently installed app so updates strictly install in-place without uninstalling.
     */
    fun verifyMatchingSignature(context: Context, apkFile: File): Boolean {
        return try {
            val pm = context.packageManager
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                PackageManager.GET_SIGNING_CERTIFICATES
            } else {
                @Suppress("DEPRECATION")
                PackageManager.GET_SIGNATURES
            }
            val installedInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(context.packageName, PackageManager.PackageInfoFlags.of(flags.toLong()))
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(context.packageName, flags)
            }
            val archiveInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageArchiveInfo(apkFile.absolutePath, PackageManager.PackageInfoFlags.of(flags.toLong()))
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageArchiveInfo(apkFile.absolutePath, flags)
            } ?: return false

            val installedHashes = extractCertSha256(installedInfo)
            val archiveHashes = extractCertSha256(archiveInfo)
            if (installedHashes.isEmpty() || archiveHashes.isEmpty()) return false
            installedHashes.any { it in archiveHashes }
        } catch (_: Exception) {
            false
        }
    }

    private fun extractCertSha256(pi: android.content.pm.PackageInfo): Set<String> {
        val sigs = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val info = pi.signingInfo ?: return emptySet()
            if (info.hasMultipleSigners()) info.apkContentsSigners else info.signingCertificateHistory
        } else {
            @Suppress("DEPRECATION")
            pi.signatures
        } ?: return emptySet()

        val md = java.security.MessageDigest.getInstance("SHA-256")
        return sigs.map { sig ->
            md.reset()
            md.digest(sig.toByteArray()).joinToString("") { "%02x".format(it) }
        }.toSet()
    }

    private fun fetchText(urlStr: String, headers: Map<String, String>): String? {
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                connectTimeout = 10_000
                readTimeout = 12_000
                instanceFollowRedirects = true
                headers.forEach { (k, v) -> setRequestProperty(k, v) }
            }
            if (conn.responseCode != HttpURLConnection.HTTP_OK) return null
            conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
        } catch (_: Exception) {
            null
        } finally {
            try { conn?.disconnect() } catch (_: Exception) {}
        }
    }

    private fun compareVersions(a: String, b: String): Int {
        val pa = a.split(".").map { it.toIntOrNull() ?: 0 }
        val pb = b.split(".").map { it.toIntOrNull() ?: 0 }
        val len = maxOf(pa.size, pb.size)
        for (i in 0 until len) {
            val va = pa.getOrElse(i) { 0 }
            val vb = pb.getOrElse(i) { 0 }
            if (va != vb) return va.compareTo(vb)
        }
        return 0
    }
}
