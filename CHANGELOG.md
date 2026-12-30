# Changelog

All notable changes to this module are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/);
versions are the module's `versionCode`.

## [11] - unreleased

### Added
- A clear message at fast chargers. When the phone cannot read the battery, some
  of them only push the voltage up and hardly charge. The app then says „fast
  charger not charging properly“ and advises a plain charger or a computer.
  Until now it said „charge limit reached“ at about 70 %, or advised to re-plug
  the cable.
- Gentle charging at fast chargers, for devices with a helper script that is not
  part of this module: a switch in the app, and below it whether it is active
  and fits the ROM. On other devices nothing of this appears. The README
  describes the interface.
- `charging.log` notes when the voltage jumps at a fast charger.

### Changed
- A charge current capped by another tool counts as charging, now also with the
  switch of LineageOS-based kernels, which reads `0` then. Until now, with the
  charge limit on, the module took it for a pause and lifted the cap at every
  reading.
- Warnings can be expanded: what to do does not always fit on one line.

## [10] - 2026-12-30

### Added
- Battery Saver by hand: the switch „Battery Saver now“ turns it on at any
  level, until you turn it off or the phone charges. It goes on after a restart
  of the phone, and extreme mode can run on top of it.
- Extreme mode now also stops paused apps that are exempt from battery
  optimization: they lose the exemption while it runs and get it back
  afterwards. Until now such an app could go on running its jobs in deep sleep
  and keep the phone awake. Apps on Google's list of essential apps keep their
  exemption.
- A long press on the tile „Extreme mode“ opens Google's list of essential apps.
  Until now it led to Android's app info.

### Changed
- „Save power automatically“ is now called „Battery Saver automatically“, and
  the settings explain what it does. They also say that extreme mode always
  includes it, which is nothing new. The notification uses the same name.
- If you turn off Battery Saver with Android's own switch, the automatic pauses
  until the next charge only if it was saving already or would start at this
  level. Otherwise saving still starts by itself later. Until now it always
  paused.
- If you switch an automatic on or give it another level during such a pause,
  its pause ends at once.
- `stop.sh` can take up to 8 seconds longer: Android saves a returned exemption
  only 5 seconds later, and the script waits for that.

### Fixed
- A setting changed right after the display had started could stay unnoticed
  until the next reading, up to a minute later.
- After you had turned saving off by hand, the automatic could stay off for a
  whole discharge: the module does not see the phone charge wirelessly or while
  it is switched off. Now the level ends the pause, too.

## [9] - 2026-12-28

### Added
- Power saving below a level you choose (off by default, 5–50 %): Android's
  battery saver, CPU clock at most 1.56/1.65/1.71 GHz and a screen timeout of
  at most 30 seconds. It ends 10 points above the threshold or as soon as the
  phone really charges. Android cannot do this itself with an unreadable
  battery, because it always sees 60 %.
- Extreme mode: Google's Extreme Battery Saver below a second level (off by
  default) or by hand at any time, with a switch in the settings and a quick
  settings tile. Needs a ROM with `com.google.android.flipendo`.
- The module makes sure that it never pauses its own app: without it on the
  list of essential apps, extreme mode stays off and the app says why.
- The stage in effect is shown in the notification's second line.
- The script reacts as soon as the app saves the settings, instead of at the
  next reading. Such a wake-up is not a reading: counters and `log.csv` do not
  change.

### Fixed
- After a pause of the charge limit the battery could stay without current, even
  after re-plugging the cable, although `charging_enabled` read `1` (found on
  2026-12-27; all versions since v6). The LineageOS driver passes the current on
  to the charger firmware before it clears its own restriction, so the first `1`
  after a `0` sends 0 A again. The module now writes `1` twice. The switches of
  the stock kernel are not affected.
- The charging check also notices when the cable only powers the phone and
  nothing reaches the battery. If the charge limit is on, the release is sent
  again after 2 readings; after 5 readings the known warning follows.
- A connected cable no longer counts as charging while the battery runs down.
  With a weak source (0.45 A, less than the phone used) the module neither
  warned nor shut down; on 2026-12-20 the cell fell to 2.65 V. Now it warns
  „Battery empty despite the cable“ and shuts down. The status says „plugged
  in, NOT charging“ in that case, and the load correction follows the direction
  of the battery current.
- The watchdog counts missed signs of life instead of comparing clock times. In
  deep sleep the clock runs on while both scripts sleep, so a healthy display
  could look like a hanging one.
- `stop.sh` waits until the display has really ended.
- README: re-plugging the cable was not what ended the charging failure of
  2026-12-01; another power source was.

### Changed
- `guard.sh` also undoes power saving if the display dies or hangs. If the
  display is gone, it then removes the notification instead of leaving the last
  number there.
