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
        val update = parseUpdate(
            intent.getStringExtra("kind"),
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
