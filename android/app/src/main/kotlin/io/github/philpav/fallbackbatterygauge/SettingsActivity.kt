package io.github.philpav.fallbackbatterygauge

import android.app.Activity
import android.app.AlertDialog
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.AdapterView
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.Spinner
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import android.provider.Settings as SystemSettings

/** The app's only screen (opened from the app icon): charge limit, shutdown, power saving and language. */
class SettingsActivity : Activity() {
    private lateinit var settings: Settings

    // The switches for "now" (v9 and v10) show what the script reports; the cable state comes from Android itself.
    private val request = ModeRequest(this) { renderSaver() }
    private var rendering = false
    private var plugged = false
    private val battery = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            plugged = intent.isPlugged()
            renderSaver()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_settings)
        settings = SettingsStore.read(this)
        val sep = getString(R.string.decimal_separator)

        val limit = findViewById<Switch>(R.id.charge_limit)
        val limitAt = findViewById<Spinner>(R.id.charge_limit_at)
        limitAt.adapter = adapter(CHARGE_LIMIT_OPTIONS.map { (mv, pct) -> getString(R.string.option_charge_limit, pct, formatVolt(mv, sep)) })
        limitAt.setSelection(CHARGE_LIMIT_OPTIONS.indexOfFirst { it.first == settings.chargeLimitMv }.coerceAtLeast(0), false)
        limit.isChecked = settings.chargeLimitEnabled
        limitAt.isEnabled = settings.chargeLimitEnabled
        limit.setOnCheckedChangeListener { _, on ->
            save { it.copy(chargeLimitEnabled = on) }
            limitAt.isEnabled = on
        }
        limitAt.onItemSelectedListener = onSelected { i -> save { it.copy(chargeLimitMv = CHARGE_LIMIT_OPTIONS[i].first) } }

        val shutdown = findViewById<Switch>(R.id.shutdown)
        val shutdownAt = findViewById<Spinner>(R.id.shutdown_at)
        shutdownAt.adapter = adapter(SHUTDOWN_OPTIONS_MV.map { formatVolt(it, sep) })
        shutdownAt.setSelection(SHUTDOWN_OPTIONS_MV.indexOf(settings.shutdownMv).coerceAtLeast(0), false)
        shutdown.isChecked = settings.shutdownEnabled
        shutdownAt.isEnabled = settings.shutdownEnabled
        shutdown.setOnCheckedChangeListener { button, on ->
            if (on) {
                save { it.copy(shutdownEnabled = true) }
                shutdownAt.isEnabled = true
            } else if (settings.shutdownEnabled) {
                // Turning it off lets the phone run until it cuts out hard: ask first.
                val revert = { button.isChecked = true }
                AlertDialog.Builder(this)
                    .setMessage(R.string.shutdown_off_dialog)
                    .setPositiveButton(R.string.shutdown_off_confirm) { _, _ ->
                        save { it.copy(shutdownEnabled = false) }
                        shutdownAt.isEnabled = false
                    }
                    .setNegativeButton(R.string.shutdown_off_cancel) { _, _ -> revert() }
                    .setOnCancelListener { revert() }
                    .show()
            }
        }
        shutdownAt.onItemSelectedListener = onSelected { i -> save { it.copy(shutdownMv = SHUTDOWN_OPTIONS_MV[i]) } }

        val levels = SAVER_OPTIONS_PCT.map { getString(R.string.option_level, it) }
        val saver = findViewById<Switch>(R.id.saver)
        val saverAt = findViewById<Spinner>(R.id.saver_at)
        saverAt.adapter = adapter(levels)
        saverAt.setSelection(SAVER_OPTIONS_PCT.indexOf(settings.saverPct).coerceAtLeast(0), false)
        saver.isChecked = settings.saverEnabled
        saver.setOnCheckedChangeListener { _, on ->
            save { it.copy(saverEnabled = on) }
            renderSaver()
        }
        saverAt.onItemSelectedListener = onSelected { i -> save { it.copy(saverPct = SAVER_OPTIONS_PCT[i]) } }

        val extreme = findViewById<Switch>(R.id.extreme)
        val extremeAt = findViewById<Spinner>(R.id.extreme_at)
        extremeAt.adapter = adapter(levels)
        extremeAt.setSelection(SAVER_OPTIONS_PCT.indexOf(settings.extremePct).coerceAtLeast(0), false)
        extreme.isChecked = settings.extremeEnabled
        extreme.setOnCheckedChangeListener { _, on ->
            save { it.copy(extremeEnabled = on) }
            renderSaver()
        }
        extremeAt.onItemSelectedListener = onSelected { i -> save { it.copy(extremePct = SAVER_OPTIONS_PCT[i]) } }

        findViewById<Switch>(R.id.saver_now).setOnCheckedChangeListener { _, on -> if (!rendering) request.send(Mode.SAVER, on) }
        findViewById<Switch>(R.id.extreme_now).setOnCheckedChangeListener { _, on -> if (!rendering) request.send(Mode.EXTREME, on) }
        findViewById<Button>(R.id.extreme_apps).setOnClickListener {
            if (!openEssentialApps(this)) Toast.makeText(this, R.string.settings_extreme_unsupported, Toast.LENGTH_LONG).show()
        }

        findViewById<Button>(R.id.language).setOnClickListener { openLanguageSettings() }
    }

    override fun onStart() {
        super.onStart()
        plugged = registerReceiver(battery, IntentFilter(Intent.ACTION_BATTERY_CHANGED)).isPlugged()
        request.start()
    }

    override fun onStop() {
        unregisterReceiver(battery)
        request.stop()
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        renderSaver()
        // Back from Google's list? Writing the file wakes the script, and it looks at the list again right away.
        if (SaverStateStore.read(this)?.extreme == ExtremeSupport.APP_MISSING) SettingsStore.write(this, SettingsStore.read(this))
        // v8: the script reports every minute whether the charge limit can work on this device.
        val hint = findViewById<TextView>(R.id.charge_limit_hint)
        val text = when (LimitStateStore.read(this)) {
            LimitState.UNSUPPORTED -> R.string.settings_charge_limit_unsupported
            LimitState.FAILED -> R.string.settings_charge_limit_failed
            LimitState.OK, null -> null
        }
        if (text == null) {
            hint.visibility = View.GONE
        } else {
            hint.setText(text)
            hint.visibility = View.VISIBLE
        }
    }

    private fun renderSaver() {
        val state = SaverStateStore.read(this)
        val old = state?.extreme == ExtremeSupport.OLD_MODULE
        show(R.id.saver_old_module, old)
        findViewById<Switch>(R.id.saver).isEnabled = !old
        findViewById<Spinner>(R.id.saver_at).isEnabled = !old && settings.saverEnabled
        findViewById<Switch>(R.id.extreme).isEnabled = !old
        findViewById<Spinner>(R.id.extreme_at).isEnabled = !old && settings.extremeEnabled

        val unsupported = state?.extreme == ExtremeSupport.UNSUPPORTED
        show(R.id.extreme_unsupported, unsupported)
        show(R.id.extreme_section, !unsupported)
        show(R.id.extreme_app_missing, state?.extreme == ExtremeSupport.APP_MISSING)

        show(R.id.extreme_now, !unsupported)
        renderNow(saverControl(state, plugged, request.answerTo(Mode.SAVER)), R.id.saver_now, R.id.saver_now_hint)
        renderNow(extremeControl(state, plugged, request.answerTo(Mode.EXTREME)), R.id.extreme_now, R.id.extreme_now_hint)
    }

    private fun renderNow(c: ModeControl, switchId: Int, hintId: Int) {
        val now = findViewById<Switch>(switchId)
        now.isEnabled = c.enabled
        // While the script is working the switch stays where the user put it, then it shows the real state.
        rendering = true
        if (c.hint != ModeHint.WAITING) now.isChecked = c.on
        rendering = false
        val hint = when (c.hint) {
            ModeHint.PLUGGED_IN -> R.string.hint_plugged_in
            ModeHint.IN_EXTREME -> R.string.hint_in_extreme
            ModeHint.WAITING -> R.string.hint_waiting
            ModeHint.NO_ANSWER -> R.string.hint_no_answer
            // these three have their own line on this screen
            ModeHint.OLD_MODULE, ModeHint.UNSUPPORTED, ModeHint.APP_MISSING, null -> null
        }
        show(hintId, hint != null)
        if (hint != null) findViewById<TextView>(hintId).setText(hint)
    }

    private fun show(id: Int, visible: Boolean) {
        findViewById<View>(id).visibility = if (visible) View.VISIBLE else View.GONE
    }

    private fun save(change: (Settings) -> Settings) {
        settings = SettingsStore.update(this, change)
    }

    private fun adapter(items: List<String>) =
        ArrayAdapter(this, android.R.layout.simple_spinner_item, items).apply {
            setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item)
        }

    private fun onSelected(action: (Int) -> Unit) = object : AdapterView.OnItemSelectedListener {
        override fun onItemSelected(parent: AdapterView<*>?, view: View?, position: Int, id: Long) = action(position)
        override fun onNothingSelected(parent: AdapterView<*>?) = Unit
    }

    /** Android's per-app language page; ROMs without it get the app details instead. */
    private fun openLanguageSettings() {
        val uri = Uri.fromParts("package", packageName, null)
        try {
            startActivity(Intent(SystemSettings.ACTION_APP_LOCALE_SETTINGS, uri))
        } catch (e: ActivityNotFoundException) {
            startActivity(Intent(SystemSettings.ACTION_APPLICATION_DETAILS_SETTINGS, uri))
        }
    }
}
