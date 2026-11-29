#!/usr/bin/env bash
# Sets up a dev build of Quay to run from build/bin/quay, without installing anything
# system-wide:
#  - writes ~/.local/share/applications/quay-dev.desktop, which tells KWin this exact
#    binary may use the window list, startup feedback and window previews, and see the
#    strip of screen behind the top bar (so its text can turn dark over a light wallpaper)
#  - links the Blur Out KWin effect into ~/.local/share/kwin-wayland/effects/
# Run it once after the first build, and again if the project folder moves.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
binary="$root/build/bin/quay"
apps="$HOME/.local/share/applications"
effects="$HOME/.local/share/kwin-wayland/effects"

mkdir -p "$apps" "$effects"
cat > "$apps/quay-dev.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Quay (dev build)
Comment=Development build of the Quay dock from $root
Icon=user-desktop
Exec=$binary
Terminal=false
NoDisplay=true
X-KDE-Wayland-Interfaces=org_kde_plasma_window_management,org_kde_plasma_activation_feedback,zkde_screencast_unstable_v1
X-KDE-DBUS-Restricted-Interfaces=org.kde.KWin.ScreenShot2
EOF
# Blur Out is installed by dev/deploy.sh (a copy). Link it only if nothing's there yet.
[[ -e "$effects/blurout" ]] || ln -sfn "$root/kwin/blurout" "$effects/blurout"
kbuildsycoca6 >/dev/null 2>&1 || true

# A user service for the dev build. Your real dock is quay.service (dev/deploy.sh); use
# dev/dev-run.sh to run the dev build next to it. Don't enable this one at login.
units="$HOME/.config/systemd/user"
mkdir -p "$units"
cat > "$units/quay-dev.service" <<EOF
[Unit]
Description=Quay dock (dev build from $root)
PartOf=graphical-session.target
After=plasma-workspace-wayland.target
StartLimitIntervalSec=120
StartLimitBurst=5

[Service]
ExecStart=$binary
Restart=on-failure
RestartSec=2

[Install]
WantedBy=plasma-workspace-wayland.target
EOF
systemctl --user daemon-reload

echo "KWin grant: $apps/quay-dev.desktop -> $binary"
echo "Blur Out:   $effects/blurout -> $root/kwin/blurout"
echo "Service:    $units/quay-dev.service (start: systemctl --user start quay-dev)"
echo "Restart Quay for KWin to pick up a changed grant."
