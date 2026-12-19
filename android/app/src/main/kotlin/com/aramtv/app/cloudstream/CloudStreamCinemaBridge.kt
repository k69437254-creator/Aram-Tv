package com.aramtv.app.cloudstream

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/** MethodChannel adapter. The CloudStream runtime never blocks Flutter's UI thread. */
class CloudStreamCinemaBridge(context: Context) {
    private val runtime = CloudStreamCinemaRuntime(context.applicationContext)
    private val worker = Executors.newSingleThreadExecutor { task ->
        Thread(task, "aram-cloudstream-cinema").apply { isDaemon = true }
    }
    private val mainHandler = Handler(Looper.getMainLooper())

    fun handle(call: MethodCall, result: MethodChannel.Result, activity: Activity) {
        if (call.method != "resolve" && call.method != "details") {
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

        if (providerId.isBlank() || title.isBlank() || !isHttpUrl(pageUrl)) {
            result.error("INVALID_ARGUMENT", "بيانات مصدر السينما غير مكتملة.", null)
            return
        }

        worker.execute {
            try {
                val payload = if (call.method == "details") {
                    runtime.details(
                        activity = activity,
                        providerId = providerId,
                        title = title,
                        pageUrl = pageUrl,
                    )
                } else {
                    runtime.resolve(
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
        }
    }

    private fun isHttpUrl(value: String): Boolean {
        val uri = runCatching { java.net.URI(value) }.getOrNull() ?: return false
        return (uri.scheme == "http" || uri.scheme == "https") && !uri.host.isNullOrBlank()
    }

    private companion object {
        const val TAG = "AramCloudStreamBridge"
    }
}
