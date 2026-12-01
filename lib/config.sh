# shellcheck shell=bash
# Tiny key=value config in ~/.adbc/config, plus logging.

ADBC_HOME="${ADBC_HOME:-$HOME/.adbc}"
ADBC_CONFIG="$ADBC_HOME/config"

cfg_get() {
  local v
  v=$(grep -m1 "^$1=" "$ADBC_CONFIG" 2>/dev/null | cut -d= -f2-) || true
  printf '%s' "${v:-${2:-}}"
}

cfg_set() {
  mkdir -p "$ADBC_HOME"
  touch "$ADBC_CONFIG"
  { grep -v "^$1=" "$ADBC_CONFIG" || true; echo "$1=$2"; } > "$ADBC_CONFIG.tmp"
  mv "$ADBC_CONFIG.tmp" "$ADBC_CONFIG"
}

log() {
  mkdir -p "$ADBC_HOME/logs"
  printf '%s [%s] %s\n' "$(date '+%F %T')" "${ADBC_BACKEND:-?}" "$*" >> "$ADBC_HOME/logs/adbc.log"
}
