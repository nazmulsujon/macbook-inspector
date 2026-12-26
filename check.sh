#!/bin/bash
# MacBook inspector: read-only hardware and lock check for a used MacBook.
# https://github.com/nazmulsujon/macbook-inspector
#
#   curl -fsSL https://macbook-inspector.vercel.app/check.sh | bash
#   curl -fsSL https://macbook-inspector.vercel.app/check.sh | bash -s -- --quick   (skips the 2-minute load test)
#
# - Uses only tools that ship with macOS. Installs nothing and changes no settings.
# - Never asks for a password and never uses sudo.
# - Sends nothing anywhere. The result is only printed in this window, also as a QR code
#   and link that fill in the checklist page. The page reads it in the browser; the part of
#   a link after # is never sent to the website.
# - Doesn't print the owner's name, Apple Account, computer name or network names.
# - The load test counts its work in a temporary folder and deletes it at the end.
#
# Written for the bash 3.2 that macOS includes.

VERSION=0.2
SITE='https://macbook-inspector.vercel.app/'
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

# qr_rows <text>: a QR code as rows of 0 and 1. macOS has no QR command, so this small
# encoder (byte mode, error correction L, versions 1-9) runs in the built-in JavaScript.
qr_rows() {
  have osascript || return 1
  osascript -l JavaScript - "$1" 2>/dev/null <<'QRJS'
function run(argv) {
  var s = argv[0], i, j, k, v;
  var TOTAL = [0, 26, 44, 70, 100, 134, 172, 196, 242, 292], EC = [0, 7, 10, 15, 20, 26, 18, 20, 24, 30];
  for (v = 1; v < 10; v++) if (TOTAL[v] - EC[v] * (v > 5 ? 2 : 1) - 2 >= s.length) break;
  if (v > 9) return '';
  var nb = v > 5 ? 2 : 1, ec = EC[v], nd = TOTAL[v] - ec * nb, bits = [];
  function put(x, n) { while (n--) bits.push((x >> n) & 1); }
  put(4, 4); put(s.length, 8);
  for (i = 0; i < s.length; i++) put(s.charCodeAt(i) & 255, 8);
  put(0, Math.min(4, nd * 8 - bits.length));
  while (bits.length % 8) bits.push(0);
  for (i = 0; bits.length < nd * 8; i++) put(i % 2 ? 17 : 236, 8);
  var data = [];
  for (i = 0; i < nd; i++) data.push(parseInt(bits.slice(i * 8, i * 8 + 8).join(''), 2));
  function mul(a, b) { var r = 0; while (b) { if (b & 1) r ^= a; a <<= 1; if (a & 256) a ^= 285; b >>= 1; } return r; }
  var gen = [1], root = 1;
  for (i = 0; i < ec; i++) {
    var g2 = gen.concat([0]);
    for (j = 0; j < gen.length; j++) g2[j + 1] ^= mul(gen[j], root);
    gen = g2; root = mul(root, 2);
  }
  var blocks = [], ecs = [], len = nd / nb;
  for (i = 0; i < nb; i++) {
    var b = data.slice(i * len, i * len + len), r = b.slice();
    for (j = 0; j < ec; j++) r.push(0);
    for (j = 0; j < len; j++) { var f = r[j]; if (f) for (k = 0; k <= ec; k++) r[j + k] ^= mul(gen[k], f); }
    blocks.push(b); ecs.push(r.slice(len));
  }
  var out = [];
  for (j = 0; j < len; j++) for (i = 0; i < nb; i++) out.push(blocks[i][j]);
  for (j = 0; j < ec; j++) for (i = 0; i < nb; i++) out.push(ecs[i][j]);
  var n = 17 + 4 * v, m = [], fix = [];
  for (i = 0; i < n; i++) { m.push([]); fix.push([]); for (j = 0; j < n; j++) { m[i].push(0); fix[i].push(0); } }
  function set(y, x, d) { if (y >= 0 && x >= 0 && y < n && x < n) { m[y][x] = d ? 1 : 0; fix[y][x] = 1; } }
  for (i = 0; i < n; i++) { set(6, i, i % 2 == 0); set(i, 6, i % 2 == 0); }
  [[3, 3], [3, n - 4], [n - 4, 3]].forEach(function (c) {
    for (var y = -4; y < 5; y++) for (var x = -4; x < 5; x++) { var d = Math.max(Math.abs(y), Math.abs(x)); set(c[0] + y, c[1] + x, d != 2 && d != 4); }
  });
  var al = v < 2 ? [] : v < 7 ? [6, n - 7] : [6, (n - 1) / 2, n - 7];
  al.forEach(function (cy) { al.forEach(function (cx) {
    if ((cy == 6 && cx == 6) || (cy == 6 && cx == n - 7) || (cy == n - 7 && cx == 6)) return;
    for (var y = -2; y < 3; y++) for (var x = -2; x < 3; x++) set(cy + y, cx + x, Math.max(Math.abs(y), Math.abs(x)) != 1);
  }); });
  function bch(x, n, poly, plen) { var r = x << n; for (var i = plen; i >= 0; i--) if ((r >> (i + n)) & 1) r ^= poly << i; return (x << n) | r; }
  function format(mask) {
    var f = bch(8 | mask, 10, 1335, 4) ^ 21522, i;
    function bit(i) { return (f >> i) & 1; }
    for (i = 0; i < 6; i++) set(i, 8, bit(i));
    set(7, 8, bit(6)); set(8, 8, bit(7)); set(8, 7, bit(8));
    for (i = 9; i < 15; i++) set(8, 14 - i, bit(i));
    for (i = 0; i < 8; i++) set(8, n - 1 - i, bit(i));
    for (i = 8; i < 15; i++) set(n - 15 + i, 8, bit(i));
    set(n - 8, 8, 1);
  }
  format(0);
  if (v > 6) { var vi = bch(v, 12, 7973, 5); for (i = 0; i < 18; i++) { var q = (i / 3) | 0, w = n - 11 + i % 3; set(q, w, (vi >> i) & 1); set(w, q, (vi >> i) & 1); } }
  k = 0;
  for (var x = n - 1, up = 1; x > 0; x -= 2, up = !up) {
    if (x == 6) x--;
    for (i = 0; i < n; i++) for (j = 0; j < 2; j++) {
      var y = up ? n - 1 - i : i;
      if (!fix[y][x - j]) { m[y][x - j] = k < out.length * 8 ? (out[k >> 3] >> (7 - k % 8)) & 1 : 0; k++; }
    }
  }
  var MASK = [
    function (y, x) { return (y + x) % 2; }, function (y) { return y % 2; }, function (y, x) { return x % 3; },
    function (y, x) { return (y + x) % 3; }, function (y, x) { return (((y / 2) | 0) + ((x / 3) | 0)) % 2; },
    function (y, x) { return y * x % 2 + y * x % 3; }, function (y, x) { return (y * x % 2 + y * x % 3) % 2; },
    function (y, x) { return ((y + x) % 2 + y * x % 3) % 2; }];
  function flip(q) { for (var y = 0; y < n; y++) for (var x = 0; x < n; x++) if (!fix[y][x] && !MASK[q](y, x)) m[y][x] ^= 1; }
  function penalty() {
    var p = 0, dark = 0, y, x, t, lines = [];
    for (y = 0; y < n; y++) { lines.push(m[y].join('')); lines.push(m.map(function (r) { return r[y]; }).join('')); }
    lines.forEach(function (l) {
      (l.match(/0{5,}|1{5,}/g) || []).forEach(function (r) { p += r.length - 2; });
      for (t = 0; t + 11 <= n; t++) { var z = l.substr(t, 11); if (z == '10111010000' || z == '00001011101') p += 40; }
    });
    for (y = 0; y < n; y++) for (x = 0; x < n; x++) {
      dark += m[y][x];
      if (y && x && m[y][x] == m[y - 1][x] && m[y][x] == m[y][x - 1] && m[y][x] == m[y - 1][x - 1]) p += 3;
    }
    return p + 10 * Math.floor(Math.abs(dark * 20 / (n * n) - 10));
  }
  var best = 0, low = Infinity;
  for (i = 0; i < 8; i++) { flip(i); format(i); var p = penalty(); if (p < low) { low = p; best = i; } flip(i); }
  flip(best); format(best);
  return m.map(function (r) { return r.join(''); }).join('\n');
}
QRJS
}

