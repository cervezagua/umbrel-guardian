#!/usr/bin/env bash
# Umbrel Guardian — Interactive Installer
# Supports Umbrel OS. Run as the umbrel user (or with sudo).
set -euo pipefail

INSTALL_DIR="/home/umbrel/umbrel/umbrel-guardian"
SYSTEMD_DIR="/etc/systemd/system"
SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ── Helpers ──────────────────────────────────────────────────────────────────

print_header() {
    echo
    echo "╔══════════════════════════════════════╗"
    echo "║        🛡  Umbrel Guardian            ║"
    echo "║           Installer v1.0             ║"
    echo "╚══════════════════════════════════════╝"
    echo
}

step() {
    echo
    echo "── STEP $1: $2 ──────────────────────────"
}

ok()   { echo "  ✅ $*"; }
warn() { echo "  ⚠️  $*"; }
err()  { echo "  ❌ $*" >&2; exit 1; }

# Non-system partitions that could serve as backup targets.
# Excludes: SD card (mmcblk*), zram, loop, the boot/rugpi partitions, the
# Umbrel data partition, and EVERY partition on a disk the system runs from.
# $NF=="part" guards against lsblk column-collapse when columns like
# MOUNTPOINT are empty.
#
# The last one matters since umbrelOS 2.1 boots a Pi 4 from USB (a Pi 5 can
# already boot from NVMe). Then the system disk is an sd*/nvme* disk, not
# mmcblk, and its A/B layout keeps the inactive system slot UNMOUNTED — so
# the mountpoint filters below do not see it, and it would be offered as an
# empty "backup drive". The next OS update writes over that slot, backups and
# all.
system_disks() {
    # Disks holding anything the running system has mounted from its own
    # layout. Matched by mountpoint, not by device name, because the root
    # filesystem itself is an overlay with no block device behind it. Exact
    # paths, not prefixes, except under /boot and rugpi/rugix's own trees: the
    # backup drive is mounted at /mnt/root/mnt/<label>, and umbrelOS mounts
    # other USB drives under /home/umbrel/umbrel/external/ — neither is the
    # system disk.
    lsblk -lnpo NAME,PKNAME,MOUNTPOINT 2>/dev/null | awk '
        $3 == "/" || $3 ~ /^\/(home|home\/umbrel\/umbrel|mnt\/data|mnt\/root|mnt\/root\/mnt\/data|var\/lib\/docker)$/ ||
        $3 ~ /^\/(boot|run\/rugpi|run\/rugix)(\/|$)/ {
            print ($2 != "" ? $2 : $1)
        }' | sort -u
}

scan_backup_drives() {
    local disks
    disks=$(system_disks)
    lsblk -lnpo NAME,SIZE,LABEL,MOUNTPOINT,TYPE,PKNAME 2>/dev/null \
        | awk -v sys="$disks" '
            BEGIN { n = split(sys, d, "\n"); for (i = 1; i <= n; i++) if (d[i] != "") skip[d[i]] = 1 }
            # PKNAME is the last column when present; TYPE is then second-last.
            ($NF == "part" || $(NF-1) == "part") {
                parent = ($NF == "part") ? "" : $NF
                if (parent != "" && (parent in skip)) next
                if ($NF != "part") $NF = ""
                sub(/[ \t]+$/, "")
                print
            }' \
        | grep -v 'mmcblk\|loop\|zram' \
        | grep -v '/mnt/root/mnt/data\|/mnt/data' \
        | grep -v '/run/rugpi\|/boot'
}

# ── Main ─────────────────────────────────────────────────────────────────────

print_header

# ─ Guard against clobbering an existing config ───────────────────────────────
# install.sh always writes a fresh config.env. If one already exists, re-running
# this script overwrites it (bot token, backup settings, everything). For routine
# updates the user should use reinstall-services.sh, which preserves config.env.
if [ -f "$INSTALL_DIR/config.env" ]; then
    echo "  ⚠️  An existing configuration was found:"
    echo "       $INSTALL_DIR/config.env"
    echo
    echo "  Re-running install.sh starts a FRESH setup and OVERWRITES it — you'll"
    echo "  re-enter the bot token, re-select the backup drive, and so on."
    echo
    echo "  To just update Guardian to the latest code (keeping your config), cancel"
    echo "  this and run instead:"
    echo "       sudo bash $INSTALL_DIR/reinstall-services.sh"
    echo
    read -rp "  Continue with a fresh install and overwrite config.env? [y/N]: " _OVERWRITE
    case "${_OVERWRITE,,}" in
        y|yes) echo ;;
        *)     echo "  Aborted. Use reinstall-services.sh to update without losing your config."; exit 0 ;;
    esac
