#!/usr/bin/env bash
# Undoes dev/use-quay-bar.sh: switches Quay's bar off and restores Plasma's panel layout
# from the backup (which also undoes any other panel changes made since).
set -euo pipefail
backup="${1:-$(ls -d "$HOME"/.config/quay-backups/plasma-bar-* 2>/dev/null | sort | tail -1)}"
[[ -f "$backup/plasma-org.kde.plasma.desktop-appletsrc" ]] || { echo "No backup found" >&2; exit 1; }
kwriteconfig6 --file quayrc --group Bar --key BarEnabled false
systemctl --user stop plasma-plasmashell
cp "$backup/plasma-org.kde.plasma.desktop-appletsrc" "$backup/plasmashellrc" "$HOME/.config/"
systemctl --user start plasma-plasmashell
echo "Plasma's top bar is back (from $backup)."
