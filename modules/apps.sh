# shellcheck shell=bash
# App management.

app_help() {
  cat <<'EOF'
adbc app list [user|system|disabled|all]
adbc app find <text>
adbc app info <pkg>
adbc app disable|enable <pkg>        # freeze / unfreeze (reversible)
adbc app remove <pkg>                # uninstall for user 0, keeps it on system
adbc app restore <pkg>               # bring back a removed system app
adbc app stop <pkg>                  # force-stop
adbc app clear <pkg>                 # wipe app data (asks)
adbc app grant|revoke <pkg> <perm>
adbc app bg-off|bg-on <pkg>          # block/allow running in background
adbc app install <file.apk>
EOF
}

app_install() {
  local apk=${1:-} size
  [ -f "$apk" ] || die "no such file: $apk"
  if [ "$ADBC_BACKEND" = adb ]; then
    adb -s "$ADBC_SERIAL" install -r "$apk"
  else
    size=$(stat -c %s "$apk")
    run_stdin "pm install -r -S $size" < "$apk"
  fi
}

cmd_app() {
  local sub=${1:-help}; shift || true
  case $sub in
    help|-h|--help) app_help; return 0 ;;
  esac
  require_backend
  case $sub in
    list)
      local flag
      case ${1:-user} in
        user) flag=-3 ;; system) flag=-s ;; disabled) flag=-d ;; all) flag='' ;;
        *) die "list what? user|system|disabled|all" ;;
      esac
      run "pm list packages $flag" | sed 's/^package://' | tr -d '\r' | sort ;;
    find)
      [ -n "${1:-}" ] || die "usage: adbc app find <text>"
      run "pm list packages" | sed 's/^package://' | tr -d '\r' | grep -iF -- "$1" | sort || info "no match" ;;
    info)
      valid_pkg "${1:-}"
      run "dumpsys package $1" | grep -E 'versionName|versionCode|firstInstallTime|lastUpdateTime|installerPackageName|enabled=' |
        sed 's/^ *//' | sort -u ;;
    disable) valid_pkg "${1:-}"; run "pm disable-user --user 0 $1" ;;
    enable)  valid_pkg "${1:-}"; run "pm enable $1" ;;
    remove)
      valid_pkg "${1:-}"
      confirm "Remove $1 for user 0? (undo: adbc app restore $1)" || return 0
      run "pm uninstall -k --user 0 $1" ;;
    restore) valid_pkg "${1:-}"; run "cmd package install-existing $1" ;;
    stop)    valid_pkg "${1:-}"; run "am force-stop $1" ;;
    clear)
      valid_pkg "${1:-}"
      confirm "Wipe ALL data of $1?" || return 0
      run "pm clear $1" ;;
    grant|revoke)
      valid_pkg "${1:-}"; [ -n "${2:-}" ] || die "usage: adbc app $sub <pkg> <permission>"
      run "pm $sub $1 $2" ;;
    bg-off) valid_pkg "${1:-}"; run "cmd appops set $1 RUN_ANY_IN_BACKGROUND ignore" ;;
    bg-on)  valid_pkg "${1:-}"; run "cmd appops set $1 RUN_ANY_IN_BACKGROUND allow" ;;
    install) app_install "${1:-}" ;;
    *) app_help; return 1 ;;
  esac
}
