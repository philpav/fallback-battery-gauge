package io.github.philpav.fallbackbatterygauge

/** Cable state as reported by the module's script (protocol 2). */
enum class Cable { NONE, CHARGING, IDLE, LIMIT }

/** Why the script warns. */
enum class Reason { LOW, EMPTY, EMPTY_NOSHUTDOWN, NO_INPUT }

/** Short advice shown in the status title. */
enum class Verdict { NO_NEED, SOON, NOW }

/** Display model of one broadcast from the script. */
sealed interface Update {
    /** Regular reading; [pct] and [mv] are -1 when the reading failed. */
    data class Status(val pct: Int, val mv: Int, val cable: Cable) : Update {
        val failed: Boolean get() = pct !in 0..100 || mv <= 0
    }

    data class Warn(val reason: Reason, val pct: Int, val mv: Int) : Update

    data object Cancel : Update

    /** Module v5 sends ready-made (German) texts; they are shown unchanged. */
    data class Legacy(val warn: Boolean, val pct: Int, val title: String, val text: String) : Update
}

/** The notification disappears if the script stops sending (no frozen numbers). */
const val STATUS_TIMEOUT_MS: Long = 90L * 60 * 1000

/** Turns the broadcast extras into a display model; `null` for a missing or unknown [kind]. */
fun parseUpdate(kind: String?, pct: Int, mv: Int, cable: String?, reason: String?, title: String?, text: String?): Update? =
    when (kind) {
        "cancel" -> Update.Cancel
        "status", "warn" -> when {
            title != null -> Update.Legacy(kind == "warn", pct, title, text ?: "")
            kind == "status" -> Update.Status(pct, mv, parseCable(cable))
            else -> Update.Warn(parseReason(reason), pct, mv)
        }
        else -> null
    }

private fun parseCable(cable: String?): Cable = when (cable) {
    "charging" -> Cable.CHARGING
    "idle" -> Cable.IDLE
    "limit" -> Cable.LIMIT
    else -> Cable.NONE
}

private fun parseReason(reason: String?): Reason = when (reason) {
    "empty" -> Reason.EMPTY
    "empty_noshutdown" -> Reason.EMPTY_NOSHUTDOWN
    "no_input" -> Reason.NO_INPUT
    else -> Reason.LOW
}

fun verdict(pct: Int): Verdict = when {
    pct >= 40 -> Verdict.NO_NEED
    pct >= 20 -> Verdict.SOON
    else -> Verdict.NOW
}

/** The number in the status bar icon. Warnings keep the number: there is only one notification (fix 2026-11-30). */
fun iconText(update: Update): String = when (update) {
    is Update.Status -> if (update.failed) "?" else iconText(update.pct)
    is Update.Warn -> iconText(update.pct)
    is Update.Legacy -> iconText(update.pct)
    Update.Cancel -> ""
}

/** "?" when the estimate is unknown (-1) or invalid. */
fun iconText(pct: Int): String = if (pct in 0..100) pct.toString() else "?"

/** Text height as a fraction of the icon height: three characters ("100") need a smaller font. */
fun textScale(iconText: String): Float = if (iconText.length >= 3) 0.6f else 0.8f

/** Millivolts as "3,98 V" / "3.98 V"; the separator comes from the text language, not the phone locale. */
fun formatVolt(mv: Int, decimalSeparator: String): String {
    val c = (mv + 5) / 10
    return "${c / 100}$decimalSeparator${(c % 100).toString().padStart(2, '0')} V"
}
