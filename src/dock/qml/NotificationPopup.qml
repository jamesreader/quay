import QtQuick
import QtQuick.Effects
import org.kde.kirigami as Kirigami
import org.kde.notificationmanager as NotificationManager

// One notification popup: a card in its own layer-shell window. NotificationPopups.qml makes
// one per popup row of Plasma's notification model and stacks them in a corner.
//   Life: a countdown bar drains (hover holds it), then the card fades slowly away and the
//   notification is marked expired (it stays in Plasma's history). Critical and resident
//   notifications, and ones the app asked to keep, have no countdown: they stay until dismissed.
//   Two styles (Settings → Notifications → Style):
//   - acrylic: frosted (KWin blur). A window can't fade its own blur, so when the countdown
//     ends the popup closes at once and KWin's quaynotify effect (kwin/quaynotify) fades the
//     closed window, blur and all. It can't be brought back once it's going.
//   - translucent: no blur, so Quay fades the card itself, and hovering a fading popup brings
//     it back with a full countdown.
Window {
    id: popup

    required property var notes          // the NotificationPopups item
    required property int index
    required property var model

    // The window is 372 + 2 × 18 = 408 px wide: the quaynotify KWin effect (and Blur Out, which
    // leaves these alone) recognise Quay's notification windows by that width. Change both
    // together (kwinrc [Effect-quaynotify] NotificationWidth).
    readonly property real pad: 18       // room for the shadow
    readonly property real cardWidth: 372
    readonly property real cardHeight: card.height
    property real offset: 0              // distance from the corner, set by NotificationPopups
    property bool fits: true             // false while there's no room on screen for it
    property bool started: false
    Behavior on offset { enabled: popup.started; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

    readonly property bool persistent: model.urgency === NotificationManager.Notifications.CriticalUrgency
                                       || model.resident || model.timeout === 0
    readonly property int totalMs: model.timeout > 0 ? model.timeout : settings.notificationSeconds * 1000
    property real progress: 1            // countdown left, 1 → 0
    property bool closing: false         // dismissed: a quick fade, then gone
    readonly property bool fading: fadeAnim.running
    readonly property bool hovered: hover.hovered
    readonly property real restOpacity: settings.notificationOpacity
    readonly property bool acrylic: settings.notificationStyle !== "translucent"
    onAcrylicChanged: updateBlur()

    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    width: cardWidth + 2 * pad
    height: card.height + 2 * pad
    visible: started && fits
    onVisibleChanged: if (visible) place()

    Component.onCompleted: {
        bridge.setupLayerWindow(popup, "quay-notification", "overlay", false);
        if (notes.dockWindow)
            bridge.setLayerScreenLike(popup, notes.dockWindow);
        place();
        card.opacity = 0;
        card.scale = 0.96;
        started = true;
        openAnim.restart();
        startCountdown(1);
        notes.popupShown(popup);
    }

    onHeightChanged: { place(); notes.relayout(); }
    onOffsetChanged: place()

    // Where the window goes: its corner of the screen, `offset` further in for the ones before it.
    function place() {
        const c = notes.corner;
        const m = notes.margin;
        const top = c.startsWith("top");
        const hx = c.endsWith("left") ? "left" : c.endsWith("right") ? "right" : "";
        const v = Math.round((top ? m + notes.insetTop : m + notes.insetBottom) + offset - pad);
        const h = Math.round((hx === "left" ? m + notes.insetLeft : m + notes.insetRight) - pad);
        bridge.placeLayerWindow(popup, (top ? "top" : "bottom") + (hx ? " " + hx : ""),
                                hx === "left" ? h : 0, top ? v : 0, hx === "right" ? h : 0, top ? 0 : v, 0);
        bridge.setWindowInput(popup, pad, pad, cardWidth, card.height);
        updateBlur();
    }

    // Acrylic: KWin's blur behind the card. It stays on as the window closes; quaynotify fades
    // the whole closed window, blur included.
    function updateBlur() {
        if (typeof bridge === "undefined")   // a late call while QML reloads
            return;
        if (acrylic && visible)
            bridge.setWindowBlur(popup, pad, pad, cardWidth, card.height, card.radius);
        else
            bridge.setWindowBlur(popup, 0, 0, 0, 0, 0);
    }

    function modelIndex() { return notes.model.index(index, 0); }

    function startCountdown(from) {
        countdown.stop();
        fadeAnim.stop();
        progress = from;
        if (persistent)
            return;
        countdown.from = from;
        countdown.duration = Math.max(1, totalMs * from);
        countdown.start();
        if (hover.hovered)
            countdown.pause();
    }

    // Gone for good: dismissed by the user (quick) or expired (after the slow fade).
    // Acrylic closes the window at once; quaynotify fades it (quickly: the pointer is on it).
    function dismiss() {
        if (closing)
            return;
        closing = true;
        countdown.stop();
        fadeAnim.stop();
        if (acrylic)
            notes.model.close(modelIndex());
        else
            closeAnim.restart();
    }

    // The countdown ran out: translucent fades here, acrylic hands the fade to quaynotify.
    function timeUp() {
        if (closing)
            return;
        if (!acrylic) {
            fadeAnim.start();
            return;
        }
        closing = true;
        notes.model.expire(modelIndex());
    }

    // The app replaced it (new text, progress): show the new content with a fresh countdown.
    Connections {
        target: popup.model
        function onUpdatedChanged() {
            if (!popup.closing) {
                reviveAnim.restart();
                popup.startCountdown(1);
            }
        }
    }

    Connections {
        target: bridge
        function onNotificationMenuAction(id, action) {
            if (id !== popup.model.notificationId)
                return;
            if (action === "dismiss")
                popup.dismiss();
            else if (action === "configure")
                popup.notes.model.configure(popup.modelIndex());
        }
    }

    NumberAnimation {
        id: countdown
        target: popup
        property: "progress"
        to: 0
        onFinished: if (popup.progress <= 0.001 && !popup.closing)
            popup.timeUp()
    }

    // The slow fade once the countdown is out, from wherever the card's opacity is.
    NumberAnimation {
        id: fadeAnim
        target: card
        property: "opacity"
        to: 0
        duration: settings.notificationFadeMs
        easing.type: Easing.InOutSine
        onFinished: if (card.opacity < 0.01 && !popup.closing) {
            popup.closing = true;
            popup.notes.model.expire(popup.modelIndex());
        }
    }

    ParallelAnimation {
        id: reviveAnim
        NumberAnimation { target: card; property: "opacity"; to: popup.restOpacity; duration: 180; easing.type: Easing.OutCubic }
        NumberAnimation { target: popup; property: "progress"; to: 1; duration: 320; easing.type: Easing.OutCubic }
    }
    // The opacity setting applies at once to popups already showing.
    onRestOpacityChanged: if (!fadeAnim.running && !closing && !openAnim.running) card.opacity = restOpacity

    ParallelAnimation {
        id: openAnim
        NumberAnimation { target: card; property: "opacity"; to: popup.restOpacity; duration: 200; easing.type: Easing.OutCubic }
        NumberAnimation { target: card; property: "scale"; to: 1; duration: 260; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
    }
    SequentialAnimation {
        id: closeAnim
        ParallelAnimation {
            NumberAnimation { target: card; property: "opacity"; to: 0; duration: 170; easing.type: Easing.InQuad }
            NumberAnimation { target: card; property: "scale"; to: 0.97; duration: 170; easing.type: Easing.InQuad }
        }
        ScriptAction { script: popup.notes.model.close(popup.modelIndex()) }
    }

    HoverHandler {
        id: hover
        onHoveredChanged: {
            if (popup.closing)
                return;
            if (hovered) {
                if (fadeAnim.running) {
                    fadeAnim.stop();
                    countdown.stop();
                    reviveAnim.restart();
                } else if (countdown.running) {
                    countdown.pause();
                }
            } else if (countdown.paused) {
                countdown.resume();
            } else if (!countdown.running && !fadeAnim.running) {
                popup.startCountdown(reviveAnim.running ? 1 : Math.max(popup.progress, 0.0));
            }
        }
    }

    Item {
        id: card
        x: popup.pad
        y: popup.pad
        width: popup.cardWidth
        height: Math.max(64, content.implicitHeight + 28 + (bar.visible ? 6 : 0))
        readonly property real radius: 16
        transformOrigin: popup.notes.corner.startsWith("top") ? Item.Top : Item.Bottom
        onHeightChanged: popup.place()

        Rectangle {
            id: plate
            anchors.fill: parent
            radius: card.radius
            color: Qt.rgba(0.11, 0.11, 0.13, popup.acrylic ? 0.74 : 0.9)
            border.color: Qt.rgba(1, 1, 1, 0.13)
            border.width: 1
            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: Qt.rgba(0, 0, 0, 0.5)
                shadowBlur: 0.8
                shadowVerticalOffset: 3
                autoPaddingEnabled: true
            }
        }

        // Left click: the app's default action if it has one, else just dismiss.
        // Right click: Quay's notification menu.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: (mouse) => {
                if (mouse.button === Qt.RightButton) {
                    bridge.showNotificationMenu(popup, card.x + mouse.x, card.y + mouse.y, {
                        id: popup.model.notificationId,
                        appName: popup.model.applicationName || "",
                        configurable: !!popup.model.configurable
                    });
                } else if (popup.model.hasDefaultAction) {
                    popup.closing = true;
                    popup.notes.model.invokeDefaultAction(popup.modelIndex(), NotificationManager.Notifications.Close);
                } else {
                    popup.dismiss();
                }
            }
        }

        Column {
            id: content
            x: 14
            y: 12
            width: card.width - 28
            spacing: 6

            // App icon, app name, close button.
            Item {
                width: parent.width
                height: 18
                Kirigami.Icon {
                    id: appIcon
                    width: 16; height: 16
                    anchors.verticalCenter: parent.verticalCenter
                    source: popup.model.applicationIconName || "preferences-desktop-notification-bell"
                }
                Text {
                    anchors.left: appIcon.right
                    anchors.leftMargin: 7
                    anchors.right: closeButton.left
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    text: popup.model.applicationName || ""
                    color: Qt.rgba(1, 1, 1, 0.62)
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
                Rectangle {
                    id: closeButton
                    width: 20; height: 20
                    radius: 10
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: popup.model.closable !== false
                    color: closeArea.containsMouse ? Qt.rgba(1, 1, 1, 0.18) : "transparent"
                    opacity: popup.hovered ? 1 : 0.45
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                    Text {
                        anchors.centerIn: parent
                        text: "✕"
                        color: "white"
                        font.pixelSize: 11
                    }
                    MouseArea {
                        id: closeArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: popup.dismiss()
                    }
                }
            }

            // Picture (or icon), summary and body.
            Row {
                width: parent.width
                spacing: 12
                Kirigami.Icon {
                    id: picture
                    readonly property var src: popup.model.image || popup.model.iconName || ""
                    visible: src !== "" && src !== undefined && src !== null
                    width: visible ? 44 : 0
                    height: 44
                    source: src
                }
                Column {
                    width: parent.width - (picture.visible ? picture.width + parent.spacing : 0)
                    spacing: 3
                    Text {
                        width: parent.width
                        visible: text !== ""
                        text: popup.model.summary || ""
                        color: "white"
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                    }
                    Text {
                        width: parent.width
                        visible: text !== ""
                        text: popup.model.body || ""
                        color: Qt.rgba(1, 1, 1, 0.82)
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                        maximumLineCount: 5
                        elide: Text.ElideRight
                        textFormat: Text.StyledText
                        linkColor: Kirigami.Theme.highlightColor
                        onLinkActivated: (link) => bridge.openUrl(link)
                    }
                }
            }

            // The app's buttons.
            Flow {
                width: parent.width
                spacing: 6
                visible: actionRepeater.count > 0
                Repeater {
                    id: actionRepeater
                    model: popup.model.actionNames || []
                    delegate: Rectangle {
                        required property string modelData
                        required property int index
                        readonly property string label: (popup.model.actionLabels || [])[index] || modelData
                        visible: label !== ""
                        height: 26
                        width: Math.min(content.width, actionText.implicitWidth + 24)
                        radius: 7
                        color: actionArea.containsMouse ? Qt.rgba(1, 1, 1, actionArea.pressed ? 0.26 : 0.2)
                                                        : Qt.rgba(1, 1, 1, 0.11)
                        border.color: Qt.rgba(1, 1, 1, 0.12)
                        Text {
                            id: actionText
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, content.width - 24)
                            text: parent.label
                            color: "white"
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                        MouseArea {
                            id: actionArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                popup.closing = true;
                                popup.notes.model.invokeAction(popup.modelIndex(), modelData);
                                popup.notes.model.close(popup.modelIndex());
                            }
                        }
                    }
                }
            }
        }

        // The countdown: drains from the right, then the card fades.
        Rectangle {
            id: bar
            visible: settings.notificationCountdown && !popup.persistent
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 7
            x: 14
            width: Math.max(0, (card.width - 28) * popup.progress)
            height: 3
            radius: 1.5
            color: Qt.rgba(1, 1, 1, 0.72)
        }
        Rectangle {
            visible: bar.visible
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 7
            x: 14 + bar.width
            width: card.width - 28 - bar.width
            height: 3
            radius: 1.5
            color: Qt.rgba(1, 1, 1, 0.12)
        }
    }
}
