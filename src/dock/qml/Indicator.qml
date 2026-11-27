import QtQuick
import QtQuick.Shapes

// The running indicator under (or beside) an app's icon: a dot, one dot per window, a
// line, or a soft glow. The focused app can stand out in the accent colour.
Item {
    id: ind

    property string style: settings.indicatorStyle
    property int windows: 1
    property bool active: false
    property real extent: 48      // the icon's current size along the dock
    property bool vertical: false

    readonly property bool highlight: active && settings.activeIndicator
    readonly property color color: highlight ? settings.activeColor : settings.dotColor
    readonly property real dot: settings.dotSize * (highlight ? 1.25 : 1)
    // Size across the dock (thickness) and along it.
    readonly property real across: style === "glow" ? Math.max(6, dot * 2.4)
                                  : style === "line" ? Math.max(2, dot * 0.6) : dot
    readonly property real along: style === "glow" ? extent * 0.72
                                 : style === "line" ? extent * (highlight ? 0.46 : 0.34)
                                 : style === "dots" ? dot * (3 * Math.min(3, windows) - 1) / 2 + dot / 2
                                 : dot

    visible: style !== "none" && settings.dotSize > 0
    width: vertical ? across : along
    height: vertical ? along : across

    Behavior on opacity { NumberAnimation { duration: 180 } }

    // dot / dots
    Repeater {
        model: ind.style === "dot" ? 1 : ind.style === "dots" ? Math.max(1, Math.min(3, ind.windows)) : 0
        delegate: Rectangle {
            required property int index
            readonly property real step: ind.dot * 1.5
            width: ind.dot
            height: ind.dot
            radius: ind.dot / 2
            color: ind.color
            x: ind.vertical ? 0 : index * step
            y: ind.vertical ? index * step : 0
        }
    }

    // line
    Rectangle {
        visible: ind.style === "line"
        anchors.fill: parent
        radius: Math.min(width, height) / 2
        color: ind.color
    }

    // glow: a soft light on the dock's floor. A round radial gradient, squashed into an
    // ellipse along the dock.
    Shape {
        id: glow
        visible: ind.style === "glow"
        readonly property real d: Math.max(1, ind.along)
        width: d
        height: d
        x: (ind.width - d) / 2
        y: (ind.height - d) / 2
        preferredRendererType: Shape.CurveRenderer
        transform: Scale {
            origin.x: glow.d / 2
            origin.y: glow.d / 2
            xScale: ind.vertical ? ind.across / glow.d : 1
            yScale: ind.vertical ? 1 : ind.across / glow.d
        }
        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: glow.d / 2
                centerY: glow.d / 2
                centerRadius: glow.d / 2
                focalX: glow.d / 2
                focalY: glow.d / 2
                GradientStop { position: 0; color: Qt.rgba(ind.color.r, ind.color.g, ind.color.b, 0.95) }
                GradientStop { position: 0.4; color: Qt.rgba(ind.color.r, ind.color.g, ind.color.b, 0.4) }
                GradientStop { position: 1; color: Qt.rgba(ind.color.r, ind.color.g, ind.color.b, 0) }
            }
            PathRectangle {
                x: 0
                y: 0
                width: glow.d
                height: glow.d
                radius: glow.d / 2
            }
        }
    }
}
