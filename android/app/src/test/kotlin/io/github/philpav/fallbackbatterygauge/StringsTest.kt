package io.github.philpav.fallbackbatterygauge

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/** The three translations must stay complete and format-compatible (a missing %1$s crashes at runtime). */
class StringsTest {
    private val languages = listOf("values", "values-de", "values-zh-rCN")

    private fun strings(dir: String): Map<String, String> {
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(File("src/main/res/$dir/strings.xml"))
        val nodes = doc.getElementsByTagName("string")
        return (0 until nodes.length).associate { i ->
            val n = nodes.item(i)
            n.attributes.getNamedItem("name").nodeValue to n.textContent
        }
    }

    private val placeholder = Regex("""%(\d+)\$([ds])""")

    @Test fun sameKeysInAllLanguages() {
        val en = strings("values").keys
        for (l in languages) assertEquals("keys in $l", en, strings(l).keys)
    }

    @Test fun samePlaceholdersInAllLanguages() {
        val en = strings("values")
        for (l in languages) for ((k, v) in strings(l)) {
            val want = placeholder.findAll(en.getValue(k)).map { it.value }.toSet()
            assertEquals("placeholders of $k in $l", want, placeholder.findAll(v).map { it.value }.toSet())
        }
    }

    @Test fun noBarePercent() {
        for (l in languages) for ((k, v) in strings(l)) {
            val rest = v.replace("%%", "").replace(placeholder, "")
            assertTrue("bare % in $k ($l): $v", '%' !in rest)
        }
    }

    /** v10: the settings and the notification used different names for the same mode, and nobody knew what the switch does. */
    @Test fun oneNamePerMode() {
        for (l in languages) for (mode in listOf("saver", "extreme")) {
            val name = strings(l).getValue("stage_$mode")
            for (key in listOf("settings_$mode", "settings_${mode}_at")) {
                val label = strings(l).getValue(key)
                assertTrue("$key in $l does not say $name: $label", label.contains(name, ignoreCase = true))
            }
        }
    }

    @Test fun theSettingsExplainBothModes() {
        val layout = File("src/main/res/layout/activity_settings.xml").readText()
        for (mode in listOf("saver", "extreme")) assertTrue("no explanation for $mode", "@string/settings_${mode}_info" in layout)
        // Extreme mode includes the other one, whatever its switch says.
        for (l in languages) {
            val s = strings(l)
            assertTrue(l, s.getValue("settings_extreme_info").contains(s.getValue("stage_saver"), ignoreCase = true))
        }
    }

    @Test fun appNames() {
        assertEquals("Fallback Battery Gauge", strings("values").getValue("app_name"))
        assertEquals("Akkuanzeige", strings("values-de").getValue("app_name"))
        assertEquals("电量估算", strings("values-zh-rCN").getValue("app_name"))
    }

    @Test fun decimalSeparators() {
        assertEquals(".", strings("values").getValue("decimal_separator"))
        assertEquals(",", strings("values-de").getValue("decimal_separator"))
        assertEquals(".", strings("values-zh-rCN").getValue("decimal_separator"))
    }
}
