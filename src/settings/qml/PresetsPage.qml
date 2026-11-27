import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard

FormCard.FormCardPage {
    id: page
    title: "Presets"

    property var all: presets.list()
    readonly property string current: bridge.currentPreset
    Connections {
        target: presets
        function onChanged() { page.all = presets.list(); }
    }

    function save() {
        const name = nameField.text.trim();
        if (name === "")
            return;
        presets.saveCurrent(name, descriptionField.text.trim());
        nameField.text = "";
        descriptionField.text = "";
    }

    // One preset: click to apply it; yours can be deleted.
    component PresetRow: FormCard.AbstractFormDelegate {
        id: row
        required property var preset
        readonly property bool isCurrent: page.current === preset.id
        onClicked: presets.apply(preset.id)
        contentItem: RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Kirigami.Icon {
                source: row.isCurrent ? "checkmark" : (row.preset.builtin ? "games-config-theme" : "bookmarks")
                implicitWidth: Kirigami.Units.iconSizes.smallMedium
                implicitHeight: implicitWidth
                color: row.isCurrent ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.textColor
                isMask: row.isCurrent
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Controls.Label {
                    Layout.fillWidth: true
                    text: row.preset.name + (row.isCurrent ? "  ·  in use" : "")
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Controls.Label {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: row.preset.description
                    wrapMode: Text.Wrap
                    font: Kirigami.Theme.smallFont
                    color: Kirigami.Theme.disabledTextColor
                }
            }
            Controls.ToolButton {
                visible: !row.preset.builtin
                icon.name: "edit-delete"
                display: Controls.AbstractButton.IconOnly
                text: "Delete this preset"
                Controls.ToolTip.text: text
                Controls.ToolTip.visible: hovered
                onClicked: presets.remove(row.preset.id)
            }
        }
    }

    FormCard.FormHeader { title: "A whole new feel in one click" }
    FormCard.FormCard {
        FormCard.FormTextDelegate {
            text: "A preset changes how the dock moves and looks, along with the Blur Out and Magic Lamp window effects. What's on the dock and where it sits don't change. Switch back any time: your own setup is saved below as \"My Quay\"."
            textItem.wrapMode: Text.Wrap
        }
    }

    FormCard.FormHeader { title: "Built in" }
    FormCard.FormCard {
        Repeater {
            model: page.all.filter(p => p.builtin)
            delegate: PresetRow {
                required property var modelData
                preset: modelData
            }
        }
    }

    FormCard.FormHeader { title: "Yours" }
    FormCard.FormCard {
        Repeater {
            model: page.all.filter(p => !p.builtin)
            delegate: PresetRow {
                required property var modelData
                preset: modelData
            }
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormTextFieldDelegate {
            id: nameField
            label: "Save the current settings as a preset"
            placeholderText: "Name, e.g. \"Evening\""
            onAccepted: page.save()
        }
        FormCard.FormTextFieldDelegate {
            id: descriptionField
            label: "Description (optional)"
            onAccepted: page.save()
        }
        FormCard.FormButtonDelegate {
            icon.name: "document-save"
            text: "Save Preset"
            enabled: nameField.text.trim() !== ""
            onClicked: page.save()
        }
    }

    FormCard.FormHeader { title: "Coming next" }
    FormCard.FormCard {
        FormCard.FormTextDelegate {
            text: "Whole-desktop styles: one click to make everything look like macOS or Windows, switching KDE's global theme, colours, icons, cursors and window decorations along with the dock."
            textItem.wrapMode: Text.Wrap
        }
    }
}
