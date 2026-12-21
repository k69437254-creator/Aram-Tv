package com.aramtv.app

import android.app.NotificationManager
import android.content.Context
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import java.util.concurrent.TimeUnit

/**
 * إشعارات مباريات Aram TV: منع تكرار أصلي بمفتاح الحدث (حتى لو
 * تزامن فحص الواجهة والخلفية لا يصل الإشعار نفسه مرتين)، وجدولة
 * فحص الخلفية عبر WorkManager. الشكل الفخم (أيقونة ذهبية ومتن
 * موسّع واهتزاز مميز وقناة عالية الأهمية) في [LuxuryNotifications].
 */
object MatchNotifications {
    private const val WORK_NAME = "aram_match_notifications"
    private const val PREFS = "match_notifications_native"
    private const val SEEN_KEY = "seen_event_keys"

    /** true إن عُرض الإشعار، false إن كان مكرراً بمفتاح الحدث. */
    @Synchronized
    fun show(
        context: Context,
        id: Int,
        title: String,
        body: String,
        eventKey: String,
        summary: String = "Aram TV ✦"
    ): Boolean {
        if (eventKey.isNotEmpty()) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val seen = prefs.getStringSet(SEEN_KEY, emptySet())?.toMutableSet() ?: mutableSetOf()
            if (!seen.add(eventKey)) return false
            // سقف لحجم المحفوظ: مفاتيح الأحداث القديمة لا تعود.
            val trimmed = if (seen.size > 600) seen.toList().takeLast(600).toSet() else seen
            prefs.edit().putStringSet(SEEN_KEY, trimmed).apply()
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(id, LuxuryNotifications.matchBuilder(context, id, title, body, summary).build())
        return true
    }

    /**
     * جدولة فحص الخلفية التالي. التأخير قصير أثناء المباريات الجارية
     * وطويل خارجها كما يحسبه Dart؛ WorkManager يبقي الجدولة بعد
     * إعادة تشغيل الهاتف، لكن الإغلاق القسري للتطبيق أو تقييد
     * البطارية الصارم قد يؤخّر التنفيذ عن الموعد المطلوب.
     */
    fun schedule(context: Context, delaySeconds: Long) {
        val request = OneTimeWorkRequestBuilder<MatchNotificationWorker>()
            .setInitialDelay(delaySeconds.coerceIn(10L, 3600L), TimeUnit.SECONDS)
            .setConstraints(
                Constraints.Builder()
                    .setRequiredNetworkType(NetworkType.CONNECTED)
                    .build()
            )
            .build()
        WorkManager.getInstance(context.applicationContext)
            .enqueueUniqueWork(WORK_NAME, ExistingWorkPolicy.REPLACE, request)
    }

    fun cancel(context: Context) {
        WorkManager.getInstance(context.applicationContext).cancelUniqueWork(WORK_NAME)
    }
}
