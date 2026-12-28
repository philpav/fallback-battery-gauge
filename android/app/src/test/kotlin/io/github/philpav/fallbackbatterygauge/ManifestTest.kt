package io.github.philpav.fallbackbatterygauge

import org.junit.Assert.assertEquals
import org.junit.Test
import org.w3c.dom.Element
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/** What Android looks up in the manifest by name; a typo there would show only on a phone. */
class ManifestTest {
    private val manifest = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(File("src/main/AndroidManifest.xml"))

    private fun elements(parent: Element, tag: String): List<Element> {
        val nodes = parent.getElementsByTagName(tag)
        return (0 until nodes.length).map { nodes.item(it) as Element }
    }

    private fun handlers(tag: String, action: String) = elements(manifest.documentElement, tag)
        .filter { c -> elements(c, "action").any { it.getAttribute("android:name") == action } }

    /** Without such an activity a long press on the tile ends in Android's app info. */
    @Test fun longPressOnTheTileOpensTheEssentialApps() {
        val activities = handlers("activity", "android.service.quicksettings.action.QS_TILE_PREFERENCES")
        assertEquals(listOf(".EssentialAppsActivity"), activities.map { it.getAttribute("android:name") })
    }

    /** The tile and its long press belong to the system; no other app may use them. */
    @Test fun onlyTheSystemReachesTheTile() {
        val parts = handlers("service", "android.service.quicksettings.action.QS_TILE") +
            handlers("activity", "android.service.quicksettings.action.QS_TILE_PREFERENCES")
        assertEquals(2, parts.size)
        for (p in parts) {
            assertEquals("true", p.getAttribute("android:exported"))
            assertEquals("android.permission.BIND_QUICK_SETTINGS_TILE", p.getAttribute("android:permission"))
        }
    }
}
