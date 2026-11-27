import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard

// Two related sliders (in and out, open and close, rise and fall) with a link between
// them. Linked, moving either one moves both, so the pair always matches.
FormCard.AbstractFormDelegate {
    id: row

    property string firstText
    property string secondText
    property real firstValue: 0
    property real secondValue: 0
    property real firstDefault: NaN
    property real secondDefault: NaN
    property real from: 0
    property real to: 1000
    property real stepSize: 10
    property string unit: " ms"
    property real displayScale: 1
    property int decimals: 0
    property string description: ""
    property string zeroText: ""
    property bool linked: false
    signal firstMoved(real value)
    signal secondMoved(real value)
    signal linkToggled(bool linked)

    focusPolicy: Qt.NoFocus
    background: null

    contentItem: RowLayout {
        spacing: Kirigami.Units.smallSpacing

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.largeSpacing
            SliderLine {
                id: first
                Layout.fillWidth: true
                text: row.firstText
                from: row.from
                to: row.to
                stepSize: row.stepSize
                unit: row.unit
                displayScale: row.displayScale
                decimals: row.decimals
                zeroText: row.zeroText
                value: row.firstValue
                defaultValue: row.firstDefault
                onMoved: (v) => {
                    row.firstMoved(v);
                    if (row.linked)
                        row.secondMoved(v);
                }
            }
            SliderLine {
                id: second
                Layout.fillWidth: true
                text: row.secondText
                from: row.from
                to: row.to
                stepSize: row.stepSize
                unit: row.unit
                displayScale: row.displayScale
                decimals: row.decimals
                zeroText: row.zeroText
                value: row.secondValue
                defaultValue: row.secondDefault
                onMoved: (v) => {
                    row.secondMoved(v);
                    if (row.linked)
                        row.firstMoved(v);
                }
            }
            Controls.Label {
                Layout.fillWidth: true
                visible: row.description !== ""
                text: row.description
                wrapMode: Text.Wrap
                font: Kirigami.Theme.smallFont
                color: Kirigami.Theme.disabledTextColor
            }
        }

        // The link: a bracket joining the two sliders, and the switch in its middle.
        Item {
            Layout.preferredWidth: 14 + linkButton.width
            Layout.fillHeight: true
            readonly property color ink: row.linked ? Kirigami.Theme.highlightColor : Kirigami.Theme.disabledTextColor
            readonly property real topY: first.y + first.height * 0.7
            readonly property real bottomY: second.y + second.height * 0.7
            Rectangle { x: 2; y: parent.topY; width: 8; height: 1.5; color: parent.ink; opacity: row.linked ? 1 : 0.5 }
            Rectangle { x: 10; y: parent.topY; width: 1.5; height: parent.bottomY - parent.topY; color: parent.ink; opacity: row.linked ? 1 : 0.5 }
            Rectangle { x: 2; y: parent.bottomY; width: 8; height: 1.5; color: parent.ink; opacity: row.linked ? 1 : 0.5 }
            Controls.ToolButton {
                id: linkButton
                x: 14
                y: (parent.topY + parent.bottomY) / 2 - height / 2
                checkable: true
                checked: row.linked
                icon.name: row.linked ? "link" : "remove-link"
                display: Controls.AbstractButton.IconOnly
                text: row.linked ? "Linked: both move together" : "Link these so they always match"
                Controls.ToolTip.text: text
                Controls.ToolTip.visible: hovered
                onToggled: {
                    row.linkToggled(checked);
                    if (checked && row.secondValue !== row.firstValue)
                        row.secondMoved(row.firstValue);
                }
            }
        }
    }
}
