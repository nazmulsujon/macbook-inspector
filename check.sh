#!/bin/bash
# MacBook inspector: read-only hardware and lock check for a used MacBook.
# https://github.com/nazmulsujon/macbook-inspector
#
#   curl -fsSL https://macbook-inspector.vercel.app/check.sh | bash
#   curl -fsSL https://macbook-inspector.vercel.app/check.sh | bash -s -- --quick   (skips the 2-minute load test)
#
# - Uses only tools that ship with macOS. Installs nothing and changes no settings.
# - Never asks for a password and never uses sudo.
# - Sends nothing anywhere. The result is only printed in this window.
# - Doesn't print the owner's name, Apple Account, computer name or network names.
# - The load test counts its work in a temporary folder and deletes it at the end.
#
# Written for the bash 3.2 that macOS includes.

VERSION=0.1
export LC_ALL=C

have() { command -v "$1" >/dev/null 2>&1; }

# field "Label" <text>: value of the first "Label: value" line
field() { printf '%s\n' "$2" | sed -n "s|^[[:space:]]*$1:[[:space:]]*||p" | head -n 1; }

# regnum Key <ioreg text>: value of a top-level "Key" = number line
regnum() { printf '%s\n' "$2" | sed -n "s/^[ |]*\"$1\" = \([0-9][0-9]*\)[[:space:]]*\$/\1/p" | head -n 1; }

section() { printf '\n%s\n' "$1"; }

# row STATUS "Label" "Value"; an empty value is always reported as unknown, never as a pass
row() {
  local s="$1" v="$3"
  if [ -z "$v" ]; then s='?'; v='could not read'; fi
  case "$s" in
    ok) s='[ OK ]' ;; warn) s='[WARN]' ;; bad) s='[BAD ]' ;; '?') s='[ ?? ]' ;; *) s='[info]' ;;
  esac
  printf '  %s %-20s %s\n' "$s" "$2" "$v"
}

LOAD_DIR=''
LOAD_PIDS=''
cleanup() {
  local p
  if [ -n "$LOAD_DIR" ]; then
    touch "$LOAD_DIR/stop" 2>/dev/null
    for p in $LOAD_PIDS; do wait "$p" 2>/dev/null; done
    rm -rf "$LOAD_DIR"
  fi
  LOAD_DIR=''
  LOAD_PIDS=''
}

# One worker per core hashes 16 MB blocks and records each finished block.
worker() {
  while [ ! -e "$1/stop" ]; do
    head -c 16777216 /dev/zero | openssl dgst -sha256 >/dev/null 2>&1 || return
    echo x >> "$1/w$2"
  done
}
blocks() { cat "$LOAD_DIR"/w* 2>/dev/null | wc -l | tr -d ' '; }

load_test() {
  local cores="$1" i t a b c d early late change therm
  if ! have openssl; then row '?' 'Load test' ''; return; fi
  LOAD_DIR=$(mktemp -d "${TMPDIR:-/tmp}/mbi.XXXXXX") || { LOAD_DIR=''; row '?' 'Load test' ''; return; }
  i=0
  while [ "$i" -lt "$cores" ]; do
    worker "$LOAD_DIR" "$i" &
    LOAD_PIDS="$LOAD_PIDS $!"
    i=$((i + 1))
  done
  # Compare finished blocks in seconds 5-25 with the last 20 seconds.
  a=0; b=0; c=0; t=0
  while [ "$t" -lt "$LOAD_SECS" ]; do
    [ "$t" -eq 5 ] && a=$(blocks)
    [ "$t" -eq 25 ] && b=$(blocks)
    [ "$t" -eq $((LOAD_SECS - 20)) ] && c=$(blocks)
    [ -t 2 ] && printf '\r  Load test: %s seconds left, all cores busy (Ctrl+C stops everything) ' "$((LOAD_SECS - t))" >&2
    sleep 1
    t=$((t + 1))
  done
  d=$(blocks)
  therm=$(pmset -g therm 2>/dev/null)
  [ -t 2 ] && printf '\r%75s\r' '' >&2
  cleanup
  early=$((b - a)); late=$((d - c))
  if [ "$early" -le 0 ] || [ "$late" -le 0 ]; then row '?' 'Load test' ''; return; fi
  change=$((late * 100 / early))
  row info 'Load test' "finished without a crash; speed at the end was ${change}% of the start"
  row info 'Raw counts' "$cores cores, $early blocks early, $late blocks late, ${LOAD_SECS}s"
  i=$(printf '%s\n' "$therm" | sed -n 's/.*CPU_Speed_Limit[^0-9]*\([0-9][0-9]*\).*/\1/p' | head -n 1)
  [ -n "$i" ] && row info 'CPU speed limit' "${i}%"
}

