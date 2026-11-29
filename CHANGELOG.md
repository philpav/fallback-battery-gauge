# Changelog

All notable changes to this module are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/);
versions are the module's `versionCode`.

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
