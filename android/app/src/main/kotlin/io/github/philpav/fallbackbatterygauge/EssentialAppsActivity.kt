package io.github.philpav.fallbackbatterygauge

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Bundle

/** Google's list of essential apps, which the extreme battery saver leaves running. */
private const val ACTION_ESSENTIAL_APPS = "android.settings.batterysaver.flipendo"

/** Opens Google's list. False on devices without it. */
fun openEssentialApps(from: Activity, flags: Int = 0): Boolean =
    try {
        from.startActivity(Intent(ACTION_ESSENTIAL_APPS).addFlags(flags))
        true
    } catch (e: ActivityNotFoundException) {
        false
    }

/** A long press on the tile (v10) leads to Google's list. It has no screen of its own and closes at once. */
class EssentialAppsActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Without Google's extreme mode there is no list; the settings say that it is not available on this device.
        if (!openEssentialApps(this, Intent.FLAG_ACTIVITY_NEW_TASK)) {
            startActivity(Intent(this, SettingsActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
        finish()
    }
}
