# ADB Center — Build Instructions

A self-hosted "control center" for an Android phone that runs **on the phone itself**
(Termux), can be driven **remotely** (Termius over SSH), **automated** (MacroDroid),
and uses the strongest privilege available: **root → Shizuku → wireless ADB**.

---

## 0. Quick Start (Galaxy S23, SM-S911W)

```bash
# in Termux, after installing the apps in §3.1
pkg install -y git gh
gh auth login                      # repo is private: log in first (or use a token)
gh repo clone greatjoe33-debug/adb-center ~/adb-center
bash ~/adb-center/install.sh
adbc pair <pair-port> <code>      # Wireless debugging > Pair device with pairing code
adbc connect                       # finds the port automatically
adbc shizuku start
adbc tweak keepalive
adbc debloat preview samsung-s23-safe
adbc                               # menu
```

Full command list: `adbc help`, `adbc app help`, `adbc device help`, `adbc tweak help`, `adbc debloat help`.

---

## 1. Goals

| # | Goal | How |
|---|------|-----|
| 1 | Run ADB/shell commands on-device without a PC | Termux + `android-tools` / Shizuku `rish` / `su` |
| 2 | One menu-driven CLI (`adbc`) for common jobs | Bash scripts in this repo |
| 3 | Remote control from PC / another phone | Termux `sshd` + Termius |
| 4 | Trigger actions automatically (time, battery, Wi-Fi, NFC…) | MacroDroid → Termux `RUN_COMMAND` intent or MacroDroid Shizuku shell |
| 5 | Work on both rooted and non-rooted phones | Backend auto-detect layer |

---

## 2. Architecture

```
            ┌──────────────┐        SSH :8022        ┌───────────────┐
            │   Termius    │ ───────────────────────▶│    Termux     │
            │ (PC / phone) │                         │  sshd + adbc  │
            └──────────────┘                         └──────┬────────┘
                                                            │ run()
┌──────────────┐  RUN_COMMAND intent                        ▼
│  MacroDroid  │ ─────────────────────────────▶  ┌─────────────────────┐
│  (triggers)  │                                 │   Backend selector  │
└──────────────┘                                 ├─────────────────────┤
                                                 │ 1. su -c   (root)   │
                                                 │ 2. rish -c (Shizuku)│
                                                 │ 3. adb shell (Wi-Fi │
                                                 │    debug, localhost)│
                                                 └─────────────────────┘
```

**Privilege levels**

| Backend | Power | Survives reboot? | Notes |
|---|---|---|---|
| `su` (Magisk/KernelSU) | Full root | Yes | Can edit `/data`, `/system` props, set fixed ADB port |
| `rish` (Shizuku) | ADB-shell uid (2000) | Needs Shizuku restart after reboot (unless rooted) | Best non-root option |
| `adb` to localhost | ADB-shell uid (2000) | Needs re-pair/connect after reboot | Fallback / also used to start Shizuku |

---

## 3. Phone Setup

### 3.1 Install apps (use these sources)

| App | Source | Why |
|---|---|---|
| Termux | **F-Droid or GitHub releases** (NOT Play Store) | Play Store build is outdated/broken |
| Termux:API | Same source as Termux (signatures must match) | Notifications, clipboard, battery, toasts |
| Termux:Boot | Same source | Auto-start sshd/adbc on boot |
| Termux:Widget | Same source (optional) | Home-screen buttons for scripts |
| Shizuku | Play Store or GitHub | `rish` shell + app permissions |
| MacroDroid | Play Store | Automation triggers |
| Termius | Play Store / desktop | SSH client |
| Magisk or KernelSU | GitHub | Only if rooting |

> All Termux plugin apps **must** come from the same source as Termux itself.

### 3.2 Termux base packages

```bash
pkg update && pkg upgrade -y
pkg install -y android-tools openssh git termux-api jq curl nano which
termux-setup-storage          # grant storage access
```

### 3.3 Enable Wireless Debugging (Android 11+)

1. Settings → About phone → tap **Build number** 7× → Developer options on.
2. Developer options → **Wireless debugging** ON (be on Wi-Fi).
3. Split screen: Termux + Settings. Tap **Pair device with pairing code**.
4. In Termux:

