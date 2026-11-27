import QtQuick
import "Wx.js" as Wx

// The forecast popup: now, the next twelve hours and the week ahead.
Item {
    id: view

    property var weather   // WeatherData
    property real t: 0     // animation clock for the big picture
    // Whether this locale shows 3 PM rather than 15:00.
    readonly property bool twelveHour: new Date(2000, 0, 1, 15, 0).toLocaleTimeString(Qt.locale(), Locale.ShortFormat).indexOf("15") < 0

    implicitWidth: 360
    implicitHeight: weather.configured && weather.ready ? 488 : 150

    FrameAnimation {
        running: view.visible && view.weather.configured && settings.weatherAnimation !== "off"
        onTriggered: view.t += frameTime
    }

    function tempColor(v) {
        // in °C; blue when cold, green when mild, yellow when warm, orange when hot
        const c = weather.imperial ? (v - 32) * 5 / 9 : v;
        const stops = [[-10, [0.55, 0.75, 1.0]], [5, [0.45, 0.85, 0.95]], [15, [0.5, 0.88, 0.62]],
                       [23, [1.0, 0.82, 0.38]], [32, [1.0, 0.52, 0.27]]];
        if (c <= stops[0][0]) return Qt.rgba(stops[0][1][0], stops[0][1][1], stops[0][1][2], 1);
        for (let i = 1; i < stops.length; ++i) {
            if (c <= stops[i][0]) {
                const f = (c - stops[i - 1][0]) / (stops[i][0] - stops[i - 1][0]);
                const a = stops[i - 1][1], b = stops[i][1];
                return Qt.rgba(a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f, 1);
            }
        }
        const last = stops[stops.length - 1][1];
        return Qt.rgba(last[0], last[1], last[2], 1);
    }

    // ---- not set up yet ----
    Column {
        visible: !view.weather.configured || (!view.weather.ready && view.weather.error !== "")
        anchors.centerIn: parent
        spacing: 12
        width: parent.width - 20
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: "white"
            font.pixelSize: 15
            text: !view.weather.configured ? "Where are you? Pick a place and the forecast appears here."
                                            : view.weather.error
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: label.implicitWidth + 28
            height: 30
            radius: 15
            color: area.containsMouse ? "#4aa3ff" : "#2f8cf0"
            Text {
                id: label
                anchors.centerIn: parent
                text: view.weather.configured ? "Try Again" : "Set Location…"
                color: "white"
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                onClicked: view.weather.configured ? view.weather.refresh() : bridge.showSettings("Widgets")
            }
        }
    }

    Column {
        visible: view.weather.configured && view.weather.ready
        width: parent.width
        spacing: 10

        // ---- now ----
        Item {
            width: parent.width
            height: 96
            Rectangle {
                id: skyTile
                width: 96
                height: 96
                radius: 22
                readonly property var colors: Wx.sky(view.weather.kind, view.weather.night)
                gradient: Gradient {
                    GradientStop { position: 0; color: skyTile.colors[0] }
                    GradientStop { position: 1; color: skyTile.colors[1] }
                }
                border.color: Qt.rgba(1, 1, 1, 0.15)
                WeatherScene {
                    kind: view.weather.kind
                    night: view.weather.night
                    t: view.t
                    scale: 0.96
                    transformOrigin: Item.TopLeft
                    x: 2
                    y: 2
                }
            }
            Column {
                anchors.left: skyTile.right
                anchors.leftMargin: 14
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: view.weather.place
                    color: "white"
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                }
                Row {
                    spacing: 10
                    Text {
                        text: Math.round(view.weather.temperature) + "°"
                        color: "white"
                        font.pixelSize: 40
                        font.weight: Font.Light
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            text: view.weather.condition.text
                            color: "white"
                            font.pixelSize: 14
                        }
                        Text {
                            text: view.weather.daily.length > 0
                                  ? "H " + Math.round(view.weather.daily[0].max) + "°  L " + Math.round(view.weather.daily[0].min)
                                    + "°  ·  feels " + Math.round(view.weather.feelsLike) + "°"
                                  : ""
                            color: Qt.rgba(1, 1, 1, 0.6)
                            font.pixelSize: 12
                        }
                    }
                }
            }
        }

        // ---- the next twelve hours ----
        Rectangle {
            width: parent.width
            height: 86
            radius: 12
            color: Qt.rgba(1, 1, 1, 0.06)
            Row {
                anchors.centerIn: parent
                Repeater {
                    model: view.weather.hourly.slice(0, 12)
                    delegate: Column {
                        required property var modelData
                        required property int index
                        width: 27.5
                        spacing: 3
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: index === 0 ? "Now" : Wx.hourLabel(modelData.time, view.twelveHour)
                            color: Qt.rgba(1, 1, 1, index === 0 ? 0.95 : 0.6)
                            font.pixelSize: 10
                            font.weight: index === 0 ? Font.DemiBold : Font.Normal
                        }
                        Item {
                            width: 26
                            height: 24
                            anchors.horizontalCenter: parent.horizontalCenter
                            WeatherScene {
                                kind: Wx.describe(modelData.code).kind
                                night: modelData.night
                                t: 0
                                scale: 0.26
                                transformOrigin: Item.TopLeft
                                x: 0
                                y: -1
                            }
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Math.round(modelData.temp) + "°"
                            color: "white"
                            font.pixelSize: 12
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.pop >= 20 ? modelData.pop + "%" : " "
                            color: "#7cc4ff"
                            font.pixelSize: 9
                        }
                    }
                }
            }
        }

        // ---- the week ----
        Column {
            id: week
            width: parent.width
            readonly property real lo: view.weather.daily.length ? Math.min.apply(null, view.weather.daily.map(d => d.min)) : 0
            readonly property real hi: view.weather.daily.length ? Math.max.apply(null, view.weather.daily.map(d => d.max)) : 1
            Repeater {
                model: view.weather.daily
                delegate: Item {
                    required property var modelData
                    required property int index
                    width: week.width
                    height: 31
                    Rectangle {
                        visible: index > 0
                        width: parent.width
                        height: 1
                        color: Qt.rgba(1, 1, 1, 0.07)
                    }
                    Text {
                        x: 4
                        anchors.verticalCenter: parent.verticalCenter
                        width: 50
                        text: Wx.dayName(modelData.date, index)
                        color: "white"
                        font.pixelSize: 13
                        font.weight: index === 0 ? Font.DemiBold : Font.Normal
                    }
                    Item {
                        x: 56
                        width: 28
                        height: 28
                        anchors.verticalCenter: parent.verticalCenter
                        WeatherScene {
                            kind: Wx.describe(modelData.code).kind
                            t: 0
                            scale: 0.28
                            transformOrigin: Item.TopLeft
                        }
                    }
                    Text {
                        x: 88
                        width: 34
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.pop >= 20 ? modelData.pop + "%" : ""
                        color: "#7cc4ff"
                        font.pixelSize: 11
                    }
                    Text {
                        x: 124
                        width: 36
                        anchors.verticalCenter: parent.verticalCenter
                        horizontalAlignment: Text.AlignRight
                        text: Math.round(modelData.min) + "°"
                        color: Qt.rgba(1, 1, 1, 0.55)
                        font.pixelSize: 13
                    }
                    // the day's range against the whole week's
                    Rectangle {
                        id: track
                        x: 168
                        width: parent.width - 168 - 44
                        height: 5
                        radius: 2.5
                        anchors.verticalCenter: parent.verticalCenter
                        color: Qt.rgba(1, 1, 1, 0.12)
                        readonly property real span: Math.max(1, week.hi - week.lo)
                        Rectangle {
                            x: track.width * (modelData.min - week.lo) / track.span
                            width: Math.max(5, track.width * (modelData.max - modelData.min) / track.span)
                            height: parent.height
                            radius: parent.radius
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: view.tempColor(modelData.min) }
                                GradientStop { position: 1; color: view.tempColor(modelData.max) }
                            }
                        }
                        Rectangle {  // where it is now
                            visible: index === 0
                            width: 9
                            height: 9
                            radius: 4.5
                            color: "white"
                            border.color: Qt.rgba(0, 0, 0, 0.4)
                            anchors.verticalCenter: parent.verticalCenter
                            x: track.width * (view.weather.temperature - week.lo) / track.span - width / 2
                        }
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        text: Math.round(modelData.max) + "°"
                        color: "white"
                        font.pixelSize: 13
                    }
                }
            }
        }

        // ---- details ----
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: Qt.rgba(1, 1, 1, 0.6)
            font.pixelSize: 11
            text: view.weather.daily.length === 0 ? "" :
                  "☀ " + Wx.clock(view.weather.daily[0].sunrise) + "  ·  ☾ " + Wx.clock(view.weather.daily[0].sunset)
                  + "  ·  wind " + Math.round(view.weather.wind) + " " + view.weather.windUnit + " " + Wx.compass(view.weather.windDirection)
                  + "  ·  humidity " + view.weather.humidity + "%  ·  UV " + Math.round(view.weather.daily[0].uv)
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            color: Qt.rgba(1, 1, 1, 0.32)
            font.pixelSize: 10
            text: "Open-Meteo" + (view.weather.updated ? "  ·  updated " + view.weather.updated.toLocaleTimeString(Qt.locale(), Locale.ShortFormat) : "")
        }
    }
}
