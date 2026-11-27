import QtQuick
import org.kde.kirigamiaddons.formcard as FormCard

FormCard.FormCardPage {
    title: "Dock"

    FormCard.FormHeader { title: "Position" }
    FormCard.FormCard {
        FormCard.FormComboBoxDelegate {
            readonly property var choices: [{ label: "Main screen (follows KDE's main display)", name: "primary" }].concat(bridge.screenList())
            text: "Screen"
            model: choices
            textRole: "label"
            valueRole: "name"
            currentIndex: Math.max(0, choices.findIndex(c => c.name === settings.dockScreen))
            onActivated: settings.dockScreen = currentValue
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormComboBoxDelegate {
            text: "Screen edge"
            description: "The dock runs along this edge of the screen."
            model: [
                { text: "Left", value: "left" },
                { text: "Right", value: "right" },
                { text: "Bottom", value: "bottom" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, ["left", "right", "bottom"].indexOf(settings.edge))
            onActivated: settings.edge = currentValue
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormSwitchDelegate {
            text: "Keep windows clear of the dock"
            description: "Maximized windows stop where the resting dock begins, like macOS. Needs the offset at 0."
            checked: settings.reserveSpace
            onToggled: settings.reserveSpace = checked
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Offset along the edge"
            description: "Moves the dock away from the centre of its edge. Negative is up or left."
            from: -600; to: 600; stepSize: 10
            value: settings.offset
            defaultValue: settings.defaultOffsetValue
            unit: " px"
            onMoved: (v) => settings.offset = Math.round(v)
        }
    }

    FormCard.FormHeader { title: "Size" }
    FormCard.FormCard {
        SliderRow {
            text: "Icon size"
            from: 16; to: 128
            value: settings.iconSize
            defaultValue: settings.defaultIconSizeValue
            unit: " px"
            onMoved: (v) => settings.iconSize = Math.round(v)
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormButtonDelegate {
            icon.name: "zoom-in"
            text: "Magnification settings"
            onClicked: applicationWindow().showPage("Magnification")
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Spacing between icons"
            from: 0; to: 32
            value: settings.spacing
            defaultValue: settings.defaultSpacingValue
            unit: " px"
            onMoved: (v) => settings.spacing = Math.round(v)
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Space between the icons and the screen edge"
            description: "MyDockFinder keeps its icons close to the edge. -1 means the same as Padding."
            from: -1; to: 32
            unit: " px"
            zeroText: "none"
            value: settings.edgeGap
            defaultValue: settings.defaultEdgeGapValue
            onMoved: (v) => settings.edgeGap = Math.round(v)
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Running dots: distance from the screen edge"
            description: "0 puts them right on the edge, like MyDockFinder. -1 centres them between the icons and the edge."
            from: -1; to: 24
            unit: " px"
            zeroText: "on the edge"
            value: settings.indicatorEdgeGap
            defaultValue: settings.defaultIndicatorEdgeGapValue
            onMoved: (v) => settings.indicatorEdgeGap = Math.round(v)
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Padding"
            description: "Space between the icons and the dock's edges. The running dots sit in it."
            from: 4; to: 32
            value: settings.padding
            defaultValue: settings.defaultPaddingValue
            unit: " px"
            onMoved: (v) => settings.padding = Math.round(v)
        }
    }
}