```bash
adb pair 127.0.0.1:<PAIR_PORT> <6-digit-code>
adb connect 127.0.0.1:<CONNECT_PORT>     # port shown on Wireless debugging main screen
adb devices                               # should list the device
```

5. (Optional) lock a fixed port until next reboot:

```bash
adb tcpip 5555 && sleep 2 && adb connect 127.0.0.1:5555
```

### 3.4 Shizuku + `rish`

1. Open Shizuku → **Start via Wireless debugging** (or "Start (root)" if rooted).
2. Shizuku → *Use Shizuku in terminal apps* → **Export files** → save to a folder.
3. In Termux:

```bash
mkdir -p ~/.local/bin
cp /sdcard/<export-folder>/rish /sdcard/<export-folder>/rish_shizuku.dex ~/.local/bin/
sed -i 's/PKG/com.termux/' ~/.local/bin/rish   # set RISH_APPLICATION_ID to com.termux
chmod +x ~/.local/bin/rish
chmod 400 ~/.local/bin/rish_shizuku.dex         # Android 14+ requires read-only dex
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
rish -c id                                       # expect uid=2000(shell)
```

> Check the exported `rish` file — the line to edit is `RISH_APPLICATION_ID="PKG"`.

### 3.5 Root (optional)

- Install **Magisk** (or **KernelSU**), grant Termux root when prompted.
- Test: `su -c id` → `uid=0(root)`.
- Fixed ADB port on every boot (root only), put in a Termux:Boot script:

```bash
su -c 'setprop service.adb.tcp.port 5555; stop adbd; start adbd'
```

- Shizuku can then start automatically on boot via root.

### 3.6 SSH access for Termius

```bash
passwd                     # set a Termux password
whoami                     # note the username (u0_aXXX)
sshd                       # starts on port 8022
ip -4 addr show wlan0      # phone IP
```

In Termius: new host → IP of phone, port **8022**, user from `whoami`.
Better: generate a key in Termius, paste the public key into `~/.ssh/authorized_keys`,
then disable password auth in `$PREFIX/etc/ssh/sshd_config` (`PasswordAuthentication no`).

Auto-start on boot — `~/.termux/boot/00-start.sh`:

```bash
#!/data/data/com.termux/files/usr/bin/sh
termux-wake-lock
sshd
```

### 3.7 Allow MacroDroid to run Termux commands

```bash
mkdir -p ~/.termux
echo 'allow-external-apps = true' >> ~/.termux/termux.properties
termux-reload-settings
```

Then: Android Settings → Apps → MacroDroid → Permissions → *Additional permissions* →
**Run commands in Termux environment** → Allow.

Also disable battery optimization for Termux, Shizuku, and MacroDroid.

---

## 4. Repo Layout

```
adb-center/
├── ADB-CENTER.md            # this file
├── install.sh               # one-shot setup: packages, symlinks, PATH, boot script
├── bin/
│   └── adbc                 # main entry: interactive menu + subcommands
├── lib/
│   ├── backend.sh           # detects root / rish / adb, exposes run()
│   ├── ui.sh                # colors, menus, confirm prompts
│   └── config.sh            # ~/.adbc/config get/set + log() to ~/.adbc/logs/adbc.log
├── modules/
│   ├── connect.sh           # pair, connect, reconnect, fixed port
│   ├── apps.sh              # list, install APK, uninstall/disable for user, grant perms
│   ├── device.sh            # battery, storage, props, reboot modes, screen on/off
│   ├── tweaks.sh            # animation scale, DPI, settings put …
│   ├── backup.sh            # pull APKs, media, settings dump
│   ├── debloat.sh           # applies a package list safely (disable-user, reversible)
│   └── shizuku.sh           # start Shizuku via adb, check status
├── lists/
│   ├── samsung-s23-safe.txt      # safe-to-disable bloat for SM-S911W
│   ├── samsung-s23-optional.txt  # features some people use — review first
│   └── keep.txt                  # protected apps, never debloated (§10)
├── boot/
│   └── 00-start.sh          # copied to ~/.termux/boot/
└── macrodroid/
    └── README.md            # how each macro calls adbc
```

