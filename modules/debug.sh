# shellcheck shell=bash
# Crash diagnosis: recent error lines from logcat for one package.

cmd_crash() {
  valid_pkg "${1:-}"
  require_backend
  local out
  out=$(run "logcat -d -v threadtime *:E" | tr -d '\r' | grep -F -- "$1" | tail -n 80 || true)
  if [ -n "$out" ]; then printf '%s\n' "$out"; else info "no recent error lines for $1 in logcat"; fi
}
