# shellcheck shell=bash
# Backups to /sdcard/adbc-backup (visible in Termux at ~/storage/shared/adbc-backup).

BACKUP_DIR=/sdcard/adbc-backup

cmd_backup() {
  local sub=${1:-help} ts dest p
  ts=$(date +%Y%m%d_%H%M%S)
  case $sub in
    apks)
      require_backend
      dest=$BACKUP_DIR/apks_$ts
      for p in $(run "pm list packages -3" | sed 's/^package://' | tr -d '\r'); do
        if run "mkdir -p $dest/$p && for f in \$(pm path $p | cut -d: -f2); do cp \"\$f\" $dest/$p/; done"; then
          echo "  $p"
        else
          warn "failed: $p"
        fi
      done
      ok "APKs saved to $dest" ;;
    settings)
      require_backend
      dest=$BACKUP_DIR/settings_$ts
      run "mkdir -p $dest && for ns in system secure global; do settings list \$ns > $dest/\$ns.txt; done"
      ok "settings saved to $dest" ;;
    packages)
      require_backend
      run "mkdir -p $BACKUP_DIR && pm list packages -f > $BACKUP_DIR/packages_$ts.txt"
      ok "$BACKUP_DIR/packages_$ts.txt" ;;
    *)
      echo "adbc backup apks|settings|packages"
      [ "$sub" = help ] ;;
  esac
}
