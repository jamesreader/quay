#!/usr/bin/env bash
# Builds the release and installs it as your dock:
#   ~/.local/bin/quay                       the dock (QML compiled in)
#   ~/.local/share/applications/quay.desktop  launcher entry + KWin's permission for it
#   ~/.local/share/icons/hicolor/…/quay.svg the icon
#   ~/.local/share/kwin-wayland/effects/blurout, …/quaynotify  Blur Out and the notification
#                                           fade, copied (not linked), so work in
#                                           progress in this checkout never reaches KWin
#   ~/.local/share/plasma/systemsettings/externalmodules/quay.desktop  Quay in System Settings
#   ~/.config/systemd/user/quay.service     starts it at login, restarts it if it crashes
# then restarts the dock. Your settings (~/.config/quayrc) are left as they are.
#   dev/deploy.sh            build, install, restart
#   dev/deploy.sh --no-restart
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
build="$root/build-release"

cmake -S "$root" -B "$build" -DCMAKE_BUILD_TYPE=RelWithDebInfo -DQUAY_DEV=OFF \
      -DCMAKE_INSTALL_PREFIX="$HOME/.local" >/dev/null
cmake --build "$build" --parallel
cmake --install "$build" >/dev/null
echo "installed $HOME/.local/bin/quay"

apps="$HOME/.local/share/applications"
mkdir -p "$apps"
cat > "$apps/quay.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Quay
GenericName=Dock
Comment=A macOS-style dock for KDE Plasma
Icon=quay
Exec=$HOME/.local/bin/quay
Terminal=false
Categories=Utility;
Keywords=dock;launcher;taskbar;
Actions=Settings;
X-KDE-Wayland-Interfaces=org_kde_plasma_window_management,org_kde_plasma_activation_feedback,zkde_screencast_unstable_v1
X-KDE-DBUS-Restricted-Interfaces=org.kde.KWin.ScreenShot2

[Desktop Action Settings]
Name=Quay Settings
Icon=configure
Exec=$HOME/.local/bin/quay --settings
DESKTOP
# System Settings lists Quay under Workspace (an external module: it opens Quay Settings).
ext="$HOME/.local/share/plasma/systemsettings/externalmodules"
mkdir -p "$ext"
cat > "$ext/quay.desktop" <<DESKTOP
[Desktop Entry]
Type=Service
Name=Dock & Top Bar (Quay)
Comment=Quay's dock, top bar, Launchpad and hot corners
Icon=quay
Exec=$HOME/.local/bin/quay --settings
Categories=Qt;KDE;X-KDE-settings-workspace;
X-KDE-ServiceTypes=SystemSettingsExternalApp
X-KDE-System-Settings-Parent-Category=workspace
X-KDE-Keywords=dock,quay,top bar,menu bar,launchpad,hot corners,mydockfinder,panel
DESKTOP
gtk-update-icon-cache -q "$HOME/.local/share/icons/hicolor" 2>/dev/null || true
kbuildsycoca6 >/dev/null 2>&1 || true

# KWin effects (Blur Out, Quay Notification Fade): replace a dev symlink with a copy, then have
# KWin reload any that are loaded. Quay itself turns Quay Notification Fade on.
effects="$HOME/.local/share/kwin-wayland/effects"
mkdir -p "$effects"
for fx in blurout quaynotify; do
  [[ -L "$effects/$fx" ]] && rm "$effects/$fx"
  rm -rf "$effects/$fx.new"
  cp -r "$root/kwin/$fx" "$effects/$fx.new"
  rm -rf "$effects/$fx"
  mv "$effects/$fx.new" "$effects/$fx"
  if [[ "$(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded $fx 2>/dev/null)" == "true" ]]; then
    qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.unloadEffect $fx >/dev/null
    qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect $fx >/dev/null
  fi
  echo "installed KWin effect $fx to $effects/$fx"
done

units="$HOME/.config/systemd/user"
mkdir -p "$units"
if [[ ! -f "$units/quay.service" ]]; then
  cat > "$units/quay.service" <<UNIT
[Unit]
Description=Quay dock
PartOf=graphical-session.target
After=plasma-workspace-wayland.target
StartLimitIntervalSec=120
StartLimitBurst=5

[Service]
ExecStart=%h/.local/bin/quay
Restart=on-failure
RestartSec=2

[Install]
WantedBy=plasma-workspace-wayland.target
UNIT
  systemctl --user daemon-reload
fi

if [[ "${1:-}" != "--no-restart" ]] && systemctl --user is-active --quiet quay; then
  systemctl --user restart quay
  echo "restarted the dock (quay.service)"
fi
