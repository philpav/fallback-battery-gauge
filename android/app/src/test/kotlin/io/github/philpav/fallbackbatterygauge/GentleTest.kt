package io.github.philpav.fallbackbatterygauge

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** v11: gentle charging at fast chargers. The switch shows the wish, the line below it what the module really reports. */
class GentleTest {
    // The codes gentle_state in akku_lib.sh can send.
    private val codes = listOf("start", "on", "off", "ending", "rom", "crash", "silent", "alarm", "stopped")

    @Test fun parse_allCodesOfTheScript() {
        assertEquals(GentleState.entries, codes.map { parseGentleState(it) })
    }

    // No helper on this device, or a module that does not know it: the settings hide the section.
    @Test fun parse_missingOrUnknown_isNull() {
        for (code in listOf(null, "", "ON", "x", "on ")) assertNull("$code", parseGentleState(code))
    }

    @Test fun stored_readsBack() {
        for (s in GentleState.entries) assertEquals(GentleReport(s, 57), storedGentleReport(GentleReport(s, 57).toStored()))
    }

    @Test fun stored_missingOrBroken_isUnknown() {
        for (text in listOf(null, "", "on", "x 57", "on x", "on 57 1")) assertNull("$text", storedGentleReport(text))
    }

    // The setting does not survive a restart. After a new ROM without root nothing reports any more, and "active" would be a lie.
    @Test fun report_countsOnlyUntilTheNextStart() {
        assertEquals(GentleState.ON, GentleReport(GentleState.ON, 57).stateIn(57))
        assertNull(GentleReport(GentleState.ON, 57).stateIn(58))
    }

    // After stop.sh nobody reports any more. The section stays, because the helper is still there, but no state counts.
    @Test fun report_endsWithTheScript() {
        val ended = GentleReport(GentleState.ON, 57).ended()
        for (boot in listOf(0, 57, 58)) assertNull("$boot", ended.stateIn(boot))
        assertEquals(ended, storedGentleReport(ended.toStored()))
    }

    @Test fun line_noReportSinceTheStart() {
        for (wanted in listOf(true, false)) {
            assertEquals(GentleLine.WAITING, gentleLine(wanted, null, late = false, heard = true))
            assertEquals(GentleLine.NO_ANSWER, gentleLine(wanted, null, late = true, heard = true))
        }
    }

    // The script answers whenever the settings open. If it does not, whatever it said last may no longer be true.
    @Test fun line_nothingHeardInTime_isNoAnswer() {
        for (state in GentleState.entries + null) for (wanted in listOf(true, false)) {
            assertEquals("$wanted $state", GentleLine.NO_ANSWER, gentleLine(wanted, state, late = true, heard = false))
            assertEquals("$wanted $state", gentleLine(wanted, state, late = false, heard = true), gentleLine(wanted, state, late = false, heard = false))
        }
    }

    private fun line(wanted: Boolean, state: GentleState, late: Boolean = false) = gentleLine(wanted, state, late, heard = true)

    @Test fun line_agrees() {
        assertEquals(GentleLine.ACTIVE, line(true, GentleState.ON))
        assertEquals(GentleLine.CHECKING, line(true, GentleState.START))
        assertEquals(GentleLine.OFF, line(false, GentleState.OFF))
        assertEquals(GentleLine.ENDING, line(false, GentleState.ENDING))
    }

    // Never say "active" or "off" before the helper has confirmed it, and say so when no answer comes.
    @Test fun line_waitsForTheHelper() {
        val open = listOf(true to GentleState.OFF, true to GentleState.ENDING) +
            listOf(GentleState.ON, GentleState.START, GentleState.ROM, GentleState.CRASH, GentleState.SILENT).map { false to it }
        for ((wanted, state) in open) {
            assertEquals("$wanted $state", GentleLine.WAITING, line(wanted, state))
            assertEquals("$wanted $state", GentleLine.NO_ANSWER, line(wanted, state, late = true))
        }
    }

    @Test fun line_answerAfterTheLimitStillCounts() {
        assertEquals(GentleLine.ACTIVE, line(true, GentleState.ON, late = true))
        assertEquals(GentleLine.OFF, line(false, GentleState.OFF, late = true))
        assertEquals(GentleLine.CHECKING, line(true, GentleState.START, late = true))
    }

    @Test fun line_problems() {
        for (late in listOf(false, true)) {
            assertEquals(GentleLine.ROM, line(true, GentleState.ROM, late))
            assertEquals(GentleLine.CRASH, line(true, GentleState.CRASH, late))
            assertEquals(GentleLine.SILENT, line(true, GentleState.SILENT, late))
            // An alarm lasts until the charger is unplugged, whatever the switch says. A helper that does not run answers neither wish.
            for (wanted in listOf(true, false)) {
                assertEquals(GentleLine.ALARM, line(wanted, GentleState.ALARM, late))
                assertEquals(GentleLine.STOPPED, line(wanted, GentleState.STOPPED, late))
            }
        }
    }

    // Red: everything that speaks against using a fast charger now, also when the user turned it off.
    @Test fun line_redOrNot() {
        val calm = listOf(GentleLine.ACTIVE, GentleLine.ENDING, GentleLine.CHECKING, GentleLine.WAITING)
        assertEquals(calm.toSet(), GentleLine.entries.filterNot { it.problem }.toSet())
    }

    @Test fun line_everyOneHasItsOwnText() {
        assertEquals(GentleLine.entries.size, GentleLine.entries.map { it.text() }.toSet().size)
    }
}
