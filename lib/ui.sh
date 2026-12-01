# shellcheck shell=bash
# Output helpers, confirmations, validation.

if [ -t 1 ]; then
  C_R=$'\e[31m' C_G=$'\e[32m' C_Y=$'\e[33m' C_B=$'\e[36m' C_0=$'\e[0m'
else
  C_R='' C_G='' C_Y='' C_B='' C_0=''
fi

info() { printf '%s\n' "${C_B}::${C_0} $*"; }
ok()   { printf '%s\n' "${C_G}ok${C_0} $*"; }
warn() { printf '%s\n' "${C_Y}!!${C_0} $*" >&2; }
die()  { printf '%s\n' "${C_R}error:${C_0} $*" >&2; exit 1; }

# confirm "question" -> 0 if yes. Honors --yes. Refuses when no terminal.
confirm() {
  [ "${ADBC_YES:-0}" = 1 ] && return 0
  [ -t 0 ] || die "needs confirmation; re-run with --yes: $*"
  local a
  read -r -p "$* [y/N] " a
  [[ $a =~ ^[Yy]$ ]]
}

notify() {
  command -v termux-notification >/dev/null 2>&1 &&
    termux-notification --id adbc --title "ADB Center" --content "$*" >/dev/null 2>&1
  return 0
}

valid_pkg() {
  [[ ${1:-} =~ ^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$ ]] || die "bad package name: '${1:-}'"
}
