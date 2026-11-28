import QtQuick
import QtQuick.Controls as Controls

// Launchpad: every app in a full-screen grid over a frosted desktop. Type to search; the arrow
// keys move a selection (Page Up/Down a screenful); Enter opens the selected app, or the first
// match; Esc, a click on empty space or the Meta key closes it.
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
        keyNav = false;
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
    function launchSelected() {
        if (apps.length > 0)
            launch(apps[Math.max(0, Math.min(grid.currentIndex, apps.length - 1))]);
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

    // Keyboard selection. Focus stays in the search field so typing always searches; the
    // arrows move grid.currentIndex. The selection shows once an arrow is pressed, or while
    // searching (a new search selects the first match).
    property bool keyNav: false
    readonly property bool showSelection: keyNav || search.text.trim() !== ""
    function navigate(key) {
        const n = apps.length, cols = grid.columns;
        if (n === 0)
            return false;
        let i = Math.max(0, Math.min(grid.currentIndex, n - 1));
        if (!showSelection) {           // the first press just shows where you are
            keyNav = true;
            grid.currentIndex = i;
            return true;
        }
        const rows = Math.max(1, Math.floor(grid.height / grid.cellH));
        const lastRow = Math.floor((n - 1) / cols);
        if (key === Qt.Key_Left)
            i = Math.max(0, i - 1);
        else if (key === Qt.Key_Right)
            i = Math.min(n - 1, i + 1);
        else if (key === Qt.Key_Up)
            i = i - cols >= 0 ? i - cols : i;
        else if (key === Qt.Key_Down)
            i = i + cols < n ? i + cols : (Math.floor(i / cols) < lastRow ? n - 1 : i);
        else if (key === Qt.Key_PageUp)
            i = Math.max(i % cols, i - cols * rows);
        else if (key === Qt.Key_PageDown)
            i = Math.min(n - 1, i + cols * rows);
        else
            return false;
        keyNav = true;
        grid.currentIndex = i;
        grid.positionViewAtIndex(i, GridView.Contain);
        return true;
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
            Keys.onReturnPressed: pad.launchSelected()
            Keys.onEnterPressed: pad.launchSelected()
            Keys.onPressed: (e) => {
                if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                    return;
                if ([Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down, Qt.Key_PageUp, Qt.Key_PageDown].indexOf(e.key) >= 0)
                    e.accepted = pad.navigate(e.key);
            }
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
            // A single short row (a few search results) shrinks to fit, so it sits centred.
            width: Math.min(columns, Math.max(1, pad.apps.length)) * cellW
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: search.bottom
            anchors.topMargin: 36
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 40
            cellWidth: cellW
            cellHeight: cellH
            clip: true
            model: pad.apps
            keyNavigationEnabled: false     // the search field keeps focus and drives the selection
            highlight: Rectangle {
                visible: pad.showSelection
                radius: 18
                color: Qt.rgba(1, 1, 1, 0.16)
                border.color: Qt.rgba(1, 1, 1, 0.28)
                border.width: 1
            }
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
