package com.aramtv.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import java.util.Locale

/** Keeps Android aware of the in-progress update and publishes its download percentage. */
class UpdateNotificationService : Service() {
    companion object {
        private const val CHANNEL_ID = "aram_tv_update_progress"
        private const val NOTIFICATION_ID = 73102
        private const val ACTION_PROGRESS = "com.aramtv.app.UPDATE_PROGRESS"
        private const val ACTION_FINISH = "com.aramtv.app.UPDATE_FINISH"
        private const val EXTRA_RELEASE = "releaseName"
        private const val EXTRA_PERCENT = "percent"
        private const val EXTRA_RECEIVED = "receivedBytes"
        private const val EXTRA_TOTAL = "totalBytes"
        private const val EXTRA_MESSAGE = "message"
        private const val EXTRA_STATE = "state"
        private const val TITLE = "Aram TV | تحديث التطبيق"

        fun start(context: Context, releaseName: String) {
            val intent = Intent(context, UpdateNotificationService::class.java).apply {
                action = ACTION_PROGRESS
                putExtra(EXTRA_RELEASE, releaseName)
                putExtra(EXTRA_PERCENT, -1)
                putExtra(EXTRA_RECEIVED, 0L)
                putExtra(EXTRA_TOTAL, 0L)
                putExtra(EXTRA_MESSAGE, "يجري تنزيل التحديث $releaseName…")
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun update(
            context: Context,
            percent: Int,
            receivedBytes: Long,
            totalBytes: Long,
            message: String?,
        ) {
            val intent = Intent(context, UpdateNotificationService::class.java).apply {
                action = ACTION_PROGRESS
                putExtra(EXTRA_PERCENT, percent)
                putExtra(EXTRA_RECEIVED, receivedBytes)
                putExtra(EXTRA_TOTAL, totalBytes)
                if (!message.isNullOrBlank()) putExtra(EXTRA_MESSAGE, message)
            }
            context.startService(intent)
        }

        fun finish(context: Context, state: String) {
            val intent = Intent(context, UpdateNotificationService::class.java).apply {
                action = ACTION_FINISH
                putExtra(EXTRA_STATE, state)
            }
            context.startService(intent)
        }
    }

    private var foregroundStarted = false

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_FINISH -> finishNotification(intent.getStringExtra(EXTRA_STATE) ?: "ready", startId)
            else -> showProgress(intent, startId)
        }
        return START_NOT_STICKY
    }

    private fun showProgress(intent: Intent?, startId: Int) {
        val releaseName = intent?.getStringExtra(EXTRA_RELEASE).orEmpty()
        val percent = intent?.getIntExtra(EXTRA_PERCENT, -1) ?: -1
        val received = intent?.getLongExtra(EXTRA_RECEIVED, 0L) ?: 0L
        val total = intent?.getLongExtra(EXTRA_TOTAL, 0L) ?: 0L
        val customMessage = intent?.getStringExtra(EXTRA_MESSAGE)
        val message = customMessage ?: if (percent in 0..100 && total > 0L) {
            "جارٍ تنزيل $releaseName — $percent% (${formatBytes(received)} / ${formatBytes(total)})"
        } else if (percent in 0..100) {
            "جارٍ تنزيل التحديث — $percent%"
        } else {
            "جارٍ تنزيل التحديث — ${formatBytes(received)}"
        }
        val notification = buildNotification(message, percent, ongoing = true)
        startForeground(NOTIFICATION_ID, notification)
        foregroundStarted = true
    }

    private fun finishNotification(state: String, startId: Int) {
        val succeeded = state == "ready"
        val message = if (succeeded) {
            "اكتمل التنزيل والتحقق. جارٍ فتح شاشة تثبيت Android."
        } else {
            "تعذّر تنزيل التحديث أو التحقق منه. افتح التطبيق للمحاولة مجدداً."
        }
        val notification = buildNotification(
            message = message,
            percent = if (succeeded) 100 else -1,
            ongoing = false,
        )
        if (foregroundStarted) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_DETACH)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(false)
            }
            foregroundStarted = false
        }
        (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
            .notify(NOTIFICATION_ID, notification)
        stopSelfResult(startId)
    }

    private fun buildNotification(message: String, percent: Int, ongoing: Boolean): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        if (launchIntent != null) {
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            builder.setContentIntent(PendingIntent.getActivity(this, 73102, launchIntent, flags))
        }
        builder
            .setSmallIcon(if (ongoing) android.R.drawable.stat_sys_download else android.R.drawable.stat_sys_download_done)
            .setContentTitle(TITLE)
            .setContentText(message)
            .setStyle(Notification.BigTextStyle().bigText(message))
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setOnlyAlertOnce(true)
            .setOngoing(ongoing)
            .setAutoCancel(!ongoing)
        if (percent in 0..100) {
            builder.setProgress(100, percent, false)
        } else if (ongoing) {
            builder.setProgress(0, 0, true)
        } else {
            builder.setProgress(0, 0, false)
        }
        return builder.build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "تحديثات Aram TV",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "نسبة تنزيل تحديثات التطبيق والتحقق منها"
                setShowBadge(false)
            }
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .createNotificationChannel(channel)
        }
    }

    private fun formatBytes(value: Long): String {
        if (value < 1024L * 1024L) return "${value / 1024L} KB"
        return String.format(Locale.US, "%.1f MB", value / (1024.0 * 1024.0))
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
