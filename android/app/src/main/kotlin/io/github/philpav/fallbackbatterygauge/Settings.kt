package io.github.philpav.fallbackbatterygauge

import android.content.Context
import java.io.File
import java.util.Locale

/**
 * What the user set on the settings screen. The module's script reads the same file every minute, and since v9
 * as soon as it is written (settings_get in akku_lib.sh). It treats anything invalid as the default.
 */
data class Settings(
    val chargeLimitEnabled: Boolean = false,
    val chargeLimitMv: Int = 4300,
    val shutdownEnabled: Boolean = true,
    val shutdownMv: Int = 3400,
    // v9: power saving below a level, and Google's extreme battery saver below another one or by hand
    val saverEnabled: Boolean = false,
    val saverPct: Int = 20,
    val extremeEnabled: Boolean = false,
    val extremePct: Int = 10,
    val extremeRequest: Boolean = false,
    val extremeRequestId: Long = 0,
    // v10: battery saver by hand, too
    val saverRequest: Boolean = false,
    val saverRequestId: Long = 0,
    // v11: gentle charging at fast chargers. On unless turned off: that is the state that protects the battery
    val gentleEnabled: Boolean = true,
)

/** The two modes that can be turned on and off by hand. */
enum class Mode { SAVER, EXTREME }

/**
 * "Battery Saver now" and "Extreme mode now" from the switches or the tile. The number is the time in Unix seconds: the
 * script acts once per number and ignores requests older than two minutes, so neither a reboot nor a reinstall repeats
 * an old one.
 */
fun Settings.withRequest(mode: Mode, on: Boolean, nowSeconds: Long): Settings = when (mode) {
    Mode.SAVER -> copy(saverRequest = on, saverRequestId = maxOf(nowSeconds, saverRequestId + 1))
    Mode.EXTREME -> copy(extremeRequest = on, extremeRequestId = maxOf(nowSeconds, extremeRequestId + 1))
}

/** Charge limit choices: millivolts to the approximate charge level of the module's voltage table. */
val CHARGE_LIMIT_OPTIONS: List<Pair<Int, Int>> = listOf(4180 to 80, 4240 to 85, 4300 to 90, 4385 to 95)

/** Shutdown voltage choices in millivolts. */
val SHUTDOWN_OPTIONS_MV: List<Int> = listOf(3300, 3350, 3400, 3450, 3500)

/** Levels at which power saving can start. The estimate is rounded to 5 %, finer steps would be false precision. */
val SAVER_OPTIONS_PCT: List<Int> = (5..50 step 5).toList()

fun Settings.toConf(): String =
    "charge_limit_enabled=${if (chargeLimitEnabled) 1 else 0}\n" +
        "charge_limit_mv=$chargeLimitMv\n" +
        "shutdown_enabled=${if (shutdownEnabled) 1 else 0}\n" +
        "shutdown_mv=$shutdownMv\n" +
        "saver_enabled=${if (saverEnabled) 1 else 0}\n" +
        "saver_pct=$saverPct\n" +
        "extreme_enabled=${if (extremeEnabled) 1 else 0}\n" +
        "extreme_pct=$extremePct\n" +
        "extreme_request=${if (extremeRequest) 1 else 0}\n" +
        "extreme_request_id=$extremeRequestId\n" +
        "saver_request=${if (saverRequest) 1 else 0}\n" +
        "saver_request_id=$saverRequestId\n" +
        "gentle_enabled=${if (gentleEnabled) 1 else 0}\n"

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
    fun number(key: String, def: Long) = m[key]?.toLongOrNull()?.takeIf { it in 0..Int.MAX_VALUE.toLong() } ?: def
    return Settings(
        chargeLimitEnabled = flag("charge_limit_enabled", d.chargeLimitEnabled),
        chargeLimitMv = option("charge_limit_mv", CHARGE_LIMIT_OPTIONS.map { it.first }, d.chargeLimitMv),
        shutdownEnabled = flag("shutdown_enabled", d.shutdownEnabled),
        shutdownMv = option("shutdown_mv", SHUTDOWN_OPTIONS_MV, d.shutdownMv),
        saverEnabled = flag("saver_enabled", d.saverEnabled),
        saverPct = option("saver_pct", SAVER_OPTIONS_PCT, d.saverPct),
        extremeEnabled = flag("extreme_enabled", d.extremeEnabled),
        extremePct = option("extreme_pct", SAVER_OPTIONS_PCT, d.extremePct),
        extremeRequest = flag("extreme_request", d.extremeRequest),
        extremeRequestId = number("extreme_request_id", d.extremeRequestId),
        saverRequest = flag("saver_request", d.saverRequest),
        saverRequestId = number("saver_request_id", d.saverRequestId),
        gentleEnabled = flag("gentle_enabled", d.gentleEnabled),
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

    /**
     * Read, change, write. The settings screen and the quick settings tile both change this file, and neither may
     * bring back an old value of the other. Returns what is stored now.
     */
    @Synchronized
    fun update(ctx: Context, change: (Settings) -> Settings): Settings {
        val old = read(ctx)
        val new = change(old)
        if (new != old) write(ctx, new)
        return new
    }

    /** Atomic: the script never sees a half-written file. Writing also wakes the script (v9). */
    @Synchronized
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
