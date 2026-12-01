# shellcheck shell=bash
# System tweaks (all reversible).

KEEPALIVE_PKGS="com.termux com.termux.boot moe.shizuku.privileged.api com.arlosoft.macrodroid"

tweak_help() {
  cat <<'EOF'
adbc tweak anim <0|0.5|1>            # animation speed (1 = default)
adbc tweak dpi <number|reset>
adbc tweak stay-awake on|off         # screen stays on while charging
adbc tweak private-dns off|auto|<hostname>   # e.g. dns.adguard-dns.com
adbc tweak keepalive                 # exempt Termux/Shizuku/MacroDroid from doze
adbc tweak touches on|off            # show taps
adbc tweak macrodroid-perms          # grant MacroDroid WRITE_SECURE_SETTINGS (toggle Wireless debugging)
EOF
}

cmd_tweak() {
  local sub=${1:-help}; shift || true
  case $sub in help|-h|--help) tweak_help; return 0 ;; esac
  require_backend
  case $sub in
    anim)
      [[ ${1:-} =~ ^[0-9]+(\.[0-9]+)?$ ]] || die "usage: adbc tweak anim 0.5"
      local k
      for k in window_animation_scale transition_animation_scale animator_duration_scale; do
        run "settings put global $k $1"
      done
      ok "animations = $1" ;;
    dpi)
      if [ "${1:-}" = reset ]; then run "wm density reset"
      elif [[ ${1:-} =~ ^[0-9]+$ ]]; then run "wm density $1"
      else die "usage: adbc tweak dpi <number|reset>"; fi ;;
    stay-awake)
      case ${1:-} in on) run "settings put global stay_on_while_plugged_in 7" ;;
                     off) run "settings put global stay_on_while_plugged_in 0" ;;
                     *) die "stay-awake on|off" ;; esac ;;
    private-dns)
      case ${1:-} in
        off)  run "settings put global private_dns_mode off" ;;
        auto) run "settings put global private_dns_mode opportunistic" ;;
        '')   die "private-dns off|auto|<hostname>" ;;
        *)    [[ $1 =~ ^[A-Za-z0-9.-]+$ ]] || die "bad hostname"
              run "settings put global private_dns_specifier $1"
              run "settings put global private_dns_mode hostname" ;;
      esac ;;
    keepalive)
      local p
      for p in $KEEPALIVE_PKGS; do
        run "dumpsys deviceidle whitelist +$p" >/dev/null && ok "doze-exempt: $p" || warn "skip $p"
        run "cmd appops set $p RUN_ANY_IN_BACKGROUND allow" || true
      done
      info "Also add them in Settings > Battery > Background usage limits > Never sleeping apps" ;;
    macrodroid-perms)
      run "pm grant com.arlosoft.macrodroid android.permission.WRITE_SECURE_SETTINGS" &&
        ok "MacroDroid can now change secure/global settings (e.g. adb_wifi_enabled)" ;;
    touches)
      case ${1:-} in on) run "settings put system show_touches 1" ;;
                     off) run "settings put system show_touches 0" ;;
                     *) die "touches on|off" ;; esac ;;
    *) tweak_help; return 1 ;;
  esac
}
