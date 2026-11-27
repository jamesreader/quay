import QtQuick
import QtQuick.Effects

// One app on the dock: its icon, running indicator, badge and progress bar. Positioned by
// the dock from its slot, so it slides smoothly when things move around.
Item {
    id: cell

    required property int index
    required property var model
    property Item dock

    readonly property string key: dock.rowKeys[index] || ""
    readonly property string appKey: dock.appKey(model.LauncherUrlWithoutIcon, model.AppId)
    readonly property var slot: key !== "" ? dock.shown[key] : undefined
    readonly property real a: slot ? dock.mapPos(slot.start) : 0
    readonly property real b: slot ? dock.mapPos(slot.start + slot.size) : 0
    readonly property real extent: Math.max(0, b - a)
    readonly property bool running: model.IsWindow === true || model.IsGroupParent === true
    readonly property bool active: model.IsActive === true || (model.IsGroupParent === true && dock.groupHasActive(index))
    readonly property int windows: model.IsGroupParent === true ? model.ChildCount : running ? 1 : 0
    readonly property string label: model.AppName || model.display || ""
    readonly property real bounce: dock.bounceOffset(appKey)
    readonly property bool pressed: dock.pressedKey !== "" && dock.pressedKey === key
    readonly property bool dropTarget: dock.extTargetKey !== "" && dock.extTargetKey === key
    // Your own icon for this app if you picked one, else the app's.
    readonly property string customIcon: (bridge.iconRevision, bridge.customIcon(appKey))
    readonly property string iconSource: customIcon !== "" ? "image://icon/" + customIcon
                                                           : bridge.iconUrl(model.decoration, key || ("row" + index))

    visible: slot !== undefined && key !== dock.dragKey && extent > 0.5
    x: dock.vertical ? dock.crossPos(dock.edgeGap + dock.floor + bounce, extent) : dock.s0 + a
    y: dock.vertical ? dock.s0 + a : dock.crossPos(dock.edgeGap + dock.floor + bounce, extent)
    width: extent
    height: extent

    // A soft light behind an app you're dropping files onto.
    Rectangle {
        anchors.centerIn: parent
        width: parent.width * 1.15
        height: width
        radius: width / 2
        color: Qt.rgba(1, 1, 1, 0.22)
        visible: cell.dropTarget
    }

    Image {
        id: icon
        anchors.fill: parent
        // Rendered once at the largest size; the GPU scales it smoothly.
        source: cell.iconSource
        sourceSize: Qt.size(cell.dock.maxSize * cell.dock.dpr, cell.dock.maxSize * cell.dock.dpr)
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
        scale: cell.dropTarget ? 1.08 : 1
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        layer.enabled: cell.pressed && settings.clickDarken
        layer.effect: MultiEffect { brightness: -0.38 }
    }

    // Running indicator, between the icon and the screen edge. It doesn't bounce.
    Indicator {
        id: indicator
        visible: cell.running && style !== "none" && settings.dotSize > 0
        windows: cell.windows
        active: cell.active
        extent: cell.extent
        vertical: cell.dock.vertical
        readonly property real gap: cell.dock.edgeGap + cell.dock.floor
        readonly property real thick: cell.dock.vertical ? width : height
        // From the icon's edge to the indicator's centre: the middle of the gap, or a set
        // distance from the screen edge (0 = touching it, like MyDockFinder).
        readonly property real fromIcon: settings.indicatorEdgeGap < 0
                                         ? gap * (cell.dock.floor > 0 ? 0.62 : 0.5)
                                         : Math.max(0, gap - settings.indicatorEdgeGap - thick / 2)
        readonly property real outward: cell.extent + cell.bounce + fromIcon
        readonly property real inward: -cell.bounce - fromIcon
        x: cell.dock.edge === "right" ? outward - width / 2 : cell.dock.edge === "left" ? inward - width / 2
           : (cell.extent - width) / 2
        y: cell.dock.vertical ? (cell.extent - height) / 2 : outward - height / 2
    }

    // Badge and progress, from apps that use the LauncherEntry D-Bus API
    // (Discord, Telegram, Thunderbird, downloads...).
    readonly property var badgeInfo: (bridge.badgeRevision, bridge.badge(cell.key))

    Rectangle {
        id: badge
        readonly property real d: Math.max(14, cell.extent * 0.36)
        readonly property int count: cell.badgeInfo.count || 0
        visible: cell.badgeInfo.countVisible === true && count > 0
        height: d
        width: Math.max(d, countLabel.implicitWidth + d * 0.55)
        radius: d / 2
        color: "#ff3b30"
        border.color: Qt.rgba(0, 0, 0, 0.25)
        border.width: 1
        x: cell.extent - width * 0.78
        y: -height * 0.22
        Text {
            id: countLabel
            anchors.centerIn: parent
            text: badge.count > 99 ? "99+" : badge.count
            color: "white"
            font.pixelSize: badge.d * 0.6
            font.bold: true
        }
    }

    Rectangle {
        visible: cell.badgeInfo.progressVisible === true
        anchors.horizontalCenter: parent.horizontalCenter
        width: cell.extent * 0.78
        height: Math.max(4, cell.extent * 0.09)
        y: cell.extent * 0.82 - height / 2
        radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.6)
        border.color: Qt.rgba(1, 1, 1, 0.35)
        border.width: 1
        Rectangle {
            x: 1
            y: 1
            height: parent.height - 2
            width: (parent.width - 2) * Math.max(0, Math.min(1, cell.badgeInfo.progress || 0))
            radius: height / 2
            color: "#3daee9"
        }
    }
}
