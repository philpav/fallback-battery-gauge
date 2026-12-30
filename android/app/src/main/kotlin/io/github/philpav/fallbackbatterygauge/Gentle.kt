package io.github.philpav.fallbackbatterygauge

import android.content.Context
import java.io.File
import android.provider.Settings as SystemSettings

/**
 * What the helper for gentle charging at fast chargers reports (v11). The helper is not part of the module, because it fits one
 * kernel and one charger firmware only. The codes are these names in lower case; STOPPED comes from the module, when the helper
 * does not run.
 */
enum class GentleState { START, ON, OFF, ENDING, ROM, CRASH, SILENT, ALARM, STOPPED }

/** `null` for a missing or unknown code: this device has no helper, or the module is older than v11. */
fun parseGentleState(code: String?): GentleState? = GentleState.entries.find { it.name.lowercase() == code }

/** A report, and the number of the phone's start it belongs to. */
data class GentleReport(val state: GentleState, val boot: Int)

/**
 * What still counts after start number [now]. The charger firmware forgets gentle charging with every restart. When nothing has
 * reported since, for example because a new ROM has no root, the app must not go on saying "active".
 */
fun GentleReport.stateIn(now: Int): GentleState? = state.takeIf { boot == now }

fun GentleReport.toStored(): String = "${state.name.lowercase()} $boot"

fun storedGentleReport(text: String?): GentleReport? {
    val parts = text.orEmpty().trim().split(' ')
    if (parts.size != 2) return null
    val state = parseGentleState(parts[0]) ?: return null
    val boot = parts[1].toIntOrNull() ?: return null
    return GentleReport(state, boot)
}

/** The last report on gentle charging. Next to settings.conf in device-protected storage, not read by the script. */
object GentleStateStore {
    private fun file(ctx: Context) = File(ctx.createDeviceProtectedStorageContext().filesDir, "gentle.state")

    fun bootCount(ctx: Context): Int = SystemSettings.Global.getInt(ctx.contentResolver, SystemSettings.Global.BOOT_COUNT, 0)

    fun read(ctx: Context): GentleReport? = storedGentleReport(runCatching { file(ctx).readText() }.getOrNull())

    /** `null` removes the file, and the settings hide the section. Writes only on a change: this runs every minute. */
    fun write(ctx: Context, state: GentleState?) {
        val f = file(ctx)
        if (state == null) {
            f.delete()
            return
        }
        val report = GentleReport(state, bootCount(ctx))
        if (read(ctx) == report) return
        f.parentFile?.mkdirs()
        f.writeText(report.toStored())
    }
}

/** The line below the switch. [problem]: a fast charger should not be used now, the line is red. */
enum class GentleLine(val problem: Boolean) {
    ACTIVE(false),
    OFF(true),
    ENDING(false),
    CHECKING(false),
    WAITING(false),
    ROM(true),
    CRASH(true),
    SILENT(true),
    ALARM(true),
    STOPPED(true),
    NO_ANSWER(true),
}

fun GentleLine.text(): Int = when (this) {
    GentleLine.ACTIVE -> R.string.gentle_active
    GentleLine.OFF -> R.string.gentle_off
    GentleLine.ENDING -> R.string.gentle_ending
    GentleLine.CHECKING -> R.string.gentle_checking
    GentleLine.WAITING -> R.string.hint_waiting
    GentleLine.ROM -> R.string.gentle_rom
    GentleLine.CRASH -> R.string.gentle_crash
    GentleLine.SILENT -> R.string.gentle_silent
    GentleLine.ALARM -> R.string.gentle_alarm
    GentleLine.STOPPED -> R.string.gentle_stopped
    GentleLine.NO_ANSWER -> R.string.hint_no_answer
}

/**
 * The switch shows what the user [wanted], this line what really applies. As long as the two do not match, or nothing has been
 * reported since the phone started ([state] is `null`), an answer is missing; [late]: it should be here by now. An alarm lasts until
 * the charger is unplugged, whatever the switch says, and a helper that does not run answers neither wish.
 */
fun gentleLine(wanted: Boolean, state: GentleState?, late: Boolean): GentleLine {
    val missing = if (late) GentleLine.NO_ANSWER else GentleLine.WAITING
    return when (state) {
        null -> missing
        GentleState.ALARM -> GentleLine.ALARM
        GentleState.STOPPED -> GentleLine.STOPPED
        GentleState.OFF -> if (wanted) missing else GentleLine.OFF
        GentleState.ENDING -> if (wanted) missing else GentleLine.ENDING
        GentleState.START -> if (wanted) GentleLine.CHECKING else missing
        GentleState.ON -> if (wanted) GentleLine.ACTIVE else missing
        GentleState.ROM -> if (wanted) GentleLine.ROM else missing
        GentleState.CRASH -> if (wanted) GentleLine.CRASH else missing
        GentleState.SILENT -> if (wanted) GentleLine.SILENT else missing
    }
}
