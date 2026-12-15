// Keeping Quay's layer-shell windows on screen. A window can lose its surface two ways, and
// Qt recovers from neither by itself:
//
//  - KWin closes a layer surface when its screen goes away, even for a moment (a monitor that
//    drops its HDMI link and comes back, which some do every few minutes). LayerShellQt then
//    hides the window, and it stays hidden. keepMapped() watches a window and maps it again.
//  - The GPU has no memory left for a new surface (EGL_BAD_ALLOC: a big model loaded on the
//    card, say). Qt logs "Could not create EGL surface" and the window stays blank for good.
//    watchSurfaceFailures() catches that message and maps Quay's visible layer windows again,
//    trying less often while it keeps failing.

#pragma once

#include <QString>

#include <functional>

class QWindow;

namespace surfaces {

// When `window` is hidden behind Quay's back, calls `remap` (on the main thread, after a
// moment) to show it again. `remap` can check the window is still wanted; a window Quay hides
// on purpose and shows again straight away is left alone.
void keepMapped(QWindow* window, const QString& name, std::function<void()> remap);

// Install once, after the application exists.
void watchSurfaceFailures();

// Maps every visible layer window again (what a surface failure does, for the test hook).
void remapLayerWindows();

}  // namespace surfaces
