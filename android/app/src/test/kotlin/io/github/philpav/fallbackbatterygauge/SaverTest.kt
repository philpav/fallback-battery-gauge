package io.github.philpav.fallbackbatterygauge

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** v9: what the script says about power saving, and what the switch and the tile make of it. */
class SaverTest {
    private fun state(stage: Stage, extreme: ExtremeSupport = ExtremeSupport.OK) = SaverState(stage, extreme)

    @Test fun parse_status() {
        assertEquals(state(Stage.OFF), parseSaverState("off", "ok"))
        assertEquals(state(Stage.ON), parseSaverState("on", "ok"))
        assertEquals(state(Stage.EXTREME), parseSaverState("extreme", "ok"))
        assertEquals(state(Stage.ON, ExtremeSupport.UNSUPPORTED), parseSaverState("on", "unsupported"))
        assertEquals(state(Stage.OFF, ExtremeSupport.APP_MISSING), parseSaverState("off", "app_missing"))
    }

    // Module v8 and older send neither extra: the settings ask for an update.
    @Test fun parse_oldModule() = assertEquals(state(Stage.OFF, ExtremeSupport.OLD_MODULE), parseSaverState(null, null))

    @Test fun parse_unknownValues() = assertEquals(state(Stage.OFF), parseSaverState("x", "y"))

    @Test fun stored_readsBack() {
        for (s in Stage.entries) for (e in ExtremeSupport.entries) assertEquals(state(s, e), storedSaverState(state(s, e).toStored()))
    }

    @Test fun stored_missingOrBroken_isUnknown() {
        assertNull(storedSaverState(null))
        assertNull(storedSaverState(""))
        assertNull(storedSaverState("OFF"))
        assertNull(storedSaverState("OFF X"))
    }

    private fun control(s: SaverState?, plugged: Boolean = false, answer: Answer = Answer.DONE) = extremeControl(s, plugged, answer)

    @Test fun control_offAndOn() {
        assertEquals(ModeControl(false, true, null), control(state(Stage.OFF)))
        assertEquals(ModeControl(false, true, null), control(state(Stage.ON)))
        assertEquals(ModeControl(true, true, null), control(state(Stage.EXTREME)))
    }

    // Before the first status nothing is known: trying is allowed, and "no answer" tells the rest.
    @Test fun control_unknownState() {
        assertEquals(ModeControl(false, true, null), control(null))
        assertEquals(ModeControl(false, true, ModeHint.NO_ANSWER), control(null, answer = Answer.MISSING))
    }

    // Android refuses its battery saver with a cable connected, but turning extreme mode off always works.
    @Test fun control_pluggedIn() {
        assertEquals(ModeControl(false, false, ModeHint.PLUGGED_IN), control(state(Stage.OFF), plugged = true))
        assertEquals(ModeControl(true, true, null), control(state(Stage.EXTREME), plugged = true))
    }

    @Test fun control_unavailable() {
        assertEquals(ModeControl(false, false, ModeHint.UNSUPPORTED), control(state(Stage.ON, ExtremeSupport.UNSUPPORTED)))
        assertEquals(ModeControl(false, false, ModeHint.OLD_MODULE), control(state(Stage.OFF, ExtremeSupport.OLD_MODULE)))
    }

    // A new request makes the script look at the list of essential apps again, so the control stays usable.
    @Test fun control_appMissing() =
        assertEquals(ModeControl(false, true, ModeHint.APP_MISSING), control(state(Stage.OFF, ExtremeSupport.APP_MISSING)))

    @Test fun control_waitingAndNoAnswer() {
        assertEquals(ModeControl(false, false, ModeHint.WAITING), control(state(Stage.OFF), answer = Answer.WAITING))
        assertEquals(ModeControl(true, false, ModeHint.WAITING), control(state(Stage.EXTREME), true, Answer.WAITING))
        assertEquals(ModeControl(false, true, ModeHint.NO_ANSWER), control(state(Stage.OFF), answer = Answer.MISSING))
        assertEquals(ModeControl(true, true, ModeHint.NO_ANSWER), control(state(Stage.EXTREME), true, Answer.MISSING))
    }

    // v10: "Battery Saver now" shows the stage in effect, whoever wanted it: this switch, the automatic or extreme mode.
    private fun saver(s: SaverState?, plugged: Boolean = false, answer: Answer = Answer.DONE) = saverControl(s, plugged, answer)

    @Test fun saver_offAndOn() {
        assertEquals(ModeControl(false, true, null), saver(state(Stage.OFF)))
        assertEquals(ModeControl(true, true, null), saver(state(Stage.ON)))
    }

    // Extreme mode includes battery saver. Turning off only this part would do nothing, so the switch says why it is locked.
    @Test fun saver_inExtreme() {
        assertEquals(ModeControl(true, false, ModeHint.IN_EXTREME), saver(state(Stage.EXTREME)))
        assertEquals(ModeControl(true, false, ModeHint.IN_EXTREME), saver(state(Stage.EXTREME), plugged = true))
    }

