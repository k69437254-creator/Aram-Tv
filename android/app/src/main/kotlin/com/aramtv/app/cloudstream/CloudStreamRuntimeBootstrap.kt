package com.aramtv.app.cloudstream

import android.app.Activity
import android.content.Context
import android.util.Log
import com.lagradost.cloudstream3.AcraApplication
import com.lagradost.cloudstream3.CloudStreamApp
import com.lagradost.cloudstream3.CommonActivity
import com.lagradost.cloudstream3.MainActivity
import com.lagradost.cloudstream3.app
import okhttp3.Cookie
import okhttp3.CookieJar
import okhttp3.HttpUrl
import okhttp3.OkHttpClient
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.TimeUnit
import java.security.Security
import org.conscrypt.Conscrypt

/** Initializes the reusable CloudStream library without replacing Aram's Application class. */
internal object CloudStreamRuntimeBootstrap {
    @Volatile private var initialized = false
    private val cookies = MemoryCookieJar()

    @Synchronized
    fun initialize(context: Context, activity: Activity) {
        CloudStreamApp.context = context.applicationContext
        AcraApplication.context = context.applicationContext
        AcraApplication.setActivity(activity)
        MainActivity.activity = activity
        CommonActivity.activity = activity

        if (!initialized) {
            runCatching { Security.insertProviderAt(Conscrypt.newProvider(), 1) }
                .onFailure { Log.w(TAG, "Conscrypt provider setup was skipped: ${it.message}") }
            // CloudStream extensions use the library's `app` Requests facade. Keep normal
            // certificate validation enabled; only provide redirects, timeouts and cookies.
            app.baseClient = OkHttpClient.Builder()
                .cookieJar(cookies)
                .connectTimeout(20, TimeUnit.SECONDS)
                .readTimeout(55, TimeUnit.SECONDS)
                .writeTimeout(35, TimeUnit.SECONDS)
                .followRedirects(true)
                .followSslRedirects(true)
                .build()
            app.defaultHeaders = mapOf(
                "User-Agent" to CloudStreamApp.cfUserAgent,
                "Accept-Language" to "ar,en-US;q=0.8,en;q=0.6",
            )
            initialized = true
            Log.i(TAG, "CloudStream request facade initialized with platform TLS validation")
        }
    }

    private class MemoryCookieJar : CookieJar {
        private val values = CopyOnWriteArrayList<Cookie>()

        override fun saveFromResponse(url: HttpUrl, cookies: List<Cookie>) {
            values.removeAll { old ->
                cookies.any { incoming ->
                    incoming.name == old.name && incoming.domain == old.domain && incoming.path == old.path
                }
            }
            values.removeAll { it.expiresAt < System.currentTimeMillis() }
            values.addAll(cookies.filterNot { it.expiresAt < System.currentTimeMillis() })
        }

        override fun loadForRequest(url: HttpUrl): List<Cookie> {
            values.removeAll { it.expiresAt < System.currentTimeMillis() }
            return values.filter { it.matches(url) }
        }
    }

    private const val TAG = "AramCS3Bootstrap"
}

internal object PluginRuntimeManager {
    @Volatile var currentlyLoading: String? = null
}
