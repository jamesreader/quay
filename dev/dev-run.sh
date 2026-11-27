#!/usr/bin/env bash
# (Re)starts the dev build next to your real dock: the dev build uses ~/.config/quay-devrc,
# the D-Bus name org.kde.Quay.Dev and its own layer, and sits on the left edge unless you
# change quay-devrc. Only processes running *this checkout's* build/bin/quay are stopped
# (matched by their executable, never by command line), so the installed dock
# (~/.local/bin/quay, quay.service) is never touched.
#   dev/dev-run.sh          restart it, logging to /tmp/quay-dev-$UID.log
#   dev/dev-run.sh stop     just stop it
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
binary="$root/build/bin/quay"
log="${QUAY_DEV_LOG:-/tmp/quay-dev-$UID.log}"
for pid in $(pgrep -u "$UID" -x quay || true); do
  exe="$(readlink "/proc/$pid/exe" 2>/dev/null || true)"
  if [[ "${exe% (deleted)}" == "$binary" ]]; then
    kill "$pid" && echo "stopped dev Quay ($pid)"
  fi
done
[[ "${1:-}" == "stop" ]] && exit 0
sleep 0.5
nohup "$binary" "$@" >"$log" 2>&1 &
echo "started dev Quay ($!), log: $log"