fi

# ─ Detect Umbrel ─────────────────────────────────────────────────────────────
step 1 "Detect Umbrel"

if [ -d "/home/umbrel/umbrel" ]; then
    UMBREL_DIR="/home/umbrel/umbrel"
    ok "Umbrel detected at $UMBREL_DIR"
else
    warn "Could not auto-detect Umbrel installation."
    read -rp "  Enter your Umbrel directory [/home/umbrel/umbrel]: " INPUT
    UMBREL_DIR="${INPUT:-/home/umbrel/umbrel}"
    [ -d "$UMBREL_DIR" ] || err "Directory not found: $UMBREL_DIR"
    ok "Using $UMBREL_DIR"
fi

# ─ System prerequisites ──────────────────────────────────────────────────────
step 2 "System Prerequisites"

# Ensure umbrel user can access Docker (needed for /logs command)
if getent group docker &>/dev/null; then
    if ! id -nG umbrel 2>/dev/null | grep -qw docker; then
        usermod -aG docker umbrel
        ok "Added umbrel to docker group (active after service restart)"
    else
        ok "umbrel is in docker group"
    fi
else
    warn "docker group not found — /logs command may not work"
fi

# ─ Python prerequisites ──────────────────────────────────────────────────────
# The bot's Python deps will be installed into a venv at $INSTALL_DIR/.venv/
# by reinstall-services.sh (which runs near the end of this script). Here we
# only verify the host has the tools needed to *create* that venv.
step 3 "Python Prerequisites"

if ! command -v python3 &>/dev/null; then
    err "python3 is not installed. Please install it first: sudo apt install python3"
fi
ok "python3 found: $(python3 --version)"

# python3-venv is needed to create a working venv with pip. Note: `import venv`
# succeeds without it (stdlib), but the ensurepip wheels needed by `python3 -m venv`
# live in the per-version python3.X-venv package. The generic `python3-venv` is
# a metapackage that pulls in the right version. apt-get install is idempotent.
if apt-get install -y python3-venv &>/dev/null; then
    ok "python3-venv ensured (apt)"
else
    # Cache may be stale on a fresh OS install — refresh and retry
    apt-get update &>/dev/null || true
    if apt-get install -y python3-venv &>/dev/null; then
        ok "python3-venv ensured (apt, after update)"
    else
        err "Could not install python3-venv. Please run: sudo apt-get install python3-venv"
    fi
fi

# ─ Telegram setup ─────────────────────────────────────────────────────────────
step 4 "Telegram Bot Setup"

echo "  1. Talk to @BotFather on Telegram → /newbot → copy the token"
echo "  2. Talk to @userinfobot → it replies with your Chat ID"
echo
read -rp "  Bot Token: " BOT_TOKEN
[ -z "$BOT_TOKEN" ] && err "Bot token cannot be empty."

read -rp "  Chat ID: " CHAT_ID
[ -z "$CHAT_ID" ] && err "Chat ID cannot be empty."

echo
echo "  Safe mode lets you /lock the bot to disable dangerous commands."
echo "  Set a PIN to unlock. Leave blank to skip."
read -rp "  Safe mode PIN (optional): " LOCK_PIN

# ─ Backup drive ────────────────────────────────────────────────────────────────
step 5 "Backup Drive"

BACKUP_SCOPE="essential"
BACKUP_TIME="02:00"
BACKUP_PATH=""
AUTO_MOUNT="n"

mapfile -t BACKUP_CANDIDATES < <(scan_backup_drives)

# If nothing was found, don't silently sail past — give the user a chance to
# plug a drive in and re-scan, or to explicitly opt out. (Silently continuing
# was the old behaviour and it made it easy to end up with no backups at all
# without realising it.)
while [ "${#BACKUP_CANDIDATES[@]}" -eq 0 ]; do
    echo
    warn "No external backup drive detected."
    echo
    echo "  Umbrel Guardian's automated backups need a USB or SATA drive."
    echo "  Without one, the backup feature will NOT be configured."
    echo
    echo "    1) I'll plug in the backup drive now — re-scan"
    echo "    2) Continue WITHOUT backups (re-run install.sh later to add one)"
    echo
    read -rp "  Choice [1]: " _NO_DRIVE
    case "${_NO_DRIVE:-1}" in
        2)
            warn "Continuing without backups."
            echo "     Re-run install.sh once a backup drive is connected to enable them."
            break
            ;;
        *)
            echo "  Re-scanning for drives..."
            sleep 2
            mapfile -t BACKUP_CANDIDATES < <(scan_backup_drives)
            ;;
    esac
