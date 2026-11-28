import QtQuick
import QtQuick.Controls as Controls

// Launchpad: every app in a full-screen grid over a frosted desktop. Type to search; Enter
// opens the first match; Esc, a click on empty space or the Meta key closes it.
Window {
    id: pad

    property var catalog: []
    property bool open: false
    property var dockWindow     // opens on the dock's screen, at that screen's size
    readonly property var apps: {
        const q = search.text.trim().toLowerCase();
        if (q === "")
            return catalog;
        return catalog.filter(a => (a.name + " " + a.genericName + " " + a.keywords + " " + a.id).toLowerCase().indexOf(q) >= 0);
    }

    flags: Qt.FramelessWindowHint
    color: "transparent"
    width: Screen.width
    height: Screen.height
    visible: false

    Component.onCompleted: {
        bridge.setupLayerWindow(pad, "launchpad", "overlay", true);
        bridge.setLayerKeyboard(pad, "exclusive");
        bridge.placeLayerWindow(pad, "top bottom left right", 0, 0, 0, 0, -1);
    }

    onWidthChanged: if (open) bridge.setWindowBlur(pad, 0, 0, width, height, 0)
    onHeightChanged: if (open) bridge.setWindowBlur(pad, 0, 0, width, height, 0)

    function toggle() { open ? close() : show(); }
    function show() {
        catalog = bridge.appCatalog();
        search.text = "";
        open = true;
        if (dockWindow && dockWindow.screen) {
            bridge.setLayerScreenLike(pad, dockWindow);
            width = dockWindow.screen.width;
            height = dockWindow.screen.height;
        }
        stage.opacity = 0;
        stage.scale = 1.08;
        visible = true;
        bridge.setWindowBlur(pad, 0, 0, width, height, 0);
        openAnim.restart();
        search.forceActiveFocus();
    }
    function close() {
        if (!open)
            return;
        open = false;
        closeAnim.restart();
    }
    function launch(app) {
        bridge.launchApp(app.id);
        close();
    }

    ParallelAnimation {
        id: openAnim
        NumberAnimation { target: stage; property: "opacity"; to: 1; duration: 220; easing.type: Easing.OutCubic }
        NumberAnimation { target: stage; property: "scale"; to: 1; duration: 260; easing.type: Easing.OutCubic }
    }
    SequentialAnimation {
        id: closeAnim
        ParallelAnimation {
            NumberAnimation { target: stage; property: "opacity"; to: 0; duration: 160; easing.type: Easing.InQuad }
            NumberAnimation { target: stage; property: "scale"; to: 1.06; duration: 160; easing.type: Easing.InQuad }
        }
        ScriptAction { script: pad.visible = false }
    }

    Item {
        id: stage
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: pad.close()

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0.05, 0.06, 0.09, 0.55)
        }
        MouseArea {  // a click on empty space closes it
            anchors.fill: parent
            onClicked: pad.close()
        }

        Controls.TextField {
            id: search
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round(parent.height * 0.06)
            width: Math.min(420, parent.width * 0.4)
            placeholderText: "Search"
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: 16
            Keys.onEscapePressed: pad.close()
            Keys.onReturnPressed: if (pad.apps.length > 0) pad.launch(pad.apps[0])
            Keys.onDownPressed: grid.forceActiveFocus()
        }

        GridView {
            id: grid
            // Cells grow with the icon size (72 px icons: 150×140 cells).
            readonly property int iconSize: settings.launchpadIconSize
            readonly property int cellW: Math.round(iconSize * 1.5 + 42)
            readonly property int cellH: iconSize + 68
            readonly property int columns: Math.max(3, Math.min(14, Math.floor((parent.width * 0.86) / cellW)))
            width: columns * cellW
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: search.bottom
            anchors.topMargin: 36
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 40
            cellWidth: cellW
            cellHeight: cellH
            clip: true
            model: pad.apps
            keyNavigationWraps: true
            Keys.onReturnPressed: if (currentIndex >= 0) pad.launch(pad.apps[currentIndex])
            Keys.onEscapePressed: pad.close()
            highlight: Rectangle { radius: 18; color: Qt.rgba(1, 1, 1, 0.14) }
            highlightMoveDuration: 80

            delegate: Item {
                id: tile
                required property var modelData
                required property int index
                width: grid.cellW
                height: grid.cellH
                scale: area.pressed ? 0.92 : area.containsMouse ? 1.06 : 1
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                Image {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 12
                    width: grid.iconSize
                    height: grid.iconSize
                    source: "image://icon/" + tile.modelData.icon
                    sourceSize: Qt.size(grid.iconSize * 2, grid.iconSize * 2)
                    smooth: true
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: grid.iconSize + 22
                    width: grid.cellW - 14
                    horizontalAlignment: Text.AlignHCenter
                    text: tile.modelData.name
                    color: "white"
                    font.pixelSize: 13
                    elide: Text.ElideRight
                    style: Text.Raised
                    styleColor: Qt.rgba(0, 0, 0, 0.4)
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: pad.launch(tile.modelData)
                }
            }
        }

        Text {
            visible: pad.apps.length === 0
            anchors.centerIn: parent
            text: "No apps match \"" + search.text + "\""
            color: Qt.rgba(1, 1, 1, 0.7)
            font.pixelSize: 16
        }
    }
}
