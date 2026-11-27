import QtQuick
import org.kde.taskmanager as TaskManager
import org.kde.pipewire as PipeWire

// Live thumbnails of an app's windows, for the preview popup. Each thumbnail streams its
// window from KWin over PipeWire while it exists; the dock empties `windows` when the popup
// closes, so nothing streams at rest.
Item {
    id: view

    property var windows: []   // [{uuid, title, row, child, active, minimized}]
    property Item dock
    readonly property real thumbW: settings.previewWidth
    readonly property real thumbH: Math.round(thumbW * 0.6)
    readonly property int cols: Math.max(1, Math.min(windows.length, 4))
    readonly property int rows: Math.max(1, Math.ceil(windows.length / cols))

    implicitWidth: cols * thumbW + (cols - 1) * 10
    implicitHeight: rows * (thumbH + 26) + (rows - 1) * 10

    Flow {
        width: view.implicitWidth
        spacing: 10
        Repeater {
            model: view.windows
            delegate: Item {
                id: thumb
                required property var modelData
                width: view.thumbW
                height: view.thumbH + 26

                TaskManager.ScreencastingRequest {
                    id: stream
                    uuid: thumb.modelData.uuid
                }

                Text {
                    width: parent.width - 24
                    text: thumb.modelData.title
                    elide: Text.ElideRight
                    color: "white"
                    font.pixelSize: 12
                    font.weight: thumb.modelData.active ? Font.DemiBold : Font.Normal
                }
                Rectangle {  // close the window
                    anchors.right: parent.right
                    width: 18
                    height: 18
                    radius: 9
                    color: closeArea.containsMouse ? "#ff5f57" : Qt.rgba(1, 1, 1, 0.14)
                    Text {
                        anchors.centerIn: parent
                        text: "×"
                        color: "white"
                        font.pixelSize: 13
                    }
                    MouseArea {
                        id: closeArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: view.dock.closeWindow(thumb.modelData.row, thumb.modelData.child)
                    }
                }

                Rectangle {
                    id: frame
                    y: 24
                    width: parent.width
                    height: view.thumbH
                    radius: 8
                    color: Qt.rgba(0, 0, 0, 0.3)
                    border.color: pick.containsMouse ? Qt.rgba(1, 1, 1, 0.55) : Qt.rgba(1, 1, 1, 0.12)
                    border.width: pick.containsMouse ? 2 : 1
                    clip: true

                    PipeWire.PipeWireSourceItem {
                        id: picture
                        anchors.fill: parent
                        anchors.margins: 3
                        nodeId: stream.nodeId
                        visible: nodeId > 0
                    }
                    Image {  // until the stream starts, or if it can't
                        anchors.centerIn: parent
                        visible: !picture.visible
                        width: Math.min(parent.width, parent.height) * 0.4
                        height: width
                        source: thumb.modelData.icon
                        sourceSize: Qt.size(width * 2, height * 2)
                    }
                    Text {
                        visible: thumb.modelData.minimized
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottomMargin: 6
                        text: "minimized"
                        color: Qt.rgba(1, 1, 1, 0.7)
                        font.pixelSize: 10
                    }
                    MouseArea {
                        id: pick
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: view.dock.activateWindow(thumb.modelData.row, thumb.modelData.child)
                    }
                }
            }
        }
    }
}