done

if [ "${#BACKUP_CANDIDATES[@]}" -gt 0 ]; then
    echo "  Detected backup-capable drives:"
    echo
    idx=1
    declare -a CANDIDATE_PATHS=()
    declare -a CANDIDATE_NAMES=()
    for line in "${BACKUP_CANDIDATES[@]}"; do
        cand_dev=$(echo "$line"  | awk '{print $1}')
        cand_size=$(echo "$line" | awk '{print $2}')
        cand_label=$(echo "$line" | awk '{print $3}')
        cand_mount=$(echo "$line" | awk 'NF==5{print $4}')
        [ "$cand_label" = "-" ] || [ -z "$cand_label" ] && cand_label="(no label)"
        display="${cand_dev}  ${cand_size}  ${cand_label}"
        [ -n "$cand_mount" ] && display="$display  mounted at $cand_mount"
        echo "    ${idx}) ${display}"
        CANDIDATE_PATHS+=("$cand_mount")
        CANDIDATE_NAMES+=("$cand_dev")
        idx=$((idx + 1))
    done
    echo "    ${idx}) Skip backups (configure later)"
    echo
    read -rp "  Select drive [${idx}]: " DRIVE_CHOICE
    DRIVE_CHOICE="${DRIVE_CHOICE:-$idx}"

    if [ "$DRIVE_CHOICE" = "$idx" ]; then
        warn "Skipping backup setup. Re-run install.sh later to enable backups."
    elif [ "$DRIVE_CHOICE" -lt "$idx" ] 2>/dev/null && [ "$DRIVE_CHOICE" -ge 1 ]; then
        sel_idx=$((DRIVE_CHOICE - 1))
        sel_mount="${CANDIDATE_PATHS[$sel_idx]}"
        sel_dev="${CANDIDATE_NAMES[$sel_idx]}"

        # If not currently mounted, check for label and set up auto-mount path
        if [ -z "$sel_mount" ]; then
            # rugpi A/B systems mount persistent data under /mnt/root
            if [ -d "/mnt/root" ]; then
                MNT_PREFIX="/mnt/root/mnt"
            else
                MNT_PREFIX="/mnt"
            fi
            sel_label=$(blkid -o value -s LABEL "$sel_dev" 2>/dev/null || true)
            if [ -n "$sel_label" ]; then
                BACKUP_PATH="${MNT_PREFIX}/${sel_label}"
            else
                BACKUP_PATH="${MNT_PREFIX}/umbrel-backup"
            fi
            warn "Drive is not currently mounted. It will be auto-mounted at $BACKUP_PATH"
        else
            BACKUP_PATH="$sel_mount"
        fi

        ok "Backup drive: $sel_dev → $BACKUP_PATH"

        echo
        echo "  Backup scope:"
        echo
        echo "    1) Essential  (default, fast)"
        echo "       app-data/, db/, secrets/"
        echo "       Restores all apps and their configs. Typically a few GBs."
        echo
        echo "    2) Full clone"
        echo "       Mirrors the entire Umbrel directory with rsync --delete."
        echo "       ⚠️  Includes Bitcoin blockchain data if installed (500 GB+)."
        echo "       Slow and storage-heavy, but a complete 1:1 copy."
        echo
        read -rp "  Choice [1]: " SCOPE_CHOICE
        case "${SCOPE_CHOICE:-1}" in
            2) BACKUP_SCOPE="full" ;;
            *) BACKUP_SCOPE="essential" ;;
        esac

        echo
        # The schedule becomes `OnCalendar=*-*-* HH:MM:00` with no timezone
        # suffix, and systemd reads that in the SYSTEM timezone. This prompt
        # used to detect the real zone, print it, and then insist the time be
        # entered in UTC — true on a stock node, silently an hour or more wrong
        # on one that has been re-zoned, with the installer having promised
        # otherwise. Name the zone the schedule will actually follow.
        LOCAL_TZ=$(timedatectl show -p Timezone --value 2>/dev/null || date +%Z)
        LOCAL_TIME=$(date +%H:%M)
        UTC_TIME=$(date -u +%H:%M)
        echo "  ⏰ Server time: $LOCAL_TIME ($LOCAL_TZ) | UTC: $UTC_TIME"
        echo "  The backup runs on the system clock — ${LOCAL_TZ}, shown above."
        echo "  (umbrelOS ships as UTC; 'timedatectl' says what yours is set to.)"
        # Validated and zero-padded here, because this is where the bad value
        # came from: it was stored verbatim, so `2:00` reached config.env and
        # every later reader had to cope with two formats.
        while :; do
            read -rp "  Daily backup time, 24h HH:MM [02:00]: " INPUT
            INPUT="${INPUT:-02:00}"
            if [[ "$INPUT" =~ ^([0-9]|[01][0-9]|2[0-3]):([0-5][0-9])$ ]]; then
                BACKUP_TIME="$(printf '%02d:%s' "$((10#${BASH_REMATCH[1]}))" "${BASH_REMATCH[2]}")"
                break
            fi
            warn "'$INPUT' is not a 24-hour time. Examples: 02:00, 5:30, 23:15"
        done
        ok "Backup scheduled at $BACKUP_TIME ($LOCAL_TZ) daily ($BACKUP_SCOPE scope)"

        # Auto-mount by label — avoids the Umbrel dual-drive boot problem
        echo
        echo "  ⚠️  Umbrel OS only supports ONE external drive at boot."
        echo "     If the backup drive is plugged in during boot, Umbrel"
        echo "     may fail to detect the data drive."
        echo
        echo "  Auto-mount uses a udev rule to detect the backup drive by label"
        echo "  and mount it automatically — both at boot and when hot-plugged."
        echo "  This keeps both drives plugged in safely during normal operation."
        echo
        DRIVE_LABEL=$(blkid -o value -s LABEL "$sel_dev" 2>/dev/null || true)
        if [ -n "$DRIVE_LABEL" ]; then
            ok "Drive label: '$DRIVE_LABEL'"
        else
            warn "Drive has no filesystem label."
            echo "     To label it: sudo e2label $sel_dev umbrel-backup"
        fi
        read -rp "  Enable auto-mount (udev + boot)? [Y/n]: " AUTO_MOUNT
        AUTO_MOUNT="${AUTO_MOUNT:-y}"
    fi
fi

# ─ Health monitoring ─────────────────────────────────────────────────────────
step 6 "Health Monitoring Interval"

echo "  1) Every 15 minutes"
echo "  2) Every 30 minutes (default)"
echo "  3) Every 1 hour"
echo "  4) Every 3 hours"
echo "  5) Every 12 hours"
read -rp "  Choice [2]: " HEALTH_CHOICE

case "${HEALTH_CHOICE:-2}" in
    1) HEALTH_INTERVAL="*:0/15"  ;;
    3) HEALTH_INTERVAL="hourly"  ;;
    4) HEALTH_INTERVAL="0/3:00"  ;;
    5) HEALTH_INTERVAL="0/12:00" ;;
    *) HEALTH_INTERVAL="*:0/30"  ;;
