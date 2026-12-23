#!/system/bin/sh
# Zero-mount controller for S23 Ultra (S6E3HAE) Kernel V2 PWM & Hybrid DC Dimming.
# v1.1.0: Adds detached 6-second auto-revert Test Mode (test / confirm / revert).

MODDIR="${0%/*}"
CFG="$MODDIR/config.sh"
TEST_BAK="$MODDIR/.test_backup.sh"
TEST_PID="$MODDIR/.test_timer.pid"
TEST_TOK="$MODDIR/.test_token"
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

save_cfg_file() {
  local path="$1"
  cat > "$path" <<EOF
APPLY_ON_BOOT=$2
DC_DIMMING=$3
DC_THRESHOLD=$4
PWM_MODE=$5
AOR_MODE=$6
AOR_CUSTOM=$7
EOF
  chmod 0644 "$path" 2>/dev/null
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

cancel_test_timer() {
  if [ -f "$TEST_PID" ]; then
    local pid
    pid="$(cat "$TEST_PID" 2>/dev/null)"
    if is_uint "$pid"; then
      kill "$pid" 2>/dev/null
    fi
  fi
  rm -f "$TEST_PID" "$TEST_TOK" "$TEST_BAK"
}

validate_args() {
  local dc="$1"
  local thresh="$2"
  local mode="$3"
  local aor_mode="$4"
  local boot="$5"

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
  case "$boot" in
    0|1) ;;
    *) echo "ERR: invalid boot=$boot" >&2; return 1 ;;
  esac
  return 0
}

write_hw_values() {
  local dc="$1"
  local thresh="$2"
  local mode="$3"
  local aor_mode="$4"
  local aor_custom="$5"
  local vrr aor_val

  if ! is_uint "$aor_custom"; then
    aor_custom=0
  fi

  echo "$thresh" > "$PANEL/dc_dimming_threshold" || return 1
  echo "$dc" > "$PANEL/dc_dimming" || return 1

  if [ "$mode" = "240" ]; then
    echo stock > "$PANEL/pwm_freq_mode" || return 1
    LAST_AOR_APPLIED="stock"
    LAST_VRR_APPLIED="$(get_vrr_hz)"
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
    if [ "$aor_custom" -lt 96 ]; then
      aor_custom=96
    elif [ "$aor_custom" -gt 504 ]; then
      aor_custom=504
    fi
    aor_val="$aor_custom"
    echo "$aor_custom" > "$PANEL/pwm_aor" || return 1
  fi

  LAST_AOR_APPLIED="$aor_val"
  LAST_VRR_APPLIED="$vrr"
  return 0
}

apply_values() {
  local dc="$1"
  local thresh="$2"
  local mode="$3"
  local aor_mode="$4"
  local aor_custom="$5"
  local boot="$6"

  validate_args "$dc" "$thresh" "$mode" "$aor_mode" "$boot" || return 1
  cancel_test_timer
  save_cfg_file "$CFG" "$boot" "$dc" "$thresh" "$mode" "$aor_mode" "$aor_custom"
  write_hw_values "$dc" "$thresh" "$mode" "$aor_mode" "$aor_custom" || return 1
  echo "OK: mode=$mode vrr=${LAST_VRR_APPLIED}Hz dc=$dc thresh=$thresh aor=$LAST_AOR_APPLIED boot=$boot"
}

snapshot_live_to_backup() {
  local dc thresh freq_raw aor_raw mode aor_mode aor_custom
  load_cfg
  dc="$(cat "$PANEL/dc_dimming" 2>/dev/null)"
  case "$dc" in 0|1) ;; *) dc="$DC_DIMMING" ;; esac
  thresh="$(cat "$PANEL/dc_dimming_threshold" 2>/dev/null)"
  is_uint "$thresh" || thresh="$DC_THRESHOLD"

  freq_raw="$(cat "$PANEL/pwm_freq_mode" 2>/dev/null)"
  case "$freq_raw" in
    *"active ("*)
      mode="$(echo "$freq_raw" | sed -n 's/.*active (\([0-9]*\)hz.*/\1/p')"
      is_valid_mode "$mode" || mode=240
      ;;
    *) mode=240 ;;
  esac

  aor_raw="$(cat "$PANEL/pwm_aor" 2>/dev/null)"
  case "$aor_raw" in
    *"active: "*)
      aor_custom="$(echo "$aor_raw" | sed -n 's/.*active: \([0-9]*\).*/\1/p')"
      if is_uint "$aor_custom" && [ "$aor_custom" -gt 0 ]; then
        aor_mode="custom"
      else
        aor_mode="off"
        aor_custom=0
      fi
      ;;
    *)
      aor_mode="off"
      aor_custom=0
      ;;
  esac

  save_cfg_file "$TEST_BAK" "$APPLY_ON_BOOT" "$dc" "$thresh" "$mode" "$aor_mode" "$aor_custom"
}

