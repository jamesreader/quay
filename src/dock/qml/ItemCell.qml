import QtQuick
import QtQuick.Effects

// Anything on the dock that isn't an app: a separator, a blank space, the calendar, the
// weather, the trash, a system action or a folder.
Item {
    id: cell

    required property string key
    required property string kind
    required property string itemId
    required property string name
    required property string icon
    required property string url
    required property int configIndex
    property Item dock

    readonly property var slot: dock.shown[key]
    readonly property real a: slot ? dock.mapPos(slot.start) : 0
    readonly property real b: slot ? dock.mapPos(slot.start + slot.size) : 0
    readonly property real extent: Math.max(0, b - a)
    readonly property bool isSeparator: kind === "separator"
    readonly property bool isWidget: kind === "widget"
    readonly property real bounce: dock.bounceOffset(key)
    readonly property bool pressed: dock.pressedKey !== "" && dock.pressedKey === key
    readonly property bool dropTarget: dock.extTargetKey !== "" && dock.extTargetKey === key
    readonly property string customIcon: (bridge.iconRevision, bridge.customIcon(key.split("#")[0]))
    readonly property string iconSource: customIcon !== "" ? "image://icon/" + customIcon
                                         : kind === "widget" && itemId === "trash"
                                         ? "image://icon/" + (bridge.trashCount > 0 ? "user-trash-full" : "user-trash")
                                         : "image://icon/" + icon
    // What the label above the icon says.
    readonly property string label: {
        if (kind === "widget" && itemId === "trash")
            return bridge.trashCount === 0 ? "Trash" : bridge.trashCount === 1 ? "Trash · 1 item" : "Trash · " + bridge.trashCount + " items";
        if (kind === "widget" && itemId === "calendar")
            return Qt.formatDate(new Date(), "dddd, d MMMM");
        if (kind === "widget" && itemId === "weather") {
            const w = dock.weather;
            if (!w.configured)
                return "Weather · click to choose a place";
            return w.ready ? Math.round(w.temperature) + "° " + w.condition.text + " · " + w.place : "Weather · " + w.place;
        }
        if (kind === "space" || kind === "separator")
            return "";
        if (kind === "drawer")
            return name + " · " + bridge.drawerApps(name).length + " apps";
        return name;
    }

    visible: slot !== undefined && key !== dock.dragKey && extent > 0.5
    // Separators keep a fixed cross size; everything else grows like an icon.
    readonly property real crossSize: isSeparator ? dock.baseSize : extent
    x: dock.vertical ? dock.crossPos(dock.edgeGap + dock.floor + (isSeparator ? 0 : bounce), crossSize) : dock.s0 + a
    y: dock.vertical ? dock.s0 + a : dock.crossPos(dock.edgeGap + dock.floor + (isSeparator ? 0 : bounce), crossSize)
    width: dock.vertical ? crossSize : extent
    height: dock.vertical ? extent : crossSize

    // Separator: a short, thin, rounded line across the dock.
    Rectangle {
        visible: cell.isSeparator
        readonly property real len: cell.dock.baseSize * 0.7
        anchors.centerIn: parent
        width: cell.dock.vertical ? len : 1.5
        height: cell.dock.vertical ? 1.5 : len
        radius: 1
        color: cell.dock.separatorColor
    }

    Rectangle {  // a soft light behind the trash (or a folder) while you drop onto it
        anchors.centerIn: parent
        width: parent.width * 1.15
        height: width
        radius: width / 2
        color: Qt.rgba(1, 1, 1, 0.22)
        visible: cell.dropTarget
    }

    Item {
        id: face
        anchors.fill: parent
        visible: !cell.isSeparator && cell.kind !== "space"
        scale: cell.dropTarget ? 1.1 : 1
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        layer.enabled: cell.pressed && settings.clickDarken
        layer.effect: MultiEffect { brightness: -0.38 }
        transform: Scale {
            id: gulpScale
            origin.x: face.width / 2
            origin.y: face.height / 2
        }

        Loader {
            anchors.fill: parent
            active: cell.kind === "drawer"
            sourceComponent: DrawerTile { name: cell.itemId }
        }
        Loader {
            anchors.fill: parent
            active: cell.isWidget && cell.itemId === "calendar"
            sourceComponent: CalendarTile {}
        }
        Loader {
            anchors.fill: parent
            active: cell.isWidget && cell.itemId === "weather"
            sourceComponent: WeatherTile {
                weather: cell.dock.weather
                active: cell.dock.hovering || cell.dock.popupKey !== ""
                frozen: cell.dock.hideT > 0.98
            }
        }
        // Quay's own drawn icons for system actions and the trash (unless you picked one).
        readonly property bool drawn: cell.customIcon === "" && (cell.kind === "system" || (cell.isWidget && cell.itemId === "trash"))
        Loader {
            anchors.fill: parent
            active: face.drawn
            sourceComponent: SystemTile {
                kind: cell.kind === "system" ? cell.itemId : "trash"
                full: bridge.trashCount > 0
                hovered: cell.dock.hovering
            }
        }
        Image {
            anchors.fill: parent
            visible: !face.drawn && cell.kind !== "drawer" && !(cell.isWidget && (cell.itemId === "calendar" || cell.itemId === "weather"))
            source: visible ? cell.iconSource : ""
            sourceSize: Qt.size(cell.dock.maxSize * cell.dock.dpr, cell.dock.maxSize * cell.dock.dpr)
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
        }
    }

    // Trash: a little gulp when something lands in it.
    Connections {
        target: bridge
        function onTrashChanged() {
            if (cell.isWidget && cell.itemId === "trash")
                gulp.restart();
        }
    }
    SequentialAnimation {
        id: gulp
        ParallelAnimation {
            NumberAnimation { target: gulpScale; property: "xScale"; to: 1.14; duration: 110; easing.type: Easing.OutQuad }
            NumberAnimation { target: gulpScale; property: "yScale"; to: 0.9; duration: 110; easing.type: Easing.OutQuad }
        }
        ParallelAnimation {
            NumberAnimation { target: gulpScale; property: "xScale"; to: 1.0; duration: 300; easing.type: Easing.OutBack }
            NumberAnimation { target: gulpScale; property: "yScale"; to: 1.0; duration: 300; easing.type: Easing.OutBack }
        }
    }
}
