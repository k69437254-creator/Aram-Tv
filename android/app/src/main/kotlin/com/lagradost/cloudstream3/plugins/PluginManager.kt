package com.lagradost.cloudstream3.plugins

import kotlinx.coroutines.sync.Mutex

const val PLUGINS_KEY = "PLUGINS_KEY"
const val PLUGINS_KEY_LOCAL = "PLUGINS_KEY_LOCAL"
const val PLUGIN_VERSION_NOT_SET = Int.MIN_VALUE
const val PLUGIN_VERSION_ALWAYS_UPDATE = -1

/** CloudStream's app-layer plugin metadata type, retained for extension ABI compatibility. */
data class PluginData(
    val internalName: String,
    val url: String?,
    val isOnline: Boolean,
    val filePath: String,
    val version: Int,
)

/**
 * Compatibility surface for extension code. Aram owns installation and updating;
 * these methods expose loaded-runtime state only and do not mutate plugin files.
 */
object PluginManager {
    const val TAG = "PluginManager"
    val lock = Mutex()

    @Volatile var currentlyLoading: String? = null

    val plugins: MutableMap<String, BasePlugin> = LinkedHashMap()
    val urlPlugins: MutableMap<String, BasePlugin> = LinkedHashMap()

    @Volatile var loadedLocalPlugins: Boolean = false
        private set
    @Volatile var loadedOnlinePlugins: Boolean = false
        private set

    fun getPluginsOnline(): Array<PluginData> = emptyArray()
    fun getPluginsLocal(): Array<PluginData> = emptyArray()
}
