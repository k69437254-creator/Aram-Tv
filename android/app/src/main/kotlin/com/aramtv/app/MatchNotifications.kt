package com.aramtv.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Build
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import java.util.concurrent.TimeUnit

/**
 * إشعارات مباريات Aram TV: إشعارات نظام هاتف بقناة عالية الأهمية،
 * ومنع تكرار أصلي بمفتاح الحدث (حتى لو تزامن فحص الواجهة والخلفية
 * لا يصل الإشعار نفسه مرتين)، وجدولة فحص الخلفية عبر WorkManager.
 */
object MatchNotifications {
    private const val CHANNEL_ID = "match_alerts"
    private const val WORK_NAME = "aram_match_notifications"
    private const val PREFS = "match_notifications_native"
    private const val SEEN_KEY = "seen_event_keys"
    private const val GOLD = 0xFFC99635.toInt()

    /** true إن عُرض الإشعار، false إن كان مكرراً بمفتاح الحدث. */
    @Synchronized
    fun show(context: Context, id: Int, title: String, body: String, eventKey: String): Boolean {
        if (eventKey.isNotEmpty()) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val seen = prefs.getStringSet(SEEN_KEY, emptySet())?.toMutableSet() ?: mutableSetOf()
            if (!seen.add(eventKey)) return false
            // سقف لحجم المحفوظ: مفاتيح الأحداث القديمة لا تعود.
            val trimmed = if (seen.size > 600) seen.toList().takeLast(600).toSet() else seen
            prefs.edit().putStringSet(SEEN_KEY, trimmed).apply()
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (manager.getNotificationChannel(CHANNEL_ID) == null) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID,
                        "إشعارات المباريات",
                        NotificationManager.IMPORTANCE_HIGH
                    ).apply {
                        description = "بداية المباراة والأهداف ونهاية الشوطين"
                        enableVibration(true)
                        enableLights(true)
                        lightColor = GOLD
                    }
                )
            }
        }
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pending = PendingIntent.getActivity(
            context,
            id,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        builder
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setSubText("Aram TV")
            .setContentIntent(pending)
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_EVENT)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setColor(GOLD)
            .setShowWhen(true)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            @Suppress("DEPRECATION")
            builder.setPriority(Notification.PRIORITY_HIGH)
            @Suppress("DEPRECATION")
            builder.setDefaults(Notification.DEFAULT_ALL)
        }
        try {
            val large = BitmapFactory.decodeResource(context.resources, R.mipmap.ic_launcher)
            if (large != null) builder.setLargeIcon(large)
        } catch (_: Exception) {
            // أيقونة تكيفية قد لا تُفك كصورة؛ الإشعار يبقى كاملاً بدونها.
        }
        manager.notify(id, builder.build())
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
