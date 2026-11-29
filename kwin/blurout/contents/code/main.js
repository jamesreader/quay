/*
    Blur Out: windows blur and fade away when they close (like MyDockFinder), and
    sharpen into view when they open. Based on the structure of KWin's Scale effect.

    Opening is the exact reverse of closing: the window starts fully blurred, invisible
    and slightly large, and sharpens into place.

    Settings live in kwinrc, group [Effect-blurout] (Quay's settings window edits them):
      CloseDuration (ms, 380)      OpenDuration (ms, 320)
      CloseBlurRadius (px, 28)     OpenBlurRadius (px, 28)    (older: one BlurRadius for both)
      CloseScale (1.04)            OpenScale (1.04)
      CloseCurve (Linear)          OpenCurve (Linear)         how the blur progresses
      CloseFadeStart (0.2)         OpenFadeStart (0.2)        when the fade begins (0..1)
      Glow (0.0)                   brighten towards white as it dissolves (0..1)
      AnimateOpen (true)
      CloseStyle (blur)            OpenStyle (blur)
          blur: the classic look, blurred inside the window's rectangle (blurout.frag)
          soft: a gaussian-weighted blur that spreads past the edges, so the outline softens
                into a haze (blurout_soft.frag). The window is drawn larger to leave a rim
                for it, and the shader puts the content back at its own size.
    After changing them: qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.reconfigureEffect blurout

    SPDX-License-Identifier: GPL-2.0-or-later
*/

"use strict";

const blacklist = {
    // The logout screen and splash screen have their own effects.
    "ksmserver ksmserver": [],
    "ksmserver-logout-greeter ksmserver-logout-greeter": [],
    "ksplashqml ksplashqml": [],
    "spectacle org.kde.spectacle": ["region-editor"],
};

class BlurOutEffect {
    constructor() {
        this.shader = effect.addFragmentShader(Effect.MapTexture, "blurout.frag");
        this.softShader = effect.addFragmentShader(Effect.MapTexture, "blurout_soft.frag");
        effect.configChanged.connect(this.loadConfig.bind(this));
        effects.windowAdded.connect(this.onWindowAdded.bind(this));
        effects.windowClosed.connect(this.onWindowClosed.bind(this));
        effects.windowDataChanged.connect(this.onWindowDataChanged.bind(this));
        this.loadConfig();
    }

    static curve(name) {
        const c = QEasingCurve[name];
        return c === undefined ? QEasingCurve.Linear : c;
    }

    // Every key read here must be declared in contents/config/main.xml, or KWin hands back the
    // default instead of the user's setting.
    loadConfig() {
        const radius = effect.readConfig("BlurRadius", 28);
        this.closeDuration = animationTime(effect.readConfig("CloseDuration", 380));
        this.openDuration = animationTime(effect.readConfig("OpenDuration", 320));
        this.closeRadius = effect.readConfig("CloseBlurRadius", radius);
        this.openRadius = effect.readConfig("OpenBlurRadius", radius);
        this.closeScale = effect.readConfig("CloseScale", 1.04);
        this.openScale = effect.readConfig("OpenScale", 1.04);
        this.closeCurve = BlurOutEffect.curve(effect.readConfig("CloseCurve", "Linear"));
        this.openCurve = BlurOutEffect.curve(effect.readConfig("OpenCurve", "Linear"));
        this.closeFade = effect.readConfig("CloseFadeStart", 0.2);
        this.openFade = effect.readConfig("OpenFadeStart", 0.2);
        this.glow = effect.readConfig("Glow", 0.0);
        this.animateOpen = effect.readConfig("AnimateOpen", true);
        this.closeSoft = effect.readConfig("CloseStyle", "blur") === "soft";
        this.openSoft = effect.readConfig("OpenStyle", "blur") === "soft";
        effect.setUniform(this.shader, "uBlurRadius", this.closeRadius);
        effect.setUniform(this.shader, "uFadeStart", this.closeFade);
        effect.setUniform(this.shader, "uGlow", this.glow);
    }

    // Uniforms that stay put for the whole animation (per direction).
    static constant(uniform, value) {
        return { type: Effect.ShaderUniform, uniform: uniform, from: value, to: value };
    }

