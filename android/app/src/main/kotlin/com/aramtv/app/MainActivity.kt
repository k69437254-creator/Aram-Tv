package com.aramtv.app


import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import java.io.File
import java.io.FileInputStream
import android.app.UiModeManager
import android.content.Context
import android.content.res.Configuration
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.aramtv.app.cloudstream.CloudStreamCinemaBridge

/// نشاط Flutter الرئيسي، مع قناة ميثود بسيطة تكشف ما إذا كان الجهاز الحالي
/// Android TV حقيقياً (عبر UiModeManager)، ليختار Dart الواجهة المناسبة.
class MainActivity : FlutterActivity() {
    companion object {
        /** true ما دامت الواجهة ظاهرة؛ فحص الخلفية لا يزاحم مؤقّتها. */
        @Volatile
        var isForeground: Boolean = false
    }

    override fun onResume() {
        super.onResume()
        isForeground = true
    }

    override fun onPause() {
        isForeground = false
        super.onPause()
    }

    private val channelName = "aramtv/platform"

    /** قناة إشعارات الأخبار: ضغط الإشعار يصل الواجهة عبرها. */
    private var newsNotificationsChannel: MethodChannel? = null

    /** خبر مضغوط قبل جاهزية الواجهة (إقلاع بارد): يُستهلك مرة واحدة. */
    private var pendingNewsOpen: Map<String, String>? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val news = newsOpenFrom(intent) ?: return
        // التطبيق يعمل: افتح الخبر فوراً؛ إن لم تجهز الواجهة بعد
        // يبقى معلّقاً حتى تستهلكه عند بدئها.
        pendingNewsOpen = news
        newsNotificationsChannel?.invokeMethod("openNews", news)
    }

    private fun newsOpenFrom(intent: Intent?): Map<String, String>? {
        val id = intent?.getStringExtra(LuxuryNotifications.EXTRA_NEWS_ID)
        val link = intent?.getStringExtra(LuxuryNotifications.EXTRA_NEWS_LINK)
        if (id.isNullOrBlank() && link.isNullOrBlank()) return null
        return mapOf("newsId" to (id ?: ""), "newsLink" to (link ?: ""))
    }
    private val oscarLiveBridge by lazy { OscarLiveBridge(applicationContext) }
    private val cloudStreamCinemaBridge by lazy { CloudStreamCinemaBridge(applicationContext) }
    private val cinemaDownloadManager by lazy { CinemaDownloadManager(applicationContext) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        configureUpdaterChannel(flutterEngine)
        configureNewsNotificationsChannel(flutterEngine)
        configureMatchNotificationsChannel(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "aramtv/cloudstream")
            .setMethodCallHandler { call, result ->
                cloudStreamCinemaBridge.handle(call, result, this)
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "aramtv/downloads")
            .setMethodCallHandler { call, result -> cinemaDownloadManager.handle(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "aramtv/oscar")
            .setMethodCallHandler { call, result -> oscarLiveBridge.handle(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getDeviceId" -> result.success(
                        Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID)
                    )
                    "isAndroidTv" -> result.success(isRunningOnTv())
                    else -> result.notImplemented()
                }
            }
    }

    /** إشعارات أخبار كرة القدم المحلية عند وصول خبر جديد مطابق لتفضيل المستخدم. */
    private fun configureNewsNotificationsChannel(flutterEngine: FlutterEngine) {
        // إقلاع بارد من ضغط إشعار خبر: يُحفظ ليُستهلك مرة واحدة.
        pendingNewsOpen = newsOpenFrom(intent)
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "aramtv/news_notifications"
        )
        newsNotificationsChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "showNewsNotification" -> {
                    // العنوان الرئيسي فقط والصورة الكبيرة في
                    // LuxuryNotifications؛ تنزيل الصورة في الخلفية
                    // وفشله لا يعطّل الإشعار.
                    LuxuryNotifications.showNews(
                        this,
                        call.argument<Int>("id") ?: 7001,
                        call.argument<String>("title") ?: "✦ خبر: كرة القدم",
                        call.argument<String>("body") ?: "",
                        call.argument<String>("summary") ?: "",
                        call.argument<String>("imageUrl"),
                        call.argument<String>("newsId"),
                        call.argument<String>("newsLink")
                    )
                    result.success(true)
                }
                "consumePendingNewsOpen" -> {
                    val pending = pendingNewsOpen
                    pendingNewsOpen = null
                    intent?.removeExtra(LuxuryNotifications.EXTRA_NEWS_ID)
                    intent?.removeExtra(LuxuryNotifications.EXTRA_NEWS_LINK)
                    result.success(pending)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** إشعارات المباريات الفورية وجدولة فحصها في الخلفية. */
    private fun configureMatchNotificationsChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "aramtv/match_notifications")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "showMatchNotification" -> {
                        val shown = MatchNotifications.show(
                            this,
                            call.argument<Int>("id") ?: 9001,
                            call.argument<String>("title") ?: "Aram TV",
                            call.argument<String>("body") ?: "",
                            call.argument<String>("eventKey") ?: "",
                            call.argument<String>("summary") ?: "Aram TV ✦"
                        )
                        result.success(shown)
                    }
                    "scheduleMatchCheck" -> {
                        val delay = call.argument<Number>("delaySeconds")?.toLong() ?: 900L
                        MatchNotifications.schedule(this, delay)
                        result.success(true)
                    }
                    "cancelMatchCheck" -> {
                        MatchNotifications.cancel(this)
                        result.success(true)
                    }
                    "backgroundCheckDone" -> result.success(true)
                    else -> result.notImplemented()
                }
            }
    }

    private fun isRunningOnTv(): Boolean {
        val uiModeManager = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        return uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
    }


    /** Separate method channel for the self-updater; leaves existing handlers untouched. */
    private fun configureUpdaterChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "aramtv/updater")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canInstallApks" -> result.success(canInstallApks())
                    "startDownloadNotification" -> {
                        val releaseName = call.argument<String>("releaseName") ?: "التحديث الجديد"
                        UpdateNotificationService.start(this, releaseName)
                        result.success(true)
                    }
                    "updateDownloadNotification" -> {
                        val percent = call.argument<Int>("percent") ?: -1
                        val received = call.argument<Number>("receivedBytes")?.toLong() ?: 0L
                        val total = call.argument<Number>("totalBytes")?.toLong() ?: 0L
                        val message = call.argument<String>("message")
                        UpdateNotificationService.update(this, percent, received, total, message)
                        result.success(true)
                    }
                    "finishDownloadNotification" -> {
                        val state = call.argument<String>("state") ?: "ready"
                        UpdateNotificationService.finish(this, state)
                        result.success(true)
                    }
                    "openInstallSettings" -> {
                        openInstallSettings()
                        result.success(true)
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("BAD_ARGUMENT", "مسار ملف التحديث غير صالح", null)
                        } else {
                            try {
                                result.success(installApk(path))
                            } catch (error: Exception) {
                                result.error("INSTALL_FAILED", error.message ?: "تعذر بدء التثبيت", null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun canInstallApks(): Boolean {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls()
    }

    private fun openInstallSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !canInstallApks()) {
            val settingsIntent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName"),
            )
            startActivity(settingsIntent)
        }
    }

    private fun installApk(path: String): String {
        if (!canInstallApks()) {
            openInstallSettings()
            return "permission_required"
        }

        val apkFile = File(path)
        require(apkFile.isFile && apkFile.length() > 0L) { "ملف التحديث غير موجود أو فارغ" }

        val installer = packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(packageName)
        params.setSize(apkFile.length())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Android may still require confirmation; the receiver handles that status.
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }

        val sessionId = installer.createSession(params)
        try {
            installer.openSession(sessionId).use { session ->
                FileInputStream(apkFile).use { input ->
                    session.openWrite("base.apk", 0L, apkFile.length()).use { output ->
                        input.copyTo(output)
                        session.fsync(output)
                    }
                }
                val statusIntent = Intent(this, InstallResultReceiver::class.java)
                    .setAction("$packageName.INSTALL_STATUS")
                val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or (
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
                )
                val statusPendingIntent = PendingIntent.getBroadcast(this, sessionId, statusIntent, pendingFlags)
                session.commit(statusPendingIntent.intentSender)
            }
        } catch (error: Exception) {
            try {
                installer.abandonSession(sessionId)
            } catch (_: Exception) {
                // Preserve the original installation error.
            }
            throw error
        }
        return "submitted"
    }
}