esac

ok "Health checks every: $HEALTH_INTERVAL"

# ─ Install files ──────────────────────────────────────────────────────────────
step 7 "Installing Files"

# Pre-flight: verify all required source directories exist before touching anything
for _dir in bot scripts services custom-hooks; do
    if [ ! -d "$SOURCE_DIR/$_dir" ]; then
        err "Repository is incomplete — missing directory: $SOURCE_DIR/$_dir
  Make sure you cloned the full repository and all directories are present."
    fi
done

mkdir -p "$INSTALL_DIR"/{bot,scripts,services,custom-hooks}

if [ "$SOURCE_DIR" != "$INSTALL_DIR" ]; then
    # Use /. (not /*) so the copy works regardless of directory contents
    # and avoids glob-expansion failures under set -e when there are no matches.
    cp -r "$SOURCE_DIR/bot/."          "$INSTALL_DIR/bot/"
    cp -r "$SOURCE_DIR/scripts/."      "$INSTALL_DIR/scripts/"
    cp -r "$SOURCE_DIR/services/."     "$INSTALL_DIR/services/"
    cp -r "$SOURCE_DIR/custom-hooks/." "$INSTALL_DIR/custom-hooks/"
    cp    "$SOURCE_DIR/reinstall-services.sh" "$INSTALL_DIR/"
    cp    "$SOURCE_DIR/uninstall.sh"          "$INSTALL_DIR/"
    cp    "$SOURCE_DIR/requirements.txt"      "$INSTALL_DIR/"
    ok "Files copied to $INSTALL_DIR"
