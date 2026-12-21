package com.aramtv.app

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.work.Worker
import androidx.work.WorkerParameters
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.GeneratedPluginRegistrant
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * فحص مباريات في الخلفية: يشغّل محرك Flutter خلفياً بنقطة دخول Dart
 * (matchNotificationBackgroundMain) التي تجلب النتائج الحية وتكشف
 * الأحداث وتشعر وتجدول الفحص التالي. يعمل حتى لو أُغلق التطبيق من
 * قائمة المهام؛ الإغلاق القسري من إعدادات النظام يوقف الجدولة حتى
 * يُفتح التطبيق من جديد، وتقييد البطارية قد يؤخّر التنفيذ.
 */
class MatchNotificationWorker(
    appContext: Context,
    params: WorkerParameters
) : Worker(appContext, params) {

    override fun doWork(): Result {
        // الواجهة ظاهرة: مؤقّت Dart في الواجهة يفحص أصلاً، فلا نزاحمه
        // بمحرك ثانٍ؛ نعيد الجدولة فقط حتى تستمر السلسلة بعد الإغلاق.
        if (MainActivity.isForeground) {
            MatchNotifications.schedule(applicationContext, 60L)
            return Result.success()
        }
        val done = CountDownLatch(1)
        val scheduledNext = AtomicBoolean(false)
        var engine: FlutterEngine? = null
        Handler(Looper.getMainLooper()).post {
            try {
                val flutterEngine = FlutterEngine(applicationContext)
                engine = flutterEngine
                GeneratedPluginRegistrant.registerWith(flutterEngine)
                MethodChannel(
                    flutterEngine.dartExecutor.binaryMessenger,
                    "aramtv/match_notifications"
                ).setMethodCallHandler { call, result ->
                    when (call.method) {
                        "showMatchNotification" -> {
                            val shown = MatchNotifications.show(
                                applicationContext,
                                call.argument<Int>("id") ?: 9001,
                                call.argument<String>("title") ?: "Aram TV",
                                call.argument<String>("body") ?: "",
                                call.argument<String>("eventKey") ?: ""
                            )
                            result.success(shown)
                        }
                        "scheduleMatchCheck" -> {
                            scheduledNext.set(true)
                            val delay = call.argument<Number>("delaySeconds")?.toLong() ?: 900L
                            MatchNotifications.schedule(applicationContext, delay)
                            result.success(true)
                        }
                        "cancelMatchCheck" -> {
                            scheduledNext.set(true)
                            MatchNotifications.cancel(applicationContext)
                            result.success(true)
                        }
                        "backgroundCheckDone" -> {
                            result.success(true)
                            done.countDown()
                        }
                        else -> result.notImplemented()
                    }
                }
                val entrypoint = DartExecutor.DartEntrypoint(
                    FlutterInjector.instance().flutterLoader().findAppBundlePath(),
                    "package:aram_tv/services/sports/match_notifications_service.dart",
                    "matchNotificationBackgroundMain"
                )
                flutterEngine.dartExecutor.executeDartEntrypoint(entrypoint)
            } catch (_: Exception) {
                done.countDown()
            }
        }
        // مهلة سخية لجلب دوريات عدة؛ بعدها ننهي ونعيد الجدولة احتياطاً.
        done.await(90, TimeUnit.SECONDS)
        Handler(Looper.getMainLooper()).post {
            try {
                engine?.destroy()
            } catch (_: Exception) {
                // المحرك قد يكون انتهى أصلاً.
            }
        }
        if (!scheduledNext.get()) {
            MatchNotifications.schedule(applicationContext, 900L)
        }
        return Result.success()
    }
}
