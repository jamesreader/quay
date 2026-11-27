# Crystal Dock: a tour, and how it measures up to MyDockFinder

> This study led to Quay. After comparing them side by side on 2026-11-27, the user chose
> to rebuild on Qt Quick plus Plasma's task libraries instead of patching Crystal Dock.
> The prototype described below became `src/dock/`. Crystal Dock stays checked out in
> a Crystal Dock checkout as a reference.

Written from reading `main` (14e7d88), then building it and running it on the development machine
(2026-11-27). Numbers marked *(calc)* are arithmetic; everything under "Measured" was
measured. See [mdf-inventory.md](mdf-inventory.md) for what MDF was doing on the old Windows PC.

## Measured on the development machine

Setup: 1920×1080 at 60 Hz, scale 1. Dev build (RelWithDebInfo), left edge, Always On Top.
Test config copied from the old Crystal Dock setup: Flat 2D, transparent background, 24→80 px.
The user hovered and slid along the dock for about 50 s. Timing comes from `WAYLAND_DEBUG=1`
client logs (`dev/analyze-wayland-log.py`). CPU was sampled from `/proc/PID/stat` every 100 ms.

**Build:** 20 s from clean on the P620. One unit test, which passes.

**Frame pacing: the main finding.**
| Phase | What the surface did |
|---|---|
| Zoom-in and zoom-out animations | one commit every **~22 ms (about 45 fps)**: the `32 − speed` timer, out of step with 60 Hz |
| Zoom-out after leaving | 14 commits over about 300 ms |
| Moving along the dock | **up to 292 commits a second**, median gap **0.4 ms**, about **2 commits per pointer event** |
| Damage per commit | **the whole surface**, every time (`damage_buffer(0,0,148,530)`) |
| Frame callbacks | requested for only 1,112 of 7,416 commits, so most frames aren't paced by the compositor |

Each pointer move runs `updateLayout()`, which calls `setMask()`, which calls
`repaint()`: one synchronous paint and commit. Then `update()` schedules a second one. So
the dock draws far more often than the screen can show, and KWin has to accept every frame.
This, plus the 45 fps animation timer, explains why it never feels as smooth as macOS.

**CPU** (24→80 px, a 148×530 surface): 0.01% when idle, median 3% of one core while
hovering, peak 18%. That's cheap at this size, but the cost is per pixel × commits. A
horizontal dock at MDF sizes on 4K at 200% would have a surface around 30× larger *(calc)*.

