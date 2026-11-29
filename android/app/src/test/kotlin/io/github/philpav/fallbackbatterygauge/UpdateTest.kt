package io.github.philpav.fallbackbatterygauge

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class UpdateTest {
    @Test fun status_withValues() = assertEquals(
        Update(Kind.STATUS, "35", "Akku ca. 35 % · bald laden", "3,79 V · lädt · 18:26"),
        parseUpdate("status", 35, "Akku ca. 35 % · bald laden", "3,79 V · lädt · 18:26"),
    )

    @Test fun warn() = assertEquals(Kind.WARN, parseUpdate("warn", 15, "Akku fast leer: ca. 15 %", "x")?.kind)

    @Test fun cancel_ignoresExtras() = assertEquals(Kind.CANCEL, parseUpdate("cancel", -1, null, null)?.kind)

    @Test fun unknownKind_isNull() = assertNull(parseUpdate("STATUS", 35, "t", "x"))

    @Test fun missingKind_isNull() = assertNull(parseUpdate(null, 35, "t", "x"))

    @Test fun missingTitleAndText_defaults() =
        assertEquals(Update(Kind.STATUS, "35", "Akkuanzeige", ""), parseUpdate("status", 35, null, null))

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

    // Review I1: a warning must not show a number that can go stale next to the live estimate
    @Test fun warn_iconIsExclamationMark() = assertEquals("!", parseUpdate("warn", 15, "Akku fast leer: ca. 15 %", "x")?.iconText)

    // Review I1: a warning disappears unless the script repeats it (every 10 min below 10 %)
    @Test fun warnTimeoutIs15Minutes() = assertEquals(15L * 60 * 1000, WARN_TIMEOUT_MS)
}
