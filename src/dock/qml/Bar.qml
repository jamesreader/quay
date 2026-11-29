import QtQuick
import QtQuick.Window
import org.kde.taskmanager as TaskManager
import org.kde.plasma.networkmanagement as PlasmaNM
import "Wx.js" as Wx

// Quay's top bar (MyDockFinder's "Finder" bar). Stage 1: the Quay menu, the focused app's
// name, weather and a clock, with the calendar and forecast popups. Hides like the dock
// can, but the pointer only has to rest on the top edge (no pushing) for BarShowDelayMs.
Item {
    id: bar

    readonly property real screenWidth: Screen.width
    readonly property real screenHeight: Screen.height
    readonly property real barHeight: settings.barHeight
    readonly property string hideMode: settings.barAutoHide
    // Where popups hang from, below the panels that reserve space at the top.
    readonly property bool reservesSpace: hideMode === "off" || (hideMode !== "dodge" && settings.barReserveSpace)
    readonly property real popupTop: reservesSpace ? 0 : barHeight
    // "fade": blurred at the screen edge, clearing to nothing at the desktop edge (see bands).
    readonly property bool fadeStyle: settings.barStyle === "fade"
    onFadeStyleChanged: updateBlur()

    // ---- the focused app ----
    TaskManager.ActivityInfo { id: activityInfo }
    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        filterByActivity: true
        activity: activityInfo.currentActivity
    }
    // The focused window's app, found by scanning (cheap: one row per window).
    property string appName: "Desktop"
    property bool activeFills: false
    property bool activeFull: false
    // The window under the pointer (from Quay's KWin script), once it has rested there.
    readonly property bool followPointer: settings.barMenuFollowsPointer && settings.barShowAppMenu
    property string pointerWindow: ""     // a window id; "" = follow the focused window
    property string pendingWindow: ""
    property string lastActiveId: ""
    onFollowPointerChanged: { bridge.setPointerWatch(followPointer); pointerWindow = ""; updateActive(); }
    Component.onDestruction: bridge.setPointerWatch(false)
    Timer {
        id: pointerRest
        interval: settings.barMenuFollowDelay
        onTriggered: {
            if (globalMenu.menuOpen)        // never swap the menus while one is open
                return;
            bar.pointerWindow = bar.pendingWindow;
            bar.updateActive();
        }
    }
    Connections {
        target: bridge
        function onDockCommand(name, arg) {
            if (name !== "pointer-window" || !bar.followPointer)
                return;
            // Over the desktop, the bar or another panel: keep what's showing.
            if (arg === "desktop" || arg === "panel") {
                pointerRest.stop();
                return;
            }
            bar.pendingWindow = arg;
            pointerRest.restart();
        }
    }
    function taskWithWindow(id) {
        const R = TaskManager.AbstractTasksModel;
        for (let r = 0; r < tasks.count; ++r) {
            const i = tasks.makeModelIndex(r);
            const ids = tasks.data(i, R.WinIdList) || [];
            for (let k = 0; k < ids.length; ++k)
                if (String(ids[k]) === id)
                    return i;
        }
        return null;
    }
    function updateActive() {
        const R = TaskManager.AbstractTasksModel;
        // Focusing a window (a click, Alt+Tab) shows its menus until the pointer rests on another.
        let activeId = "";
        for (let r = 0; r < tasks.count; ++r) {
            const i = tasks.makeModelIndex(r);
            if (tasks.data(i, R.IsActive) === true) {
                activeId = String((tasks.data(i, R.WinIdList) || [""])[0]);
                break;
            }
        }
        if (activeId !== lastActiveId) {
            lastActiveId = activeId;
            pointerWindow = "";
        }
        const pointed = followPointer && pointerWindow !== "" ? taskWithWindow(pointerWindow) : null;
        for (let r = 0; r < tasks.count; ++r) {
            const i = tasks.makeModelIndex(r);
            if (tasks.data(i, R.IsActive) === true) {
                const m = pointed || i;   // menus and name: the window under the pointer, if any
                appName = tasks.data(m, R.AppName) || tasks.data(m, Qt.DisplayRole) || "Desktop";
                globalMenu.setSource(tasks.data(m, R.ApplicationMenuServiceName) || "",
                                     tasks.data(m, R.ApplicationMenuObjectPath) || "");
                // Only a window on the bar's own screen counts.
                const g = tasks.data(i, R.Geometry);
                const here = g && g.x < Screen.virtualX + bar.screenWidth && g.x + g.width > Screen.virtualX
                             && g.y < Screen.virtualY + bar.screenHeight && g.y + g.height > Screen.virtualY;
                activeFull = here && tasks.data(i, R.IsFullScreen) === true;
                activeFills = here && (tasks.data(i, R.IsMaximized) === true || activeFull);
                return;
            }
        }
        if (pointed) {
            appName = tasks.data(pointed, R.AppName) || tasks.data(pointed, Qt.DisplayRole) || "Desktop";
            globalMenu.setSource(tasks.data(pointed, R.ApplicationMenuServiceName) || "",
                                 tasks.data(pointed, R.ApplicationMenuObjectPath) || "");
            activeFills = false;
            activeFull = false;
            return;
        }
        appName = "Desktop";
        activeFills = false;
        activeFull = false;
        globalMenu.setSource("", "");
    }
    Connections {
        target: tasks
        function onDataChanged() { Qt.callLater(bar.updateActive); }
        function onCountChanged() { Qt.callLater(bar.updateActive); }
    }

    WeatherData { id: weatherData }

    // ---- clock ----
    readonly property bool twelveHour: new Date(2000, 0, 1, 15, 0).toLocaleTimeString(Qt.locale(), Locale.ShortFormat).indexOf("15") < 0
    property date now: new Date()
    Timer {
        interval: settings.barShowSeconds ? 1000 : 10000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: bar.now = new Date()
    }

    // ---- hiding ----
    property real hideT: 0
    property bool autoHidden: false
    property bool revealHold: false
    readonly property bool hovered: hover.hovered
    readonly property bool holdOpen: hovered || revealHold || bridge.menuOpen || globalMenu.menuOpen || calendarPopup.shown || weatherPopup.shown || ccPopup.shown
    // "dodge" never reserves space, so maximized windows reach the top and the bar hides for them.
    readonly property bool wantHidden: hideMode === "always"
        || (hideMode === "dodge" && !bridge.showingDesktop && activeFills)
    readonly property bool shouldHide: wantHidden && !holdOpen
    onShouldHideChanged: {
        if (shouldHide)
            hideTimer.restart();
        else {
            hideTimer.stop();
            if (autoHidden && !wantHidden)
                slide(false);
        }
    }
    onHoveredChanged: {
        if (hovered && autoHidden) {
            if (settings.barShowDelayMs <= 0) reveal();
            else showTimer.restart();
        } else if (!hovered) {
            showTimer.stop();
        }
        if (hovered)
            revealHold = false;
    }
    Timer { id: hideTimer; interval: settings.barHideDelayMs; onTriggered: if (bar.shouldHide) bar.slide(true) }
    Timer { id: showTimer; interval: settings.barShowDelayMs; onTriggered: bar.reveal() }
    Timer { id: holdTimer; interval: 1500; onTriggered: bar.revealHold = false }
    function reveal() {
        revealHold = true;
        holdTimer.restart();
        slide(false);
    }
    function slide(hide) {
        autoHidden = hide;
        hideAnim.stop();
        hideAnim.to = hide ? 1 : 0;
        hideAnim.duration = settings.barSlideMs;
        hideAnim.start();
        updateInput();
    }
    NumberAnimation { id: hideAnim; target: bar; property: "hideT"; easing.type: Easing.OutCubic }
    onHideModeChanged: if (hideMode === "off") slide(false)

    function updateInput() {
        const win = bar.Window.window;
        if (!win)
            return;
        if (autoHidden)
            bridge.setWindowInput(win, 0, 0, width, 2);   // a thin strip on the top edge
        else
            bridge.setWindowInput(win, 0, 0, width, height);
    }
    function updateBlur() {
        const win = bar.Window.window;
        if (win)
            bridge.setWindowBlur(win, 0, 0, hideT > 0.02 || fadeStyle ? 0 : width, height, 0);
        for (let i = 0; i < bands.count; ++i) {
            const b = bands.objectAt(i);
            if (b)
                b.updateBlur();
        }
    }
    onHideTChanged: if (hideT < 0.03 || hideT > 0.97) updateBlur()

    // ---- the "fade" style's blur ----
    // KWin's blur is all or nothing for a window, but it fades with the window's opacity. So the
    // bar sits on thin full-width strips (bandHeight each), each frosted all over, and Quay's
    // Bar Fade KWin effect (kwin/quaybarfade) gives each strip less opacity the further it is
    // from the screen edge: blurred at the top, clear where the bar meets the desktop. They're
    // made with the bar, before it shows, so they stay under it (a later one would cover the
    // bar's text), and they stay while it exists: click-through, and empty in the frosted style.
    readonly property int bandHeight: 2
    Instantiator {
        id: bands
        model: Math.ceil(bar.barHeight / bar.bandHeight)
        delegate: Window {
            id: band
            required property int index
            flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
            color: "transparent"
            width: bar.screenWidth
            height: Math.max(1, Math.min(bar.bandHeight, bar.barHeight - index * bar.bandHeight))
            onHeightChanged: place()
            Component.onCompleted: {
                bridge.setupLayerWindow(band, "quay-bar-band", "top", false);
                place();
                visible = true;
                Qt.callLater(() => {
                    if (bar.Window.window)
                        bridge.setLayerScreenLike(band, bar.Window.window);
                    updateBlur();
                });
            }
            function place() {
                bridge.placeLayerWindow(band, "top left right", 0, index * bar.bandHeight, 0, 0, -1);
            }
            function updateBlur() {
                if (typeof bridge === "undefined")
                    return;
                bridge.setWindowBlur(band, 0, 0, bar.fadeStyle && bar.hideT <= 0.02 ? width : 0, height, 0);
            }
        }
    }
    onWidthChanged: { updateInput(); updateBlur(); }
    onHeightChanged: { updateInput(); updateBlur(); }
    Component.onCompleted: { updateInput(); updateBlur(); updateActive(); bridge.setPointerWatch(followPointer); }

    HoverHandler { id: hover }

    // ---- drawing ----
    Item {
        id: stage
        width: bar.width
        height: bar.height
        y: -bar.hideT * bar.height
        opacity: 1 - bar.hideT * 0.6

        Rectangle {
            anchors.fill: parent
            visible: !bar.fadeStyle
            color: Qt.rgba(0.08, 0.08, 0.10, settings.barOpacity)
        }
        Rectangle {  // the fade style's tint clears towards the desktop like its blur
            anchors.fill: parent
            visible: bar.fadeStyle
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0.08, 0.08, 0.10, settings.barOpacity) }
                GradientStop { position: 1; color: Qt.rgba(0.08, 0.08, 0.10, 0) }
            }
        }
        Rectangle {  // hairline
            visible: !bar.fadeStyle
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Qt.rgba(1, 1, 1, 0.08)
        }

        component BarButton: Rectangle {
            id: btn
            property alias text: label.text
            property bool bold: false
            default property alias extra: row.data
            signal clicked()
            readonly property bool hovered: area.containsMouse
            height: bar.height - 6
            y: 3
            width: row.implicitWidth + 16
            radius: 6
            color: area.containsMouse ? Qt.rgba(1, 1, 1, area.pressed ? 0.20 : 0.11) : "transparent"
            Row {
                id: row
                anchors.centerIn: parent
                spacing: 6
                Text {
                    id: label
                    anchors.verticalCenter: parent.verticalCenter
                    color: "white"
                    font.pixelSize: Math.round(bar.height * 0.45)
                    font.weight: btn.bold ? Font.DemiBold : Font.Normal
                    visible: text !== ""
                }
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                onClicked: btn.clicked()
            }
        }

        Row {
            id: left
            x: 6
            height: parent.height
            spacing: 2
            BarButton {
                id: quayButton
                onClicked: bridge.showBarMenu(bar.Window.window, x, bar.height)
                Image {
                    anchors.verticalCenter: parent.verticalCenter
                    source: "qrc:/quay/icons/quay.svg"
                    sourceSize: Qt.size(bar.height * 0.7 * Screen.devicePixelRatio, bar.height * 0.7 * Screen.devicePixelRatio)
                    width: bar.height * 0.62
                    height: width
                }
            }
            BarButton {
                text: bar.appName
                bold: true
            }
            // The app's own menus.
            Repeater {
                id: menuTitles
                model: settings.barShowAppMenu ? globalMenu.titles : []
                delegate: BarButton {
                    id: title
                    required property string modelData
                    required property int index
                    text: modelData
                    function openIt() {
                        const p = title.mapToItem(bar, 0, bar.height);
                        globalMenu.open(index, bar.Window.window, p.x, p.y);
                    }
                    onClicked: openIt()
                    // Slide along the bar with a menu open and the next one opens.
                    onHoveredChanged: if (hovered && bar.switchOnHover && globalMenu.menuOpen
                                          && globalMenu.openIndex !== index) openIt()
                }
            }
        }

        Row {
            id: right
            anchors.right: parent.right
            anchors.rightMargin: 6
            height: parent.height
            spacing: 2
            // The system tray (StatusNotifierItems).
            Row {
                height: parent.height
                spacing: settings.barTraySpacing
                readonly property real iconSize: settings.barTrayIconSize > 0 ? Math.min(settings.barTrayIconSize, bar.height)
                                                                              : Math.round(bar.height * 0.58)
            Repeater {
                model: settings.barShowTray ? tray.items : []
                delegate: Rectangle {
                    id: trayIcon
                    required property var modelData
                    height: bar.height - 6
                    y: 3
                    width: parent.iconSize + 8
                    radius: 6
                    color: trayArea.containsMouse ? Qt.rgba(1, 1, 1, trayArea.pressed ? 0.20 : 0.11) : "transparent"
                    Image {
                        anchors.centerIn: parent
                        width: trayIcon.parent.iconSize
                        height: width
                        source: trayIcon.modelData.icon
                        sourceSize: Qt.size(width * Screen.devicePixelRatio, height * Screen.devicePixelRatio)
                        smooth: true
                    }
                    Rectangle {  // wants attention
                        visible: trayIcon.modelData.status === "NeedsAttention"
                        width: 6; height: 6; radius: 3
                        color: "#ff5f57"
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 2
                    }
                    MouseArea {
                        id: trayArea
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                        onClicked: (m) => {
                            const p = trayIcon.mapToItem(bar, 0, bar.height);
                            if (m.button === Qt.RightButton)
                                tray.contextMenu(trayIcon.modelData.key, bar.Window.window, p.x, p.y);
                            else if (m.button === Qt.MiddleButton)
                                tray.secondaryActivate(trayIcon.modelData.key);
                            else
                                tray.activate(trayIcon.modelData.key, bar.Window.window, p.x, p.y);
                        }
                        onWheel: (w) => tray.scroll(trayIcon.modelData.key, w.angleDelta.y !== 0 ? w.angleDelta.y : w.angleDelta.x,
                                                    w.angleDelta.y === 0)
                    }
                }
            }
            }
            // Network: the connection's own icon (wired, Wi-Fi strength, none), with an amber dot
            // while connected but not online. Click for the control centre.
            BarButton {
                id: netButton
                visible: settings.barShowNetwork
                onClicked: bar.toggleControls(netButton)
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.round(bar.height * 0.58)
                    height: width
                    Image {
                        id: netImage
                        anchors.fill: parent
                        source: "image://icon/" + (connectionIcon.connectionIcon || "network-disconnect") + "?size=16"
                        sourceSize: Qt.size(width * Screen.devicePixelRatio, height * Screen.devicePixelRatio)
                        smooth: true
                    }
                    SequentialAnimation {  // pulses while connecting
                        running: connectionIcon.connecting
                        loops: Animation.Infinite
                        onStopped: netImage.opacity = 1
                        NumberAnimation { target: netImage; property: "opacity"; to: 0.35; duration: 600 }
                        NumberAnimation { target: netImage; property: "opacity"; to: 1; duration: 600 }
                    }
                    Rectangle {
                        // NetworkManager's connectivity: 1 none, 2 behind a portal, 3 limited, 4 online.
                        visible: netStatus.connectivity >= 1 && netStatus.connectivity <= 3 && netStatus.activeConnections !== ""
                        width: 6; height: 6; radius: 3
                        color: "#f0b030"
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: -1
                    }
                }
            }
            // Control centre: two little switches, like macOS.
            BarButton {
                id: ccButton
                visible: settings.barShowControlCenter
                onClicked: bar.toggleControls(ccButton)
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Repeater {
                        model: [true, false]
                        delegate: Rectangle {
                            required property bool modelData
                            width: Math.round(bar.height * 0.55); height: Math.round(bar.height * 0.2)
                            radius: height / 2
                            color: "transparent"
                            border.color: "white"
                            border.width: 1.3
                            Rectangle {
                                width: parent.height - 3; height: width; radius: width / 2
                                y: 1.5
                                x: modelData ? parent.width - width - 1.5 : 1.5
                                color: "white"
                            }
                        }
                    }
                }
            }
            BarButton {
                id: weatherButton
                visible: settings.barShowWeather
                text: weatherData.ready ? Math.round(weatherData.temperature) + "°" : (weatherData.configured ? "…" : "Weather")
                onClicked: {
                    if (weatherPopup.shown)
                        weatherPopup.dismiss();
                    else {
                        calendarPopup.dismiss();
                        ccPopup.dismiss();
                        weatherPopup.openFor(weatherButton, bar, "bar:weather");
                    }
                }
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: bar.height * 0.75
                    height: width
                    WeatherScene {
                        kind: weatherData.kind
                        night: weatherData.night
                        scale: parent.width / 100
                        transformOrigin: Item.TopLeft
                    }
                }
            }
            BarButton {
                id: clockButton
                text: (settings.barShowDate ? Qt.formatDate(bar.now, "ddd d MMM") + "   " : "")
                      + Qt.formatTime(bar.now, (bar.twelveHour ? "h:mm" : "HH:mm") + (settings.barShowSeconds ? ":ss" : "")
                                                    + (bar.twelveHour ? " AP" : ""))
                onClicked: {
                    if (calendarPopup.shown)
                        calendarPopup.dismiss();
                    else {
                        weatherPopup.dismiss();
                        ccPopup.dismiss();
                        calendarView.reset();
                        calendarPopup.openFor(clockButton, bar, "bar:calendar");
                    }
                }
            }
        }
    }

    // While a menu is open the pointer belongs to it, so it tells us where the pointer is.
    readonly property bool switchOnHover: settings.barMenuHoverSwitch
    Connections {
        target: globalMenu
        function onPointerMoved(x, y) {
            if (!bar.switchOnHover)
                return;
            for (let i = 0; i < menuTitles.count; ++i) {
                const t = menuTitles.itemAt(i);
                const p = t.mapToItem(bar, 0, 0);
                if (x >= p.x && x < p.x + t.width && i !== globalMenu.openIndex) {
                    t.openIt();
                    return;
                }
            }
        }
    }

    PlasmaNM.NetworkStatus { id: netStatus }
    PlasmaNM.ConnectionIcon {
        id: connectionIcon
        connectivity: netStatus.connectivity
    }
    function toggleControls(button) {
        if (ccPopup.shown)
            ccPopup.dismiss();
        else {
            calendarPopup.dismiss();
            weatherPopup.dismiss();
            controls.refresh();
            ccPopup.openFor(button, bar, "bar:controls");
        }
    }

    // Test hook: qdbus6 org.kde.Quay(.Dev) /Quay org.kde.Quay.Debug bar-popup controls|weather|calendar
    Connections {
        target: bridge
        function onDockCommand(name, arg) {
            if (name !== "debug" || arg.command !== "bar-popup")
                return;
            const p = arg.arg === "weather" ? weatherPopup : arg.arg === "calendar" ? calendarPopup : ccPopup;
            const b = arg.arg === "weather" ? weatherButton : arg.arg === "calendar" ? clockButton : ccButton;
            controls.refresh();
            p.openFor(b, bar, "bar:" + arg.arg);
        }
    }
    DockPopup {
        id: ccPopup
        edge: "top"
        cardWidth: ccView.implicitWidth + 28
        cardHeight: ccView.implicitHeight + 28
        onHoverLeft: popupClose.restart()
        onShownChanged: if (shown) ccView.opened()
        ControlCenter {
            id: ccView
            anchors.fill: parent
            onRequestClose: ccPopup.dismiss()
        }
    }

    // A popup closes a moment after the pointer leaves it (unless it comes back).
    Timer {
        id: popupClose
        interval: 700
        onTriggered: {
            if (!calendarPopup.hovered) calendarPopup.dismiss();
            if (!weatherPopup.hovered) weatherPopup.dismiss();
            if (!ccPopup.hovered && !bridge.menuOpen) ccPopup.dismiss();
        }
    }
    DockPopup {
        id: calendarPopup
        edge: "top"
        onHoverLeft: popupClose.restart()
        cardWidth: calendarView.implicitWidth + 28
        cardHeight: calendarView.implicitHeight + 28
        CalendarView {
            id: calendarView
            anchors.fill: parent
        }
    }
    DockPopup {
        id: weatherPopup
        edge: "top"
        onHoverLeft: popupClose.restart()
        cardWidth: weatherView.implicitWidth + 28
        cardHeight: weatherView.implicitHeight + 28
        WeatherView {
            id: weatherView
            anchors.fill: parent
            weather: weatherData
        }
    }
}