**Memory** (private memory, `Pss_Anon`; RSS is mostly shared Qt and KDE libraries).
Measured with the same pinned apps and running windows, about 15 icons:
| Icon sizes | Scale | Private memory |
|---|---|---|
| 24 → 80 (old Crystal Dock setup) | 1× | **34 MB** |
| 36 → 160 (MDF's sizes) | 1× | **79 MB** |
| 36 → 160 (MDF's sizes) | 2× (4K at 200%, via `QT_SCALE_FACTOR=2`) | **240 MB** |

At 2× that's roughly 14 MB per icon, so MDF's 33 pinned apps plus running windows would be
around **half a gigabyte** for icon copies alone *(calc from measured)*. Cause: the per-size
icon cache (every whole-number size, pre-scaled).

**Auto-hide crash:** not reproduced. A normal start with intelligent auto-hide, on the left
and the bottom edge, with a maximized window, only asks for the screen edge after the
surface has its layer role. The fatal call must come from another path (the first-run
welcome dialog is the likely one). The edge object is still never destroyed.

## Prototype: Qt Quick zoom engine (now `src/dock/` in Quay)

A throwaway prototype was built to compare feel against Crystal Dock (2026-11-27). It's a
`QQuickView` on a layer-shell surface (right edge, Top layer, input limited to the dock),
with `Dock.qml` loaded from disk and reloaded live whenever it's saved.
- **Zoom:** a fisheye with cos² falloff. Each position is the integral of the
  magnification, so the point under the pointer stays fixed, icons can't overlap, and all
  geometry is sub-pixel. Zoom eases in over 120 ms and out over 220 ms (OutCubic).
- **Fade:** the whole dock rests at 50%, fades to solid in 150 ms, lingers 1 s, then fades
  back over 350 ms.
- **Icons:** rendered once at the largest size, then scaled on the GPU with mipmaps.
- **Also:** Mac-style separators, a two-bounce launch, tooltips, and launching through
  `kioclient exec` (Plasma's own launch path).

The user tried both side by side and said "i like it".

Measured on the same machine, same kind of hover session (about 30 s of hovering and sliding):
| | Crystal Dock (left) | Prototype (right) |
|---|---|---|
| Commit gap while moving | median **0.4 ms**, up to 292 commits/s | median **16.7 ms**: exactly the 60 Hz frame clock, never faster |
| Animation frames | about 22 ms (45 fps), timer-driven | 16.7 ms (60 fps), on the frame clock |
| Draws when nothing changes | no | no |
| CPU while hovering (busy seconds) | median 3%, p90 10%, max 18% | median 3%, p90 9%, max 12%, with about 3× the surface area |
| Private memory | 34 MB at 24→80, 240 MB at 36→160 @2× | 42 MB at start, 81 MB after use (then flat; heap, NVIDIA driver). Doesn't grow with zoom size |
| Surface size | 148×530, CPU-drawn | 344×662, GPU-drawn (EGL on an RTX 4000 Ada) |

Not in the prototype yet: running indicators, window list, right-click menu, previews,
badges and minimize target. Plasma's `org.kde.taskmanager` (TasksModel) and
`org.kde.pipewire` (PipeWireSourceItem) QML modules provide those.

## The shape of it

```
main.cc
 └─ MultiDockView ─────────── one DockPanel per configured dock (panel_N.conf)
     └─ DockPanel (QWidget, ~1,950 lines: layout, zoom, paint, input, menus, auto-hide)
         ├─ items_: vector<unique_ptr<DockItem>>
         │    DockItem ─ IconBasedDockItem ─ Program        (launcher + its windows)
         │                                 ├ ApplicationMenu (its own app menu)
         │                                 ├ Trash, DesktopSelector (pager)
         │                                 └ Clock, Volume, Wi-Fi, Battery, Keyboard, Version
         │             Separator
         ├─ MultiDockModel   (QSettings INI: appearance.conf + panel_N.conf, ~900-line header)
         │    └─ ApplicationMenuConfig (parses .desktop files itself, watches the folders)
         └─ WindowSystem     (static facade over Wayland protocols)
              ├─ KdeWindowManager   org_kde_plasma_window_management v16
              ├─ WlrWindowManager   zwlr_foreign_toplevel_management (other compositors)
              ├─ KdeAutoHideManager kde_screen_edge_manager_v1
              └─ LayerShellQt       the dock surface itself
DesktopEnv: KDE, LXQt, Hyprland, niri, sway, labwc, Wayfire, Budgie (wallpaper, defaults)
```

About 8,100 lines of C++ in total. Qt Widgets only: no QML and no KDE Frameworks. Wayland
protocol code is generated C, committed to the repo.

## How a frame happens

1. **The surface.** Each dock is one layer-shell surface, anchored to a screen edge and sized
   for the **fully zoomed** dock: the widest row plus the largest icon plus room for the
   tooltip. When the pointer isn't on it, `setMask()` trims the input region down to the
   resting dock, and the surface drops to the Bottom layer.
2. **Entering.** The first `mouseMoveEvent` inside the resting strip starts a zoom-in
   animation: **14 linear steps** on a `QTimer` every `32 - zoomingAnimationSpeed` ms
   (16–30 ms). That timer isn't tied to the display refresh.
3. **Following the pointer.** After that, every mouse move calls `updateLayout(x, y)`.
   Each icon's size is `parabolic(distance)`, an inverted parabola reaching out about 2.5
   icons. Positions are recalculated left to right. **No smoothing**: sizes jump straight
   to their new values on each event, in **whole pixels**.
4. **Painting.** `paintEvent` redraws the **entire** surface with QPainter on the CPU:
   background (`fillRoundedRect`), then the icons from right to left so zoomed icons
   overlap correctly, then the tooltip as outlined text inside the surface. Glass 3D draws
   into an off-screen image first and flips a strip of it for the reflection.
5. **Icons.** Each icon is **pre-scaled to every whole-number size** from min to max and
   kept in memory, so drawing is a plain pixmap copy. At MDF's sizes (36→160) at 200%
   scaling that's **about 22 MB per icon, roughly 650 MB for 30 icons** *(calc)*.
6. **Leaving.** A 14-step zoom-out, then the input region goes back to the resting strip
   after a fixed 500 ms.

## Feel and timing today

The small behaviours matter as much as features. Here's what Crystal Dock does now, taken
from the code:

| Behaviour | Crystal Dock now | Tunable? |
|---|---|---|
| Zoom in on enter | 14 linear steps × (32 − speed) ms: **224 ms** at the default, **308 ms** with your speed of 10 | speed only |
| Zoom while moving | instant, no easing, whole pixels | no |
| Zoom out on leave | same 14 linear steps | speed only |
| Delay before showing | none; it starts on the first move inside the strip | no |
| Delay before hiding | none in the dock. With KWin's screen edge, KWin decides | no |
| Intelligent auto-hide | hides **immediately** when a window overlaps | no |
| Show/hide motion | KWin's screen-edge show and hide; no slide of its own | no |
| Resting opacity and fade | **none**: the dock is always fully opaque | no |
| Linger after leaving | none (the input mask resets after a fixed 500 ms) | no |
| Tooltip | appears instantly, no fade | no |
| Launch bounce | 12 eased steps of 25 ms up and down, 32 px high | no |
| "Launching" highlight | 3 s | no |

For MDF parity, every row above should be a named setting with a Mac-like default:
show delay, hide delay, resting opacity, fade time, linger, slide time and curve, zoom
ramp and spring, preview delay, tooltip delay and fade. All of them should run on the
display's frame clock, not a fixed timer.

## Windows, apps and launching

- **Window list:** KDE's `org_kde_plasma_window_management` protocol, bound directly. That's
  why KWin requires a `.desktop` file that grants it (see POLISH.md).
- **Matching a window to an app:** its own heuristics over its own `.desktop` parser. It
  tries the app ID, the last dotted part of the ID, the command, `StartupWMClass` and the
  name, all lower-cased, plus special cases for Chrome, VirtualBox and QDBusViewer.
- **Launching:** `QProcess::startDetached()` on the `Exec=` line, after clearing
  `XDG_ACTIVATION_TOKEN`. It doesn't send startup notification, doesn't create a systemd app
  scope and doesn't use D-Bus activation. The right-click menu has no desktop actions (jump
  lists).
- **Click behaviour:** click cycles through the app's windows and minimizes them all at the
  end. Shift-click or middle-click opens a new instance. The wheel cycles windows.
- **Desktop calls** (logout and so on) run the `qdbus6` command instead of using Qt D-Bus.

## Settings

INI files in `~/.config/crystal-dock/KDE/`. Any appearance change throws away every item
and rebuilds the dock, which re-scales every icon at every size.

## Strengths worth keeping
- Small and readable, and the Wayland plumbing works on KWin today: layer surface, window
  list, screen-edge auto-hide, virtual desktops, activities.
- Handles multiple docks and multiple screens, and is the right shape for a dock: a
  transparent surface the size of the zoomed dock, with input clipped.
- GPL-3, so anything built from it stays GPL-3.

## Limits for an MDF-grade dock
- The zoom engine (whole pixels, timer steps, no easing or spring, full CPU repaint each
  frame) is why it doesn't feel like macOS, and it gets more expensive at 4K.
- The per-size icon cache trades memory for speed, and the memory gets large at 4K.
- It reimplements, more thinly, what Plasma already provides: app matching, launching and
  the task model.
- Missing outright: window previews, badges, blur, minimize target, stacks, jump lists.
- Auto-hide can crash the client (protocol error), and screen-edge objects leak.

## MDF vs Crystal Dock vs Plasma today

✅ has it · ⚠️ partly, or with caveats · ❌ missing · ❓ not checked yet

### Dock
| What MDF did for you | Crystal Dock | Plasma dock (icontasks) |
|---|---|---|
| Magnification 36→160 | ⚠️ rough, see above | ❌ no zoom |
| Bounce on launch | ✅ | ⚠️ launch feedback, no bounce |
| Running dots | ✅ (style-specific) | ✅ |
| Badge counts (Discord etc.) | ❌ | ✅ Unity LauncherEntry badges ❓ per app |
| Live window previews + peek | ❌ | ✅ PipeWire thumbnails, highlight window |
| Minimize into icon (genie) | ❌ geometry not sent | ✅ geometry sent; Magic Lamp is KWin's |
| Blurred background | ❌ flat colour | ✅ theme blur |
| Auto-hide with delay | ⚠️ crashes, no delay | ✅ auto-hide and dodge ❓ delay |
| Separators between icon groups (you had 5) | ⚠️ see below | ❌ none inside the task list; spacers only between widgets |
| Jump lists / desktop actions | ❌ | ✅ |
| No reflection (you had it off) | ✅ optional via style | ✅ |

**Separators in Crystal Dock today** (`view/separator.cc`): add a `separator` entry to the
launcher list. Each one takes half an icon's width and grows with the zoom.
- Glass styles draw **nothing**: you only see a gap.
- Flat 2D draws a **1 px line** in a lighter shade of the **background** colour, so with a
  fully transparent background (your setup) the line is invisible too.
- Metal 2D uses the border colour.
- The line isn't scaled for HiDPI, has no colour or width setting, and has no Mac-style
  short line with rounded ends.
- Separators are only placed among the pinned launchers; there isn't a separator between
  pinned apps and running-only apps.

### Bar
| What MDF did for you | Crystal Dock | Plasma top panel (panel 42 now) |
|---|---|---|
| Global app menu | ❌ | ✅ appmenu, ⚠️ not every app exports one |
| System tray | ❌ | ✅ |
| Control-centre toggles | ⚠️ own Wi-Fi/volume/battery icons | ⚠️ separate tray popups, no single panel |
| Search | ❌ | ✅ KRunner / Kickoff |
| Weather | ❌ | ✅ (already in your tray) |
| CPU / net / memory / GPU temp | ❌ | ✅ System Monitor widgets |
| Clock with seconds, custom format | ⚠️ own clock | ✅ Digital Clock options |
| Auto-hide after delay | n/a | ✅ auto-hide ❓ delay |

### Elsewhere
| What MDF did for you | Plasma / KWin |
|---|---|
| Window open/close animations | ✅ KWin effects (Scale, Glide, Fade, Fall Apart), plus our own **Blur Out** (`kwin/blurout/`): close blurs and fades like MDF, open sharpens in. The user liked it (2026-11-27) |
| Rounded screen corners | ❌ built in, third-party KWin effects exist ❓ |
| Dark mode at sunrise/sunset | ❓ Plasma 6.5+ day/night theme switching |

## The decision this sets up (not made yet)
1. **Evolve Crystal Dock:** keep its widget engine and fix it in place (sub-pixel layout,
   vsync-timed animation, an icon cache that doesn't grow with every size), then add
   previews, badges and blur through KDE protocols. Stays cross-desktop and stays close to
   upstream.
2. **New dock that borrows from it:** keep the layer-surface approach and the auto-hide and
   window-list know-how, and draw with **Qt Quick** (GPU, vsync, springs) on top of
   **Plasma's own libraries** (`libtaskmanager` for tasks, badges, previews and minimize
   geometry; `KWindowEffects` for blur; KIO for launching). KDE-only, but it starts with
   most of the right-hand column for free.
3. **For the bar:** Plasma already covers almost all of it. The open question is whether to
   style panel 42 into an MDF-look bar, or write a custom bar shell that hosts Plasma's
   tray and global menu.
