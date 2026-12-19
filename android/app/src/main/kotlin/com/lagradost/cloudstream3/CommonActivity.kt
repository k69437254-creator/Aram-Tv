@file:Suppress("unused")

package com.lagradost.cloudstream3

import android.app.Activity
import com.lagradost.cloudstream3.utils.UiText

/** App-module compatibility object used by a number of CloudStream extensions. */
object CommonActivity {
    @Volatile
    @JvmField
    var activity: Activity? = null

    fun getActivity(): Activity? = activity

    fun setActivityInstance(newActivity: Activity?) {
        activity = newActivity
    }

    fun showToast(message: String?, duration: Int? = null) = Unit

    fun showToast(message: UiText?, duration: Int? = null) = Unit

    fun showToast(activity: Activity?, message: String?, duration: Int? = null) = Unit

    fun showToast(activity: Activity?, message: UiText, duration: Int) = Unit
}