- Leftovers of a power saving stage are undone after a restart, too, even if the
  module has been disabled or removed (one-time script in `service.d`).
- Protocol: every status carries `--es saver off|on|extreme` and
  `--es extreme ok|unsupported|app_missing`; new warning reason `empty_weak`,
  new hint reason `extreme_app_missing`.
- `device-test.sh` runs all suites at the same time in their own directory
  (about 40 seconds) and leaves the live display and the phone's settings
  alone; `--app` adds the tests of the installed app.

### Compatibility
- Module v9 with app v8: power saving stays off, and the new warning appears
  as „almost empty“. Module v8 with app v9: the settings ask for a module
  update. Update both together.

## [8] - 2026-12-05

### Added
- Charge limit on kernels without the LineageOS switch: the module now also
  uses `restrict_chg` and `restrict_cur` of the Qualcomm charger driver, which
  Motorola's stock kernel has. Both variants set the charger firmware's
  charge current to zero. The module detects the variant at start. With the
  limit off it writes the stock switches only to release them when they are
  in the paused state (`restrict_chg` 1, `restrict_cur` 0), at start, stop and
  boot.
- Self-check: after pausing, the module checks that the battery really stops
  charging. If more than 200 mA still flow into the battery in two readings
  in a row, or the switch cannot be set twice in a row, it enables charging
  again and turns the limit off until it is switched off, a minute passes,
  and it is switched on again. If even releasing fails, it keeps retrying
  every minute and starts the watchdog.
- Hints (en/de/zh-CN): „Charge limit not available on this device“ when the
  kernel has no charging switch, and „Charge limit not working: charging did
  not stop“ when the self-check fails. They appear as a notification with
  sound while the limit is on, and on the settings screen under the switch.
- The installer prints which charging switch it found.

### Changed
- Protocol: every status carries `--es limit ok|unsupported|failed`; hints
  use the new kind `notice` (`--es reason limit_unsupported|limit_failed`).
- `guard.sh` takes the switch variant:
  `guard.sh <variant> <dir> <pidfile> [restrict_cur]`. The v7 call
  `guard.sh <switch> <pidfile>` still works.

### Tested
- On the Edge+ 2023 with Motorola's stock ROM (Android 16, WildKernel r23 with
  the stock charger driver), 2026-12-05: with the limit at ≈80 % the module
  paused at 4.18 V and the battery current fell from 2.5 A to 0 while the
  phone kept running from USB; after switching the limit to ≈90 % with the
  cable still connected, it released and 2.5 A flowed again within 3 seconds.
- Note for this battery: after a pause above about 4.25 V the charger itself
  reports "Over voltage" and does not resume until the voltage drops or the
  cable is reconnected. That is the charger's behaviour with the unreadable
  fuel gauge, not the module's.

### Compatibility
- App v7 ignores the new hints, and module v7 with app v8 shows none: update
  the module and the app together.

## [7] - 2026-12-01

### Added
- Charging check: if a cable is connected but less than 50 mA flow in for
  five readings in a row while the battery is below 4.20 V (about 80 %) and
  the charge limit has not paused charging, the
  module warns „Charging not working: re-plug the cable“ (en/de/zh-CN) and
  repeats every 30 readings. Found on 2026-12-01: 72 minutes at a wall charger
  with Android reporting "Charging" but no current; re-plugging fixed it.
- `charging.log`: one diagnostic line per case (charger type, USB voltage,
  input current limit, moisture detection, health, status, switch) and an end
  line; it is only appended to and survives restarts.

### Changed
- README: the charging switch description is more precise; the Chinese
  README mentions the wireless-charging limitation.

### Compatibility
- App v6 shows the new warning as „almost empty“: update the module and the
  app together.

### Known limitations
- The charge limit does not work on Motorola's stock ROM (found on
  2026-12-04, Android 16, `W1TRS36H.56-13-1-5`). Its kernel lacks the switch
  `/sys/class/qcom-battery/charging_enabled`, which LineageOS-based ROMs such
  as EvolutionX have. The setting then has no effect. The display, the
  warnings and the shutdown work on the stock ROM.

## [6] - 2026-11-30

### Added
- Texts in English, German and Simplified Chinese. The app follows the phone
  language; the app icon opens a settings screen with a link to Android's
  per-app language page. App name: „Fallback Battery Gauge“, „Akkuanzeige“,
  „电量估算“. The Chinese texts are not yet reviewed by a native speaker.
- Settings screen (tap the app icon):
  - Charge limit, off by default: stops charging at ≈80/85/90/95 %
    (4.18–4.385 V) via `/sys/class/qcom-battery/charging_enabled` and
    resumes 100 mV below. Charging is always re-enabled on unplug, below
    3.70 V, after a failed reading, when the limit is turned off, and when
    the display starts or stops, at boot and on uninstall.
  - Shutdown on/off (asks before turning off) and shutdown voltage
    3.30–3.50 V. With the shutdown off the module warns every 10 minutes
    instead.
  - The settings live in device-protected storage (`settings.conf`), so the
    script reads them before the first unlock.
