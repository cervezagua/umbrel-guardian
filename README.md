# 🛡 Umbrel Guardian

A lightweight monitoring, backup, and Telegram bot toolkit for **Umbrel OS**.
Runs directly on the host — no Umbrel app store required, no modifications to Umbrel core.

---

## ✨ Features

| Feature | Description |
|---|---|
| 🤖 **Telegram Bot** | Always-running bot — control your node from your phone |
| 🚨 **Health Alerts** | Proactive notifications for high disk usage & unhealthy apps |
| 💾 **Automated Backups** | Daily rsync to an external drive with rotation and Telegram notifications |
| 📊 **Daily Summary** | Morning status report delivered to Telegram at 09:00 |
| 🔄 **Self-healing across reboots & OTAs** | Re-installs itself on every boot via Umbrel's pre-start hook — survives reboots and OS updates on the SD-card-boot + SSD-data layout |
| 🔌 **Backup Drive Auto-Mount** | udev hot-plug + boot service — mount backup drive automatically |
| 🔍 **Corruption Detection** | Parses the configs umbrelOS cannot start without, on the node *and* in the backup — a comparison cannot see corruption |
| 🛟 **Guided Restore** | `/restore` puts a damaged config back from the backup, and refuses to restore the wrong way round |
| 🩺 **Disk Health** | SMART (SATA, NVMe and USB drives, including a USB or NVMe boot drive), SD/eMMC wear and kernel I/O errors, latched so a failing card cannot go quiet again |
| ⚡ **Unclean Shutdown Alerts** | Tells you when the plug was pulled — the most common cause of silently corrupted config |
| 🔔 **umbrelOS Relay** | Forwards umbrelOS's own notifications, version and available updates to Telegram |
| 🔐 **Access Control** | Authorized users list + safe mode with PIN lock |
| 🛡 **Security Hardened** | Rate limiting, input validation, sandboxed systemd services |
<img width="168" height="320" alt="telegram_ss" src="https://github.com/user-attachments/assets/8b5e26e1-40b3-4820-b062-32818f930692" />
<img width="208" height="320" alt="Terminal_ss" src="https://github.com/user-attachments/assets/f445b626-9a86-4100-b751-243bfddddc76" />


## 📋 Requirements