    @Test fun saver_pluggedIn() {
        assertEquals(ModeControl(false, false, ModeHint.PLUGGED_IN), saver(state(Stage.OFF), plugged = true))
        assertEquals(ModeControl(true, true, null), saver(state(Stage.ON), plugged = true))
    }

    // Battery saver needs nothing from Google: it works where extreme mode does not.
    @Test fun saver_withoutExtreme() {
        for (e in listOf(ExtremeSupport.UNSUPPORTED, ExtremeSupport.APP_MISSING)) {
            assertEquals(ModeControl(false, true, null), saver(state(Stage.OFF, e)))
            assertEquals(ModeControl(true, true, null), saver(state(Stage.ON, e)))
        }
    }

    @Test fun saver_oldModule() =
        assertEquals(ModeControl(false, false, ModeHint.OLD_MODULE), saver(state(Stage.OFF, ExtremeSupport.OLD_MODULE)))

    @Test fun saver_unknownState() {
        assertEquals(ModeControl(false, true, null), saver(null))
        assertEquals(ModeControl(false, true, ModeHint.NO_ANSWER), saver(null, answer = Answer.MISSING))
    }

    @Test fun saver_waitingAndNoAnswer() {
        assertEquals(ModeControl(false, false, ModeHint.WAITING), saver(state(Stage.OFF), answer = Answer.WAITING))
        assertEquals(ModeControl(true, false, ModeHint.WAITING), saver(state(Stage.ON), true, Answer.WAITING))
        assertEquals(ModeControl(false, true, ModeHint.NO_ANSWER), saver(state(Stage.OFF), answer = Answer.MISSING))
        assertEquals(ModeControl(true, true, ModeHint.NO_ANSWER), saver(state(Stage.ON), true, Answer.MISSING))
    }

    // While the script works on the other switch, this one is locked, but it goes on saying what it said.
    @Test fun control_busyWithTheOther() {
        assertEquals(ModeControl(false, false, null), control(state(Stage.ON), answer = Answer.BUSY))
        assertEquals(ModeControl(false, false, ModeHint.PLUGGED_IN), control(state(Stage.ON), true, Answer.BUSY))
        assertEquals(ModeControl(true, false, null), saver(state(Stage.ON), answer = Answer.BUSY))
        assertEquals(ModeControl(true, false, ModeHint.IN_EXTREME), saver(state(Stage.EXTREME), true, Answer.BUSY))
    }

    // The switch is at the top of the screen, the longer text about Google's list far below: without a hint it would just jump back.
    @Test fun switchHint_appMissing() =
        assertEquals(R.string.hint_app_missing, control(state(Stage.OFF, ExtremeSupport.APP_MISSING)).switchHint())

    @Test fun switchHint_others() {
        assertEquals(R.string.hint_plugged_in, control(state(Stage.OFF), true).switchHint())
        assertEquals(R.string.hint_in_extreme, saver(state(Stage.EXTREME)).switchHint())
        assertNull(control(state(Stage.ON)).switchHint())
        // An old module has its line right above the switches, and without Google's app the switch is hidden.
        assertNull(control(state(Stage.OFF, ExtremeSupport.OLD_MODULE)).switchHint())
        assertNull(control(state(Stage.OFF, ExtremeSupport.UNSUPPORTED)).switchHint())
    }

    @Test fun answerFor_onlyTheSwitchThatAsked() {
        for (a in listOf(Answer.WAITING, Answer.MISSING, Answer.DONE)) assertEquals(a, answerFor(Mode.SAVER, a, Mode.SAVER))
        assertEquals(Answer.BUSY, answerFor(Mode.SAVER, Answer.WAITING, Mode.EXTREME))
        assertEquals(Answer.BUSY, answerFor(Mode.EXTREME, Answer.WAITING, Mode.SAVER))
        assertEquals(Answer.DONE, answerFor(Mode.SAVER, Answer.MISSING, Mode.EXTREME))
        assertEquals(Answer.DONE, answerFor(null, Answer.DONE, Mode.EXTREME))
    }

    // Measured on the phone: 3.6 to 4.8 s until extreme mode is confirmed.
    @Test fun answerTimeoutIs10Seconds() = assertEquals(10_000L, ANSWER_TIMEOUT_MS)

    // "cancel": the display has ended, and with it every stage. What the device supports stays known.
    @Test fun ended_isOffAndKeepsSupport() {
        assertEquals(state(Stage.OFF), state(Stage.EXTREME).ended())
        assertEquals(state(Stage.OFF, ExtremeSupport.UNSUPPORTED), state(Stage.ON, ExtremeSupport.UNSUPPORTED).ended())
    }
}
