import QtQuick
import "Wx.js" as Wx

// The weather item on the dock: a small sky with the animated scene and the temperature.
// Drawn in a 100×100 box and scaled to the icon size, like the app icons.
Item {
    id: tile

    property var weather          // WeatherData
    property bool active: false   // the dock is in use: animate at full frame rate
    property bool frozen: false   // the dock is hidden: don't animate at all
    property real t: 0

    readonly property var colors: Wx.sky(weather.kind, weather.night)
    readonly property bool showTemp: weather.ready && settings.weatherShowTemperature
    readonly property bool animating: !frozen && weather.configured && visible
                                      && (settings.weatherAnimation === "always"
                                          || (settings.weatherAnimation === "hover" && active))

    // Full frame rate while the dock is in use; a calmer 25 fps at rest keeps it cheap.
    FrameAnimation {
        running: tile.animating && tile.active
        onTriggered: tile.t += frameTime
    }
    Timer {
        interval: 40
        repeat: true
        running: tile.animating && !tile.active
        onTriggered: tile.t += 0.04
    }

    Item {
        width: 100
        height: 100
        scale: tile.width / 100
        transformOrigin: Item.TopLeft

        Rectangle {
            id: sky
            x: 6
            y: 6
            width: 88
            height: 88
            radius: 21
            gradient: Gradient {
                GradientStop { position: 0; color: tile.colors[0] }
                GradientStop { position: 1; color: tile.colors[1] }
            }
            border.color: Qt.rgba(1, 1, 1, 0.16)
            border.width: 0.8

            Rectangle {  // lightning lights up the sky
                anchors.fill: parent
                radius: parent.radius
                color: "white"
                opacity: tile.weather.kind === "thunder" && (tile.t % 3.4) < 0.08 ? 0.3 : 0
            }
            Rectangle {  // a little gloss
                x: 4
                y: 3
                width: parent.width - 8
                height: parent.height * 0.42
                radius: parent.radius - 3
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.16) }
                    GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0) }
                }
            }
        }

        WeatherScene {
            kind: tile.weather.kind
            night: tile.weather.night
            t: tile.t
            x: tile.showTemp ? 16 : 6
            y: tile.showTemp ? 1 : 6
            scale: tile.showTemp ? 0.68 : 0.88
            transformOrigin: Item.TopLeft
        }

        Text {
            visible: tile.showTemp
            anchors.horizontalCenter: sky.horizontalCenter
            y: 62
            text: Math.round(tile.weather.temperature) + "°"
            color: "white"
            font.pixelSize: 25
            font.weight: Font.DemiBold
            style: Text.Raised
            styleColor: Qt.rgba(0, 0, 0, 0.25)
        }
    }
}
