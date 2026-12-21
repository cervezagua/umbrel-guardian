#!/usr/bin/env bash
# Root-only gateway to `umbreld client`, limited to the procedures Guardian uses.
#
# ── Why this exists ──────────────────────────────────────────────────────────
# umbrelOS 2.0 made the CLI root-only. From modules/cli-client.ts:
#
#     This credential deliberately lives below a 0700 auth directory as a 0600
#     file. The production CLI is therefore root-only; loosening the file mode
#     would turn local shell access into full umbreld API access.
#
# Every Guardian script that asks umbreld anything runs as the `umbrel` user,
# so on 2.0 all of them break: /apps, /status, /health, /restart, /notifications
# and /updates. The lazy fix is a sudoers grant for each script, which hands
# `umbrel` exactly the "full umbreld API access" that comment is guarding —
# through the side door, with Guardian holding it open.
#
# So the grant is for this file instead, and this file allows a short list of
# procedures and nothing else. The result is TIGHTER than 1.7.4, where `umbrel` could
# already run `umbreld client <anything>` unaided.
#
# ── Why it must not live with the other scripts ──────────────────────────────
# A sudo-granted script that its caller can rewrite is not a privilege
# boundary. This is deployed to /usr/local/lib/umbrel-guardian/ as root:root
# 0755 by reinstall-services.sh, outside anything `umbrel` can write, and it
# deliberately has no dependencies — no config, no libraries, no state — so
# there is nothing alongside it to subvert either.
#
# It is intentionally boring. Read the whitelist, check the arguments, ask.
#
# ── Asking over HTTP instead of through the CLI ─────────────────────────────
# `umbreld client` costs ~19 s a query on a Pi 4 under 2.0, against 1.8 s on
# 1.7.4 (see lib-umbreld.sh): it boots Node, mints a WebSocket ticket over
# HTTP, opens the WebSocket, then asks. All the CLI actually needs is the
# system token in $DATA_DIR/secrets/auth/system-token, sent as a Bearer header
# to http://localhost/trpc — umbreld accepts it on plain HTTP for any
# procedure (modules/server/trpc/is-authenticated.ts, auth.ts). So when that
# token exists, this file makes the same request with curl: one HTTP round
# trip, no Node.
#
# Same access as before, not more: the same whitelisted procedures, the same
# token the CLI reads, read by the same root process. The token reaches curl
# through a file descriptor (-H @fd), never through argv, so it does not show
# up in `ps`. The output is what the CLI prints — the result as indented JSON —
# so no caller can tell which way was taken.
#
# When the token is missing (1.7.x, whose CLI needed none), curl is missing,
# umbreld does not answer, or it refuses the token, this falls back to the CLI,
# which is the slow path but the one that has always worked.

set -uo pipefail

refuse() {
    echo "refused: $1" >&2
    exit 2
}

# Resolved once, explicitly, so a failure says which binary was not found
# rather than surfacing as a bare exec error. sudo replaces PATH with
# secure_path from /etc/sudoers (Debian ships /usr/local/bin in it, which is
# where umbrelOS's `npm link` puts umbreld), so this is a lookup in a trusted
# path — not one the caller can steer.
UMBRELD="$(command -v umbreld 2>/dev/null || true)"
[ -n "$UMBRELD" ] || refuse "umbreld not found on PATH ($PATH)"

DATA_DIR=/home/umbrel/umbrel
SYSTEM_TOKEN="$DATA_DIR/secrets/auth/system-token"
TRPC_ENDPOINT="http://localhost/trpc"
CURL="$(command -v curl 2>/dev/null || true)"
PYTHON="$(command -v python3 2>/dev/null || true)"

