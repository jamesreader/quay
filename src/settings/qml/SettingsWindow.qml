import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Quay's settings. Runs inside the dock's process, so every change shows on the dock as
// you make it; settings save themselves a moment later (to ~/.config/quayrc).
Kirigami.ApplicationWindow {
    id: win

    title: "Quay Settings"
    width: Kirigami.Units.gridUnit * 52
    height: Kirigami.Units.gridUnit * 40
    minimumWidth: Kirigami.Units.gridUnit * 36
    minimumHeight: Kirigami.Units.gridUnit * 26
    visible: true

    property string currentPage: ""
    property string query: ""

    // "Items" or "Items:add" (a page, then something for it to do).
    function showPage(name) {
        const parts = String(name).split(":");
        const page = pages.find(p => p.name === parts[0]) ? parts[0] : "Presets";
        if (currentPage !== page || pageStack.depth === 0) {
            currentPage = page;
            pageStack.clear();
            pageStack.push(Qt.resolvedUrl(page + "Page.qml"));
        }
        if (parts.length > 1 && pageStack.currentItem && pageStack.currentItem.runAction)
            pageStack.currentItem.runAction(parts[1]);
        win.show();
        win.raise();
        win.requestActivate();
    }

    readonly property var pages: [
        { name: "Presets", text: "Presets", icon: "games-config-theme" },
        { name: "Magnification", text: "Magnification", icon: "zoom-in" },
        { name: "Dock", text: "Size & Position", icon: "preferences-desktop-display" },
        { name: "Hiding", text: "Hiding", icon: "view-hidden" },
        { name: "Behaviour", text: "Behaviour", icon: "preferences-system-windows-behavior" },
        { name: "Look", text: "Look", icon: "preferences-desktop-theme-global" },
        { name: "Animation", text: "Animations", icon: "preferences-desktop-effects" },
        { name: "Items", text: "On the Dock", icon: "view-list-icons" },
        { name: "Widgets", text: "Calendar, Weather, Trash", icon: "weather-few-clouds" },
        { name: "Bar", text: "Top Bar", icon: "view-split-top-bottom" },
        { name: "Notifications", text: "Notifications", icon: "preferences-desktop-notification-bell" },
        { name: "Edges", text: "Corners & Edges", icon: "input-mouse" }
    ]

    // Every setting, for the search box: [page, what it's called, other words for it].
    readonly property var settingsIndex: [
        ["Presets", "Presets", "preset macos mydockfinder snappy showboat calm still save theme style"],
        ["Dock", "Icon size", "size big small"],
        ["Magnification", "Magnified size", "magnification zoom magnify big fisheye"],
        ["Magnification", "Magnification reach", "zoom width neighbours"],
        ["Magnification", "Magnify and settle speed", "zoom speed curve animation"],
        ["Dock", "Spacing between icons", "gap"],
        ["Dock", "Padding", "margin"],
        ["Dock", "Space between the icons and the screen edge", "edge gap bottom margin close"],
        ["Dock", "Running dots: distance from the screen edge", "indicator dot edge position"],
        ["Dock", "Screen edge", "position left right bottom"],
        ["Dock", "Screen", "monitor display multi-monitor main primary second"],
        ["Bar", "Bar screen", "monitor display multi-monitor main primary top bar"],
        ["Bar", "Bar style", "top bar acrylic frosted blur transparent clear"],
        ["Bar", "Bar text", "top bar text colour color dark light contrast adaptive wallpaper readable clock"],
        ["Notifications", "Show notification popups", "notifications popup toast alert message"],
        ["Notifications", "Notification position", "notifications corner top right left bottom centre center"],
        ["Notifications", "Notifications stay for", "notifications timeout duration seconds countdown"],
        ["Notifications", "Notifications fade away", "notifications fade slow fade-out"],
        ["Notifications", "Notification countdown bar", "notifications timer progress countdown"],
        ["Notifications", "Notification style", "notifications acrylic frosted blur translucent glass"],
        ["Notifications", "Notification opacity", "notifications transparent translucent see-through"],
        ["Notifications", "Notification history", "notifications history missed control centre center"],
        ["Notifications", "Do Not Disturb", "notifications dnd quiet silence"],
        ["Dock", "Offset along the edge", "move shift position"],
        ["Dock", "Keep windows clear of the dock", "reserve space maximize"],
        ["Hiding", "Hide the dock", "auto-hide autohide hiding dodge overlap"],
        ["Hiding", "Wait before showing", "show delay reveal"],
        ["Hiding", "Wait before hiding", "hide delay"],
        ["Hiding", "Slide in and out", "speed animation curve"],
        ["Hiding", "Reveal from", "edge strip trigger corner"],
        ["Behaviour", "Opacity while not in use", "translucent transparent fade resting"],
        ["Behaviour", "Fade in and out", "speed"],
        ["Behaviour", "Stay solid after the pointer leaves", "linger"],
        ["Behaviour", "App names", "labels tooltips"],
        ["Behaviour", "Lock icons", "drag rearrange move"],
        ["Behaviour", "Darken icons while pressed", "click feedback"],
        ["Behaviour", "Popup delay", "calendar weather hover"],
        ["Behaviour", "Rearranging speed", "slide move icons"],
        ["Behaviour", "Sounds", "trash audio"],
        ["Behaviour", "Right-click menu", "log out logout restart reboot shut down shutdown power menu"],
        ["Behaviour", "Window previews", "preview thumbnail live hover windows"],
        ["Look", "Dock background", "glass frosted shelf blur tint colour color"],
        ["Look", "Reflections", "mirror shelf floor"],
        ["Look", "Running indicators", "dots line glow focused active"],
        ["Look", "Separators", "line divider"],
        ["Look", "Launchpad", "launchpad icon size grid all apps"],
        ["Look", "Screen corners", "rounded screen corners radius display mac"],
        ["Bar", "Menus follow the pointer", "global menu window under mouse hover focus"],
        ["Look", "Label style", "names tooltip pill"],
        ["Animation", "Launch bounce", "hop jump height"],
        ["Animation", "Closing blur style", "blur out soft edges gaussian haze dissolve close window"],
        ["Animation", "Opening blur style", "blur out soft edges gaussian haze open window"],
        ["Animation", "Blur Out", "window close open blur strength glow"],
        ["Animation", "Magic Lamp", "minimize genie"],
        ["Items", "Drawers", "drawer stack fan grid list folder group hover"],
        ["Items", "Folder stacks", "folder stack downloads files fan sort newest click"],
        ["Items", "Pinned apps and items", "add app separator space folder system shortcut remove order"],
        ["Widgets", "Calendar", "week numbers date"],
        ["Widgets", "Weather", "location city units forecast temperature animation"],
        ["Widgets", "Trash", "empty bin"],
        ["Bar", "Top bar", "menu bar finder clock hide delay"],
        ["Bar", "Network status", "network online offline internet wifi wired ethernet connection icon tray"],
        ["Edges", "Window zones", "zones snap layouts tiling fancyzones snap assist drag top split halves thirds"],
        ["Edges", "Window snapping", "snap magnet windows edges align drag"],
        ["Edges", "Hot corners", "corner show desktop present windows overview action"],
        ["Edges", "Screen edge glow", "blue glow corner kwin top bar panel push back delay"]
    ]
    readonly property var results: {
        const q = query.trim().toLowerCase();
        if (q === "")
            return [];
        const words = q.split(/\s+/);
        return settingsIndex.filter(e => words.every(w => (e[1] + " " + e[2] + " " + e[0]).toLowerCase().indexOf(w) >= 0));
    }

    globalDrawer: Kirigami.GlobalDrawer {
        id: drawer
        modal: false
        collapsible: false
        width: Kirigami.Units.gridUnit * 13
        title: "Quay"
        titleIcon: "quay"

        topContent: [
            Kirigami.SearchField {
                Layout.fillWidth: true
                placeholderText: "Find a setting…"
                onTextChanged: win.query = text
                onAccepted: if (win.results.length > 0) win.showPage(win.results[0][0])
            }
        ]

        actions: win.query.trim() === ""
                 ? win.pages.map(p => pageAction.createObject(drawer, { page: p }))
                 : win.results.map(r => resultAction.createObject(drawer, { entry: r }))

        Component {
            id: pageAction
            Kirigami.Action {
                property var page
                text: page.text
                icon.name: page.icon
                checkable: true
                checked: win.currentPage === page.name
                onTriggered: win.showPage(page.name)
            }
        }
        Component {
            id: resultAction
            Kirigami.Action {
                property var entry
                text: entry[1]
                icon.name: win.pages.find(p => p.name === entry[0]).icon
                tooltip: win.pages.find(p => p.name === entry[0]).text
                onTriggered: win.showPage(entry[0])
            }
        }
    }

    pageStack.globalToolBar.style: Kirigami.ApplicationHeaderStyle.ToolBar
    Component.onCompleted: if (currentPage === "") showPage("Presets")
}
