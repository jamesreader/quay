import QtQuick
import org.kde.kirigamiaddons.formcard as FormCard

FormCard.FormCardPage {
    title: "Hiding"

    readonly property bool hiding: settings.autoHide !== "off"

    FormCard.FormHeader { title: "When the dock hides" }
    FormCard.FormCard {
        FormCard.FormComboBoxDelegate {
            text: "Hide the dock"
            description: "Push the pointer against the screen edge to bring it back."
            model: [
                { text: "Never", value: "off" },
                { text: "Always, when you're not using it", value: "always" },
                { text: "When a window overlaps it", value: "dodge" },
                { text: "When the focused window overlaps it", value: "dodge-active" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, ["off", "always", "dodge", "dodge-active"].indexOf(settings.autoHide))
            onActivated: settings.autoHide = currentValue
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormSwitchDelegate {
            text: "Show it while an app launches or asks for attention"
            enabled: hiding
            checked: settings.revealOnAttention
            onToggled: settings.revealOnAttention = checked
        }
    }

    FormCard.FormHeader { title: "Timing" }
    FormCard.FormCard {
        enabled: hiding
        PairRow {
            firstText: settings.hideStyle === "ghost" ? "Wait while hovering before it shows" : "Wait at the edge before it shows"
            secondText: "Wait after you leave before it hides"
            description: settings.hideStyle === "ghost"
                         ? "How long the pointer rests on the ghost before it fades back to solid. 0 is at once."
                         : "No glow, no guessing: the pointer just has to rest on the edge this long. 0 shows it the moment you touch the edge."
            from: 0; to: 3000; stepSize: 50
            zeroText: "at once"
            firstValue: settings.showDelayMs
            secondValue: settings.hideDelayMs
            firstDefault: settings.defaultShowDelayMsValue
            secondDefault: settings.defaultHideDelayMsValue
            linked: settings.linkDelays
            onFirstMoved: (v) => settings.showDelayMs = Math.round(v)
            onSecondMoved: (v) => settings.hideDelayMs = Math.round(v)
            onLinkToggled: (on) => settings.linkDelays = on
        }
    }

    FormCard.FormHeader { title: "Animation" }
    FormCard.FormCard {
        enabled: hiding
        FormCard.FormComboBoxDelegate {
            text: "How it goes"
            description: settings.hideStyle === "ghost"
                         ? "It stays where it is, faded right down; hover it and it fades back to solid."
                         : settings.hideStyle === "shrink" ? "It sinks into the edge and pops back out." : ""
            model: [
                { text: "Slide away", value: "slide" },
                { text: "Fade away", value: "fade" },
                { text: "Slide and fade", value: "slide-fade" },
                { text: "Fade to a ghost (stays put)", value: "ghost" },
                { text: "Shrink into the edge", value: "shrink" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, ["slide", "fade", "slide-fade", "ghost", "shrink"].indexOf(settings.hideStyle))
            onActivated: settings.hideStyle = currentValue
        }
        FormCard.FormDelegateSeparator { visible: settings.hideStyle === "ghost" }
        SliderRow {
            visible: settings.hideStyle === "ghost"
            text: "How visible the ghost is"
            description: "0% hides it completely (but it still comes back when you hover where it was)."
            from: 0; to: 0.9; stepSize: 0.05
            displayScale: 100; unit: "%"
            value: settings.ghostOpacity
            defaultValue: settings.defaultGhostOpacityValue
            onMoved: (v) => settings.ghostOpacity = v
        }
        FormCard.FormDelegateSeparator {}
        PairRow {
            firstText: settings.hideStyle === "ghost" ? "Fading back to solid" : "Coming in"
            secondText: settings.hideStyle === "ghost" ? "Fading to the ghost" : "Going away"
            from: 0; to: 1500; stepSize: 10
            zeroText: "instant"
            firstValue: settings.slideInMs
            secondValue: settings.slideOutMs
            firstDefault: settings.defaultSlideInMsValue
            secondDefault: settings.defaultSlideOutMsValue
            linked: settings.linkSlide
            onFirstMoved: (v) => settings.slideInMs = Math.round(v)
            onSecondMoved: (v) => settings.slideOutMs = Math.round(v)
            onLinkToggled: (on) => settings.linkSlide = on
        }
        FormCard.FormDelegateSeparator {}
        CurvePair {
            firstText: "Curve coming in"
            secondText: "Curve going away"
            firstValue: settings.slideInCurve
            secondValue: settings.slideOutCurve
            onFirstPicked: (v) => settings.slideInCurve = v
            onSecondPicked: (v) => settings.slideOutCurve = v
        }
    }

    FormCard.FormHeader { title: "The edge" }
    FormCard.FormCard {
        enabled: hiding
        FormCard.FormComboBoxDelegate {
            text: "Reveal it from"
            model: [
                { text: "Only the part of the edge where the dock is", value: "dock" },
                { text: "Anywhere along its edge", value: "edge" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: settings.revealZone === "edge" ? 1 : 0
            onActivated: settings.revealZone = currentValue
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Edge strip"
            description: "How close to the edge counts. Thicker is easier to hit; thinner steals fewer clicks from windows behind it."
            from: 1; to: 16
            unit: " px"
            value: settings.edgeTriggerPx
            defaultValue: settings.defaultEdgeTriggerPxValue
            onMoved: (v) => settings.edgeTriggerPx = Math.round(v)
        }
    }

    FormCard.FormCard {
        visible: hiding && settings.reserveSpace
        FormCard.FormTextDelegate {
            text: "While the dock hides itself, windows can use the whole screen (\"Keep windows clear of the dock\" is paused)."
            textItem.wrapMode: Text.Wrap
        }
    }
}