# show_qr <text>: draws two QR rows per text line with half blocks, in fixed black on white.
show_qr() {
  local rows n pad line up lo i s edge size
  rows=$(qr_rows "$1") || return 1
  line=${rows%%$'\n'*}
  n=${#line}
  case "$line" in ''|*[!01]*) return 1 ;; esac
  [ "$n" -ge 21 ] || return 1
  # Ask the window for more lines when the code wouldn't fit; terminals that don't support this ignore it.
  size=$(stty size 2>/dev/null </dev/tty)
  size=${size%% *}
  if [ -n "$size" ] && [ "$size" -lt $((n / 2 + 8)) ]; then printf '\033[8;%s;100t' "$((n / 2 + 12))"; sleep 1; fi
  pad=''; i=0
  while [ "$i" -lt "$n" ]; do pad="${pad}0"; i=$((i + 1)); done
  # A quiet zone of 2 modules on every side; the row count stays even with one extra blank row.
  rows="$pad"$'\n'"$pad"$'\n'"$rows"$'\n'"$pad"$'\n'"$pad"$'\n'"$pad"
  printf '%s\n' "$rows" | while IFS= read -r up && IFS= read -r lo; do
    up="00${up}00"; lo="00${lo}00"; s=''; i=0
    while [ "$i" -lt "${#up}" ]; do
      case "${up:$i:1}${lo:$i:1}" in
        00) s="$s " ;; 11) s="$s"$'\342\226\210' ;; 10) s="$s"$'\342\226\200' ;; *) s="$s"$'\342\226\204' ;;
      esac
      i=$((i + 1))
    done
    printf '  \033[38;5;16;48;5;231m%s\033[0m\n' "$s"
  done
}

