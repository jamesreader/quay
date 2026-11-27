#!/usr/bin/env bash
# Undoes dev/use-quay-as-dock.sh: restores Plasma's panel layout from the backup (bringing
# the Plasma dock back exactly as it was), moves Quay back to the left edge, and stops it
# starting at login.
#
#   dev/use-plasma-dock.sh                                  # newest backup
#   dev/use-plasma-dock.sh ~/.config/quay-backups/plasma-…  # a specific one
#
# Note: restoring the layout also undoes any other panel or widget changes made since the
# switch.
set -euo pipefail

backup="${1:-$(ls -d "$HOME"/.config/quay-backups/plasma-* 2>/dev/null | sort | tail -1)}"
if [[ -z "$backup" || ! -f "$backup/plasma-org.kde.plasma.desktop-appletsrc" ]]; then
  echo "No backup found (looked in ~/.config/quay-backups/)." >&2
  exit 1
fi
echo "Restoring Plasma's panel layout from $backup"

echo "Stopping Quay starting at login, and moving it back to the left edge"
systemctl --user disable quay quay-dev 2>/dev/null || true
kwriteconfig6 --file quayrc --group Dock --key Edge left
kwriteconfig6 --file quayrc --group Dock --key ReserveSpace false

# Plasma rewrites its layout file on exit, so stop it, restore, then start it again.
systemctl --user stop plasma-plasmashell
cp "$backup/plasma-org.kde.plasma.desktop-appletsrc" "$HOME/.config/"
cp "$backup/plasmashellrc" "$HOME/.config/"
systemctl --user start plasma-plasmashell

echo "Done. The Plasma dock is back; Quay is still running on the left edge"
echo "(stop it with: systemctl --user stop quay)."
