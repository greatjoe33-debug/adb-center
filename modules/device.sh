# shellcheck shell=bash
# Device info and controls.

cmd_status() {
  require_backend
  local oneui bat level temp
  info "backend: $ADBC_BACKEND${ADBC_SERIAL:+ ($ADBC_SERIAL)}"
  echo "model:    $(run 'getprop ro.product.model' | tr -d '\r')  ($(run 'getprop ro.product.device' | tr -d '\r'))"
  echo "android:  $(run 'getprop ro.build.version.release' | tr -d '\r')  (SDK $(run 'getprop ro.build.version.sdk' | tr -d '\r'))"
  oneui=$(run 'getprop ro.build.version.oneui' | tr -dc 0-9)
  [ -n "$oneui" ] && echo "one ui:   $((oneui / 10000)).$(((oneui % 10000) / 100))"
  echo "build:    $(run 'getprop ro.build.display.id' | tr -d '\r')"
  bat=$(run 'dumpsys battery')
  level=$(grep -m1 ' level:' <<<"$bat" | tr -dc 0-9)
  temp=$(grep -m1 'temperature:' <<<"$bat" | tr -dc 0-9)
  echo "battery:  ${level:-?}%  ${temp:+$((temp / 10)).$((temp % 10))°C}"
  run 'df -h /data' | tail -n1 | awk '{print "storage:  " $3 " used / " $2 " (" $5 ")"}' || true
  run 'ip -4 addr show wlan0' 2>/dev/null | awk '/inet /{print "wifi ip:  " $2}' || true
}

device_help() {
  cat <<'EOF'
adbc device reboot [system|recovery|bootloader|download]
adbc device screenshot               # saved to /sdcard/Pictures
adbc device screen on|off
adbc device wifi|data|bluetooth on|off
adbc device airplane on|off
adbc device battery
adbc device props [filter]
adbc device top                      # top 15 processes
EOF
}

onoff() { case ${1:-} in on) echo enable ;; off) echo disable ;; *) die "expected on|off" ;; esac; }

cmd_device() {
  local sub=${1:-help}; shift || true
  case $sub in help|-h|--help) device_help; return 0 ;; esac
  require_backend
  case $sub in
    reboot)
      local mode=${1:-system}
      confirm "Reboot to $mode?" || return 0
      case $mode in
        system) run "svc power reboot" ;;
        recovery|bootloader|download)
          [ "$ADBC_BACKEND" = rish ] && warn "'$mode' may need root or adb"
          run "reboot $mode" ;;
        *) die "unknown mode: $mode" ;;
      esac ;;
    screenshot)
      local f; f="/sdcard/Pictures/adbc_$(date +%Y%m%d_%H%M%S).png"
      run "screencap -p $f" && ok "$f" ;;
    screen)
      case ${1:-} in on) run "input keyevent 224" ;; off) run "input keyevent 223" ;; *) die "screen on|off" ;; esac ;;
    wifi|data|bluetooth) run "svc $sub $(onoff "${1:-}")" ;;
    airplane) run "cmd connectivity airplane-mode $(onoff "${1:-}")" ;;
    battery) run "dumpsys battery" ;;
    props)
      if [ -n "${1:-}" ]; then run "getprop" | grep -iF -- "$1" || true; else run "getprop"; fi ;;
    top) run "top -b -n 1 -m 15" ;;
    *) device_help; return 1 ;;
  esac
}
