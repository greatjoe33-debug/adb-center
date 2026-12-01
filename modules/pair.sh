# shellcheck shell=bash
# Wireless debugging pairing (Android 11+).
#
#   adbc pair <port> <code>        this phone (127.0.0.1)
#   adbc pair <ip:port> <code>     another device on the same Wi-Fi
#   adbc pair                      interactive. For another device, tries in order:
#     1. QR code: we show a QR and the other device scans it (Pair device with QR code).
#        Then we find its pairing service over mDNS and pair. Same scheme as Android Studio.
#     2. Photo: termux-camera-photo of the other device's "Pair device with pairing code"
#        dialog, read by tesseract. Shows the IP, port and code read, asks before pairing.
#     3. Typed by hand (prefilled with whatever the photo read).
#   QR and photo need the other device in front of this phone, so this phone itself
#   pairs by typing (split screen with Settings).
#
# Android <= 10 has no Wireless debugging: a computer with a USB cable is needed once
# (adb tcpip 5555). USB adb from Termux to another device needs root, so it isn't tried.

PAIR_ADDR="" PAIR_CODE=""   # best guess so far (ip:port, 6 digits), shared by the steps

valid_ip() {
  [[ ${1:-} =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
  local o
  for o in "${BASH_REMATCH[@]:1}"; do (( 10#$o <= 255 )) || return 1; done
}
valid_port()     { [[ ${1:-} =~ ^[0-9]{1,5}$ ]] && (( 10#$1 >= 1 && 10#$1 <= 65535 )); }
valid_hostport() { valid_ip "${1%:*}" && valid_port "${1##*:}"; }
valid_code()     { [[ ${1:-} =~ ^[0-9]{6}$ ]]; }

rand_hex() { od -An -N"$1" -tx1 /dev/urandom | tr -d ' \n'; }

# prompt_def "label" default -> answer, or the default on empty input
prompt_def() { local a=""; read -r -p "$1${2:+ [$2]}: " a || true; printf '%s' "${a:-$2}"; }

# ask_valid "label" default validator -> value (3 tries)
ask_valid() {
  local v i
  for i in 1 2 3; do
    v=$(prompt_def "$1" "$2")
    "$3" "$v" && { printf '%s' "$v"; return 0; }
    warn "invalid $1: '$v'"
  done
  return 1
}

cmd_pair() {
  if [ $# -ge 2 ]; then
    local addr=$1
    [[ $addr == *:* ]] || addr="127.0.0.1:$addr"
    valid_hostport "$addr" || die "bad address '$1': want <port> or <ip>:<port>"
    valid_code "$2" || die "bad pairing code '$2': want 6 digits"
    pair_do "$addr" "$2"
    return
  fi
  [ $# -eq 0 ] && [ -t 0 ] || die "usage: adbc pair [<port>|<ip>:<port> <code>]
  (no arguments = interactive, needs a terminal)"
  local c=""
  cat <<EOF
Which device do you want to pair?
 1) another device on this Wi-Fi, Android 11 or newer  (QR code > photo > typed)
 2) another device, Android 10 or older
 3) this phone
EOF
  read -r -p "> [1] " c || true
  case ${c:-1} in
    1) pair_remote ;;
    2) die_old_android "<device-ip>:5555" ;;
    3) pair_self ;;
    *) die "unknown choice: $c" ;;
  esac
}

# die_old_android <connect-target>
die_old_android() {
  warn "Android 10 and older have no Wireless debugging, so the device can't be paired."
  cat <<EOF
A computer with a USB cable is needed once (USB adb from Termux doesn't work without root):
  1. On the device: Settings > Developer options > USB debugging ON.
  2. Plug it into the computer. On the computer run:
       adb devices      (accept "Allow USB debugging?" on the device)
       adb tcpip 5555
  3. Unplug the cable. Here, run:  adbc connect $1
     (device IP: Settings > About phone > Status > IP address)
Repeat step 2 after every reboot of that device.
EOF
  exit 1
}

pair_self() {
  local sdk
  sdk=$(getprop ro.build.version.sdk 2>/dev/null) || true
  [[ $sdk =~ ^[0-9]+$ ]] && (( sdk <= 29 )) && die_old_android "127.0.0.1:5555"
  info "Split screen: Termux + Settings > Developer options > Wireless debugging >"
  info "Pair device with pairing code. Keep that dialog open."
  pair_manual self
}

pair_remote() {
  info "On the other device: Settings > Developer options > Wireless debugging ON, same Wi-Fi as this phone."
  pair_qr && return 0
  pair_photo && return 0
  pair_manual
}

# pair_do ip:port code -> 0 if paired
pair_do() {
  local out
  info "pairing with $1 ..."
  out=$(timeout 30 adb pair "$1" "$2" </dev/null 2>&1) || true
  [ -n "$out" ] && printf '%s\n' "$out"
  if grep -q 'Successfully paired' <<<"$out"; then
    log "paired $1"
    if [ "${1%:*}" = 127.0.0.1 ]; then
      ok "paired. Next: adbc connect"
    else
      ok "paired. Next: adbc connect ${1%:*}:<port shown on its Wireless debugging screen>"
    fi
    return 0
  fi
  warn "pairing failed: the code expires when its dialog closes; both devices must be on the same Wi-Fi"
  return 1
}

# 1. QR code
pair_qr() {
  command -v qrencode >/dev/null 2>&1 || {
    warn "QR: qrencode is missing (pkg install libqrencode). Skipping to photo."; return 1; }
  local name pass addr end wait=${ADBC_QR_WAIT:-90}
  name="adbc-$(rand_hex 5)" pass=$(rand_hex 8)
  adb_t start-server >/dev/null 2>&1 || true
  info "On the other device: Wireless debugging > Pair device with QR code, then scan this:"
  qrencode -t ANSIUTF8 -m 2 "WIFI:T:ADB;S:$name;P:$pass;;"
  info "waiting up to ${wait}s for it. Enter = skip to the photo method"
  end=$((SECONDS + wait))
  while (( SECONDS < end )); do
    addr=$(adb_t mdns services 2>/dev/null |
      awk -v n="$name" '$1==n && $2 ~ /_adb-tls-pairing/ {print $NF; exit}') || true
    if valid_hostport "$addr"; then
      ok "QR scanned: device at $addr"
      PAIR_ADDR=$addr
      pair_do "$addr" "$pass"
      return
    fi
    read -r -t 2 _ && { info "QR skipped"; return 1; }
  done
  warn "QR: device not seen (not scanned, or mDNS blocked on this Wi-Fi). Trying photo."
  return 1
}

# parse_pairing_text < ocr-text -> updates PAIR_ADDR / PAIR_CODE with what it finds.
# Fixes the usual OCR digit confusions (O->0, I/l/|->1, ',' in IP, ';' for ':').
parse_pairing_text() {
  local text cand
  text=$(cat)
  cand=$(grep -oE '[0-9OoIl|]{1,3}([.,][0-9OoIl|]{1,3}){3} ?[:;] ?[0-9OoIl|]{2,5}' <<<"$text" |
    head -n1 | tr 'OoIl|,;' '00111.:' | tr -d ' ') || true
  valid_hostport "$cand" && PAIR_ADDR=$cand
  # code: a 6-character token with at least 4 real digits and no dots or colons (so not
  # the IP); else two 3-digit tokens in a row ("482 913", OCR splitting the code)
  cand=$(awk '{ for (i = 1; i <= NF; i++) {
      t = $i; gsub(/^[^0-9A-Za-z]+|[^0-9A-Za-z]+$/, "", t)
      if (length(t) == 6 && t ~ /^[0-9OoIl]+$/) {
        d = t; gsub(/[^0-9]/, "", d)
        if (length(d) >= 4) { print t; exit }
      }
      if (t ~ /^[0-9][0-9][0-9]$/ && prev ~ /^[0-9][0-9][0-9]$/ && split_code == "")
        split_code = prev t
      prev = t
    } prev = "" }
    END { if (split_code != "") print split_code }' <<<"$text" | head -n1 | tr 'OoIl' '0011') || true
  valid_code "$cand" && PAIR_CODE=$cand
  return 0
}

# 2. Photo of the pairing dialog + OCR
pair_photo() {
  local c img="$ADBC_HOME/pair-photo.jpg" txt ans psm ip port
  for c in termux-camera-photo tesseract; do
    command -v "$c" >/dev/null 2>&1 || {
      warn "photo: $c is missing (pkg install termux-api tesseract, plus the Termux:API app). Skipping to typed."
      return 1; }
  done
  info "On the other device: Wireless debugging > Pair device with pairing code (back out of the QR screen)."
  info "Hold this phone's back camera 15-30 cm from that dialog."
  while true; do
    read -r -p "Enter = take photo (2 s delay), s = skip: " ans || return 1
    [[ $ans =~ ^[sSnN] ]] && return 1
    sleep 2
    rm -f "$img"
    timeout 30 termux-camera-photo -c "${ADBC_CAMERA:-0}" "$img" </dev/null >/dev/null 2>&1 || true
    [ -s "$img" ] || {
      warn "photo: nothing captured (Termux:API app installed? camera permission granted?)"; return 1; }
    info "reading the photo..."
    for psm in 11 6; do   # 11 = scattered text (dialogs), 6 = one block
      txt=$(timeout 120 tesseract "$img" - --psm "$psm" 2>/dev/null) || true
      parse_pairing_text <<<"$txt"
      [ -n "$PAIR_ADDR" ] && [ -n "$PAIR_CODE" ] && break
    done
    rm -f "$img"
    ip=${PAIR_ADDR%:*} port=${PAIR_ADDR##*:}
    printf '  IP:   %s\n  Port: %s\n  Code: %s\n' "${ip:-?}" "${port:-?}" "${PAIR_CODE:-?}"
    if [ -n "$PAIR_ADDR" ] && [ -n "$PAIR_CODE" ]; then
      read -r -p "Pair with these? [y]es / [r]etake / [n]o, type them: " ans || return 1
      case $ans in
        [yY]*) pair_do "$PAIR_ADDR" "$PAIR_CODE"; return ;;
        [rR]*) continue ;;
        *) return 1 ;;
      esac
    fi
    warn "could not read everything"
    read -r -p "[r]etake / [n]o, type them: " ans || return 1
    [[ $ans =~ ^[rR] ]] || return 1
  done
}

# 3. Typed by hand. pair_manual [self]
pair_manual() {
  local ip port code
  if [ "${1:-}" = self ]; then
    ip=127.0.0.1
  else
    info "Type what the other device shows under Wireless debugging > Pair device with pairing code:"
    ip=$(ask_valid "IP address" "${PAIR_ADDR%:*}" valid_ip) || die "no valid IP address"
  fi
  port=$(ask_valid "Pairing port" "${PAIR_ADDR##*:}" valid_port) || die "no valid port"
  code=$(ask_valid "Pairing code (6 digits)" "$PAIR_CODE" valid_code) || die "no valid code"
  pair_do "$ip:$port" "$code"
}
