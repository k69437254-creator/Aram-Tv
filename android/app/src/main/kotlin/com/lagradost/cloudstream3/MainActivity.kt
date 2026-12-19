package com.lagradost.cloudstream3

import android.app.Activity
import android.content.Intent
import androidx.activity.result.ActivityResultLauncher
import androidx.fragment.app.FragmentActivity

/** ABI-only activity symbols referenced by CloudStream extensions. */
open class MainActivity : FragmentActivity() {
    companion object {
        @Volatile var activity: Activity? = null
        @Volatile var activityResultLauncher: ActivityResultLauncher<Intent>? = null
    }
}
