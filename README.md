# Fallback Battery Gauge

A KernelSU module (tested with BakaSU) that estimates the battery charge
level when the phone **cannot read the battery's fuel gauge**. This typically
happens after fitting an aftermarket battery. The module shows the estimate
as a notification and shuts the phone down cleanly when the battery is
empty.

Module ID on the device: `akkuanzeige`. The user-facing texts are in German.

## Why

With an aftermarket battery whose gauge chip cannot be read, Android shows
fixed fallback values: 60 %, 4200 mV, 100 mA. As a result:

- you never know whether you need to charge;
- Android never shuts down at 0 %. The phone runs until the hardware cuts out
  at about 2.8 V, which is a hard power loss and a deep discharge every time.

The real cell voltage and current are still readable from the PMIC. This
module turns them into a usable estimate.

## What it does

- **Estimate**:
  - Reads the cell voltage and current from the PMIC's IIO channels.
  - Corrects the voltage for the load (open-circuit voltage = V ± I·R, with
    R = 45 mΩ).
  - Averages the last 5 readings.
  - Maps the voltage to a percentage through a table measured on the actual
    cell, rounded to 5 %.
- **Notification**: a silent, ongoing Termux notification, updated every
  minute. The first line is `Akku ca. 70 % · kein Laden nötig`. The second
  line has the voltage, the cable state (`lädt`, `Kabel steckt, lädt NICHT`
  or `kein Kabel`) and the time of the reading.
- **Warnings** (with vibration): once below 20 %, then every 10 minutes
  below 10 %.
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

## Requirements

- Root with a KernelSU-compatible manager (developed on BakaSU).
- [Termux](https://termux.dev) with the `termux-api` package
  (`pkg install termux-api`). The module posts its notifications as the
  Termux app, because Android's shell notification channel cannot be
  silenced.
- A Qualcomm PMIC with these IIO channels:
  `/sys/bus/iio/devices/iio:device0/in_voltage_pm8550b_vbat_sns_qbg_input`,
  `in_current_pm8550b_ichg_fb_input` and `in_current_pm8550b_iin_fb_input`.

Developed and tested on a Motorola Edge+ 2023 (`rtwo`, SM8550 / PM8550B)
running EvolutionX (Android 17). Other devices need other channel names and,
above all, their own voltage table.

## Install

1. Download `fallback-battery-gauge-v<N>.zip` from the
   [Releases](../../releases) page, or build it with `sh scripts/build.sh`.
2. Install it in the root manager and reboot. Alternatively, with `adb` and
   root: `sh scripts/install-device.sh`.
3. Unlock the phone once after boot. Before the first unlock, Termux cannot
   post notifications. The shutdown protection runs anyway.

Uninstall in the root manager. `uninstall.sh` stops the display. The log
stays in `/data/local/tmp/akkuanzeige/` until you delete it.

## Adapting to another cell

The voltage table (`AKKU_TABLE`), the internal resistance (`R_MOHM`) and the
shutdown voltage (`SHUTDOWN_MV`) are set at the top of
`module/files/akku_lib.sh`. The table in v4 comes from one full discharge at
about 28–30 °C with mixed use: charge to full, unplug, run until the phone
cuts out, then count the charge in `log.csv`. Expect an accuracy of about
±5–10 %. In the flat middle range (3.78–3.87 V), 10 mV is about 5 %.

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
tests/
  akku_test.sh        unit tests, run on the device and in CI
  akkuanzeige_test.sh integration tests with fake sysfs, device only
  check_*.sh          stop, Termux service and boot checks, device only
scripts/
  build.sh            reproducible zip into dist/
  device-test.sh      runs all tests on the phone via adb
  install-device.sh   builds and installs via ksud
```

## Tests

```sh
AKKU_DIR=module/files sh tests/akku_test.sh   # unit tests, any POSIX shell with `local`
sh scripts/device-test.sh                     # full suite on a rooted phone (adb)
```

`device-test.sh` pushes the scripts into the live directory, stops and
restarts the display, and briefly posts test notifications. The integration
tests replace `svc`, `cmd` and `pm` with fakes, so they never shut the phone
down.

CI runs ShellCheck and the unit tests under mksh (Android's `/system/bin/sh`),
busybox ash, dash and bash. A pushed tag `v<versionCode>` builds the zip and
publishes a release with SHA-256 checksums.

## Limitations

- The script does not hold a wakelock. In deep sleep, readings and therefore
  the shutdown can come late. Idle drain is low, so this mostly matters
  little.
- Wireless charging is treated as "no cable".
- This is a stopgap until a battery the phone can read is fitted.

## Kurzfassung (Deutsch)

Das Modul schätzt den Akkustand aus der echten Akkuspannung, wenn das Handy
den Ladestand eines Nachbau-Akkus nicht lesen kann. Die Schätzung erscheint
als stille Termux-Benachrichtigung. Unter 20 % warnt das Modul, bei 3,40 V
fährt es das Handy sauber herunter. Ohne Modul läuft das Handy bis etwa
2,8 V und geht dann hart aus.

## License

[MIT](LICENSE)
