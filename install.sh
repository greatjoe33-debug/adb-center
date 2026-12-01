#!/usr/bin/env bash
# ADB Center installer — run inside Termux:  bash install.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
say() { printf '\e[36m::\e[0m %s\n' "$*"; }

if [ -z "${PREFIX:-}" ] || ! command -v pkg >/dev/null 2>&1; then
  echo "This installer is meant for Termux." >&2; exit 1
fi

say "Installing packages"
pkg update -y
pkg install -y android-tools openssh git termux-api jq curl coreutils grep sed gawk procps less nmap
# optional: 'adbc pair' QR code (qrencode) and photo/OCR (tesseract) methods
pkg install -y libqrencode tesseract || say "libqrencode/tesseract not installed: adbc pair falls back to typing"

say "Linking adbc into \$PREFIX/bin"
chmod +x "$ROOT/bin/adbc" "$ROOT"/boot/*.sh
ln -sf "$ROOT/bin/adbc" "$PREFIX/bin/adbc"

say "Creating ~/.adbc and ~/.local/bin (put rish there)"
mkdir -p "$HOME/.adbc/logs" "$HOME/.local/bin"
grep -q '.local/bin' "$HOME/.bashrc" 2>/dev/null ||
  echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.bashrc"

if [ -f "$HOME/.local/bin/rish" ]; then
  say "Fixing rish (package id + dex permissions)"
  sed -i 's/RISH_APPLICATION_ID="PKG"/RISH_APPLICATION_ID="com.termux"/' "$HOME/.local/bin/rish"
  chmod +x "$HOME/.local/bin/rish"
  [ -f "$HOME/.local/bin/rish_shizuku.dex" ] && chmod 400 "$HOME/.local/bin/rish_shizuku.dex"
else
  say "rish not found yet: Shizuku > 'Use Shizuku in terminal apps' > Export, then copy"
  say "  rish + rish_shizuku.dex into ~/.local/bin and re-run this installer"
fi

say "Installing Termux:Boot script"
mkdir -p "$HOME/.termux/boot"
cp "$ROOT/boot/00-start.sh" "$HOME/.termux/boot/00-adbc.sh"
chmod +x "$HOME/.termux/boot/00-adbc.sh"

say "Enabling allow-external-apps (required for MacroDroid -> Termux RUN_COMMAND)"
PROPS="$HOME/.termux/termux.properties"
mkdir -p "$HOME/.termux"
touch "$PROPS"
if grep -qE '^[[:space:]]*#?[[:space:]]*allow-external-apps' "$PROPS"; then
  # replace any existing line, commented-out or set to false
  sed -i -E 's/^[[:space:]]*#?[[:space:]]*allow-external-apps.*/allow-external-apps = true/' "$PROPS"
else
  echo 'allow-external-apps = true' >> "$PROPS"
fi
grep -qx 'allow-external-apps = true' "$PROPS" || { echo "failed to set allow-external-apps" >&2; exit 1; }
termux-reload-settings || true

cat <<'EOT'

  Manual Android settings (cannot be scripted):
   1. Settings > Apps > MacroDroid > Permissions > Additional permissions >
      "Run commands in Termux environment" > Allow
   2. Settings > Apps > Termux > "Appear on top" > Allow
      (otherwise Termux can't start from background Intents and fails silently)
   3. Termux, Termux:Boot, Shizuku, MacroDroid: App info > Battery > Unrestricted
      (or Never sleeping apps). Turn off "Pause app activity if unused".
   4. Open Termux:Boot once so Android lets it run at boot.

EOT
[ -d "$HOME/storage" ] || termux-setup-storage || true

say "Done. Next:"
echo "  1) adbc pair                 (choose 3 = this phone; Wireless debugging > Pair device with pairing code)"
echo "  2) adbc connect"
echo "  3) adbc shizuku start"
echo "  4) adbc tweak keepalive"
echo "     adbc tweak macrodroid-perms   (lets MacroDroid turn Wireless debugging on)"
echo "  5) adbc                      (menu)"
