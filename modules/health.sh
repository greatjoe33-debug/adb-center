# shellcheck shell=bash
# Health report: battery (level, wear, cycles), heaviest apps, RAM hogs, storage.
# Each run is saved, so `adbc health compare` shows before/after.
# Battery-stats output varies by Android version: the "heaviest apps" part is best effort.

REPORT_DIR="$ADBC_HOME/reports"

bat_status() { case ${1:-} in 2) echo charging ;; 3) echo discharging ;; 4) echo "not charging" ;; 5) echo full ;; *) echo unknown ;; esac; }
bat_health() { case ${1:-} in 2) echo good ;; 3) echo overheat ;; 4) echo dead ;; 5) echo overvoltage ;; 7) echo cold ;; *) echo unknown ;; esac; }

health_report() {
  require_backend
  local f bat level status health temp cyc full design
  mkdir -p "$REPORT_DIR"
  f="$REPORT_DIR/health-$(date +%Y%m%d_%H%M%S).txt"
  {
    echo "adbc health: $(date '+%F %T')"
    echo "device: $(run 'getprop ro.product.brand' | tr -d '\r') $(run 'getprop ro.product.model' | tr -d '\r'), Android $(run 'getprop ro.build.version.release' | tr -d '\r')"
    echo
    echo "== Battery"
    bat=$(run 'dumpsys battery' | tr -d '\r') || true
    level=$(awk -F': ' '/^  level:/{print $2}' <<<"$bat")
    status=$(awk -F': ' '/^  status:/{print $2}' <<<"$bat")
    health=$(awk -F': ' '/^  health:/{print $2}' <<<"$bat")
    temp=$(awk -F': ' '/^  temperature:/{print $2}' <<<"$bat")
    cyc=$(run 'cat /sys/class/power_supply/battery/cycle_count 2>/dev/null' | tr -dc 0-9) || true
    full=$(run 'cat /sys/class/power_supply/battery/charge_full 2>/dev/null' | tr -dc 0-9) || true
    design=$(run 'cat /sys/class/power_supply/battery/charge_full_design 2>/dev/null' | tr -dc 0-9) || true
    echo "level: ${level:-?}%   state: $(bat_status "$status")   health: $(bat_health "$health")   temp: $(( ${temp:-0} / 10 )).$(( ${temp:-0} % 10 )) C"
    echo "cycles: ${cyc:-n/a}"
    if [ -n "$full" ] && [ -n "$design" ] && [ "$design" -gt 0 ]; then
      echo "wear: $(( 100 - full * 100 / design ))% (capacity $full / design $design uAh)"
    else
      echo "wear: n/a (sysfs not readable on this device)"
    fi
    echo
    echo "== Heaviest apps by battery (batterystats, best effort)"
    run 'dumpsys batterystats' 2>/dev/null | tr -d '\r' | grep -E 'Uid [a-z0-9]+: [0-9.]+' |
      sed -E 's/^ +//' | sort -t: -k2 -rn | head -n 10 || true
    echo
    echo "== Top RAM processes (apps only, best effort)"
    run 'ps -A -o RSS,NAME' 2>/dev/null | tr -d '\r' | awk 'NR>1 && $2 ~ /\./' | sort -rn | head -n 15 || true
    echo
    echo "== Storage"
    run 'df -h /data' | tr -d '\r' | tail -n1 || true
    echo "== User apps: $(run 'pm list packages -3' | grep -c '^package:')"
  } | tee "$f"
  ok "report saved: $f"
}

health_compare() {
  local -a files=()
  mapfile -t files < <(ls -1t "$REPORT_DIR"/health-*.txt 2>/dev/null | head -n2)
  [ "${#files[@]}" -ge 2 ] || die "need two reports: run adbc health before and after"
  diff -u "${files[1]}" "${files[0]}" || true
}

cmd_health() {
  case ${1:-report} in
    report)  health_report ;;
    compare) health_compare ;;
    *) die "usage: adbc health [report|compare]" ;;
  esac
}
