import QtQuick

// The cartoon puff of smoke when an icon is dragged off the dock: a cloud that bursts
// outwards and fades, with a few sparks. Lives on the effects overlay.
Item {
    id: poof

    property real cx: 0
    property real cy: 0
    property real size: 64
    property real t: 0
    signal finished()

    x: cx
    y: cy

    function start() { anim.start(); }

    NumberAnimation {
        id: anim
        target: poof
        property: "t"
        from: 0
        to: 1
        duration: 620
        easing.type: Easing.Linear
        onFinished: poof.finished()
    }

    readonly property real burst: 1 - Math.pow(1 - t, 3)     // fast out, slow settle
    readonly property real fade: Math.max(0, 1 - Math.pow(t, 1.6))

    // the middle of the cloud
    Rectangle {
        readonly property real d: poof.size * (0.45 + 0.35 * poof.burst)
        x: -d / 2
        y: -d / 2
        width: d
        height: d
        radius: d / 2
        gradient: Gradient {
            GradientStop { position: 0; color: "#ffffff" }
            GradientStop { position: 1; color: "#d5dbe3" }
        }
        border.color: Qt.rgba(0.35, 0.38, 0.45, 0.5)
        border.width: Math.max(1, poof.size * 0.02)
        opacity: poof.fade * (1 - poof.t * 0.5)
    }
    // puffs around it
    Repeater {
        model: 9
        delegate: Rectangle {
            required property int index
            readonly property real angle: index * 40 + (index % 2) * 13
            readonly property real dist: poof.size * (0.12 + 0.36 * poof.burst) * (index % 3 === 0 ? 1.15 : 0.95)
            readonly property real d: poof.size * (0.26 + 0.18 * poof.burst) * (index % 2 ? 0.85 : 1.1)
            x: Math.cos(angle * Math.PI / 180) * dist - d / 2
            y: Math.sin(angle * Math.PI / 180) * dist * 0.85 - d / 2 - poof.size * 0.08 * poof.burst
            width: d
            height: d
            radius: d / 2
            gradient: Gradient {
                GradientStop { position: 0; color: "#ffffff" }
                GradientStop { position: 1; color: "#d5dbe3" }
            }
            border.color: Qt.rgba(0.35, 0.38, 0.45, 0.55)
            border.width: Math.max(1, poof.size * 0.02)
            opacity: poof.fade
        }
    }
    // sparks
    Repeater {
        model: 7
        delegate: Rectangle {
            required property int index
            readonly property real angle: index * 51 + 20
            readonly property real dist: poof.size * (0.2 + 0.75 * poof.burst)
            x: Math.cos(angle * Math.PI / 180) * dist - 2
            y: Math.sin(angle * Math.PI / 180) * dist - 2
            width: 4
            height: 4
            radius: 2
            color: "#ffffff"
            opacity: Math.max(0, 1 - poof.t * 1.8)
        }
    }
}
