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
    // "fade" (shown as Clear): no blur, and the tint clears towards the desktop. A blur that
    // clears towards the desktop was tried and dropped (docs/ROADMAP.md, 29 Nov).
    readonly property bool fadeStyle: settings.barStyle === "fade"
    onFadeStyleChanged: updateBlur()

    // ---- text that reads against what's behind it ----
    // "auto": every few seconds Quay looks at the strip of screen behind the bar (KWin's
    // screenshot service, which leaves Quay's own windows out) and each button picks white or
    // dark text for what's under it. "light" and "dark" never look.
    readonly property string textMode: settings.barTextColor
    readonly property color darkInk: Qt.rgba(0.08, 0.08, 0.10, 1)
    property var backdrop: []             // per slice across the bar: luminance behind the text, 0–1
    property bool backdropDenied: false   // KWin said no: stay white
    readonly property int backdropSlices: Math.max(8, Math.round(width / 32))
    readonly property var backdropRows: [0.3, 0.5, 0.7].map(f => Math.round(height * f))   // through the text
    readonly property bool looking: textMode === "auto" && !backdropDenied && !autoHidden && hideT < 0.01 && width > 0
    onTextModeChanged: { backdropDenied = false; backdrop = []; }
    Timer { interval: 3000; repeat: true; running: bar.looking; triggeredOnStart: true; onTriggered: bar.lookBehind() }
    Timer { id: lookSoon; interval: 450; onTriggered: if (bar.looking) bar.lookBehind() }
    Timer { interval: 60000; running: bar.backdropDenied; onTriggered: bar.backdropDenied = false }   // try again
    function lookBehind() {
        bridge.sampleBackdrop("bar", Screen.virtualX, Screen.virtualY, width, height, backdropSlices, backdropRows);
    }
    Connections {
        target: bridge
        function onBackdropSampled(tag, rows) {
            if (tag !== "bar")
                return;
            if (!rows || rows.length < bar.backdropRows.length) {
                bar.backdropDenied = true;
                bar.backdrop = [];
            } else if (bar.looking) {
                bar.backdrop = bar.readBackdrop(rows);
            }
        }
        function onShowingDesktopChanged() { lookSoon.restart(); }
    }
    // What the text sits on: the backdrop with the bar's tint over it, as light as it looks.
    function readBackdrop(rows) {
        const op = settings.barOpacity;
        const tint = [0.08, 0.08, 0.10];
        const alphaAt = y => fadeStyle ? op * (1 - (y + 0.5) / height) : op;
        const lin = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
        const weights = [0.2126, 0.7152, 0.0722];
        const out = [];
        for (let c = 0; c < rows[0].length; ++c) {
            let lum = 0;
            for (let r = 0; r < rows.length; ++r) {
                const a = alphaAt(backdropRows[r]);
                const col = rows[r][c];
                const ch = [col.r, col.g, col.b];
                for (let k = 0; k < 3; ++k)
                    lum += weights[k] * lin(ch[k] * (1 - a) + tint[k] * a);
            }
            out.push(lum / rows.length);
        }
        return out;
    }
    // How light the backdrop is under an item on the bar, 0–1 (-1: not known).
    function backdropUnder(item) {
        const n = backdrop.length;
        if (n === 0 || width <= 0 || !item)
            return -1;
        let x = 0;
        for (let p = item; p && p !== stage; p = p.parent)
            x += p.x;
        const c0 = Math.max(0, Math.min(n - 1, Math.floor(x / width * n)));
        const c1 = Math.max(c0, Math.min(n - 1, Math.floor((x + item.width) / width * n)));
        let sum = 0;
        for (let c = c0; c <= c1; ++c)
            sum += backdrop[c];
        return sum / (c1 - c0 + 1);
    }
    // White or dark for one item. It keeps its choice until the backdrop is clearly on the
    // other side, so a mid-tone wallpaper doesn't make it flicker.
    component Ink: QtObject {
        required property Item item
        property bool onLight: false
        readonly property real behind: bar.backdropUnder(item)
        onBehindChanged: onLight = behind >= 0 && behind > (onLight ? 0.17 : 0.25)
        readonly property bool dark: bar.textMode === "dark" || (bar.textMode === "auto" && onLight)
        property color color: dark ? bar.darkInk : "white"
        Behavior on color { ColorAnimation { duration: 450 } }
        function hover(pressed) {
            return dark ? Qt.rgba(0, 0, 0, pressed ? 0.16 : 0.08) : Qt.rgba(1, 1, 1, pressed ? 0.20 : 0.11);
        }
    }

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
        function onDataChanged() { Qt.callLater(bar.updateActive); lookSoon.restart(); }
        function onCountChanged() { Qt.callLater(bar.updateActive); lookSoon.restart(); }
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
    }
    onHideTChanged: if (hideT < 0.03 || hideT > 0.97) updateBlur()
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
        Rectangle {  // the clear style: no blur, and the tint clears towards the desktop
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
            readonly property alias ink: inker.color       // the text colour for what's behind it
            readonly property alias darkInk: inker.dark
            Ink { id: inker; item: btn }
            height: bar.height - 6
            y: 3
            width: row.implicitWidth + 16
            radius: 6
            color: area.containsMouse ? inker.hover(area.pressed) : "transparent"
            Row {
                id: row
                anchors.centerIn: parent
                spacing: 6
                Text {
                    id: label
                    anchors.verticalCenter: parent.verticalCenter
                    color: btn.ink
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
                id: appButton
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
                    color: trayArea.containsMouse ? trayInk.hover(trayArea.pressed) : "transparent"
                    Ink { id: trayInk; item: trayIcon }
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
                                + (netButton.darkInk ? "&color=" + bar.darkInk.toString().slice(1) : "")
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
                            border.color: ccButton.ink
                            border.width: 1.3
                            Rectangle {
                                width: parent.height - 3; height: width; radius: width / 2
                                y: 1.5
                                x: modelData ? parent.width - width - 1.5 : 1.5
                                color: ccButton.ink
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

    // Test hooks: qdbus6 org.kde.Quay(.Dev) /Quay org.kde.Quay.Debug bar-popup controls|bluetooth|bluetooth-prompt|weather|calendar
    //             … bar-backdrop (logs how light it is behind each part of the bar)
    Connections {
        target: bridge
        function onDockCommand(name, arg) {
            if (name === "debug" && arg.command === "bar-backdrop") {
                console.log("bar backdrop (" + bar.textMode + (bar.backdropDenied ? ", KWin said no" : "") + "):",
                            bar.backdrop.map(v => v.toFixed(2)).join(" "),
                            "| clock", bar.backdropUnder(clockButton).toFixed(2), clockButton.darkInk ? "dark" : "white",
                            "| app", bar.backdropUnder(appButton).toFixed(2), appButton.darkInk ? "dark" : "white");
                return;
            }
            if (name !== "debug" || arg.command !== "bar-popup")
                return;
            const p = arg.arg === "weather" ? weatherPopup : arg.arg === "calendar" ? calendarPopup : ccPopup;
            const b = arg.arg === "weather" ? weatherButton : arg.arg === "calendar" ? clockButton : ccButton;
            controls.refresh();
            if (arg.arg.startsWith("bluetooth"))
                ccView.showBluetooth();
            if (arg.arg === "bluetooth-prompt")
                bluetooth.testPrompt();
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
        onClosed: ccView.closed()
        ControlCenter {
            id: ccView
            anchors.fill: parent
            onRequestClose: ccPopup.dismiss()
        }
    }

    Connections {
        target: bluetooth
        function onPromptChanged() { if (!bluetooth.prompt.kind) popupClose.restart(); }
    }
    // A popup closes a moment after the pointer leaves it (unless it comes back).
    Timer {
        id: popupClose
        interval: 700
        onTriggered: {
            if (!calendarPopup.hovered) calendarPopup.dismiss();
            if (!weatherPopup.hovered) weatherPopup.dismiss();
            // (Not while Bluetooth pairing is waiting on you: the code would go with it.)
            if (!ccPopup.hovered && !bridge.menuOpen && !bluetooth.prompt.kind) ccPopup.dismiss();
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
