import QtQuick

// One hot corner: a few transparent pixels in a screen corner. Rest the pointer there for
// CornerDelayMs and its action runs, once, until the pointer leaves again.
Window {
    id: corner

    property string where: "bottom left"   // "top left", "bottom right", …
    property string action: "none"         // a system action id, or "none"
    property var dockWindow                // corners live on the dock's screen

    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    width: Math.max(1, settings.cornerSize)
    height: width
    visible: false

    Component.onCompleted: {
        bridge.setupLayerWindow(corner, "dock", "top", false);
        bridge.placeLayerWindow(corner, where, 0, 0, 0, 0, -1);
        bridge.setLayerScreenLike(corner, dockWindow);
        visible = Qt.binding(() => corner.action !== "none" && corner.action !== "");
    }

    Connections {
        target: corner.dockWindow
        function onScreenChanged() { bridge.setLayerScreenLike(corner, corner.dockWindow); }
    }

    property bool fired: false
    HoverHandler {
        id: hover
        onHoveredChanged: {
            if (hovered) {
                corner.fired = false;
                if (settings.cornerDelayMs <= 0) wait.triggered(); else wait.restart();
            } else {
                wait.stop();
            }
        }
    }
    Timer {
        id: wait
        interval: settings.cornerDelayMs
        onTriggered: {
            if (corner.fired || corner.action === "none")
                return;
            corner.fired = true;
            bridge.activateItem({ type: "system", id: corner.action });
        }
    }
}