- `guard.sh`: a watchdog that re-enables charging if the display stops
  while the charge limit has paused charging: at its next check if the display
  process is gone, or after three checks in a row with a stale heartbeat
  (a single late heartbeat after deep sleep does not count). It logs to
  `guard.log`.
- Install check (`customize.sh`): aborts on devices without the PM8550B
  PMIC channels, with a message in English and Chinese.
- `updateJson`: the root manager reports new releases.
- Chinese README (`README.zh-CN.md`); README sections on settings, supported
  devices, language and a disclaimer.

### Changed
- One notification for status and warnings. With two, Android 17 grouped
  them and showed the app icon instead of the number exactly when the battery
  was low (found 2026-11-30). A warning now takes over the notification with
  sound and keeps the number.
- The shutdown follows the unsmoothed, load-corrected voltage, two readings
  in a row, instead of the 5-minute average. On 2026-11-30 the average reacted
  2–3 minutes late under heavy load, with the cell at 3.03 V.
- Protocol 2 between script and app: the script sends numbers and codes
  (`pct`, `mv`, `cable`, `reason`), the app writes the texts.
- Console messages (`akkuanzeige.out`, `start.sh`, `stop.sh`, `--once`) are
  in English.
- Module name and description in English, author `philpav`.

### Compatibility
- App v6 still shows messages from module v5. App v5 with module v6 shows
  the number but no text: update both.

## [5] - 2026-11-29

### Added
- Companion app „Akkuanzeige“ (`io.github.philpav.fallbackbatterygauge`). It
  shows the estimate as a number in the status bar icon, like Battery Guru,
  with `?` for a failed reading. It also posts the status and warning
  notifications in two channels, „Akkustand“ (silent) and „Warnungen“
  (with sound).
  - Only root can send it updates (signature-level permission). Its receiver
    is direct-boot aware, so updates can arrive before the first unlock
    after a reboot.
  - If updates stop, the status notification disappears after 90 minutes
    instead of freezing.
  - Warnings show `!` in the status bar instead of a number. They disappear
    after 15 minutes unless they are repeated (every 10 minutes below 10 %).
  - The status channel has default importance without sound, as in Battery
    Guru. Android hides the status bar icons of silent notifications when
    "hide silent notifications in status bar" is on.
- The release now also contains the signed APK. Module and app share one
  version.

### Removed
- The dependency on Termux and termux-api. The module now talks to the app
  through `am broadcast`. Without the app, warnings still vibrate and the
  shutdown still works.

## [4] - 2026-11-29

### Added
- Clean shutdown when the battery is empty. If the smoothed cell voltage is
  at or below 3.40 V and the phone is not charging, the module warns and
  vibrates, then shuts down one cycle later (`svc power shutdown`). Plugging
  in a charger that actually charges within that minute cancels the shutdown.
  Reason: with an unreadable fuel gauge Android never shuts down by itself.
  In the discharge test the phone ran down to about 2.8 V and then cut out
  hard. Below 3.40 V only about 2 % (about 10 minutes) were left.
- Build script, device test runner, CI (ShellCheck, unit tests under mksh,
  busybox ash, dash and bash) and tagged releases.

### Changed
- Voltage-to-percent table measured on this cell. It comes from a full
  discharge on 2026-11-29: full at 00:09, 3.40 V at 17:55, about 4556 mAh.
  The old table read too low in the middle (49 % at a real 60 %) and too high
  at the bottom (10 % at a real 6 %).
- The regular low-battery warnings are suppressed while a shutdown is pending.

## [3] - 2026-11-28

### Fixed
- The display no longer retires itself by mistake when the real voltage is
  close to 4.20 V. That is Android's fixed fallback value (4200 mV) for the
  unreadable battery.

## [2] - 2026-11-28

### Fixed
- The module never calls `su` with an empty or system UID: before the first
  unlock and without Termux it does nothing.
- Self-retirement only happens when Android reports the same voltage as the
  PMIC (within 100 mV) three times in a row.
- Readings that are physically impossible (outside 2.5–4.7 V, or above 10 A)
  count as failed measurements.

## [1] - 2026-11-28

### Added
- First version: estimates the charge level from the real cell voltage of
  the PMIC, corrected for load (R = 45 mΩ). It shows the estimate as a silent,
  ongoing Termux notification, updated every minute, with a warning and
  vibration below 20 % and repeated warnings below 10 %. It writes a CSV log
  and starts at boot through `service.sh`.
