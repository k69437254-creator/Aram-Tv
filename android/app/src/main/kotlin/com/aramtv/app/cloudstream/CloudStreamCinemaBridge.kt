package com.aramtv.app.cloudstream

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.FutureTask
import java.util.concurrent.PriorityBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

/** MethodChannel adapter. The CloudStream runtime never blocks Flutter's UI thread. */
class CloudStreamCinemaBridge(context: Context) {
    private val runtime = CloudStreamCinemaRuntime(context.applicationContext)
    // طابور أولوية بخيط واحد (المحرك غير آمن للتوازي): التفاصيل
    // والاستخراج يتقدمان على التصفح/البحث، فلا يقف تشغيل أنمي سلاير
    // خلف عشرات مهام كتالوج. مهام الكتالوج القديمة تُسقط قبل بدئها.
    private val sequence = AtomicLong(0)
    private val worker = ThreadPoolExecutor(
        1, 1, 0L, TimeUnit.MILLISECONDS,
        PriorityBlockingQueue<Runnable>(),
    ) { task ->
        Thread(task, "aram-cloudstream-cinema").apply { isDaemon = true }
    }

    private inner class PrioritizedTask(
        private val priority: Int,
        private val enqueuedAtMs: Long,
        private val dropAfterMs: Long,
        private val onDropped: () -> Unit,
        runnable: Runnable,
    ) : FutureTask<Unit>(runnable, Unit), Comparable<PrioritizedTask> {
        private val order = sequence.incrementAndGet()
        override fun compareTo(other: PrioritizedTask): Int {
            val byPriority = priority.compareTo(other.priority)
            return if (byPriority != 0) byPriority else order.compareTo(other.order)
        }
        override fun run() {
            if (dropAfterMs > 0 &&
                System.currentTimeMillis() - enqueuedAtMs > dropAfterMs
            ) {
                // مهمة كتالوج انتهت مهلتها في الطابور: لا تُنفذ ميتة.
                onDropped()
                cancel(false)
                return
            }
            super.run()
        }
    }
    private val mainHandler = Handler(Looper.getMainLooper())

    fun handle(call: MethodCall, result: MethodChannel.Result, activity: Activity) {
        if (call.method !in setOf("resolve", "details", "browse", "search")) {
            result.notImplemented()
            return
        }

        val providerId = call.argument<String>("providerId")?.trim().orEmpty()
        val title = call.argument<String>("title")?.trim().orEmpty()
        val pageUrl = call.argument<String>("pageUrl")?.trim().orEmpty()
        val episodeTitle = call.argument<String>("episodeTitle")?.trim().orEmpty()
        val seasonNumber = call.argument<Number>("seasonNumber")?.toInt()
        val episodeNumber = call.argument<Number>("episodeNumber")?.toInt()
        val episodeData = call.argument<String>("episodeData")?.trim().orEmpty()
        val category = call.argument<String>("category")?.trim().orEmpty()
        val query = call.argument<String>("query")?.trim().orEmpty()
        val page = call.argument<Number>("page")?.toInt() ?: 1
        val catalogRequest = call.method == "browse" || call.method == "search"

        if (providerId.isBlank() || page < 1 ||
            (catalogRequest && category !in setOf("movie", "series", "anime", "cartoon", "asianDrama")) ||
            (!catalogRequest && (title.isBlank() || !isAllowedPluginPageUrl(providerId, pageUrl))) ||
            (call.method == "search" && query.isBlank())) {
            result.error("INVALID_ARGUMENT", "بيانات مصدر السينما غير مكتملة.", null)
            return
        }

        val priority = if (catalogRequest) 1 else 0
        worker.execute(PrioritizedTask(
            priority = priority,
            enqueuedAtMs = System.currentTimeMillis(),
            dropAfterMs = if (catalogRequest) 70_000L else 0L,
            onDropped = {
                mainHandler.post {
                    result.error(
                        "CLOUDSTREAM_QUEUE_TIMEOUT",
                        "انتهت مهلة مهمة الكتالوج في الطابور قبل بدئها.",
                        mapOf("providerId" to providerId),
                    )
                }
            },
        ) {
            try {
                val payload = when (call.method) {
                    "browse" -> runtime.browse(activity, providerId, category, page)
                    "search" -> runtime.search(activity, providerId, category, query, page)
                    "details" -> runtime.details(
                        activity = activity,
                        providerId = providerId,
                        title = title,
                        pageUrl = pageUrl,
                    )
                    else -> runtime.resolve(
                        activity = activity,
                        providerId = providerId,
                        title = title,
                        pageUrl = pageUrl,
                        episodeTitle = episodeTitle,
                        seasonNumber = seasonNumber,
                        episodeNumber = episodeNumber,
                        episodeData = episodeData,
                    )
                }
                mainHandler.post { result.success(payload) }
            } catch (error: Throwable) {
                Log.e(TAG, "CloudStream resolution failed for $providerId: ${error.message}", error)
                mainHandler.post {
                    result.error(
                        "CLOUDSTREAM_RESOLUTION_FAILED",
                        error.message ?: "تعذّر على محرك CloudStream استخراج روابط التشغيل.",
                        mapOf("providerId" to providerId, "errorType" to error.javaClass.simpleName),
                    )
                }
            }
        })
    }

    private fun isAllowedPluginPageUrl(providerId: String, value: String): Boolean {
        if (isHttpUrl(value)) return true
        if (providerId.lowercase() !in EXPERIMENTAL_PROVIDER_IDS) return false
        val uri = runCatching { java.net.URI(value) }.getOrNull() ?: return false
        val scheme = uri.scheme?.lowercase() ?: return false
        if (!scheme.matches(Regex("[a-z][a-z0-9+.-]*"))) return false
        if (scheme in setOf("javascript", "data", "file", "content", "intent", "ftp", "ws", "wss")) return false
        return !uri.rawAuthority.isNullOrBlank() || !uri.path.isNullOrBlank()
    }

    private fun isHttpUrl(value: String): Boolean {
        val uri = runCatching { java.net.URI(value) }.getOrNull() ?: return false
        return (uri.scheme == "http" || uri.scheme == "https") && !uri.host.isNullOrBlank()
    }

    private companion object {
        val EXPERIMENTAL_PROVIDER_IDS = setOf(
            "cinemabox", "meowtv", "cinemaplus", "cartoondub", "cimacloud",
            "moviebox", "stardima", "animeslayer", "arabseed", "viola",
            "streamplay", "animeday", "dramaworld",
        )
        const val TAG = "AramCloudStreamBridge"
    }
}
