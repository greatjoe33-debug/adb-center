#!/data/data/com.termux/files/usr/bin/sh
# Termux:Boot — runs after phone boot (installed to ~/.termux/boot/00-adbc.sh).
#
# Non-root S23 flow:
#   MacroDroid "Boot" macro turns Wireless debugging ON (needs WRITE_SECURE_SETTINGS,
#   granted once with: adbc tweak macrodroid-perms). Meanwhile this script retries
#   `adbc autoconnect` for up to 5 min, discovering the new random port via mDNS
#   (fallback: saved port, then local port scan). It never hangs: every step has a
#   timeout, and autoconnect is single-instance, so MacroDroid's Wi-Fi macro can call
#   it too without clashing.
export PATH="$HOME/.local/bin:$PATH"
LOG="$HOME/.adbc/logs/boot.log"
mkdir -p "$HOME/.adbc/logs"

termux-wake-lock
sshd

{
  echo "=== boot $(date '+%F %T') ==="

  # `adbc wifi off` sets adb_auto=off: then leave Wireless debugging alone.
  AUTO=$(grep -m1 '^adb_auto=' "$HOME/.adbc/config" 2>/dev/null | cut -d= -f2)

  # ROOT ONLY (skipped on unrooted phones): turn on Wireless debugging + lock port 5555.
  if [ "$AUTO" != off ] && timeout 5 su -c true >/dev/null 2>&1; then
    timeout 15 su -c 'settings put global adb_wifi_enabled 1; setprop service.adb.tcp.port 5555; stop adbd; start adbd'
  fi

  # Give the system and Wi-Fi time to come up, then retry for up to 300 s.
  sleep 20
  timeout 330 adbc autoconnect 300
  echo "autoconnect exit=$?"
} >> "$LOG" 2>&1

termux-wake-unlock
