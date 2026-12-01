package io.github.philpav.fallbackbatterygauge

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UpdateTest {
    // Protocol 2 (v6): the script sends numbers and codes, the app writes the texts.
    @Test fun status_protocol2() = assertEquals(
        Update.Status(70, 3980, Cable.CHARGING),
        parseUpdate("status", 70, 3980, "charging", null, null, null),
    )

    @Test fun status_unknownCable_isNone() {
        assertEquals(Update.Status(70, 3980, Cable.NONE), parseUpdate("status", 70, 3980, "foo", null, null, null))
        assertEquals(Update.Status(70, 3980, Cable.NONE), parseUpdate("status", 70, 3980, null, null, null, null))
    }

    @Test fun status_limitCable() =
        assertEquals(Cable.LIMIT, (parseUpdate("status", 90, 4337, "limit", null, null, null) as Update.Status).cable)

    @Test fun status_failed_whenPctMinus1() = assertTrue(Update.Status(-1, -1, Cable.NONE).failed)

    @Test fun status_failed_whenMvMissing() =
        assertTrue((parseUpdate("status", 70, -1, "none", null, null, null) as Update.Status).failed)

    @Test fun status_notFailed() = assertFalse(Update.Status(0, 3400, Cable.NONE).failed)

    @Test fun warn_low() = assertEquals(Update.Warn(Reason.LOW, 15, 3713), parseUpdate("warn", 15, 3713, null, "low", null, null))

    @Test fun warn_empty() = assertEquals(Update.Warn(Reason.EMPTY, 0, 3391), parseUpdate("warn", 0, 3391, null, "empty", null, null))

    @Test fun warn_emptyNoShutdown() =
        assertEquals(Update.Warn(Reason.EMPTY_NOSHUTDOWN, 0, 3363), parseUpdate("warn", 0, 3363, null, "empty_noshutdown", null, null))

    // v7: cable connected, but no current flows (found 2026-12-01)
    @Test fun warn_noInput() = assertEquals(Update.Warn(Reason.NO_INPUT, 18, 3700), parseUpdate("warn", 18, 3700, null, "no_input", null, null))

    @Test fun warn_unknownReason_isLow() = assertEquals(Reason.LOW, (parseUpdate("warn", 15, 3713, null, "x", null, null) as Update.Warn).reason)

    @Test fun cancel_ignoresExtras() = assertEquals(Update.Cancel, parseUpdate("cancel", -1, -1, null, null, "t", "x"))

    // Module v5 sends ready-made German texts: show them unchanged.
    @Test fun legacy_statusWithTitle() = assertEquals(
        Update.Legacy(false, 35, "Akku ca. 35 % · bald laden", "3,79 V · lädt · 18:26"),
        parseUpdate("status", 35, -1, null, null, "Akku ca. 35 % · bald laden", "3,79 V · lädt · 18:26"),
    )

    @Test fun legacy_warnWithTitle() =
        assertEquals(Update.Legacy(true, 15, "Akku fast leer: ca. 15 %", ""), parseUpdate("warn", 15, -1, null, null, "Akku fast leer: ca. 15 %", null))

    @Test fun unknownKind_isNull() = assertNull(parseUpdate("STATUS", 35, 3800, null, null, null, null))

    @Test fun missingKind_isNull() = assertNull(parseUpdate(null, 35, 3800, null, null, null, null))

    @Test fun verdict_boundaries() {
        assertEquals(Verdict.NO_NEED, verdict(100))
        assertEquals(Verdict.NO_NEED, verdict(40))
        assertEquals(Verdict.SOON, verdict(39))
        assertEquals(Verdict.SOON, verdict(20))
        assertEquals(Verdict.NOW, verdict(19))
        assertEquals(Verdict.NOW, verdict(0))
    }

    // One notification for status and warning (fix 2026-11-30): the icon always shows the number.
    @Test fun iconText_byUpdate() {
        assertEquals("35", iconText(Update.Status(35, 3790, Cable.CHARGING)))
        assertEquals("?", iconText(Update.Status(-1, -1, Cable.NONE)))
        assertEquals("15", iconText(Update.Warn(Reason.LOW, 15, 3713)))
        assertEquals("15", iconText(Update.Legacy(true, 15, "t", "x")))
        assertEquals("100", iconText(Update.Legacy(false, 100, "t", "x")))
    }

    @Test fun formatVolt_separators() {
        assertEquals("4,02 V", formatVolt(4021, ","))
        assertEquals("4.03 V", formatVolt(4025, "."))
        assertEquals("4,00 V", formatVolt(3995, ","))
        assertEquals("3.98 V", formatVolt(3980, "."))
    }

    @Test fun iconText_inRange() {
        assertEquals("0", iconText(0))
        assertEquals("35", iconText(35))
        assertEquals("100", iconText(100))
    }

    @Test fun iconText_unknown() {
        assertEquals("?", iconText(-1))
        assertEquals("?", iconText(101))
    }

    @Test fun textScale_byLength() {
        assertEquals(0.8f, textScale("5"))
        assertEquals(0.8f, textScale("35"))
        assertEquals(0.8f, textScale("?"))
        assertEquals(0.6f, textScale("100"))
    }

    @Test fun timeoutIs90Minutes() = assertEquals(90L * 60 * 1000, STATUS_TIMEOUT_MS)
}
