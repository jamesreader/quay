import QtQuick

// What's in a drawer, as a grid of apps. Click one to open it.
Item {
    id: view
    property string name
    signal launched()
    readonly property var apps: (bridge.drawerRevision, bridge.drawerApps(name))
    readonly property int cols: Math.max(1, Math.min(5, apps.length))

    implicitWidth: Math.max(260, cols * 96)
    implicitHeight: 34 + Math.max(1, Math.ceil(apps.length / cols)) * 100

    Text {
        x: 4
        text: view.name
        color: "white"
        font.pixelSize: 15
        font.weight: Font.DemiBold
    }
    Text {
        anchors.right: parent.right
        anchors.rightMargin: 4
        text: "Edit…"
        color: editArea.containsMouse ? "#9ccfff" : Qt.rgba(1, 1, 1, 0.6)
        font.pixelSize: 12
        MouseArea {
            id: editArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: bridge.showSettings("Items:drawer:" + view.name)
        }
    }
    Text {
        visible: view.apps.length === 0
        y: 50
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: "Empty. Right-click an app on the dock → Add to Drawer, or click Edit."
        color: Qt.rgba(1, 1, 1, 0.6)
        font.pixelSize: 12
    }
    Grid {
        y: 34
        columns: view.cols
        Repeater {
            model: view.apps
            delegate: Item {
                id: app
                required property var modelData
                width: 96
                height: 100
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 3
                    radius: 12
                    color: area.containsMouse ? Qt.rgba(1, 1, 1, area.pressed ? 0.2 : 0.1) : "transparent"
                }
                Image {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 8
                    width: 56; height: 56
                    source: "image://icon/" + app.modelData.icon
                    sourceSize: Qt.size(112, 112)
                    smooth: true
                    scale: area.pressed ? 0.92 : 1
                    Behavior on scale { NumberAnimation { duration: 100 } }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 70
                    width: 88
                    horizontalAlignment: Text.AlignHCenter
                    text: app.modelData.name
                    color: "white"
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        bridge.launchApp(app.modelData.id);
                        view.launched();
                    }
                }
            }
        }
    }
}
