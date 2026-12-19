package com.lagradost.cloudstream3.actions

import android.content.Context
import com.lagradost.cloudstream3.ui.result.LinkLoadingResult
import com.lagradost.cloudstream3.ui.result.ResultEpisode
import com.lagradost.cloudstream3.utils.ExtractorLinkType
import com.lagradost.cloudstream3.utils.UiText

/** ABI-compatible action base. Aram Cinema intentionally retains control of playback UI. */
abstract class VideoClickAction {
    abstract val name: UiText
    open val oneSource: Boolean = false
    open val isPlayer: Boolean = false
    open val sourceTypes: Set<ExtractorLinkType> = ExtractorLinkType.entries.toSet()
    var sourcePlugin: String? = null

    abstract fun shouldShow(context: Context?, video: ResultEpisode?): Boolean
    abstract suspend fun runAction(context: Context?, video: ResultEpisode, result: LinkLoadingResult, index: Int?)

    fun uniqueId(): String = "${sourcePlugin}:${this::class.java.name}"

    fun shouldShowSafe(context: Context?, video: ResultEpisode?): Boolean =
        runCatching { shouldShow(context, video) }.getOrDefault(false)
}

object VideoClickActionHolder {
    val allVideoClickActions: MutableList<VideoClickAction> = java.util.Collections.synchronizedList(mutableListOf())
}
