import QtQuick

// A drawer on the dock: a frosted tile showing the first four apps inside, like a folder
// on a phone. Drawn in a 100×100 box and scaled.
Item {
    id: tile
    property string name
    readonly property var apps: (bridge.drawerRevision, bridge.drawerApps(name))

    Item {
        width: 100
        height: 100
        scale: tile.width / 100
        transformOrigin: Item.TopLeft
        Rectangle {
            x: 6; y: 6; width: 88; height: 88; radius: 21
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0.85, 0.88, 0.94, 0.55) }
                GradientStop { position: 1; color: Qt.rgba(0.55, 0.60, 0.70, 0.55) }
            }
            border.color: Qt.rgba(1, 1, 1, 0.35)
            border.width: 0.8
        }
        Grid {
            x: 17; y: 17
            columns: 2
            spacing: 8
            Repeater {
                model: 4
                delegate: Item {
                    required property int index
                    width: 29; height: 29
                    Image {
                        anchors.fill: parent
                        visible: tile.apps.length > index
                        source: visible ? "image://icon/" + tile.apps[index].icon : ""
                        sourceSize: Qt.size(96, 96)
                        smooth: true
                    }
                    Rectangle {  // empty slots
                        anchors.fill: parent
                        visible: tile.apps.length <= index
                        radius: 7
                        color: Qt.rgba(1, 1, 1, 0.18)
                    }
                }
            }
        }
    }
}
