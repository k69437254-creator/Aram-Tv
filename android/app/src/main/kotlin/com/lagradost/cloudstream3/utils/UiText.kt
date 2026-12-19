package com.lagradost.cloudstream3.utils

import android.content.Context
import androidx.annotation.StringRes

sealed class UiText {
    data class DynamicString(val value: String) : UiText() {
        override fun toString(): String = value
    }

    data class StringResource(
        @StringRes val resId: Int,
        val args: List<Any> = emptyList()
    ) : UiText() {
        override fun toString(): String = "resId=$resId, args=$args"
    }

    fun asString(context: Context): String = when (this) {
        is DynamicString -> value
        is StringResource -> {
            val template = context.getString(resId)
            if (args.isEmpty()) template else template.format(
                *args.map { if (it is UiText) it.asString(context) else it }.toTypedArray()
            )
        }
    }

    fun asStringNull(context: Context?): String? =
        context?.let { runCatching { asString(it) }.getOrNull() }
}
