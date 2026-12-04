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
# Charge limit (v8): say at install time whether this kernel has a charging switch the module can use.
Q="${AKKU_SYSROOT:-/sys}/class/qcom-battery"
if [ -e "$Q/charging_enabled" ]; then
  ui_print "- Charge limit: LineageOS charging switch found."
elif [ -e "$Q/restrict_chg" ] && [ -e "$Q/restrict_cur" ]; then
  ui_print "- Charge limit: stock charging switches found."
else
  ui_print "- Charge limit: not available, this kernel has no charging switch."
  ui_print "- 充电上限不可用：此内核没有充电开关。"
fi
