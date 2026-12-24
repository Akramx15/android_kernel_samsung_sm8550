#!/system/bin/sh
# Zero-mount controller for S23 Ultra (S6E3HAE) Kernel V2.3 PWM & Hybrid DC Dimming.
# v1.3.0: Adds 600Hz (0x24) preset, aligns with Kernel V2.3 (0xE1+AOR guard, 60Hz fallback, TE VSYNC gate).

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
RAW_BD=""

load_cfg() {
  RAW_BD=""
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
RAW_BD="$8"
EOF
  chmod 0644 "$path" 2>/dev/null
}

is_uint() {
  case "$1" in
    ''|*[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

is_hex_byte() {
  case "$1" in
    [0-9a-fA-F][0-9a-fA-F]) return 0 ;;
    *) return 1 ;;
  esac
}

to_lower() {
  echo "$1" | tr 'A-F' 'a-f'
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

# Safe minimum AOR lines mapped directly by BD[1] byte (lower-case hex) and VRR.
safe_aor_for_bd1() {
  local b1="$1"
  local vrr="$2"
  if [ "$vrr" = "96" ] || [ "$vrr" = "48" ]; then
    case "$b1" in
      23) echo 320 ;;
      24) echo 280 ;;
      25|26) echo 240 ;;
      27) echo 220 ;;
      28) echo 185 ;;
      29) echo 165 ;;
      2a) echo 155 ;;
      2b) echo 140 ;;
      *) echo 504 ;;
    esac
  else
    case "$b1" in
      23) echo 256 ;;
      24) echo 224 ;;
      25|26) echo 192 ;;
      27) echo 176 ;;
      28) echo 148 ;;
      29) echo 132 ;;
      2a) echo 124 ;;
      2b) echo 112 ;;
      *) echo 504 ;;
    esac
  fi
}

mode_to_bd1() {
  case "$1" in
    240) echo "21" ;;
    480) echo "23" ;;
    600) echo "24" ;;
    720) echo "27" ;;
    850) echo "28" ;;
    960) echo "29" ;;
    1040) echo "2a" ;;
    1200) echo "2b" ;;
    *) echo "21" ;;
  esac
}

bd1_to_mode() {
  case "$(to_lower "$1")" in
    23) echo 480 ;;
    24) echo 600 ;;
    25|26|27) echo 720 ;;
    28) echo 850 ;;
    29) echo 960 ;;
    2a) echo 1040 ;;
    2b) echo 1200 ;;
    *) echo 240 ;;
  esac
}

is_valid_mode() {
  case "$1" in
    240|480|600|720|850|960|1040|1200) return 0 ;;
    *) return 1 ;;
  esac
}

is_valid_aor_mode() {
  case "$1" in
    off|safe|custom) return 0 ;;
    *) return 1 ;;
  esac
}

validate_raw_bd() {
  local b0 b1 b2 b3 b4
  b0="$(to_lower "$1")"
  b1="$(to_lower "$2")"
  b2="$(to_lower "$3")"
  b3="$(to_lower "$4")"
  b4="$(to_lower "$5")"

  is_hex_byte "$b0" && is_hex_byte "$b1" && is_hex_byte "$b2" && is_hex_byte "$b3" && is_hex_byte "$b4" || {
    echo "ERR: raw BD bytes must be 5 two-digit hex values" >&2
    return 1
  }
  case "$b0" in
    e1|e3) ;;
    *) echo "ERR: BD[0] must be e1 or e3" >&2; return 1 ;;
  esac
  case "$b1" in
    21|22|23|24|25|26|27|28|29|2a|2b) ;;
    *) echo "ERR: BD[1] must be in 21..2b (kernel blocks 0x2c..0x2f & 0x0b)" >&2; return 1 ;;
  esac
  return 0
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

