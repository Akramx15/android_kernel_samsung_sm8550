#!/system/bin/sh
# Zero-mount controller for S23 Ultra (S6E3HAE) Kernel V2 PWM & Hybrid DC Dimming.

MODDIR="${0%/*}"
CFG="$MODDIR/config.sh"
PANEL="/sys/class/lcd/panel"
BL_PATH="/sys/class/backlight/panel0-backlight/brightness"

# Safe defaults
APPLY_ON_BOOT=0
DC_DIMMING=0
DC_THRESHOLD=73
PWM_MODE=240
AOR_MODE=off
AOR_CUSTOM=0

load_cfg() {
  if [ -f "$CFG" ]; then
    . "$CFG"
  fi
}

save_cfg() {
  cat > "$CFG" <<EOF
APPLY_ON_BOOT=$1
DC_DIMMING=$2
DC_THRESHOLD=$3
PWM_MODE=$4
AOR_MODE=$5
AOR_CUSTOM=$6
EOF
  chmod 0644 "$CFG" 2>/dev/null
}

is_uint() {
  case "$1" in
    ''|*[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

get_vrr_hz() {
  local raw
  raw="$(cat "$PANEL/vrr" 2>/dev/null)"
  set -- $raw
  if is_uint "$1"; then
    echo "$1"
  else
    echo "120"
  fi
}

# Scaled safe minimum AOR lines for 96Hz / 48Hz (1.25x longer frame vs 120Hz, capped at 504).
safe_aor_for_96hs() {
  case "$1" in
    480) echo 320 ;;
    720) echo 220 ;;
    850) echo 185 ;;
    960) echo 165 ;;
    1040) echo 155 ;;
    1200) echo 140 ;;
    *) echo 504 ;;
  esac
}

# Base 120Hz safe minimum AOR lines.
safe_aor_for_120hs() {
  case "$1" in
    480) echo 256 ;;
    720) echo 176 ;;
    850) echo 148 ;;
    960) echo 132 ;;
    1040) echo 124 ;;
    1200) echo 112 ;;
    *) echo 504 ;;
  esac
}

is_valid_mode() {
  case "$1" in
    240|480|720|850|960|1040|1200) return 0 ;;
    *) return 1 ;;
  esac
}

is_valid_aor_mode() {
  case "$1" in
    off|safe|custom) return 0 ;;
    *) return 1 ;;
  esac
}

apply_values() {
  local dc="$1"
  local thresh="$2"
  local mode="$3"
  local aor_mode="$4"
  local aor_custom="$5"
  local boot="$6"
  local vrr aor_val

  if [ ! -f "$PANEL/pwm_freq_mode" ]; then
    echo "ERR: kernel V2 sysfs nodes not found ($PANEL/pwm_freq_mode)" >&2
    return 1
  fi

  case "$dc" in
    0|1) ;;
    *) echo "ERR: invalid dc=$dc" >&2; return 1 ;;
  esac

  if ! is_uint "$thresh" || [ "$thresh" -lt 2 ] || [ "$thresh" -gt 255 ]; then
    echo "ERR: invalid threshold=$thresh (2..255)" >&2
    return 1
  fi

  if ! is_valid_mode "$mode"; then
    echo "ERR: invalid mode=$mode" >&2
    return 1
  fi

  if ! is_valid_aor_mode "$aor_mode"; then
    echo "ERR: invalid aor_mode=$aor_mode" >&2
    return 1
  fi

  if ! is_uint "$aor_custom"; then
    aor_custom=0
  fi

  case "$boot" in
    0|1) ;;
    *) echo "ERR: invalid boot=$boot" >&2; return 1 ;;
  esac

  save_cfg "$boot" "$dc" "$thresh" "$mode" "$aor_mode" "$aor_custom"

  echo "$thresh" > "$PANEL/dc_dimming_threshold" || return 1
  echo "$dc" > "$PANEL/dc_dimming" || return 1

  if [ "$mode" = "240" ]; then
    echo stock > "$PANEL/pwm_freq_mode" || return 1
    echo "OK: mode=240 (stock) dc=$dc thresh=$thresh aor=stock boot=$boot"
    return 0
  fi

  echo "$mode" > "$PANEL/pwm_freq_mode" || return 1
  vrr="$(get_vrr_hz)"

  if [ "$aor_mode" = "off" ]; then
    echo off > "$PANEL/pwm_aor" || return 1
    aor_val="off"
  elif [ "$aor_mode" = "safe" ]; then
    if [ "$vrr" = "96" ] || [ "$vrr" = "48" ]; then
      aor_val="$(safe_aor_for_96hs "$mode")"
      echo "$aor_val" > "$PANEL/pwm_aor" || return 1
    else
      aor_val="safe($(safe_aor_for_120hs "$mode"))"
      echo safe > "$PANEL/pwm_aor" || return 1
    fi
  else
    # Custom AOR lines (kernel enforces [safe_min, 504])
    if [ "$aor_custom" -lt 96 ]; then
      aor_custom=96
    elif [ "$aor_custom" -gt 504 ]; then
      aor_custom=504
    fi
    aor_val="$aor_custom"
    echo "$aor_custom" > "$PANEL/pwm_aor" || return 1
  fi

  echo "OK: mode=$mode vrr=${vrr}Hz dc=$dc thresh=$thresh aor=$aor_val boot=$boot"
}