# ask <procedure path> <query|mutate> <json input>
# Prints the result and exits 0, prints umbreld's error and exits 1, or
# returns 3 when HTTP is not usable here so the caller can use the CLI.
ask() {
    local path="$1" kind="$2" input="$3" body status curl_rc status_code
    [ -n "$CURL" ] && [ -n "$PYTHON" ] && [ -r "$SYSTEM_TOKEN" ] || return 3
    body=$(mktemp) || return 3
    # No --max-time: the caller already runs this under `timeout`, and a
    # restart can legitimately take minutes.
    if [ "$kind" = "query" ]; then
        status=$("$CURL" -sS -o "$body" -w '%{http_code}' \
            -H @<(printf 'Authorization: Bearer %s\n' "$(cat "$SYSTEM_TOKEN")") \
            -G --data-urlencode "input=$input" "$TRPC_ENDPOINT/$path" 2>/dev/null)
    else
        status=$("$CURL" -sS -o "$body" -w '%{http_code}' \
            -H @<(printf 'Authorization: Bearer %s\n' "$(cat "$SYSTEM_TOKEN")") \
            -H 'Content-Type: application/json' \
            --data-binary "$input" "$TRPC_ENDPOINT/$path" 2>/dev/null)
    fi
    curl_rc=$?
    status_code="$status"
    # Hand over to the CLI only when the request certainly never ran: no
    # connection at all (curl exit 7), or the token refused (401 comes from the
    # auth middleware, before any procedure). Anything else may have reached
    # umbreld, and retrying a restart through the CLI would restart the app
    # twice — so for a mutation a failure there is reported, not retried.
    if [ "$curl_rc" -eq 7 ] || [ "$status" = "401" ]; then
        rm -f "$body"; return 3
    fi
    if [ "$curl_rc" -ne 0 ]; then
        echo "umbreld did not answer over HTTP (curl exit $curl_rc)" >&2
        rm -f "$body"; return 1
    fi
    "$PYTHON" -I -c '
import json, sys
try:
    reply = json.load(open(sys.argv[1]))
except Exception:
    # tRPC always answers in JSON, so this page came from whatever sits in
    # front of umbreld. For a query that is safe to retry through the CLI;
    # the caller below decides for a mutation.
    sys.exit(3)
if isinstance(reply, dict) and "result" in reply:
    print(json.dumps(reply["result"].get("data"), indent=2))
    sys.exit(0)
if isinstance(reply, dict) and "error" in reply:
    err = reply["error"]
    print(err.get("message", err) if isinstance(err, dict) else err, file=sys.stderr)
    sys.exit(1)
sys.exit(3)
' "$body"
    status=$?
    rm -f "$body"
    # A proxy page in place of an answer (a 502 or 504 from lan-ingress) can
    # arrive after umbreld has already started a restart, so a mutation is
    # never handed to the CLI on it: that would restart the app twice.
    if [ "$status" -eq 3 ] && [ "$kind" != "query" ]; then
        echo "umbreld gave no answer over HTTP (HTTP $status_code); not retrying a change that may have run" >&2
        return 1
    fi
    return "$status"
}

# ask, and if HTTP is not usable, the CLI. Never returns.
ask_or_cli() {
    local path="$1" kind="$2" input="$3"; shift 3
    ask "$path" "$kind" "$input"
    local rc=$?
    [ "$rc" -eq 3 ] || exit "$rc"
    exec "$UMBRELD" client "$@"
}

PROC="${1:-}"
[ -n "$PROC" ] || refuse "no procedure given"
shift

case "$PROC" in
    # Read-only queries. None of them takes an argument, so any argument at all
    # means the caller is doing something this wrapper was not built for.
    #
    # update.* is where umbrelOS 2.x keeps update checks (modules/update/
    # routes.ts). The system.* names are kept upstream only "for older
    # clients", and are what 1.7.x has, so both are allowed and the caller
    # tries the new one first.
    apps.list.query|notifications.get.query|system.version.query|\
    update.check.query|update.getReleaseChannel.query|\
    system.checkUpdate.query|system.getReleaseChannel.query)
        [ "$#" -eq 0 ] || refuse "$PROC takes no arguments"
        # The CLI sends {} for a call with no arguments; so does this.
        ask_or_cli "${PROC%.query}" query '{}' "$PROC"
        ;;

    # The one mutation Guardian performs. Restricted to a single flag and an
    # app id matching umbrelOS's own format, so the wildcard the sudoers rule
    # needs for the id cannot smuggle a second procedure or a shell fragment.
    apps.restart.mutate)
        [ "$#" -eq 2 ] && [ "$1" = "--appId" ] || refuse "usage: apps.restart.mutate --appId <id>"
        [[ "$2" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$ ]] || refuse "invalid app id"
        # Safe to place in JSON as-is: the pattern above allows no quote,
        # backslash or control character.
        ask_or_cli apps.restart mutate "{\"appId\":\"$2\"}" apps.restart.mutate --appId "$2"
        ;;

    # Notably absent: notifications.clear.mutate, which would remove a notice
    # from the shared dashboard for everyone. Guardian never needs it, so it
    # is not reachable from here.
    *)
        refuse "'$PROC' is not an allowed procedure"
        ;;
esac
