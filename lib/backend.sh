# shellcheck shell=bash
# Picks the strongest backend: root (su) > Shizuku (rish) > adb to this phone.
# Modules only ever call run / run_stdin.

ADBC_BACKEND="${ADBC_BACKEND:-}"
ADBC_SERIAL="${ADBC_SERIAL:-}"

have_root() { command -v su >/dev/null 2>&1 && timeout 5 su -c true </dev/null >/dev/null 2>&1; }
have_rish() { command -v rish >/dev/null 2>&1 && timeout 5 rish -c true </dev/null >/dev/null 2>&1; }

# Prints the adb serial to use (saved one if online, else first online device).
adb_pick_serial() {
  command -v adb >/dev/null 2>&1 || return 1
  local devs want
  devs=$(timeout 8 adb devices </dev/null 2>/dev/null | awk 'NR>1 && $2=="device"{print $1}')
  [ -n "$devs" ] || return 1
  want=$(cfg_get adb_serial)
  if [ -n "$want" ] && grep -qxF "$want" <<<"$devs"; then echo "$want"; else head -n1 <<<"$devs"; fi
}

detect_backend() {
  [ -n "$ADBC_BACKEND" ] && return 0
  case "${ADBC_FORCE_BACKEND:-auto}" in
    auto)
      if have_root; then ADBC_BACKEND=root
      elif have_rish; then ADBC_BACKEND=rish
      elif ADBC_SERIAL=$(adb_pick_serial); then ADBC_BACKEND=adb
      else ADBC_BACKEND=none
      fi ;;
    root) have_root || die "root not available"; ADBC_BACKEND=root ;;
    rish) have_rish || die "Shizuku/rish not responding"; ADBC_BACKEND=rish ;;
    adb)  ADBC_SERIAL=$(adb_pick_serial) || die "no adb device; run: adbc connect"; ADBC_BACKEND=adb ;;
    *) die "unknown backend '$ADBC_FORCE_BACKEND' (root|rish|adb)" ;;
  esac
  export ADBC_BACKEND ADBC_SERIAL
}

require_backend() {
  detect_backend
  [ "$ADBC_BACKEND" != none ] ||
    die "no backend. Start Shizuku (adbc shizuku start) or: adbc pair <port> <code> && adbc connect"
}

# run "shell command" — stdin is NOT forwarded (safe inside while-read loops).
run() {
  require_backend
  log "$*"
  case $ADBC_BACKEND in
    root) su -c "$*" </dev/null ;;
    rish) rish -c "$*" </dev/null ;;
    adb)  adb -s "$ADBC_SERIAL" shell "$*" </dev/null ;;
  esac
}

# run_stdin "shell command" < file — forwards stdin (used for pm install -S).
run_stdin() {
  require_backend
  log "(stdin) $*"
  case $ADBC_BACKEND in
    root) su -c "$*" ;;
    rish) rish -c "$*" ;;
    adb)  adb -s "$ADBC_SERIAL" exec-in "$*" ;;
  esac
}
