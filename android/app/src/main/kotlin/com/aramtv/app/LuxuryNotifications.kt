package com.aramtv.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.os.Build
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * الشكل الفخم الموحّد لإشعارات Aram TV (أخبار ومباريات): أيقونة
 * نجمة ذهبية خاصة ولون ذهبي واهتزاز مميز وأولوية مناسبة لكل
 * نوع. إشعار الخبر عنوانه الرئيسي فقط مع صورته الحقيقية
 * BigPicture إن توفرت، دون متن موسّع أو عبارات إضافية، وضغطه
 * يفتح الخبر نفسه داخل التطبيق. إشعار المباراة بمتنه كما هو.
 *
 * حدود أندرويد الصادقة: النظام يتحكم بالتخطيط والخطوط والألوان
 * النهائية بحسب الشركة والمظهر، ولا يمكن فرض خلفية أو خط خاص
 * داخل إشعار نظام. وقناة إشعارات أُنشئت سابقاً على هاتف المستخدم
 * لا يغيّر أندرويد أهميتها ولا اهتزازها برمجياً احتراماً لاختيار
 * المستخدم؛ النمط هنا يسري على التثبيتات الجديدة، ومن عدّل
 * القناة من إعدادات النظام يبقى اختياره هو الحاكم.
 */
object LuxuryNotifications {
    const val GOLD = 0xFFC99635.toInt()

    /** اهتزاز مباراة: نبضتان ثم نبضة أطول، يُميَّز باللمس وحده. */
    private val MATCH_VIBRATION = longArrayOf(0, 180, 90, 180, 90, 340)

    /** اهتزاز خبر: أخف وأقصر من المباراة حتى لا يزعج. */
    private val NEWS_VIBRATION = longArrayOf(0, 90, 70, 150)

    private const val IMAGE_CONNECT_TIMEOUT_MS = 4_000
    private const val IMAGE_READ_TIMEOUT_MS = 4_000
    private const val IMAGE_MAX_BYTES = 2_500_000
    private const val IMAGE_MAX_DIMENSION = 1280

    /** خيوط تنزيل صور الأخبار: لا تنزيل على خيط الواجهة أبداً. */
    private val imageExecutor = Executors.newCachedThreadPool { runnable ->
        Thread(runnable, "aram-notification-image").apply { isDaemon = true }
    }

    /** إضافات نية ضغط إشعار الخبر: معرّف الخبر ورابطه لفتح قارئه. */
    const val EXTRA_NEWS_ID = "aram_news_id"
    const val EXTRA_NEWS_LINK = "aram_news_link"

    /**
     * إشعار خبر بالعنوان الرئيسي فقط: صورة الخبر الحقيقية تُنزَّل
     * بأمان في الخلفية (مهلة وحجم أقصى وفحص نوع)؛ فشلها أو بطؤها
     * لا يعطّل الإشعار، بل يصل بالعنوان وأيقونة التطبيق.
     */
    fun showNews(
        context: Context,
        id: Int,
        title: String,
        body: String,
        summary: String,
        imageUrl: String?,
        newsId: String? = null,
        newsLink: String? = null
    ) {
        val appContext = context.applicationContext
        // يصل الإشعار فوراً بعنوانه، ثم تُلحق به الصورة الكبيرة
        // عند اكتمال تنزيلها بتحديث صامت لنفس المعرّف
        // (onlyAlertOnce) فلا يتأخر الخبر ولا يرنّ مرتين.
        notifyNews(appContext, id, title, body, summary, null, newsId, newsLink, onlyAlertOnce = false)
        if (imageUrl.isNullOrBlank()) return
        imageExecutor.execute {
            val bitmap = try {
                downloadBitmap(imageUrl)
            } catch (_: Exception) {
                null
            } ?: return@execute
            try {
                notifyNews(appContext, id, title, body, summary, bitmap, newsId, newsLink, onlyAlertOnce = true)
            } catch (_: Exception) {
                // تحديث تعذّر (صلاحية ملغاة مثلاً)؛ الإشعار الأول باقٍ.
            }
        }
    }

