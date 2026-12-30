package io.github.philpav.fallbackbatterygauge

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale

class SettingsTest {
    @Test fun defaults() = assertEquals(Settings(false, 4300, true, 3400, false, 20, false, 10, false, 0, false, 0, true), Settings())

    @Test fun roundTrip() {
        val s = Settings(
            chargeLimitEnabled = true, chargeLimitMv = 4240, shutdownEnabled = false, shutdownMv = 3350,
            saverEnabled = true, saverPct = 35, extremeEnabled = true, extremePct = 5, extremeRequest = true, extremeRequestId = 1798236000,
            saverRequest = true, saverRequestId = 1798236007, gentleEnabled = false,
        )
        assertEquals(s, parseSettings(s.toConf()))
    }

    @Test fun toConf_format() = assertEquals(
        "charge_limit_enabled=0\ncharge_limit_mv=4300\nshutdown_enabled=1\nshutdown_mv=3400\n" +
            "saver_enabled=0\nsaver_pct=20\nextreme_enabled=0\nextreme_pct=10\nextreme_request=0\nextreme_request_id=0\n" +
            "saver_request=0\nsaver_request_id=0\ngentle_enabled=1\n",
        Settings().toConf(),
    )

    @Test fun null_isDefaults() = assertEquals(Settings(), parseSettings(null))

    @Test fun garbage_isDefaults() = assertEquals(Settings(), parseSettings("x=y\ncharge_limit_mv=abc\n=\nshutdown_mv"))

    // Only values the screen offers are accepted; anything else falls back to the default.
    @Test fun valueNotInOptions_isDefault() = assertEquals(Settings(), parseSettings("charge_limit_mv=4000\nshutdown_mv=3600\n"))

    // A broken file must never turn the shutdown off.
    @Test fun shutdownEnabledTwo_isDefaultOn() = assertTrue(parseSettings("shutdown_enabled=2").shutdownEnabled)

    @Test fun shutdownDisabled() = assertFalse(parseSettings("shutdown_enabled=0\n").shutdownEnabled)

    @Test fun optionsExact() {
        assertEquals(listOf(4180 to 80, 4240 to 85, 4300 to 90, 4385 to 95), CHARGE_LIMIT_OPTIONS)
        assertEquals(listOf(3300, 3350, 3400, 3450, 3500), SHUTDOWN_OPTIONS_MV)
    }

    // v9: power saving. A file written by app v8 has none of the keys: everything stays off.
    @Test fun saver_offForSettingsOfV8() {
        val s = parseSettings("charge_limit_enabled=1\ncharge_limit_mv=4300\nshutdown_enabled=1\nshutdown_mv=3400\n")
        assertEquals(Settings(chargeLimitEnabled = true), s)
    }

    @Test fun saver_levels() {
        assertEquals(listOf(5, 10, 15, 20, 25, 30, 35, 40, 45, 50), SAVER_OPTIONS_PCT)
        assertEquals(20, parseSettings("saver_pct=22").saverPct)
        assertEquals(10, parseSettings("extreme_pct=0").extremePct)
        assertEquals(50, parseSettings("extreme_pct=50").extremePct)
    }

    @Test fun request_numberIsTheTime() {
        val e = Settings().withRequest(Mode.EXTREME, true, 1798236000)
        assertEquals(Settings(extremeRequest = true, extremeRequestId = 1798236000), e)
        val s = Settings().withRequest(Mode.SAVER, true, 1798236000)
        assertEquals(Settings(saverRequest = true, saverRequestId = 1798236000), s)
    }

    // Two taps within a second, or a clock that was set back: the number must differ from the last one.
    @Test fun request_numberAlwaysGrows() {
        val e = Settings().withRequest(Mode.EXTREME, true, 1798236000).withRequest(Mode.EXTREME, false, 1798236000)
        assertFalse(e.extremeRequest)
        assertEquals(1798236001L, e.extremeRequestId)
        assertEquals(1798236002L, e.withRequest(Mode.EXTREME, true, 1798230000).extremeRequestId)
        val s = Settings().withRequest(Mode.SAVER, true, 1798236000).withRequest(Mode.SAVER, false, 1798236000)
        assertFalse(s.saverRequest)
        assertEquals(1798236001L, s.saverRequestId)
        assertEquals(1798236002L, s.withRequest(Mode.SAVER, true, 1798230000).saverRequestId)
    }

    // One file holds both requests: asking for one mode must neither repeat nor drop the other request.
    @Test fun requests_doNotTouchEachOther() {
        val both = Settings().withRequest(Mode.EXTREME, true, 1798236000).withRequest(Mode.SAVER, true, 1798236005)
        assertEquals(Settings(extremeRequest = true, extremeRequestId = 1798236000, saverRequest = true, saverRequestId = 1798236005), both)
        assertEquals(both.copy(extremeRequest = false, extremeRequestId = 1798236010), both.withRequest(Mode.EXTREME, false, 1798236010))
    }

    // The script reads the number as a 32-bit value.
    @Test fun request_invalidNumberIsZero() {
        for (id in listOf("-1", "4294967296", "abc")) {
            assertEquals(0L, parseSettings("extreme_request_id=$id").extremeRequestId)
            assertEquals(0L, parseSettings("saver_request_id=$id").saverRequestId)
        }
    }

    // v10: a file written by app v9 has no request for battery saver.
    @Test fun saverRequest_missingInSettingsOfV9() {
        val s = parseSettings("saver_enabled=1\nsaver_pct=40\nextreme_enabled=0\nextreme_pct=10\nextreme_request=1\nextreme_request_id=1798236000\n")
        assertEquals(Settings(saverEnabled = true, saverPct = 40, extremeRequest = true, extremeRequestId = 1798236000), s)
    }

    // v11: gentle charging protects the battery. Only a clear "0" turns it off, not a file written by app v10 or a broken one.
    @Test fun gentle_offOnlyWhenSaid() {
        assertTrue(parseSettings("saver_request=0\nsaver_request_id=0\n").gentleEnabled)
        assertTrue(parseSettings("gentle_enabled=2").gentleEnabled)
        assertFalse(parseSettings("gentle_enabled=0\n").gentleEnabled)
    }

    // The app language may be unreadable before the first unlock: fall back to the phone language.
    @Test fun appLocaleOrNull_first() = assertEquals(Locale.ENGLISH, appLocaleOrNull { listOf(Locale.ENGLISH, Locale.GERMAN) })

    @Test fun appLocaleOrNull_empty_isNull() = assertNull(appLocaleOrNull { emptyList() })

    @Test fun appLocaleOrNull_throwing_isNull() = assertNull(appLocaleOrNull { throw IllegalStateException("locked") })
}
