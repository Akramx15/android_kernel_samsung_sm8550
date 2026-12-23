#!/system/bin/sh
# S23 Ultra PWM & Hybrid DC Control - customize.sh

ui_print "- Installing S23 Ultra PWM & Hybrid DC Control (skip_mount)"

if [ ! -f /sys/class/lcd/panel/pwm_freq_mode ]; then
  ui_print "! Warning: /sys/class/lcd/panel/pwm_freq_mode not found."
  ui_print "! Flash the SM8550 V2 kernel (6c485dd+) to activate controls."
fi

OLD_CFG="/data/adb/modules/s23u_pwm_control/config.sh"
if [ -f "$OLD_CFG" ]; then
  ui_print "- Preserving existing config.sh"
  cp -f "$OLD_CFG" "$MODPATH/config.sh"
fi

touch "$MODPATH/skip_mount"
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/pwm_ctl.sh" 0 0 0755
set_perm "$MODPATH/config.sh" 0 0 0644
ui_print "- Done! Open WebUI inside KernelSU / APatch / WebUI-X."