    // Soft edges: how much larger to draw the window so the blur has a rim of `radius` logical
    // px on every side to spread into (at least the radius in texture pixels at any scale).
    static margin(window, radius) {
        const g = window.expandedGeometry;
        const side = Math.max(1, Math.min(g ? g.width : window.width, g ? g.height : window.height));
        return 1 + 2 * radius / side;
    }

    static shouldAnimate(window) {
        const blacklistedTags = blacklist[window.windowClass];
        if (blacklistedTags && (blacklistedTags.length === 0 || blacklistedTags.includes(window.tag))) {
            return false;
        }
        if (window.popupWindow || window.outline || window.lockScreen) {
            return false;
        }
        if (!window.managed) {
            return false;
        }
        // Quay's notification popups have their own fade (the quaynotify effect).
        if (window.windowClass === "quay quay" && window.caption === "" && Math.round(window.width) === 408) {
            return false;
        }
        return window.normalWindow || window.dialog;
    }

    onWindowAdded(window) {
        if (!this.animateOpen || effects.hasActiveFullScreenEffect) {
            return;
        }
        if (!BlurOutEffect.shouldAnimate(window) || !window.visible) {
            return;
        }
        if (effect.isGrabbed(window, Effect.WindowAddedGrabRole)) {
            return;
        }
        const k = this.openSoft ? BlurOutEffect.margin(window, this.openRadius) : 1.0;
        window.blurInAnimation = animate({
            window: window,
            duration: this.openDuration,
            curve: QEasingCurve.Linear,
            fragmentShader: this.openSoft ? this.softShader : this.shader,
            animations: [
                { type: Effect.ShaderUniform, uniform: "uProgress", from: 1.0, to: 0.0, curve: this.openCurve },
                BlurOutEffect.constant("uBlurRadius", this.openRadius),
                BlurOutEffect.constant("uFadeStart", this.openFade),
                BlurOutEffect.constant("uGlow", this.glow),
                ...(this.openSoft ? [BlurOutEffect.constant("uMargin", k)] : []),
                { type: Effect.Scale, from: k * this.openScale, to: k, curve: QEasingCurve.OutQuad },
            ],
        });
    }

    onWindowClosed(window) {
        if (effects.hasActiveFullScreenEffect) {
            return;
        }
        if (!BlurOutEffect.shouldAnimate(window)) {
            return;
        }
        if (!window.visible || window.skipsCloseAnimation) {
            return;
        }
        if (effect.isGrabbed(window, Effect.WindowClosedGrabRole)) {
            return;
        }
        if (window.blurInAnimation) {
            cancel(window.blurInAnimation);
            delete window.blurInAnimation;
        }
        const k = this.closeSoft ? BlurOutEffect.margin(window, this.closeRadius) : 1.0;
        window.blurOutAnimation = animate({
            window: window,
            duration: this.closeDuration,
            curve: QEasingCurve.Linear,
            fragmentShader: this.closeSoft ? this.softShader : this.shader,
            animations: [
                { type: Effect.ShaderUniform, uniform: "uProgress", from: 0.0, to: 1.0, curve: this.closeCurve },
                BlurOutEffect.constant("uBlurRadius", this.closeRadius),
                BlurOutEffect.constant("uFadeStart", this.closeFade),
                BlurOutEffect.constant("uGlow", this.glow),
                ...(this.closeSoft ? [BlurOutEffect.constant("uMargin", k)] : []),
                { type: Effect.Scale, from: k, to: k * this.closeScale, curve: QEasingCurve.OutQuad },
            ],
        });
    }

    onWindowDataChanged(window, role) {
        if (role === Effect.WindowAddedGrabRole) {
            if (window.blurInAnimation && effect.isGrabbed(window, role)) {
                cancel(window.blurInAnimation);
                delete window.blurInAnimation;
            }
        } else if (role === Effect.WindowClosedGrabRole) {
            if (window.blurOutAnimation && effect.isGrabbed(window, role)) {
                cancel(window.blurOutAnimation);
                delete window.blurOutAnimation;
            }
        }
    }
}

new BlurOutEffect();
