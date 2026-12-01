# shellcheck shell=bash
# UAD-ng debloat (Universal Android Debloater Next Generation, GPL-3.0, updated 2026-11-28).
# We reuse its package list, not its code. Only Recommended is used by default;
# Advanced needs an explicit ask. Expert and Unsafe are never used.
# Preview by default. Every removal is logged and undone with: adbc debloat restore

UAD_REPO_LIST="$ADBC_ROOT/lists/uad-ng.tsv"
UAD_LOCAL_LIST="$ADBC_HOME/uad-ng.tsv"
UAD_URL=https://raw.githubusercontent.com/Universal-Debloater-Alliance/universal-android-debloater-next-generation/main/resources/assets/uad_lists.json
# Same filter as the repo snapshot: Recommended + Advanced, one line per package.
UAD_JQ='to_entries
  | map(select(.value.removal == "Recommended" or .value.removal == "Advanced"))
  | sort_by(.key)
  | .[]
  | [.key, .value.removal, (.value.list // ""), ((.value.description // "") | gsub("[[:space:]]+"; " ") | .[0:160])]
  | @tsv'

uad_file() { if [ -s "$UAD_LOCAL_LIST" ]; then echo "$UAD_LOCAL_LIST"; else echo "$UAD_REPO_LIST"; fi; }

# Downloads the current UAD-ng data and rebuilds the list in ~/.adbc (does not touch the repo).
uad_update() {
  command -v jq >/dev/null 2>&1 || die "jq is needed: pkg install -y jq"
  command -v curl >/dev/null 2>&1 || die "curl is needed: pkg install -y curl"
  mkdir -p "$ADBC_HOME"
  local raw="$ADBC_HOME/uad_lists.json.tmp"
  timeout 90 curl -fsSL "$UAD_URL" -o "$raw" || die "download failed: $UAD_URL"
  jq -e 'type == "object"' "$raw" >/dev/null 2>&1 || die "downloaded file is not UAD-ng data"
  {
    echo "# UAD-ng list (Recommended + Advanced only). GPL-3.0. Built $(date +%F) from upstream."
    echo "# Format: package<TAB>removal<TAB>category<TAB>description"
    jq -r "$UAD_JQ" "$raw"
  } > "$UAD_LOCAL_LIST.tmp"
  mv "$UAD_LOCAL_LIST.tmp" "$UAD_LOCAL_LIST"
  rm -f "$raw"
  ok "updated: $UAD_LOCAL_LIST ($(grep -vc '^#' "$UAD_LOCAL_LIST") packages)"
}

# uad_run preview|apply recommended|advanced
uad_run() {
  local mode=$1 level=$2 file pkg removal category desc installed keep ts out i
  local -a todo=() shown=()
  file=$(uad_file)
  require_backend
  installed=$(run "pm list packages" | sed 's/^package://' | tr -d '\r')
  keep=$(load_keep)

  while IFS=$'\t' read -r pkg removal category desc; do
    [[ $pkg =~ ^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$ ]] || continue
    if [ "$level" != advanced ] && [ "$removal" != Recommended ]; then continue; fi
    grep -qxF "$pkg" <<<"$installed" || continue
    if grep -qxF "$pkg" <<<"$keep"; then warn "protected by keep.txt, skipped: $pkg"; continue; fi
    todo+=("$pkg")
    shown+=("$(printf '%-11s %-44s %s' "$removal" "$pkg" "${desc:0:70}")")
  done < <(grep -v '^#' "$file")

  if [ ${#todo[@]} -eq 0 ]; then ok "nothing to do (absent, already removed, or protected)"; return 0; fi
  for i in "${shown[@]}"; do echo "  $i"; done
  info "${#todo[@]} package(s) [$level] from $(basename "$file")"

  if [ "$mode" = preview ]; then
    info "preview only. To apply: adbc debloat uad apply $level"
    return 0
  fi
  confirm "Remove these ${#todo[@]} packages for user 0? (undo: adbc debloat restore)" || return 0

  # State before, so you can compare later.
  ts=$(date +%Y%m%d_%H%M%S)
  mkdir -p "$ADBC_HOME/state"
  printf '%s\n' "$installed" > "$ADBC_HOME/state/uad-before-$ts.txt"
  info "state saved: $ADBC_HOME/state/uad-before-$ts.txt"

  mkdir -p "$ADBC_HOME"
  for pkg in "${todo[@]}"; do
    out=$(run "pm uninstall -k --user 0 $pkg" 2>&1) || true
    if grep -q Success <<<"$out"; then
      echo "$(date +%F_%T) uninstall $pkg" >> "$DEBLOAT_HISTORY"
      ok "removed $pkg"
    else
      warn "failed $pkg: $(tr -d '\r' <<<"$out" | head -n1)"
    fi
  done
  run "pm list packages" | sed 's/^package://' | tr -d '\r' > "$ADBC_HOME/state/uad-after-$ts.txt" || true
  notify "UAD debloat ($level) done"
  info "undo all: adbc debloat restore   |  one app: adbc app restore <pkg>"
}

cmd_uad() {
  local sub=${1:-preview} level=${2:-recommended}
  case $sub in
    update) uad_update ;;
    preview|apply)
      case $level in recommended|advanced) ;; *) die "level: recommended|advanced" ;; esac
      uad_run "$sub" "$level" ;;
    *) die "usage: adbc debloat uad [preview|apply] [recommended|advanced] | adbc debloat uad update" ;;
  esac
}