else
    ok "Running from install directory — skipping copy"
fi

# `cp -r` (no -p) drops the executable bit, so re-add it on the scripts.
# (When SOURCE_DIR == INSTALL_DIR the git checkout already has the right modes,
#  but this is harmless and covers the copied case + clones that lost +x.)
chmod +x "$INSTALL_DIR/scripts/"*.sh
chmod +x "$INSTALL_DIR/custom-hooks/pre-start"
chmod +x "$INSTALL_DIR/reinstall-services.sh"
chmod +x "$INSTALL_DIR/uninstall.sh"
chmod +x "$INSTALL_DIR/install.sh"

# ─ Write config ──────────────────────────────────────────────────────────────
CONFIG="$INSTALL_DIR/config.env"

cat > "$CONFIG" <<EOF
# Umbrel Guardian config — generated $(date)
BOT_TOKEN=${BOT_TOKEN}
CHAT_ID=${CHAT_ID}
# CHAT_IDS=id1,id2   ← uncomment and use this for multiple admin accounts
ALLOWED_USERS=${CHAT_ID}
UMBREL_DIR=${UMBREL_DIR}
BACKUP_PATH=${BACKUP_PATH}
BACKUP_SCOPE=${BACKUP_SCOPE}
BACKUP_TIME=${BACKUP_TIME}
BACKUP_KEEP=3
AUTO_MOUNT=${AUTO_MOUNT:-n}
DISK_THRESHOLD=90
# Hours before an unchanged problem is mentioned again. 0 = never. /alerts <n>
ALERT_REPEAT_HOURS=24
# Change with /interval or by editing this and re-running reinstall-services.sh
HEALTH_INTERVAL=${HEALTH_INTERVAL}
INSTALL_DIR=${INSTALL_DIR}
LOCK_PIN=${LOCK_PIN}
EOF

# Permissions:
#   - top-level dir 750 (others can't even list it)
#   - config.env 600 (it holds the bot token — owner-only)
# We deliberately do NOT `chmod -R 750`: that would set +x on every regular
# file (README, services/*, etc.) — causing git mode-diff churn on the Pi's
# checkout — AND clobber config.env's 600, AND risk altering .venv/ binaries.
# The git checkout (or the explicit `chmod +x` lines above) already give the
# scripts the right modes.
chmod 750 "$INSTALL_DIR"
chmod 600 "$CONFIG"
chown -R umbrel:umbrel "$INSTALL_DIR"  # service runs as umbrel — must own all files
ok "Config written to $CONFIG"

# ─ Install systemd services ──────────────────────────────────────────────────
step 8 "Installing systemd Services"

# Make the reinstall script executable
chmod +x "$INSTALL_DIR/reinstall-services.sh"

# Use the shared reinstall script — it copies service files to /etc/systemd/system,
# patches OnCalendar values, deploys the pre-start hook for OTA resilience,
# ensures Python deps, and enables everything.
bash "$INSTALL_DIR/reinstall-services.sh"

ok "Services enabled and started"

# ─ Done ──────────────────────────────────────────────────────────────────────
echo
echo "╔══════════════════════════════════════════╗"
echo "║  ✅ Umbrel Guardian installed!           ║"
echo "╚══════════════════════════════════════════╝"
echo
echo "  Telegram bot:    systemctl status umbrel-guardian-bot"
echo "  Health timer:    systemctl status umbrel-guardian-health.timer"
echo "  Daily summary:   systemctl status umbrel-guardian-daily.timer"
[ -n "$BACKUP_PATH" ] && \
echo "  Backup timer:    systemctl status umbrel-guardian-backup.timer"
echo
echo "  Logs:            journalctl -u umbrel-guardian-bot -f"
echo "  Uninstall:       ./uninstall.sh"
echo

if [ -z "$BACKUP_PATH" ]; then
    echo "  ┌────────────────────────────────────────────────────────┐"
    echo "  │  ⚠️   BACKUPS ARE NOT CONFIGURED                         │"
    echo "  └────────────────────────────────────────────────────────┘"
    echo "  No backup drive was selected, so Guardian is NOT backing up"
    echo "  your apps or data. To enable backups later:"
    echo "    1. Plug in a USB or SATA drive"
    echo "    2. cd $INSTALL_DIR && sudo bash install.sh"
    echo "       (re-run the installer; it'll detect the drive this time)"
    echo
fi
