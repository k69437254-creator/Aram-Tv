package com.lagradost.cloudstream3

import android.app.Activity
import android.content.Context
import java.lang.ref.WeakReference

/** Compatibility alias used by extensions built against older CloudStream releases. */
class AcraApplication {
    companion object {
        var context: Context?
            get() = CloudStreamApp.context
            set(value) { CloudStreamApp.context = value }

        @Volatile private var activityRef: WeakReference<Activity>? = null

        fun setActivity(activity: Activity?) {
            activityRef = activity?.let(::WeakReference)
        }

        fun getActivity(): Activity? = activityRef?.get()

        fun <T> setKey(path: String, value: T) = CloudStreamApp.setKey(path, value)
        fun <T> setKey(folder: String, path: String, value: T) = CloudStreamApp.setKey(folder, path, value)
        inline fun <reified T : Any> getKey(path: String, defaultValue: T?): T? = CloudStreamApp.getKey(path, defaultValue)
        inline fun <reified T : Any> getKey(path: String): T? = CloudStreamApp.getKey(path)
        inline fun <reified T : Any> getKey(folder: String, path: String): T? = CloudStreamApp.getKey(folder, path)
        inline fun <reified T : Any> getKey(folder: String, path: String, defaultValue: T?): T? = CloudStreamApp.getKey(folder, path, defaultValue)
        fun getKeys(folder: String): List<String>? = CloudStreamApp.getKeys(folder)
        fun removeKeys(folder: String): Int? = CloudStreamApp.removeKeys(folder)
        fun removeKey(path: String) = CloudStreamApp.removeKey(path)
        fun removeKey(folder: String, path: String) = CloudStreamApp.removeKey(folder, path)
    }
}
