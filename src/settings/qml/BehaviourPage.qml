import QtQuick
import org.kde.kirigamiaddons.formcard as FormCard

FormCard.FormCardPage {
    title: "Behaviour"

    FormCard.FormHeader { title: "Resting translucency" }
    FormCard.FormCard {
        SliderRow {
            text: "Opacity while not in use"
            description: "The whole dock, icons included. 100% turns the fade off."
            from: 0.05; to: 1; stepSize: 0.05
            displayScale: 100; unit: "%"
            value: settings.restOpacity
            defaultValue: settings.defaultRestOpacityValue
            onMoved: (v) => settings.restOpacity = v
        }
        FormCard.FormDelegateSeparator {}
        PairRow {
            firstText: "Fade in"
            secondText: "Fade out"
            from: 0; to: 2000; stepSize: 10
            zeroText: "instant"
            firstValue: settings.fadeInMs
            secondValue: settings.fadeOutMs
            firstDefault: settings.defaultFadeInMsValue
            secondDefault: settings.defaultFadeOutMsValue
            linked: settings.linkFade
            onFirstMoved: (v) => settings.fadeInMs = Math.round(v)
            onSecondMoved: (v) => settings.fadeOutMs = Math.round(v)
            onLinkToggled: (on) => settings.linkFade = on
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Stay solid after the pointer leaves"
            from: 0; to: 5000; stepSize: 50
            unit: " ms"
            value: settings.lingerMs
            defaultValue: settings.defaultLingerMsValue
            onMoved: (v) => settings.lingerMs = Math.round(v)
        }
    }

    FormCard.FormHeader { title: "Icons" }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: "Lock icons"
            description: "Stops icons being dragged to a new place or off the dock. Also on the dock's right-click menu."
            checked: settings.lockIcons
            onToggled: settings.lockIcons = checked
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormSwitchDelegate {
            text: "Darken an icon while it's pressed"
            checked: settings.clickDarken
            onToggled: settings.clickDarken = checked
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Rearranging speed"
            description: "How long icons take to glide to a new place when you drag, add or remove things. 0 jumps."
            from: 0; to: 800; stepSize: 10
            unit: " ms"
            zeroText: "instant"
            value: settings.rearrangeMs
            defaultValue: settings.defaultRearrangeMsValue
            onMoved: (v) => settings.rearrangeMs = Math.round(v)
        }
    }

    FormCard.FormHeader { title: "Names and popups" }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: "Show names while magnified"
            checked: settings.showTooltips
            onToggled: settings.showTooltips = checked
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Name fade"
            enabled: settings.showTooltips
            from: 0; to: 500; stepSize: 10
            unit: " ms"
            value: settings.tooltipFadeMs
            defaultValue: settings.defaultTooltipFadeMsValue
            onMoved: (v) => settings.tooltipFadeMs = Math.round(v)
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Hover before the calendar or weather pops up"
            from: 0; to: 2000; stepSize: 50
            unit: " ms"
            zeroText: "at once"
            value: settings.popupDelayMs
            defaultValue: settings.defaultPopupDelayMsValue
            onMoved: (v) => settings.popupDelayMs = Math.round(v)
        }
    }

    FormCard.FormHeader { title: "Right-click menu" }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: "Log Out, Restart and Shut Down"
            description: "At the bottom of the dock's right-click menus, not just the top bar's."
            checked: settings.menuSessionActions
            onToggled: settings.menuSessionActions = checked
        }
    }

    FormCard.FormHeader { title: "Window previews" }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: "Show live previews of an app's windows"
            description: "Hover a running app's icon. Click a preview to switch to that window; × closes it."
            checked: settings.previewsEnabled
            onToggled: settings.previewsEnabled = checked
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            enabled: settings.previewsEnabled
            text: "Hover before they appear"
            from: 0; to: 2000; stepSize: 50
            unit: " ms"
            zeroText: "at once"
            value: settings.previewDelayMs
            defaultValue: settings.defaultPreviewDelayMsValue
            onMoved: (v) => settings.previewDelayMs = Math.round(v)
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            enabled: settings.previewsEnabled
            text: "Preview width"
            from: 140; to: 600; stepSize: 10
            unit: " px"
            value: settings.previewWidth
            defaultValue: settings.defaultPreviewWidthValue
            onMoved: (v) => settings.previewWidth = Math.round(v)
        }
    }

    FormCard.FormHeader { title: "Sound" }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: "Play sounds"
            description: "When the trash is emptied or files go in it."
            checked: settings.sounds
            onToggled: settings.sounds = checked
        }
    }
}
