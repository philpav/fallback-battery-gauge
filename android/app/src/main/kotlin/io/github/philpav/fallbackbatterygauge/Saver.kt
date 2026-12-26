package io.github.philpav.fallbackbatterygauge

import android.content.Context
import android.content.Intent
import android.os.BatteryManager
import android.os.Handler
import android.os.Looper
import java.io.File

/** The power saving stage that is really in effect, as reported by the module's script (v9). */
enum class Stage { OFF, ON, EXTREME }

/**
 * Whether Google's extreme battery saver can be used here (v9). APP_MISSING: it would pause this app, too, because
 * the app is not one of the user's essential apps. OLD_MODULE: the module (v8 and older) knows no power saving.
 */
enum class ExtremeSupport { OK, UNSUPPORTED, APP_MISSING, OLD_MODULE }

data class SaverState(val stage: Stage, val extreme: ExtremeSupport)

fun parseStage(saver: String?): Stage = when (saver) {
    "on" -> Stage.ON
    "extreme" -> Stage.EXTREME
    else -> Stage.OFF
}

/** From the extras of a status. An unknown [extreme] counts as available: the script has the last word anyway. */
fun parseSaverState(saver: String?, extreme: String?): SaverState = SaverState(
    parseStage(saver),
    when {
        saver == null -> ExtremeSupport.OLD_MODULE
        extreme == "unsupported" -> ExtremeSupport.UNSUPPORTED
        extreme == "app_missing" -> ExtremeSupport.APP_MISSING
        else -> ExtremeSupport.OK
    },
)

/** The display has ended, and with it every stage. What this device supports stays known. */
fun SaverState.ended(): SaverState = copy(stage = Stage.OFF)

fun SaverState.toStored(): String = "${stage.name} ${extreme.name}"

fun storedSaverState(text: String?): SaverState? {
    val parts = text.orEmpty().trim().split(' ')
    if (parts.size != 2) return null
    val stage = Stage.entries.find { it.name == parts[0] } ?: return null
    val extreme = ExtremeSupport.entries.find { it.name == parts[1] } ?: return null
    return SaverState(stage, extreme)
}

/** The last status about power saving; `null` until the script has sent one. Next to settings.conf, not read by the script. */
object SaverStateStore {
    private fun file(ctx: Context) = File(ctx.createDeviceProtectedStorageContext().filesDir, "saver.state")

    fun read(ctx: Context): SaverState? = storedSaverState(runCatching { file(ctx).readText() }.getOrNull())

    /** Writes only on a change: this runs every minute. */
    fun write(ctx: Context, state: SaverState) {
        if (read(ctx) == state) return
        val f = file(ctx)
        f.parentFile?.mkdirs()
        f.writeText(state.toStored())
    }
}

/** Tells the open settings screen and the tile that a status has arrived. Same process, main thread only. */
object StatusListeners {
    private val listeners = mutableSetOf<() -> Unit>()

    fun add(listener: () -> Unit) {
        listeners += listener
    }

    fun remove(listener: () -> Unit) {
        listeners -= listener
    }

    fun fire() = listeners.toList().forEach { it() }
}

/** Has the script answered the last request by hand? */
enum class Answer { DONE, WAITING, MISSING }

/** What to say next to the switch, or as the second line of the tile. */
enum class ExtremeHint { OLD_MODULE, UNSUPPORTED, PLUGGED_IN, APP_MISSING, WAITING, NO_ANSWER }

/** How the switch "Extreme mode now" and the tile look. [on] is what the script reported, never what was asked for. */
data class ExtremeControl(val on: Boolean, val enabled: Boolean, val hint: ExtremeHint?)

/**
 * With a cable connected Android refuses its battery saver, so extreme mode cannot be turned on there, but it can
 * still be turned off. [state] is `null` until the first status arrives; trying is allowed then.
 */
fun extremeControl(state: SaverState?, plugged: Boolean, answer: Answer): ExtremeControl {
    val on = state?.stage == Stage.EXTREME
    return when {
        answer == Answer.WAITING -> ExtremeControl(on, false, ExtremeHint.WAITING)
        state?.extreme == ExtremeSupport.OLD_MODULE -> ExtremeControl(false, false, ExtremeHint.OLD_MODULE)
        state?.extreme == ExtremeSupport.UNSUPPORTED -> ExtremeControl(false, false, ExtremeHint.UNSUPPORTED)
        !on && plugged -> ExtremeControl(false, false, ExtremeHint.PLUGGED_IN)
        answer == Answer.MISSING -> ExtremeControl(on, true, ExtremeHint.NO_ANSWER)
        !on && state?.extreme == ExtremeSupport.APP_MISSING -> ExtremeControl(false, true, ExtremeHint.APP_MISSING)
        else -> ExtremeControl(on, true, null)
    }
}

/**
 * On the phone the script answers after about four seconds; two calls to Google's app take most of that, and longer when it
 * has to be started first. An answer after this limit still counts.
 */
const val ANSWER_TIMEOUT_MS: Long = 10_000

/** Sends requests by hand to the script and watches for its answer, for the settings screen and for the tile. */
class ExtremeRequest(private val context: Context, private val onChange: () -> Unit) {
    var answer: Answer = Answer.DONE
        private set

    private val handler = Handler(Looper.getMainLooper())
    private val timeout = Runnable {
        answer = Answer.MISSING
        onChange()
    }
    private val statusArrived: () -> Unit = {
        handler.removeCallbacks(timeout)
        answer = Answer.DONE
        onChange()
    }

    fun start() = StatusListeners.add(statusArrived)

    fun stop() {
        StatusListeners.remove(statusArrived)
        handler.removeCallbacks(timeout)
        answer = Answer.DONE
    }

    fun send(on: Boolean) {
        SettingsStore.update(context) { it.withExtremeRequest(on, System.currentTimeMillis() / 1000) }
        answer = Answer.WAITING
        handler.removeCallbacks(timeout)
        handler.postDelayed(timeout, ANSWER_TIMEOUT_MS)
        onChange()
    }
}

/** From ACTION_BATTERY_CHANGED. Asked from Android itself: the script's last status can be a minute old. */
fun Intent?.isPlugged(): Boolean = (this?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0
