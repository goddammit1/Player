package com.player.player

import android.content.Context
import android.content.res.Configuration
import java.util.Locale

/**
 * Язык нативных поверхностей Android (уведомления, плитка, Toast).
 *
 * Flutter присылает явный выбор через MethodChannel "player/app_locale";
 * "system" означает следовать системной локали. Значение хранится в
 * SharedPreferences, поэтому сервис и плитка используют его даже без
 * запущенного Flutter-UI.
 */
object AppLocale {
    private const val PREFS = "player_app_locale"
    private const val KEY = "language"
    private const val SYSTEM = "system"

    fun set(context: Context, language: String?) {
        val value = when (language) {
            "ru", "en" -> language
            else -> SYSTEM
        }
        context.applicationContext
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY, value)
            .apply()
    }

    fun current(context: Context): String =
        context.applicationContext
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY, SYSTEM) ?: SYSTEM

    /** Контекст с ресурсами выбранного языка; system оставляем как есть. */
    fun localized(context: Context): Context {
        val language = current(context)
        if (language != "ru" && language != "en") return context
        val configuration = Configuration(context.resources.configuration)
        configuration.setLocale(Locale.Builder().setLanguage(language).build())
        return context.createConfigurationContext(configuration)
    }
}

/** getString из ресурсов выбранного в приложении языка. */
fun Context.appString(id: Int, vararg args: Any?): String =
    AppLocale.localized(this).getString(id, *args)