- umbrelOS — tested on **1.7.2**, **1.7.4** and **2.0**. Updated for **2.1** from its source, but not yet tested on a 2.1 device
- Raspberry Pi — tested on a **Pi 5 (8 GB)** and a **Pi 4 (4 GB)**, booting from SD card. Booting from a USB or NVMe drive (a Pi 4 can since umbrelOS 2.1) should work but is untested
- A Telegram bot token (from [@BotFather](https://t.me/BotFather))
- Your Telegram Chat ID (from [@userinfobot](https://t.me/userinfobot))
- *(Optional)* An external USB/SATA drive for backups

---

## 🚀 Install

You need a shell on the node. **umbrelOS 2.1 turns SSH off by default on new
installs** (nodes that were set up before 2.1 keep SSH as it was). Either turn
SSH on in umbrelOS Settings, or use the Terminal in umbrelOS Settings, which
opens a shell as the `umbrel` user and works from a phone too. `sudo` asks for
your Umbrel password either way.

```bash
cd ~/umbrel
sudo git clone https://github.com/cervezagua/umbrel-guardian
cd umbrel-guardian
sudo bash install.sh
```

If a previous `config.env` exists, the installer asks before overwriting it — for routine updates use `reinstall-services.sh` instead (see [Update](#-update)), which keeps your config. The interactive installer then walks you through **8 steps**:

1. 🔍 Auto-detect Umbrel directory
2. ⚙️ System prerequisites (Docker group, `python3-venv`)
3. 🐍 Python prerequisites (a venv is created inside the install dir in step 8)
4. 📱 Telegram bot token + chat ID + optional safe mode PIN
5. 💾 Backup drive (auto-detected, never offering a partition on the drive umbrelOS runs from; if none is connected you can plug one in and re-scan, or explicitly skip — and you're reminded at the end if backups end up unconfigured)
6. 🩺 Health monitoring interval
7. 📦 Copy files to the persistent install directory
8. 🔧 Install & enable systemd services + deploy the recovery hook (both layers) + build the venv via `pip install -r requirements.txt`

---

## 🤖 Bot Commands

| Command | Description |
|---|---|
| `/status` | 🖥 System overview — disk, RAM, CPU, uptime, app count |
| `/uptime` | ⏱ System uptime |
| `/apps` | 📦 List installed apps with state — each line has a tappable `/restart_<id>` shortcut |
| `/health` | 🩺 Run a health check now and report results |
| `/restart <app_id>` | 🔄 Restart a specific app. Accepts prefix matches (e.g. `/restart adguard` resolves to `adguard-home`) |
| `/restart unhealthy` | 🔄 Restart apps in unknown/failed state (skips intentionally stopped apps) |
| `/logs <app_id> [n]` | 📋 Last N lines of an app's container logs (default: 50) |
| `/backup` | ⏳ Trigger a manual backup immediately |
| `/verify_backup` | 🔍 Check the backup is actually restorable — including whether its files still parse (add `deep` for a full file-by-file compare) |
| `/disk_health` | 🩺 Kernel I/O errors, filesystem (ext4) errors, SMART attributes including NVMe wear, SD/eMMC wear (alias: `/disks`). The drive umbrelOS runs from is marked *(system drive)*. A filesystem error means damaged metadata, not a failing drive — repair with `e2fsck` while unmounted |
| `/restore` | 🛟 List config files damaged here but intact in the backup; `/restore all` puts them back (blocked by `/lock` — it writes) |
| `/storage` | 💾 Per-app storage usage |
| `/notifications` | 🔔 Pending umbrelOS notifications |
| `/updates` | 🔄 umbrelOS version, release channel, and available updates |
| `/schedule` | 🗓 When the health check and backup next run, and the current repeat setting |
| `/interval <15m\|30m\|1h\|3h\|12h>` | ⏱ How often the health check runs |
| `/backup_time <HH:MM>` | 🗓 Daily backup time, 24-hour, in the system timezone. Reschedules only — it never runs a backup |
| `/alerts <hours>` | 🔔 How long before an unchanged problem is mentioned again (`0` = never) |
| `/system_reboot` | 🔄 Reboot the Pi (2-step confirm; +60s grace) |
| `/system_shutdown` | ⏻ Power off the Pi (2-step confirm; needs physical access to restart) |
| `/restart_docker` | 🔄 Restart Docker daemon (2-step confirm; briefly interrupts all containers) |
| `/restart_umbrel` | 🔄 Restart umbreld (2-step confirm; brief web UI outage — also clears apps stuck in a transient state, see below) |
| `/system_cancel` | ⛔ Cancel a pending reboot or shutdown (within the +60s grace window) |
| `/lock` | 🔒 Enable safe mode — disables dangerous commands |
| `/unlock <PIN>` | 🔓 Disable safe mode |
| `/help` | ❓ Show available commands (alias: `/start`) |

### Command list for BotFather

Paste this into Telegram to get a tappable command menu in the chat: message
[@BotFather](https://t.me/BotFather) → `/setcommands` → pick your bot → paste the
whole block below in one message. Or do it in BotFather's Mini App — tap
@BotFather's profile → **Open App** → your bot → its commands — which is the
same thing without the slash commands.

```
status - System overview: disk, RAM, CPU, uptime, app count
apps - List installed apps with their state
health - Run a health check now and report results
uptime - System uptime
disk_health - Kernel I/O errors, SMART attributes, SD/eMMC wear
storage - Per-app storage usage
verify_backup - Check the backup is restorable (add: deep)
notifications - Pending umbrelOS notifications
updates - umbrelOS version and available updates
schedule - When checks and backups run
interval - How often the health check runs: /interval 15m|30m|1h|3h|12h
backup_time - Reschedule the daily backup: /backup_time HH:MM (24h)
alerts - Repeat an unchanged alert this often: /alerts <hours>, 0 = never
backup - Trigger a manual backup immediately
restart - Restart an app: /restart <app_id> or /restart unhealthy
logs - Container logs: /logs <app_id> [lines, default 50]
restore - List damaged config files; /restore all puts them back
system_reboot - Reboot the Pi (2-step confirm)
system_shutdown - Power off the Pi (2-step confirm)
restart_docker - Restart the Docker daemon (2-step confirm)
restart_umbrel - Restart umbreld (2-step confirm)
system_cancel - Cancel a pending reboot or shutdown
lock - Enable safe mode: disable commands that change the node
unlock - Disable safe mode: /unlock <PIN>
help - Show available commands
```

BotFather's format is `command - description`, one per line, **no leading slash**
— it adds that itself. Names are lowercase `a-z`, `0-9` and `_`, up to 32
characters; descriptions up to 256.

Four things are deliberately absent, and adding them makes the menu worse:

- **`/restart_<app_id>`** — generated per app, so it cannot be a fixed entry.
  `/apps` prints one as a tappable shortcut for every app it lists, which is
  where you actually want it.
- **`/disks`** — an alias for `/disk_health`. Listing both shows the same command
  twice.
- **`/system_reboot_confirm` and the three other `_confirm` verbs** — only valid
  inside the 30-second confirmation window. In the menu they would look like
  ordinary commands and answer `❌ No pending … to confirm.` when tapped, which
  is precisely the confusion the two-step flow exists to avoid. The bot tells you
  the exact verb to send when it asks.
- **`/start`** — Telegram already offers it as a button on a new chat, and it
  does the same thing as `/help`.

To take the menu away again: `/setcommands`, pick the bot, and send a single `-`.

### System control commands

`/system_reboot`, `/system_shutdown`, `/restart_docker`, `/restart_umbrel` all use a two-step confirmation flow to prevent accidental taps:

1. Send the command — bot replies with a warning and asks for confirmation
2. Reply `<command>_confirm` (e.g. `/system_reboot_confirm`) within **30 seconds**
3. Bot executes via a small wrapper script that runs as root via NOPASSWD sudoers

If you miss the 30-second window, the confirmation expires and you have to start over. For reboot/shutdown there's an additional **60-second grace period** after confirmation during which `/system_cancel` aborts the operation.

All four commands are blocked by `/lock` (you must `/unlock <PIN>` first). They are reached through `/etc/sudoers.d/umbrel-guardian-system`, which lists **twenty-one exact command lines and nothing else**: the five subcommands of `scripts/system_control.sh`, the read-only diagnostics in `disk_health.sh` and `verify_backup.sh`, `restore_file.sh --list`, the eight umbreld procedures the gateway exposes (the update checks under both their umbrelOS 2.1 and older names), and two `systemd-run` invocations — one to restore damaged files, one to apply the timer schedules. Twenty of the twenty-one carry no wildcard at all; the exception is the app id on `apps.restart.mutate`, which the gateway validates against umbrelOS's own id format before it reaches umbreld. It is re-deployed on every boot by `reinstall-services.sh`, because `/etc/sudoers.d/` is wiped each boot.

### When an app is stuck "restarting" forever

umbrelOS keeps each app's lifecycle state **in memory only** — it is a field on
the running `umbreld` process, never written to disk. The lifecycle scripts it
runs (`docker compose stop` / `up`) are invoked with **no timeout**, and the
state is cleared only when that command finishes or throws. So if Docker wedges
— which a failing disk will cause — the promise never settles, the state stays
`restarting`, and nothing reconciles it. The dashboard shows a spinner
indefinitely for an operation that is no longer happening.

Two consequences worth knowing:

- **Retrying makes it worse.** umbreld's `restart` does not reject a request for
  an app already in `restarting`, so each attempt launches another lifecycle
  command that queues behind the wedged one.
- **`/restart_umbrel` clears it.** Because the state was never persisted, every
  app is reconstructed as `unknown` when umbreld starts and then auto-started.

If the apps do not come back after that, the containers themselves are failing
to start and `/logs <app_id>` will say why. On a node with disk errors, check
whether the app's `docker-compose.yml` still parses — umbreld rewrites that file
on every start, so it is the file most likely to be caught mid-write by a
stalling drive.

### Restoring a damaged file

When the integrity check finds a file damaged here but intact in the backup,
`/restore` offers to put it back:

```bash
/restore          # what is damaged and recoverable
/restore all      # put all of it back
```

On umbrelOS 2.1 this matters more than it used to: umbrelOS reads its SSH
settings from `umbrel.yaml`, and when it can't apply them SSH stays off. A
damaged `umbrel.yaml` can therefore lock you out of SSH, and `/restore` from
Telegram is the way back in that doesn't need a keyboard on the Pi.

Over SSH you can also name one file:

```bash
sudo ~/umbrel/umbrel-guardian/scripts/restore_file.sh app-data/plex/settings.yml
```

**It cannot restore an arbitrary path.** The candidate list is computed from the
integrity check, and the argument is validated in its own right: a plain
relative path, no `..`, nothing outside the data directory. Ask for something
that isn't damaged, or whose *backup* copy is the broken one, and it refuses and
explains which way round the problem is.

**It never writes through a symlink.** `cp` replaces the contents of whatever a
destination link points at and leaves the link in place — as root, against
`app-data/`, which app containers are bind-mounted into, that turns a planted
symlink into an arbitrary root-owned write. Symlinked destinations are refused,
the copy lands on a temp file in the destination's own directory and is renamed
into place, and ownership comes from the containing directory rather than from
the backup, so a tampered mirror copy cannot choose who owns what replaces the
original.

It also stops umbreld before restoring `umbrel.yaml`, because umbreld holds that
file open and rewrites it on shutdown — restoring underneath a running daemon
means losing the good copy again minutes later. The broken original is kept in
`.state/restored/` either way, and the restored file is re-parsed afterwards, as
a copy that succeeds and produces an unreadable file is worse than no restore at
all.

`/restore` is blocked by `/lock`. Every other bot command is read-only; this one
writes to your data directory, which is exactly what safe mode is for.

### `/restart` resolution

The app id can be given in any of these forms:

| You send | Resolves to | How |
|---|---|---|
| `/restart adguard-home` | `adguard-home` | exact match |
| `/restart adguard` | `adguard-home` | prefix match (unique) |
| `/restart_adguard_home` | `adguard-home` | tappable shortcut from `/apps`; underscores swapped to dashes |
| `/restart n` | _ambiguous_ | matches both `nextcloud` and `nostr-relay` — bot lists both as tappable suggestions |

`/apps` emits a `/restart_<id>` link after each app line; tapping it sends the right command. Telegram only auto-links commands matching `[a-zA-Z0-9_]`, so dashes in app ids are rewritten to underscores in the link and reversed at lookup.

---

## 📁 File Layout

```
umbrel-guardian/
├── install.sh                  ← Interactive installer
├── reinstall-services.sh       ← Re-install systemd services (post-OTA)
├── uninstall.sh                ← Clean removal
├── requirements.txt            ← Python deps installed into .venv at install time
├── CHANGELOG.md                ← What changed in each update
│
├── bot/
│   └── guardian_bot.py         ← Telegram bot (runs via systemd, from .venv)
│
├── scripts/
│   ├── telegram_send.sh        ← Send a Telegram message
│   ├── system_status.sh        ← System overview
│   ├── apps_status.sh          ← App list via umbreld client / docker
│   ├── restart_app.sh          ← Restart a single app
│   ├── restart_unhealthy.sh    ← Restart apps in unknown state (skips stopped)
│   ├── app_logs.sh             ← App container logs (docker compose)
│   ├── health_check.sh         ← Proactive health alerts (timer)
│   ├── backup.sh               ← rsync backup with flock + rotation
│   ├── lib-backup-scope.sh     ← Shared: what is in scope / excluded (sourced, not run)
│   ├── lib-integrity.py        ← Parses critical configs on both sides (called, not run)
│   ├── lib-umbreld.sh          ← Shared: how to reach umbreld (sourced, not run)
│   ├── umbreld-query.sh        ← Root-only gateway, deployed outside $INSTALL_DIR
│   ├── apply-timers.sh         ← Root-only timer applier, deployed outside $INSTALL_DIR
│   ├── restore_file.sh         ← Put a damaged file back from the backup
│   ├── verify_backup.sh        ← Is the backup restorable? (fast + deep modes)
│   ├── disk_health.sh          ← SMART (incl. NVMe, USB boot drive) / eMMC wear / kernel I/O errors (root)
│   ├── umbrel_notifications.sh ← Relay umbrelOS notifications to Telegram
│   ├── umbrel_update_check.sh  ← Update alerts + post-OTA self-check
│   ├── storage_usage.sh        ← Per-app storage usage
│   ├── boot-marker.sh          ← Arms the clean-shutdown marker and judges the last power-off
│   ├── system_control.sh       ← Privileged reboot/shutdown/restart wrapper (sudo)
│   └── mount-backup.sh         ← Mount backup drive (udev + boot + safety net)
│
├── .state/                     ← Alert latches, seen-sets, dmesg watermark, imported history (gitignored, survives reboot)
│
├── services/
│   ├── umbrel-guardian-bot.service              ← Always-running bot
│   ├── umbrel-guardian-health.service           ← Health check (oneshot)
│   ├── umbrel-guardian-health.timer             ← Health check schedule
│   ├── umbrel-guardian-daily.service            ← Daily summary (oneshot)
│   ├── umbrel-guardian-daily.timer              ← Daily summary at 09:00
│   ├── umbrel-guardian-backup.service           ← Backup (oneshot, runs as root)
│   ├── umbrel-guardian-backup.timer             ← Backup schedule
│   ├── umbrel-guardian-backup-trigger.path      ← Watches for manual /backup trigger
│   ├── umbrel-guardian-mount-backup.service     ← Boot-time mount fallback
│   └── 99-umbrel-backup.rules                   ← udev rule for hot-plug auto-mount
│
└── custom-hooks/
    └── pre-start                                ← Deployed to /home/umbrel/umbrel/custom-hooks/
                                                  ←   for OTA-resilient service recovery
```

---

## ⚙️ Configuration

**You don't normally edit `config.env` by hand — `install.sh` writes it during
setup.** Setup asks for everything the bot needs: the Umbrel directory, your bot
token and chat ID, an optional safe-mode PIN, the backup drive, scope and time,
auto-mount, and how often health checks run.

To change one of those afterwards, edit
`/home/umbrel/umbrel/umbrel-guardian/config.env` and reload with no downtime:

```bash
kill -HUP $(systemctl show -p MainPID umbrel-guardian-bot | cut -d= -f2)
```

`config.env.example` is the full reference, with a comment on every key. These
are the ones setup never asks about, because their defaults are fine until they
aren't:

| Key | Default | What it does |
|---|---|---|
| `CHAT_IDS` | — | Comma-separated admins; overrides `CHAT_ID` for notifications |
| `ALLOWED_USERS` | `CHAT_IDS`/`CHAT_ID` | Who may issue commands, if that should be a narrower set than who gets alerts |
| `DISK_THRESHOLD` | `90` | Alert above this disk percentage |
| `JOURNAL_MAX_SIZE` | `200M` | Cap on the systemd journal, re-applied every boot |
| `BACKUP_EXCLUDE_CHURN` | `y` | Skip caches umbrelOS regenerates (app stores, thumbnails, file index, smart-search models and index) |
| `BACKUP_ESSENTIAL_INCLUDE_HOME` | `n` | Include `home/` — your Files and Photos — in essential snapshots |
| `BACKUP_SKIP_SPACE_CHECK` | `n` | Run a full clone even when the drive looks too small |
| `ALERT_REPEAT_HOURS` | `24` | How long an unchanged problem stays quiet before one reminder; `0` never repeats |

`INSTALL_DIR` is written by `install.sh` and is not meant to be edited by hand.
`HEALTH_INTERVAL` and `BACKUP_TIME` are written by `install.sh` too, but both are
yours to change afterwards — from Telegram with `/interval` and `/backup_time`,
or by editing them here and running `sudo bash reinstall-services.sh`.
`ALERT_REPEAT_HOURS` needs neither: `health_check.sh` reads `config.env` on every
run, so `/alerts` takes effect at the next tick.

### When you hear about a problem

Guardian hashes the set of things currently wrong and compares it with the last
run, so the schedule below is about *detection*, not about how often your phone
buzzes:

- **The moment it appears, changes, or gets worse.** Counts are bucketed in
  orders of magnitude (`1+`, `10+`, `100+`), so a drive whose error count ticks
  from 41 to 42 is the same finding, while `10+` becoming `100+` is a new one
  and interrupts you again.
- **Then once every `ALERT_REPEAT_HOURS`** for as long as it stays exactly the
  same. Pure change-detection would mean a real failure is announced once and
  never mentioned again; repeating every check means you stop reading the
  alerts. A daily reminder is the compromise, and `/alerts 0` turns it off.
- **`/health` any time**, which always reports the current state and never
  disturbs the reminder clock.

Nothing is sent when everything is fine — an all-clear only appears in reply to
`/health` and in the 09:00 daily summary.

### Changing a schedule never runs the job

`/interval` and `/backup_time` reschedule and nothing else. That is worth
stating because systemd's default is the opposite: every Guardian timer sets
`Persistent=true`, so on start it compares its stamp file against the last
occurrence of the calendar expression and fires immediately if a run looks
missed. Move a 02:00 backup to 05:00 at 08:14 and the 05:00 slot is suddenly in
the past and unaccounted for — so the timer "catches up" with a full clone
nobody asked for. Guardian writes the stamp forward when it reschedules a timer,
so the new schedule starts from now.

Catch-up still works everywhere it should: a timer whose schedule did not change
is never touched, so a node that was powered off through its backup window still
runs the missed backup at the next boot.

Times are 24-hour `HH:MM` and follow the **system clock**, not UTC —
`OnCalendar` carries no timezone suffix, so systemd reads it in whatever
`timedatectl` reports. umbrelOS ships as UTC; if yours has been changed, the
schedule follows the change.

### Who can actually use the bot

**The allowlist is the access control, and it lives here — not in Telegram.**
Anyone who knows your bot's username can send it a message; what stops them is
that the bot ignores any chat ID not in `ALLOWED_USERS` (falling back to
`CHAT_IDS`/`CHAT_ID`), and ignores group and channel messages outright. Keep that
list accurate and it is the only thing that has to hold.

Telegram's own controls live in BotFather's Mini App, which is a good deal
easier than remembering its slash commands: open
[@BotFather](https://t.me/BotFather), tap its **profile**, then **Open App**.
That is a GUI for the same settings the chat commands expose — the command menu
below, who may add the bot to groups, and the rest — for your bot, without
typing `/setcommands` or `/mybots`.

Worth knowing where the line falls: those settings govern how your bot behaves
on Telegram's side, but none of them decide who may send it commands. That is
the allowlist above, enforced by Guardian itself.

For the tappable command menu, see
[Command list for BotFather](#command-list-for-botfather).

---

## 💾 Backup

### Scopes

| Scope | What's backed up | Size |
|---|---|---|
| `essential` | `app-data/`, `db/`, `secrets/`, `umbrel.yaml`, `members/` | A few GB — fast |
| `full` | Entire `UMBREL_DIR` via `rsync --delete` | 500 GB+ if Bitcoin installed — slow |

`umbrel.yaml` is umbreld's store: the installed-app list, your account and its password hash, member accounts, and your wifi/hostname/static-IP settings. An essential snapshot without it restores app data that nothing knows how to launch, on a node with no user account — so it is always included.

`home/` (your Files and Photos) is **not** in essential scope by default. It can be tens of GB, and essential keeps `BACKUP_KEEP` dated copies. Set `BACKUP_ESSENTIAL_INCLUDE_HOME=y` to include it. The full clone always covers it.

**What the full clone leaves out.** umbrelOS mounts external USB drives at `external/<Label>`, network shares at `network/`, and its own backup repo at `backups/` — all *inside* the directory being backed up. Those three are always excluded: without that, a backup drive that umbrelOS auto-mounted would be copied into itself until the drive filled. Regenerable caches (`app-stores/`, `thumbnails/`, `file-index/`, `kopia/`, `lan-ingress/`, and umbrelOS 2.1's smart-search `models/` and `embeddings/`, which can run to gigabytes on a Pi 5) are also skipped, mirroring what umbrelOS omits from its own backups; set `BACKUP_EXCLUDE_CHURN=n` for a byte-for-byte clone.

> **Upgrading an existing full clone:** the first run after adding these excludes uses `rsync --delete-excluded`, which removes previously-mirrored copies of the now-excluded paths from the backup drive. It never touches your source data.

### Rotation

- **Essential** backups are date-stamped (`umbrel-backup-2026-03-07_0200/`). Old ones are pruned to keep the last `BACKUP_KEEP` copies.
- **Full** clone is a rolling mirror — always one copy, always current. It is updated in place, so the drive only needs to hold one copy and each run transfers just what changed since the last one.

While a full-clone run is in progress a marker file `umbrel-full-clone.incomplete` sits next to the mirror, and is removed when the run completes. If you ever find it there, the mirror is mid-update or the last run failed partway — don't restore from it until a run finishes. The partial mirror is deliberately kept so the next run resumes from it rather than starting over.

### Manual Trigger

The `/backup` bot command touches a trigger file. A systemd `.path` unit watches for it and starts `umbrel-guardian-backup.service` as root. No `sudo` or elevated bot permissions required.

### Safety Features

- 🔒 **flock** prevents concurrent backup runs
- ⚡ **ionice/nice** keeps the Pi responsive during rsync
- 🧪 **Atomic snapshots (essential)** — rsync writes to `.tmp`, renamed on success only
- 🏷 **Completion marker (full)** — an `.incomplete` file flags a mirror that is mid-update
- 🚧 **Mount excludes** — `external/`, `network/` and `backups/` are never copied, so an auto-mounted drive can't be backed up into itself
- 🗄 **Consistent database snapshot** — `umbrel.db` is captured through SQLite's online
  backup API rather than copied live, using python3's built-in `sqlite3` module (the
  `sqlite3` CLI is used instead when present, but umbrelOS does not ship it and
  Guardian does not install it). Verified with `PRAGMA quick_check` before it replaces
  the previous copy. umbrelOS 2.0+, which is where `umbrel.db` exists
- 📏 **Pre-flight capacity check** — a drive too small for a full clone fails in seconds, not hours in
- 📡 **Telegram notifications** on success and failure (naming the first real rsync error, not just the tail)
- 🔌 **mountpoint check** — refuses to run if backup drive isn't mounted
- 🚫 **recursion guard** — refuses to run if `BACKUP_PATH` is inside `UMBREL_DIR`
- 🔧 **mount safety net** — `backup.sh` calls the mount script before starting, ensuring the drive is mounted even if udev missed it

---

## 🔁 Restore

If your main Umbrel data drive fails, follow these steps to restore from backup.

### Step 1 — Boot fresh Umbrel on new hardware

Flash Umbrel OS to a new SD card, connect a new data drive, let it fully boot and initialize. **Don't configure or install any apps yet** — you just need the base filesystem created.

### Step 2 — Stop Umbrel and mount the backup drive

```bash
sudo systemctl stop umbreld

sudo mkdir -p /mnt/restore
sudo mount /dev/sdb1 /mnt/restore      # adjust device — use lsblk to find it
ls /mnt/restore/                        # confirm backup contents are visible
```

### Step 3 — Restore data

**Full clone:**
```bash
# Confirm the mirror is complete — this must print nothing:
ls /mnt/restore/umbrel-full-clone.incomplete 2>/dev/null

sudo rsync -a --delete /mnt/restore/umbrel-full-clone/ /home/umbrel/umbrel/
sudo chown -R umbrel:umbrel /home/umbrel/umbrel/
```

If `umbrel-full-clone.incomplete` exists, the last backup run did not finish and the mirror is in an inconsistent state. Re-run the backup to completion before restoring from it.

**Essential (use the most recent snapshot):**
```bash
# List available snapshots — pick the most recent dated folder:
ls -lt /mnt/restore/ | head

SNAP="/mnt/restore/umbrel-backup-2026-03-09_0200"   # replace with your latest dated folder
sudo rsync -a "$SNAP/app-data/" /home/umbrel/umbrel/app-data/
sudo rsync -a "$SNAP/db/"       /home/umbrel/umbrel/db/
sudo rsync -a "$SNAP/secrets/"  /home/umbrel/umbrel/secrets/
sudo chown -R umbrel:umbrel /home/umbrel/umbrel/
```

### Step 4 — Shut down, unplug backup drive, power on

```bash
sudo shutdown -h now
```

After shutdown, **unplug the backup drive**, then power on. Umbrel (Rugpi) cannot boot with two external drives attached. Umbrel will come back up with all apps, data, and your original password restored.

---

### What each directory contains

| Directory | Contents |
|---|---|
| `secrets/` | Cryptographic keys — **required** to log in after restore |
| `db/` | App registry and Umbrel settings |
| `app-data/` | All app data (Nextcloud files, Bitcoin wallet, app configs, etc.) |

> ⚠️ **`secrets/` is critical.** Without it you cannot log into the restored Umbrel even if you remember your password. Both backup scopes include it.

### Notes

- **Bitcoin blockchain** — included in both `essential` (`app-data/bitcoin/`) and `full` scope. No re-sync needed.
- **Lightning channels** — included in `app-data/lightning/`. Channel state is restored as of the last backup.
- **Same Pi, new data drive** — works identically to the steps above.
- **Different Pi hardware** — also works. Umbrel is not tied to hardware IDs. Reconfigure Wi-Fi if needed.

---

## 🔐 Security

### Bot Hardening

The bot service (`umbrel-guardian-bot.service`) runs with a minimal privilege set:

```ini
PrivateTmp=yes
ProtectSystem=strict
ReadWritePaths=/home/umbrel/umbrel/umbrel-guardian
CPUQuota=100%
CPUWeight=20
MemoryHigh=96M
MemoryMax=192M
OOMPolicy=continue
```

See [umbrelOS 2.0 timing and resource limits](#umbrelos-20-timing-and-resource-limits)
for why those numbers are what they are.

> `NoNewPrivileges=yes` is intentionally **not** set because the bot needs `sudo` to invoke `system_control.sh` for the four system commands, `disk_health.sh` / `verify_backup.sh` for diagnostics that need root, and — through `systemd-run` — `restore_file.sh` to put a damaged file back and `apply-timers.sh` to change a schedule. The privilege boundary is instead enforced by `/etc/sudoers.d/umbrel-guardian-system`, which grants NOPASSWD access to an explicit list of nineteen exact command lines and nothing else.

### Input Validation

- App IDs are validated against `^[a-zA-Z0-9_-]{1,64}$` before being passed to any script
- Log lines are truncated to 500 characters to prevent Telegram flooding
- Only private chats are accepted — group/channel messages are ignored

### Rate Limiting

Commands have a 5-second cooldown per user. Informational commands (`/help`, `/start`) are exempt.

### Safe Mode

```
/lock        — Disables all commands except /status, /apps, /health, /uptime, /help
/unlock PIN  — Restores full access
```

Set `LOCK_PIN` in `config.env` during install (or manually) to enable. If no PIN is configured, `/lock` is blocked.

### Authorized Users

Only chat IDs listed in `ALLOWED_USERS` (or `CHAT_ID`/`CHAT_IDS`) can issue commands. All others are silently ignored and logged.

---

## 🔌 Dual-Drive Boot Workaround

Umbrel OS only supports **one external drive at boot**. If a second drive is plugged in, `umbrel-external-storage` exits with an error and Umbrel fails to mount the data drive.

**Umbrel Guardian's solution:** A **udev rule** detects the backup drive by filesystem label and auto-mounts it — both at boot (via systemd service) and when **hot-plugged** (via udev). Both drives stay plugged in safely during normal operation.

> ⚠️ **Before shutting down:** Unplug the backup drive first. Umbrel (Rugpi) cannot determine which drive is the data drive when two drives are connected at boot. The correct workflow is: **shut down** (not reboot) → unplug backup drive → boot → plug backup drive back in (auto-mounted by udev).

**Implementation note:** Modern `systemd-udevd` runs `RUN` handlers in a sandboxed mount namespace, so calling `mount` directly from a udev rule fails silently. The udev rule uses `systemd-run --no-block` to spawn the mount script as a transient systemd unit **outside** the sandbox, where mount works normally.

```bash
# Label your backup drive (one-time, no formatting needed):
sudo e2label /dev/sdXN umbrel-backup
```

### Manual Mount Fallback

If auto-mount fails (udev rule missing after OTA, or other edge case), mount the backup drive manually:

```bash
sudo mkdir -p /mnt/umbrel-backup           # or your configured BACKUP_PATH
sudo mount /dev/sdb1 /mnt/umbrel-backup    # adjust device — use lsblk to find it
sudo chown umbrel:umbrel /mnt/umbrel-backup
```

Or run the mount script directly:

```bash
sudo /usr/local/bin/mount-umbrel-backup.sh
```

To re-deploy the udev rule after an OTA update:

```bash
sudo bash /home/umbrel/umbrel/umbrel-guardian/reinstall-services.sh
```

---

## 🔄 Surviving Reboots & OTA Updates

**Short version:** Guardian re-installs itself automatically on every boot. You can reboot the Pi or take an Umbrel OS update and the bot, timers, backup machinery, and system-command sudoers all come back on their own within ~30–60 seconds — no manual `reinstall-services.sh` needed.

### Why this needs special handling

Modern Umbrel (1.7.x) on a Raspberry Pi runs on a [rugpi](https://oss.silitics.com/rugpi/) A/B layout where the root filesystem is an **overlay**: a read-only base image plus a writable layer that is **reset to the base image on every boot**. That means anything Guardian writes outside `/home` — its systemd units in `/etc/systemd/system/`, the udev rule in `/etc/udev/rules.d/`, the mount script in `/usr/local/bin/`, the sudoers file in `/etc/sudoers.d/`, the `umbrel` user's `docker` group membership in `/etc/group`, sysctl tweaks in `/etc/sysctl.d/` — is gone after a plain reboot, not just after an OTA. (`/opt` resets too, so Guardian can't permanently patch anything Umbrel ships there either.)

### What persists

Only two places survive:

- `/home` — on the SD card partition (`mmcblk0p7` in umbrelOS's rugpi layout, on both the Pi 4 and Pi 5 tested here).
- `/home/umbrel/umbrel/` — on the external data drive (the SSD), bind-mounted on top of `/home/umbrel/umbrel/` by `umbrel-external-storage.service` at boot. This is the **SD-card-for-boot + SSD-for-data** layout that Umbrel uses on Pi.

Guardian's entire install directory — scripts, services, the `.venv/` with `requests` pre-installed, and the recovery hook — lives at `/home/umbrel/umbrel/umbrel-guardian/`, on the SSD. So it survives. The job at boot is just to re-stamp the `/etc` and `/usr` bits from there.

### The recovery chain

1. **Umbrel's pre-start hook fires.** `umbrel-custom-pre-start.service` runs `/opt/umbrel-custom-hooks/run-pre-start` early in boot (after local filesystems + network, before `umbreld`), with a 5-minute budget. That wrapper looks for `/home/umbrel/umbrel/custom-hooks/pre-start` and runs it if present.
2. **Guardian's hook runs.** It polls until the SSD is mounted (detected by `config.env` appearing under the install dir), then — if Guardian's systemd units are missing — runs `reinstall-services.sh`.
3. **`reinstall-services.sh` re-stamps everything an overlay reset wiped:**
   - all `umbrel-guardian-*` systemd units in `/etc/systemd/system/` (with the configured timer schedules patched in)
   - the udev rule `/etc/udev/rules.d/99-umbrel-backup.rules` and the mount script `/usr/local/bin/mount-umbrel-backup.sh` (only when auto-mount is enabled)
   - `umbrel`'s membership in the `docker` group (so the bot can run `docker ps` / `docker compose logs`)
   - executable bits on all Guardian scripts (defence against mode-stripping copies)
   - inotify watch limits via `/etc/sysctl.d/40-inotify-umbrel.conf` (1.7.x exhausts the stock limits, which makes `.path` units fail with "inotify watch limit reached")
   - the `/etc/sudoers.d/umbrel-guardian-system` file that lets `/system_reboot`, `/system_shutdown`, `/restart_docker`, `/restart_umbrel` work
   - both copies of the pre-start hook (see next section)
4. **The bot starts** from `.venv/bin/python3` — instantly, because the venv lived on the SSD and survived. No `apt`, no `pip` on a normal boot. Only if the venv is missing (first install) or invalidated by a Python ABI bump on some future OTA does `reinstall-services.sh` rebuild it (`python3 -m venv && pip install -r requirements.txt`).
5. **The bot waits for Telegram to be reachable** before sending its "🛡 Umbrel Guardian is online" message — boot-time DNS often isn't ready in the first 10–20 seconds, so the bot retries the connectivity probe with backoff and announces only once it's actually online.

### The SD-card + SSD timing wrinkle (and how it's handled)

**umbrelOS 1.7.x only.** umbrelOS 2.0 fixed this upstream: the external storage
is now mounted *before* the pre-start hook runs, so on 2.x the copy on the SSD
is the one that runs and the SD-card copy is redundant. Guardian still deploys
both, for nodes on 1.7.x or rolled back to it.

There's a subtle ordering trap on the SD-card-boot + SSD-data layout. `umbrel-custom-pre-start.service` and `umbrel-external-storage.service` are **both** ordered `After=local-fs.target` and `Before=umbrel.service`, but **neither orders against the other** — so they run in parallel. In practice the pre-start hook fires *a few seconds before* the SSD finishes mounting onto `/home/umbrel/umbrel/`. At that instant, `/home/umbrel/umbrel/` is still the empty mount-point directory on the SD card — and Guardian's hook (which lives on the SSD) isn't visible yet. Umbrel's wrapper sees nothing there and exits silently.

Guardian works around this by deploying the hook to **two places**:

- `/home/umbrel/umbrel/custom-hooks/pre-start` — on the SSD (the path you'd see during normal operation, used for manual invocation and on systems with no external storage).
- The *same path on the SD-card layer underneath the overlay* — i.e. `mmcblk0p7:/state/default/persist/data/umbrel-os/home/umbrel/umbrel/custom-hooks/pre-start`, written by temporarily mounting the SD partition during `reinstall-services.sh`.

At early boot the wrapper finds the **SD-card copy** (because the SSD hasn't mounted yet), runs it, and the hook patiently polls for the SSD to come up before doing its work. On a system without external storage — where `/home/umbrel/umbrel/` is just a normal directory — the device check sees one filesystem, skips the SD-card step, and the single SSD-path copy is all that's needed.

### Manual recovery

You almost never need this, but if you want to force it (testing, or after a manual mess):

```bash
sudo /opt/umbrel-custom-hooks/run-pre-start    # idempotent — no-op if units already present
# or, directly:
sudo bash /home/umbrel/umbrel/umbrel-guardian/reinstall-services.sh
```

> **Historical note:** Older Guardian releases used an `umbrel-guardian-bootstrap.service` for this. That pattern broke on Umbrel 1.7.x because the bootstrap unit *itself* lived in `/etc/systemd/system/` and got wiped with everything else on each boot. `reinstall-services.sh` removes any stale bootstrap unit it finds.

---

## 🩹 Troubleshooting

### `⚠️ partial: 1/2` for adguard-home / plex / tailscale (Umbrel 1.7.x bug)

Symptom: in `/apps`, host-network apps such as `adguard-home`, `plex`, and `tailscale` show as `⚠️ partial: 1/2`. The app's main container is running; the Tor sidecar (`<app>-tor_server-1`) is stuck in a restart loop.

Cause (Umbrel-side, not Guardian): umbreld's torrc generator points each app's `HiddenServicePort` at `app_proxy_<appname>`, but host-mode apps never spawn an `app_proxy` companion container. Tor can't resolve the target hostname and fails with `Unparseable address in hidden service port configuration`. Verify with:

```bash
sudo docker logs <app>-tor_server-1 --tail 20
sudo docker ps -a --format '{{.Names}}' | grep app_proxy    # only bridged apps appear here
```

Workarounds:

- **Wait for an Umbrel fix** — file upstream at [github.com/getumbrel/umbrel/issues](https://github.com/getumbrel/umbrel/issues). Guardian is reporting the issue correctly; the apps themselves still work on your LAN.
- **Disable Tor per affected app** via the Umbrel UI if your version supports it, or set `torEnabled: false` globally in `umbrel.yaml` to silence all sidecars (loses *all* `.onion` access).

Once Umbrel ships a fix, the sidecars come up cleanly and the `partial` warning disappears with no Guardian change needed.

---

## 🧠 Why it works this way

Four decisions that look wrong until you know what they are avoiding. Read this
when you want to understand or change how Guardian works; the commands it
mentions are collected under [Useful Commands](#-useful-commands) too.

### Why verification parses instead of comparing

A backup check that compares the mirror against the source cannot see
corruption: rsync faithfully copies a file whose contents have been destroyed,
both sides then agree, and the comparison reports success.

That is not hypothetical. On the node this was built for, a failing SD card
null-filled five `docker-compose.yml` files, rsync copied them, and
`/verify_backup` reported **"looks restorable"** while every one of those files in
the backup was unusable.

So `/verify_backup` **parses** the files umbrelOS cannot start without —
`umbrel.yaml`, every `app-data/*/settings.yml`, every
`app-data/*/docker-compose.yml` — on each side independently, and reports which
side is damaged, because the remedy differs:

| Finding | What to do |
|---|---|
| Damaged on the node, good in the backup | Restore that file from the mirror |
| Good on the node, damaged in the backup | Run a backup to replace it |
| Damaged on both sides | Rebuild it from the app store template |

Parsing rather than scanning for NUL bytes, because a file can be full of other
garbage and still fail to load. Structure as well as syntax, because
`umbrel.yaml` parsed perfectly on a node whose entire `user` block — account,
password hash, 2FA secret — had vanished. And an unreadable file is reported as a
probe failure, never as damage, so you are not sent chasing a file that is fine.

The same check runs on the health timer, so corruption reaches Telegram on its
own rather than waiting for you to ask. A check that *could not run* never
reports "clean".

### Disk health, and why it reads the ring buffer

`/disk_health` reads the **kernel ring buffer** (`dmesg`), not journald, and that
is a correctness decision rather than a performance one. journald's logs live on
the disk being monitored, so a failing disk makes the monitor slow — it would
degrade exactly when the thing it watches gets worse. On a live node with 1.8 GB
of journal on an SD card throwing I/O errors, even `journalctl -k -n 1` — just
asking where the journal ends — took over 60 s. The ring buffer is in RAM and
cannot be slowed down by a dying card.

What the buffer does not hold is history from before the current boot, so counts
accumulate in `.state/`, deduplicated by a monotonic-clock watermark so the same
buffer is never counted twice. They are reported as order-of-magnitude buckets
(1+, 10+, 100+, 1000+) that never decay: a drive that threw errors last week is
still that drive, so the alert does not clear itself when the buffer goes quiet.

**SMART on the drive the node runs from.** Since umbrelOS 2.1 a Pi 4 can boot
from a USB drive, and a Pi 5 can boot from NVMe. umbrelOS's Storage Manager
shows health only for NVMe, SATA, SAS and UFS disks and leaves USB disks out on
purpose, so on a USB-boot Pi Guardian is the only thing watching that drive.

- Disks that hold the running system or its data are marked *(system drive)*,
  because one failing takes the whole node down. On the classic SD-card layout
  that is the data SSD; the SD card itself has no SMART and is covered by the
  kernel I/O error and eMMC checks.
- Disks on the USB bus are retried through the SAT translation layer when a
  plain query gets nothing, which most USB-to-SATA adapters need. If the
  adapter still passes no SMART through, `/disk_health` says so for the system
  drive instead of treating it like a sleeping backup disk. That is never an
  alert, since it isn't a failing drive.
- NVMe drives are judged by their critical-warning bits, media and data
  integrity errors, and the percentage of rated write endurance used (flagged at
  70% and 90%). The "too hot right now" bit is shown but not latched, the same
  choice umbrelOS makes, because it clears once the drive cools.

`smartctl` is part of umbrelOS 2.x. On older versions, install `smartmontools`.

**Pre-install history.** On its first run Guardian makes one short (20 s) attempt
to read older errors out of journald, records the outcome, and never retries
automatically. To pay the full cost deliberately:

```bash
sudo /home/umbrel/umbrel/umbrel-guardian/scripts/disk_health.sh --import-history
```

This is idempotent: the import is kept in its own file and each one replaces the
last, so running it twice does not double the total.

> A journal too slow to answer in 20 s is itself a symptom worth noticing.
> `sudo journalctl --vacuum-size=200M` is usually the fix — but **import first,
> then vacuum**, because vacuuming deletes the archived history the import reads.

**After replacing a drive:**

```bash
sudo /home/umbrel/umbrel/umbrel-guardian/scripts/disk_health.sh --reset
```

SSH-only by design: a state-destroying action does not belong on a chat
interface, and swapping a card already requires physical access. It clears the
latch and pins the watermark to that moment, so the replacement starts from zero
instead of inheriting its predecessor's errors out of the buffer. It reads only
the ring buffer, so it works on a node whose journal is unusable.

### umbrelOS 2.0 timing and resource limits

One `system.version.query` on a Raspberry Pi 4 running umbrelOS 2.0.0:

| condition | time |
|---|---|
| unconstrained | **19.2 s** |
| inside `CPUQuota=20%` | **110 s** |

The same call on 1.7.4 took **1.8 s**. 2.0's CLI opens a WebSocket and mints a
ticket via `user.createWebSocketTicket` before every query, so anything that
touches umbreld now costs roughly ten times what it did. If `/apps` or `/status`
feels slow, that is where the time goes. Every timeout comes from one value,
`GUARDIAN_UMBRELD_TIMEOUT` in `scripts/lib-umbreld.sh`.

**The fast path.** All the CLI really needs is the system token at
`secrets/auth/system-token`, sent to `http://localhost/trpc` as a Bearer header,
which umbreld accepts on plain HTTP. So on 2.x the gateway makes that request
with `curl` and only uses `umbreld client` when it has to: no token (1.7.x), no
`curl`, no connection, or the token refused. That skips starting Node and the
WebSocket handshake. It should bring a query close to the 1.7.4 figure, but
that hasn't been measured on a Pi yet; to check, time
`sudo /usr/local/lib/umbrel-guardian/umbreld-query.sh system.version.query`.
The token is read by the same root process the CLI was, and reaches `curl`
through a file descriptor rather than its command line. A restart is never
retried through the CLI once it may have reached umbreld, so an app is not
restarted twice.

The limits in `services/umbrel-guardian-bot.service` are sized for the weakest
hardware this runs on — that Pi 4, with Bitcoin, Electrs and Monero already
holding about 2.5 GB of its 4 GB before Guardian starts:

| directive | value | what it does |
|---|---|---|
| `CPUQuota` | `100%` | Ceiling. On four cores, one core — a quarter of the machine, not "unlimited". |
| `CPUWeight` | `20` | Share, and only when the cores are contended. Default is 100, so the bot yields under load. |
| `MemoryHigh` | `96M` | Throttle and reclaim. The everyday ceiling. |
| `MemoryMax` | `192M` | Hard kill. The emergency ceiling — 4.7% of that node's RAM. |
| `OOMPolicy` | `continue` | An OOM-killed child does not take the whole bot down. |

A quota and a weight do different jobs and the bot needs both. A quota applies
whether or not anything else wants the CPU, so `CPUQuota=20%` throttled the bot
on a completely idle machine — that is the 110 s above, and it made every
umbreld-backed Telegram command time out while the same command worked fine from
a shell. A weight costs nothing when nothing else is asking and yields when
something is. The quota remains only to bound a runaway bot.

Memory is two tiers for the same reason: `MemoryMax` alone answers a transient
spike with `SIGKILL`, and this cgroup holds the Python bot plus the Node process
`umbreld client` spawns beneath it. Under a single 128 M limit the live bot
reported `memory.events` `max=605` — 605 times it reached the ceiling and the
kernel reclaimed to stay under it. `MemoryHigh` reclaims first and kills only for
a genuine leak.

To check your own node rather than trusting these numbers:

```bash
systemctl show umbrel-guardian-bot -p MemoryPeak -p MemoryCurrent
cat /sys/fs/cgroup/system.slice/umbrel-guardian-bot.service/memory.events
```

In `memory.events`, `high` counts throttles, `max` counts hits on the hard limit,
and `oom_kill` above zero means something was actually killed. All three at `0`
means nothing needs tuning.

### umbrelOS 2.0 and the root-only CLI

umbrelOS 2.0 made `umbreld client` root-only. From its own
`modules/cli-client.ts`:

> This credential deliberately lives below a 0700 auth directory as a 0600
> file. The production CLI is therefore root-only; loosening the file mode
> would turn local shell access into full umbreld API access.

Every Guardian script that asks umbreld anything runs as the `umbrel` user, so
without a change all of these break on 2.0: `/apps`, `/status`, `/health`,
`/restart`, `/notifications` and `/updates`.

The lazy fix is a sudoers grant per script, which hands `umbrel` precisely the
"full umbreld API access" that comment guards against, through the side door. So
the grant is for a **gateway** instead:

```
scripts/umbreld-query.sh  →  /usr/local/lib/umbrel-guardian/umbreld-query.sh
```

It allows a short list of procedures and nothing else — read-only queries that
take no arguments (the update checks under both their umbrelOS 2.1 names, `update.*`,
and the older `system.*` names that 2.0 and 1.7.x have), plus `apps.restart.mutate` with an app id it validates against
umbrelOS's own format. The result is **tighter than 1.7.4**, where `umbrel`
could already run `umbreld client <anything>` unaided. `notifications.clear.mutate`
is deliberately unreachable: clearing removes a notice from the dashboard for
everyone, and Guardian is read-only about notifications by design.

It is deployed **outside** `$INSTALL_DIR`, as `root:root` mode 0755, because a
sudo-granted script its own caller can rewrite is not a privilege boundary — and
everything under `/home/umbrel` is writable by `umbrel`. It has no config,
libraries or state beside it either.

> **Still outstanding:** the *other* sudo-granted scripts (`system_control.sh`,
> `disk_health.sh`, `verify_backup.sh`, `restore_file.sh`) do still live in an
> `umbrel`-writable directory. That is a pre-existing weakness, not one 2.0
> introduced, and moving them needs the installer to separate code from config
> and state. It is the next piece of work, not a solved problem.

### Why two commands go through `systemd-run`

`umbrel-guardian-bot.service` sets `ProtectSystem=strict`, which mounts the
entire filesystem hierarchy read-only except for `ReadWritePaths`. That is a
**mount namespace**, and `sudo` does not leave one: it raises the uid, and a root
child of the bot still gets `EROFS` writing `/etc/systemd/system` or the umbrel
data directory.

This was not theoretical. `/restore all` from Telegram used to stop umbreld, fail
every single copy, report `could not write (permission denied?)`, and start
umbreld again — on a node whose permissions were perfect. It now reports the
error the kernel actually gave, and refuses to stop umbreld at all until it has
proved something is writable.

So the two commands that must write outside the Guardian directory ask PID 1 to
run them instead:

```
sudo -n systemd-run --quiet --pipe --wait --collect --unit=… <fixed command>
```

PID 1 is outside the sandbox, so the transient unit sees the real filesystem.
`--pipe` hands it the bot's stdio, so the command stays synchronous and the bot
reports a real result rather than "requested". Both grants are complete literal
command lines with no wildcard, so nothing typed into a chat window reaches
either one:

| Command | What it is for |
|---|---|
| `scripts/restore_file.sh --all` | Writes restored configs into the umbrel data directory |
| `apply-timers.sh` | Rewrites `OnCalendar=` in Guardian's timer units |

`apply-timers.sh` lives in `/usr/local/lib/umbrel-guardian/` beside the umbreld
gateway, for the same reason, and takes **no arguments at all** — it reads
`HEALTH_INTERVAL` and `BACKUP_TIME` from `config.env` itself, so the sudoers
grant carries no user input. `config.env` is `umbrel`-writable, so the script
parses it rather than sourcing it (sourcing a caller-writable file as root is
arbitrary code execution as root), validates the interval against a fixed list of
five and the time against `HH:MM`, and rewrites one directive of an
already-deployed unit rather than redeploying it from a template under
`/home/umbrel`.

## 🛠 Useful Commands

```bash
# 📊 Check bot status
systemctl status umbrel-guardian-bot

# 📜 View bot and backup logs together
journalctl -u umbrel-guardian-bot -u umbrel-guardian-backup -f

# 🩺 Manual health check
/home/umbrel/umbrel/umbrel-guardian/scripts/health_check.sh --force

# 💾 Manual backup (runs as root via systemd)
sudo bash /home/umbrel/umbrel/umbrel-guardian/scripts/backup.sh

# 🔌 Mount backup drive manually (if auto-mount missed it)
sudo /usr/local/bin/mount-umbrel-backup.sh

# ⏱ Check timer schedules
systemctl list-timers 'umbrel-guardian-*'

# 🩺 Pull pre-install disk errors out of journald (slow, idempotent, one-off)
#    Do this BEFORE any journalctl --vacuum, which deletes what it would read.
sudo /home/umbrel/umbrel/umbrel-guardian/scripts/disk_health.sh --import-history

# 🔄 After replacing a card or drive — clears the latch and restarts counting
sudo /home/umbrel/umbrel/umbrel-guardian/scripts/disk_health.sh --reset

# 🧠 Is the bot hitting its memory limits? All zeros means nothing needs tuning
cat /sys/fs/cgroup/system.slice/umbrel-guardian-bot.service/memory.events

# 🔁 Re-install services after OTA update
sudo bash /home/umbrel/umbrel/umbrel-guardian/reinstall-services.sh

# 🗑 Uninstall
sudo bash /home/umbrel/umbrel/umbrel-guardian/uninstall.sh
```

---

## 🔄 Update

```bash
cd ~/umbrel/umbrel-guardian && \
git pull && \
sudo bash reinstall-services.sh
```

This pulls the latest code and re-deploys the systemd units. Your `config.env` is
not tracked by git and won't be overwritten. See [CHANGELOG.md](CHANGELOG.md) for
what each update changes.

Two details are deliberate: `git pull` rather than `sudo git pull`, because the
checkout belongs to `umbrel` and pulling as root leaves root-owned objects in
`.git/`; and `&&` between the steps, so a failed pull does not go on to reinstall
the code you already had.

**If `git pull` aborts with "Your local changes … would be overwritten"**, see
what actually differs before discarding anything:

```bash
git diff <the file it named>
```

A diff showing only `old mode 100644 / new mode 100755` is a permission bit, and
`git checkout -- <file>` is safe. Real content changes mean you edited that file:
`git stash` keeps the edits, `git checkout --` throws them away.

---

## 🗑 Uninstall

```bash
sudo bash /home/umbrel/umbrel/umbrel-guardian/uninstall.sh
```

Stops all services, removes systemd units and the install directory. Backup data on the external drive is **not** deleted.
