import QtQuick
import QtQuick.Controls as Controls

// Launchpad: every app in a full-screen grid over a frosted desktop. Type to search; Enter
// opens the first match; Esc, a click on empty space or the Meta key closes it.
Window {
    id: pad

    property var catalog: []
    property bool open: false
    property var dockWindow     // opens on the dock's screen, at that screen's size
    property string dockEdge: "bottom"
    signal appDragged(string id, real x, real y, bool near)   // screen coordinates
    signal appDropped(string id, bool near)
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

    // Drag an app out: Launchpad turns see-through so the dock shows, and dropping it near
    // the bottom of the screen (on the dock) keeps it in the dock.
    property var dragApp: null
    readonly property bool dragging: dragApp !== null
    readonly property real dropZone: Math.max(140, height * 0.12)
    property point dragAt: Qt.point(0, 0)
    readonly property bool overDock: dragging && (dockEdge === "left" ? dragAt.x < dropZone
                                                  : dockEdge === "right" ? dragAt.x > width - dropZone
                                                  : dragAt.y > height - dropZone)
    onDragAtChanged: if (dragging) appDragged(dragApp.id, dragAt.x, dragAt.y, overDock)
    function startDrag(app, at) {
        dragApp = app;
        dragAt = at;
        bridge.setWindowBlur(pad, 0, 0, 0, 0, 0);
        bridge.command("reveal");   // bring an auto-hidden dock up to drop on
    }
    function endDrag() {
        if (!dragging)
            return;
        const app = dragApp, drop = overDock;
        dragApp = null;
        appDropped(app.id, drop);   // the dock puts it where it was dropped
        if (drop) {
            close();
        } else {
            bridge.setWindowBlur(pad, 0, 0, width, height, 0);
        }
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
            color: Qt.rgba(0.05, 0.06, 0.09, pad.dragging ? 0 : 0.55)
            Behavior on color { ColorAnimation { duration: 160 } }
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
            opacity: pad.dragging ? 0.12 : 1
            Behavior on opacity { NumberAnimation { duration: 160 } }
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
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    property point pressAt
                    property bool dragged: false     // a drag isn't a click
                    preventStealing: true            // the grid mustn't turn a drag into a scroll
                    onCanceled: if (pad.dragging) pad.endDrag()
                    onPressed: (m) => { pressAt = Qt.point(m.x, m.y); dragged = false; }
                    onPositionChanged: (m) => {
                        if (!(m.buttons & Qt.LeftButton))
                            return;
                        const p = mapToItem(pad.contentItem, m.x, m.y);
                        if (pad.dragging)
                            pad.dragAt = p;
                        else if (Math.hypot(m.x - pressAt.x, m.y - pressAt.y) > 12) {
                            dragged = true;
                            pad.startDrag(tile.modelData, p);
                        }
                    }
                    onReleased: (m) => { if (pad.dragging) pad.endDrag(); }
                    onClicked: (m) => {
                        if (m.button === Qt.RightButton) {
                            const p = mapToItem(pad.contentItem, m.x, m.y);
                            bridge.showAppMenu(pad, tile.modelData.id, p.x, p.y);
                        } else if (!dragged) {
                            pad.launch(tile.modelData);
                        }
                    }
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

    // ---- dragging an app to the dock ----
    Rectangle {  // the dock's area lights up
        visible: pad.dragging
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: pad.dropZone
        gradient: Gradient {
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 1; color: Qt.rgba(0.35, 0.6, 1, pad.overDock ? 0.45 : 0.18) }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 8
            text: pad.overDock ? "Release to drop it here (or onto a drawer)" : "Drop on the dock to keep it there"
            color: "white"
            font.pixelSize: 15
            font.weight: Font.DemiBold
            style: Text.Outline
            styleColor: Qt.rgba(0, 0, 0, 0.5)
        }
    }
    Image {  // the icon under the pointer
        visible: pad.dragging
        width: grid.iconSize
        height: grid.iconSize
        x: pad.dragAt.x - width / 2
        y: pad.dragAt.y - height / 2
        source: pad.dragApp ? "image://icon/" + pad.dragApp.icon : ""
        sourceSize: Qt.size(grid.iconSize * 2, grid.iconSize * 2)
        scale: pad.overDock ? 1.15 : 1
        Behavior on scale { NumberAnimation { duration: 120 } }
    }
}
