package io.github.philpav.fallbackbatterygauge

/** What the module's script asks the app to do. */
enum class Kind { STATUS, WARN, CANCEL }

/** Display model of one broadcast from the script. */
data class Update(val kind: Kind, val iconText: String, val title: String, val text: String)

/** The status notification disappears if the script stops sending (no frozen numbers). */
const val STATUS_TIMEOUT_MS: Long = 90L * 60 * 1000

/** A warning disappears unless the script repeats it (every 10 minutes below 10 %). */
const val WARN_TIMEOUT_MS: Long = 15L * 60 * 1000

/** Warnings show "!" instead of a number, so no stale number stays next to the live estimate. */
private const val WARN_ICON = "!"

private const val DEFAULT_TITLE = "Akkuanzeige"

/** Turns the broadcast extras into a display model; `null` for a missing or unknown [kind]. */
fun parseUpdate(kind: String?, pct: Int, title: String?, text: String?): Update? {
    val k = when (kind) {
        "status" -> Kind.STATUS
        "warn" -> Kind.WARN
        "cancel" -> Kind.CANCEL
        else -> return null
    }
    val icon = if (k == Kind.WARN) WARN_ICON else iconText(pct)
    return Update(k, icon, title ?: DEFAULT_TITLE, text ?: "")
}

/** The number shown in the status bar icon; "?" when the estimate is unknown (-1) or invalid. */
fun iconText(pct: Int): String = if (pct in 0..100) pct.toString() else "?"

/** Text height as a fraction of the icon height: three characters ("100") need a smaller font. */
fun textScale(iconText: String): Float = if (iconText.length >= 3) 0.6f else 0.8f
