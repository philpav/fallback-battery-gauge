package io.github.philpav.fallbackbatterygauge

import android.content.Context
import java.io.File
import java.util.Locale

/**
 * What the user set on the settings screen. The module's script reads the same file every minute
 * (settings_get in akku_lib.sh) and treats anything invalid as the default.
 */
data class Settings(
    val chargeLimitEnabled: Boolean = false,
    val chargeLimitMv: Int = 4300,
    val shutdownEnabled: Boolean = true,
    val shutdownMv: Int = 3400,
)

/** Charge limit choices: millivolts to the approximate charge level of the module's voltage table. */
val CHARGE_LIMIT_OPTIONS: List<Pair<Int, Int>> = listOf(4180 to 80, 4240 to 85, 4300 to 90, 4385 to 95)

/** Shutdown voltage choices in millivolts. */
val SHUTDOWN_OPTIONS_MV: List<Int> = listOf(3300, 3350, 3400, 3450, 3500)

fun Settings.toConf(): String =
    "charge_limit_enabled=${if (chargeLimitEnabled) 1 else 0}\n" +
        "charge_limit_mv=$chargeLimitMv\n" +
        "shutdown_enabled=${if (shutdownEnabled) 1 else 0}\n" +
        "shutdown_mv=$shutdownMv\n"

/** Missing, invalid or unoffered values fall back to the default, field by field. */
fun parseSettings(text: String?): Settings {
    val d = Settings()
    val m = text.orEmpty().lineSequence()
        .mapNotNull { line -> line.split('=', limit = 2).takeIf { it.size == 2 }?.let { it[0].trim() to it[1].trim() } }
        .toMap()
    fun flag(key: String, def: Boolean) = when (m[key]) {
        "1" -> true
        "0" -> false
        else -> def
    }
    fun option(key: String, options: List<Int>, def: Int) = m[key]?.toIntOrNull()?.takeIf { it in options } ?: def
    return Settings(
        chargeLimitEnabled = flag("charge_limit_enabled", d.chargeLimitEnabled),
        chargeLimitMv = option("charge_limit_mv", CHARGE_LIMIT_OPTIONS.map { it.first }, d.chargeLimitMv),
        shutdownEnabled = flag("shutdown_enabled", d.shutdownEnabled),
        shutdownMv = option("shutdown_mv", SHUTDOWN_OPTIONS_MV, d.shutdownMv),
    )
}

/** First app-specific locale, or `null` (phone language) when there is none or it cannot be read. */
fun appLocaleOrNull(read: () -> List<Locale>): Locale? = try {
    read().firstOrNull()
} catch (e: Exception) {
    null
}

/**
 * The file lives in device-protected storage, so the script can read it before the first unlock:
 * /data/user_de/0/io.github.philpav.fallbackbatterygauge/files/settings.conf
 */
object SettingsStore {
    private fun file(ctx: Context) = File(ctx.createDeviceProtectedStorageContext().filesDir, "settings.conf")

    fun read(ctx: Context): Settings = parseSettings(runCatching { file(ctx).readText() }.getOrNull())

    /** Atomic: the script never sees a half-written file. */
    fun write(ctx: Context, settings: Settings) {
        val f = file(ctx)
        f.parentFile?.mkdirs()
        val tmp = File(f.parentFile, "settings.conf.tmp")
        tmp.writeText(settings.toConf())
        if (!tmp.renameTo(f)) {
            f.writeText(settings.toConf())
            tmp.delete()
        }
    }
}

/**
 * The script's last word on whether the charge limit can work on this device (v8). The file lives
 * next to settings.conf in device-protected storage; the script does not read it.
 */
object LimitStateStore {
    private fun file(ctx: Context) = File(ctx.createDeviceProtectedStorageContext().filesDir, "limit.state")

    fun read(ctx: Context): LimitState? = parseLimitState(runCatching { file(ctx).readText().trim() }.getOrNull())

    /** `null` (module v7 and older do not say) removes the file. Writes only on a change: this runs every minute. */
    fun write(ctx: Context, state: LimitState?) {
        val f = file(ctx)
        if (state == null) {
            f.delete()
            return
        }
        if (read(ctx) == state) return
        f.parentFile?.mkdirs()
        f.writeText(state.name.lowercase())
    }
}