restore_backup() {
  if [ -f "$TEST_BAK" ]; then
    local b_boot b_dc b_th b_mode b_am b_ac
    . "$TEST_BAK"
    b_boot="${APPLY_ON_BOOT:-0}"
    b_dc="${DC_DIMMING:-0}"
    b_th="${DC_THRESHOLD:-73}"
    b_mode="${PWM_MODE:-240}"
    b_am="${AOR_MODE:-off}"
    b_ac="${AOR_CUSTOM:-0}"
    rm -f "$TEST_BAK"
    write_hw_values "$b_dc" "$b_th" "$b_mode" "$b_am" "$b_ac" >/dev/null 2>&1
    echo "OK: reverted mode=$b_mode dc=$b_dc aor=$b_am($b_ac)"
  else
    load_cfg
    write_hw_values "$DC_DIMMING" "$DC_THRESHOLD" "$PWM_MODE" "$AOR_MODE" "$AOR_CUSTOM" >/dev/null 2>&1
    echo "OK: reverted to saved config mode=$PWM_MODE dc=$DC_DIMMING"
  fi
}

run_test_mode() {
  local dc="$1"
  local thresh="$2"
  local mode="$3"
  local aor_mode="$4"
  local aor_custom="$5"
  local tok

  validate_args "$dc" "$thresh" "$mode" "$aor_mode" 0 || return 1

  # Preserve the original live state if no test is currently running; otherwise cancel prior timer only.
  if [ -f "$TEST_PID" ]; then
    local oldpid
    oldpid="$(cat "$TEST_PID" 2>/dev/null)"
    is_uint "$oldpid" && kill "$oldpid" 2>/dev/null
    rm -f "$TEST_PID" "$TEST_TOK"
  fi
  if [ ! -f "$TEST_BAK" ]; then
    snapshot_live_to_backup
  fi

  write_hw_values "$dc" "$thresh" "$mode" "$aor_mode" "$aor_custom" || return 1

  tok="$(date +%s)_$$"
  echo "$tok" > "$TEST_TOK"

  # Detached 6-second auto-revert timer (closed stdio so ksu.exec returns immediately)
  (
    sleep 6
    if [ -f "$TEST_TOK" ] && [ "$(cat "$TEST_TOK" 2>/dev/null)" = "$tok" ]; then
      rm -f "$TEST_TOK" "$TEST_PID"
      sh "$MODDIR/pwm_ctl.sh" revert >/dev/null 2>&1
    fi
  ) </dev/null >/dev/null 2>&1 &
  echo "$!" > "$TEST_PID"

  echo "OK: testing mode=$mode vrr=${LAST_VRR_APPLIED}Hz aor=$LAST_AOR_APPLIED (auto-revert in 6s)"
}

print_status() {
  local vrr bl dc thresh freq_raw aor_raw bd_raw mtp_bd mtp_98 supported test_active
  load_cfg
  if [ -f "$TEST_TOK" ]; then
    test_active=1
  else
    test_active=0
  fi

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
  echo "TEST_ACTIVE=$test_active"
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
  apply|confirm)
    if [ "$#" -lt 7 ]; then
      echo "ERR: usage: pwm_ctl.sh $CMD <dc> <thresh> <mode> <aor_mode> <aor_custom> <boot>" >&2
      exit 1
    fi
    apply_values "$2" "$3" "$4" "$5" "$6" "$7"
    ;;
  test)
    if [ "$#" -lt 6 ]; then
      echo "ERR: usage: pwm_ctl.sh test <dc> <thresh> <mode> <aor_mode> <aor_custom>" >&2
      exit 1
    fi
    run_test_mode "$2" "$3" "$4" "$5" "$6"
    ;;
  revert)
    if [ -f "$TEST_PID" ]; then
      oldpid="$(cat "$TEST_PID" 2>/dev/null)"
      is_uint "$oldpid" && kill "$oldpid" 2>/dev/null
    fi
    rm -f "$TEST_PID" "$TEST_TOK"
    restore_backup
    ;;
  apply_saved)
    load_cfg
    apply_values "$DC_DIMMING" "$DC_THRESHOLD" "$PWM_MODE" "$AOR_MODE" "$AOR_CUSTOM" "$APPLY_ON_BOOT"
    ;;
  reset)
    apply_values 0 73 240 off 0 0
    ;;
  *)
    echo "ERR: usage: pwm_ctl.sh {status|apply|confirm|test|revert|apply_saved|reset}" >&2
    exit 1
    ;;
esac
