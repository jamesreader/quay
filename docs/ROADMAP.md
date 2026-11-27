# Quay roadmap

The bar to clear is [mdf-inventory.md](mdf-inventory.md): what MyDockFinder actually did on
the old Windows PC. Measurements and the design choice are in
[crystal-dock-study.md](crystal-dock-study.md).

Principles the user has set:
- **The small behaviours matter as much as the features.** Every delay, fade, linger, slide
  and curve is a named setting with a Mac-like default, tuned by feel on the real desktop.
- **Stable.** MDF needed a watchdog to relaunch it (10 times in 16 days). Quay should never
  need one.
- **Separators between icon groups** are first-class.
- Test alongside the Plasma dock (panel 64) and top bar (panel 42). Ask before hiding or
  changing either.

## Done
- Qt Quick zoom engine on a layer-shell surface: fisheye, sub-pixel, frame-clocked.
  Tuned with the user to zoom in 280 ms and out 460 ms.
- Resting translucency, fade-in on hover, 1 s linger.
- Plasma TasksModel: pinned apps, grouping, running dots, launch / focus / minimize /
  cycle, new instance on middle-click.
- Launch bounce until the window appears (startup feedback granted); 3-hop attention bounce.
- Minimize target published for Magic Lamp.
- Separators: configured ones plus an automatic one before unpinned apps.
- Blur Out KWin effect for window open and close, now the user's saved default.
- **Settings backbone** (night of 2026-11-26): KConfig XT schema; every tunable is live;
  autosave; reload on external edits.
- **Settings window**: Kirigami + FormCard, pages for Dock, Behaviour, Look, Animations
  (including Blur Out and Magic Lamp via kwinrc) and Pinned Apps (reorder, remove, add a
  separator, pin by id).
- **Right-click menus**: per app (jump list from the desktop file, windows, New Window,
  Keep in Dock, Close) and for the dock itself.
- **Badges and progress** via `com.canonical.Unity.LauncherEntry`, cleared when the app
  leaves the bus.
- **Frosted background** (KWindowEffects blur behind a rounded region) and glass.
- **Reserve space** option so maximized windows stop above the dock.
- **systemd user service** with restart-on-failure (tested with SIGSEGV: back in 2 s).
- **Switch scripts** to make Quay the bottom dock and undo it, with backups. Run on
  2026-11-27: Quay is the user's dock (Plasma panel 64 removed, backup in
  `~/.config/quay-backups/plasma-20261127-082820/`), starting at login.
- `org.kde.Quay` D-Bus interface.

- **0.2, 27 Nov** ([SHOWBOAT-2026-11-27.md](SHOWBOAT-2026-11-27.md)): hiding with delays
  (client-side, no KWin edge or glow), drag to reorder and drag off to remove, drops, the
  calendar, weather and trash, system actions and folders, custom icons, presets with
  linked setting pairs, glass shelf, reflections, indicator styles, a richer settings
  window with search, an app picker and KWin screen-edge controls, the icon, and a
  stable install (`dev/deploy.sh`, `quay.service`) separate from the dev build.

## Next
- **Whole-desktop styles** (the user's request, 27 Nov): one click to make the whole desktop
  look like macOS or Windows. Presets are made of domains (`Presets::registerDomain` in
  `src/dock/support.cpp`); add a `desktop` domain whose capture/apply/matches drive
  `plasma-apply-lookandfeel`, `plasma-apply-colorscheme`, `plasma-apply-cursortheme`,
  `plasma-apply-desktoptheme`, the icon theme (kdeglobals [Icons] + `plasma-changeicons`)
  and the window decoration (kwinrc [org.kde.kdecoration2]). Then "macOS" and "Windows"
  style presets that set the desktop and dock together, and a section for them on the
  Presets page (it already has a placeholder).
- **Live window previews** on hover: DONE 27 Nov (WindowPreviews.qml; PipeWire via ScreencastingRequest). (PipeWire via `org.kde.taskmanager` ScreencastingRequest
  + `org.kde.pipewire` PipeWireSourceItem; the grant is already in quay-dev.desktop). MDF
  used 416 px with title, close button and Aero Peek.
- Launchpad: DONE (`Launchpad.qml`; `system:launchpad` item, Meta key, `ToggleLaunchpad` on D-Bus).
- Drawers: DONE (drawer:Name items, DrawerTile/DrawerView, editor on the On the Dock page).
- Folder stacks: a fan or grid of a folder's newest files on hover.
- System Settings page (KCM) wrapping the same QML pages.
- Multiple screens: DONE for choosing a screen (dock and bar each: main screen or a named one,
  re-placed when screens change). Still to do: the dock on every screen at once.
- Click feedback (icon darkens while pressed), tooltips styled like macOS.

## Later: more MDF parity
- Indicator styles: per-window dots, active-window highlight.
- Trash with full/empty icon and drop-to-trash. Folder stacks are a maybe.

## 4. The bar (MDF's "Finder" bar)
**Stage 1 done (27 Nov):** `src/dock/qml/Bar.qml`, a layer-shell bar in the dock's process
(Settings → Top Bar; off by default). The Quay menu (settings, lock, sleep, restart, shut
down, log out), the focused app's name, weather and a clock with the forecast and calendar
popups, and hiding where the pointer just rests on the top edge (BarShowDelayMs, 1.5 s).
**Stage 2 (27 Nov):** the focused app's global menu (`src/dock/globalmenu.*`, a small
com.canonical.dbusmenu client). Click to open; switching menus by hovering while one is
open was added later the same day. **Stage 3 (27 Nov):** a tray (`src/dock/tray.*`, a
StatusNotifierItem host; menus via the dbusmenu client). **Stage 4 (27 Nov):** the control centre (`ControlCenter.qml`, `controls.*`): Wi-Fi,
Bluetooth, Do Not Disturb and network tiles, display brightness, sound, now playing.
Next: retire Plasma's top bar (ask the user first), night light, a battery tile on laptops; then retire Plasma's panel 42 (ask the user first).

Plasma's top panel already provides the global menu, tray, weather, monitors, search and a
clock with seconds. The open question is the shell: style panel 42 into an MDF-look bar, or
build a Quay bar that hosts Plasma's tray and global menu. Then add a combined
control-centre popover (Wi-Fi, Bluetooth, sound, display, battery) and auto-hide with a
delay.

## 5. Elsewhere in MDF
- Rounded screen corners (check third-party KWin effects, or write one like Blur Out).
- Dark mode at sunrise and sunset (check Plasma 6.5+ day/night switching).
- Package: install to `~/.local` or as a .deb, autostart, Blur Out installed properly.
