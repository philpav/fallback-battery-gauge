# Fallback Battery Gauge

[中文说明](README.zh-CN.md) · [Kurzfassung (Deutsch)](#kurzfassung-deutsch)

A KernelSU module (tested with BakaSU) and a small companion app that
estimate the battery charge level when the phone **cannot read the battery's
fuel gauge**. This typically happens after fitting an aftermarket battery. The
estimate appears as a number in the status bar. The module shuts the phone
down cleanly when the battery is empty and can optionally stop charging at a
limit.

Module ID on the device: `akkuanzeige`. App: `io.github.philpav.fallbackbatterygauge`,
shown as „Fallback Battery Gauge“, „Akkuanzeige“ (German) or „电量估算“
(Chinese). The texts are available in English, German and Simplified Chinese.

## Why

With an aftermarket battery whose gauge chip cannot be read, Android shows
fixed fallback values: 60 %, 4200 mV, 100 mA. As a result:

- you never know whether you need to charge;
- Android never shuts down at 0 %. The phone runs until the hardware cuts out
  at about 2.8 V, which is a hard power loss and a deep discharge every time;
- Android's own charge limits do not work, because they rely on the fixed
  60 %.

The real cell voltage and current are still readable from the PMIC. This
module turns them into a usable estimate.

## What it does

- **Estimate**: every minute, from the real cell voltage and current (see
  [How the estimate works](#how-the-estimate-works)).
- **Status bar and notification**:
  - The app draws the estimate as the status bar icon (`70`; `?` for a failed
    reading).
  - Its ongoing notification is updated every minute, for example
    `Battery approx. 70% · no need to charge` and
    `3.98 V · not plugged in · 18:26`.
  - If the script stops sending, the notification disappears after
    90 minutes instead of showing a frozen number.
- **Warnings** (with sound and vibration): once below 20 %, then every
  10 minutes below 10 %. A warning briefly takes over the same notification,
  so the number stays in the status bar.
- **Charging check** (since v7): if a cable is connected but no current flows
  in for 5 readings in a row (about 5 minutes) while the battery is below about
  80 % (4.20 V), it warns
  `Charging not working: re-plug the cable` and repeats every 30 minutes. Each
  case is written to `charging.log` with diagnostic values (charger type, USB
  voltage, input current limit, moisture detection, battery health).
- **Clean shutdown** (on by default, at 3.40 V):
  - Triggers when the load-corrected voltage is at or below the shutdown
    voltage in two readings in a row and the phone is not charging.
  - First a warning, one minute later `svc power shutdown`.
  - Plugging in a charger that actually charges cancels it.
- **Charge limit** (off by default): stops charging at about 80, 85, 90 or
  95 % and resumes 100 mV below. See [Settings](#settings). It uses the
  kernel's charging switch: the one LineageOS-based ROMs have, or the two
  switches of Motorola's stock kernel. If the kernel has neither, or the
  switch has no effect, the app says so.
- **Log**: one CSV line per reading in `/data/local/tmp/akkuanzeige/log.csv`.
- **Self-retirement**: when Android reports real battery readings again (for
  example after a readable battery is fitted), the module removes its
  notification and exits.

It never writes to Android's battery values. The charging switch is only
turned off by the charge limit; at start, stop and boot the module makes sure
charging is enabled. With the charge limit off it does not write the stock
kernel's switches at all, unless they were left in the paused state. The
status bar keeps showing Android's (wrong) battery icon next to the number.

## Settings

Tap the app icon to open the settings:

| Setting | Default | Choices |
|---|---|---|
| Charge limit | off | stop charging at ≈80 % (4.18 V), ≈85 % (4.24 V), ≈90 % (4.30 V) or ≈95 % (4.385 V) |
| Shut down when empty | on | at 3.30, 3.35, 3.40, 3.45 or 3.50 V |
| Change language | phone language | opens Android's language page for the app |

The app saves the settings in its device-protected storage
(`/data/user_de/0/io.github.philpav.fallbackbatterygauge/files/settings.conf`),
so the script can read them before the first unlock. The script reads them
every minute; a missing or invalid value counts as the default.

**Charge limit.** When the load-corrected voltage reaches the limit while a
cable is connected, the script pauses charging through the kernel's charging
switch. The battery stops charging, and the phone keeps running from USB. At
100 mV below the limit charging resumes. While paused, the notification says
`charge limit reached, not charging`.

The script knows two switches under `/sys/class/qcom-battery/` and picks one
at start:

| Kernel | Switch | Paused | Charging |
|---|---|---|---|
| LineageOS-based, for example EvolutionX | `charging_enabled` | `0` | `1` |
| Motorola stock (since version 8) | `restrict_chg` and `restrict_cur` | `restrict_cur` = `0` and `restrict_chg` = `1` | `restrict_chg` = `0`, `restrict_cur` back to its previous value (driver default `1000000`) |

Both set the charger firmware's charge current to zero; the LineageOS switch
is a wrapper around the same two values. With the limit off, the script only
touches the stock switches when they are in the paused state (`restrict_chg`
`1` and `restrict_cur` `0`): then it releases them at start, stop and boot.
It cannot tell whether it or another tool left them like that. A restriction
to a current above zero is left alone while the limit is off; while the limit
pauses and resumes, its `restrict_chg` flag is reset to `0`.

**Self-check and hints (since version 8).** After pausing, the script checks
that the battery really stops charging. If more than 200 mA still flow into
the battery in two readings in a row, or the switch cannot be set twice in a
row, it enables charging again and turns the limit off until you switch it
off and on again. The script reads the settings once a minute, so wait a
minute between off and on. The app then shows „Charge limit not working: charging did not
stop“. If the kernel has neither switch, it shows „Charge limit not available
on this device“. Both come as a notification with sound while the limit is
on, and as a line under the switch on the settings screen.

Charging is always enabled again:
- when the cable is unplugged;
- below 3.70 V;
- after a failed reading;
- when the limit is turned off;
- when the display starts or stops (`stop.sh`, also on uninstall);
- at boot.

If the display stops while charging is paused, a small watchdog
(`guard.sh`) enables charging again: within about a minute if the display
process is gone, after about 6 minutes if it hangs. A single late sign of life
after deep sleep does not count. The watchdog notes what it did in
`guard.log`. Only if both are killed at the same time does charging stay
paused until the next boot.

Leave the ROM's own charging control (LineageOS „Charging control“) and
other charging tools such as ACC turned off: they rely on Android's fixed 60 %
or would fight over the switch.

**Turning the shutdown off** asks first. Without it the phone runs until the
hardware cuts out at about 2.8 V. Instead of shutting down, the module then
warns `Battery empty: charge now` once and every 10 minutes after.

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
                        every 60 s   ▲
                        │            └── settings.conf (written by the app)
                        ├─ warnings (vibration)
                        ├─ clean shutdown
                        └─ charge limit (charging switch) + guard.sh
```

The app only displays the result and edits the settings. All measuring and
computing happens in the shell script (`module/files/akkuanzeige.sh`, logic in
`akku_lib.sh`). Every 60 seconds it:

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
   not jump with every load change. The shutdown and the charge limit use the
   unsmoothed value: under heavy load the average reacted 2–3 minutes too late.
4. **Looks up** the percentage in a voltage table (`AKKU_TABLE`) and
   interpolates linearly between its points. The table comes from a full
   discharge of the actual cell: from full to 3.40 V it delivered 4556 mAh.
   0 % is the shutdown voltage, not an empty cell.

   | Voltage  | 4.47 V | 4.18 V | 3.93 V | 3.82 V | 3.74 V | 3.40 V |
   |----------|--------|--------|--------|--------|--------|--------|
   | Estimate | 100 %  | 80 %   | 60 %   | 40 %   | 20 %   | 0 %    |

5. **Rounds** to 5 %, writes a line to `log.csv` and sends the result to the
   app. The script sends only numbers and codes; the app writes the text in
   its language:

   ```sh
   am broadcast -f 0x20 -n io.github.philpav.fallbackbatterygauge/.UpdateReceiver \
     -a io.github.philpav.fallbackbatterygauge.UPDATE \
     --es kind status --ei pct 70 --ei mv 3980 --es cable none --es limit ok
     # cable: none|charging|idle|limit   limit: ok|unsupported|failed (can the charge limit work here?)
   ```

   Warnings use `--es kind warn --es reason low|empty|empty_noshutdown|no_input`,
   hints about the charge limit use
   `--es kind notice --es reason limit_unsupported|limit_failed`, and
   `--es kind cancel` removes the notification.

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

## Supported devices

The module needs a Qualcomm PM8550B PMIC (Snapdragon 8 Gen 2) with these IIO
channels. Check as root:

```sh
ls /sys/bus/iio/devices/iio:device0/ | grep pm8550b
```

You need `in_voltage_pm8550b_vbat_sns_qbg_input`,
`in_current_pm8550b_ichg_fb_input` and `in_current_pm8550b_iin_fb_input`.
Without them the installation stops with „Unsupported device“.

- **Tested:** Motorola Edge+ 2023 (XT2301-1, `rtwo`) with an aftermarket
  „PC51“ battery, on EvolutionX (Android 17, root: BakaSU) and on Motorola's
  stock ROM (Android 16, `W1TRS36H.56-13-1-5`, root: KernelSU Next).
- **Probably works, untested:** the same phone sold as Edge 40 Pro or
  moto X40 (Chinese model, 4600 mAh battery). The percentages then come from a
  different cell and are only approximate.
- **Charge limit:** needs a charging switch in the kernel (see
  [Settings](#settings)). LineageOS-based ROMs such as EvolutionX have
  `charging_enabled`; Motorola's stock kernel has `restrict_chg` and
  `restrict_cur`, which version 8 uses. Up to version 7 the charge limit had
  no effect on the stock ROM. Without any switch the app shows „Charge limit
  not available on this device“, and `akkuanzeige.out` says
  `charge limit not supported on this device`. The display, the warnings and
  the shutdown do not depend on it.
- Other phones need other channel names and, above all, their own voltage
  table (see [Adapting to another cell](#adapting-to-another-cell)).

## Requirements

- Root with a KernelSU-compatible manager (developed on BakaSU).
- The companion app (`fallback-battery-gauge-app-v<N>.apk` in each release),
  with permission to post notifications. Without it the module still vibrates
  for warnings and still shuts down; it just shows nothing. Termux is not
  needed any more (it was until v4).
- A supported device (see above).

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
3. Optional: tap the app icon to set the charge limit, the shutdown voltage
   or the language.

The root manager reports new module versions by itself (`updateJson`). Always
update the module and the app together.

The app receives updates only from root (signature-level permission). Its
receiver is direct-boot aware, so updates can arrive before the first
unlock after a reboot.

Release APKs are signed with the certificate whose SHA-256 fingerprint is
`20:D9:A5:E0:BE:4C:33:A0:16:08:39:ED:54:DC:40:34:E3:13:72:0D:FD:67:BB:A4:5A:96:38:CC:C3:89:A5:29`.
Updates install over an older version only with the same key.

Uninstall the module in the root manager (`uninstall.sh` stops the display
and enables charging) and the app like any app. The log stays in
`/data/local/tmp/akkuanzeige/` until you delete it.

## Language

The app follows the phone language: English, German and Simplified Chinese,
English for any other language. To choose a different one, tap the app icon,
then „Change language“. This opens Android's language page for the app. The
app's name (in the app list and the notification header) always follows the
phone language.

The Chinese texts were translated by Claude and have not been reviewed by a
native speaker yet. Corrections are welcome.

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
Yes. The module starts the display about 20 seconds after boot completes, the
app's receiver is direct-boot aware, and the settings live in
device-protected storage.

**Can it shut the phone down while charging?**
No. It shuts down only when the load-corrected voltage is at or below the
shutdown voltage in two readings in a row and the phone is not charging.
Plugging in a charger within the minute after the warning cancels the
shutdown, as long as more than 100 mA actually flow in.

**Why shut down at 3.40 V?**
Below 3.40 V only about 2 % (around 10 minutes of normal use, less under heavy
load) are left. Without the shutdown the phone runs until the hardware cuts
out at about 2.8 V, which is a hard power loss and a deep discharge every
time. You can choose 3.30–3.50 V in the settings.

**Can I turn the shutdown off?**
Yes, in the settings, after a confirmation. The module then only warns. Keep
it on unless you have a reason.

**Does the module protect the battery from overcharging?**
The phone's charger chip limits the voltage by itself; on the Edge+ 2023 it
charges to 4.48 V, the profile for high-voltage cells. Whether an aftermarket
cell is rated for that is unknown. The optional charge limit stops earlier,
which also puts less stress on the cell.

**What if the display dies while the charge limit has paused charging?**
The watchdog `guard.sh` enables charging again within about a minute (about
6 minutes if the display hangs instead of dying). Every boot also starts with
charging enabled.

**How do I change the language?**
Tap the app icon, then „Change language“ (see [Language](#language)).

**Do I need the app?**
For the display and the settings, yes. Without it the module still vibrates
for warnings and still shuts down at 3.40 V, but shows nothing, and the
charge limit stays off.

**Can another app send fake numbers?**
No. The app's receiver requires a signature-level permission. Root passes
every permission check; other apps and the ADB shell (UID 2000) do not.

**What happens when a battery the phone can read is fitted?**
Once Android reports the same voltage as the PMIC (within 100 mV, and not the
fixed 4200 mV) for three readings in a row, the module removes its
notification, enables charging and exits. It starts again at every boot and
retires again within a few minutes, so uninstall it then.

**Does it work on other phones?**
See [Supported devices](#supported-devices).

## Troubleshooting

Run these commands as root on the phone (for example `adb shell`, then `su`).
All files of the display are in `/data/local/tmp/akkuanzeige/`.

```sh
cd /data/local/tmp/akkuanzeige
cat akkuanzeige.out service.out   # start messages, charge limit changes, errors
cat guard.log                     # what the charge-limit watchdog did
cat charging.log                  # cases of "cable connected, no current" with diagnostics
tail -3 log.csv                   # the last readings, one per minute
sh akkuanzeige.sh --once          # one reading, e.g. "approx. 70 % · 3.98 V · none"
sh stop.sh; sh start.sh           # restart the display
cat /data/user_de/0/io.github.philpav.fallbackbatterygauge/files/settings.conf
cat /sys/class/qcom-battery/charging_enabled   # LineageOS-based kernels: 1 = charging allowed
cat /sys/class/qcom-battery/restrict_chg /sys/class/qcom-battery/restrict_cur   # stock kernel: paused is 1 and 0
```

**No number in the status bar**
- The last line of `log.csv` is older than a few minutes: the script is not
  running. Restart it. If the start fails, `start.sh` prints the error.
- `akkuanzeige.out` says `app io.github.philpav.fallbackbatterygauge missing`:
  the app is not installed.
- Notifications of the app are blocked: allow them in the app's settings, or
  run
  `pm grant io.github.philpav.fallbackbatterygauge android.permission.POST_NOTIFICATIONS`.
  Android can revoke permissions of apps that are rarely opened;
  `appops set io.github.philpav.fallbackbatterygauge AUTO_REVOKE_PERMISSIONS_IF_UNUSED ignore`
  prevents that. `scripts/install-app.sh` does both.
- The notification is there, but the icon is not: the channel „Battery level“
  („Akkustand“, „电量“) was set to silent. Android hides the icons of silent
  notifications when "Hide silent notifications in status bar" is on. Set the
  channel back to "Default".
- Up to v5 the number disappeared whenever a warning was shown, because
  Android grouped the two notifications. Since v6 there is only one.
- With many notification icons, Android may collapse them into a dot.

**The icon shows `?`**
A reading failed: a channel could not be read or gave an impossible value.
Check that the channels exist and are readable as root, for example
`cat /sys/bus/iio/devices/iio:device0/in_voltage_pm8550b_vbat_sns_qbg_input`.
See [Supported devices](#supported-devices).

**The number seems wrong**
- Compare the voltage in the second line with the table in
  [How the estimate works](#how-the-estimate-works).
- While charging the number runs ahead. Check again about 5 minutes after
  unplugging.
- After a big change in load, the average needs about 5 minutes to settle.
- If it is off all the time, measure a table for your cell (see
  [Adapting to another cell](#adapting-to-another-cell)).

**`plugged in, NOT charging`**
A cable is detected, but less than 100 mA flow in. With an unreadable
battery the charger can stop and start by itself; on the Edge+ 2023 it
reports "Over voltage" while it stops. The `iin_ma` column of `log.csv` shows
the input current over time.

**`Charging not working: re-plug the cable`**
A cable is detected and Android may even say "Charging", but for about
5 minutes no current has flowed in. On the Edge+ 2023 this happened once for
72 minutes at a wall charger; unplugging and re-plugging fixed it at once.
Re-plug the cable, try another cable or charger, and check that the USB port
is dry (Motorola blocks charging when it detects moisture). `charging.log`
records the charger type, USB voltage, moisture status and health of each
case, which helps to find the cause.

Above about 80 % (4.20 V) there is no such warning: with this battery the
charger often stops by itself there and reports "Over voltage" (see
`plugged in, NOT charging`). That is expected and re-plugging does not help.

**`charge limit reached, not charging`, or charging does not resume**
The charge limit has paused charging, which is expected at the limit.
`akkuanzeige.out` lists every pause and resume. If charging stays paused
although it should not:
- `cat /sys/class/qcom-battery/charging_enabled` shows `0` (on the stock
  kernel: `restrict_chg` shows `1` and `restrict_cur` shows `0`);
- turn the charge limit off in the settings, unplug the cable, or run
  `sh stop.sh`. Each of these enables charging again;
- `guard: charging re-enabled (…)` in `guard.log` means the watchdog had to
  step in.

**The phone switched off unexpectedly**
After restarting, look at the last lines of `log.csv`.
- `ocv_mv` was at or below the shutdown voltage in the last two lines: the
  module shut the phone down, after a warning one minute earlier.
- The log ends above it: something else switched the phone off, or the
  hardware cut out before the next reading (see [Limitations](#limitations)).

**The display stopped by itself**
If `akkuanzeige.out` ends with `battery readable again: display stopped`,
Android reported real readings (see the FAQ). If the battery is still
unreadable, restart the display.

**Nothing happens after installing the module**
The module starts the display about 20 seconds after boot, so reboot first.
`service.out` then shows the result of the start.

**The installation stops with „Unsupported device“**
Your phone lacks one of the PMIC channels (see
[Supported devices](#supported-devices)).

**App update fails with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`**
The installed app was signed with a different key, for example a debug
build. Uninstall it and install the release APK; its certificate fingerprint
is listed under [Install](#install).

## Adapting to another cell

The voltage table (`AKKU_TABLE`), the internal resistance (`R_MOHM`) and the
default shutdown voltage (`SHUTDOWN_MV`) are set at the top of
`module/files/akku_lib.sh`. The table comes from one full discharge at about
28–30 °C with mixed use: charge to full, unplug, run until the phone cuts
out, then count the charge in `log.csv`. For the expected accuracy, see
[Accuracy](#accuracy).

## Layout

```
module/            contents of the installable zip
  module.prop
  customize.sh     install check: aborts on devices without the PMIC channels
  service.sh       copies the scripts to /data/local/tmp/akkuanzeige at boot, enables charging, starts the display
  uninstall.sh
  files/
    akku_lib.sh    the logic (integer only), unit-tested
    akkuanzeige.sh measure → estimate → charge limit → notify → shutdown loop (60 s)
    guard.sh       watchdog: enables charging if the display dies while it is paused
    start.sh / stop.sh
android/           the companion app (Kotlin, no AndroidX, no internet)
  app/src/main/…   UpdateReceiver (root-only), Notifier (number icon), Update (display model),
                   SettingsActivity + Settings (settings.conf), texts in values/, values-de/, values-zh-rCN/
  app/src/test/…   unit tests (display model, settings, translations), run in CI
update.json        version info for the root manager's update check
tests/
  akku_test.sh        unit tests, run on the device and in CI
  guard_test.sh       watchdog tests, device and CI
  check_customize.sh  install check, CI
  check_meta.sh       module.prop and update.json, CI
  app_test.sh         the app on the phone: languages, one notification, root-only, settings screen
  akkuanzeige_test.sh integration tests with fake sysfs (incl. charge limit), device only
  check_*.sh          stop and boot checks, device only
scripts/
  build.sh               reproducible module zip into dist/
  device-test.sh         runs all tests on the phone via adb
  install-device.sh      builds and installs the module via ksud, then the app
  install-app.sh         installs the app (APK from CI) and grants notifications
  check-personal-data.sh pre-publication check of commits, tags and releases
```

## Tests

```sh
AKKU_DIR=module/files sh tests/akku_test.sh     # unit tests, any POSIX shell with `local`
AKKU_DIR=module/files sh tests/guard_test.sh    # watchdog (Linux/Android; also runs on macOS)
sh tests/check_customize.sh && sh tests/check_meta.sh
sh scripts/device-test.sh                       # full suite on a rooted phone (adb)
```

`device-test.sh` pushes the scripts into the live directory, stops and
restarts the display, briefly posts test notifications (with sound) and opens
the settings screen, so keep the phone unlocked. The integration tests
replace `svc`, `cmd`, `am` and `pm` with fakes and use a fake charging
switch, so they never shut the phone down or stop real charging. The app must
be installed (`sh scripts/install-app.sh`).

CI runs:
- ShellCheck;
- the unit, watchdog, install and metadata tests under mksh (Android's
  `/system/bin/sh`), busybox ash, dash and bash;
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
- Wireless charging is treated as "no cable"; the charge limit does not act on
  it.
- Up to version 7 the charge limit does not work on Motorola's stock ROM,
  because its kernel lacks the LineageOS charging switch. Version 8 uses the
  stock kernel's own switches (see [Supported devices](#supported-devices)).
- This is a stopgap until a battery the phone can read is fitted.

## Disclaimer

Use at your own risk; the software comes without any warranty (see
[LICENSE](LICENSE)). The module shuts the phone down and can stop charging.
Charging an aftermarket cell to 4.48 V has not been assessed. It was
developed for one phone and one battery. Issues are welcome, but support is
not promised.

## Kurzfassung (Deutsch)

Das Modul schätzt den Akkustand aus der echten Akkuspannung, wenn das Handy
den Ladestand eines Nachbau-Akkus nicht lesen kann. Die App „Akkuanzeige“
zeigt die Schätzung als Zahl in der Statusleiste und als Benachrichtigung.
Unter 20 % warnt das Modul, bei 3,40 V fährt es das Handy sauber herunter.
Ohne Modul läuft das Handy bis etwa 2,8 V und geht dann hart aus.

Ein Tipp auf das App-Symbol öffnet die Einstellungen:
- **Ladegrenze:** Standard aus. Sie hält das Laden bei etwa 80–95 % an und
  lädt 100 mV darunter weiter. Sie braucht einen Ladeschalter im Kernel: den
  von LineageOS (zum Beispiel unter EvolutionX) oder, seit Version 8, die
  beiden Schalter von Motorolas Stock-Kernel. Fehlt beides oder wirkt der
  Schalter nicht, zeigt die App einen Hinweis. Bis Version 7 wirkte die
  Ladegrenze auf dem Stock-ROM nicht.
- **Herunterfahren:** Standard an. Einstellbar von 3,30 bis 3,50 V,
  abschaltbar nach einer Rückfrage.
- **Sprache:** Deutsch, Englisch oder vereinfachtes Chinesisch. Ohne eigene
  Wahl folgt die App der Handysprache.

Stirbt die Anzeige, während das Laden angehalten ist, gibt ein Wächter es
innerhalb etwa einer Minute wieder frei. Hängt die Anzeige nur, dauert es etwa
sechs Minuten.

Getestet ist alles nur auf dem Motorola Edge+ 2023 (`rtwo`), unter EvolutionX
und unter Motorolas Stock-ROM. Die Nutzung
erfolgt auf eigene Gefahr.

## License

[MIT](LICENSE)
