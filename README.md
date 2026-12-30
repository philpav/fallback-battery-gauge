# Fallback Battery Gauge

[中文说明](README.zh-CN.md) · [Kurzfassung (Deutsch)](#kurzfassung-deutsch)

A KernelSU module (tested with BakaSU and KernelSU Next) and a small companion
app that estimate the battery charge level when the phone **cannot read the
battery's fuel gauge**. This typically happens after fitting an aftermarket
battery. The estimate appears as a number in the status bar. The module shuts
the phone down cleanly when the battery is empty. Optionally it stops charging
at a limit and saves power below a level you choose.

Module ID on the device: `akkuanzeige`. App: `io.github.philpav.fallbackbatterygauge`,
shown as „Fallback Battery Gauge“, „Akkuanzeige“ (German) or „电量估算“
(Chinese). The texts are available in English, German and Simplified Chinese.

## Why

With an aftermarket battery whose gauge chip cannot be read, Android shows
fixed fallback values: 60 %, 4200 mV, 100 mA. As a result:

- you never know whether you need to charge;
- Android never shuts down at 0 %. The phone runs until the hardware cuts out
  at about 2.8 V, which is a hard power loss and a deep discharge every time;
- Android's own charge limits and its automatic battery saver do not work,
  because they rely on the fixed 60 %.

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
  `Charging not working: re-plug the cable` and repeats every 30 minutes. Since
  v9 this also covers a cable that only powers the phone while nothing reaches
  the battery. If the charge limit is on, the module first sends the release
  again after 2 readings. Each case is written to `charging.log` with diagnostic
  values (charger type, USB voltage, input current limit, moisture detection,
  battery health).
- **Message at fast chargers** (since v11): some fast chargers only push the
  voltage up when the phone cannot read the battery, and hardly charge it. The
  app then says so instead of `charge limit reached`. On devices with a helper
  for it, a switch in the app makes the phone charge gently there. See
  [Fast chargers](#fast-chargers).
- **Clean shutdown** (on by default, at 3.40 V):
  - Triggers when the load-corrected voltage is at or below the shutdown
    voltage in two readings in a row and the battery is not being charged.
  - First a warning, one minute later `svc power shutdown`.
  - Plugging in a charger that actually charges cancels it. A cable alone does
    not (since v9): if the charger delivers less than the phone uses, the
    module warns `Battery empty despite the cable` and shuts down as well.
- **Charge limit** (off by default): stops charging at about 80, 85, 90 or
  95 % and resumes 100 mV below. See [Settings](#settings). It uses the
  kernel's charging switch: the one LineageOS-based ROMs have, or the two
  switches of Motorola's stock kernel. If the kernel has neither, or the
  switch has no effect, the app says so.
- **Power saving** (off by default, since v9): below a level you choose, or
  whenever you turn it on by hand, the module turns on Android's battery
  saver, limits the CPU clock and shortens the screen timeout. Below a second
  level, or whenever you tap the quick settings tile „Extreme mode“, it also
  turns on Google's Extreme Battery Saver. See [Power saving](#power-saving).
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
| Gentle charging at fast chargers | on | on or off; only there on devices with the helper (since version 11), see [Fast chargers](#fast-chargers) |
| Shut down when empty | on | at 3.30, 3.35, 3.40, 3.45 or 3.50 V |
| Battery Saver now | off | on or off at any time (since version 10) |
| Extreme mode now | off | on or off at any time, also as a quick settings tile |
| Battery Saver automatically | off | from 5 to 50 % in steps of 5 (preset 20 %) |
| Extreme mode automatically | off | from 5 to 50 % in steps of 5 (preset 10 %) |
| Choose essential apps | – | opens Google's list of the apps that extreme mode leaves running |
| Change language | phone language | opens Android's language page for the app |

The app saves the settings in its device-protected storage
(`/data/user_de/0/io.github.philpav.fallbackbatterygauge/files/settings.conf`),
so the script can read them before the first unlock. The script reads them
every minute, and since version 9 also as soon as the app saves them. Power
saving and gentle charging then react within seconds, the charge limit and the
shutdown with the next reading. A missing or invalid value counts as the
default.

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
pauses and resumes, its `restrict_chg` flag is reset to `0`. Such a
restriction counts as charging. Since version 11 it also counts as charging
with the LineageOS switch, although `charging_enabled` reads `0` then. There
the script writes `1` at start, stop and boot, which lifts such a restriction.

**Self-check and hints (since version 8).** After pausing, the script checks
that the battery really stops charging. If more than 200 mA still flow into
the battery in two readings in a row, or the switch cannot be set twice in a
row, it enables charging again and turns the limit off. The app then shows
„Charge limit not working: charging did not stop“. To try again, turn the limit
off, wait a minute and turn it on: it follows the switch only with the next
reading. If the kernel has neither switch, the app shows „Charge limit not
available on this device“. Both come as a notification with sound while the
limit is on, and as a line under the switch on the settings screen.

Charging is always enabled again:
- when the cable is unplugged;
- below 3.70 V;
- after a failed reading;
- when the limit is turned off;
- when the display starts or stops (`stop.sh`, also on uninstall);
- at boot.

If the display stops while charging is paused, a small watchdog
(`guard.sh`) enables charging again: within about a minute if the display
process is gone, after about 6 minutes if it hangs. Time the phone spends in
deep sleep does not count. The watchdog notes what it did in `guard.log`. Only if both are killed at the same time does charging stay
paused until the next boot.

Leave the ROM's own charging control (LineageOS „Charging control“) and
other charging tools such as ACC turned off: they rely on Android's fixed 60 %
or would fight over the switch.

**Turning the shutdown off** asks first. Without it the phone runs until the
hardware cuts out at about 2.8 V. Instead of shutting down, the module then
warns `Battery empty: charge now` once and every 10 minutes after.

## Fast chargers

When the phone cannot read the battery, the charger firmware of the Edge+ 2023
always reckons with 4.2 V. At a fast charger that negotiates PPS it starts its
charge pump with that value:

- at 3.87 V or less no current flowed at all;
- from 3.99 V on the voltage jumped, to as much as 4.54 V, while hardly
  anything was charged. The charge limit then pauses, at about 70 %.

Plain chargers (5 V) and computers are not affected by this. A computer's USB-C
port can have a different problem, see [Troubleshooting](#troubleshooting). The
charge limit does not help here: while the pump starts, the firmware ignores the
switch.

**The message (since version 11).** The module takes a charger for a fast one if
the phone reports `PD_PPS` or `HVDCP…`, or if the cable carries more than 6 V.
There the notification says `fast charger not charging properly` if

- the voltage has risen by 200 mV or more to at least 4.20 V since the last
  reading, or the charge limit has paused although it was still 100 mV or more
  away at the last reading, and no current arrived in the battery in that
  reading. A warning with sound follows at once, one per plugging in. The
  message then shows whenever the battery is not charging, until you unplug the
  cable or the battery has charged normally in two readings in a row;
- or no current arrives in two readings in a row while the battery is below
  4.20 V. The warning then comes after five, as with any other charger. Above
  4.20 V a charger often refuses by itself with such a battery.

Use a plain charger or a computer then. Re-plugging does not help. While gentle
charging (see below) is active, this message does not appear.

**Gentle charging (since version 11, only with a helper).** The firmware can also
charge without the pump, steadily at up to 3 A. On the test phone, Motorola's
original 68 W charger then charged the battery from 80 to 90 % at a steady
2.9 A. The voltage stayed below 4.45 V, and the charge limit paused as usual
(2026-12-30). Switching the firmware to this mode takes a
helper script with a small kernel module, and both fit only one kernel and one
charger firmware. The helper is therefore not part of this module, and the one
on the test phone is not published. Without a helper the app shows no switch for
it. With one, the module passes the switch on and shows what the helper reports:

| Line below the switch | Code | Meaning |
|---|---|---|
| Active, fits this ROM. | `on` | the notification says `charging gently at the fast charger` there |
| Off. | `off` | nothing is set, also after a restart |
| Stays active until you unplug … | `ending` | turned off, but it still applies while a cable is connected: ending it at a fast charger could start the pump |
| Checking… | `start` | the helper is looking whether it fits |
| Does not fit this ROM. | `rom` | for example after an update of the ROM; nothing was set |
| Turned off after a crash. | `crash` | the phone crashed while setting it, so the helper leaves it alone |
| The charging software is not responding. | `silent` | nothing is set as far as the helper knows |
| Alarm: please unplug … | `alarm` | something is wrong at the fast charger, and the helper holds the current at 0. The module does not touch the charging switch meanwhile |
| Not running at the moment. | `stopped` | sent by the module when the helper's process is gone |

A line in red means: do not use a fast charger now. „Module not responding“
means that within 10 seconds nobody has acted on the switch, or nothing has
answered after you opened the settings, for example because a new ROM has no
root yet.

A helper for another device needs these files in `/data/adb/sanftladen`:

| File | Written by | Content |
|---|---|---|
| `sanftladen.sh` | – | the helper itself. The word `sanftladen` must be in the command line of its process |
| `zustand` | helper | `<pid> <code>`, one of the codes above except `stopped` |
| `schalter` | module | `0` = off; anything else, or no file = on |

Both sides write a new file and rename it, and only when something changes. The
module waits for this rename and then tells the app within a second or two. If
the helper dies during an alarm, the module enables charging again as soon as
the cable is unplugged.

Before you go back to a version older than 11, turn gentle charging on: the
older version has no switch for it, so it would stay off.

## Power saving

Since version 9, all of it off by default. Android cannot do this by itself
with an unreadable battery: it always sees 60 %, so its battery saver never
turns on automatically, and once turned on it comes back after every
unplugging, because Android ends it only at 90 %. The module knows the real
level.

| Stage | When | What it does |
|---|---|---|
| Battery Saver | shown level at or below „Start Battery Saver at“, or turned on by hand (since version 10) | Android's battery saver on; CPU clock at most 1.56/1.65/1.71 GHz (the ROM's own power saving values for the Snapdragon 8 Gen 2); screen timeout at most 30 seconds |
| Extreme mode | shown level at or below „Start extreme mode at“, or turned on by hand | the same, even if „Battery Saver automatically“ is off, plus Google's Extreme Battery Saver: pauses all apps except your essential ones |

The stage in effect is shown at the end of the notification's second line.

**When it ends.** What started by itself ends once the level has risen
10 points above the threshold. Every stage ends as soon as the phone really
charges: at least 1 A into the battery, or 0.3 A in two readings in a row. It
then stays off while the cable is connected, unless the battery runs down
again despite the cable. A cable that delivers nothing ends nothing. The module
does not see the phone charge wirelessly or while it is switched off: after
that, what started by itself still ends by the level, but what you turned on
by hand goes on until you turn it off. Android refuses its battery saver while
a cable is connected; the module's own limits still work there.

**By hand.** The switches „Battery Saver now“ (since version 10) and „Extreme
mode now“ and the tile „Extreme mode“ work at any level, and the module reacts
within seconds. Turning a stage on needs an unplugged phone, turning it off
always works. What you turned on by hand lasts until you turn it off or the
phone really charges, whatever the level. After a restart of the phone Battery
Saver goes on, extreme mode does not.

After you turn extreme mode off by hand, it does not come back by itself until
the next charge. Battery Saver goes on if you had turned it on by hand, and it
can still start by itself. If you turn off Battery Saver with Android's own
switch, both stages end. Whenever you turn Battery Saver off, there or in the
app, the automatic pauses until the next charge, but only if it was saving
already or would start at this level. Otherwise saving still starts by itself
later (up to version 9 the automatic always paused).

Such a pause does not outlast a charge the module could not see: it also ends
when the level is 20 points above its lowest since, and for Battery Saver
10 points above the thresholds. If you switch an automatic on or give it
another level, its pause ends at once. „Battery Saver now“ during a pause
brings back only Battery Saver, even at a level where extreme mode would start.

Android's own tile „Battery Saver“ turns on only Android's part, without the
limits for the CPU clock and the screen. „Battery Saver now“ adds them, and
then all of it ends with the next charge.

If you change the screen timeout meanwhile, your value stays. A long press on
the tile „Extreme mode“ opens the list of essential apps (since version 10).

**Essential apps.** Paused apps show no notifications and do not ring.
Google's own phone, messages, clock and camera apps, the Play Store and the
launcher always keep running. Put your messenger, any other alarm clock, the
music app your alarm plays from and also this app on the list.
Otherwise the number, the warnings and the tile would be paused, too, so the
module does not turn extreme mode on without this app and tells you instead.

Pausing alone does not stop an app that is exempt from battery optimization.
While extreme mode runs, the module therefore takes this exemption away from
paused apps and gives it back afterwards (since version 10).

**Watches.** On the test phone a paired watch stayed connected and kept showing
notifications while its app was paused, because Android itself keeps that app's
notification access running. If they stop on yours, put the watch's app on the
list. If you do not want them there, turn Bluetooth off.

**Everything is undone** when the stage ends, when the display stops, when you
disable or remove the module and at boot. If the display crashes, the watchdog
`guard.sh` does it. What was changed is noted in `saver.state` before every
change. If the phone restarts before everything is undone, the rest is undone
after the start, even if the module is disabled or removed by then. Before you
install a version older than 10, turn off all four switches for Battery Saver
and extreme mode and wait a minute: the older version does not know all of
these notes, and exemptions still missing then would be lost.

**Requirements.** Extreme mode needs Google's app
`com.google.android.flipendo`, which ROMs with Pixel apps have. Without it the
settings say „not available on this device“, and the first stage works alone.

**How much it saves.** Do not expect much. On the Edge+ 2023 the CPU limits
saved about 5 % while scrolling (measured on 2026-12-25, ±2 points). Two
nights in extreme mode (2026-12-26 and 2026-12-30) used about as much power as
nights without it: in deep sleep hardly any app is active anyway, and the phone
itself needs about 2 % per hour. The effect during the day has not been
measured.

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
                        ├─ charge limit (charging switch) ─┐
                        └─ power saving (saver_lib.sh) ────┴─ watched by guard.sh
```

The app only displays the result and edits the settings. All measuring and
computing happens in the shell script (`module/files/akkuanzeige.sh`, logic in
`akku_lib.sh` and `saver_lib.sh`). Every 60 seconds it:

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
   direction is that of the battery current itself. The phone counts as
   charging only when a cable is connected, Android reports `Charging`, more
   than 100 mA flow in and at least 50 mA of it reach the battery.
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
     --es kind status --ei pct 70 --ei mv 3980 --es cable none --es limit ok --es saver off --es extreme ok
     # cable: none|charging|idle|limit   limit: ok|unsupported|failed (can the charge limit work here?)
     # saver: off|on|extreme (stage in effect)   extreme: ok|unsupported|app_missing
     # since version 11, only when there is something to say:
     #   --es charger gentle|trouble|alarm   --es gentle <code>   (see "Fast chargers")
   ```

   Warnings use
   `--es kind warn --es reason low|empty|empty_weak|empty_noshutdown|no_input`,
   hints use
   `--es kind notice --es reason limit_unsupported|limit_failed|extreme_app_missing`,
   and `--es kind cancel` removes the notification.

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
  „PC51“ battery, on EvolutionX (Android 17, root: BakaSU), on Motorola's
  stock ROM (Android 16, `W1TRS36H.56-13-1-5`, root: KernelSU Next) and on
  Resurrected Remix (Android 17, root: KernelSU Next). What is new in versions 9
  to 11 (power saving, fast chargers) has only been tested on Resurrected Remix.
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
- **Extreme mode:** needs a ROM with Google's Extreme Battery Saver
  (`com.google.android.flipendo`). Tested on Resurrected Remix (Android 17).
  A paused app with a foreground service can still keep the phone awake.
- Other phones need other channel names and, above all, their own voltage
  table (see [Adapting to another cell](#adapting-to-another-cell)).

## Requirements

- Root with a KernelSU-compatible manager. Tested with BakaSU and KernelSU Next;
  others, Magisk included, are untested.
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
3. Optional: tap the app icon to set the charge limit, the shutdown voltage,
   power saving or the language. The tile „Extreme mode“ can be added in the
   quick settings editor.

The root manager reports new module versions by itself (`updateJson`). Always
update the module and the app together.

The app receives updates only from root (signature-level permission). Its
receiver is direct-boot aware, so updates can arrive before the first
unlock after a reboot.

Release APKs are signed with the certificate whose SHA-256 fingerprint is
`20:D9:A5:E0:BE:4C:33:A0:16:08:39:ED:54:DC:40:34:E3:13:72:0D:FD:67:BB:A4:5A:96:38:CC:C3:89:A5:29`.
Updates install over an older version only with the same key.

Uninstall the module in the root manager and the app like any app. The module
ends a power saving stage as soon as you mark it for removal, and enables
charging at the latest at the next boot. The log stays in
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
goes into deep sleep normally. Between readings it waits for a change of the
settings file without using the CPU.

**Why is the time in the notification sometimes old?**
Without a wakelock the loop pauses while the phone is in deep sleep. The time
in the second line is the time of the last reading. The longest gap seen so far
was 92 minutes, on a phone that lay still at night. If nothing arrives for 90
minutes, the notification disappears rather than showing a stale number; the
next reading brings it back.

**Does it work before the first unlock after a reboot?**
Yes. The module starts the display about 20 seconds after boot completes, the
app's receiver is direct-boot aware, and the settings live in
device-protected storage.

**Can it shut the phone down while charging?**
No. It shuts down only when the load-corrected voltage is at or below the
shutdown voltage in two readings in a row and the battery is not being
charged. Plugging in a charger within the minute after the warning cancels the
shutdown, as long as current actually reaches the battery. With a weak source
that delivers less than the phone uses, the battery keeps running down. Up to
version 8 the module took that for charging, and on 2026-12-20 the cell fell to
2.65 V with the cable connected. Since version 9 it warns
`Battery empty despite the cable` and shuts down.

**Why shut down at 3.40 V?**
Below 3.40 V only about 2 % (around 10 minutes of normal use, less under heavy
load) are left. Without the shutdown the phone runs until the hardware cuts
out at about 2.8 V, which is a hard power loss and a deep discharge every
time. You can choose 3.30–3.50 V in the settings.

**Can I turn the shutdown off?**
Yes, in the settings, after a confirmation. The module then only warns. Keep
it on unless you have a reason.

**Does the module protect the battery from overcharging?**
Only with the charge limit on. Without it the phone's charger chip decides when
to stop: on the Edge+ 2023 it charged the aftermarket battery to as much as
4.51 V (2026-12-05), although the label in the shop's picture gives 4.48 V as
the limit. The charge limit stops earlier, which also puts less stress on the
cell. At a PPS fast charger neither is enough without gentle charging (see
[Fast chargers](#fast-chargers)).

**Can I use a fast charger?**
Only if the app has the switch „Gentle charging at fast chargers“ and the line
below it says that it is active and fits the ROM. Otherwise use a plain charger
(5 V) or a computer. A charger with PPS hardly charges a battery the phone
cannot read, and can push its voltage up to 4.54 V. See
[Fast chargers](#fast-chargers).

**What if the display dies while the charge limit has paused charging?**
The watchdog `guard.sh` enables charging again within about a minute (about
6 minutes if the display hangs instead of dying). Every boot also starts with
charging enabled.

**What if the display dies while extreme mode is on?**
The same watchdog turns it off again and undoes the other changes within about
a minute. Nothing stays paused after a reboot either.

**How much does extreme mode save?**
At night practically nothing, because in deep sleep hardly any app is active
anyway. For the day it has not been measured. See [Power saving](#power-saving).

**How do I change the language?**
Tap the app icon, then „Change language“ (see [Language](#language)).

**Do I need the app?**
For the display and the settings, yes. Without it the module still vibrates
for warnings and still shuts down at 3.40 V, but shows nothing, and the
charge limit and power saving stay off.

**Can another app send fake numbers?**
No. The app's receiver requires a signature-level permission. Root passes
every permission check; other apps and the ADB shell (UID 2000) do not.

**What happens when a battery the phone can read is fitted?**
Once Android reports the same voltage as the PMIC (within 100 mV, and not the
fixed 4200 mV) for three readings in a row, the module removes its
notification, enables charging, ends power saving and exits. It starts again at
every boot and retires again within a few minutes, so uninstall it then. Remove
a helper for gentle charging as well.

**Does it work on other phones?**
See [Supported devices](#supported-devices).

## Troubleshooting

Run these commands as root on the phone (for example `adb shell`, then `su`).
All files of the display are in `/data/local/tmp/akkuanzeige/`.

```sh
cd /data/local/tmp/akkuanzeige
cat akkuanzeige.out service.out   # start messages, charge limit changes, errors
cat guard.log                     # what the charge-limit watchdog did
cat charging.log                  # cases of "cable connected, no current" and voltage jumps, with diagnostics
cat saver.state                   # what power saving has changed and will undo (missing: nothing)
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
A cable is detected, but less than 100 mA flow in, or the battery runs down
despite the cable because the source delivers too little. With an unreadable
battery the charger can stop and start by itself; on the Edge+ 2023 it
reports "Over voltage" while it stops. The `iin_ma` column of `log.csv` shows
the input current over time.

**`Charging not working: re-plug the cable`**
A cable is detected and Android may even say "Charging", but for about
5 minutes no current has flowed in, or none of it has reached the battery (since
v9). Known causes on the Edge+ 2023:
- The USB-C port of a computer (seen on one computer so far). Right after
  plugging in, the phone's USB driver reports how much current it may draw, and
  the charger firmware can then keep the input at 0 until you unplug the cable.
  `charging.log` shows `real_type=PD` and `icl_ma=0`. It depends on the cable: one
  USB 2 cable failed every time, a short 10 Gbit/s cable has worked so far. With
  the phone's USB data connection off while plugging in, the first one charged,
  too. The module cannot lift this block: re-plug until current flows, or use
  another cable or a plain charger (5 V).
- A fast charger with PPS. Since version 11 the app says
  `This fast charger does not charge properly` there instead (see below).
- Moisture in the USB port: Motorola blocks charging when it detects any.

`charging.log` records the charger type, USB voltage, input current limit,
moisture status and health of each case, which helps to find the cause.

Above about 80 % (4.20 V) there is no such warning: with this battery the
charger often stops by itself there and reports "Over voltage" (see
`plugged in, NOT charging`). That is expected and re-plugging does not help.

**`This fast charger does not charge properly`**
The voltage has jumped at a fast charger, or no current arrives there (since
version 11). Use a plain charger or a computer; see
[Fast chargers](#fast-chargers). If the warning tells you to turn on gentle
charging, this device has it, and it is off.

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

Up to v8 the battery could stay without current after a pause although
`charging_enabled` shows `1`. The cable then only powers the phone, and
re-plugging does not help. The LineageOS driver passes the current on to the
charger firmware before it clears its own restriction, so the first `1` after a
`0` sends 0 A again. Since v9 the module writes `1` twice. With an older version,
run `echo 1 > /sys/class/qcom-battery/charging_enabled` once more as root.

**Apps stay paused or silent**
Extreme mode is on: the notification's second line ends with `extreme mode`.
Turn it off with the tile or with „Extreme mode now“, or run `sh stop.sh`.
If apps are paused although the module says nothing about extreme mode, turn
it off directly, as root:
`su 2000 -c 'content call --uri content://com.google.android.flipendo.api --method update_flipendo_mode_method --extra update_flipendo_mode:i:0'`.

**The tile or a switch says „Module not responding“**
The display script did not answer within 10 seconds. It is not running, or
Google's app is slow to start; in that case the tile corrects itself shortly
after. See „No number in the status bar“ above for how to restart the display.
If only „Battery Saver now“ says so, the module is older than version 10:
update it and restart the phone.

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
  service.sh       copies the scripts to /data/local/tmp/akkuanzeige at boot, undoes leftovers, starts the display
  uninstall.sh     runs at the boot after removal; leaves a one-time cleanup script if a stage is still open
  files/
    akku_lib.sh    the logic (integer only), unit-tested
    saver_lib.sh   power saving: decisions, state file, switching and undoing
    akkuanzeige.sh measure → estimate → charge limit → notify → shutdown → power saving loop (60 s)
    guard.sh       watchdog: enables charging and ends power saving if the display dies
    start.sh / stop.sh
android/           the companion app (Kotlin, no AndroidX, no internet)
  app/src/main/…   UpdateReceiver (root-only), Notifier (number icon), Update (display model),
                   SettingsActivity + Settings (settings.conf), Saver + ExtremeTileService (saving by hand),
                   Gentle (gentle charging), EssentialAppsActivity (long press on the tile), texts in values/, values-de/, values-zh-rCN/
  app/src/test/…   unit tests (display model, settings, translations, manifest), run in CI
update.json        version info for the root manager's update check
tests/
  akku_test.sh        unit tests, run on the device and in CI; also runs the next two
  saver_test.sh       power saving against a simulated Android
  check_uninstall.sh  removal during a power saving stage
  fake_android.sh     the simulated Android (settings, battery saver, Google's app, CPU limits)
  guard_test.sh       watchdog tests, device and CI
  check_customize.sh  install check, CI
  check_meta.sh       module.prop and update.json, CI
  app_test.sh         the app on the phone: languages, one notification, root-only, settings screen
  akkuanzeige_test.sh integration tests with fake sysfs (charge limit, power saving), device only
  check_stop.sh, check_module.sh  stop and boot checks, device only
  real_test.sh        power saving by hand on the real Android, device only, started by hand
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
sh scripts/device-test.sh                       # full suite on a rooted phone (adb), about 2 minutes
sh scripts/device-test.sh --app                 # the same, plus the real app
sh scripts/device-test.sh --real                # only power saving by hand and its ways out, on the real Android
```

`device-test.sh` runs everything in its own directory, all suites at the same
time, against a simulated `/sys` and Android. The live display keeps running,
no setting of the phone is changed, and nothing shuts down or stops real
charging. With `--app` it also tests the installed app: it pauses the display
for about five minutes, posts test notifications (with sound) and opens the
settings screen, so keep the phone unlocked and do not touch it. The charge
limit does not work meanwhile. Install the app before
(`sh scripts/install-app.sh`).

`--real` simulates only the battery readings. It turns extreme mode on and off
in every way the module knows and checks each time that no app stays paused or
without its exemption from battery optimization. For this it exempts one app
itself and takes that back at the end. After that it tests Battery Saver by
hand. Real apps are paused again and again for about four minutes, and nothing
needs to be installed.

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
  the shutdown and the power saving stages can come late. The longest gap so far
  was 92 minutes. At about 2 % per hour in deep sleep that is about 3 points.
- At fast chargers with PPS the phone hardly charges without a helper (see
  [Fast chargers](#fast-chargers)).
- The CPU limits of power saving are values for the Snapdragon 8 Gen 2. A CPU
  group that does not know its value is left alone. Do not combine them with
  another tool that limits the CPU clock: when a stage ends, the module sets
  every group back to its hardware maximum.
- Wireless charging is treated as "no cable": the charge limit does not act on
  it, and it does not end a power saving stage.
- This is a stopgap until a battery the phone can read is fitted.

## Disclaimer

Use at your own risk; the software comes without any warranty (see
[LICENSE](LICENSE)). The module shuts the phone down, can stop charging and can
pause apps, alarms included.
Charging an aftermarket cell to about 4.5 V has not been assessed. The module was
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
- **Ruhiges Laden am Schnellladegerät** (seit Version 11): Standard an.
  Schnellladegeräte laden einen Akku, den das Handy nicht auslesen kann,
  stoßweise oder gar nicht. Ist der Schalter an, lädt es dort gleichmäßig mit
  höchstens 3 A. Dafür braucht es ein eigenes Hilfsskript, das nur zu einem
  bestimmten Kernel passt und nicht Teil des Moduls ist. Ohne das Hilfsskript
  fehlt der Schalter. Die Zeile darunter sagt, ob es gerade wirkt und zum ROM
  passt. Steht sie in Rot, bitte kein Schnellladegerät benutzen.
- **Herunterfahren:** Standard an. Einstellbar von 3,30 bis 3,50 V,
  abschaltbar nach einer Rückfrage.
- **Energiesparmodus automatisch** (seit Version 9, dort noch „Automatisch
  sparen“): Standard aus. Ab dem gewählten
  Stand schaltet das Modul Androids Energiesparmodus ein, begrenzt den
  Prozessortakt und verkürzt die Abschaltzeit des Bildschirms auf höchstens
  30 Sekunden. 10 Punkte darüber oder sobald es richtig lädt, ist alles
  wieder wie vorher.
- **Energiesparmodus jetzt** (seit Version 10): dasselbe sofort und bei jedem
  Ladestand, bis du den Modus ausschaltest oder das Handy lädt. Einschalten geht
  nur ohne Kabel. Nach einem Neustart gilt er weiter.
- **Extrem-Modus** (seit Version 9): Googles Extrem-Energiesparmodus, ab einem
  zweiten Stand oder jederzeit von Hand, auch als Kachel in den
  Schnelleinstellungen. Er enthält den Energiesparmodus, auch wenn
  dessen Schalter aus ist, und pausiert alle Apps außer den wichtigen. Ist eine
  pausierte App von der Akku-Optimierung ausgenommen, ruht diese Ausnahme so
  lange (seit Version 10). Pausierte Apps melden sich nicht und wecken dich
  nicht. „Akkuanzeige“ muss auf der Liste der wichtigen Apps stehen. Langes
  Tippen auf die Kachel öffnet diese Liste (seit Version 10). Eine gekoppelte
  Uhr zeigt Benachrichtigungen am Testgerät weiter an, auch wenn ihre App
  pausiert ist. Der Extrem-Modus braucht ein ROM mit Googles
  Extrem-Energiesparmodus.
- **Sprache:** Deutsch, Englisch oder vereinfachtes Chinesisch. Ohne eigene
  Wahl folgt die App der Handysprache.

Lädt ein Schnellladegerät nicht richtig, sagt die App das seit Version 11 auch
ohne Hilfsskript, statt „Ladegrenze erreicht“ zu melden. Nimm dann ein einfaches
Ladegerät oder den Computer. Fließt am USB-C-Anschluss eines Computers kein
Strom, steck das Kabel neu an oder nimm ein anderes.

Seit Version 9 zählt ein steckendes Kabel nicht mehr als Laden, wenn der Akku
trotzdem leerer wird. Dann warnt das Modul und fährt das Handy sauber herunter.

Stirbt die Anzeige, während das Laden angehalten ist oder gespart wird, macht
ein Wächter das innerhalb etwa einer Minute rückgängig. Hängt die Anzeige nur,
dauert es etwa sechs Minuten.

Getestet ist alles nur auf dem Motorola Edge+ 2023 (`rtwo`), die Neuerungen der
Versionen 9 bis 11 nur unter Resurrected Remix, das Übrige auch unter EvolutionX
und Motorolas Stock-ROM. Die Nutzung erfolgt auf eigene Gefahr.

## License

[MIT](LICENSE)
