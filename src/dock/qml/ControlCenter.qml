import QtQuick
import QtQuick.Controls as Controls
import org.kde.plasma.networkmanagement as PlasmaNM
import org.kde.bluezqt as BluezQt
import org.kde.notificationmanager as NotificationManager
import org.kde.plasma.private.mpris as Mpris

// The control centre popover: quick toggles, display and sound, and what's playing.
// Built on Plasma's own models (network, Bluetooth, notifications, media) plus `controls`
// (sound through wpctl, brightness through KDE's ScreenBrightness service).
Item {
    id: cc
    implicitWidth: 340
    implicitHeight: column.implicitHeight

    PlasmaNM.EnabledConnections { id: enabled }
    PlasmaNM.NetworkStatus { id: netStatus }
    NotificationManager.Settings {
        id: notifications
        live: true
    }
    Mpris.Mpris2Model { id: media }

    readonly property bool dnd: notifications.notificationsInhibitedUntil !== undefined
                                && notifications.notificationsInhibitedUntil > new Date()
    readonly property var player: media.currentPlayer

    // Night light and Keep Awake live outside QML: re-read when the popover shows.
    property var nightLight: ({})
    property bool awake: false
    property var power: ({})
    property string powerError: ""
    function refresh() {
        nightLight = bridge.nightLight();
        awake = bridge.keepAwake();
        power = bridge.powerProfile();
    }
    // The bar calls this each time the popover opens (the item itself stays visible).
    function opened() {
        powerError = "";
        refresh();
    }
    Component.onCompleted: refresh()
    Timer {
        id: refreshSoon
        interval: 1500
        onTriggered: cc.refresh()
    }

    function toggleDnd() {
        if (dnd) {
            notifications.notificationsInhibitedUntil = undefined;
            notifications.revokeApplicationInhibitions();
        } else {
            const d = new Date();
            d.setFullYear(d.getFullYear() + 1);   // "until I turn it off"
            notifications.notificationsInhibitedUntil = d;
        }
        notifications.save();
    }

    component Card: Rectangle {
        default property alias content: inner.data
        width: column.width
        height: inner.childrenRect.height + 20
        radius: 12
        color: Qt.rgba(1, 1, 1, 0.07)
        border.color: Qt.rgba(1, 1, 1, 0.06)
        Item {
            id: inner
            x: 12
            y: 10
            width: parent.width - 24
        }
    }

    component Tile: Rectangle {
        id: tile
        property string icon
        property string title
        property string subtitle
        property bool on: false
        signal toggled()
        signal more()
        width: (column.width - 8) / 2
        height: 60
        radius: 12
        color: Qt.rgba(1, 1, 1, 0.07)
        border.color: Qt.rgba(1, 1, 1, 0.06)
        Rectangle {
            id: knob
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            width: 34
            height: 34
            radius: 17
            color: tile.on ? "#2f8cf0" : Qt.rgba(1, 1, 1, 0.14)
            Behavior on color { ColorAnimation { duration: 150 } }
            Image {
                anchors.centerIn: parent
                width: 18
                height: 18
                source: "image://icon/" + tile.icon
                sourceSize: Qt.size(36, 36)
            }
            MouseArea {
                anchors.fill: parent
                onClicked: tile.toggled()
            }
        }
        Column {
            anchors.left: knob.right
            anchors.leftMargin: 9
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            Text {
                width: parent.width
                text: tile.title
                color: "white"
                font.pixelSize: 13
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: tile.subtitle
                color: Qt.rgba(1, 1, 1, 0.55)
                font.pixelSize: 11
                elide: Text.ElideRight
            }
        }
        MouseArea {  // the label opens the full settings page
            anchors.left: knob.right
            anchors.right: parent.right
            height: parent.height
            onClicked: tile.more()
        }
    }

    Column {
        id: column
        width: cc.width
        spacing: 8

        Row {
            spacing: 8
            Tile {
                icon: enabled.wirelessEnabled ? "network-wireless" : "network-wireless-disconnected"
                title: "Wi-Fi"
                subtitle: !enabled.wirelessHwEnabled ? "No Wi-Fi hardware" : enabled.wirelessEnabled ? "On" : "Off"
                on: enabled.wirelessEnabled && enabled.wirelessHwEnabled
                onToggled: controls.run("nmcli", ["radio", "wifi", enabled.wirelessEnabled ? "off" : "on"])
                onMore: bridge.openSystemSettings("kcm_networkmanagement")
            }
            Tile {
                icon: "preferences-system-bluetooth"
                title: "Bluetooth"
                subtitle: BluezQt.Manager.adapters.length === 0 ? "No adapter"
                          : BluezQt.Manager.bluetoothBlocked ? "Off"
                          : BluezQt.Manager.connectedDevices.length > 0 ? BluezQt.Manager.connectedDevices.length + " connected" : "On"
                on: BluezQt.Manager.bluetoothOperational && !BluezQt.Manager.bluetoothBlocked
                onToggled: BluezQt.Manager.bluetoothBlocked = !BluezQt.Manager.bluetoothBlocked
                onMore: bridge.openSystemSettings("kcm_bluetooth")
            }
        }
        Row {
            spacing: 8
            Tile {
                icon: cc.dnd ? "notifications-disabled" : "notifications"
                title: "Do Not Disturb"
                subtitle: cc.dnd ? "On" : "Off"
                on: cc.dnd
                onToggled: cc.toggleDnd()
                onMore: bridge.openSystemSettings("kcm_notifications")
            }
            Tile {
                icon: "network-wired"
                title: "Network"
                subtitle: netStatus.activeConnections.split("\n")[0] || "Not connected"
                on: netStatus.activeConnections !== ""
                onToggled: bridge.openSystemSettings("kcm_networkmanagement")
                onMore: bridge.openSystemSettings("kcm_networkmanagement")
            }
        }
        Row {
            spacing: 8
            Tile {
                icon: "redshift-status-on"
                title: "Night Light"
                subtitle: !cc.nightLight.available ? "Not available"
                          : !cc.nightLight.enabled ? "Off"
                          : cc.nightLight.running && cc.nightLight.temperature < 6500 ? "On, " + cc.nightLight.temperature + " K"
                          : "On at sunset"
                on: !!cc.nightLight.enabled
                onToggled: {
                    const on = !cc.nightLight.enabled;
                    bridge.setNightLight(on);
                    // KWin takes a moment to notice: show the new state now, re-read later.
                    cc.nightLight = Object.assign({}, cc.nightLight, { enabled: on, running: false });
                    refreshSoon.restart();
                }
                onMore: bridge.openSystemSettings("kcm_nightlight")
            }
            Tile {
                icon: "system-suspend-inhibited"
                title: "Keep Awake"
                subtitle: cc.awake ? "No sleep or lock" : "Off"
                on: cc.awake
                onToggled: {
                    bridge.setKeepAwake(!cc.awake);
                    cc.refresh();
                }
                onMore: bridge.openSystemSettings("kcm_powerdevilprofilesconfig")
            }
        }

        Card {
            id: powerCard
            visible: !!cc.power.available
            readonly property var modes: [["power-saver", "Saver", "battery-profile-powersave"],
                                          ["balanced", "Balanced", "battery-profile-balanced"],
                                          ["performance", "Performance", "battery-profile-performance"]]
            Text {
                text: "Power Mode"
                color: "white"
                font.pixelSize: 13
                font.weight: Font.DemiBold
                MouseArea { anchors.fill: parent; onClicked: bridge.openSystemSettings("kcm_powerdevilprofilesconfig") }
            }
            Text {
                anchors.right: parent.right
                width: parent.width - 100
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideRight
                font.pixelSize: 11
                y: 1
                color: cc.powerError ? "#f0b030" : Qt.rgba(1, 1, 1, 0.55)
                text: cc.powerError ? "Can't switch: " + cc.powerError
                      : cc.power.current === "performance" && cc.power.degraded ? "Limited: " + cc.power.degraded
                      : cc.power.inhibited ? "Performance unavailable" : ""
            }
            Row {
                y: 24
                spacing: 6
                Repeater {
                    model: powerCard.modes.filter(m => (cc.power.choices || []).indexOf(m[0]) >= 0)
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool current: cc.power.current === modelData[0]
                        width: (column.width - 24 - 12) / 3
                        height: 50
                        radius: 9
                        color: current ? "#2f8cf0" : modeArea.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.08)
                        Behavior on color { ColorAnimation { duration: 150 } }
                        Image {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 7
                            width: 18; height: 18
                            source: "image://icon/" + modelData[2]
                            sourceSize: Qt.size(36, 36)
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 29
                            text: modelData[1]
                            color: "white"
                            font.pixelSize: 11
                        }
                        MouseArea {
                            id: modeArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                if (parent.current) return;
                                cc.powerError = bridge.setPowerProfile(modelData[0]);
                                cc.refresh();
                            }
                        }
                    }
                }
            }
        }

        Card {
            visible: controls.hasBrightness
            Text { text: "Display"; color: "white"; font.pixelSize: 13; font.weight: Font.DemiBold }
            Row {
                y: 22
                spacing: 8
                Image { width: 18; height: 18; y: 4; source: "image://icon/brightness-low"; sourceSize: Qt.size(36, 36) }
                Controls.Slider {
                    width: column.width - 24 - 52
                    from: 0.02; to: 1
                    value: controls.brightness
                    onMoved: controls.setBrightness(value)
                }
                Image { width: 18; height: 18; y: 4; source: "image://icon/brightness-high"; sourceSize: Qt.size(36, 36) }
            }
        }

        Card {
            Text { text: "Sound"; color: "white"; font.pixelSize: 13; font.weight: Font.DemiBold }
            Text {
                anchors.right: parent.right
                text: Math.round(controls.volume * 100) + "%"
                color: Qt.rgba(1, 1, 1, 0.55)
                font.pixelSize: 12
            }
            Row {
                y: 22
                spacing: 8
                Rectangle {
                    width: 26; height: 26; radius: 13
                    color: muteArea.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : "transparent"
                    Image {
                        anchors.centerIn: parent
                        width: 18; height: 18
                        source: "image://icon/" + (controls.muted ? "audio-volume-muted"
                                : controls.volume < 0.34 ? "audio-volume-low"
                                : controls.volume < 0.67 ? "audio-volume-medium" : "audio-volume-high")
                        sourceSize: Qt.size(36, 36)
                    }
                    MouseArea { id: muteArea; anchors.fill: parent; hoverEnabled: true; onClicked: controls.toggleMute() }
                }
                Controls.Slider {
                    width: column.width - 24 - 34 - 34
                    from: 0; to: 1.5
                    value: controls.volume
                    onMoved: controls.setVolume(value)
                }
                Rectangle {
                    width: 26; height: 26; radius: 13
                    color: soundMore.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : "transparent"
                    Text { anchors.centerIn: parent; text: "›"; color: "white"; font.pixelSize: 18 }
                    MouseArea { id: soundMore; anchors.fill: parent; hoverEnabled: true; onClicked: bridge.openSystemSettings("kcm_pulseaudio") }
                }
            }
        }

        Card {
            visible: cc.player !== null && cc.player !== undefined
            Image {
                id: art
                width: 52; height: 52
                source: cc.player ? (cc.player.artUrl || "") : ""
                fillMode: Image.PreserveAspectCrop
                visible: status === Image.Ready
            }
            Image {
                width: 52; height: 52
                visible: !art.visible
                source: "image://icon/" + (cc.player && cc.player.iconName ? cc.player.iconName : "media-playback-start")
                sourceSize: Qt.size(104, 104)
            }
            Column {
                x: 62
                width: parent.width - 62 - 110
                anchors.verticalCenter: art.verticalCenter
                Text { width: parent.width; text: cc.player ? (cc.player.track || cc.player.identity || "") : ""; color: "white"; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                Text { width: parent.width; text: cc.player ? (cc.player.artist || "") : ""; color: Qt.rgba(1, 1, 1, 0.6); font.pixelSize: 11; elide: Text.ElideRight }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: art.verticalCenter
                spacing: 2
                Repeater {
                    model: [["media-skip-backward", "Previous"],
                            [cc.player && cc.player.playbackStatus === 2 ? "media-playback-pause" : "media-playback-start", "PlayPause"],
                            ["media-skip-forward", "Next"]]
                    delegate: Rectangle {
                        required property var modelData
                        width: 32; height: 32; radius: 16
                        color: btnArea.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : "transparent"
                        Image { anchors.centerIn: parent; width: 18; height: 18; source: "image://icon/" + modelData[0]; sourceSize: Qt.size(36, 36) }
                        MouseArea {
                            id: btnArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: if (cc.player) cc.player[modelData[1]]()
                        }
                    }
                }
            }
        }

        Rectangle {
            width: column.width
            height: 34
            radius: 10
            color: settingsArea.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.05)
            Text { anchors.centerIn: parent; text: "System Settings…"; color: "white"; font.pixelSize: 12 }
            MouseArea { id: settingsArea; anchors.fill: parent; hoverEnabled: true; onClicked: controls.run("systemsettings", []) }
        }
    }
}