---

## 5. Core Design

### 5.1 Backend layer (`lib/backend.sh`)

Every module calls `run "<command>"` — never `su`/`rish`/`adb` directly.

```bash
#!/data/data/com.termux/files/usr/bin/bash
# Picks the strongest available backend once, caches it in $ADBC_BACKEND.

detect_backend() {
  if [ -n "$ADBC_FORCE_BACKEND" ]; then ADBC_BACKEND=$ADBC_FORCE_BACKEND; return; fi
  if command -v su >/dev/null && su -c true 2>/dev/null; then
    ADBC_BACKEND=root
  elif command -v rish >/dev/null && timeout 5 rish -c true 2>/dev/null; then
    ADBC_BACKEND=rish
  elif adb devices 2>/dev/null | grep -qE '\sdevice$'; then
    ADBC_BACKEND=adb
  else
    ADBC_BACKEND=none
  fi
  export ADBC_BACKEND
}

run() {
  case "$ADBC_BACKEND" in
    root) su -c "$*" ;;
    rish) rish -c "$*" ;;
    adb)  adb shell "$*" ;;
    *)    echo "No backend. Run: adbc connect" >&2; return 1 ;;
  esac
}
```

### 5.2 Main entry (`bin/adbc`)

- No args → interactive numbered menu (good on Termius/phone keyboard).
- With args → non-interactive, for MacroDroid and scripts:

```
adbc status                    # backend, battery, storage, IP
adbc connect                   # reconnect wireless adb
adbc app list [user|system]
adbc app disable <pkg>         # pm disable-user --user 0
adbc app enable  <pkg>
adbc app grant   <pkg> <perm>
adbc tweak anim 0.5
adbc debloat preview samsung-s23-safe   # apply: adbc debloat apply ...
adbc backup apks
adbc shizuku start
```

### 5.3 Rules for every script

1. `set -euo pipefail` at the top of each script.
2. **Destructive actions need confirmation** unless `--yes` is passed.
3. **Prefer reversible commands**: `pm disable-user --user 0` / `pm uninstall -k --user 0`
   over anything touching `/system`.
4. Log every `run` call with timestamp to `~/.adbc/logs/adbc.log`.
5. Non-interactive mode prints plain output (no colors) when `! -t 1`, so MacroDroid can parse it.
6. Optional `termux-notification` / `termux-toast` on completion.

### 5.4 Useful command reference

```bash
# apps
pm list packages -3                       # user apps
pm disable-user --user 0 <pkg>
pm enable <pkg>
pm uninstall -k --user 0 <pkg>            # reversible: cmd package install-existing <pkg>
pm grant <pkg> android.permission.WRITE_SECURE_SETTINGS
appops set <pkg> RUN_IN_BACKGROUND ignore
# device
dumpsys battery | grep level
settings put global window_animation_scale 0.5
settings put global transition_animation_scale 0.5
settings put global animator_duration_scale 0.5
wm density 420 ; wm density reset
input keyevent 26                         # power
svc wifi enable|disable
cmd connectivity airplane-mode enable|disable
screencap -p /sdcard/adbc_shot.png
# start Shizuku from adb (non-root)
sh /sdcard/Android/data/moe.shizuku.privileged.api/start.sh
```

---

## 6. MacroDroid Integration

**Option A — call `adbc` in Termux (recommended, one source of truth)**

Action: *Send Intent* → target **Service**

| Field | Value |
|---|---|
| Package | `com.termux` |
| Class | `com.termux.app.RunCommandService` |
| Action | `com.termux.RUN_COMMAND` |
| Extra 1 | `com.termux.RUN_COMMAND_PATH` = `/data/data/com.termux/files/usr/bin/adbc` (symlink made by install.sh) |
| Extra 2 | `com.termux.RUN_COMMAND_ARGUMENTS` (String[]) = `tweak,anim,0.5` |
| Extra 3 | `com.termux.RUN_COMMAND_BACKGROUND` (Boolean) = `true` |

