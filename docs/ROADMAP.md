# Quay roadmap

The bar to clear is what MyDockFinder did on Windows. Measurements and the design choice are in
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

- **27 Nov, later** (all deployed): Launchpad (full screen, search, Meta key, right-click Add
  to Dock, drag to the dock), drawers (fan, grid, list; open on hover), desktop looks (a
  preset domain for colours, icons, cursors, Plasma style, decoration; macOS and Windows 11
  looks), live window previews, window snapping controls, choosing the dock's and bar's
  screen, bar menus that follow the pointer, desktop icons clear of the bar, menus placed
  correctly on layer-shell surfaces.
- **Folder stacks** (27 Nov night): a folder on the dock opens as a stack of its files in the
  drawer style (newest first, thumbnails; fan has Open in File Manager on top; grid and list
  step into subfolders and scroll). Settings → Items → Folder stacks.
- **Control centre**: Night Light (KWin's, kwinrc [NightColor] Active with a change notice)
  and Keep Awake (PowerDevil inhibition held by Quay). Power Mode: Saver / Balanced /
  Performance through PowerDevil's PowerProfile action; a failed switch says why (on
  the development machine, CPU boost off in the BIOS blocks it).
- **System Settings entry**: Workspace → Dock & Top Bar (Quay), an external module that opens
  Quay Settings (installed by deploy.sh).
- Click feedback (icons darken while pressed) and macOS-style tooltips (pill with a pointer).
- **Rounded screen corners** (27 Nov night): click-through overlay corners on every screen,
  Settings → Look → Screen corners.
- **Window zones**: drag a window to the top for a shelf of layouts (suited to the screen's
  shape); pull down to open a layout full size; span two zones at their border; Snap Assist
  with live thumbnails. `zones.*`, `Zones.qml`, `ZoneLayouts.js`, KWin script quay-zones.js.
  Settings → Corners & Edges → Window zones.

## The bar (MDF's "Finder" bar)
Done 27 Nov: Quay menu, focused app, global menu (click; menus follow the pointer), tray
(StatusNotifierItem host), control centre (Wi-Fi, Bluetooth, Do Not Disturb, network, Night
Light, Keep Awake, power mode, brightness, sound, now playing), weather, clock and calendar, hiding.
Plasma has no panels left.

Done 29 Nov: notifications. With no Plasma panel, nothing ran `org.freedesktop.Notifications`
(apps waited a minute for it, then the notification was lost). Quay now starts Plasma's own
server from libnotificationmanager (`Server::self().init()`, looked up at run time, so no
plasma-workspace-dev) and shows popups itself (`NotificationPopups.qml`,
`NotificationPopup.qml`): corner, duration, fade and countdown in Settings → Notifications.
Then: a history list in the control centre (Plasma's own filters apply: `/etc/xdg/plasmanotifyrc`
keeps "other applications", senders with no desktop entry such as notify-send, out of it), and
two popup styles. KWin can't fade a window's own blur, so the acrylic style closes the popup
when its countdown ends and Quay's KWin effect `kwin/quaynotify` fades the closed window over
the fade time (quickly if the pointer is on it: a dismissal). It recognises the popups by class
"quay quay", no caption and a width of exactly 408 px; Blur Out leaves them alone. The
translucent style has no blur, so Quay fades it and hovering brings it back.
Not done: job progress (file copies); Plasma's model has it.

Done 29 Nov: two bar styles, Acrylic (frosted) and Clear (no blur; the tint fades out towards
the desktop), in Settings → Top Bar → Style or the bar's right-click menu. A blur that clears
towards the desktop was tried and dropped: KWin blurs a window's region at one strength but
fades the blur with the window's opacity, so the bar sat on blurred strip windows whose
opacity a KWin effect graded. 2 px strips got no blur at all (at the default strength KWin
needs a region roughly 8 px or more tall), and 8 px strips looked just like plain acrylic.

Done 29 Nov: Blur Out's soft-edges style (`blurout_soft*.frag`): the effect draws the window
larger (scaled about its centre) and the shader puts the content back at its own size, leaving
a transparent rim the gaussian-weighted blur spreads into. Also fixed: KWin only hands a
scripted effect the settings declared in its `contents/config/main.xml`, and Blur Out and
Quay Notification Fade had none, so both had been running on their built-in defaults; your
tuned durations, blur, scale and glow now apply.

## Next
- **The dock on every screen at once.** Today the dock and bar each pick one screen. Needs
  the per-window parts of `Bridge` (thickness, input region, blur, popups, grabs) split into
  a per-screen object, one `Dock.qml` view each, with the item list shared. The user's other
  screen runs Plex HTPC full screen, so this waits until it's wanted.
- A real KCM (the settings pages inside System Settings rather than opening Quay Settings).
- Battery tile on laptops (the control centre shows none on a desktop).

## Later
- Zones: your own layouts (an editor), per-app remembered zones, keyboard shortcuts to move a
  window between zones, and layouts for the Plex TV screen.
- Dark mode at sunset (Plasma 6.5+ has day/night switching of the global theme; Quay's
  "My Look" preset would need a dark twin).
- A Spotlight-style search window built on KRunner's engine.
- Packaging: a .deb with Blur Out and the user unit.
