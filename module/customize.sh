# shellcheck shell=sh
# Installation check (sourced by the root manager's installer): the module only works with the
# PMIC IIO channels of the PM8550B (Snapdragon 8 Gen 2). Without them, stop with a clear message.
IIO="${AKKU_SYSROOT:-/sys}/bus/iio/devices/iio:device0"
for c in in_voltage_pm8550b_vbat_sns_qbg_input in_current_pm8550b_ichg_fb_input in_current_pm8550b_iin_fb_input; do
  if [ ! -e "$IIO/$c" ]; then
    ui_print "! Unsupported device: PMIC channel $c not found."
    ui_print "! 不支持此设备：未找到 PMIC 通道 $c。"
    abort "! See Supported devices: https://github.com/philpav/fallback-battery-gauge#supported-devices"
  fi
done
