/*
    Quay Notification Fade: fades Quay's notification popups out when they close.

    A window can't fade its own KWin blur (the blur is drawn behind it at full strength), but
    an effect can fade the whole window, and KWin's blur fades with it. So in Quay's "acrylic"
    notification style the popup closes when its countdown runs out and this effect fades the
    last frame away slowly. A popup closed with the pointer on it (✕, a button, a click) goes
    quickly instead.

    Which windows: Quay's layer-shell popups are normal windows to KWin with class "quay quay"
    and no caption; notification popups are exactly NotificationWidth wide
    (NotificationPopup.qml: a 372 px card and 18 px of shadow room on each side).

    Settings in kwinrc, group [Effect-quaynotify] (Quay writes them):
      FadeMs (2500)  QuickMs (160)  NotificationWidth (408)

    SPDX-License-Identifier: GPL-2.0-or-later
*/

"use strict";

class QuayNotifyEffect {
    constructor() {
        effect.configChanged.connect(this.loadConfig.bind(this));
        effects.windowAdded.connect(this.onWindowAdded.bind(this));
        effects.windowClosed.connect(this.onWindowClosed.bind(this));
        this.loadConfig();
    }

    loadConfig() {
        this.fadeMs = effect.readConfig("FadeMs", 2500);
        this.quickMs = effect.readConfig("QuickMs", 160);
        this.width = effect.readConfig("NotificationWidth", 408);
    }

    isNotification(window) {
        return window.windowClass === "quay quay" && window.normalWindow && window.caption === ""
            && Math.round(window.width) === this.width;
    }

    // Quay animates the opening itself; keep other open effects off it.
    onWindowAdded(window) {
        if (this.isNotification(window)) {
            effect.grab(window, Effect.WindowAddedGrabRole);
        }
    }

    onWindowClosed(window) {
        if (!this.isNotification(window) || !window.visible) {
            return;
        }
        effect.grab(window, Effect.WindowClosedGrabRole);
        const c = effects.cursorPos;
        const under = c.x >= window.x && c.x < window.x + window.width
            && c.y >= window.y && c.y < window.y + window.height;
        animate({
            window: window,
            duration: under ? this.quickMs : this.fadeMs,
            curve: QEasingCurve.InOutSine,
            animations: [{ type: Effect.Opacity, from: 1.0, to: 0.0 }],
        });
    }
}

new QuayNotifyEffect();
