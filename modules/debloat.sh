# shellcheck shell=bash
# Debloat from list files. Preview by default; every change is recorded so it can be undone.

DEBLOAT_HISTORY="$ADBC_HOME/debloat-history.txt"
CARRIER_REGEX='rogers|fido|bell|virgin|telus|koodo|freedom|videotron|chatr|luckymobile|publicmobile|sasktel|vzw|verizon|att\.|tmobile|sprint'

debloat_help() {
  cat <<'EOF'
adbc debloat lists                   # show available lists
adbc debloat preview <list>          # what WOULD be disabled (default)
adbc debloat apply <list>            # disable them (asks first)
adbc debloat restore                 # undo everything adbc debloated
adbc debloat carrier                 # find carrier bloat (Rogers, Bell, Telus...)
adbc debloat uad [preview|apply] [recommended|advanced]   # UAD-ng list (default: preview, recommended)
adbc debloat uad update             # refresh the UAD-ng list from upstream (needs jq, curl)
<list> = file path, or name in lists/ (e.g. samsung-s23-safe)
EOF
}

# Packages that must never be debloated, whatever a list says (Good Lock, Modes and Routines, core).
KEEP_FILES="$ADBC_ROOT/lists/keep.txt $ADBC_HOME/keep.txt"
load_keep() {
  local f
  for f in $KEEP_FILES; do
    [ -f "$f" ] || continue
    sed 's/#.*//; s/[[:space:]]//g; /^$/d' "$f"
  done | sort -u
}

resolve_list() {
  local l=$1
  for c in "$l" "$ADBC_ROOT/lists/$l" "$ADBC_ROOT/lists/$l.txt"; do
    [ -f "$c" ] && { echo "$c"; return 0; }
  done
  die "list not found: $l (try: adbc debloat lists)"
}

debloat_run() {
  local mode=$1 list installed disabled keep line pkg out method
  local -a todo=()
  list=$(resolve_list "${2:?list name}")
  require_backend
  installed=$(run "pm list packages" | sed 's/^package://' | tr -d '\r')
  disabled=$(run "pm list packages -d" | sed 's/^package://' | tr -d '\r')
  keep=$(load_keep)

  while IFS= read -r line || [ -n "$line" ]; do
    pkg=${line%%#*}; pkg=${pkg//[[:space:]]/}
    [ -n "$pkg" ] || continue
    grep -qxF "$pkg" <<<"$installed" || continue
    grep -qxF "$pkg" <<<"$disabled" && continue
    if grep -qxF "$pkg" <<<"$keep"; then warn "protected by keep.txt, skipping: $pkg"; continue; fi
    todo+=("$pkg")
  done < "$list"

  if [ ${#todo[@]} -eq 0 ]; then ok "nothing to do (all absent or already disabled)"; return 0; fi
  printf '  %s\n' "${todo[@]}"
  info "${#todo[@]} package(s) from $(basename "$list")"
  if [ "$mode" = preview ]; then info "preview only. To apply: adbc debloat apply $2"; return 0; fi
  confirm "Disable these ${#todo[@]} packages?" || return 0

  mkdir -p "$ADBC_HOME"
  for pkg in "${todo[@]}"; do
    out=$(run "pm disable-user --user 0 $pkg" 2>&1) || true
    if grep -q 'new state: disabled' <<<"$out"; then
      method=disable
    else
      # Some Samsung packages are "protected" from disabling; remove for user 0 instead (still reversible).
      out=$(run "pm uninstall -k --user 0 $pkg" 2>&1) || true
      if grep -q Success <<<"$out"; then method=uninstall
      else warn "failed $pkg: $(tr -d '\r' <<<"$out" | head -n1)"; continue; fi
    fi
    echo "$(date +%F_%T) $method $pkg" >> "$DEBLOAT_HISTORY"
    ok "$method $pkg"
  done
  notify "Debloat done: $(basename "$list")"
  info "Undo any time: adbc debloat restore"
}

debloat_restore() {
  [ -s "$DEBLOAT_HISTORY" ] || die "no debloat history at $DEBLOAT_HISTORY"
  require_backend
  confirm "Restore all $(wc -l < "$DEBLOAT_HISTORY") package(s) from history?" || return 0
  local _ method pkg
  while read -r _ method pkg; do
    case $method in
      disable)   run "pm enable $pkg" >/dev/null && ok "enabled $pkg" || warn "failed $pkg" ;;
      uninstall) run "cmd package install-existing $pkg" >/dev/null && ok "restored $pkg" || warn "failed $pkg" ;;
    esac
  done < <(tac "$DEBLOAT_HISTORY")
  mv "$DEBLOAT_HISTORY" "$DEBLOAT_HISTORY.restored.$(date +%Y%m%d_%H%M%S)"
}

cmd_debloat() {
  local sub=${1:-help}; shift || true
  case $sub in
    lists)   ls -1 "$ADBC_ROOT/lists" | grep -vx keep.txt ;;
    preview) debloat_run preview "${1:-}" ;;
    apply)   debloat_run apply "${1:-}" ;;
    restore) debloat_restore ;;
    uad)     cmd_uad "$@" ;;
    carrier)
      run "pm list packages" | sed 's/^package://' | tr -d '\r' | grep -iE "$CARRIER_REGEX" ||
        info "no carrier packages found" ;;
    *) debloat_help; [ "$sub" = help ] ;;
  esac
}
