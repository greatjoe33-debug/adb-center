# shellcheck shell=bash
# Wireless debugging: pair, connect, autoconnect (boot/MacroDroid), fixed port.
#
# Non-root: the Wireless debugging port is random and changes after every reboot
# and Wi-Fi reconnect. Discovery order:
#   1. already connected            -> done
#   2. mDNS (_adb-tls-connect)      -> the official way (developer.android.com/tools/adb)
#   3. last saved port              -> still valid if nothing changed / after `adbc fixport`
#   4. local port scan (nmap)       -> fallback when mDNS is broken
# Every network call is wrapped in `timeout`, so nothing can hang.

export ADB_MDNS=1   # per Google's docs: make sure adb's mDNS discovery is on

adb_t() { timeout "${ADBC_ADB_TIMEOUT:-8}" adb "$@" </dev/null; }

cmd_pair() {
  local found target code
  if [ $# -ge 2 ]; then
    adb_t pair "127.0.0.1:$1" "$2"
    return
  fi
  # No args: find the pairing service on the network (mDNS), then ask for the 6-digit code.
  found=$(adb_t mdns services 2>/dev/null | awk '/_adb-tls-pairing/{print $NF}' | sort -u) || true
  if [ -z "$found" ]; then
    die "no pairing service found (mDNS).
  - On the target phone: Developer options > Wireless debugging ON, same Wi-Fi, then 'Pair device with pairing code'
  - Android 10 or older has no wireless debugging: with a PC and a cable run 'adb tcpip 5555', then 'adbc connect 5555'
  - Or give port and code by hand: adbc pair <port> <code>"
  fi
  target=$(head -n1 <<<"$found")
  [ "$(wc -l <<<"$found")" -gt 1 ] && warn "several pairing services found, using $target"
  [ -t 0 ] || die "pairing needs a terminal to type the code (or: adbc pair <port> <code>)"
  read -r -p "6-digit code shown on $target: " code
  [[ $code =~ ^[0-9]{6}$ ]] || die "the code must be 6 digits"
  info "pairing with $target"
  adb_t pair "$target" "$code"
}

# try_connect host:port -> 0 on success, saves it
try_connect() {
  local out
  out=$(adb_t connect "$1" 2>&1) || true
  if grep -qE 'connected to|already connected' <<<"$out"; then
    # adb can report "connected" for a port that then shows as offline; confirm.
    sleep 1
    if adb_t devices | awk -v s="$1" '$1==s && $2=="device"{f=1} END{exit !f}'; then
      cfg_set adb_serial "$1"; cfg_set adb_port "${1##*:}"
      return 0
    fi
    adb_t disconnect "$1" >/dev/null 2>&1 || true
  fi
  return 1
}

discover_mdns() {
  adb_t mdns services 2>/dev/null | awk '/_adb-tls-connect/{print $NF}' | sort -u
}

discover_scan() {
  command -v nmap >/dev/null 2>&1 || return 0
  timeout 20 nmap -Pn -n --open -p 30000-49999 -T4 127.0.0.1 2>/dev/null |
    awk -F/ '/^[0-9]+\/tcp +open/{print "127.0.0.1:" $1}'
}

# connect_once -> 0 if connected by any method. Quiet unless ADBC_VERBOSE=1.
connect_once() {
  local c saved
  adb_pick_serial >/dev/null && return 0
  for c in $(discover_mdns); do try_connect "$c" && return 0; done
  saved=$(cfg_get adb_port)
  [ -n "$saved" ] && try_connect "127.0.0.1:$saved" && return 0
  for c in $(discover_scan); do try_connect "$c" && return 0; done
  return 1
}

cmd_connect() {
  local target=${1:-}
  if [ -n "$target" ]; then
    [[ $target == *:* ]] || target="127.0.0.1:$target"
    try_connect "$target" && { ok "connected: $target"; return 0; }
    die "could not connect to $target"
  fi
  if connect_once; then ok "connected: $(adb_pick_serial)"; return 0; fi
  die "no wireless debugging port found.
  - Is Wireless debugging ON? (Developer options, Wi-Fi must be connected)
  - Paired yet? adbc pair <port> <code>
  - Check mDNS: adb server-status  (want mdns_enabled: true)
  - Or type the port shown on the Wireless debugging screen: adbc connect <port>"
}

# autoconnect [max_seconds] — used by boot script and MacroDroid.
# Retries until connected or time runs out, then starts Shizuku. Never hangs, single instance.
cmd_autoconnect() {
  local max=${1:-180} lock="$ADBC_HOME/autoconnect.lock" start
  mkdir -p "$ADBC_HOME"
  if ! mkdir "$lock" 2>/dev/null; then
    if kill -0 "$(cat "$lock/pid" 2>/dev/null)" 2>/dev/null; then
      info "autoconnect already running"; return 0
    fi
    rm -rf "$lock"; mkdir "$lock"
  fi
  echo $$ > "$lock/pid"
  # shellcheck disable=SC2064  # expand $lock now; it's a local
  trap "rm -rf '$lock'" EXIT

  start=$SECONDS
  # Master switch (adbc wifi off): don't reconnect; undo a macro that turned it back on.
  if [ "$(cfg_get adb_auto on)" = off ]; then
    adb_wifi_set 0 || true
    info "auto-reconnect is off (adbc wifi on to allow)"; return 0
  fi
  # Shizuku might already be up (started from its own app) — then adb isn't needed.
  if have_rish; then ok "Shizuku already running"; notify "Shizuku running"; return 0; fi
  until connect_once; do
    if (( SECONDS - start >= max )); then
      warn "gave up after ${max}s"
      notify "ADB not connected: turn on Wireless debugging, then run 'adbc autoconnect'"
      return 1
    fi
    sleep 10
  done
  ok "adb connected: $(adb_pick_serial)"
  if timeout 40 "$ADBC_ROOT/bin/adbc" shizuku start; then
    notify "ADB connected, Shizuku started"
  else
    notify "ADB connected, but Shizuku did not start"
  fi
}

# Switch adbd to fixed port 5555 (lasts until reboot or Wi-Fi debugging restart).
cmd_fixport() {
  local port=${1:-5555} serial
  serial=$(adb_pick_serial) || die "connect first: adbc connect"
  adb_t -s "$serial" tcpip "$port"
  sleep 3
  try_connect "127.0.0.1:$port" && ok "connected: 127.0.0.1:$port" || die "fixport failed"
}

cmd_disconnect() { adb_t disconnect || true; cfg_set adb_serial ""; }

# wifi on|off|status — master switch for Wireless debugging.
# off: turns Wireless debugging OFF, disconnects, and makes boot/autoconnect stay off
#      (even if a MacroDroid macro turns it back on, the next autoconnect turns it off again).
# on:  allows it again, turns it ON (if a backend can), then autoconnects.
adb_wifi_set() {
  # Prefer root/rish: turning it off through adb kills that same connection (still works).
  ADBC_BACKEND='' detect_backend
  if [ "$ADBC_BACKEND" = none ]; then return 1; fi
  run "settings put global adb_wifi_enabled $1" >/dev/null 2>&1 || true
}

adb_wifi_state() {
  local v
  v=$(run "settings get global adb_wifi_enabled" 2>/dev/null | tr -d '\r') || true
  case $v in 1) echo on ;; 0) echo off ;; *) echo unknown ;; esac
}

cmd_wifi() {
  case ${1:-status} in
    off)
      cfg_set adb_auto off
      if adb_wifi_set 0; then ok "Wireless debugging turned OFF"
      else warn "no backend: turn Wireless debugging off by hand (Developer options)"; fi
      adb_t disconnect >/dev/null 2>&1 || true
      cfg_set adb_serial ""
      timeout 5 adb kill-server >/dev/null 2>&1 || true
      ok "auto-reconnect disabled (boot + MacroDroid). Undo: adbc wifi on" ;;
    on)
      cfg_set adb_auto on
      if adb_wifi_set 1; then ok "Wireless debugging turned ON"
      else info "turn Wireless debugging ON in Developer options (no backend to do it)"; fi
      cmd_autoconnect "${2:-60}" ;;
    status)
      echo "auto-reconnect : $(cfg_get adb_auto on)"
      detect_backend
      if [ "$ADBC_BACKEND" != none ]; then echo "wireless debug : $(adb_wifi_state)"
      else echo "wireless debug : unknown (no backend)"; fi
      echo "adb connection : $(adb_pick_serial 2>/dev/null || echo none)" ;;
    *) die "usage: adbc wifi on|off|status" ;;
  esac
}
