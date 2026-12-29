package io.github.philpav.fallbackbatterygauge

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/** Quick settings tile "Extreme mode" (v9): a tap asks the module's script to turn it on or off. */
class ExtremeTileService : TileService() {
    private val request = ModeRequest(this) { render() }
    private var listening = false
    private var plugged = false
    private val battery = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            plugged = intent.isPlugged()
            render()
        }
    }

    override fun onStartListening() {
        if (listening) return
        listening = true
        plugged = registerReceiver(battery, IntentFilter(Intent.ACTION_BATTERY_CHANGED)).isPlugged()
        request.start()
        render()
    }

    override fun onStopListening() = stop()

    override fun onDestroy() {
        stop()
        super.onDestroy()
    }

    override fun onClick() {
        val c = control()
        if (c.enabled) request.send(Mode.EXTREME, !c.on)
    }

    private fun stop() {
        if (!listening) return
        listening = false
        unregisterReceiver(battery)
        request.stop()
    }

    private fun control() = extremeControl(SaverStateStore.read(this), plugged, request.answerTo(Mode.EXTREME))

    private fun render() {
        val tile = qsTile ?: return
        val c = control()
        val texts = Notifier.localized(this)
        tile.label = texts.getString(R.string.extreme_mode)
        tile.state = when {
            !c.enabled && c.hint != ModeHint.WAITING -> Tile.STATE_UNAVAILABLE
            c.on -> Tile.STATE_ACTIVE
            else -> Tile.STATE_INACTIVE
        }
        // Without a hint Android writes "On" or "Off" there.
        tile.subtitle = c.hint?.let { texts.getString(it.tileText()) }
        tile.updateTile()
    }

    private fun ModeHint.tileText(): Int = when (this) {
        ModeHint.OLD_MODULE -> R.string.hint_old_module
        ModeHint.UNSUPPORTED -> R.string.hint_unsupported
        ModeHint.PLUGGED_IN -> R.string.hint_plugged_in
        ModeHint.APP_MISSING -> R.string.hint_app_missing
        ModeHint.IN_EXTREME -> R.string.hint_in_extreme
        ModeHint.WAITING -> R.string.hint_waiting
        ModeHint.NO_ANSWER -> R.string.hint_no_answer
    }
}
