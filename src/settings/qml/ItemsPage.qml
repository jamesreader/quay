import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard
import org.kde.iconthemes as KIconThemes

FormCard.FormCardPage {
    id: page
    title: "On the Dock"

    // Work on a copy and write the whole list back, so the dock updates once per change.
    function edit(fn) {
        let list = settings.launchers.slice();
        fn(list);
        settings.launchers = list;
    }
    function has(raw) {
        return settings.launchers.indexOf(raw) >= 0;
    }
    function toggle(raw, on) {
        if (on && !has(raw))
            bridge.insertItem(-1, raw);
        else if (!on)
            edit(l => { const i = l.indexOf(raw); if (i >= 0) l.splice(i, 1); });
    }
    // Custom icons are kept per app (its .desktop file name) or per entry for other items.
    function iconKey(info) {
        return info.type === "app" ? info.key : info.raw;
    }

    property string iconTarget: ""
    function chooseIcon(key) {
        iconTarget = key;
        iconDialog.iconName = bridge.customIcon(key);
        iconDialog.open();
    }
    // From the dock's menus: "add" opens the app picker, "icon:<key>" the icon chooser.
    function runAction(action) {
        if (action.startsWith("drawer:")) {
            drawerEditor.name = action.substring(7);
            drawerEditor.open();
        } else if (action === "add")
            appPicker.open();
        else if (action.startsWith("icon:"))
            chooseIcon(action.substring(5));
    }

    KIconThemes.IconDialog {
        id: iconDialog
        title: "Choose an Icon"
        onAccepted: {
            if (page.iconTarget !== "" && iconName !== "")
                bridge.setCustomIcon(page.iconTarget, iconName);
        }
    }

    Dialogs.FolderDialog {
        id: folderDialog
        title: "Add a Folder to the Dock"
        onAccepted: {
            let p = selectedFolder.toString();
            if (p.startsWith("file://"))
                p = decodeURIComponent(p.substring(7));
            bridge.insertItem(-1, "folder:" + p);
        }
    }

    Kirigami.Dialog {
        id: appPicker
        title: targetDrawer !== "" ? "Add an App to " + targetDrawer : "Add an App"
        preferredWidth: Kirigami.Units.gridUnit * 28
        preferredHeight: Kirigami.Units.gridUnit * 32
        standardButtons: Kirigami.Dialog.Close
        property var catalog: []
        property string targetDrawer: ""   // add to this drawer instead of the dock
        onClosed: targetDrawer = ""
        onOpened: {
            catalog = bridge.appCatalog();
            search.text = "";
            search.forceActiveFocus();
        }

        ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            Kirigami.SearchField {
                id: search
                Layout.fillWidth: true
                placeholderText: "Search your apps…"
            }
            Controls.ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: Kirigami.Units.gridUnit * 24
                ListView {
                    id: appList
                    clip: true
                    model: {
                        const q = search.text.trim().toLowerCase();
                        return appPicker.catalog.filter(a => q === ""
                            || (a.name + " " + a.genericName + " " + a.keywords + " " + a.id).toLowerCase().indexOf(q) >= 0);
                    }
                    delegate: Controls.ItemDelegate {
                        id: app
                        required property var modelData
                        width: ListView.view.width
                        readonly property bool pinned: appPicker.targetDrawer !== ""
                            ? (bridge.drawerRevision, bridge.drawerApps(appPicker.targetDrawer).some(a => a.id === modelData.id))
                            : (settings.launchers, bridge.isPinned(modelData.id))
                        contentItem: RowLayout {
                            spacing: Kirigami.Units.largeSpacing
                            Kirigami.Icon {
                                source: app.modelData.icon
                                implicitWidth: Kirigami.Units.iconSizes.medium
                                implicitHeight: implicitWidth
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Controls.Label {
                                    Layout.fillWidth: true
                                    text: app.modelData.name
                                    elide: Text.ElideRight
                                }
                                Controls.Label {
                                    Layout.fillWidth: true
                                    text: app.modelData.genericName || app.modelData.comment
                                    elide: Text.ElideRight
                                    font: Kirigami.Theme.smallFont
                                    color: Kirigami.Theme.disabledTextColor
                                }
                            }
                            Controls.Label {
                                text: app.pinned ? (appPicker.targetDrawer !== "" ? "In the drawer" : "On the dock") : "Add"
                                color: app.pinned ? Kirigami.Theme.disabledTextColor : Kirigami.Theme.linkColor
                            }
                        }
                        onClicked: {
                            if (pinned)
                                return;
                            if (appPicker.targetDrawer !== "")
                                bridge.addToDrawer(appPicker.targetDrawer, modelData.id);
                            else
                                bridge.insertItem(-1, modelData.id);
                        }
                    }
                }
            }
        }
    }

    Kirigami.Dialog {
        id: drawerEditor
        property string name
        readonly property var apps: (bridge.drawerRevision, bridge.drawerApps(name))
        title: "Drawer: " + name
        preferredWidth: Kirigami.Units.gridUnit * 24
        standardButtons: Kirigami.Dialog.Close
        ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            Repeater {
                model: drawerEditor.apps
                delegate: RowLayout {
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Kirigami.Icon { source: modelData.icon; implicitWidth: Kirigami.Units.iconSizes.medium; implicitHeight: implicitWidth }
                    Controls.Label { text: modelData.name; Layout.fillWidth: true; elide: Text.ElideRight }
                    Controls.ToolButton {
                        icon.name: "go-up"; enabled: index > 0; display: Controls.AbstractButton.IconOnly; text: "Move up"
                        onClicked: { let ids = drawerEditor.apps.map(a => a.id); ids.splice(index - 1, 0, ids.splice(index, 1)[0]); bridge.setDrawerApps(drawerEditor.name, ids); }
                    }
                    Controls.ToolButton {
                        icon.name: "list-remove"; display: Controls.AbstractButton.IconOnly; text: "Take out of the drawer"
                        onClicked: bridge.removeFromDrawer(drawerEditor.name, modelData.id)
                    }
                }
            }
            Controls.Label {
                visible: drawerEditor.apps.length === 0
                text: "Nothing in this drawer yet."
                color: Kirigami.Theme.disabledTextColor
            }
            Controls.Button {
                text: "Add Apps…"
                icon.name: "list-add"
                onClicked: { appPicker.targetDrawer = drawerEditor.name; appPicker.open(); }
            }
        }
    }

    FormCard.FormHeader { title: "Everything on the dock, in order" }
    FormCard.FormCard {
        Repeater {
            model: settings.launchers

            delegate: FormCard.AbstractFormDelegate {
                id: row
                required property string modelData
                required property int index
                readonly property var info: bridge.describeLauncher(modelData)
                readonly property string type: info.type || "missing"
                readonly property string key: page.iconKey(info)
                readonly property string custom: (bridge.iconRevision, bridge.customIcon(key))
                readonly property bool canIcon: type === "app" || type === "system" || type === "folder"
                                                || (type === "widget" && info.id === "trash")
                readonly property bool special: type === "separator" || type === "space" || type === "running"

                focusPolicy: Qt.NoFocus
                background: null

                contentItem: RowLayout {
                    spacing: Kirigami.Units.largeSpacing

                    Item {
                        implicitWidth: Kirigami.Units.iconSizes.medium
                        implicitHeight: Kirigami.Units.iconSizes.medium
                        Kirigami.Icon {
                            anchors.fill: parent
                            visible: !row.special
                            source: row.custom !== "" ? row.custom : (row.info.icon || "")
                        }
                        Rectangle {
                            visible: row.type === "separator"
                            anchors.centerIn: parent
                            width: parent.width
                            height: 2
                            radius: 1
                            color: settings.separatorColor
                        }
                        Rectangle {
                            visible: row.type === "space"
                            anchors.fill: parent
                            anchors.margins: 4
                            radius: 6
                            color: "transparent"
                            border.color: Kirigami.Theme.disabledTextColor
                            border.width: 1
                        }
                        Kirigami.Icon {
                            visible: row.type === "running"
                            anchors.fill: parent
                            source: "window-duplicate"
                            opacity: 0.7
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Controls.Label {
                            Layout.fillWidth: true
                            text: row.type === "running" ? "Open apps that aren't pinned" : (row.info.name || row.modelData)
                            elide: Text.ElideRight
                            font.italic: row.special
                        }
                        Controls.Label {
                            Layout.fillWidth: true
                            text: row.type === "app" ? row.modelData + (row.custom !== "" ? "  ·  your own icon" : "")
                                : row.type === "missing" ? row.modelData + " (nothing installed with this id)"
                                : row.type === "running" ? "They appear here, after a separator"
                                : row.type === "drawer" ? "Drawer · " + (bridge.drawerRevision, bridge.drawerApps(row.info.id).length) + " apps"
                                : row.type === "folder" ? row.info.id
                                : row.type === "system" ? "System action"
                                : row.type === "widget" ? "Quay"
                                : ""
                            visible: text !== ""
                            elide: Text.ElideRight
                            font: Kirigami.Theme.smallFont
                            color: row.type === "missing" ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.disabledTextColor
                        }
                    }
                    Controls.ToolButton {
                        visible: row.type === "drawer"
                        icon.name: "document-edit"
                        display: Controls.AbstractButton.IconOnly
                        text: "Edit what's in this drawer"
                        Controls.ToolTip.text: text
                        Controls.ToolTip.visible: hovered
                        onClicked: { drawerEditor.name = row.info.id; drawerEditor.open(); }
                    }
                    Controls.ToolButton {
                        visible: row.canIcon
                        icon.name: "preferences-desktop-icons"
                        display: Controls.AbstractButton.IconOnly
                        text: "Change icon"
                        Controls.ToolTip.text: text
                        Controls.ToolTip.visible: hovered
                        onClicked: page.chooseIcon(row.key)
                    }
                    Controls.ToolButton {
                        visible: row.custom !== ""
                        icon.name: "edit-undo"
                        display: Controls.AbstractButton.IconOnly
                        text: "Use the usual icon"
                        Controls.ToolTip.text: text
                        Controls.ToolTip.visible: hovered
                        onClicked: bridge.setCustomIcon(row.key, "")
                    }
                    Controls.ToolButton {
                        icon.name: "go-up"
                        enabled: row.index > 0
                        display: Controls.AbstractButton.IconOnly
                        text: "Move up"
                        onClicked: page.edit(l => l.splice(row.index - 1, 0, l.splice(row.index, 1)[0]))
                    }
                    Controls.ToolButton {
                        icon.name: "go-down"
                        enabled: row.index < settings.launchers.length - 1
                        display: Controls.AbstractButton.IconOnly
                        text: "Move down"
                        onClicked: page.edit(l => l.splice(row.index + 1, 0, l.splice(row.index, 1)[0]))
                    }
                    Controls.ToolButton {
                        icon.name: "list-remove"
                        display: Controls.AbstractButton.IconOnly
                        text: "Remove from the dock"
                        Controls.ToolTip.text: text
                        Controls.ToolTip.visible: hovered
                        onClicked: page.edit(l => l.splice(row.index, 1))
                    }
                }
            }
        }
        FormCard.FormSectionText {
            text: "You can also drag icons along the dock to reorder them, drag one off the dock to remove it, or right-click the dock and choose Add to Dock."
        }
    }

    FormCard.FormHeader { title: "Add" }
    FormCard.FormCard {
        FormCard.FormButtonDelegate {
            icon.name: "list-add"
            text: "Add an App…"
            onClicked: appPicker.open()
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormButtonDelegate {
            icon.name: "folder"
            text: "Add a Folder…"
            onClicked: folderDialog.open()
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormTextFieldDelegate {
            id: newDrawer
            label: "New drawer (a group of apps)"
            placeholderText: "Name, e.g. Games"
            onAccepted: {
                if (text.trim() !== "") {
                    bridge.createDrawer(text.trim(), -1);
                    drawerEditor.name = text.trim();
                    text = "";
                    drawerEditor.open();
                }
            }
        }
        FormCard.FormDelegateSeparator {}
        FormCard.AbstractFormDelegate {
            focusPolicy: Qt.NoFocus
            background: null
            contentItem: RowLayout {
                spacing: Kirigami.Units.largeSpacing
                Controls.Label {
                    Layout.fillWidth: true
                    text: "Add a system action"
                }
                Controls.ComboBox {
                    id: systemChoice
                    wheelEnabled: false   // the wheel scrolls the page instead (NoWheel.js)
                    model: bridge.systemActionList()
                    textRole: "name"
                    valueRole: "id"
                }
                Controls.Button {
                    text: "Add"
                    icon.name: "list-add"
                    onClicked: bridge.insertItem(-1, "system:" + systemChoice.currentValue)
                }
            }
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormButtonDelegate {
            icon.name: "list-add"
            text: "Add a Separator"
            onClicked: bridge.insertItem(-1, "|")
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormButtonDelegate {
            icon.name: "list-add"
            text: "Add a Blank Space"
            onClicked: bridge.insertItem(-1, "space")
        }
    }

    FormCard.FormHeader { title: "Drawers" }
    FormCard.FormCard {
        Dropdown {
            text: "How drawers open"
            description: "Fan works on a dock along the bottom; on the sides it shows as a list."
            model: [
                { text: "Fan: a leaning stack rising from the dock", value: "fan" },
                { text: "Grid", value: "grid" },
                { text: "List", value: "list" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, ["fan", "grid", "list"].indexOf(settings.drawerStyle))
            onActivated: settings.drawerStyle = currentValue
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormSwitchDelegate {
            text: "Open a drawer when you hover over it"
            checked: settings.drawerOpenOnHover
            onToggled: settings.drawerOpenOnHover = checked
        }
        SliderRow {
            enabled: settings.drawerOpenOnHover
            text: "Hover for"
            from: 0; to: 2000; stepSize: 50
            unit: " ms"
            zeroText: "at once"
            value: settings.drawerDelayMs
            defaultValue: settings.defaultDrawerDelayMsValue
            onMoved: (v) => settings.drawerDelayMs = Math.round(v)
        }
    }

    FormCard.FormHeader { title: "Folder stacks" }
    FormCard.FormCard {
        Dropdown {
            text: "Clicking a folder on the dock"
            description: "A stack shows its files in the drawer style (fan, grid or list, above)."
            model: [
                { text: "Opens a stack of its files", value: "stack" },
                { text: "Opens it in the file manager", value: "window" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, ["stack", "window"].indexOf(settings.folderOpensAs))
            onActivated: settings.folderOpensAs = currentValue
        }
        FormCard.FormDelegateSeparator {}
        Dropdown {
            enabled: settings.folderOpensAs === "stack"
            text: "Sort the stack by"
            model: [
                { text: "Date, newest first", value: "date" },
                { text: "Name", value: "name" },
                { text: "Kind", value: "kind" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, ["date", "name", "kind"].indexOf(settings.folderSort))
            onActivated: settings.folderSort = currentValue
        }
        SliderRow {
            enabled: settings.folderOpensAs === "stack"
            text: "Show at most"
            from: 5; to: 200; stepSize: 5
            unit: " files"
            value: settings.folderStackLimit
            defaultValue: settings.defaultFolderStackLimitValue
            onMoved: (v) => settings.folderStackLimit = Math.round(v)
        }
    }

    FormCard.FormHeader { title: "Quay's own" }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: "Calendar"
            description: "Today's date on a paper tile; hover for the month."
            checked: page.has("quay:calendar")
            onToggled: page.toggle("quay:calendar", checked)
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormSwitchDelegate {
            text: "Weather"
            description: "An animated sky with the temperature; hover for the forecast."
            checked: page.has("quay:weather")
            onToggled: page.toggle("quay:weather", checked)
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormSwitchDelegate {
            text: "Trash"
            description: "Drop files on it; right-click to empty it."
            checked: page.has("quay:trash")
            onToggled: page.toggle("quay:trash", checked)
        }
    }
}