    private fun notifyNews(
        context: Context,
        id: Int,
        title: String,
        body: String,
        summary: String,
        picture: Bitmap?,
        newsId: String?,
        newsLink: String?,
        onlyAlertOnce: Boolean
    ) {
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        ensureChannel(
            manager,
            channelId = "football_news",
            name = "✦ أخبار كرة القدم",
            description = "أخبار أنديتك المختارة بعناوينها وصورها",
            importance = NotificationManager.IMPORTANCE_DEFAULT,
            vibration = NEWS_VIBRATION
        )
        val builder = baseBuilder(
            context = context,
            id = id,
            channelId = "football_news",
            title = title,
            body = body,
            summary = summary,
            category = Notification.CATEGORY_SOCIAL,
            priority = Notification.PRIORITY_DEFAULT,
            vibration = NEWS_VIBRATION,
            onlyAlertOnce = onlyAlertOnce,
            newsId = newsId,
            newsLink = newsLink
        )
        applyPictureOrText(context, builder, title, body, summary, picture)
        manager.notify(id, builder.build())
    }

    /**
     * بانٍ أساسي لإشعار مباراة؛ منع التكرار والجدولة يبقيان في
     * [MatchNotifications] كما هما دون أي تغيير.
     */
    fun matchBuilder(
        context: Context,
        id: Int,
        title: String,
        body: String,
        summary: String
    ): Notification.Builder {
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        ensureChannel(
            manager,
            channelId = "match_alerts",
            name = "✦ إشعارات المباريات",
            description = "انطلاق المباراة والأهداف ونهاية الشوطين لأنديتك المختارة",
            importance = NotificationManager.IMPORTANCE_HIGH,
            vibration = MATCH_VIBRATION
        )
        val builder = baseBuilder(
            context = context,
            id = id,
            channelId = "match_alerts",
            title = title,
            body = body,
            summary = summary,
            category = Notification.CATEGORY_EVENT,
            priority = Notification.PRIORITY_HIGH,
            vibration = MATCH_VIBRATION,
            onlyAlertOnce = false
        )
        applyPictureOrText(context, builder, title, body, summary, null)
        return builder
    }

    private fun ensureChannel(
        manager: NotificationManager,
        channelId: String,
        name: String,
        description: String,
        importance: Int,
        vibration: LongArray
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        // إنشاء بنفس المعرّف يحدّث الاسم والوصف فقط إن وُجدت القناة؛
        // الأهمية والاهتزاز يسريان على القناة الجديدة ولا يتجاوزان
        // ما اختاره المستخدم بنفسه في إعدادات النظام.
        manager.createNotificationChannel(
            NotificationChannel(channelId, name, importance).apply {
                this.description = description
                enableVibration(true)
                vibrationPattern = vibration
                enableLights(true)
                lightColor = GOLD
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setShowBadge(true)
            }
        )
    }