validate_common() {
  local dc="$1"
  local thresh="$2"
  local aor_mode="$3"
  local boot="$4"

  if [ ! -f "$PANEL/pwm_freq_mode" ]; then
    echo "ERR: kernel PWM sysfs nodes not found ($PANEL/pwm_freq_mode)" >&2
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

apply_aor_for_bd1() {
  local bd1="$1"
  local aor_mode="$2"
  local aor_custom="$3"
  local vrr aor_val

  if ! is_uint "$aor_custom"; then
    aor_custom=0
  fi

  vrr="$(get_vrr_hz)"
  LAST_VRR_APPLIED="$vrr"

  if [ "$bd1" = "21" ] || [ "$bd1" = "22" ] || [ "$aor_mode" = "off" ]; then
    echo off > "$PANEL/pwm_aor" || return 1
    LAST_AOR_APPLIED="off"
    return 0
  fi

  if [ "$aor_mode" = "safe" ]; then
    if [ "$vrr" = "96" ] || [ "$vrr" = "48" ]; then
      aor_val="$(safe_aor_for_bd1 "$bd1" "$vrr")"
      echo "$aor_val" > "$PANEL/pwm_aor" || return 1
      LAST_AOR_APPLIED="$aor_val"
    else
      aor_val="safe($(safe_aor_for_bd1 "$bd1" 120))"
      echo safe > "$PANEL/pwm_aor" || return 1
      LAST_AOR_APPLIED="$aor_val"
    fi
  else
    if [ "$aor_custom" -lt 96 ]; then
      aor_custom=96
    elif [ "$aor_custom" -gt 504 ]; then
      aor_custom=504
    fi
    echo "$aor_custom" > "$PANEL/pwm_aor" || return 1
    LAST_AOR_APPLIED="$aor_custom"
  fi
  return 0
}

write_hw_preset() {
  local dc="$1"
  local thresh="$2"
  local mode="$3"
  local aor_mode="$4"
  local aor_custom="$5"
  local bd1

  echo "$thresh" > "$PANEL/dc_dimming_threshold" || return 1
  echo "$dc" > "$PANEL/dc_dimming" || return 1

  if [ "$mode" = "240" ]; then
    echo stock > "$PANEL/pwm_freq_mode" || return 1
    LAST_AOR_APPLIED="stock"
    LAST_VRR_APPLIED="$(get_vrr_hz)"
    return 0
  fi

  echo "$mode" > "$PANEL/pwm_freq_mode" || return 1
  bd1="$(mode_to_bd1 "$mode")"
  apply_aor_for_bd1 "$bd1" "$aor_mode" "$aor_custom" || return 1
  return 0
}

write_hw_raw() {
  local dc="$1"
  local thresh="$2"
  local raw="$3"
  local aor_mode="$4"
  local aor_custom="$5"
  local b0 b1 b2 b3 b4

  set -- $raw
  b0="$(to_lower "$1")"
  b1="$(to_lower "$2")"
  b2="$(to_lower "$3")"
  b3="$(to_lower "$4")"
  b4="$(to_lower "$5")"
  validate_raw_bd "$b0" "$b1" "$b2" "$b3" "$b4" || return 1

  echo "$thresh" > "$PANEL/dc_dimming_threshold" || return 1
  echo "$dc" > "$PANEL/dc_dimming" || return 1

  if [ "$b1" = "21" ] && [ "$b0" = "e3" ] && [ "$b2" = "01" ] && [ "$b3" = "03" ] && [ "$b4" = "03" ]; then
    echo stock > "$PANEL/pwm_freq_mode" || return 1
    LAST_AOR_APPLIED="stock"
    LAST_VRR_APPLIED="$(get_vrr_hz)"
    return 0
  fi

  echo "$b0 $b1 $b2 $b3 $b4" > "$PANEL/pwm_bd_cmd" || return 1
  apply_aor_for_bd1 "$b1" "$aor_mode" "$aor_custom" || return 1
  return 0
}

start_revert_timer() {
  local tok
  tok="$(date +%s)_$$"
  echo "$tok" > "$TEST_TOK"
  (
    sleep 6
    if [ -f "$TEST_TOK" ] && [ "$(cat "$TEST_TOK" 2>/dev/null)" = "$tok" ]; then
      rm -f "$TEST_TOK" "$TEST_PID"
      sh "$MODDIR/pwm_ctl.sh" revert >/dev/null 2>&1
    fi
  ) </dev/null >/dev/null 2>&1 &
  echo "$!" > "$TEST_PID"
}

prepare_test_backup() {
  if [ -f "$TEST_PID" ]; then
    local oldpid
    oldpid="$(cat "$TEST_PID" 2>/dev/null)"
    is_uint "$oldpid" && kill "$oldpid" 2>/dev/null
    rm -f "$TEST_PID" "$TEST_TOK"
  fi
  if [ ! -f "$TEST_BAK" ]; then
    snapshot_live_to_backup
  fi
}

snapshot_live_to_backup() {
  local dc thresh bd_raw aor_raw mode aor_mode aor_custom raw_bd
  load_cfg
  dc="$(cat "$PANEL/dc_dimming" 2>/dev/null)"
  case "$dc" in 0|1) ;; *) dc="$DC_DIMMING" ;; esac
  thresh="$(cat "$PANEL/dc_dimming_threshold" 2>/dev/null)"
  is_uint "$thresh" || thresh="$DC_THRESHOLD"

  raw_bd=""
  mode=240
  bd_raw="$(cat "$PANEL/pwm_bd_cmd" 2>/dev/null)"
  case "$bd_raw" in
    *"active: "*)
      raw_bd="$(echo "$bd_raw" | sed -n 's/.*active: \([0-9a-fA-F ]*\).*/\1/p' | tr -s ' ')"
      set -- $raw_bd
      if [ "$#" -ge 5 ] && validate_raw_bd "$1" "$2" "$3" "$4" "$5" 2>/dev/null; then
        raw_bd="$(to_lower "$1") $(to_lower "$2") $(to_lower "$3") $(to_lower "$4") $(to_lower "$5")"
        mode="$(bd1_to_mode "$2")"
      else
        raw_bd=""
      fi
      ;;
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

  save_cfg_file "$TEST_BAK" "$APPLY_ON_BOOT" "$dc" "$thresh" "$mode" "$aor_mode" "$aor_custom" "$raw_bd"
}

