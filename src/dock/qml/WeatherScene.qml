import QtQuick
import QtQuick.Shapes
import "Wx.js" as Wx

// An animated weather picture drawn in a 100×100 box; scale it to any size.
// `t` is time in seconds and the scene is a pure function of it, so whoever owns `t`
// decides the frame rate (or freezes it).
Item {
    id: scene
    width: 100
    height: 100

    property string kind: "clear"
    property bool night: false
    property real t: 0

    readonly property bool hasSun: Wx.hasSun(kind) && !night
    readonly property bool hasMoon: Wx.hasSun(kind) && night
    readonly property bool solo: kind === "clear"
    readonly property bool rainy: kind === "rain" || kind === "heavy-rain" || kind === "drizzle"
                                  || kind === "sleet" || kind === "thunder"
    readonly property bool snowy: kind === "snow" || kind === "heavy-snow" || kind === "sleet"
    readonly property bool dark: kind === "thunder" || kind === "heavy-rain"
    readonly property bool overcast: !Wx.hasSun(kind) && kind !== "unset"
    readonly property int drops: kind === "drizzle" ? 5 : kind === "heavy-rain" || kind === "thunder" ? 11
                               : kind === "sleet" ? 5 : rainy ? 8 : 0
    readonly property int flakes: kind === "heavy-snow" ? 11 : kind === "sleet" ? 4 : snowy ? 8 : 0

    // A puffy cloud, 60×32, with a soft underside.
    component Cloud: Item {
        id: cloud
        property color topColor: "#ffffff"
        property color bottomColor: "#d7e1ec"
        width: 60
        height: 32
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                fillGradient: LinearGradient {
                    x1: 0; y1: 4; x2: 0; y2: 32
                    GradientStop { position: 0; color: cloud.topColor }
                    GradientStop { position: 1; color: cloud.bottomColor }
                }
                PathSvg { path: "M 10 32 A 10 10 0 0 1 8.5 13 A 14 14 0 0 1 31 5 A 12 12 0 0 1 50.5 13.5 A 9.5 9.5 0 0 1 51 32 Z" }
            }
        }
    }

    // ---- night sky: a few twinkling stars ----
    Repeater {
        model: scene.night && !scene.overcast ? [[18, 20, 1.6], [33, 10, 1.1], [82, 14, 1.4], [13, 46, 1.0], [88, 40, 1.2]] : []
        delegate: Rectangle {
            required property var modelData
            required property int index
            x: modelData[0]
            y: modelData[1]
            width: modelData[2] * 2
            height: width
            radius: width / 2
            color: "#fff8d8"
            opacity: 0.35 + 0.65 * Math.abs(Math.sin(scene.t * (0.9 + index * 0.23) + index * 1.7))
        }
    }

    // ---- sun ----
    Item {
        id: sun
        visible: scene.hasSun
        readonly property real r: scene.solo ? 19 : 14
        x: (scene.solo ? 50 : 37) - r
        y: (scene.solo ? 46 : 35) - r
        width: 2 * r
        height: 2 * r

        Rectangle {  // glow
            anchors.centerIn: parent
            width: parent.width + 16 + 4 * Math.sin(scene.t * 2.1)
            height: width
            radius: width / 2
            color: "#ffd54a"
            opacity: 0.22
        }
        Repeater {  // rays, slowly turning
            model: 10
            delegate: Item {
                required property int index
                anchors.centerIn: parent
                width: 0
                height: 0
                rotation: scene.t * 14 + index * 36
                Rectangle {
                    x: -width / 2
                    y: -sun.r - 4 - height - 1.5 * Math.sin(scene.t * 3 + index)
                    width: sun.r * 0.24
                    height: sun.r * 0.5
                    radius: width / 2
                    color: "#ffcf3f"
                }
            }
        }
        Rectangle {  // the disc
            anchors.fill: parent
            radius: width / 2
            gradient: Gradient {
                GradientStop { position: 0; color: "#ffe98a" }
                GradientStop { position: 1; color: "#ffa51f" }
            }
        }
    }

    // ---- moon ----
    Shape {
        id: moon
        visible: scene.hasMoon
        preferredRendererType: Shape.CurveRenderer
        width: 100
        height: 100
        // a gentle bob
        y: 1.2 * Math.sin(scene.t * 0.8)
        x: scene.solo ? 0 : -12
        scale: scene.solo ? 1.05 : 0.85
        transformOrigin: Item.Center
        ShapePath {
            strokeWidth: -1
            fillGradient: LinearGradient {
                x1: 40; y1: 22; x2: 70; y2: 60
                GradientStop { position: 0; color: "#fffbe0" }
                GradientStop { position: 1; color: "#e9dfae" }
            }
            PathSvg { path: "M 62.5 25.3 A 17 17 0 1 0 67 50.9 A 14 14 0 0 1 62.5 25.3 Z" }
        }
    }

    // ---- clouds ----
    Cloud {  // the one behind (overcast skies)
        visible: scene.overcast
        x: 26 + 2.5 * Math.sin(scene.t * 0.55 + 1.3)
        y: scene.rainy || scene.snowy ? 12 : 20
        scale: 0.85
        topColor: scene.dark ? "#7c8596" : "#c9d3de"
        bottomColor: scene.dark ? "#4d5565" : "#9aa7b6"
    }
    Cloud {  // the main one
        visible: scene.kind !== "clear" && scene.kind !== "unset"
        readonly property real drift: 3 * Math.sin(scene.t * 0.7)
        x: (scene.kind === "mostly-clear" ? 34 : scene.kind === "partly" ? 28 : 14) + drift
        y: scene.kind === "mostly-clear" ? 48 : scene.kind === "partly" ? 44 : scene.rainy || scene.snowy ? 24 : 34
        scale: scene.kind === "mostly-clear" ? 0.75 : 1.0
        topColor: scene.dark ? "#9aa2b1" : scene.night ? "#d5dbe4" : "#ffffff"
        bottomColor: scene.dark ? "#5e6676" : scene.night ? "#9ba6b5" : "#d4dfeb"
    }

    // ---- no location yet: a question mark on a cloud ----
    Cloud {
        visible: scene.kind === "unset"
        x: 20
        y: 30
        topColor: "#e9eef5"
        bottomColor: "#b8c3d1"
        Text {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 3
            text: "?"
            font.pixelSize: 22
            font.bold: true
            color: "#5c6b80"
        }
    }

    // ---- rain ----
    Repeater {
        model: scene.drops
        delegate: Rectangle {
            required property int index
            readonly property real speed: scene.kind === "drizzle" ? 26 : 46
            readonly property real phase: ((scene.t * speed + index * 11.7) % 34) / 34
            x: 24 + (index * 37 % 52) - phase * 4
            y: 56 + phase * 34
            width: scene.kind === "drizzle" ? 1.8 : 2.4
            height: scene.kind === "drizzle" ? 5 : 9
            radius: width / 2
            rotation: 14
            color: "#9fd6ff"
            opacity: 0.95 * (1 - phase * phase)
        }
    }

    // ---- snow ----
    Repeater {
        model: scene.flakes
        delegate: Rectangle {
            required property int index
            readonly property real phase: ((scene.t * 11 + index * 9.1) % 34) / 34
            x: 22 + (index * 41 % 56) + 3 * Math.sin(scene.t * 1.6 + index)
            y: 54 + phase * 36
            width: index % 3 === 0 ? 4.6 : 3.4
            height: width
            radius: width / 2
            color: "#ffffff"
            opacity: 1 - phase * phase
        }
    }

    // ---- lightning ----
    Shape {
        id: bolt
        visible: scene.kind === "thunder"
        preferredRendererType: Shape.CurveRenderer
        width: 100
        height: 100
        readonly property real cycle: scene.t % 3.4
        opacity: cycle < 0.10 || (cycle > 0.22 && cycle < 0.30) ? 1.0 : 0.0
        ShapePath {
            strokeWidth: 1
            strokeColor: "#fff6c2"
            fillColor: "#ffd43b"
            PathSvg { path: "M 54 52 L 44 70 L 51 70 L 45 88 L 62 64 L 54 64 L 60 52 Z" }
        }
    }

    // ---- fog: drifting bands ----
    Repeater {
        model: scene.kind === "fog" ? 3 : 0
        delegate: Rectangle {
            required property int index
            x: 14 + 6 * Math.sin(scene.t * 0.5 + index * 2.1)
            y: 64 + index * 9
            width: 72 - index * 8
            height: 4.5
            radius: 2.25
            color: "#f2f5f8"
            opacity: 0.75 - index * 0.15
        }
    }
}
