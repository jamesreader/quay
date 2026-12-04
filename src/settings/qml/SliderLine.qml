import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "NoWheel.js" as NoWheel

// A label, the current value, a reset button (when it differs from the default) and a
// continuous slider. Reports changes while dragging, so the dock follows live.
ColumnLayout {
    id: line

    property string text
    property real from: 0
    property real to: 100
    property real stepSize: 1
    property real value: 0
    property string unit: ""
    property real displayScale: 1   // e.g. 100 shows 0.5 as "50"
    property int decimals: 0
    property string description: ""
    property real defaultValue: NaN
    property string zeroText: ""    // shown instead of "0 ms" and the like
    signal moved(real value)

    spacing: Kirigami.Units.smallSpacing

    RowLayout {
        Layout.fillWidth: true
        Controls.Label {
            Layout.fillWidth: true
            text: line.text
            elide: Text.ElideRight
        }
        Controls.ToolButton {
            visible: !isNaN(line.defaultValue) && Math.abs(line.value - line.defaultValue) > line.stepSize / 2
            icon.name: "edit-undo"
            display: Controls.AbstractButton.IconOnly
            text: "Reset to default"
            Controls.ToolTip.text: text + " (" + (line.defaultValue * line.displayScale).toFixed(line.decimals) + line.unit + ")"
            Controls.ToolTip.visible: hovered
            onClicked: line.moved(line.defaultValue)
        }
        Controls.Label {
            text: line.zeroText !== "" && line.value === 0 ? line.zeroText
                  : (line.value * line.displayScale).toFixed(line.decimals) + line.unit
            color: Kirigami.Theme.disabledTextColor
            font.features: { "tnum": 1 }
        }
    }

    Controls.Slider {
        id: slider
        Component.onCompleted: NoWheel.off(slider)   // the wheel scrolls the page instead
        Layout.fillWidth: true
        from: line.from
        to: line.to
        stepSize: 0   // continuous: no tick marks; the value is snapped below
        onMoved: line.moved(line.stepSize > 0
                            ? Math.round((value - line.from) / line.stepSize) * line.stepSize + line.from
                            : value)
        Binding on value {
            value: line.value
            when: !slider.pressed
        }
    }

    Controls.Label {
        Layout.fillWidth: true
        visible: line.description !== ""
        text: line.description
        wrapMode: Text.Wrap
        font: Kirigami.Theme.smallFont
        color: Kirigami.Theme.disabledTextColor
    }
}
