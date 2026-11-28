import QtQuick

// What's in a drawer. Three styles:
//   fan:  the apps rise from the dock in a leaning stack, names beside them (macOS Stacks)
//   grid: a card with the apps in rows
//   list: a card with the apps in a column, names beside them
// It also shows a folder stack: set `folder` and it lists the folder's files instead (newest
// first, by default). Grid and list step into subfolders; the fan has "Open in File Manager"
// on top, like macOS.
Item {
    id: view

    property string name
    property string style: "grid"
    property bool open: false        // the fan rises when this turns on
    property string folder: ""       // a folder stack's folder ("" for a drawer)
    property string rootFolder: ""   // the folder on the dock (grid and list can step inside)
    property int revision: 0         // bump to re-read the folder
    signal launched()

    readonly property bool isFolder: folder !== ""
    readonly property var apps: isFolder
        ? (revision, folderFan(bridge.folderEntries(folder)))
        : (bridge.drawerRevision, bridge.drawerApps(name))
    // The fan shows the newest nine, with "Open in File Manager" as its top blade.
    function folderFan(list) {
        if (style !== "fan")
            return list;
        return list.slice(0, 9).concat([{ id: folder, url: "file://" + folder, name: "Open in File Manager",
                              icon: "system-file-manager", image: "", dir: false, action: true }]);
    }
    function iconSource(app) {
        return app.image ? app.image : "image://icon/" + app.icon;
    }
    readonly property string title: isFolder ? folder.substring(folder.lastIndexOf("/") + 1) : name
    // A fan taller than ten gets unwieldy: show a grid instead.
    readonly property string shape: style === "fan" && apps.length > 10 ? "grid" : style
    readonly property int cols: Math.max(1, Math.min(5, apps.length))

    implicitWidth: shape === "fan" ? 520 : shape === "list" ? 280 : Math.max(260, cols * 96)
    // Grid and list scroll past this (a big folder would run off the screen).
    property real maxBodyHeight: 640
    readonly property real bodyHeight: shape === "list" ? Math.max(1, apps.length) * 46
                                       : Math.max(1, Math.ceil(apps.length / cols)) * 100
    implicitHeight: shape === "fan" ? Math.max(1, apps.length) * 66 + 30
                    : 34 + Math.min(bodyHeight, maxBodyHeight)

    function launch(app) {
        if (!isFolder) {
            bridge.launchApp(app.id);
        } else if (app.dir && shape !== "fan") {
            folder = app.id;         // step inside
            return;
        } else {
            bridge.openUrl(app.url);
        }
        view.launched();
    }

    // ---- header (grid and list) ----
    Text {
        visible: view.shape !== "fan"
        x: 4
        width: parent.width - 130
        elide: Text.ElideRight
        text: (view.isFolder && view.folder !== view.rootFolder ? "‹ " : "") + view.title
        color: "white"
        font.pixelSize: 15
        font.weight: Font.DemiBold
        MouseArea {
            anchors.fill: parent
            enabled: view.isFolder && view.folder !== view.rootFolder
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: view.folder = view.folder.substring(0, view.folder.lastIndexOf("/")) || "/"
        }
    }
    Text {
        visible: view.shape !== "fan"
        anchors.right: parent.right
        anchors.rightMargin: 4
        text: view.isFolder ? "Open in File Manager" : "Edit…"
        color: editArea.containsMouse ? "#9ccfff" : Qt.rgba(1, 1, 1, 0.6)
        font.pixelSize: 12
        MouseArea {
            id: editArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: {
                if (view.isFolder) {
                    bridge.openUrl("file://" + view.folder);
                    view.launched();
                } else {
                    bridge.showSettings("Items:drawer:" + view.name);
                }
            }
        }
    }
    Text {
        visible: view.apps.length === 0
        y: view.shape === "fan" ? parent.height - 50 : 50
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: view.isFolder ? "This folder is empty."
                            : "Empty. Drag an app onto the drawer, or right-click an app → Add to Drawer."
        color: "white"
        style: Text.Outline
        styleColor: Qt.rgba(0, 0, 0, 0.5)
        font.pixelSize: 12
    }

    Flickable {
        id: body
        visible: view.shape !== "fan"
        y: 34
        width: parent.width
        height: parent.height - 34
        contentHeight: view.bodyHeight
        clip: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        onVisibleChanged: contentY = 0
        Connections {
            target: view
            function onFolderChanged() { body.contentY = 0; }
        }

    // ---- grid ----
    Grid {
        visible: view.shape === "grid"
        columns: view.cols
        Repeater {
            model: view.shape === "grid" ? view.apps : []
            delegate: Item {
                id: cell
                required property var modelData
                width: 96
                height: 100
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 3
                    radius: 12
                    color: gridArea.containsMouse ? Qt.rgba(1, 1, 1, gridArea.pressed ? 0.2 : 0.1) : "transparent"
                }
                Image {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 8
                    width: 56; height: 56
                    source: view.iconSource(cell.modelData)
                    fillMode: Image.PreserveAspectFit
                    asynchronous: !!cell.modelData.image
                    sourceSize: Qt.size(112, 112)
                    smooth: true
                    scale: gridArea.pressed ? 0.92 : 1
                    Behavior on scale { NumberAnimation { duration: 100 } }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 70
                    width: 88
                    horizontalAlignment: Text.AlignHCenter
                    text: cell.modelData.name
                    color: "white"
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
                MouseArea {
                    id: gridArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: view.launch(cell.modelData)
                }
            }
        }
    }

    // ---- list ----
    Column {
        visible: view.shape === "list"
        width: parent.width
        Repeater {
            model: view.shape === "list" ? view.apps : []
            delegate: Rectangle {
                id: row
                required property var modelData
                width: parent.width
                height: 46
                radius: 10
                color: listArea.containsMouse ? Qt.rgba(1, 1, 1, listArea.pressed ? 0.2 : 0.1) : "transparent"
                Image {
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 34; height: 34
                    source: view.iconSource(row.modelData)
                    fillMode: Image.PreserveAspectFit
                    asynchronous: !!row.modelData.image
                    sourceSize: Qt.size(68, 68)
                    smooth: true
                }
                Text {
                    x: 52
                    width: parent.width - 60
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.name
                    color: "white"
                    font.pixelSize: 13
                    elide: Text.ElideRight
                }
                MouseArea {
                    id: listArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: view.launch(row.modelData)
                }
            }
        }
    }

    }

    // ---- fan: a leaning stack rising out of the dock ----
    Repeater {
        model: view.shape === "fan" ? view.apps : []
        delegate: Item {
            id: blade
            required property var modelData
            required property int index
            readonly property real lean: 3.2 * Math.pow(index, 1.55)   // drifts right as it rises
            // 0 → 1 as the fan opens, each one a moment after the one below it.
            property real rise: 0
            SequentialAnimation {
                id: riseAnim
                PauseAnimation { duration: blade.index * 24 }
                NumberAnimation { target: blade; property: "rise"; to: 1; duration: 300; easing.type: Easing.OutBack; easing.overshoot: 1.3 }
            }
            Connections {
                target: view
                function onOpenChanged() {
                    blade.rise = 0;
                    if (view.open)
                        riseAnim.restart();
                }
            }
            Component.onCompleted: if (view.open) riseAnim.restart()
            width: view.width
            height: 60
            y: view.height - 64 - blade.index * 66 * rise
            opacity: Math.min(1, rise * 1.5)
            rotation: blade.index * 2.2 * rise
            transformOrigin: Item.Center

            Image {
                id: fanIcon
                x: view.width / 2 - width / 2 + blade.lean
                width: 56; height: 56
                source: view.iconSource(blade.modelData)
                fillMode: Image.PreserveAspectFit
                asynchronous: !!blade.modelData.image
                sourceSize: Qt.size(112, 112)
                smooth: true
                scale: fanArea.containsMouse ? (fanArea.pressed ? 0.94 : 1.1) : 1
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            }
            Rectangle {  // the name, in a pill to the left
                anchors.verticalCenter: fanIcon.verticalCenter
                anchors.right: fanIcon.left
                anchors.rightMargin: 8
                width: fanName.width + 18
                height: fanName.implicitHeight + 8
                radius: height / 2
                color: fanArea.containsMouse ? Qt.rgba(0.18, 0.45, 0.85, 0.92) : Qt.rgba(0.09, 0.09, 0.11, 0.85)
                Text {
                    id: fanName
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, 230)   // long file names shorten in the middle
                    elide: Text.ElideMiddle
                    text: blade.modelData.name
                    color: "white"
                    font.pixelSize: 12
                }
            }
            MouseArea {
                id: fanArea
                x: fanIcon.x - 180
                width: 180 + fanIcon.width
                height: parent.height
                hoverEnabled: true
                onClicked: view.launch(blade.modelData)
            }
        }
    }
}
