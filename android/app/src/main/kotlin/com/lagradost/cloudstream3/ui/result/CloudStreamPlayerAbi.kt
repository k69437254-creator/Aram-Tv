package com.lagradost.cloudstream3.ui.result

/** Small ABI types used only to resolve optional plugin player-action method signatures. */
open class ResultEpisode(
    val headerName: String = "",
    val name: String? = null,
    val poster: String? = null,
    val data: String = "",
)

open class LinkLoadingResult
