import QtQuick
import org.kde.kirigamiaddons.formcard as FormCard

FormCard.FormCardPage {
    id: page
    title: "Animations"

    // KWin's effect settings live in kwinrc and aren't change-notified, so the page keeps
    // its own copy and writes through (KWin reloads the effect a moment later).
    readonly property var bo: kwin.blurOutDefaults()
    function blurValue(key) {
        const radius = kwin.value("Effect-blurout", "BlurRadius", bo.CloseBlurRadius);
        const fallback = key.endsWith("BlurRadius") ? radius : bo[key];
        return kwin.value("Effect-blurout", key, fallback);
    }
    property real closeMs: blurValue("CloseDuration")
    property real openMs: blurValue("OpenDuration")
    property real closeRadius: blurValue("CloseBlurRadius")
    property real openRadius: blurValue("OpenBlurRadius")
    property real closeScale: blurValue("CloseScale")
    property real openScale: blurValue("OpenScale")
    property string closeCurve: blurValue("CloseCurve")
    property string openCurve: blurValue("OpenCurve")
    property real closeFade: blurValue("CloseFadeStart")
    property real openFade: blurValue("OpenFadeStart")
    property real glow: blurValue("Glow")
    property bool animateOpen: blurValue("AnimateOpen")
    property string closeStyle: blurValue("CloseStyle")
    property string openStyle: blurValue("OpenStyle")
    property real lampMs: {
        const v = kwin.value("Effect-magiclamp", "AnimationDuration", 0);
        return v > 0 ? v : 250;
    }
    function setBlur(key, value) {
        kwin.setValue("Effect-blurout", key, value, "blurout");
    }
    // Presets change these too, so re-read when KWin's settings change.
    Connections {
        target: kwin
        function onChanged() {
            page.closeMs = page.blurValue("CloseDuration");
            page.openMs = page.blurValue("OpenDuration");
            page.closeRadius = page.blurValue("CloseBlurRadius");
            page.openRadius = page.blurValue("OpenBlurRadius");
            page.closeScale = page.blurValue("CloseScale");
            page.openScale = page.blurValue("OpenScale");
            page.closeCurve = page.blurValue("CloseCurve");
            page.openCurve = page.blurValue("OpenCurve");
            page.closeFade = page.blurValue("CloseFadeStart");
            page.openFade = page.blurValue("OpenFadeStart");
            page.glow = page.blurValue("Glow");
            page.animateOpen = page.blurValue("AnimateOpen");
            page.closeStyle = page.blurValue("CloseStyle");
            page.openStyle = page.blurValue("OpenStyle");
            const v = kwin.value("Effect-magiclamp", "AnimationDuration", 0);
            page.lampMs = v > 0 ? v : 250;
        }
    }

    FormCard.FormHeader { title: "Dock magnification" }
    FormCard.FormCard {
        FormCard.FormButtonDelegate {
            icon.name: "zoom-in"
            text: "Magnify and settle speeds are on the Magnification page"
            onClicked: applicationWindow().showPage("Magnification")
        }
    }

    FormCard.FormHeader { title: "Launch bounce" }
    FormCard.FormCard {
        SliderRow {
            text: "Height"
            from: 0; to: 1.5; stepSize: 0.05
            displayScale: 100; unit: "% of the icon"
            value: settings.bounceHeight
            defaultValue: settings.defaultBounceHeightValue
            onMoved: (v) => settings.bounceHeight = v
        }
        FormCard.FormDelegateSeparator {}
        PairRow {
            firstText: "Rise"
            secondText: "Fall"
            from: 100; to: 800; stepSize: 10
            firstValue: settings.bounceUpMs
            secondValue: settings.bounceDownMs
            firstDefault: settings.defaultBounceUpMsValue
            secondDefault: settings.defaultBounceDownMsValue
            linked: settings.linkBounce
            onFirstMoved: (v) => settings.bounceUpMs = Math.round(v)
            onSecondMoved: (v) => settings.bounceDownMs = Math.round(v)
            onLinkToggled: (on) => settings.linkBounce = on
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "At least this many hops"
            description: "After that it keeps bouncing until the app's window appears."
            from: 0; to: 6
            value: settings.launchBounces
            defaultValue: settings.defaultLaunchBouncesValue
            onMoved: (v) => settings.launchBounces = Math.round(v)
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Give up after"
            from: 2000; to: 60000; stepSize: 1000
            displayScale: 0.001; unit: " s"
            value: settings.launchTimeoutMs
            defaultValue: settings.defaultLaunchTimeoutMsValue
            onMoved: (v) => settings.launchTimeoutMs = Math.round(v)
        }
    }

    FormCard.FormHeader { title: "Blur Out: windows opening and closing (KWin)" }
    FormCard.FormCard {
        FormCard.FormTextDelegate {
            text: "This is a KWin effect, so it applies to every window on the desktop. Link a pair to keep opening and closing the same."
            textItem.wrapMode: Text.Wrap
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormSwitchDelegate {
            text: "Sharpen windows into view as they open"
            checked: page.animateOpen
            onToggled: { page.animateOpen = checked; page.setBlur("AnimateOpen", checked); }
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormComboBoxDelegate {
            readonly property var choices: [
                { text: "Classic: blurs inside the window", value: "blur" },
                { text: "Soft edges: the outline melts into a haze", value: "soft" }
            ]
            text: "Closing blur"
            description: "Soft edges uses a gaussian blur that spreads past the window's edges as it dissolves."
            model: choices
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, choices.findIndex(c => c.value === page.closeStyle))
            onActivated: { page.closeStyle = currentValue; page.setBlur("CloseStyle", currentValue); }
        }
        FormCard.FormComboBoxDelegate {
            readonly property var choices: [
                { text: "Classic: sharpens inside the window", value: "blur" },
                { text: "Soft edges: condenses out of a haze", value: "soft" }
            ]
            enabled: page.animateOpen
            text: "Opening blur"
            model: choices
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, choices.findIndex(c => c.value === page.openStyle))
            onActivated: { page.openStyle = currentValue; page.setBlur("OpenStyle", currentValue); }
        }
        FormCard.FormDelegateSeparator {}
        PairRow {
            firstText: "Closing takes"
            secondText: "Opening takes"
            from: 50; to: 5000; stepSize: 10
            firstValue: page.closeMs
            secondValue: page.openMs
            firstDefault: page.bo.CloseDuration
            secondDefault: page.bo.OpenDuration
            linked: settings.linkBlurDuration
            onFirstMoved: (v) => { page.closeMs = Math.round(v); page.setBlur("CloseDuration", page.closeMs); }
            onSecondMoved: (v) => { page.openMs = Math.round(v); page.setBlur("OpenDuration", page.openMs); }
            onLinkToggled: (on) => settings.linkBlurDuration = on
        }
        FormCard.FormDelegateSeparator {}
        PairRow {
            firstText: "Blur when closing"
            secondText: "Blur when opening"
            description: "How far the window smears at its blurriest. 0 is a plain fade."
            from: 0; to: 96; stepSize: 1
            unit: " px"
            firstValue: page.closeRadius
            secondValue: page.openRadius
            firstDefault: page.bo.CloseBlurRadius
            secondDefault: page.bo.OpenBlurRadius
            linked: settings.linkBlurRadius
            onFirstMoved: (v) => { page.closeRadius = Math.round(v); page.setBlur("CloseBlurRadius", page.closeRadius); }
            onSecondMoved: (v) => { page.openRadius = Math.round(v); page.setBlur("OpenBlurRadius", page.openRadius); }
            onLinkToggled: (on) => settings.linkBlurRadius = on
        }
        FormCard.FormDelegateSeparator {}
        PairRow {
            firstText: "Grows to, as it closes"
            secondText: "Starts at, as it opens"
            from: 0.85; to: 1.2; stepSize: 0.01
            displayScale: 100; unit: "%"
            firstValue: page.closeScale
            secondValue: page.openScale
            firstDefault: page.bo.CloseScale
            secondDefault: page.bo.OpenScale
            linked: settings.linkBlurScale
            onFirstMoved: (v) => { page.closeScale = v; page.setBlur("CloseScale", v); }
            onSecondMoved: (v) => { page.openScale = v; page.setBlur("OpenScale", v); }
            onLinkToggled: (on) => settings.linkBlurScale = on
        }
        FormCard.FormDelegateSeparator {}
        CurvePair {
            firstText: "Closing curve"
            secondText: "Opening curve"
            linkable: true
            linked: settings.linkBlurCurve
            firstValue: page.closeCurve
            secondValue: page.openCurve
            onFirstPicked: (v) => { page.closeCurve = v; page.setBlur("CloseCurve", v); }
            onSecondPicked: (v) => { page.openCurve = v; page.setBlur("OpenCurve", v); }
            onLinkToggled: (on) => settings.linkBlurCurve = on
        }
        FormCard.FormDelegateSeparator {}
        PairRow {
            firstText: "Closing: start fading at"
            secondText: "Opening: fully visible from"
            description: "When the fade begins, as a share of the animation. Later means more blur before it disappears."
            from: 0; to: 0.9; stepSize: 0.05
            displayScale: 100; unit: "%"
            firstValue: page.closeFade
            secondValue: page.openFade
            firstDefault: page.bo.CloseFadeStart
            secondDefault: page.bo.OpenFadeStart
            linked: settings.linkBlurFade
            onFirstMoved: (v) => { page.closeFade = v; page.setBlur("CloseFadeStart", v); }
            onSecondMoved: (v) => { page.openFade = v; page.setBlur("OpenFadeStart", v); }
            onLinkToggled: (on) => settings.linkBlurFade = on
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Glow as it dissolves"
            description: "Windows brighten towards white as they blur. A showboat touch."
            from: 0; to: 1; stepSize: 0.05
            displayScale: 100; unit: "%"
            value: page.glow
            defaultValue: page.bo.Glow
            onMoved: (v) => { page.glow = v; page.setBlur("Glow", v); }
        }
    }

    FormCard.FormHeader { title: "Magic Lamp: minimizing into the dock (KWin)" }
    FormCard.FormCard {
        SliderRow {
            text: "Minimize and restore take"
            from: 100; to: 2000; stepSize: 10
            unit: " ms"
            value: page.lampMs
            defaultValue: 250
            onMoved: (v) => {
                page.lampMs = Math.round(v);
                kwin.setValue("Effect-magiclamp", "AnimationDuration", page.lampMs, "magiclamp");
            }
        }
    }
}
