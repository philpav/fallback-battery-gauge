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
        // v8: remember whether the charge limit can work on this device, for the hint on the settings screen.
        if (kind == "status") LimitStateStore.write(context, parseLimitState(intent.getStringExtra("limit")))
        val update = parseUpdate(
            kind,
            intent.getIntExtra("pct", -1),
            intent.getIntExtra("mv", -1),
            intent.getStringExtra("cable"),
            intent.getStringExtra("reason"),
            intent.getStringExtra("title"),
            intent.getStringExtra("text"),
        ) ?: return
        Notifier.show(context, update)
    }
}
