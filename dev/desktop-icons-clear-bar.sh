#!/usr/bin/env bash
# Keeps Plasma's desktop icons clear of Quay's top bar.
#
# Plasma lays out desktop icons around its own panels only; it doesn't see Quay's bar (KWin
# does: maximized windows stop below it). This puts a patched copy of Plasma's desktop
# containment in ~/.local/share/plasma/plasmoids, which Plasma prefers over the system one,
# with a top margin of the bar's height on the bar's screen.
#
#   dev/desktop-icons-clear-bar.sh          install or refresh (rerun after a Plasma update
#                                           or a bar height change), then restart plasmashell
#   dev/desktop-icons-clear-bar.sh --undo   go back to Plasma's own copy
set -euo pipefail

SYS=/usr/share/plasma/plasmoids/org.kde.desktopcontainment
DEST="$HOME/.local/share/plasma/plasmoids/org.kde.desktopcontainment"

if [[ "${1:-}" == "--undo" ]]; then
  rm -rf "$DEST"
  echo "Removed the patched copy. Restart plasmashell: systemctl --user restart plasma-plasmashell"
  exit 0
fi

rc="$HOME/.config/quayrc"
height=$(kreadconfig6 --file "$rc" --group Bar --key BarHeight --default 36)
screen=$(kreadconfig6 --file "$rc" --group Bar --key BarScreen --default "")
reserve=$(kreadconfig6 --file "$rc" --group Bar --key BarReserveSpace --default true)
autohide=$(kreadconfig6 --file "$rc" --group Bar --key BarAutoHide --default off)
if [[ -z "$screen" || "$screen" == "primary" ]]; then
  screen=$(kscreen-doctor -j | python3 -c 'import json,sys; o=[x for x in json.load(sys.stdin)["outputs"] if x.get("enabled")]; print(min(o,key=lambda x:x.get("priority",99))["name"])')
fi
[[ "$reserve" == "true" || "$autohide" == "off" ]] || height=0

rm -rf "$DEST"
mkdir -p "$(dirname "$DEST")"
cp -r "$SYS" "$DEST"
python3 - "$DEST/contents/ui/main.qml" "$height" "$screen" <<'EOF'
import sys
path, height, screen = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(path).read()
old = "topMargin: (root.isContainment && root.availableScreenRect) ? root.availableScreenRect.y : 0"
new = ("topMargin: Math.max((root.isContainment && root.availableScreenRect) ? root.availableScreenRect.y : 0,\n"
       f"                                 (root.isContainment && dropArea.Screen.name === \"{screen}\") ? {height} : 0)  // Quay's top bar")
assert old in s, "Plasma's desktop containment changed; the patch needs updating"
open(path, "w").write(s.replace(old, new, 1))
EOF
echo "Desktop icons now clear Quay's bar: ${height}px on $screen. Restart plasmashell to apply:"
echo "  systemctl --user restart plasma-plasmashell"
