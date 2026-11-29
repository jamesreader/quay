/*
    Quay Bar Fade: the blur gradient behind Quay's top bar in its "fade" style.

    KWin's blur covers a window's blur region at full strength, but it fades with the window's
    opacity. So in the fade style the bar sits on thin full-width strips, each blurred all over
    (Bar.qml, "bands"), and this effect gives each strip an opacity that falls from 1 at the
    screen edge to 0 at the bar's bottom edge: the blur clears smoothly towards the desktop.

    Which windows: Quay's layer-shell windows are normal windows to KWin with class "quay quay"
    and no caption; the strips are at most BandHeight tall and as wide as the screen.

    Settings in kwinrc, group [Effect-quaybarfade] (Quay writes them):
      BarHeight (30)  BandHeight (2)  Curve (1.0: linear; above 1 clears sooner)

    SPDX-License-Identifier: GPL-2.0-or-later
*/

"use strict";

class QuayBarFadeEffect {
    constructor() {
        effect.configChanged.connect(() => {
            this.loadConfig();
            this.applyAll();
        });
        effects.windowAdded.connect(this.apply.bind(this));
        this.loadConfig();
        this.applyAll();
    }

    loadConfig() {
        this.barHeight = Math.max(1, effect.readConfig("BarHeight", 30));
        this.bandHeight = effect.readConfig("BandHeight", 2);
        this.curve = effect.readConfig("Curve", 1.0);
    }

    isBand(window) {
        return window.windowClass === "quay quay" && window.caption === ""
            && window.height <= this.bandHeight + 0.5 && window.width >= 400;
    }

    apply(window) {
        if (!this.isBand(window)) {
            return;
        }
        if (window.quayBarFade !== undefined) {
            cancel(window.quayBarFade);
            delete window.quayBarFade;
        }
        const top = window.screen ? window.screen.geometry.y : 0;
        const middle = window.y - top + window.height / 2;
        const t = Math.max(0, Math.min(1, middle / this.barHeight));
        const opacity = Math.pow(1 - t, this.curve);
        window.quayBarFade = set({
            window: window,
            duration: 1,
            animations: [{ type: Effect.Opacity, from: opacity, to: opacity }],
        });
    }

    applyAll() {
        for (const window of effects.stackingOrder) {
            this.apply(window);
        }
    }
}

new QuayBarFadeEffect();
