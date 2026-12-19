package com.lagradost.cloudstream3

import android.app.Activity
import android.app.Application
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import androidx.fragment.app.Fragment
import androidx.fragment.app.FragmentActivity
import android.net.Uri
import android.util.Log
import java.lang.ref.WeakReference

/** Minimal application-context and settings contract required by CloudStream add-ons. */
open class CloudStreamApp : Application() {
    companion object {
        @Volatile private var contextRef: WeakReference<Context>? = null

        var context: Context?
            get() = contextRef?.get()
            set(value) {
                contextRef = value?.let(::WeakReference)
                if (value != null) {
                    runCatching { com.lagradost.api.setContext(WeakReference(value)) }
                        .onFailure { Log.w(TAG, "CloudStream ContextHelper was not initialized: ${it.message}") }
                }
            }

        var cfUserAgent: String =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

        tailrec fun Context.getActivity(): Activity? = when (this) {
            is Activity -> this
            is ContextWrapper -> baseContext.getActivity()
            else -> null
        }

        fun <T : Any> setKeyClass(path: String, value: T) {
            context?.let { com.lagradost.cloudstream3.utils.DataStore.run { it.setKey(path, value) } }
        }

        fun <T : Any> getKeyClass(path: String, valueType: Class<T>): T? =
            context?.let { com.lagradost.cloudstream3.utils.DataStore.run { it.getKey(path, valueType) } }

        fun <T> setKey(path: String, value: T) {
            context?.let { com.lagradost.cloudstream3.utils.DataStore.run { it.setKey(path, value) } }
        }

        fun <T> setKey(folder: String, path: String, value: T) {
            context?.let { com.lagradost.cloudstream3.utils.DataStore.run { it.setKey(folder, path, value) } }
        }
        inline fun <reified T : Any> getKey(path: String, defaultValue: T?): T? = context?.let { com.lagradost.cloudstream3.utils.DataStore.run { it.getKey(path, defaultValue) } } ?: defaultValue
        inline fun <reified T : Any> getKey(path: String): T? = getKey(path, null)
        inline fun <reified T : Any> getKey(folder: String, path: String): T? = context?.let { com.lagradost.cloudstream3.utils.DataStore.run { it.getKey(folder, path) } }
        inline fun <reified T : Any> getKey(folder: String, path: String, defaultValue: T?): T? = context?.let { com.lagradost.cloudstream3.utils.DataStore.run { it.getKey(folder, path, defaultValue) } } ?: defaultValue
        fun getKeys(folder: String): List<String>? = context?.let { com.lagradost.cloudstream3.utils.DataStore.run { it.getKeys(folder) } }
        fun removeKeys(folder: String): Int? = context?.let { com.lagradost.cloudstream3.utils.DataStore.run { it.removeKeys(folder) } }
        fun removeKey(path: String) { context?.let { com.lagradost.cloudstream3.utils.DataStore.run { it.removeKey(path) } } }
        fun removeKey(folder: String, path: String) { context?.let { com.lagradost.cloudstream3.utils.DataStore.run { it.removeKey(folder, path) } } }

        fun openBrowser(url: String, fallbackWebView: Boolean = false, fragment: Fragment? = null) {
            val current = fragment?.context ?: context ?: return
            runCatching {
                current.startActivity(
                    Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                        if (current !is Activity) addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                )
            }.onFailure { Log.w(TAG, "Could not open extension URL: ${it.message}") }
        }

        fun openBrowser(url: String, activity: FragmentActivity?) {
            openBrowser(url, false, activity?.supportFragmentManager?.fragments?.lastOrNull())
        }

        private const val TAG = "AramCloudStreamApp"
    }
}
