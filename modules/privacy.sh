# shellcheck shell=bash
# Privacy: which apps can use location, camera, microphone, contacts.
# Revokes runtime permissions only (pm revoke, user 0). Undo: adbc privacy restore.
# Scans user apps only.

PRIV_PERMS="ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION ACCESS_BACKGROUND_LOCATION CAMERA RECORD_AUDIO READ_CONTACTS WRITE_CONTACTS"
PRIV_HISTORY="$ADBC_HOME/privacy-history.txt"

# priv_granted <pkg> -> prints granted sensitive permission names, one per line
priv_granted() {
  local pkg=$1 dump p
  dump=$(run "dumpsys package $pkg" | tr -d '\r') || true
  for p in $PRIV_PERMS; do
    if grep -qE "android\.permission\.$p: granted=true" <<<"$dump"; then echo "$p"; fi
  done
}

# priv_scan -> writes pkg<TAB>permission for every user app
priv_scan() {
  require_backend
  local pkg p
  while read -r pkg; do
    [ -n "$pkg" ] || continue
    while read -r p; do
      [ -n "$p" ] && printf '%s\t%s\n' "$pkg" "$p"
    done < <(priv_granted "$pkg")
  done < <(run "pm list packages -3" | sed 's/^package://' | tr -d '\r')
}

cmd_privacy() {
  local sub=${1:-scan}
  case $sub in
    scan)
      mkdir -p "$ADBC_HOME/state"
      local f="$ADBC_HOME/state/privacy-scan.tsv"
      priv_scan > "$f"
      if [ ! -s "$f" ]; then info "no user app has these permissions granted"; return 0; fi
      awk -F'\t' '{a[$1]=a[$1] " " $2} END{for(k in a) printf "%-44s%s\n", k, a[k]}' "$f" | sort
      info "saved: $f" ;;
    revoke)
      valid_pkg "${2:-}"
      local pkg=$2 p
      local -a perms=()
      if [ $# -ge 3 ]; then
        shift 2
        for p in "$@"; do p=${p#android.permission.}; [[ $p =~ ^[A-Z_]+$ ]] || die "bad permission: $p"; perms+=("$p"); done
      else
        mapfile -t perms < <(priv_granted "$pkg")
      fi
      [ ${#perms[@]} -gt 0 ] || { info "nothing to revoke for $pkg"; return 0; }
      printf '  %s\n' "${perms[@]}"
      confirm "Revoke these ${#perms[@]} permission(s) from $pkg? (undo: adbc privacy restore)" || return 0
      mkdir -p "$ADBC_HOME/state"
      printf '%s\n' "${perms[@]/#/$pkg	}" > "$ADBC_HOME/state/privacy-before-$pkg-$(date +%Y%m%d_%H%M%S).txt"
      mkdir -p "$ADBC_HOME"
      for p in "${perms[@]}"; do
        if run "pm revoke $pkg android.permission.$p" >/dev/null 2>&1; then
          echo "$(date +%F_%T) $pkg $p" >> "$PRIV_HISTORY"
          ok "revoked $p from $pkg"
        else
          warn "failed $p (some permissions cannot be revoked)"
        fi
      done ;;
    restore)
      [ -s "$PRIV_HISTORY" ] || die "no privacy history: $PRIV_HISTORY"
      confirm "Give back the $(wc -l < "$PRIV_HISTORY") revoked permission(s)?" || return 0
      local _ pkg p
      while read -r _ pkg p; do
        if run "pm grant $pkg android.permission.$p" >/dev/null 2>&1; then ok "granted $p to $pkg"
        else warn "failed $p for $pkg"; fi
      done < <(tac "$PRIV_HISTORY")
      mv "$PRIV_HISTORY" "$PRIV_HISTORY.restored.$(date +%Y%m%d_%H%M%S)" ;;
    *) die "usage: adbc privacy scan | revoke <pkg> [permission...] | restore" ;;
  esac
}
