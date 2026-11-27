import QtQuick

// The calendar item on the dock: today's weekday and date on a paper tile, like the macOS
// Calendar icon. Drawn in a 100×100 box and scaled to the icon size.
Item {
    id: tile

    property date now: new Date()

    // Check twice a minute, so the date turns over within half a minute of midnight.
    Timer {
        interval: 30000
        running: true
        repeat: true
        onTriggered: tile.now = new Date()
    }

    Item {
        width: 100
        height: 100
        scale: tile.width / 100
        transformOrigin: Item.TopLeft

        Rectangle {
            id: paper
            x: 6
            y: 6
            width: 88
            height: 88
            radius: 21
            gradient: Gradient {
                GradientStop { position: 0; color: "#ffffff" }
                GradientStop { position: 1; color: "#e9e9ee" }
            }
            border.color: Qt.rgba(0, 0, 0, 0.14)
            border.width: 0.8
        }
        Text {
            anchors.horizontalCenter: paper.horizontalCenter
            y: 15
            text: Qt.formatDate(tile.now, "ddd").toUpperCase()
            color: "#ff3b30"
            font.pixelSize: 15
            font.weight: Font.DemiBold
            font.letterSpacing: 1.2
        }
        Text {
            anchors.horizontalCenter: paper.horizontalCenter
            y: 28
            text: tile.now.getDate()
            color: "#1d1d1f"
            font.pixelSize: 50
            font.weight: Font.Light
        }
    }
}
