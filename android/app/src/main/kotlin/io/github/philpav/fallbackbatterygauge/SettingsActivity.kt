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
import android.os.Handler
import android.os.Looper
import android.view.View
import android.widget.AdapterView
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.CompoundButton
import android.widget.Spinner
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import android.provider.Settings as SystemSettings

/** The app's only screen (opened from the app icon): charge limit, gentle charging, shutdown, power saving and language. */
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

    // v11: the switch for gentle charging shows what the user wants, the line below it what the script reports.
    private val handler = Handler(Looper.getMainLooper())
    private var gentleLate = false
    private var gentleHeard = false
    private val gentleTimeout = Runnable {
        gentleLate = true
        renderGentle()
    }
    private val statusArrived: () -> Unit = {
        gentleHeard = true
        renderGentle()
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

        val gentle = findViewById<Switch>(R.id.gentle)
        gentle.isChecked = settings.gentleEnabled
        gentle.setOnCheckedChangeListener { button, on ->
            if (on) {
                wantGentle(true)
            } else if (settings.gentleEnabled) {
                // Without it a fast charger can push the battery voltage too high.
                askBeforeTurningOff(button, R.string.gentle_off_dialog) { wantGentle(false) }
            }
        }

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
                // Without it the phone runs until it cuts out hard.
                askBeforeTurningOff(button, R.string.shutdown_off_dialog) {
                    save { it.copy(shutdownEnabled = false) }
                    shutdownAt.isEnabled = false
                }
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
        StatusListeners.add(statusArrived)
        waitForGentle()
    }

    override fun onStop() {
        unregisterReceiver(battery)
        request.stop()
        StatusListeners.remove(statusArrived)
        handler.removeCallbacks(gentleTimeout)
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        renderSaver()
        renderGentle()
        // Writing the file wakes the script. Back from Google's list? It looks at the list again right away. And for gentle charging it
        // always answers, so the line below that switch shows whether the module still runs.
        if (SaverStateStore.read(this)?.extreme == ExtremeSupport.APP_MISSING || GentleStateStore.read(this) != null) {
            SettingsStore.write(this, SettingsStore.read(this))
        }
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

    private fun wantGentle(on: Boolean) {
        // A cancelled dialog puts the switch back; nothing has changed then.
        if (settings.gentleEnabled == on) return
        save { it.copy(gentleEnabled = on) }
        waitForGentle()
        renderGentle()
    }

    /** From now on the helper has the usual time to do what the switch says, before the line calls it "not responding". */
    private fun waitForGentle() {
        gentleLate = false
        gentleHeard = false
        handler.removeCallbacks(gentleTimeout)
        handler.postDelayed(gentleTimeout, ANSWER_TIMEOUT_MS)
    }

    private fun renderGentle() {
        val report = GentleStateStore.read(this)
        show(R.id.gentle_section, report != null)
        if (report == null) return
        val line = gentleLine(settings.gentleEnabled, report.stateIn(GentleStateStore.bootCount(this)), gentleLate, gentleHeard)
        show(R.id.gentle_state, !line.problem)
        show(R.id.gentle_problem, line.problem)
        findViewById<TextView>(if (line.problem) R.id.gentle_problem else R.id.gentle_state).setText(line.text())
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
        val hint = c.switchHint()
        show(hintId, hint != null)
        if (hint != null) findViewById<TextView>(hintId).setText(hint)
    }

    private fun show(id: Int, visible: Boolean) {
        findViewById<View>(id).visibility = if (visible) View.VISIBLE else View.GONE
    }

    /** For switches that protect the battery. */
    private fun askBeforeTurningOff(switch: CompoundButton, question: Int, turnOff: () -> Unit) {
        val revert = { switch.isChecked = true }
        AlertDialog.Builder(this)
            .setMessage(question)
            .setPositiveButton(R.string.off_confirm) { _, _ -> turnOff() }
            .setNegativeButton(R.string.off_cancel) { _, _ -> revert() }
            .setOnCancelListener { revert() }
            .show()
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
