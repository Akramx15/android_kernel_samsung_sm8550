#!/system/bin/sh
# Runs once at boot if APPLY_ON_BOOT=1, then exits (no background daemon).

MODDIR="${0%/*}"
CFG="$MODDIR/config.sh"
BL_PATH="/sys/class/backlight/panel0-backlight/brightness"

[ -f "$CFG" ] || exit 0
. "$CFG"
[ "$APPLY_ON_BOOT" = "1" ] || exit 0

until [ "$(getprop sys.boot_completed)" = "1" ]; do
  sleep 2
done

# Wait up to 60s for the display panel to be awake before sending DCS commands
i=0
while [ "$i" -lt 30 ]; do
  B="$(cat "$BL_PATH" 2>/dev/null)"
  if [ -n "$B" ] && [ "$B" != "0" ]; then
    break
  fi
  sleep 2
  i=$((i + 1))
done

sleep 1
sh "$MODDIR/pwm_ctl.sh" apply_saved >/dev/null 2>&1
exit 0
