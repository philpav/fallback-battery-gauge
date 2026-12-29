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

/** Has the script answered the last request by hand? BUSY: it is still working on the request for the other mode. */
enum class Answer { DONE, WAITING, BUSY, MISSING }

/** The answer to the last request, for the switch of [mode]; [asked] is the mode that request was about. */
fun answerFor(asked: Mode?, answer: Answer, mode: Mode): Answer = when {
    mode == asked -> answer
    answer == Answer.WAITING -> Answer.BUSY
    else -> Answer.DONE
}

/** What to say next to the switch, or as the second line of the tile. */
enum class ModeHint { OLD_MODULE, UNSUPPORTED, PLUGGED_IN, APP_MISSING, IN_EXTREME, WAITING, NO_ANSWER }

fun ModeHint.text(): Int = when (this) {
    ModeHint.OLD_MODULE -> R.string.hint_old_module
    ModeHint.UNSUPPORTED -> R.string.hint_unsupported
    ModeHint.PLUGGED_IN -> R.string.hint_plugged_in
    ModeHint.APP_MISSING -> R.string.hint_app_missing
    ModeHint.IN_EXTREME -> R.string.hint_in_extreme
    ModeHint.WAITING -> R.string.hint_waiting
    ModeHint.NO_ANSWER -> R.string.hint_no_answer
}

/** How the switches for "now" and the tile look. [on] is what the script reported, never what was asked for. */
data class ModeControl(val on: Boolean, val enabled: Boolean, val hint: ModeHint?) {
    /** The line below a switch on the settings screen. An old module has a line of its own right above the switches, and a device
     *  without Google's app shows no switch for extreme mode. */
    fun switchHint(): Int? = when (hint) {
        null, ModeHint.OLD_MODULE, ModeHint.UNSUPPORTED -> null
        else -> hint.text()
    }
}

/**
 * With a cable connected Android refuses its battery saver, so extreme mode cannot be turned on there, but it can
 * still be turned off. [state] is `null` until the first status arrives; trying is allowed then.
 */
fun extremeControl(state: SaverState?, plugged: Boolean, answer: Answer): ModeControl {
    val on = state?.stage == Stage.EXTREME
    return when {
        answer == Answer.BUSY -> extremeControl(state, plugged, Answer.DONE).copy(enabled = false)
        answer == Answer.WAITING -> ModeControl(on, false, ModeHint.WAITING)
        state?.extreme == ExtremeSupport.OLD_MODULE -> ModeControl(false, false, ModeHint.OLD_MODULE)
        state?.extreme == ExtremeSupport.UNSUPPORTED -> ModeControl(false, false, ModeHint.UNSUPPORTED)
        !on && plugged -> ModeControl(false, false, ModeHint.PLUGGED_IN)
        answer == Answer.MISSING -> ModeControl(on, true, ModeHint.NO_ANSWER)
        !on && state?.extreme == ExtremeSupport.APP_MISSING -> ModeControl(false, true, ModeHint.APP_MISSING)
        else -> ModeControl(on, true, null)
    }
}

/**
 * "Battery Saver now" (v10) shows whether this stage is in effect, whoever wanted it. Extreme mode includes it, so the switch is
 * on but locked then. Android's own battery saver alone does not count: the processor is not slowed down.
 */
fun saverControl(state: SaverState?, plugged: Boolean, answer: Answer): ModeControl {
    val on = state != null && state.stage != Stage.OFF
    return when {
        answer == Answer.BUSY -> saverControl(state, plugged, Answer.DONE).copy(enabled = false)
        answer == Answer.WAITING -> ModeControl(on, false, ModeHint.WAITING)
        state?.extreme == ExtremeSupport.OLD_MODULE -> ModeControl(false, false, ModeHint.OLD_MODULE)
        state?.stage == Stage.EXTREME -> ModeControl(true, false, ModeHint.IN_EXTREME)
        !on && plugged -> ModeControl(false, false, ModeHint.PLUGGED_IN)
        answer == Answer.MISSING -> ModeControl(on, true, ModeHint.NO_ANSWER)
        else -> ModeControl(on, true, null)
    }
}

/**
 * On the phone the script answers after about four seconds; two calls to Google's app take most of that, and longer when it
 * has to be started first. An answer after this limit still counts.
 */
const val ANSWER_TIMEOUT_MS: Long = 10_000

/** Sends requests by hand to the script and watches for its answer, for the settings screen and for the tile. */
class ModeRequest(private val context: Context, private val onChange: () -> Unit) {
    private var asked: Mode? = null
    private var answer = Answer.DONE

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

    fun answerTo(mode: Mode): Answer = answerFor(asked, answer, mode)

    fun send(mode: Mode, on: Boolean) {
        SettingsStore.update(context) { it.withRequest(mode, on, System.currentTimeMillis() / 1000) }
        asked = mode
        answer = Answer.WAITING
        handler.removeCallbacks(timeout)
        handler.postDelayed(timeout, ANSWER_TIMEOUT_MS)
        onChange()
    }
}

/** From ACTION_BATTERY_CHANGED. Asked from Android itself: the script's last status can be a minute old. */
fun Intent?.isPlugged(): Boolean = (this?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0
