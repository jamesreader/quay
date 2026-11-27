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
    Connections {  // any setting changed: re-check which presets are in use
        target: bridge
        function onPresetsChanged() { page.all = presets.list(); }
    }
    function isDesktop(p) { return p.domains.length === 1 && p.domains[0] === "Desktop"; }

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
        readonly property bool isCurrent: preset.current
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
            model: page.all.filter(p => p.builtin && !page.isDesktop(p))
            delegate: PresetRow {
                required property var modelData
                preset: modelData
            }
        }
    }

    FormCard.FormHeader { title: "Yours" }
    FormCard.FormCard {
        Repeater {
            model: page.all.filter(p => !p.builtin && !page.isDesktop(p))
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

    FormCard.FormHeader { title: "Desktop looks" }
    FormCard.FormCard {
        FormCard.FormTextDelegate {
            text: "These change the whole desktop through KDE's own settings: colours, icons, cursors, Plasma style, window frames and where the title-bar buttons sit. Each one only changes what it lists, so you can mix them."
            textItem.wrapMode: Text.Wrap
        }
        Repeater {
            model: page.all.filter(p => page.isDesktop(p))
            delegate: PresetRow {
                required property var modelData
                preset: modelData
            }
        }
        FormCard.FormSectionText {
            text: "Saving a preset above also saves your current desktop look with it. Full macOS and Windows looks need their themes installed first (WhiteSur, Fluent): ask Claude to set them up."
        }
    }
}
