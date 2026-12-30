package io.github.philpav.fallbackbatterygauge

/** Cable state as reported by the module's script (protocol 2). */
enum class Cable { NONE, CHARGING, IDLE, LIMIT }

/** Why the script warns. EMPTY_WEAK (v9): the battery runs empty although a cable is connected. */
enum class Reason { LOW, EMPTY, EMPTY_WEAK, EMPTY_NOSHUTDOWN, NO_INPUT }

/** What the script points out without the battery being low (v8). */
enum class NoticeReason { LIMIT_UNSUPPORTED, LIMIT_FAILED, EXTREME_APP_MISSING }

/** Whether the charge limit can work on this device; the script says so in every status (v8). */
enum class LimitState { OK, UNSUPPORTED, FAILED }

/**
 * What the script says about a fast charger (v11). GENTLE: gentle charging is active there. TROUBLE: the battery voltage jumped
 * or no current arrives. ALARM: the helper for gentle charging wants it unplugged.
 */
enum class Charger { NORMAL, GENTLE, TROUBLE, ALARM }

/** Short advice shown in the status title. */
enum class Verdict { NO_NEED, SOON, NOW }

/** Display model of one broadcast from the script. */
sealed interface Update {
    /** Regular reading; [pct] and [mv] are -1 when the reading failed. */
    data class Status(
        val pct: Int,
        val mv: Int,
        val cable: Cable,
        val stage: Stage = Stage.OFF,
        val charger: Charger = Charger.NORMAL,
    ) : Update {
        val failed: Boolean get() = pct !in 0..100 || mv <= 0
    }

    /** [gentleOff]: this device has gentle charging, but the user turned it off (v11). */
    data class Warn(
        val reason: Reason,
        val pct: Int,
        val mv: Int,
        val charger: Charger = Charger.NORMAL,
        val gentleOff: Boolean = false,
    ) : Update

    /** A hint that alerts like a warning, for example that the charge limit cannot work here (v8). */
    data class Notice(val reason: NoticeReason, val pct: Int, val mv: Int) : Update

    data object Cancel : Update

    /** Module v5 sends ready-made (German) texts; they are shown unchanged. */
    data class Legacy(val warn: Boolean, val pct: Int, val title: String, val text: String) : Update
}

/** The notification disappears if the script stops sending (no frozen numbers). */
const val STATUS_TIMEOUT_MS: Long = 90L * 60 * 1000

/** Turns the broadcast extras into a display model; `null` for a missing or unknown [kind]. */
fun parseUpdate(
    kind: String?,
    pct: Int,
    mv: Int,
    cable: String?,
    reason: String?,
    title: String?,
    text: String?,
    saver: String? = null,
    charger: String? = null,
    gentle: String? = null,
): Update? =
    when (kind) {
        "cancel" -> Update.Cancel
        "status", "warn" -> when {
            title != null -> Update.Legacy(kind == "warn", pct, title, text ?: "")
            kind == "status" -> Update.Status(pct, mv, parseCable(cable), parseStage(saver), parseCharger(charger))
            else -> Update.Warn(parseReason(reason), pct, mv, parseCharger(charger), parseGentleState(gentle) == GentleState.OFF)
        }
        // v8. An unknown reason is ignored: a wrong hint would be worse than none.
        "notice" -> parseNoticeReason(reason)?.let { Update.Notice(it, pct, mv) }
        else -> null
    }

private fun parseCable(cable: String?): Cable = when (cable) {
    "charging" -> Cable.CHARGING
    "idle" -> Cable.IDLE
    "limit" -> Cable.LIMIT
    else -> Cable.NONE
}

private fun parseCharger(charger: String?): Charger = when (charger) {
    "gentle" -> Charger.GENTLE
    "trouble" -> Charger.TROUBLE
    "alarm" -> Charger.ALARM
    else -> Charger.NORMAL
}

private fun parseReason(reason: String?): Reason = when (reason) {
    "empty" -> Reason.EMPTY
    "empty_weak" -> Reason.EMPTY_WEAK
    "empty_noshutdown" -> Reason.EMPTY_NOSHUTDOWN
    "no_input" -> Reason.NO_INPUT
    else -> Reason.LOW
}

private fun parseNoticeReason(reason: String?): NoticeReason? = when (reason) {
    "limit_unsupported" -> NoticeReason.LIMIT_UNSUPPORTED
    "limit_failed" -> NoticeReason.LIMIT_FAILED
    "extreme_app_missing" -> NoticeReason.EXTREME_APP_MISSING
    else -> null
}

/** `null` for a missing or unknown value: module v7 and older do not send it. */
fun parseLimitState(limit: String?): LimitState? = when (limit) {
    "ok" -> LimitState.OK
    "unsupported" -> LimitState.UNSUPPORTED
    "failed" -> LimitState.FAILED
    else -> null
}

/** The part of the status text about cable and charger. */
fun Update.Status.cableText(): Int = when (charger) {
    Charger.TROUBLE -> R.string.charger_trouble
    Charger.ALARM -> R.string.charger_alarm
    Charger.NORMAL, Charger.GENTLE -> when (cable) {
        Cable.NONE -> R.string.cable_none
        Cable.CHARGING -> if (charger == Charger.GENTLE) R.string.charger_gentle else R.string.cable_charging
        Cable.IDLE -> R.string.cable_idle
        Cable.LIMIT -> R.string.cable_limit
    }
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
    is Update.Notice -> iconText(update.pct)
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
