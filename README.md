# Quay

A macOS-style dock, menu bar and Launchpad for KDE Plasma 6 on Wayland. The goal is
everything MyDockFinder did on Windows, done properly, without the crashes.

![Quay's dock](docs/screenshots/dock-live.png)

**Status:** 0.2, in daily use since 2026-11-27 on Plasma 6.6, KWin 6.6 and Qt 6.10
(Ubuntu 26.04, NVIDIA). One person's desktop so far: expect rough edges elsewhere.

## What works
See [docs/SHOWBOAT-2026-11-27.md](docs/SHOWBOAT-2026-11-27.md) for the tour with screenshots.

- **Dock** (`src/dock/`): a Qt Quick dock on a layer-shell surface along a whole screen edge,
  driven by Plasma's own task model (`org.kde.taskmanager`).
  - Smooth fisheye magnification on the display's frame clock; icons glide to new places.
  - Pinned apps, open apps, separators, blank spaces, **calendar**, **weather** (animated,
    Open-Meteo forecast popup), **trash**, **system actions** (Show Desktop, Lock, Log Out…)
    and **folders**, in any order.
  - **Hiding** (always, or when a window or the focused window overlaps) with show and hide
    delays, slide and fade. No KWin edge, so no glow.
  - **Drag to reorder, drag off to remove (poof), drop apps to pin, drop files to open or
    trash**; Lock Icons.
  - Launch and attention bounce, badges and progress, Magic Lamp target, running indicators
    (dot, dots per window, line, glow), glass, frosted or glass-shelf background, reflections.
  - **Live window previews** on hover (PipeWire streams, only while shown).
  - **Custom icons** per item, through KDE's icon chooser.
  - Right-click menus with live sliders for size, magnification and hiding delays.
- **Presets** (`data/presets/`, yours in `~/.local/share/quay/presets/`): Quay, macOS,
  MyDockFinder, Snappy, Showboat, Calm, Still. They cover the dock and the KWin effects.
- **Settings** (`src/settings/`): a KDE-style window with search, linked setting pairs,
  presets, an app picker, weather location search and KWin screen-edge controls.
- **Notifications**: Quay runs Plasma's own notification service (no Plasma panel needed), so
  Do Not Disturb and per-app settings in System Settings apply. Its popups sit in a corner you
  choose, with a countdown bar and a slow fade; hover holds one. Two styles: acrylic (frosted;
  the **Quay Notification Fade** KWin effect, `kwin/quaynotify/`, fades the closed popup blur
  and all) or translucent (no blur; hovering brings a fading one back). Right-click a popup for
  its position, style and settings. The control centre lists the notification history.
- **Top bar styles**: acrylic (frosted, with a hairline) or clear (no blur; the tint fades out
  towards the desktop).
- **Top bar text that reads against the backdrop**: each part of the bar turns dark over a light
  wallpaper or window and white over a dark one (Quay looks at the strip behind the bar every
  few seconds through KWin's screenshot service, which leaves Quay's own windows out). Or set
  it always light or always dark: Bar settings, or right-click the Quay menu → Bar Text.
- **Bluetooth devices in the control centre**: the Bluetooth tile's switch turns it on and
  off; its label opens your devices (click to connect or disconnect, right-click to forget)
  and the ones nearby, found while the list is open, to pair. Quay pairs through its own BlueZ
  agent, so a code to check shows right there.
- **Blur Out** (`kwin/blurout/`): a KWin open/close effect with separate open and close blur,
  scale, curve and fade, and an optional glow. Two styles for each direction: classic (blurs
  inside the window) or soft edges (a gaussian blur that spreads past the window's edges, so
  the outline melts into a haze).
- **D-Bus** (`org.kde.Quay /Quay`): `ShowSettings`, `ShowSettingsPage <page>`, `Reveal`,
  `ToggleHiding`, `SetHiding <mode>`, `ApplyPreset <id>`, `ListPresets`, `SavePreset`,
  `DumpMenu`, `GrabDock`, `Debug`.

## Build and run
Packages (Ubuntu 26.04):
```
sudo apt install cmake qt6-base-private-dev qt6-declarative-dev libwayland-dev \
    liblayershellqtinterface-dev plasma-wayland-protocols extra-cmake-modules \
    libkf6config-dev libkf6kcmutils-dev libkf6windowsystem-dev libkf6coreaddons-dev
```
Runtime QML modules it uses, already present on Plasma: Kirigami, Kirigami Addons
(FormCard), KQuickControls, KIconThemes, qqc2-desktop-style, LayerShellQt, Qt5Compat
GraphicalEffects, the task manager module.

```
dev/deploy.sh      # build the release, install to ~/.local, (re)start quay.service
```
For development:
```
cmake -S . -B build -DCMAKE_BUILD_TYPE=RelWithDebInfo && cmake --build build --parallel
./dev/install-dev.sh   # once: KWin's permission for the dev binary
dev/dev-run.sh         # run the dev build next to your dock (left edge, ~/.config/quay-devrc,
                       # D-Bus org.kde.Quay.Dev); QML reloads when saved
```
Why the permission: KWin only lets a program see the window list, startup feedback and
window previews if a `.desktop` file with `X-KDE-Wayland-Interfaces` names that exact
binary (`quay.desktop` for the installed one, `quay-dev.desktop` for the dev build). The same
file's `X-KDE-DBUS-Restricted-Interfaces=org.kde.KWin.ScreenShot2` lets the top bar see what's
behind it.

## Making it your dock
```
dev/use-quay-as-dock.sh --dry-run   # see what it would do
dev/use-quay-as-dock.sh             # backs up Plasma's panels, removes the Plasma dock,
                                    # moves Quay to the bottom, starts it at login
dev/use-plasma-dock.sh              # undo: restores the Plasma dock from the backup
```

## Dev tools
- `dev/fake-badge.py org.kde.konsole 3`: sends a badge the way Discord would.
- `dev/analyze-wayland-log.py <log> <surface-id>`: frame timing from a `WAYLAND_DEBUG=1`
  client log.

## Layout
```
src/dock/        the dock: main.cpp, bridge.* (QML API, menus), support.* (desktop files,
                 trash, presets), kwineffects.*, quaysettings.kcfg, qml/ (Dock.qml and parts)
src/settings/    the settings window (QML)
data/            built-in presets, the icon
kwin/blurout/    Blur Out KWin effect (scripted effect + GLSL shaders)
dev/             setup, switch and test scripts
docs/            the tour (SHOWBOAT), roadmap, Crystal Dock study, screenshots
```

## License
GPL-3.0-or-later (see LICENSE). `kwin/blurout/` follows the structure of KWin's Scale
effect and is GPL-2.0-or-later.
