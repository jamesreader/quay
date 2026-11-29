import QtQuick
import org.kde.notificationmanager as NotificationManager

// Notification popups. Quay runs Plasma's notification service (main.cpp), so what pops up
// follows System Settings → Notifications: Do Not Disturb (also in the control centre), apps
// whose popups are off, low-priority and critical-in-DND choices, full-screen and screen-sharing
// quiet. Quay decides where they show and how they leave (NotificationPopup.qml): a corner of the
// dock's screen, newest nearest the corner, a countdown, then a slow fade.
Item {
    id: manager

    property var dockWindow: null                    // the popups go on the dock's screen
    property real insetTop: 0                        // room for the bar when it doesn't reserve it
    property real insetBottom: 0                     // room for the dock when it doesn't reserve it
    property real insetLeft: 0
    property real insetRight: 0

    readonly property string corner: settings.notificationPosition
    readonly property real margin: 10                // from the screen's edges
    readonly property real spacing: 10               // between popups
    readonly property alias model: popupModel

    NotificationManager.Settings {
        id: nset
        live: true
    }

    // Do Not Disturb, as Plasma's own applet works it out.
    property double now: Date.now()
    Timer { interval: 15000; running: true; repeat: true; onTriggered: manager.now = Date.now() }
    readonly property bool inhibited: {
        if (!NotificationManager.Server.valid)
            return false;
        const until = nset.notificationsInhibitedUntil;
        return (until !== undefined && until !== null && !isNaN(until.getTime()) && now < until.getTime())
            || nset.notificationsInhibitedByApplication
            || (nset.inhibitNotificationsWhenScreensMirrored && nset.screensMirrored)
            || (nset.inhibitNotificationsWhenFullscreen && nset.fullscreenFocused);
    }
    Binding {
        target: NotificationManager.Server
        property: "inhibited"
        value: manager.inhibited
    }

    NotificationManager.Notifications {
        id: popupModel
        showExpired: false
        showDismissed: false
        showJobs: false
        showNotifications: true
        blacklistedDesktopEntries: nset.popupBlacklistedApplications
        blacklistedNotifyRcNames: nset.popupBlacklistedServices
        whitelistedDesktopEntries: manager.inhibited ? nset.doNotDisturbPopupWhitelistedApplications : []
        whitelistedNotifyRcNames: manager.inhibited ? nset.doNotDisturbPopupWhitelistedServices : []
        sortMode: NotificationManager.Notifications.SortByDate
        sortOrder: Qt.DescendingOrder
        groupMode: NotificationManager.Notifications.GroupDisabled
        urgencies: {
            let u = 0;
            if (!manager.inhibited || nset.criticalPopupsInDoNotDisturbMode)
                u |= NotificationManager.Notifications.CriticalUrgency;
            if (!manager.inhibited)
                u |= NotificationManager.Notifications.NormalUrgency;
            if (!manager.inhibited && nset.lowPriorityPopups)
                u |= NotificationManager.Notifications.LowUrgency;
            return u;
        }
    }

    Instantiator {
        id: popups
        model: settings.notificationPopups ? popupModel : null
        delegate: NotificationPopup {
            notes: manager
        }
        onObjectAdded: manager.relayout()
        onObjectRemoved: manager.relayoutLater()
    }

    // A new popup: play the sound the app asked for (Plasma's applet does the same).
    function popupShown(popup) {
        if (!nset.notificationSoundsInhibited && typeof popupModel.playSoundHint === "function")
            popupModel.playSoundHint(popupModel.index(popup.index, 0));
    }

    // Stacks the popups out from the corner, newest first. Ones that don't fit on the screen
    // wait, hidden, until there's room.
    function relayout() {
        const room = (dockWindow && dockWindow.screen ? dockWindow.screen.height : 2160)
                     - insetTop - insetBottom - 2 * margin;
        let at = 0;
        for (let i = 0; i < popups.count; ++i) {
            const p = popups.objectAt(i);
            if (!p)
                continue;
            p.offset = at;
            p.fits = at + p.cardHeight <= room;
            at += p.cardHeight + spacing;
        }
    }
    function relayoutLater() { Qt.callLater(relayout); }

    function placeAll() {
        for (let i = 0; i < popups.count; ++i) {
            const p = popups.objectAt(i);
            if (p)
                p.place();
        }
        relayoutLater();
    }
    onCornerChanged: placeAll()
    onInsetTopChanged: placeAll()
    onInsetBottomChanged: placeAll()
    onInsetLeftChanged: placeAll()
    onInsetRightChanged: placeAll()
}
