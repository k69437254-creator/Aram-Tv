package com.lagradost.cloudstream3.plugins

import android.content.Context
import android.content.res.Resources
import android.util.Log
import com.lagradost.cloudstream3.actions.VideoClickAction
import com.lagradost.cloudstream3.actions.VideoClickActionHolder

/**
 * Application-layer CloudStream plugin ABI. The superclass must stay BasePlugin:
 * existing .cs3 bytecode was compiled against this exact inheritance contract.
 */
abstract class Plugin : BasePlugin() {
    /** Called by CloudStream after the DEX entry class has been instantiated. */
    open fun load(context: Context) {
        load()
    }

    /** Optional custom settings callback exposed by some extensions. */
    var openSettings: ((context: Context) -> Unit)? = null

    /** Optional resources bundle used by extensions that declare requiresResources. */
    var resources: Resources? = null

    /** Registers extension-specific actions without replacing Aram Cinema's player UI. */
    fun registerVideoClickAction(element: VideoClickAction) {
        element.sourcePlugin = filename
        synchronized(VideoClickActionHolder.allVideoClickActions) {
            VideoClickActionHolder.allVideoClickActions.add(element)
        }
        Log.d(TAG, "Registered optional video action ${element.javaClass.name}")
    }

    private companion object {
        const val TAG = "AramCS3PluginABI"
    }
}
