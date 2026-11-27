#!/usr/bin/env bash
# Makes Quay your dock: Quay moves to the bottom edge, the Plasma dock (the bottom panel) is
# removed, and the installed Quay (dev/deploy.sh, quay.service) starts at every login.
# The top bar isn't touched.
#
# Everything is backed up first; dev/use-plasma-dock.sh puts it all back.
#
#   dev/use-quay-as-dock.sh            # switch
#   dev/use-quay-as-dock.sh --dry-run  # show what it would do
set -euo pipefail

dry=0
[[ "${1:-}" == "--dry-run" ]] && dry=1
run() { if ((dry)); then echo "would run: $*"; else "$@"; fi; }

stamp="$(date +%Y%m%d-%H%M%S)"
backup="$HOME/.config/quay-backups/plasma-$stamp"

# Find the bottom panel (the Plasma dock), read-only.
bottom="$(qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript \
  'for (const id of panelIds) { if (panelById(id).location === "bottom") print(id + " "); }' \
  | tr -s ' \n' ' ' | xargs)"
echo "Bottom Plasma panel(s): ${bottom:-none}"

echo "Backing up Plasma's panel layout to $backup"
run mkdir -p "$backup"
run cp "$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc" "$backup/"
run cp "$HOME/.config/plasmashellrc" "$backup/"
[[ -f "$HOME/.config/quayrc" ]] && run cp "$HOME/.config/quayrc" "$backup/"
((dry)) || echo "$bottom" > "$backup/removed-panels"

for id in $bottom; do
  echo "Removing Plasma panel $id"
  run qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript \
    "panelById($id).remove();"
done

echo "Moving Quay to the bottom edge"
run kwriteconfig6 --file quayrc --group Dock --key Edge bottom
run kwriteconfig6 --file quayrc --group Dock --key Offset 0
run kwriteconfig6 --file quayrc --group Dock --key ReserveSpace true

echo "Installing Quay (if needed), and starting it now and at every login"
[[ -x "$HOME/.local/bin/quay" ]] || run "$(dirname "$0")/deploy.sh" --no-restart
run systemctl --user disable quay-dev 2>/dev/null || true
run systemctl --user enable --now quay

echo
echo "Done. To go back: $(dirname "$0")/use-plasma-dock.sh $backup"
