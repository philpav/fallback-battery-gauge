package io.github.philpav.fallbackbatterygauge

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Receives updates from the module's root script. Protected by a signature permission
 * (only root and this app pass it) and direct-boot aware (works before the first unlock).
 */
class UpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val kind = intent.getStringExtra("kind")
        val saver = intent.getStringExtra("saver")
        if (kind == "status") {
            // v8: remember whether the charge limit can work on this device, for the hint on the settings screen.
            LimitStateStore.write(context, parseLimitState(intent.getStringExtra("limit")))
            // v9: the same for power saving, for the settings screen and the quick settings tile.
            SaverStateStore.write(context, parseSaverState(saver, intent.getStringExtra("extreme")))
            StatusListeners.fire()
        } else if (kind == "cancel") {
            // Otherwise the tile would keep showing the last stage after stop.sh or a crash.
            SaverStateStore.read(context)?.let { SaverStateStore.write(context, it.ended()) }
            StatusListeners.fire()
        }
        val update = parseUpdate(
            kind,
            intent.getIntExtra("pct", -1),
            intent.getIntExtra("mv", -1),
            intent.getStringExtra("cable"),
            intent.getStringExtra("reason"),
            intent.getStringExtra("title"),
            intent.getStringExtra("text"),
            saver,
        ) ?: return
        Notifier.show(context, update)
    }
}
