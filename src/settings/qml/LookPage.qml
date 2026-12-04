import QtQuick
import org.kde.kirigamiaddons.formcard as FormCard
import "NoWheel.js" as NoWheel

FormCard.FormCardPage {
    title: "Look"

    FormCard.FormHeader { title: "Background" }
    FormCard.FormCard {
        Dropdown {
            id: bg
            text: "Dock background"
            model: [
                { text: "None", value: "none" },
                { text: "Glass (a tint)", value: "glass" },
                { text: "Frosted (blurs what's behind)", value: "frosted" },
                { text: "Glass shelf (3D, bottom edge)", value: "shelf" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, ["none", "glass", "frosted", "shelf"].indexOf(settings.background))
            onActivated: settings.background = currentValue
        }
        FormCard.FormDelegateSeparator { visible: settings.background === "glass" || settings.background === "frosted" }
        ColorRow {
            visible: settings.background === "glass" || settings.background === "frosted"
            text: "Tint"
            color: settings.backgroundColor
            onPicked: (c) => settings.backgroundColor = c
        }
        FormCard.FormDelegateSeparator { visible: settings.background === "glass" || settings.background === "frosted" }
        SliderRow {
            visible: settings.background === "glass" || settings.background === "frosted"
            text: "Corner radius"
            from: 0; to: 40
            unit: " px"
            value: settings.backgroundRadius
            defaultValue: settings.defaultBackgroundRadiusValue
            onMoved: (v) => settings.backgroundRadius = Math.round(v)
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormSwitchDelegate {
            text: "Reflections"
            description: "Mirror the icons in the floor beneath them (bottom edge). Lovely with the glass shelf."
            checked: settings.reflection
            onToggled: settings.reflection = checked
        }
        SliderRow {
            visible: settings.reflection
            text: "Reflection strength"
            from: 0.05; to: 1; stepSize: 0.05
            displayScale: 100; unit: "%"
            value: settings.reflectionOpacity
            defaultValue: settings.defaultReflectionOpacityValue
            onMoved: (v) => settings.reflectionOpacity = v
        }
    }

    FormCard.FormHeader { title: "Running indicator" }
    FormCard.FormCard {
        Dropdown {
            text: "Style"
            model: [
                { text: "A dot", value: "dot" },
                { text: "One dot per window (up to three)", value: "dots" },
                { text: "A line", value: "line" },
                { text: "A glow on the floor", value: "glow" },
                { text: "None", value: "none" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, ["dot", "dots", "line", "glow", "none"].indexOf(settings.indicatorStyle))
            onActivated: settings.indicatorStyle = currentValue
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Size"
            description: "0 hides the indicators."
            from: 0; to: 12; stepSize: 0.5; decimals: 1
            unit: " px"
            value: settings.dotSize
            defaultValue: settings.defaultDotSizeValue
            onMoved: (v) => settings.dotSize = v
        }
        FormCard.FormDelegateSeparator {}
        ColorRow {
            text: "Colour"
            color: settings.dotColor
            onPicked: (c) => settings.dotColor = c
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormSwitchDelegate {
            text: "Make the focused app's stand out"
            checked: settings.activeIndicator
            onToggled: settings.activeIndicator = checked
        }
        ColorRow {
            visible: settings.activeIndicator
            text: "Focused app's colour"
            color: settings.activeColor
            onPicked: (c) => settings.activeColor = c
        }
    }

    FormCard.FormHeader { title: "Separators" }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: "Separate open apps that aren't pinned"
            description: "Adds a line between your pinned apps and anything else that's open, like macOS."
            checked: settings.autoSeparator
            onToggled: settings.autoSeparator = checked
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Separator width"
            from: 4; to: 48
            unit: " px"
            value: settings.separatorWidth
            defaultValue: settings.defaultSeparatorWidthValue
            onMoved: (v) => settings.separatorWidth = Math.round(v)
        }
        FormCard.FormDelegateSeparator {}
        ColorRow {
            text: "Separator colour"
            color: settings.separatorColor
            onPicked: (c) => settings.separatorColor = c
        }
    }

    FormCard.FormHeader { title: "Names" }
    FormCard.FormCard {
        Dropdown {
            text: "Label style"
            model: [
                { text: "Pill with a pointer", value: "pill" },
                { text: "Plain", value: "plain" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: settings.labelStyle === "plain" ? 1 : 0
            onActivated: settings.labelStyle = currentValue
        }
    }

    FormCard.FormHeader { title: "Launchpad" }
    FormCard.FormCard {
        FormCard.FormSpinBoxDelegate {
            Component.onCompleted: NoWheel.off(this)   // the wheel scrolls the page instead
            label: "Icon size (px)"
            from: 32; to: 192; stepSize: 8
            value: settings.launchpadIconSize
            onValueChanged: settings.launchpadIconSize = value
        }
    }

    FormCard.FormHeader { title: "Screen corners" }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: "Round the screen corners"
            description: "Black corners drawn above everything, like a Mac's display. Clicks go through."
            checked: settings.roundedCorners
            onToggled: settings.roundedCorners = checked
        }
        SliderRow {
            enabled: settings.roundedCorners
            text: "Radius"
            from: 2; to: 48; stepSize: 1
            unit: " px"
            value: settings.cornerRadius
            defaultValue: settings.defaultCornerRadiusValue
            onMoved: (v) => settings.cornerRadius = Math.round(v)
        }
        Dropdown {
            enabled: settings.roundedCorners
            text: "On"
            model: [ { text: "Every screen", value: "all" }, { text: "The main screen only", value: "main" } ]
            textRole: "text"
            valueRole: "value"
            currentIndex: settings.cornerScreens === "main" ? 1 : 0
            onActivated: settings.cornerScreens = currentValue
        }
    }
}
