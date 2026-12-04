import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard
import "Curves.js" as Curves

// Two easing curves side by side (in and out, open and close), optionally linked.
FormCard.AbstractFormDelegate {
    id: row

    property string firstText
    property string secondText
    property string firstValue
    property string secondValue
    property bool linkable: false
    property bool linked: false
    signal firstPicked(string value)
    signal secondPicked(string value)
    signal linkToggled(bool linked)

    focusPolicy: Qt.NoFocus
    background: null

    contentItem: RowLayout {
        spacing: Kirigami.Units.largeSpacing
        ColumnLayout {
            Layout.fillWidth: true
            Controls.Label { text: row.firstText }
            Controls.ComboBox {
                wheelEnabled: false   // the wheel scrolls the page instead (NoWheel.js)
                Layout.fillWidth: true
                model: Curves.list
                textRole: "text"
                valueRole: "value"
                currentIndex: Curves.indexOf(row.firstValue)
                onActivated: {
                    row.firstPicked(currentValue);
                    if (row.linked)
                        row.secondPicked(currentValue);
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Controls.Label { text: row.secondText }
            Controls.ComboBox {
                wheelEnabled: false   // the wheel scrolls the page instead (NoWheel.js)
                Layout.fillWidth: true
                model: Curves.list
                textRole: "text"
                valueRole: "value"
                currentIndex: Curves.indexOf(row.secondValue)
                onActivated: {
                    row.secondPicked(currentValue);
                    if (row.linked)
                        row.firstPicked(currentValue);
                }
            }
        }
        Controls.ToolButton {
            visible: row.linkable
            Layout.alignment: Qt.AlignBottom
            checkable: true
            checked: row.linked
            icon.name: row.linked ? "link" : "remove-link"
            display: Controls.AbstractButton.IconOnly
            text: row.linked ? "Linked: both use the same curve" : "Link these so they always match"
            Controls.ToolTip.text: text
            Controls.ToolTip.visible: hovered
            onToggled: {
                row.linkToggled(checked);
                if (checked)
                    row.secondPicked(row.firstValue);
            }
        }
    }
}