# pack <text>: keeps only characters that are safe in a link
pack() { printf '%s' "$1" | tr -cs 'A-Za-z0-9.-' '_' | sed -e 's/^_*//' -e 's/_*$//' | cut -c "1-$2"; }

LOAD_PCT=''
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
  LOAD_PCT=$change
  row info 'Load test' "finished without a crash; speed at the end was ${change}% of the start"
  row info 'Raw counts' "$cores cores, $early blocks early, $late blocks late, ${LOAD_SECS}s"
  i=$(printf '%s\n' "$therm" | sed -n 's/.*CPU_Speed_Limit[^0-9]*\([0-9][0-9]*\).*/\1/p' | head -n 1)
  [ -n "$i" ] && row info 'CPU speed limit' "${i}%"
}

main() {
  local quick='' arm hw power batt bridge disk enroll name chip mem serial short lock cond cap cyc design raw s v
  local disksize osver last4 watt='' panics='' code link f_lock=x f_fmm=0 f_acct=0 f_dep=x f_mdm=x f_cond=x f_arm=i f_cam=x f_wifi=x f_net=0 f_bt=x f_chg=0 f_smart=x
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
  disksize=$(field 'Disk Size' "$disk" | sed 's/ (.*//')
  row info 'Storage' "$disksize"
  v=$(field 'SMART Status' "$disk")
  case "$v" in Verified) s=ok; f_smart=0 ;; Failing) s=bad; f_smart=1 ;; *) s='?' ;; esac
  row "$s" 'Storage SMART' "$v"
  osver=$(sw_vers -productVersion 2>/dev/null)
  row info 'macOS' "$osver ($(sw_vers -buildVersion 2>/dev/null))"
  serial=$(field 'Serial Number (system)' "$hw")
  [ -z "$serial" ] && serial=$(ioreg -rd1 -c IOPlatformExpertDevice 2>/dev/null | sed -n 's/.*"IOPlatformSerialNumber" = "\([^"]*\)".*/\1/p' | head -n 1)
  short=''; last4=''
  if [ "${#serial}" -ge 8 ]; then
    last4=${serial#"${serial%????}"}
    short="ends in $last4 (${#serial} characters, rest hidden)"
  fi
  row info 'Serial number' "$short"

  section 'LOCKS'
  lock=$(field 'Activation Lock Status' "$hw")
  bridge=''
  [ "$arm" = 1 ] && f_arm=a
  [ "$arm" != 1 ] && bridge=$(system_profiler SPiBridgeDataType 2>/dev/null | grep -c 'T2')
  case "$lock" in
    Disabled) f_lock=0; row ok 'Activation Lock' 'off' ;;
    Enabled) f_lock=1; row bad 'Activation Lock' 'ON: the owner must sign out of their Apple Account' ;;
    *) if [ -n "$hw" ] && [ "$arm" != 1 ] && [ "$bridge" = 0 ]; then f_lock=n; row info 'Activation Lock' 'not supported on this Intel Mac (no T2 chip)'
       else row '?' 'Activation Lock' "$lock"; fi ;;
  esac
  # Only whether the entry exists is checked; its content is never read out.
  if nvram fmm-mobileme-token-FMM >/dev/null 2>&1; then f_fmm=1; row bad 'Find My' 'ON for this Mac'
  else row info 'Find My' 'no Find My entry in NVRAM (not proof that it is off)'; fi
  if defaults read MobileMeAccounts Accounts 2>/dev/null | grep -q AccountID; then
    f_acct=1
    row warn 'Apple Account' 'signed in on this user account'
  else row info 'Apple Account' 'none found on this user account'; fi

  enroll=$(profiles status -type enrollment 2>/dev/null)
  for s in 'Enrolled via DEP' 'MDM enrollment'; do
    v=$(field "$s" "$enroll")
    case "$v" in No*) row ok "$s" 'No'; v=0 ;; Yes*) row bad "$s" "$v"; v=1 ;; *) row '?' "$s" ''; v=x ;; esac
    if [ "$s" = 'MDM enrollment' ]; then f_mdm=$v; else f_dep=$v; fi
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
  case "$cond" in Normal|Good) s=ok; f_cond=n ;; Service*|Replace*|Check*|Poor|Fair) s=bad; f_cond=s ;; *) s='?' ;; esac
  row "$s" 'Condition' "$cond"
  cap=$(field 'Maximum Capacity' "$power" | tr -d ' %')
  case "$cap" in
    ''|*[!0-9]*) cap=''; row '?' 'Maximum capacity' '' ;;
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
    watt=$(field 'Wattage (W)' "$v")
    f_chg=1; [ "$(field 'Charging' "$v")" = Yes ] && f_chg=2
    row info 'Charger' "$watt W, $(field 'Manufacturer' "$v") $(field 'Name' "$v")"
    row info 'Charging' "$(field 'Charging' "$v")"
  else row info 'Charger' 'not connected (plug it in and run again to check it)'; fi

  section 'HARDWARE'
  v=$(system_profiler SPCameraDataType 2>/dev/null | grep -Eic 'facetime|built-in|macbook')
  if [ "${v:-0}" -gt 0 ]; then f_cam=1; row ok 'Built-in camera' 'found'; else row '?' 'Built-in camera' ''; fi
  v=$(system_profiler SPAirPortDataType 2>/dev/null)
  if [ -n "$(field 'Card Type' "$v")" ]; then f_wifi=1; row ok 'Wi-Fi card' 'found'; else row '?' 'Wi-Fi card' ''; fi
  s=$(field 'Signal / Noise' "$v")
  if [ -n "$s" ]; then f_net=1; row info 'Wi-Fi signal' "$s"; else row info 'Wi-Fi signal' 'not connected'; fi
  v=$(field 'State' "$(system_profiler SPBluetoothDataType 2>/dev/null)")
  case "$v" in On) f_bt=1; row ok 'Bluetooth' 'on' ;; Off) f_bt=0; row info 'Bluetooth' 'found, turned off' ;; *) row '?' 'Bluetooth' '' ;; esac
  v=/Library/Logs/DiagnosticReports
  if [ -r "$v" ] && [ -x "$v" ]; then
    s=$(find "$v" \( -name '*.panic' -o -name 'panic-*' \) -mtime -90 2>/dev/null | wc -l | tr -d ' ')
    panics=$s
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

  # Result code for the page: fixed order, joined with ~, ending in a checksum. See macParse in index.html.
  code="1~$(($(date +%s) / 60))"
  code="$code~$(pack "$(printf '%s' "$name" | sed -e 's/^MacBook Air/Air/' -e 's/^MacBook Pro/Pro/')" 44)"
  code="$code~$(pack "$(printf '%s' "$chip" | sed -e 's/^Apple //' -e 's/([A-Z]*)//g' -e 's/ CPU//' -e 's/ @.*//')" 24)"
  code="$code~$(pack "${mem% GB}" 4)~$(pack "$(printf '%s' "$disksize" | sed 's/\.0 / /')" 10)~$(pack "$osver" 10)~$(pack "$last4" 4)"
  code="$code~$f_lock$f_fmm$f_acct$f_dep$f_mdm$f_cond$f_arm$f_cam$f_wifi$f_net$f_bt$f_chg$f_smart"
  code="$code~$cyc~$cap~$(pack "$watt" 3)~$panics~$LOAD_PCT"
  code="$code~$(printf '%s' "$code" | cksum | cut -d ' ' -f 1)"
  link="$SITE#r=$code"

  section 'FILL IN THE CHECKLIST'
  echo '  Scan the QR code below with your phone, or open this link:'
  echo "  $link"
  echo
  echo 'This does not replace erasing the Mac in front of you. That is the final proof it is not locked.'
  echo '===== MacBook inspector: end ====='
  if [ -t 1 ] || [ -n "$MBI_FORCE_QR" ]; then
    echo
    if show_qr "$link"; then echo '  If the code is cut off, make this window bigger or press Command and minus.'
    else echo '  The QR code could not be drawn here. Use the link above.'; fi
  fi
}

main "$@"
