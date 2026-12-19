@file:Suppress("unused", "MemberVisibilityCanBePrivate")

package com.lagradost.cloudstream3.utils

import android.content.Context
import android.content.SharedPreferences
import android.util.Log
import androidx.core.content.edit
import androidx.preference.PreferenceManager
import com.fasterxml.jackson.databind.DeserializationFeature
import com.fasterxml.jackson.databind.json.JsonMapper
import com.fasterxml.jackson.module.kotlin.kotlinModule

/** Dedicated preferences namespace for CloudStream add-ons. */
const val PREFERENCES_NAME = "aram_cloudstream_plugin_preferences"

/** SharedPreferences editor ABI used by CloudStream plugins. */
data class Editor(val editor: SharedPreferences.Editor) {
    fun <T> setKeyRaw(path: String, value: T) {
        when (value) {
            is Boolean -> editor.putBoolean(path, value)
            is Int -> editor.putInt(path, value)
            is String -> editor.putString(path, value)
            is Float -> editor.putFloat(path, value)
            is Long -> editor.putLong(path, value)
            is Set<*> -> if (value.all { it is String }) {
                @Suppress("UNCHECKED_CAST")
                editor.putStringSet(path, value as Set<String>)
            } else {
                editor.putString(path, DataStore.mapper.writeValueAsString(value))
            }
            else -> editor.putString(path, DataStore.mapper.writeValueAsString(value))
        }
    }

    fun apply() {
        editor.apply()
    }
}

/** SharedPreferences-backed implementation of CloudStream's extension preference API. */
object DataStore {
    val mapper: JsonMapper = JsonMapper.builder()
        .addModule(kotlinModule())
        .configure(DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES, false)
        .build()

    fun Context.getSharedPrefs(): SharedPreferences = getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE)
    fun Context.getDefaultSharedPrefs(): SharedPreferences =
        PreferenceManager.getDefaultSharedPreferences(this)
    fun getFolderName(folder: String, path: String): String = "$folder/$path"

    fun editor(context: Context, isEditingAppSettings: Boolean = false): Editor {
        val preferences = if (isEditingAppSettings) {
            context.getDefaultSharedPrefs()
        } else {
            context.getSharedPrefs()
        }
        return Editor(preferences.edit())
    }

    fun Context.getKeys(folder: String): List<String> {
        val prefix = folder.trimEnd('/') + "/"
        return getSharedPrefs().all.keys.filter { it.startsWith(prefix) }
    }

    fun Context.containsKey(path: String): Boolean = getSharedPrefs().contains(path)
    fun Context.containsKey(folder: String, path: String): Boolean = containsKey(getFolderName(folder, path))

    fun Context.removeKey(path: String) {
        runCatching { getSharedPrefs().edit { remove(path) } }
            .onFailure { Log.w("AramCS3DataStore", "removeKey failed: ${it.message}") }
    }

    fun Context.removeKey(folder: String, path: String) = removeKey(getFolderName(folder, path))

    fun Context.removeKeys(folder: String): Int {
        val keys = getKeys(folder)
        runCatching { getSharedPrefs().edit { keys.forEach { key -> remove(key) } } }
            .onFailure { Log.w("AramCS3DataStore", "removeKeys failed: ${it.message}") }
        return keys.size
    }

    fun <T> Context.setKey(path: String, value: T) {
        runCatching { getSharedPrefs().edit { putString(path, mapper.writeValueAsString(value)) } }
            .onFailure { Log.w("AramCS3DataStore", "setKey failed: ${it.message}") }
    }

    fun <T> Context.setKey(folder: String, path: String, value: T) = setKey(getFolderName(folder, path), value)

    fun <T> String.toKotlinObject(valueType: Class<T>): T = mapper.readValue(this, valueType)

    inline fun <reified T : Any> String.toKotlinObject(): T = mapper.readValue(this, T::class.java)

    fun <T> Context.getKey(path: String, valueType: Class<T>): T? = runCatching {
        val json = getSharedPrefs().getString(path, null) ?: return null
        json.toKotlinObject(valueType)
    }.getOrNull()

    inline fun <reified T : Any> Context.getKey(path: String, defaultValue: T?): T? = try {
        val json = getSharedPrefs().getString(path, null) ?: return defaultValue
        json.toKotlinObject<T>()
    } catch (_: Exception) {
        defaultValue
    }

    inline fun <reified T : Any> Context.getKey(path: String): T? = getKey(path, null)
    inline fun <reified T : Any> Context.getKey(folder: String, path: String): T? = getKey(getFolderName(folder, path), null)
    inline fun <reified T : Any> Context.getKey(folder: String, path: String, defaultValue: T?): T? =
        getKey(getFolderName(folder, path), defaultValue) ?: defaultValue
}
