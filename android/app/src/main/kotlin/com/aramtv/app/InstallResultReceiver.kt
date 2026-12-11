package com.aramtv.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import android.util.Log
import android.widget.Toast

/** Receives the install-session result and displays Android's confirmation UI
 * when PackageInstaller reports that user action is required. */
class InstallResultReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(
            PackageInstaller.EXTRA_STATUS,
            PackageInstaller.STATUS_FAILURE,
        )
        val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE).orEmpty()

        when (status) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirmationIntent: Intent? = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                confirmationIntent?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                if (confirmationIntent != null) {
                    context.startActivity(confirmationIntent)
                } else {
                    Toast.makeText(
                        context,
                        "يلزم تأكيد تثبيت تحديث Aram TV من Android.",
                        Toast.LENGTH_LONG,
                    ).show()
                }
            }

            PackageInstaller.STATUS_SUCCESS -> {
                Log.i("AramTvUpdater", "APK update installed successfully")
            }

            else -> {
                Log.w("AramTvUpdater", "APK update failed ($status): $message")
                Toast.makeText(
                    context,
                    "تعذر تثبيت تحديث Aram TV. تأكد من توافق توقيع النسخة الجديدة.",
                    Toast.LENGTH_LONG,
                ).show()
            }
        }
    }
}