    private fun baseBuilder(
        context: Context,
        id: Int,
        channelId: String,
        title: String,
        body: String,
        summary: String,
        category: String,
        priority: Int,
        vibration: LongArray,
        onlyAlertOnce: Boolean,
        newsId: String? = null,
        newsLink: String? = null
    ): Notification.Builder {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            // ضغط إشعار الخبر يحمل معرّفه ورابطه ليُفتح قارئه داخل
            // التطبيق؛ لا يظهر أيٌّ منهما نصاً في الإشعار.
            if (!newsId.isNullOrBlank()) putExtra(EXTRA_NEWS_ID, newsId)
            if (!newsLink.isNullOrBlank()) putExtra(EXTRA_NEWS_LINK, newsLink)
        }
        val pending = PendingIntent.getActivity(
            context,
            id,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        builder
            .setSmallIcon(R.drawable.ic_notification_aram)
            .setContentTitle(title)
            .setTicker(title)
        // متن/ملخص فارغان (إشعار خبر بالعنوان فقط) لا يُعرضان أصلاً،
        // فلا سطر إضافي تحت العنوان الرئيسي.
        if (body.isNotBlank()) {
            builder.setContentText(body.lineSequence().firstOrNull() ?: body)
        }
        if (summary.isNotBlank()) builder.setSubText(summary)
            .setContentIntent(pending)
            .setAutoCancel(true)
            .setCategory(category)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setColor(GOLD)
            .setShowWhen(true)
            .setOnlyAlertOnce(onlyAlertOnce)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            @Suppress("DEPRECATION")
            builder.setPriority(priority)
            @Suppress("DEPRECATION")
            builder.setDefaults(Notification.DEFAULT_SOUND or Notification.DEFAULT_LIGHTS)
            @Suppress("DEPRECATION")
            builder.setVibrate(vibration)
            @Suppress("DEPRECATION")
            builder.setLights(GOLD, 700, 1400)
        }
        return builder
    }

    /**
     * صورة حقيقية كبيرة بما يكفي: BigPicture بعنوان الإشعار فقط.
     * متن فارغ (خبر): لا BigText ولا ملخص، العنوان والصورة فقط.
     * متن موجود (مباراة): BigText كامل كما هو.
     */
    private fun applyPictureOrText(
        context: Context,
        builder: Notification.Builder,
        title: String,
        body: String,
        summary: String,
        picture: Bitmap?
    ) {
        if (picture != null && picture.width >= 320 && picture.height >= 180) {
            builder.setLargeIcon(picture)
            val style = Notification.BigPictureStyle()
                .bigPicture(picture)
                .bigLargeIcon(null as Bitmap?)
                .setBigContentTitle(title)
            if (body.isNotBlank()) {
                style.setSummaryText(body.replace('\n', ' ').take(220))
            }
            builder.setStyle(style)
            return
        }
        val large = picture ?: appIconBitmap(context)
        if (large != null) builder.setLargeIcon(large)
        if (body.isNotBlank()) {
            val style = Notification.BigTextStyle()
                .bigText(body)
                .setBigContentTitle(title)
            if (summary.isNotBlank()) style.setSummaryText(summary)
            builder.setStyle(style)
        }
    }

    /** رسم أيقونة التطبيق (تكيفية أو عادية) صورةً جانبية للإشعار. */
    private fun appIconBitmap(context: Context): Bitmap? {
        return try {
            val drawable = context.getDrawable(R.mipmap.ic_launcher) ?: return null
            val size = 192
            val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            drawable.setBounds(0, 0, size, size)
            drawable.draw(canvas)
            bitmap
        } catch (_: Exception) {
            null
        }
    }

    /**
     * تنزيل صورة خبر آمن ومحدود: http/https فقط، بلا بيانات دخول
     * في الرابط، مهلة اتصال وقراءة، سقف حجم، نوع صورة إن أعلنه
     * الخادم، وتصغير أبعاد قبل فك الترميز حتى لا تنفجر الذاكرة.
     * أي فشل يعيد null والإشعار يصل بدونه.
     */
    internal fun downloadBitmap(rawUrl: String): Bitmap? {
        val url = try {
            URL(rawUrl.trim())
        } catch (_: Exception) {
            return null
        }
        if (url.protocol != "https" && url.protocol != "http") return null
        if (url.host.isNullOrBlank() || !url.userInfo.isNullOrBlank()) return null
        var connection: HttpURLConnection? = null
        try {
            connection = (url.openConnection() as? HttpURLConnection) ?: return null
            connection.connectTimeout = IMAGE_CONNECT_TIMEOUT_MS
            connection.readTimeout = IMAGE_READ_TIMEOUT_MS
            connection.instanceFollowRedirects = true
            connection.setRequestProperty("Accept", "image/*")
            connection.setRequestProperty("User-Agent", "AramTV/1.0")
            val status = connection.responseCode
            if (status < 200 || status >= 300) return null
            // إعادة توجيه لغير http/https لا تُقبل.
            val finalProtocol = connection.url?.protocol
            if (finalProtocol != "https" && finalProtocol != "http") return null
            val contentType = connection.contentType?.lowercase()
            if (!contentType.isNullOrBlank() &&
                !contentType.startsWith("image/") &&
                !contentType.startsWith("application/octet-stream")
            ) {
                return null
            }
            // contentLength (لا Long) توافقاً مع minSdk 23.
            if (connection.contentLength > IMAGE_MAX_BYTES) return null
            val bytes = ByteArrayOutputStream()
            connection.inputStream.use { input ->
                val buffer = ByteArray(16 * 1024)
                while (true) {
                    val read = input.read(buffer)
                    if (read < 0) break
                    if (bytes.size() + read > IMAGE_MAX_BYTES) return null
                    bytes.write(buffer, 0, read)
                }
            }
            val data = bytes.toByteArray()
            if (data.isEmpty()) return null
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(data, 0, data.size, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= IMAGE_MAX_DIMENSION ||
                bounds.outHeight / (sample * 2) >= IMAGE_MAX_DIMENSION
            ) {
                sample *= 2
            }
            val options = BitmapFactory.Options().apply { inSampleSize = sample }
            return BitmapFactory.decodeByteArray(data, 0, data.size, options)
        } catch (_: Exception) {
            return null
        } finally {
            connection?.disconnect()
        }
    }
}