main() {
  local quick='' arm hw power batt bridge disk enroll name chip mem serial short lock cond cap cyc design raw s v
  LOAD_SECS=${MBI_LOAD_SECS:-120}
  [ "$1" = '--quick' ] && quick=1
  if [ "$(uname -s)" != 'Darwin' ]; then echo 'This check only runs on a Mac.' >&2; return 1; fi
  trap 'cleanup' EXIT
  trap 'cleanup; exit 130' INT TERM

  echo '===== MacBook inspector: start ====='
  echo "Script $VERSION. Read-only: nothing is installed, changed or sent."
  echo 'Collecting information, this can take up to a minute...'

  arm=$(sysctl -n hw.optional.arm64 2>/dev/null)
  hw=$(system_profiler SPHardwareDataType 2>/dev/null)
  power=$(system_profiler SPPowerDataType 2>/dev/null)
  batt=$(ioreg -rn AppleSmartBattery 2>/dev/null)
  disk=$(diskutil info disk0 2>/dev/null)

  section 'MODEL'
  name=$(ioreg -rd1 -k product-name 2>/dev/null | sed -n 's/.*"product-name" = <"\([^"]*\)".*/\1/p' | head -n 1)
  [ -z "$name" ] && name=$(field 'Model Name' "$hw")
  row info 'Model' "$name"
  row info 'Identifier' "$(sysctl -n hw.model 2>/dev/null)"
  chip=$(field 'Chip' "$hw")
  [ -z "$chip" ] && chip=$(sysctl -n machdep.cpu.brand_string 2>/dev/null)
  row info 'Chip' "$chip"
  mem=$(sysctl -n hw.memsize 2>/dev/null)
  [ -n "$mem" ] && mem="$((mem / 1073741824)) GB"
  row info 'Memory' "$mem"
  row info 'Storage' "$(field 'Disk Size' "$disk" | sed 's/ (.*//')"
  v=$(field 'SMART Status' "$disk")
  case "$v" in Verified) s=ok ;; Failing) s=bad ;; *) s='?' ;; esac
  row "$s" 'Storage SMART' "$v"
  row info 'macOS' "$(sw_vers -productVersion 2>/dev/null) ($(sw_vers -buildVersion 2>/dev/null))"
  serial=$(field 'Serial Number (system)' "$hw")
  [ -z "$serial" ] && serial=$(ioreg -rd1 -c IOPlatformExpertDevice 2>/dev/null | sed -n 's/.*"IOPlatformSerialNumber" = "\([^"]*\)".*/\1/p' | head -n 1)
  short=''
  [ "${#serial}" -ge 8 ] && short="ends in ${serial#"${serial%????}"} (${#serial} characters, rest hidden)"
  row info 'Serial number' "$short"

  section 'LOCKS'
  lock=$(field 'Activation Lock Status' "$hw")
  bridge=''
  [ "$arm" != 1 ] && bridge=$(system_profiler SPiBridgeDataType 2>/dev/null | grep -c 'T2')
  case "$lock" in
    Disabled) row ok 'Activation Lock' 'off' ;;
    Enabled) row bad 'Activation Lock' 'ON: the owner must sign out of their Apple Account' ;;
    *) if [ -n "$hw" ] && [ "$arm" != 1 ] && [ "$bridge" = 0 ]; then row info 'Activation Lock' 'not supported on this Intel Mac (no T2 chip)'
       else row '?' 'Activation Lock' "$lock"; fi ;;
  esac
  # Only whether the entry exists is checked; its content is never read out.
  if nvram fmm-mobileme-token-FMM >/dev/null 2>&1; then row bad 'Find My' 'ON for this Mac'
  else row info 'Find My' 'no Find My entry in NVRAM (not proof that it is off)'; fi
  if defaults read MobileMeAccounts Accounts 2>/dev/null | grep -q AccountID; then
    row warn 'Apple Account' 'signed in on this user account'
  else row info 'Apple Account' 'none found on this user account'; fi

  enroll=$(profiles status -type enrollment 2>/dev/null)
  for s in 'Enrolled via DEP' 'MDM enrollment'; do
    v=$(field "$s" "$enroll")
    case "$v" in No*) row ok "$s" 'No' ;; Yes*) row bad "$s" "$v" ;; *) row '?' "$s" '' ;; esac
  done
  if [ "$arm" = 1 ]; then row ok 'Firmware password' 'does not apply to Apple silicon'
  else row '?' 'Firmware password' 'Intel Mac: check by hand (hold Option at startup)'; fi

  section 'BATTERY'
  cyc=$(field 'Cycle Count' "$power")
  [ -z "$cyc" ] && cyc=$(regnum CycleCount "$batt")
  s=info
  case "$cyc" in ''|*[!0-9]*) cyc='' ;; *) if [ "$cyc" -le 500 ]; then s=ok; elif [ "$cyc" -le 850 ]; then s=warn; else s=bad; fi ;; esac
  row "$s" 'Cycle count' "$cyc"
  cond=$(field 'Condition' "$power")
  case "$cond" in Normal|Good) s=ok ;; Service*|Replace*|Check*|Poor|Fair) s=bad ;; *) s='?' ;; esac
  row "$s" 'Condition' "$cond"
  cap=$(field 'Maximum Capacity' "$power" | tr -d ' %')
  case "$cap" in
    ''|*[!0-9]*) row '?' 'Maximum capacity' '' ;;
    *) if [ "$cap" -ge 85 ]; then s=ok; elif [ "$cap" -ge 80 ]; then s=warn; else s=bad; fi; row "$s" 'Maximum capacity' "$cap%" ;;
  esac
  design=$(regnum DesignCapacity "$batt")
  raw=$(regnum AppleRawMaxCapacity "$batt")
  [ -z "$raw" ] && raw=$(regnum NominalChargeCapacity "$batt")
  if [ -n "$design" ] && [ -n "$raw" ] && [ "$design" -gt 0 ]; then
    row info 'Raw capacity' "$raw of $design mAh ($((raw * 100 / design))%)"
  fi
  # Everything below "AC Charger Information" describes the charger.
  v=$(printf '%s\n' "$power" | sed -n '/AC Charger Information/,$p')
  if [ "$(field 'Connected' "$v")" = Yes ]; then
    row info 'Charger' "$(field 'Wattage (W)' "$v") W, $(field 'Manufacturer' "$v") $(field 'Name' "$v")"
    row info 'Charging' "$(field 'Charging' "$v")"
  else row info 'Charger' 'not connected (plug it in and run again to check it)'; fi

  section 'HARDWARE'
  v=$(system_profiler SPCameraDataType 2>/dev/null | grep -Eic 'facetime|built-in|macbook')
  if [ "${v:-0}" -gt 0 ]; then row ok 'Built-in camera' 'found'; else row '?' 'Built-in camera' ''; fi
  v=$(system_profiler SPAirPortDataType 2>/dev/null)
  if [ -n "$(field 'Card Type' "$v")" ]; then row ok 'Wi-Fi card' 'found'; else row '?' 'Wi-Fi card' ''; fi
  s=$(field 'Signal / Noise' "$v")
  if [ -n "$s" ]; then row info 'Wi-Fi signal' "$s"; else row info 'Wi-Fi signal' 'not connected'; fi
  v=$(field 'State' "$(system_profiler SPBluetoothDataType 2>/dev/null)")
  case "$v" in On) row ok 'Bluetooth' 'on' ;; Off) row info 'Bluetooth' 'found, turned off' ;; *) row '?' 'Bluetooth' '' ;; esac
  v=/Library/Logs/DiagnosticReports
  if [ -r "$v" ] && [ -x "$v" ]; then
    s=$(find "$v" \( -name '*.panic' -o -name 'panic-*' \) -mtime -90 2>/dev/null | wc -l | tr -d ' ')
    if [ "$s" -eq 0 ]; then row ok 'System crashes' 'no reports in the last 90 days'
    else row warn 'System crashes' "$s report(s) in the last 90 days"; fi
  else row '?' 'System crashes' ''; fi

  section 'HEAT'
  if [ -n "$quick" ]; then row info 'Load test' 'skipped (--quick)'
  else load_test "$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"; fi

  section 'FOR THE DEVELOPER'
  v=$(system_profiler -listDataTypes 2>/dev/null | grep -Ei 'part|repair|service|ibridge|secure' | tr -d ' ' | tr '\n' ' ')
  echo "  report types: ${v:-none}"
  echo "  arm64=${arm:-0} t2=${bridge:-n/a} lock='${lock:-missing}' bash=$BASH_VERSION"
  echo
  echo 'This does not replace erasing the Mac in front of you. That is the final proof it is not locked.'
  echo '===== MacBook inspector: end ====='
}

main "$@"
