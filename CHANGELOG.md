# Changelog

## 2026-12-21 — umbrelOS 2.1 support

Guardian now keeps up with umbrelOS 2.1 and 2.1.1, the release that brought
Umbrel's Android and Windows apps, smart search, and booting a Raspberry Pi 4
from a USB drive. Nothing in Guardian stopped working on 2.1; this release fixes
the places where 2.1 changed the ground under it, makes every command that asks
umbrelOS something much faster, and adds drive-health checks for Pis that boot
from USB or NVMe.

The Umbrel mobile apps back up photos and open your apps, but they don't send
alerts from the node, so they work alongside Guardian's Telegram alerts rather
than replacing them.

### Upgrade

```bash
cd ~/umbrel/umbrel-guardian && \
git pull && \
sudo bash reinstall-services.sh
```

Run `reinstall-services.sh` this time, not just `git pull`. It deploys the new
umbreld gateway and its permissions, which the faster commands and the new
update-check names depend on. Until it runs, those fall back to the old, slower
path; nothing breaks.

### What's new

- **Much faster commands that ask umbrelOS.** On umbrelOS 2.0 and later, every
  `/apps`, `/status`, `/health`, `/restart`, `/notifications` and `/updates`
  call took about 19 seconds on a Pi 4, because umbrelOS's command-line tool
  starts Node and opens a WebSocket each time. Guardian now sends the same
  request directly over HTTP, with the same credential the tool uses. It falls
  back to the old tool when that isn't possible (umbrelOS 1.7.x, no `curl`, or
  umbreld not answering), and never sends a restart twice.
- **Drive health for the drive the node runs from.** A Pi 4 can now boot from a
  USB drive, and umbrelOS's own Storage Manager doesn't show health for USB
  drives. `/disk_health` now checks it:
  - The drive holding the system or its data is marked *(system drive)*.
  - USB adapters that need it are queried through the SATA translation layer.
  - If a system drive's adapter hides SMART, the report says so instead of
    calling it asleep.
- **NVMe drives are read properly.** `/disk_health` now reports NVMe media
  errors and how much of the drive's rated write life is used (flagged at 70%
  and 90%). A drive that is only running hot is shown as hot, not latched as
  "SMART self-assessment FAILED" forever.

### Fixes

- **The installer could offer the system disk as the backup drive.** On a Pi
  that boots from USB or NVMe, the spare system partition (unmounted between
  updates) was listed as an empty backup target, which the next umbrelOS update
  would overwrite. Every partition on the system disk is now left out, and an
  already-mounted backup drive is still listed.
- **Backups no longer copy smart-search data.** On a Pi 5, umbrelOS 2.1
  downloads search models and builds a search index, which can run to
  gigabytes. Both can be rebuilt, and umbrelOS's own backups skip them; Guardian
  now does too, and removes the copies already on the backup drive on the next
  run.
- **`/updates` uses umbrelOS 2.1's update-check names**, and the older names on
  2.0 and 1.7.x, chosen by the installed version so no call is wasted. The
  30-minute timer no longer asks for the release channel, which only `/updates`
  shows. A release channel printed after a log line now reads correctly instead
  of "unknown".
- **`/disk_health` reads a drive's sector counts even when its adapter gives no
  overall SMART verdict**, and a hung USB disk costs one timeout instead of two.

### Documentation

- umbrelOS 2.1 turns SSH off by default on new installs. The install section now
  explains how to get a shell: turn SSH on in umbrelOS Settings, or use the
  Terminal in Settings.
- If `umbrel.yaml` is damaged, umbrelOS 2.1 keeps SSH off. The README now points
  out that `/restore` from Telegram is the way back in that case.
- The SD-card copy of the boot hook is now described as needed only on 1.7.x:
  since 2.0, umbrelOS mounts external storage before running the hook.

### Worth knowing

- **Not yet tested on a real umbrelOS 2.1 device.** These changes were written
  against umbrelOS 2.1.1's source and tested against simulated drives and a
  stand-in umbreld. To see the speed-up on your node, time one call: a few
  seconds instead of about 19 means the fast path is working:

  ```bash
  time sudo /usr/local/lib/umbrel-guardian/umbreld-query.sh system.version.query
  ```

- **One repeated alert is expected.** On the usual SD card + SSD layout, the
  data SSD is now named *(system drive)*. If a problem was already latched on
  it, Guardian announces it once more with the new wording.
- **The first backup after upgrading on a Pi 5 shrinks.** The search models and
  index are removed from the backup drive.
