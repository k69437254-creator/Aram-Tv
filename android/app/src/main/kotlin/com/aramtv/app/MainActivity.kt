package com.aramtv.app

import android.app.UiModeManager
import android.content.Context
import android.content.res.Configuration
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// نشاط Flutter الرئيسي، مع قناة ميثود بسيطة تكشف ما إذا كان الجهاز الحالي
/// Android TV حقيقياً (عبر UiModeManager)، ليختار Dart الواجهة المناسبة.
class MainActivity : FlutterActivity() {
    private val channelName = "aramtv/platform"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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

    private fun isRunningOnTv(): Boolean {
        val uiModeManager = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        return uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
    }
}