restore_backup() {
  local src
  if [ -f "$TEST_BAK" ]; then
    src="$TEST_BAK"
  else
    src="$CFG"
  fi
  APPLY_ON_BOOT=0; DC_DIMMING=0; DC_THRESHOLD=73; PWM_MODE=240; AOR_MODE=off; AOR_CUSTOM=0; RAW_BD=""
  [ -f "$src" ] && . "$src"
  [ -f "$TEST_BAK" ] && rm -f "$TEST_BAK"

  if [ -n "$RAW_BD" ]; then
    write_hw_raw "$DC_DIMMING" "$DC_THRESHOLD" "$RAW_BD" "$AOR_MODE" "$AOR_CUSTOM" >/dev/null 2>&1
    echo "OK: reverted raw=[$RAW_BD] dc=$DC_DIMMING aor=$AOR_MODE($AOR_CUSTOM)"
  else
    write_hw_preset "$DC_DIMMING" "$DC_THRESHOLD" "$PWM_MODE" "$AOR_MODE" "$AOR_CUSTOM" >/dev/null 2>&1
    echo "OK: reverted mode=$PWM_MODE dc=$DC_DIMMING aor=$AOR_MODE($AOR_CUSTOM)"
  fi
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
    vrr="unknown"; bl="0"; dc="0"; thresh="73"
    freq_raw="unsupported"; aor_raw="unsupported"; bd_raw="unsupported"
    mtp_bd="unsupported"; mtp_98="unsupported"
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
  echo "CFG_RAW_BD=$RAW_BD"
}

