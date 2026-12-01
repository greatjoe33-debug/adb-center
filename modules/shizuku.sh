# shellcheck shell=bash
# Shizuku status/start. start.sh appears after the Shizuku app is opened once.

SHIZUKU_PKG=moe.shizuku.privileged.api
SHIZUKU_START=/storage/emulated/0/Android/data/$SHIZUKU_PKG/start.sh

cmd_shizuku() {
  local serial
  case ${1:-status} in
    status)
      if have_rish; then ok "Shizuku running (rish OK)"; else warn "Shizuku not reachable via rish"; return 1; fi ;;
    start)
      if have_rish; then ok "Shizuku already running"; return 0; fi
      if have_root; then
        timeout 30 su -c "sh $SHIZUKU_START" </dev/null
      elif serial=$(adb_pick_serial); then
        timeout 30 adb -s "$serial" shell sh "$SHIZUKU_START" </dev/null
      else
        die "need root or an adb connection to start Shizuku (adbc connect)"
      fi
      sleep 2
      if have_rish; then ok "Shizuku started"; notify "Shizuku started"
      else warn "start ran, but rish not responding yet (open the Shizuku app once?)"; return 1; fi ;;
    *) die "usage: adbc shizuku [status|start]" ;;
  esac
}