print_status() {
  local vrr bl dc thresh freq_raw aor_raw bd_raw mtp_bd mtp_98 supported
  load_cfg
  if [ -f "$PANEL/pwm_freq_mode" ]; then
    supported=1
    vrr="$(get_vrr_hz)"
    bl="$(cat "$BL_PATH" 2>/dev/null)"
    dc="$(cat "$PANEL/dc_dimming" 2>/dev/null)"
    thresh="$(cat "$PANEL/dc_dimming_threshold" 2>/dev/null)"
    freq_raw="$(cat "$PANEL/pwm_freq_mode" 2>/dev/null | tr '\n' ' ')"
    aor_raw="$(cat "$PANEL/pwm_aor" 2>/dev/null | tr '\n' ' ')"
    bd_raw="$(cat "$PANEL/pwm_bd_cmd" 2>/dev/null | tr '\n' ' ')"
    if [ -n "$bl" ] && [ "$bl" != "0" ]; then
      echo "BD 0 16" > "$PANEL/read_mtp" 2>/dev/null
      mtp_bd="$(cat "$PANEL/read_mtp" 2>/dev/null | tr '\n' ' ')"
      echo "98 415 6" > "$PANEL/read_mtp" 2>/dev/null
      mtp_98="$(cat "$PANEL/read_mtp" 2>/dev/null | tr '\n' ' ')"
    else
      mtp_bd="panel_off"
      mtp_98="panel_off"
    fi
  else
    supported=0
    vrr="unknown"
    bl="0"
    dc="0"
    thresh="73"
    freq_raw="unsupported"
    aor_raw="unsupported"
    bd_raw="unsupported"
    mtp_bd="unsupported"
    mtp_98="unsupported"
  fi

  echo "SUPPORTED=$supported"
  echo "VRR=$vrr"
  echo "BL=$bl"
  echo "DC=$dc"
  echo "THRESH=$thresh"
  echo "FREQ_RAW=$freq_raw"
  echo "AOR_RAW=$aor_raw"
  echo "BD_RAW=$bd_raw"
  echo "MTP_BD=$mtp_bd"
  echo "MTP_98=$mtp_98"
  echo "CFG_APPLY_ON_BOOT=$APPLY_ON_BOOT"
  echo "CFG_DC_DIMMING=$DC_DIMMING"
  echo "CFG_DC_THRESHOLD=$DC_THRESHOLD"
  echo "CFG_PWM_MODE=$PWM_MODE"
  echo "CFG_AOR_MODE=$AOR_MODE"
  echo "CFG_AOR_CUSTOM=$AOR_CUSTOM"
}

CMD="$1"
case "$CMD" in
  status)
    print_status
    ;;
  apply)
    if [ "$#" -lt 7 ]; then
      echo "ERR: usage: pwm_ctl.sh apply <dc> <thresh> <mode> <aor_mode> <aor_custom> <boot>" >&2
      exit 1
    fi
    apply_values "$2" "$3" "$4" "$5" "$6" "$7"
    ;;
  apply_saved)
    load_cfg
    apply_values "$DC_DIMMING" "$DC_THRESHOLD" "$PWM_MODE" "$AOR_MODE" "$AOR_CUSTOM" "$APPLY_ON_BOOT"
    ;;
  reset)
    apply_values 0 73 240 off 0 0
    ;;
  *)
    echo "ERR: usage: pwm_ctl.sh {status|apply|apply_saved|reset}" >&2
    exit 1
    ;;
esac