CMD="$1"
case "$CMD" in
  status)
    print_status
    ;;
  apply|confirm)
    [ "$#" -lt 7 ] && { echo "ERR: usage: pwm_ctl.sh $CMD <dc> <thresh> <mode> <aor_mode> <aor_custom> <boot>" >&2; exit 1; }
    validate_common "$2" "$3" "$5" "$7" || exit 1
    is_valid_mode "$4" || { echo "ERR: invalid mode=$4" >&2; exit 1; }
    cancel_test_timer
    save_cfg_file "$CFG" "$7" "$2" "$3" "$4" "$5" "$6" ""
    write_hw_preset "$2" "$3" "$4" "$5" "$6" || exit 1
    echo "OK: mode=$4 vrr=${LAST_VRR_APPLIED}Hz dc=$2 thresh=$3 aor=$LAST_AOR_APPLIED boot=$7"
    ;;
  confirm_raw)
    [ "$#" -lt 11 ] && { echo "ERR: usage: pwm_ctl.sh confirm_raw <dc> <thresh> <b0> <b1> <b2> <b3> <b4> <aor_mode> <aor_custom> <boot>" >&2; exit 1; }
    validate_common "$2" "$3" "$9" "${11}" || exit 1
    validate_raw_bd "$4" "$5" "$6" "$7" "$8" || exit 1
    RAW="$(to_lower "$4") $(to_lower "$5") $(to_lower "$6") $(to_lower "$7") $(to_lower "$8")"
    MODE="$(bd1_to_mode "$5")"
    cancel_test_timer
    save_cfg_file "$CFG" "${11}" "$2" "$3" "$MODE" "$9" "${10}" "$RAW"
    write_hw_raw "$2" "$3" "$RAW" "$9" "${10}" || exit 1
    echo "OK: saved raw=[$RAW] vrr=${LAST_VRR_APPLIED}Hz aor=$LAST_AOR_APPLIED boot=${11}"
    ;;
  test)
    [ "$#" -lt 6 ] && { echo "ERR: usage: pwm_ctl.sh test <dc> <thresh> <mode> <aor_mode> <aor_custom>" >&2; exit 1; }
    validate_common "$2" "$3" "$5" 0 || exit 1
    is_valid_mode "$4" || { echo "ERR: invalid mode=$4" >&2; exit 1; }
    prepare_test_backup
    write_hw_preset "$2" "$3" "$4" "$5" "$6" || exit 1
    start_revert_timer
    echo "OK: testing mode=$4 vrr=${LAST_VRR_APPLIED}Hz aor=$LAST_AOR_APPLIED (auto-revert in 6s)"
    ;;
  test_raw)
    [ "$#" -lt 10 ] && { echo "ERR: usage: pwm_ctl.sh test_raw <dc> <thresh> <b0> <b1> <b2> <b3> <b4> <aor_mode> <aor_custom>" >&2; exit 1; }
    validate_common "$2" "$3" "$9" 0 || exit 1
    validate_raw_bd "$4" "$5" "$6" "$7" "$8" || exit 1
    RAW="$(to_lower "$4") $(to_lower "$5") $(to_lower "$6") $(to_lower "$7") $(to_lower "$8")"
    prepare_test_backup
    write_hw_raw "$2" "$3" "$RAW" "$9" "${10}" || exit 1
    start_revert_timer
    echo "OK: testing raw=[$RAW] vrr=${LAST_VRR_APPLIED}Hz aor=$LAST_AOR_APPLIED (auto-revert in 6s)"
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
    validate_common "$DC_DIMMING" "$DC_THRESHOLD" "$AOR_MODE" "$APPLY_ON_BOOT" || exit 1
    if [ -n "$RAW_BD" ]; then
      write_hw_raw "$DC_DIMMING" "$DC_THRESHOLD" "$RAW_BD" "$AOR_MODE" "$AOR_CUSTOM" || exit 1
      echo "OK: applied saved raw=[$RAW_BD] vrr=${LAST_VRR_APPLIED}Hz aor=$LAST_AOR_APPLIED"
    else
      write_hw_preset "$DC_DIMMING" "$DC_THRESHOLD" "$PWM_MODE" "$AOR_MODE" "$AOR_CUSTOM" || exit 1
      echo "OK: applied saved mode=$PWM_MODE vrr=${LAST_VRR_APPLIED}Hz aor=$LAST_AOR_APPLIED"
    fi
    ;;
  reset)
    cancel_test_timer
    save_cfg_file "$CFG" 0 0 73 240 off 0 ""
    write_hw_preset 0 73 240 off 0 || exit 1
    echo "OK: reset to stock"
    ;;
  *)
    echo "ERR: usage: pwm_ctl.sh {status|apply|confirm|confirm_raw|test|test_raw|revert|apply_saved|reset}" >&2
    exit 1
    ;;
esac