**Option B — MacroDroid's own Shell Script action** with Shizuku or root enabled,
for single quick commands without Termux.

**Example macros**

| Trigger | Action |
|---|---|
| Device boot | `adbc shizuku start` then `adbc connect` |
| Battery < 20% | `adbc tweak anim 0` + `svc wifi disable` |
| Connect to home Wi-Fi | start `sshd` |
| Quick tile / widget | `adbc status` → notification |

---

## 7. Security

- Wireless debugging = full shell access to anyone on the same network who can pair.
  Turn it off on public Wi-Fi; MacroDroid can toggle it by Wi-Fi SSID.
- SSH: key auth only, never expose port 8022 to the internet (use Tailscale if remote).
- Keep `allow-external-apps` on only if you use MacroDroid with Termux.
- Review debloat lists before applying; always `--dry-run` first.

---

## 8. Build Order (milestones)

☑ = code written (not yet tested on the phone). 1, 7 and 9 happen on the device.

1. ✅ Phone setup (§3) — `adb devices` + `rish -c id` work (unrooted, no `su`)
2. ✅ `lib/backend.sh` + `adbc status` — tested (adb + rish)
3. ✅ `modules/connect.sh` + `modules/shizuku.sh` — tested
4. ✅ `modules/apps.sh` + `modules/device.sh` — tested
5. ☑ Interactive menu in `bin/adbc`
6. ☑ `install.sh` + boot script
7. ✅ MacroDroid macros (§6) — tested on the phone, working
8. ✅ `debloat.sh`, `backup.sh`, `tweaks.sh` — tested on the phone, working
9. ✅ Test matrix: Shizuku ✅ · adb ✅ · root n/a (not rooted) — tested 2026-12-01, SM-S911W, Android 17 / One UI 9.0

---

## 9. Troubleshooting

| Problem | Fix |
|---|---|
| `adb: device offline` / port changed | Re-open Wireless debugging, `adb connect` new port; or `adb tcpip 5555` |
| `rish`: permission denied on dex | `chmod 400 rish_shizuku.dex` |
| `rish` hangs | Shizuku not running → restart it |
| MacroDroid intent does nothing | `allow-external-apps` missing, or permission not granted to MacroDroid |
| Termux killed in background | Disable battery optimization, `termux-wake-lock` |
| Wireless debugging won't turn on | Must be on Wi-Fi (any network, no internet required) |
| `adbc connect` can't find the port | `adb server-status` must show `mdns_enabled: true`; else `export ADB_MDNS=1; adb kill-server; adb start-server` (Google's fix). `adbc connect <port>` always works manually |
| Debugging asks permission every time | Tick **Always allow on this network**: Google's "trusted network" re-allows it automatically |
| MacroDroid macro "does nothing" | Termux → **Appear on top** not allowed, or `allow-external-apps` missing |
| Boot didn't reconnect | `cat ~/.adbc/logs/boot.log` |

## 10. Galaxy S23 (SM-S911W) Notes

