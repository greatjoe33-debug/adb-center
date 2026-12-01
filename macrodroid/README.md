# MacroDroid → ADB Center

Every macro runs `adbc` through Termux's `RUN_COMMAND` intent, so all logic stays in this repo.

## One-time setup (all required)
1. `bash install.sh` — sets `allow-external-apps = true` in `~/.termux/termux.properties`
   (verify: `grep allow-external-apps ~/.termux/termux.properties`).
2. Settings → Apps → MacroDroid → Permissions → *Additional permissions* →
   **Run commands in Termux environment** → Allow.
3. > ⚠️ **Settings → Apps → Termux → Appear on top → Allow.**
   > Without "Appear on top" (draw over other apps), Android blocks Termux from starting
   > from a background Intent. MacroDroid shows the action as done, but **nothing runs and
   > no error appears**. If a macro "does nothing", check this first.
4. Termux, Termux:Boot, Shizuku, MacroDroid: App info → Battery → **Unrestricted**
   (or add them to *Never sleeping apps*; apps already Unrestricted may not be listed
   there, which is fine). Turn off *Pause app activity if unused* for each.
   Then run `adbc tweak keepalive`.
5. `adbc tweak macrodroid-perms` (once, while adb or Shizuku works). Grants MacroDroid
   `WRITE_SECURE_SETTINGS`, so it can turn **Wireless debugging** on by itself after
   a reboot. This is what makes the unrooted setup hands-free.
6. Wireless debugging → when Android asks, tick **Always allow on this network** for
   your home Wi-Fi (Google: a trusted network re-allows debugging automatically).

## The Termux action (same for every macro)
Action → Connectivity → **Send Intent**, Target: **Service**

| Field | Value |
|---|---|
| Package | `com.termux` |
| Class | `com.termux.app.RunCommandService` |
| Action | `com.termux.RUN_COMMAND` |
| Extra: `com.termux.RUN_COMMAND_PATH` (String) | `/data/data/com.termux/files/usr/bin/adbc` |
| Extra: `com.termux.RUN_COMMAND_ARGUMENTS` (String array) | e.g. `tweak,anim,0.5` |
| Extra: `com.termux.RUN_COMMAND_BACKGROUND` (Boolean) | `true` |

Commands that normally ask need `--yes` in the arguments (e.g. `debloat,apply,samsung-s23-safe,--yes`).

## The "Wireless debugging ON" action
Action → Device Settings → **System Setting** → type **Global** →
key `adb_wifi_enabled`, value `1`. (Needs step 5.)

## Reboot / Wi-Fi flow (unrooted)
The Wireless debugging port is random and changes on every reboot and Wi-Fi reconnect.
Nobody stores the port: `adbc autoconnect` finds the new one each time (mDNS, then
saved port, then a local port scan). It retries for a bounded time, never hangs, and
only one copy runs at once, so the boot script and the macros below can't clash.

| Macro | Trigger | Actions |
|---|---|---|
| **Boot: Wireless debugging on** | Device Boot | Wait 30 s → System Setting `adb_wifi_enabled=1` (Termux:Boot's script is already retrying `autoconnect`, so no Termux action here) |
| **Wi-Fi: reconnect ADB** | Wi-Fi SSID Transition → Connected to *home SSID* | System Setting `adb_wifi_enabled=1` → Wait 5 s → Termux action `autoconnect,120` |
| **Manual reconnect** | Quick Settings Tile | Termux action `autoconnect,60` |

Results go to Android notifications and `~/.adbc/logs/boot.log` / `adbc log`.

## Other suggested macros

| Name | Trigger | Arguments |
|---|---|---|
| Low battery saver | Battery Level < 20% | `tweak,anim,0` |
| Battery OK | Battery Level > 40% | `tweak,anim,0.5` |
| Charging: stay awake | Power Connected | `tweak,stay-awake,on` |
| Unplugged | Power Disconnected | `tweak,stay-awake,off` |

## Alternative without Termux
MacroDroid's **Shell Script** action can run single commands through Shizuku directly
(enable the Shizuku option in the action), e.g. `settings put global window_animation_scale 0.5`.
