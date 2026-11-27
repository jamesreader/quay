import QtQuick
import QtQuick.Shapes
import QtQuick.Effects

// Drawn icons for Quay's own items: Launchpad, Present Windows, Show Desktop, the trash and
// the other system actions. Drawn in a 100×100 box and scaled, like the calendar tile.
Item {
    id: tile

    property string kind: "launchpad"   // a system action id, or "trash"
    property bool full: false           // trash has something in it
    property bool hovered: false        // a little life while the dock is in use

    readonly property var palettes: ({
        "launchpad": ["#5b6cff", "#2a2f8f"],
        "windows": ["#3ea0ff", "#1559c7"],
        "overview": ["#a46bff", "#5a2bb8"],
        "showdesktop": ["#55d0ff", "#1b7fd1"],
        "search": ["#7a8ba6", "#3c4860"],
        "launcher": ["#2fd1b5", "#11806f"],
        "lock": ["#ffd04d", "#e08a00"],
        "sleep": ["#6f78ff", "#2b2f86"],
        "logout": ["#ffa05a", "#d9541d"],
        "restart": ["#5ee08a", "#1d9a4e"],
        "shutdown": ["#ff6b6b", "#c42639"]
    })
    readonly property var colors: palettes[kind] || ["#7a8ba6", "#3c4860"]
    readonly property var symbols: ({
        "search": "search", "launcher": "start-here-kde-symbolic", "lock": "system-lock-screen-symbolic",
        "sleep": "system-suspend-symbolic", "logout": "system-log-out-symbolic",
        "restart": "system-reboot-symbolic", "shutdown": "system-shutdown-symbolic"
    })

    Item {
        width: 100
        height: 100
        scale: tile.width / 100
        transformOrigin: Item.TopLeft

        // ---- the tile (everything but the trash) ----
        Rectangle {
            id: base
            visible: tile.kind !== "trash"
            x: 6; y: 6; width: 88; height: 88; radius: 21
            gradient: Gradient {
                GradientStop { position: 0; color: tile.colors[0] }
                GradientStop { position: 1; color: tile.colors[1] }
            }
            border.color: Qt.rgba(1, 1, 1, 0.18)
            border.width: 0.8
            Rectangle {  // gloss
                x: 4; y: 3; width: parent.width - 8; height: parent.height * 0.45
                radius: parent.radius - 3
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.28) }
                    GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0) }
                }
            }
        }

        // ---- Launchpad: a grid of little apps ----
        Grid {
            visible: tile.kind === "launchpad"
            x: 22; y: 22
            columns: 3
            spacing: 6
            Repeater {
                model: ["#ff6b6b", "#ffb347", "#ffe066", "#5ee08a", "#4fd1ff", "#7a8bff", "#c38bff", "#ff8fd1", "#ffffff"]
                delegate: Rectangle {
                    required property string modelData
                    required property int index
                    width: 14; height: 14; radius: 4
                    color: modelData
                    scale: tile.hovered ? 1.0 + 0.08 * Math.sin(index) : 1
                    Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutBack } }
                }
            }
        }

        // ---- Present Windows: three windows, fanned out ----
        Repeater {
            model: tile.kind === "windows" || tile.kind === "overview" ? [[18, 30, -8], [34, 24, 0], [50, 32, 8]] : []
            delegate: Rectangle {
                required property var modelData
                x: modelData[0] + (tile.hovered ? (modelData[2] * 0.6) : 0)
                y: modelData[1]
                width: 34; height: 26; radius: 4
                rotation: modelData[2] * 0.5
                color: "#f4f8ff"
                border.color: Qt.rgba(0, 0, 0, 0.15)
                Behavior on x { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                Rectangle { width: parent.width; height: 6; radius: 4; color: "#c9d7ee" }
                Rectangle { x: 4; y: 10; width: parent.width - 8; height: 3; radius: 1.5; color: "#d9e3f3" }
                Rectangle { x: 4; y: 16; width: parent.width * 0.5; height: 3; radius: 1.5; color: "#d9e3f3" }
            }
        }

        // ---- Show Desktop: a landscape; the windows step aside ----
        Item {
            visible: tile.kind === "showdesktop"
            Shape {
                preferredRendererType: Shape.CurveRenderer
                ShapePath {  // hills
                    strokeWidth: -1
                    fillGradient: LinearGradient {
                        x1: 0; y1: 55; x2: 0; y2: 92
                        GradientStop { position: 0; color: "#6be38f" }
                        GradientStop { position: 1; color: "#1f9a55" }
                    }
                    PathSvg { path: "M 6 72 Q 30 50 52 66 Q 72 52 94 64 L 94 73 Q 94 94 73 94 L 27 94 Q 6 94 6 73 Z" }
                }
            }
            Rectangle {  // sun
                x: 64; y: 18; width: 16; height: 16; radius: 8
                color: "#fff3a8"
            }
            Rectangle {  // windows sliding off to the sides
                x: tile.hovered ? 8 : 18; y: 30; width: 26; height: 20; radius: 3
                color: Qt.rgba(1, 1, 1, 0.85)
                Behavior on x { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
            }
            Rectangle {
                x: tile.hovered ? 66 : 50; y: 38; width: 26; height: 20; radius: 3
                color: Qt.rgba(1, 1, 1, 0.7)
                Behavior on x { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
            }
        }

        // ---- the other actions: their symbol on the tile ----
        Image {
            visible: tile.symbols[tile.kind] !== undefined
            anchors.centerIn: base
            width: 46; height: 46
            source: visible ? "image://icon/" + tile.symbols[tile.kind] : ""
            sourceSize: Qt.size(128, 128)
            layer.enabled: visible
            layer.effect: MultiEffect {   // symbolic icons are dark: make them white
                colorization: 1.0
                colorizationColor: "white"
                brightness: 1.0
            }
        }

        // ---- the trash: a glassy bin ----
        Item {
            visible: tile.kind === "trash"
            Rectangle {  // paper, when there's something in it
                visible: tile.full
                x: 34; y: 16; width: 30; height: 22; radius: 8
                rotation: -12
                color: "#f7f3e8"
                border.color: Qt.rgba(0, 0, 0, 0.2)
            }
            Shape {
                preferredRendererType: Shape.CurveRenderer
                ShapePath {  // the bin, wider at the top
                    strokeWidth: 1.2
                    strokeColor: Qt.rgba(0.35, 0.42, 0.52, 0.9)
                    fillGradient: LinearGradient {
                        x1: 20; y1: 0; x2: 80; y2: 0
                        GradientStop { position: 0; color: Qt.rgba(0.78, 0.84, 0.93, 0.85) }
                        GradientStop { position: 0.5; color: Qt.rgba(0.97, 0.98, 1.0, 0.95) }
                        GradientStop { position: 1; color: Qt.rgba(0.66, 0.73, 0.85, 0.85) }
                    }
                    PathSvg { path: "M 22 28 L 78 28 L 71 90 Q 70 94 66 94 L 34 94 Q 30 94 29 90 Z" }
                }
                ShapePath {  // ribs
                    strokeWidth: 1.4
                    strokeColor: Qt.rgba(0.45, 0.52, 0.62, 0.7)
                    fillColor: "transparent"
                    PathSvg { path: "M 36 34 L 39 88 M 50 34 L 50 88 M 64 34 L 61 88" }
                }
            }
            Rectangle {  // the rim
                x: 18; y: 24; width: 64; height: 7; radius: 3.5
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "#c9d2de" }
                    GradientStop { position: 0.5; color: "#ffffff" }
                    GradientStop { position: 1; color: "#aeb8c6" }
                }
            }
        }
    }
}
