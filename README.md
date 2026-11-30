# Fallback Battery Gauge

A KernelSU module (tested with BakaSU) and a small companion app that
estimate the battery charge level when the phone **cannot read the battery's
fuel gauge**. This typically happens after fitting an aftermarket battery. The
estimate appears as a number in the status bar, and the module shuts the
phone down cleanly when the battery is empty.

Module ID on the device: `akkuanzeige`. App: „Akkuanzeige“
(`io.github.philpav.fallbackbatterygauge`). The user-facing texts are in
German.

## Why

With an aftermarket battery whose gauge chip cannot be read, Android shows
fixed fallback values: 60 %, 4200 mV, 100 mA. As a result:

- you never know whether you need to charge;
- Android never shuts down at 0 %. The phone runs until the hardware cuts out
  at about 2.8 V, which is a hard power loss and a deep discharge every time.

The real cell voltage and current are still readable from the PMIC. This
module turns them into a usable estimate.

## What it does

- **Estimate**: every minute, from the real cell voltage and current (see
  [How the estimate works](#how-the-estimate-works)).
- **Status bar and notification**:
  - The companion app draws the estimate as the status bar icon (`70`; `?`
    for a failed reading).
  - Its silent, ongoing notification is updated every minute. The first line
    is `Akku ca. 70 % · kein Laden nötig`. The second line has the voltage,
    the cable state (`lädt`, `Kabel steckt, lädt NICHT` or `kein Kabel`) and
    the time of the reading.
  - If the script stops sending, the notification disappears after
    90 minutes instead of showing a frozen number.
- **Warnings** (with sound and vibration, `!` in the status bar): once below
  20 %, then every 10 minutes below 10 %. A warning disappears after
  15 minutes unless it is repeated.
- **Clean shutdown**:
  - Triggers when the smoothed voltage is at or below 3.40 V and the phone is
    not charging.
  - First a warning, one minute later `svc power shutdown`.
  - Plugging in a charger that actually charges cancels it.
- **Log**: one CSV line per reading in `/data/local/tmp/akkuanzeige/log.csv`.
- **Self-retirement**: when Android reports real battery readings again (for
  example after a readable battery is fitted), the module removes its
  notifications and exits.

It never writes to Android's battery values or to the charger. The status bar
keeps showing Android's (wrong) value.

## How the estimate works

Normally Android gets the charge level from the battery pack itself: the
fuel gauge and ID chip on the pack's circuit board count the charge that
flows in and out and know the capacity. When the phone cannot read that chip,
Android falls back to fixed values.

The phone's own power management IC (PMIC, PM8550B on the main board)
measures the cell voltage and current at the battery connector, independently
of the pack's chip. With root, these readings are plain files under
`/sys/bus/iio/devices/iio:device0/`. The module turns them into an estimate:

```
PMIC ──(sysfs, root)──▶ akkuanzeige.sh ──(am broadcast)──▶ app ──▶ status bar icon + notification
                        every 60 s
                        ├─ warnings (vibration)
                        └─ clean shutdown at 3.40 V
```

The app only displays the result. All measuring and computing happens in the
shell script (`module/files/akkuanzeige.sh`, logic in `akku_lib.sh`). Every
60 seconds it:

1. **Reads** the cell voltage (`in_voltage_pm8550b_vbat_sns_qbg_input`), the
   battery current (`in_current_pm8550b_ichg_fb_input`) and the charger input
   current (`in_current_pm8550b_iin_fb_input`). From
   `/sys/class/power_supply` it reads whether a cable is connected and
   Android's charge status. A value outside 2.5–4.7 V, or a current of 10 A
   or more, counts as a failed reading and shows `?`.
2. **Corrects for the load.** Under load the voltage at the terminals sags;
   while charging it rises. The script estimates the open-circuit voltage as
   V + I·R when discharging and V − I·R when charging. R = 45 mΩ is the
   cell's internal resistance, measured from load steps. At a 2 A load the
   sag is 90 mV, which would otherwise read about 15–20 points too low. The
   phone counts as charging only when a cable is connected, Android reports
   `Charging` and more than 100 mA flow in.
3. **Smooths** by averaging the last 5 corrected values, so the number does
   not jump with every load change.
4. **Looks up** the percentage in a voltage table (`AKKU_TABLE`) and
   interpolates linearly between its points. The table comes from a full
   discharge of the actual cell: from full to 3.40 V it delivered 4556 mAh.
   0 % is the shutdown voltage, not an empty cell.

   | Voltage  | 4.47 V | 4.18 V | 3.93 V | 3.82 V | 3.74 V | 3.40 V |
   |----------|--------|--------|--------|--------|--------|--------|
   | Estimate | 100 %  | 80 %   | 60 %   | 40 %   | 20 %   | 0 %    |

5. **Rounds** to 5 %, writes a line to `log.csv` and sends the result to the
   app, which draws the number as the status bar icon:

   ```sh
   am broadcast -f 0x20 -n io.github.philpav.fallbackbatterygauge/.UpdateReceiver \
     -a io.github.philpav.fallbackbatterygauge.UPDATE \
     --es kind status --ei pct 70 --es title "Akku ca. 70 % · …" --es text "3,98 V · …"
   ```

### Accuracy

A real fuel gauge counts charge and accounts for temperature and ageing. This
estimate only looks at the voltage, so expect about ±5–10 %.

- Between 3.78 and 3.87 V the curve is flat: 10 mV there is about 2–2.5 %.
- While charging, the charge current pushes the voltage up by more than the
  I·R term covers, so the number can run ahead. It settles about 5 minutes
  after unplugging, once the average has refreshed.
- In the cold the internal resistance rises and the voltage under load drops
  further, so the estimate reads low.
- The table was measured on one cell at about 28–30 °C. An older or different
  cell follows a different curve.

## Requirements

- Root with a KernelSU-compatible manager (developed on BakaSU).
- The companion app „Akkuanzeige“ (`fallback-battery-gauge-app-v<N>.apk` in
  each release), with permission to post notifications. Without it the
  module still vibrates for warnings and still shuts down; it just shows
  nothing. Termux is not needed any more (it was until v4).
- A Qualcomm PMIC with these IIO channels:
  `/sys/bus/iio/devices/iio:device0/in_voltage_pm8550b_vbat_sns_qbg_input`,
  `in_current_pm8550b_ichg_fb_input` and `in_current_pm8550b_iin_fb_input`.

Developed and tested on a Motorola Edge+ 2023 (`rtwo`, SM8550 / PM8550B)
running EvolutionX (Android 17). Other devices need other channel names and,
above all, their own voltage table.

## Install

1. Download `fallback-battery-gauge-v<N>.zip` and
   `fallback-battery-gauge-app-v<N>.apk` from the [Releases](../../releases)
   page.
2. Install the zip in the root manager and the APK as a normal app, then
   allow the app to post notifications. Reboot.
   - With `adb` and root, `sh scripts/install-device.sh [apk]` does both and
     grants the permission.
   - Without an APK argument, it takes the APK from the branch's latest
     successful CI run.

The app receives updates only from root (signature-level permission). Its
receiver is direct-boot aware, so updates can arrive before the first
unlock after a reboot.

Release APKs are signed with the certificate whose SHA-256 fingerprint is
`20:D9:A5:E0:BE:4C:33:A0:16:08:39:ED:54:DC:40:34:E3:13:72:0D:FD:67:BB:A4:5A:96:38:CC:C3:89:A5:29`.
Updates install over an older version only with the same key.

Uninstall the module in the root manager (`uninstall.sh` stops the display)
and the app like any app. The log stays in `/data/local/tmp/akkuanzeige/`
until you delete it.

## FAQ

**Does it fix Android's own battery percentage?**
No. Android keeps its fixed fallback value (for example 60 %), so the status
bar shows two values: Android's battery icon and the app's number. Trust the
number. The module never writes to Android's battery values. Setting them
with `dumpsys battery set level` was ruled out: Android would then stop
updating the charge state itself, and if the script died, the value would
freeze.

**Why 5 % steps?**
The estimate is accurate to about ±5–10 %. Finer steps would suggest more
precision than there is.

**Does it drain the battery?**
It reads a few files once a minute and holds no wakelock, so the phone still
goes into deep sleep normally.

**Why is the time in the notification sometimes old?**
Without a wakelock the loop pauses while the phone is in deep sleep. The time
in the second line is the time of the last reading. The longest gap seen in
testing was 57 minutes. If nothing arrives for 90 minutes, the notification
disappears rather than showing a stale number.

**Does it work before the first unlock after a reboot?**
Yes. The module starts the display about 20 seconds after boot completes,
and the app's receiver is direct-boot aware.

**Can it shut the phone down while charging?**
No. It shuts down only when the smoothed voltage is at or below 3.40 V and
the phone is not charging. Plugging in a charger within the minute after the
warning cancels the shutdown, as long as more than 100 mA actually flow in.

**Why shut down at 3.40 V?**
Below 3.40 V only about 2 % (around 10 minutes) are left. Without the
shutdown the phone runs until the hardware cuts out at about 2.8 V, which is
a hard power loss and a deep discharge every time.

**Do I need the app?**
For the display, yes. Without it the module still vibrates for warnings and
still shuts down, but shows nothing.

**Can another app send fake numbers?**
No. The app's receiver requires a signature-level permission. Root passes
every permission check; other apps and the ADB shell (UID 2000) do not.

**What happens when a battery the phone can read is fitted?**
Once Android reports the same voltage as the PMIC (within 100 mV, and not the
fixed 4200 mV) for three readings in a row, the module removes its
notifications and exits. It starts again at every boot and retires again
within a few minutes, so uninstall it then.

**Does it work on other phones?**
Only with the same IIO channels and a voltage table measured on that cell.
See [Adapting to another cell](#adapting-to-another-cell).

## Troubleshooting

Run these commands as root on the phone (for example `adb shell`, then `su`).
All files of the display are in `/data/local/tmp/akkuanzeige/`.

```sh
cd /data/local/tmp/akkuanzeige
cat akkuanzeige.out service.out   # start messages and errors
tail -3 log.csv                   # the last readings, one per minute
sh akkuanzeige.sh --once          # take one reading and print it instead of sending it
sh stop.sh; sh start.sh           # restart the display
```

**No number in the status bar**
- The last line of `log.csv` is older than a few minutes: the script is not
  running. Restart it. If the start fails, `start.sh` prints the error.
- `akkuanzeige.out` says `App io.github.philpav.fallbackbatterygauge fehlt`:
  the app is not installed.
- Notifications of „Akkuanzeige“ are blocked: allow them in the app's
  settings, or run
  `pm grant io.github.philpav.fallbackbatterygauge android.permission.POST_NOTIFICATIONS`.
  Android can revoke permissions of apps that are never opened;
  `appops set io.github.philpav.fallbackbatterygauge AUTO_REVOKE_PERMISSIONS_IF_UNUSED ignore`
  prevents that. `scripts/install-app.sh` does both.
- The notification is there, but the icon is not: the channel „Akkustand“ was
  set to silent. Android hides the icons of silent notifications when "Hide
  silent notifications in status bar" is on. Set the channel back to
  "Default" (app settings → Notifications → Akkustand).
- With many notification icons, Android may collapse them into a dot.

**The icon shows `?`**
A reading failed: a channel could not be read or gave an impossible value.
Check that the channels exist and are readable as root, for example
`cat /sys/bus/iio/devices/iio:device0/in_voltage_pm8550b_vbat_sns_qbg_input`.
On other devices the channel names differ (see [Requirements](#requirements)).

**The number seems wrong**
- Compare the voltage in the second line with the table in
  [How the estimate works](#how-the-estimate-works).
- While charging the number runs ahead. Check again about 5 minutes after
  unplugging.
- After a big change in load, the average needs about 5 minutes to settle.
- If it is off all the time, measure a table for your cell (see
  [Adapting to another cell](#adapting-to-another-cell)).

**`Kabel steckt, lädt NICHT` (cable connected, not charging)**
A cable is detected, but less than 100 mA flow in. With an unreadable
battery the charger can stop and start by itself; on the Edge+ 2023 it
reports "Over voltage" while it stops. The `iin_ma` column of `log.csv` shows
the input current over time.

**The phone switched off unexpectedly**
After restarting, look at the last lines of `log.csv`.
- `avg_mv` reached 3400 or less: the module shut the phone down, after a
  warning one minute earlier.
- The log ends above 3400 mV: something else switched the phone off, or the
  hardware cut out before the next reading (see [Limitations](#limitations)).

**The display stopped by itself**
If `akkuanzeige.out` ends with `Akku wieder lesbar – Anzeige beendet`, Android
reported real readings (see the FAQ). If the battery is still unreadable,
restart the display.

**Nothing happens after installing the module**
The module starts the display about 20 seconds after boot, so reboot first.
`service.out` then shows the result of the start.

**App update fails with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`**
The installed app was signed with a different key, for example a debug
build. Uninstall it and install the release APK; its certificate fingerprint
is listed under [Install](#install).

## Adapting to another cell

The voltage table (`AKKU_TABLE`), the internal resistance (`R_MOHM`) and the
shutdown voltage (`SHUTDOWN_MV`) are set at the top of
`module/files/akku_lib.sh`. The table in v4 comes from one full discharge at
about 28–30 °C with mixed use: charge to full, unplug, run until the phone
cuts out, then count the charge in `log.csv`. For the expected accuracy, see
[Accuracy](#accuracy).

## Layout

```
module/            contents of the installable zip
  module.prop
  service.sh       copies the scripts to /data/local/tmp/akkuanzeige at boot and starts the display
  uninstall.sh
  files/
    akku_lib.sh    the logic (integer only), unit-tested
    akkuanzeige.sh measure → estimate → notify loop (60 s)
    start.sh / stop.sh
android/           the companion app (Kotlin, no UI, no internet)
  app/src/main/…   UpdateReceiver (root-only), Notifier (number icon), Update (display model)
  app/src/test/…   unit tests of the display model, run in CI
tests/
  akku_test.sh        unit tests, run on the device and in CI
  app_test.sh         the app on the phone: delivery, root-only, icon, umlauts
  akkuanzeige_test.sh integration tests with fake sysfs, device only
  check_*.sh          stop and boot checks, device only
scripts/
  build.sh            reproducible module zip into dist/
  device-test.sh      runs all tests on the phone via adb
  install-device.sh   builds and installs the module via ksud, then the app
  install-app.sh      installs the app (APK from CI) and grants notifications
```

## Tests

```sh
AKKU_DIR=module/files sh tests/akku_test.sh   # unit tests, any POSIX shell with `local`
sh scripts/device-test.sh                     # full suite on a rooted phone (adb)
```

`device-test.sh` pushes the scripts into the live directory, stops and
restarts the display, and briefly posts test notifications. The integration
tests replace `svc`, `cmd`, `am` and `pm` with fakes, so they never shut the
phone down. The app must be installed (`sh scripts/install-app.sh`).

CI runs:
- ShellCheck;
- the unit tests under mksh (Android's `/system/bin/sh`), busybox ash, dash
  and bash;
- the app's unit tests and a signed release build (APK as artifact
  `app-apk`).

The app builds only in CI (JDK 21, Gradle wrapper, Android SDK 37); no
local Android toolchain is needed. A pushed tag `v<versionCode>` builds the
module zip and the signed APK and publishes a release with SHA-256 checksums.
Module and app share one version: the app reads it from
`module/module.prop`.

## Limitations

- The script does not hold a wakelock. In deep sleep, readings and therefore
  the shutdown can come late. Idle drain is low, so this mostly matters
  little.
- Wireless charging is treated as "no cable".
- This is a stopgap until a battery the phone can read is fitted.

## Kurzfassung (Deutsch)

Das Modul schätzt den Akkustand aus der echten Akkuspannung, wenn das Handy
den Ladestand eines Nachbau-Akkus nicht lesen kann. Die kleine App
„Akkuanzeige“ zeigt die Schätzung als Zahl in der Statusleiste und als stille
Benachrichtigung. Unter 20 % warnt das Modul, bei 3,40 V fährt es das Handy
sauber herunter. Ohne Modul läuft das Handy bis etwa 2,8 V und geht dann hart
aus. Termux wird seit v5 nicht mehr gebraucht.

Wie die Schätzung entsteht, die häufigen Fragen und die Fehlersuche stehen
oben in den englischen Abschnitten „How the estimate works“, „FAQ“ und
„Troubleshooting“.

## License

[MIT](LICENSE)
