package com.aramtv.app

import android.app.DownloadManager
import android.content.Context
import android.net.Uri
import android.os.Environment
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * تنزيلات السينما عبر DownloadManager الخاص بالنظام: تستمر في الخلفية
 * حتى عند مغادرة التطبيق، مع إشعار نظام واستئناف تلقائي عند عودة الشبكة.
 */
class CinemaDownloadManager(context: Context) {
    private val appContext = context.applicationContext
    private val manager: DownloadManager
        get() = appContext.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "enqueue" -> result.success(enqueue(call))
                "query" -> result.success(query(call))
                "cancel" -> {
                    val id = call.argument<Number>("id")?.toLong()
                    result.success(id != null && manager.remove(id) > 0)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("DOWNLOAD_MANAGER_ERROR", error.message ?: error.toString(), null)
        }
    }

    private fun enqueue(call: MethodCall): Map<String, Any?> {
        val url = call.argument<String>("url")?.trim().orEmpty()
        require(url.startsWith("http://") || url.startsWith("https://")) {
            "رابط التنزيل غير صالح"
        }
        val title = call.argument<String>("title")?.trim().orEmpty()
            .ifEmpty { "تنزيل من سينما آرام" }
        val filename = sanitizeFilename(
            call.argument<String>("filename")?.trim().orEmpty().ifEmpty { "cinema_video.mp4" }
        )
        val headers = call.argument<Map<*, *>>("headers") ?: emptyMap<Any, Any>()

        val dir = File(
            appContext.getExternalFilesDir(Environment.DIRECTORY_MOVIES)
                ?: appContext.filesDir,
            "cinema_downloads"
        )
        if (!dir.exists()) dir.mkdirs()
        // اسم فريد حتى لا يتعارض تنزيلان لنفس العمل ولا يُعاد من جديد.
        val uniqueName = "${System.currentTimeMillis()}_$filename"
        val destination = File(dir, uniqueName)

        val request = DownloadManager.Request(Uri.parse(url))
            .setTitle(title)
            .setDescription("جارٍ تنزيل المحتوى إلى مكتبة سينما آرام")
            .setNotificationVisibility(
                DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED
            )
            .setDestinationUri(Uri.fromFile(destination))
            .setMimeType(mimeTypeFor(filename))
            .setAllowedOverMetered(true)
            .setAllowedOverRoaming(true)
            .setAllowedNetworkTypes(
                DownloadManager.Request.NETWORK_WIFI or
                    DownloadManager.Request.NETWORK_MOBILE
            )

        val blocked = setOf(
            "host", "content-length", "connection", "transfer-encoding", "range"
        )
        var hasUserAgent = false
        for ((rawName, rawValue) in headers) {
            val name = rawName?.toString()?.trim().orEmpty()
            val value = rawValue?.toString().orEmpty()
            if (name.isEmpty() || value.isEmpty()) continue
            if (name.lowercase() in blocked) continue
            request.addRequestHeader(name, value)
            if (name.equals("user-agent", ignoreCase = true)) hasUserAgent = true
        }
        if (!hasUserAgent) {
            request.addRequestHeader("User-Agent", DEFAULT_USER_AGENT)
        }

        val id = manager.enqueue(request)
        return mapOf(
            "id" to id,
            "path" to destination.absolutePath,
            "filename" to filename
        )
    }

    private fun query(call: MethodCall): List<Map<String, Any?>> {
        val ids = (call.argument<List<*>>("ids") ?: emptyList<Any>())
            .mapNotNull { (it as? Number)?.toLong() }
        if (ids.isEmpty()) return emptyList()
        val results = mutableListOf<Map<String, Any?>>()
        val cursor = manager.query(
            DownloadManager.Query().setFilterById(*ids.toLongArray())
        )
        cursor?.use {
            val idIndex = it.getColumnIndex(DownloadManager.COLUMN_ID)
            val statusIndex = it.getColumnIndex(DownloadManager.COLUMN_STATUS)
            val downloadedIndex =
                it.getColumnIndex(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)
            val totalIndex = it.getColumnIndex(DownloadManager.COLUMN_TOTAL_SIZE_BYTES)
            val localUriIndex = it.getColumnIndex(DownloadManager.COLUMN_LOCAL_URI)
            val reasonIndex = it.getColumnIndex(DownloadManager.COLUMN_REASON)
            while (it.moveToNext()) {
                results.add(
                    mapOf(
                        "id" to if (idIndex >= 0) it.getLong(idIndex) else -1L,
                        "status" to if (statusIndex >= 0) it.getInt(statusIndex) else 0,
                        "bytesDownloaded" to
                            if (downloadedIndex >= 0) it.getLong(downloadedIndex) else 0L,
                        "totalBytes" to
                            if (totalIndex >= 0) it.getLong(totalIndex) else -1L,
                        "localUri" to
                            if (localUriIndex >= 0) it.getString(localUriIndex) else null,
                        "reason" to if (reasonIndex >= 0) it.getInt(reasonIndex) else 0
                    )
                )
            }
        }
        return results
    }

    private fun sanitizeFilename(name: String): String {
        val cleaned = name.replace(Regex("[\\\\/:*?\"<>|]"), "_").trim()
        return cleaned.ifEmpty { "cinema_video.mp4" }.take(120)
    }

    private fun mimeTypeFor(filename: String): String =
        when (filename.substringAfterLast('.', "").lowercase()) {
            "mp4", "m4v" -> "video/mp4"
            "webm" -> "video/webm"
            "mov" -> "video/quicktime"
            "mkv" -> "video/x-matroska"
            "ts" -> "video/mp2t"
            else -> "video/*"
        }

    companion object {
        private const val DEFAULT_USER_AGENT =
            "Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 " +
                "(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36"
    }
}
