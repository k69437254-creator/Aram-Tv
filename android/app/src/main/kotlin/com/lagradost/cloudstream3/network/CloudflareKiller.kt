package com.lagradost.cloudstream3.network

import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import androidx.annotation.AnyThread
import com.lagradost.cloudstream3.AcraApplication
import com.lagradost.cloudstream3.CloudStreamApp
import okhttp3.Headers
import okhttp3.Headers.Companion.toHeaders
import okhttp3.Interceptor
import okhttp3.Request
import okhttp3.Response
import java.net.URI
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

private val cloudStreamDefaultHeaders = mapOf("user-agent" to CloudStreamApp.cfUserAgent)

fun getHeaders(headers: Map<String, String>, cookie: Map<String, String>): Headers {
    val cookieHeader = if (cookie.isEmpty()) emptyMap() else mapOf(
        "Cookie" to cookie.entries.joinToString("; ") { "${it.key}=${it.value}" },
    )
    return (cloudStreamDefaultHeaders + headers + cookieHeader).toHeaders()
}

/**
 * Cloudflare helper for legacy CloudStream providers. A WebView is used only to obtain
 * the site's own clearance cookie. HTTPS certificate failures are never overridden.
 */
@AnyThread
class CloudflareKiller : Interceptor {
    companion object {
        const val TAG = "AramCloudflareKiller"
        private const val CHALLENGE_TIMEOUT_MS = 28_000L
        private const val POLL_INTERVAL_MS = 500L

        fun parseCookieMap(cookie: String): Map<String, String> = cookie.split(";")
            .mapNotNull { pair ->
                val split = pair.trim().split("=", limit = 2)
                val key = split.getOrNull(0)?.trim().orEmpty()
                val value = split.getOrNull(1)?.trim().orEmpty()
                if (key.isBlank() || value.isBlank()) null else key to value
            }.toMap()
    }

    val savedCookies: MutableMap<String, Map<String, String>> = ConcurrentHashMap()
    private val handler = Handler(Looper.getMainLooper())

    fun getCookieHeaders(url: String): Headers {
        val host = runCatching { URI(url).host }.getOrNull().orEmpty()
        return getHeaders(
            mapOf("user-agent" to (WebViewAgent.current ?: CloudStreamApp.cfUserAgent)),
            savedCookies[host].orEmpty(),
        )
    }

    override fun intercept(chain: Interceptor.Chain): Response {
        val original = chain.request()
        val host = original.url.host
        val existing = savedCookies[host]
        val request = if (!existing.isNullOrEmpty()) {
            original.newBuilder()
                .header("Cookie", existing.entries.joinToString("; ") { "${it.key}=${it.value}" })
                .header("User-Agent", WebViewAgent.current ?: original.header("User-Agent") ?: CloudStreamApp.cfUserAgent)
                .build()
        } else original

        val response = chain.proceed(request)
        val server = response.header("Server").orEmpty().lowercase()
        val challenge = response.code in setOf(403, 429, 503) ||
            response.header("cf-mitigated").equals("challenge", ignoreCase = true)
        val cloudflare = server.contains("cloudflare") || response.header("cf-ray") != null || response.header("cf-mitigated") != null
        if (!challenge || !cloudflare) return response

        val cookies = solveChallenge(original.url.toString(), original)
        if (cookies.isNullOrEmpty() || cookies.keys.none { it.equals("cf_clearance", true) }) {
            Log.w(TAG, "No Cloudflare clearance cookie was obtained for $host")
            return response
        }

        savedCookies[host] = cookies
        response.close()
        val retried = original.newBuilder()
            .header("Cookie", cookies.entries.joinToString("; ") { "${it.key}=${it.value}" })
            .header("User-Agent", WebViewAgent.current ?: original.header("User-Agent") ?: CloudStreamApp.cfUserAgent)
            .build()
        Log.i(TAG, "Retrying the provider request for $host with the WebView clearance cookie")
        return chain.proceed(retried)
    }

    private fun solveChallenge(url: String, request: Request): Map<String, String>? {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            Log.w(TAG, "Cloudflare challenge requested from the main thread; refusing to block the UI")
            return null
        }
        val activity = AcraApplication.getActivity() ?: return null
        val completed = CountDownLatch(1)
        val session = ChallengeSession(url, System.currentTimeMillis() + CHALLENGE_TIMEOUT_MS, completed)

        handler.post {
            try {
                CookieManager.getInstance().setAcceptCookie(true)
                val webView = WebView(activity)
                val holder = FrameLayout(activity).apply {
                    alpha = 0.03f
                    isClickable = false
                    isFocusable = false
                }
                val root = activity.window.decorView as? ViewGroup
                    ?: throw IllegalStateException("Activity has no decor view")
                root.addView(holder, ViewGroup.LayoutParams(2, 2))
                holder.addView(webView, FrameLayout.LayoutParams(2, 2))
                session.webView = webView
                session.holder = holder

                webView.settings.javaScriptEnabled = true
                webView.settings.domStorageEnabled = true
                webView.settings.loadsImagesAutomatically = true
                WebViewAgent.current = webView.settings.userAgentString
                webView.webViewClient = object : WebViewClient() {
                    override fun onPageFinished(view: WebView?, finishedUrl: String?) {
                        pollChallenge(session)
                    }
                }
                val headers = LinkedHashMap<String, String>()
                for (index in 0 until request.headers.size) {
                    headers[request.headers.name(index)] = request.headers.value(index)
                }
                webView.loadUrl(url, headers)
                handler.postDelayed({ pollChallenge(session) }, POLL_INTERVAL_MS)
            } catch (error: Throwable) {
                Log.w(TAG, "Cloudflare WebView could not start: ${error.message}")
                finishChallenge(session, null)
            }
        }

        try {
            completed.await(CHALLENGE_TIMEOUT_MS + 2_000L, TimeUnit.MILLISECONDS)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
        if (!session.finished) handler.post { finishChallenge(session, null) }
        return session.cookies
    }

    private fun pollChallenge(session: ChallengeSession) {
        if (session.finished) return
        val rawCookies = runCatching { CookieManager.getInstance().getCookie(session.url) }.getOrNull().orEmpty()
        val parsed = parseCookieMap(rawCookies)
        if (parsed.keys.any { it.equals("cf_clearance", true) }) {
            finishChallenge(session, parsed)
        } else if (System.currentTimeMillis() >= session.deadline) {
            finishChallenge(session, null)
        } else {
            handler.postDelayed({ pollChallenge(session) }, POLL_INTERVAL_MS)
        }
    }

    private fun finishChallenge(session: ChallengeSession, cookies: Map<String, String>?) {
        if (session.finished) return
        session.finished = true
        session.cookies = cookies
        if (cookies != null) runCatching { CookieManager.getInstance().flush() }
        runCatching {
            session.webView?.stopLoading()
            session.holder?.removeView(session.webView)
            (session.holder?.parent as? ViewGroup)?.removeView(session.holder)
            session.webView?.destroy()
        }
        session.webView = null
        session.holder = null
        session.latch.countDown()
    }

    private class ChallengeSession(
        val url: String,
        val deadline: Long,
        val latch: CountDownLatch,
    ) {
        @Volatile var finished: Boolean = false
        @Volatile var cookies: Map<String, String>? = null
        var webView: WebView? = null
        var holder: FrameLayout? = null
    }

    private object WebViewAgent {
        @Volatile var current: String? = null
    }
}
