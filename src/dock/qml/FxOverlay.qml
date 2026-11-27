import QtQuick

// A full-screen, click-through surface above everything, shown only while it has something
// to draw: the icon you're dragging (it can go anywhere on screen, not just over the dock)
// and the puff of smoke when one is dragged off.
Window {
    id: fx

    property bool ghostShown: false
    property string ghostKind: "image"   // image, calendar, weather, system, trash or separator
    property string ghostSystem: ""      // which system action, for kind "system"
    property var weather                 // WeatherData, for a dragged weather tile
    property url ghostSource
    property real ghostX: 0      // centre, screen coordinates
    property real ghostY: 0
    property real ghostSize: 48
    property bool ghostRemove: false
    property int poofs: 0
    property var dockWindow     // the overlay draws on the dock's screen
    readonly property bool needed: ghostShown || poofs > 0

    flags: Qt.FramelessWindowHint | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    visible: false
    width: Screen.width
    height: Screen.height

    Component.onCompleted: {
        bridge.setupLayerWindow(fx, "dock", "overlay", false);
        bridge.placeLayerWindow(fx, "top bottom left right", 0, 0, 0, 0, -1);
        warmUp.start();
    }
    // Map the surface once at startup, so the first drag doesn't wait for it to appear.
    Timer {
        id: warmUp
        interval: 1500
        onTriggered: {
            bridge.setLayerScreenLike(fx, fx.dockWindow);
            fx.visible = true;
            hideLater.restart();
        }
    }
    onNeededChanged: {
        if (needed) {
            hideLater.stop();
            bridge.setLayerScreenLike(fx, dockWindow);
            visible = true;
        } else {
            hideLater.restart();
        }
    }
    Timer {
        id: hideLater
        interval: 400
        onTriggered: if (!fx.needed) fx.visible = false
    }

    function poofAt(x, y, size) {
        if (!visible)
            bridge.setLayerScreenLike(fx, dockWindow);
        const p = poofComponent.createObject(stage, { cx: x, cy: y, size: size });
        poofs++;
        visible = true;
        p.finished.connect(function () {
            fx.poofs--;
            p.destroy();
        });
        p.start();
    }

    Component {
        id: poofComponent
        Poof {}
    }

    Item {
        id: stage
        anchors.fill: parent

        Item {
            id: ghost
            visible: fx.ghostShown
            width: fx.ghostSize
            height: fx.ghostSize
            x: fx.ghostX - width / 2
            y: fx.ghostY - height / 2
            Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            Item {
                anchors.fill: parent
                opacity: fx.ghostRemove ? 0.5 : 0.95
                Behavior on opacity { NumberAnimation { duration: 140 } }
                Image {
                    anchors.fill: parent
                    visible: fx.ghostKind === "image"
                    source: visible ? fx.ghostSource : ""
                    smooth: true
                    mipmap: true
                }
                Loader {
                    anchors.fill: parent
                    active: fx.ghostShown && fx.ghostKind === "calendar"
                    sourceComponent: CalendarTile {}
                }
                Loader {
                    anchors.fill: parent
                    active: fx.ghostShown && fx.ghostKind === "weather"
                    sourceComponent: WeatherTile {
                        weather: fx.weather
                        active: true
                    }
                }
                Loader {
                    anchors.fill: parent
                    active: fx.ghostShown && (fx.ghostKind === "system" || fx.ghostKind === "trash")
                    sourceComponent: SystemTile {
                        kind: fx.ghostKind === "trash" ? "trash" : fx.ghostSystem
                        full: bridge.trashCount > 0
                    }
                }
                Rectangle {
                    visible: fx.ghostKind === "separator"
                    anchors.centerIn: parent
                    width: 2.5
                    height: parent.height * 0.7
                    radius: 1.25
                    color: settings.separatorColor
                }
            }
            // About to be removed: a little puff on the corner says so.
            Item {
                visible: fx.ghostRemove
                width: parent.width * 0.42
                height: width
                x: parent.width - width * 0.7
                y: -height * 0.3
                Repeater {
                    model: [[0.0, 0.35, 0.55], [0.28, 0.12, 0.62], [0.5, 0.36, 0.5], [0.18, 0.45, 0.5]]
                    delegate: Rectangle {
                        required property var modelData
                        x: modelData[0] * parent.width
                        y: modelData[1] * parent.height
                        width: modelData[2] * parent.width
                        height: width
                        radius: width / 2
                        color: "#f4f6f9"
                        border.color: Qt.rgba(0, 0, 0, 0.15)
                        border.width: 1
                    }
                }
            }
        }
    }
}