- **Battery** — One UI kills background apps hard. For Termux, Termux:Boot, Shizuku and
  MacroDroid: App info → Battery → **Unrestricted** (or add them to *Never sleeping apps*;
  apps already Unrestricted may not be listed there — that's fine). Also turn off
  *Put unused apps to sleep* and each app's *Pause app activity if unused*.
  Also run `adbc tweak keepalive`.
- **Auto Blocker** (One UI 6+, Settings → Security and privacy) blocks commands over
  **USB** and sideloaded APKs. Wireless debugging still works; turn it off if USB adb
  or `adbc app install` is refused.
- **Wireless debugging port changes** after every reboot and Wi-Fi reconnect (no root = no
  fixed port). Handled by `adbc autoconnect`: mDNS → saved port → local `nmap` scan, retried
  for a bounded time, every call under `timeout`, single-instance lock. MacroDroid turns
  Wireless debugging back on (`adbc tweak macrodroid-perms` once), Termux:Boot reconnects.
  Full flow: `macrodroid/README.md`.
- **Protected apps**: `lists/keep.txt` (Good Lock + Home Up, QuickStar, Keys Cafe, Theme Park,
  RegiStar, Modes and Routines and their dependencies) is never debloated, whatever a list
  says. Add your own in `~/.adbc/keep.txt`.
- **Debloat**: start with `samsung-s23-safe`. `optional` contains Wallet, Pass, Health,
  Galaxy Wearable, Photos — read it and delete lines you use before applying.
  Carrier apps (Rogers/Bell/Telus/Fido/Koodo…): `adbc debloat carrier`, add the ones
  you don't want to your own list.
- **Root on the S911W**: Canadian `W` models can usually OEM-unlock (Developer options →
  OEM unlocking). Unlocking **wipes the phone** and **permanently trips Knox** (0x1):
  Samsung Wallet/Pay, Secure Folder, Samsung Pass and Samsung Health data sync stop
  working for good, even after re-locking. Shizuku gives you ~90% of what adbc does
  without root — stay unrooted unless you need `/data` access or fixed adb at boot.
- **Download mode** (for Odin/firmware): `adbc device reboot download` (root or adb backend).

---

## 11. Reused tools (licence and last update, checked 2026-12-01)

Rule: look for a maintained tool before writing code. Reuse it, or write a short shell version if it does not work in Termux.

| Tool | Repo | Licence | Last update | Use in adbc |
|---|---|---|---|---|
| UAD-ng (Universal Android Debloater Next Gen) | Universal-Debloater-Alliance/universal-android-debloater-next-generation | GPL-3.0 | 2026-11-28 | **Used.** Package list only (`lists/uad-ng.tsv`, Recommended + Advanced, Expert/Unsafe excluded). Refresh: `adbc debloat uad update` (needs `jq`, `curl`). The UAD GUI is not used (PC/USB). |
| Battery Historian | google/battery-historian | not declared (NOASSERTION) | 2019-07-15, **archived** | **Not used** (archived). `adbc health` reads `dumpsys battery`/`batterystats` in shell. |
| adb-wifi-qr | Pablo-Servisol/adb-wifi-qr (also GaneshPanwar/adb_wifi_qr) | MIT | 2026-10-26 | **Not used**: Windows tool. Pairing is done in shell (`adbc pair`, mDNS). QR scanning is not implemented. |
| AMDH (Android Mobile Device Hardening) | A-YATTA/AMDH | GPL-3.0 | 2026-10-28 | **Not used**: hardening, not debloat or health. |

Snapshot of `lists/uad-ng.tsv`: 4178 packages (3018 Recommended, 1160 Advanced) from the UAD-ng data file of 2026-11-28. The list is GPL-3.0, from the upstream project.

## 12. New commands (session 2026-12-01)

Every command that changes the phone shows a preview, asks for confirmation (`--yes` skips it), saves state before, and has an undo. Logs: `adbc log`.

| Command | What it does | Undo |
|---|---|---|
| `adbc debloat uad preview [recommended\|advanced]` | Shows UAD packages installed on the phone (default: Recommended) | — |
| `adbc debloat uad apply [recommended\|advanced]` | `pm uninstall -k --user 0` on those packages; state saved in `~/.adbc/state/` | `adbc debloat restore`, or `adbc app restore <pkg>` |
| `adbc debloat uad update` | Rebuilds the list from upstream into `~/.adbc/uad-ng.tsv` | — |
| `adbc health [report\|compare]` | Battery level, state, health, temperature, cycles and wear (if sysfs readable), heaviest apps, RAM hogs, storage. Each run saved in `~/.adbc/reports/` | — |
| `adbc privacy scan` | User apps with location, camera, microphone or contacts granted | — |
| `adbc privacy revoke <pkg> [perm...]` | `pm revoke` (runtime permissions only) | `adbc privacy restore` |
| `adbc antipub on [host] / off / status` | Private DNS (default `dns.adguard-dns.com`); saves the original setting | `adbc antipub off` |
| `adbc crash <pkg>` | Recent `logcat *:E` lines for that package | — |
| `adbc pair` (no args) | mDNS finds `_adb-tls-pairing`, then asks for the 6-digit code | — |

Never used: Expert/Unsafe UAD entries, root, anything under `/system`.

