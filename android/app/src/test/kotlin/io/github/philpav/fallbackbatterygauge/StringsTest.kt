package io.github.philpav.fallbackbatterygauge

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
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
            for (key in listOf("settings_$mode", "settings_${mode}_at", "settings_${mode}_now")) {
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

    /**
     * v10: both switches for "now" stand together, first in the power saving part, with one explanation. Android must not
     * restore them after a rotation: that would count as a tap and send a request.
     */
    @Test fun switchesByHandAreNotRestored() {
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(File("src/main/res/layout/activity_settings.xml"))
        val nodes = doc.getElementsByTagName("Switch")
        val switches = (0 until nodes.length).map { nodes.item(it).attributes }
        val ids = switches.map { it.getNamedItem("android:id").nodeValue.substringAfter('/') }
        assertEquals(listOf("charge_limit", "gentle", "shutdown", "saver_now", "extreme_now", "saver", "extreme"), ids)
        for (id in listOf("saver_now", "extreme_now")) {
            assertEquals(id, "false", switches[ids.indexOf(id)].getNamedItem("android:saveEnabled")?.nodeValue)
        }
        assertTrue("@string/settings_now_info" in File("src/main/res/layout/activity_settings.xml").readText())
    }

    /** v11: the warning sends the user to a switch, so both must use the same name. The question before turning it off, too. */
    @Test fun oneNameForGentleCharging() {
        val names = mapOf("values" to "gentle charging", "values-de" to "ruhiges Laden", "values-zh-rCN" to "平稳充电")
        for (l in languages) for (key in listOf("settings_gentle", "warn_fast_off_text", "gentle_off_dialog")) {
            val text = strings(l).getValue(key)
            assertTrue("$key in $l: $text", text.contains(names.getValue(l), ignoreCase = true))
        }
    }

    /** v11: most devices have no helper for gentle charging. The section must stay hidden until the script reports on it. */
    @Test fun gentleSectionStartsHidden() {
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(File("src/main/res/layout/activity_settings.xml"))
        val nodes = doc.getElementsByTagName("LinearLayout")
        val section = (0 until nodes.length).map { nodes.item(it) as Element }
            .single { it.getAttribute("android:id").substringAfter('/') == "gentle_section" }
        assertEquals("gone", section.getAttribute("android:visibility"))
        val texts = section.getElementsByTagName("*").let { l -> (0 until l.length).map { (l.item(it) as Element).getAttribute("android:text") } }
        assertTrue("$texts", "@string/settings_gentle" in texts && "@string/settings_gentle_info" in texts)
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
