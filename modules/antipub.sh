# shellcheck shell=bash
# Anti-ads: Private DNS (encrypted DNS) with an ad-blocking resolver.
# The original setting is saved the first time, and `off` puts it back.
# Default resolver: AdGuard DNS (dns.adguard-dns.com). Any hostname works.

ANTIPUB_HOST_DEFAULT=dns.adguard-dns.com
ANTIPUB_SAVE="$ADBC_HOME/state/private-dns.before"

cmd_antipub() {
  local sub=${1:-status} host=${2:-$ANTIPUB_HOST_DEFAULT} mode spec
  require_backend
  case $sub in
    status)
      echo "mode: $(run 'settings get global private_dns_mode' | tr -d '\r')"
      echo "host: $(run 'settings get global private_dns_specifier' | tr -d '\r')" ;;
    on)
      [[ $host =~ ^[A-Za-z0-9.-]+$ ]] || die "bad hostname: $host"
      mkdir -p "$(dirname "$ANTIPUB_SAVE")"
      if [ ! -f "$ANTIPUB_SAVE" ]; then
        printf 'mode=%s\nspecifier=%s\n' \
          "$(run 'settings get global private_dns_mode' | tr -d '\r')" \
          "$(run 'settings get global private_dns_specifier' | tr -d '\r')" > "$ANTIPUB_SAVE"
        ok "original setting saved: $ANTIPUB_SAVE"
      fi
      confirm "Turn on Private DNS with $host?" || return 0
      run "settings put global private_dns_specifier $host" >/dev/null
      run "settings put global private_dns_mode hostname" >/dev/null
      ok "anti-ads on: $host (undo: adbc antipub off)" ;;
    off)
      if [ ! -f "$ANTIPUB_SAVE" ]; then
        confirm "No saved setting. Turn Private DNS off?" || return 0
        run "settings put global private_dns_mode off" >/dev/null
        ok "Private DNS off"; return 0
      fi
      mode=$(sed -n 's/^mode=//p' "$ANTIPUB_SAVE")
      spec=$(sed -n 's/^specifier=//p' "$ANTIPUB_SAVE")
      confirm "Restore original Private DNS (mode=${mode:-off}, host=${spec:-none})?" || return 0
      if [ -n "$spec" ] && [ "$spec" != null ]; then
        run "settings put global private_dns_specifier $spec" >/dev/null
      else
        run "settings delete global private_dns_specifier" >/dev/null || true
      fi
      if [ -n "$mode" ] && [ "$mode" != null ]; then run "settings put global private_dns_mode $mode" >/dev/null
      else run "settings put global private_dns_mode off" >/dev/null; fi
      rm -f "$ANTIPUB_SAVE"
      ok "original Private DNS restored" ;;
    *) die "usage: adbc antipub on [hostname] | off | status" ;;
  esac
}
