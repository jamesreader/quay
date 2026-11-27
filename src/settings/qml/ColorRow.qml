import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard
import org.kde.kquickcontrols as KQuickControls

// A FormCard row with a colour button that supports transparency.
FormCard.AbstractFormDelegate {
    id: row

    property color color
    property string description: ""
    signal picked(color color)

    focusPolicy: Qt.NoFocus
    background: null

    contentItem: RowLayout {
        spacing: Kirigami.Units.largeSpacing

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Controls.Label {
                Layout.fillWidth: true
                text: row.text
                elide: Text.ElideRight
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

        KQuickControls.ColorButton {
            color: row.color
            showAlphaChannel: true
            dialogTitle: row.text
            onAccepted: (picked) => row.picked(picked)
        }
    }
}
