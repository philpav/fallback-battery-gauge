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
        assertEquals(ExtremeControl(false, true, null), control(state(Stage.OFF)))
        assertEquals(ExtremeControl(false, true, null), control(state(Stage.ON)))
        assertEquals(ExtremeControl(true, true, null), control(state(Stage.EXTREME)))
    }

    // Before the first status nothing is known: trying is allowed, and "no answer" tells the rest.
    @Test fun control_unknownState() {
        assertEquals(ExtremeControl(false, true, null), control(null))
        assertEquals(ExtremeControl(false, true, ExtremeHint.NO_ANSWER), control(null, answer = Answer.MISSING))
    }

    // Android refuses its battery saver with a cable connected, but turning extreme mode off always works.
    @Test fun control_pluggedIn() {
        assertEquals(ExtremeControl(false, false, ExtremeHint.PLUGGED_IN), control(state(Stage.OFF), plugged = true))
        assertEquals(ExtremeControl(true, true, null), control(state(Stage.EXTREME), plugged = true))
    }

    @Test fun control_unavailable() {
        assertEquals(ExtremeControl(false, false, ExtremeHint.UNSUPPORTED), control(state(Stage.ON, ExtremeSupport.UNSUPPORTED)))
        assertEquals(ExtremeControl(false, false, ExtremeHint.OLD_MODULE), control(state(Stage.OFF, ExtremeSupport.OLD_MODULE)))
    }

    // A new request makes the script look at the list of essential apps again, so the control stays usable.
    @Test fun control_appMissing() =
        assertEquals(ExtremeControl(false, true, ExtremeHint.APP_MISSING), control(state(Stage.OFF, ExtremeSupport.APP_MISSING)))

    @Test fun control_waitingAndNoAnswer() {
        assertEquals(ExtremeControl(false, false, ExtremeHint.WAITING), control(state(Stage.OFF), answer = Answer.WAITING))
        assertEquals(ExtremeControl(true, false, ExtremeHint.WAITING), control(state(Stage.EXTREME), true, Answer.WAITING))
        assertEquals(ExtremeControl(false, true, ExtremeHint.NO_ANSWER), control(state(Stage.OFF), answer = Answer.MISSING))
        assertEquals(ExtremeControl(true, true, ExtremeHint.NO_ANSWER), control(state(Stage.EXTREME), true, Answer.MISSING))
    }

    // Measured on the phone: 3.6 to 4.8 s until extreme mode is confirmed.
    @Test fun answerTimeoutIs10Seconds() = assertEquals(10_000L, ANSWER_TIMEOUT_MS)

    // "cancel": the display has ended, and with it every stage. What the device supports stays known.
    @Test fun ended_isOffAndKeepsSupport() {
        assertEquals(state(Stage.OFF), state(Stage.EXTREME).ended())
        assertEquals(state(Stage.OFF, ExtremeSupport.UNSUPPORTED), state(Stage.ON, ExtremeSupport.UNSUPPORTED).ended())
    }
}
