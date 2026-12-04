package io.github.philpav.fallbackbatterygauge

import android.app.Activity
import android.app.AlertDialog
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.AdapterView
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.Spinner
import android.widget.Switch
import android.widget.TextView
import android.provider.Settings as SystemSettings

/** The app's only screen (opened from the app icon): charge limit, shutdown and language. */
class SettingsActivity : Activity() {
    private lateinit var settings: Settings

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
            save(settings.copy(chargeLimitEnabled = on))
            limitAt.isEnabled = on
        }
        limitAt.onItemSelectedListener = onSelected { save(settings.copy(chargeLimitMv = CHARGE_LIMIT_OPTIONS[it].first)) }

        val shutdown = findViewById<Switch>(R.id.shutdown)
        val shutdownAt = findViewById<Spinner>(R.id.shutdown_at)
        shutdownAt.adapter = adapter(SHUTDOWN_OPTIONS_MV.map { formatVolt(it, sep) })
        shutdownAt.setSelection(SHUTDOWN_OPTIONS_MV.indexOf(settings.shutdownMv).coerceAtLeast(0), false)
        shutdown.isChecked = settings.shutdownEnabled
        shutdownAt.isEnabled = settings.shutdownEnabled
        shutdown.setOnCheckedChangeListener { button, on ->
            if (on) {
                save(settings.copy(shutdownEnabled = true))
                shutdownAt.isEnabled = true
            } else if (settings.shutdownEnabled) {
                // Turning it off lets the phone run until it cuts out hard: ask first.
                val revert = { button.isChecked = true }
                AlertDialog.Builder(this)
                    .setMessage(R.string.shutdown_off_dialog)
                    .setPositiveButton(R.string.shutdown_off_confirm) { _, _ ->
                        save(settings.copy(shutdownEnabled = false))
                        shutdownAt.isEnabled = false
                    }
                    .setNegativeButton(R.string.shutdown_off_cancel) { _, _ -> revert() }
                    .setOnCancelListener { revert() }
                    .show()
            }
        }
        shutdownAt.onItemSelectedListener = onSelected { save(settings.copy(shutdownMv = SHUTDOWN_OPTIONS_MV[it])) }

        findViewById<Button>(R.id.language).setOnClickListener { openLanguageSettings() }
    }

    override fun onResume() {
        super.onResume()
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

    private fun save(s: Settings) {
        if (s == settings) return
        settings = s
        SettingsStore.write(this, s)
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
