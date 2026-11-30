package io.github.philpav.fallbackbatterygauge

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale

class SettingsTest {
    @Test fun defaults() = assertEquals(Settings(false, 4300, true, 3400), Settings())

    @Test fun roundTrip() {
        val s = Settings(chargeLimitEnabled = true, chargeLimitMv = 4240, shutdownEnabled = false, shutdownMv = 3350)
        assertEquals(s, parseSettings(s.toConf()))
    }

    @Test fun toConf_format() = assertEquals(
        "charge_limit_enabled=0\ncharge_limit_mv=4300\nshutdown_enabled=1\nshutdown_mv=3400\n",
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

    // The app language may be unreadable before the first unlock: fall back to the phone language.
    @Test fun appLocaleOrNull_first() = assertEquals(Locale.ENGLISH, appLocaleOrNull { listOf(Locale.ENGLISH, Locale.GERMAN) })

    @Test fun appLocaleOrNull_empty_isNull() = assertNull(appLocaleOrNull { emptyList() })

    @Test fun appLocaleOrNull_throwing_isNull() = assertNull(appLocaleOrNull { throw IllegalStateException("locked") })
}
