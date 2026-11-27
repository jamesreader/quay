#!/usr/bin/env bash
# Makes Quay's bar your top bar: backs up Plasma's panel layout, removes the top panel(s),
# and switches Quay's bar on. Undo: dev/use-plasma-bar.sh (restores from the backup).
set -euo pipefail
stamp="$(date +%Y%m%d-%H%M%S)"
backup="$HOME/.config/quay-backups/plasma-bar-$stamp"
mkdir -p "$backup"
cp "$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc" "$HOME/.config/plasmashellrc" "$backup/"
top="$(qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript \
  'for (const id of panelIds) { if (panelById(id).location === "top") print(id + " "); }' | xargs)"
echo "$top" > "$backup/removed-panels"
for id in $top; do
  echo "Removing Plasma panel $id"
  qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "panelById($id).remove();"
done
kwriteconfig6 --file quayrc --group Bar --key BarEnabled true
echo "Done. Backup: $backup   Undo: $(dirname "$0")/use-plasma-bar.sh $backup"
