import QtQuick
import org.kde.taskmanager as TaskManager
import org.kde.pipewire as PipeWire
import org.kde.kirigami as Kirigami
import "ZoneLayouts.js" as ZoneLayouts

// Window zones on one screen (see zones.h). While you drag a window:
//   - near the top, a shelf of layouts drops down; let go over a zone in one of them;
//   - pull down out of the shelf and the layout you were over unfolds to full size: let go
//     anywhere in it, and near a border between zones the window spans both;
//   - "Back to layouts" at the top folds it up again.
// After a snap, Snap Assist shows your other windows in the zones left over: click one to
// put it there (Esc or a click elsewhere to stop).
Item {
    id: root

    property string screenName
    property rect screenRect

    readonly property color accent: "#2f8cf0"

    // ---- geometry (all local to this screen) ----
    readonly property var areaG: zones.areas[screenName] || null
    readonly property rect area: areaG ? Qt.rect(areaG.x - screenRect.x, areaG.y - screenRect.y, areaG.width, areaG.height)
                                       : Qt.rect(0, 0, width, height)
    readonly property point cur: Qt.point(zones.cursor.x - screenRect.x, zones.cursor.y - screenRect.y)
    readonly property bool here: zones.dragging && cur.x >= 0 && cur.y >= 0
                                 && cur.x < screenRect.width && cur.y < screenRect.height
    readonly property real gap: settings.zoneGap
    readonly property var layouts: ZoneLayouts.forAspect(area.width / Math.max(1, area.height))

    function zoneRect(li, zi) {
        const f = layouts[li].zones[zi];
        const W = area.width - gap, H = area.height - gap;
        return Qt.rect(area.x + gap + f[0] * W, area.y + gap + f[1] * H, f[2] * W - gap, f[3] * H - gap);
    }
    function inside(r, p, pad) {
        pad = pad || 0;
        return p.x >= r.x - pad && p.x < r.x + r.width + pad && p.y >= r.y - pad && p.y < r.y + r.height + pad;
    }
    function union(a, b) {
        const x = Math.min(a.x, b.x), y = Math.min(a.y, b.y);
        return Qt.rect(x, y, Math.max(a.x + a.width, b.x + b.width) - x, Math.max(a.y + a.height, b.y + b.height) - y);
    }
    function overlaps(a, b) {
        return a.x < b.x + b.width - 2 && b.x < a.x + a.width - 2 && a.y < b.y + b.height - 2 && b.y < a.y + a.height - 2;
    }
    function global(r) {
        return Qt.rect(r.x + screenRect.x, r.y + screenRect.y, r.width, r.height);
    }

    // ---- the shelf ----
    readonly property int cols: Math.min(5, Math.ceil(layouts.length / 2))
    readonly property int rows: Math.ceil(layouts.length / cols)
    readonly property real miniW: 156
    readonly property real miniH: Math.round(miniW * area.height / Math.max(1, area.width))
    readonly property real pad: 16
    readonly property real spacing: 14
    readonly property real labelH: 22
    readonly property real shelfW: cols * miniW + (cols - 1) * spacing + 2 * pad
    readonly property real shelfH: rows * (miniH + labelH) + (rows - 1) * spacing + 2 * pad
    readonly property real shelfX: area.x + area.width / 2 - shelfW / 2
    readonly property real shelfY: area.y + 10
    function miniRect(li) {
        const c = li % cols, r = Math.floor(li / cols);
        return Qt.rect(shelfX + pad + c * (miniW + spacing), shelfY + pad + r * (miniH + labelH + spacing), miniW, miniH);
    }
    function miniZoneRect(li, zi) {
        const m = miniRect(li), f = layouts[li].zones[zi], g = 3;
        return Qt.rect(m.x + g + f[0] * (m.width - g), m.y + g + f[1] * (m.height - g),
                       f[2] * (m.width - g) - g, f[3] * (m.height - g) - g);
    }
    readonly property rect backBar: Qt.rect(area.x + area.width / 2 - 150, area.y + 10, 300, 40)

    // ---- what the pointer is doing ----
    property bool shelfOpen: false
    property int lastLayout: -1     // the layout you rested on in the shelf (what pulling down opens)
    property int unfolded: -1       // a layout shown full size
    property int hoverLayout: -1
    property int hoverZone: -1
    property rect targetLocal: Qt.rect(0, 0, 0, 0)
    property int targetLayout: -1
    property var targetZones: []

    function reset() {
        shelfOpen = false;
        lastLayout = -1;
        unfolded = -1;
        hoverLayout = -1;
        hoverZone = -1;
        targetLocal = Qt.rect(0, 0, 0, 0);
        targetLayout = -1;
        targetZones = [];
    }
    function setTarget(r, li, zs) {
        targetLocal = r;
        targetLayout = li;
        targetZones = zs;
        if (here)
            zones.target = r.width > 0 ? global(r) : Qt.rect(0, 0, 0, 0);
    }

    function track() {
        if (!here) {
            shelfOpen = false;
            unfolded = -1;
            hoverLayout = -1;
            hoverZone = -1;
            targetLocal = Qt.rect(0, 0, 0, 0);
            return;
        }
        const p = cur;
        if (unfolded >= 0) {
            if (inside(backBar, p)) {
                unfolded = -1;       // back to the shelf
                shelfOpen = true;
            } else {
                // The zone under the pointer; near a border between zones, both of them.
                const reach = settings.zoneSpan ? gap / 2 + 28 : gap / 2;
                let hit = [];
                for (let i = 0; i < layouts[unfolded].zones.length; ++i)
                    if (inside(zoneRect(unfolded, i), p, reach))
                        hit.push(i);
                const deep = hit.filter(i => inside(zoneRect(unfolded, i), p, -28));
                if (deep.length === 1)
                    hit = deep;
                let r = Qt.rect(0, 0, 0, 0);
                hit.forEach((i, k) => { r = k === 0 ? zoneRect(unfolded, i) : union(r, zoneRect(unfolded, i)); });
                setTarget(r, unfolded, hit);
                return;
            }
        }
        const shelf = Qt.rect(shelfX, shelfY, shelfW, shelfH);
        if (!shelfOpen) {
            if (p.y < area.y + 40 && Math.abs(p.x - (area.x + area.width / 2)) < Math.max(shelfW / 2, area.width * 0.3))
                shelfOpen = true;
        } else if (!inside(shelf, p, 36)) {
            // Pulled down out of the shelf: unfold the layout you were over.
            if (p.y > shelf.y + shelf.height && lastLayout >= 0 && settings.zoneUnfold)
                unfolded = lastLayout;
            shelfOpen = false;
            hoverLayout = -1;
            hoverZone = -1;
            if (unfolded >= 0) {
                track();
                return;
            }
            lastLayout = -1;
        }
        if (shelfOpen) {
            hoverLayout = -1;
            hoverZone = -1;
            for (let li = 0; li < layouts.length; ++li) {
                if (!inside(miniRect(li), p, spacing / 2))
                    continue;
                hoverLayout = li;
                for (let zi = 0; zi < layouts[li].zones.length; ++zi)
                    if (inside(miniZoneRect(li, zi), p, 1.5))
                        hoverZone = zi;
                break;
            }
            if (hoverZone >= 0)
                setTarget(zoneRect(hoverLayout, hoverZone), hoverLayout, [hoverZone]);
            else
                setTarget(Qt.rect(0, 0, 0, 0), -1, []);
        } else {
            setTarget(Qt.rect(0, 0, 0, 0), -1, []);
        }
    }

    // Resting on a layout for a moment chooses it for pulling down, so passing over the
    // second row on the way down doesn't change your mind for you.
    onHoverLayoutChanged: {
        if (hoverLayout >= 0 && lastLayout < 0)
            lastLayout = hoverLayout;    // the first one counts at once
        else if (hoverLayout >= 0)
            dwell.restart();
        else
            dwell.stop();
    }
    Timer {
        id: dwell
        interval: 220
        onTriggered: if (root.hoverLayout >= 0) root.lastLayout = root.hoverLayout
    }

    Connections {
        target: zones
        function onCursorChanged() { root.track(); }
        function onDraggingChanged() {
            if (zones.dragging)
                root.track();
            else
                root.reset();
        }
        function onDropped(rect, windowId) { root.startAssist(windowId); }
    }

    // ---- Snap Assist ----
    TaskManager.VirtualDesktopInfo { id: desktopInfo }
    TaskManager.ActivityInfo { id: activityInfo }
    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        sortMode: TaskManager.TasksModel.SortLastActivated !== undefined ? TaskManager.TasksModel.SortLastActivated
                                                                        : TaskManager.TasksModel.SortAlpha
        filterByVirtualDesktop: true
        virtualDesktop: desktopInfo.currentDesktop
        filterByActivity: true
        activity: activityInfo.currentActivity
    }
    readonly property bool assisting: zones.assistScreen === screenName
    property var assistZones: []    // [{rect, filled}]
    property var candidates: []     // [{uuid, title, icon, used}]
    onAssistingChanged: if (assisting) forceActiveFocus()

    function windowsExcept(id) {
        const R = TaskManager.AbstractTasksModel, out = [];
        const strip = s => String(s).replace(/[{}]/g, "");
        for (let i = 0; i < tasks.count; ++i) {
            const idx = tasks.index(i, 0);
            if (tasks.data(idx, R.IsWindow) !== true)
                continue;
            const ids = tasks.data(idx, R.WinIdList);
            const uuid = ids && ids.length ? String(ids[0]) : "";
            if (uuid === "" || strip(uuid) === strip(id))
                continue;
            out.push({ uuid: uuid, title: tasks.data(idx, Qt.DisplayRole) || "",
                       icon: tasks.data(idx, Qt.DecorationRole), used: false });
        }
        return out.slice(0, 8);
    }
    function startAssist(windowId) {
        if (!here || !settings.zoneSnapAssist || targetLayout < 0)
            return;
        let rest = [];
        for (let i = 0; i < layouts[targetLayout].zones.length; ++i) {
            const r = zoneRect(targetLayout, i);
            if (targetZones.indexOf(i) < 0 && !overlaps(r, targetLocal))
                rest.push({ rect: r, filled: false });
        }
        const others = windowsExcept(windowId);
        if (rest.length === 0 || others.length === 0)
            return;
        candidates = others;
        assistZones = rest;
        zones.beginAssist(screenName);
    }
    function fill(zi, cand) {
        zones.place(cand.uuid, global(assistZones[zi].rect));
        assistZones = assistZones.map((z, i) => i === zi ? { rect: z.rect, filled: true } : z);
        candidates = candidates.map(c => c.uuid === cand.uuid ? Object.assign({}, c, { used: true }) : c);
        if (assistZones.every(z => z.filled) || candidates.every(c => c.used))
            zones.endAssist();
    }
    Keys.onEscapePressed: zones.endAssist()

    // ================= drawing =================

    // The hint at the top while dragging: there's a shelf up here.
    Rectangle {
        visible: root.here && !root.shelfOpen && root.unfolded < 0
        x: root.area.x + root.area.width / 2 - width / 2
        y: root.area.y + 6
        width: 120
        height: 6
        radius: 3
        color: Qt.rgba(1, 1, 1, 0.55)
        border.color: Qt.rgba(0, 0, 0, 0.3)
    }

    // Unfolded layout: its zones at full size.
    Repeater {
        model: root.here && root.unfolded >= 0 ? root.layouts[root.unfolded].zones.length : 0
        delegate: Rectangle {
            required property int index
            readonly property rect r: root.zoneRect(root.unfolded, index)
            x: r.x; y: r.y; width: r.width; height: r.height
            radius: 14
            color: Qt.rgba(1, 1, 1, 0.06)
            border.color: Qt.rgba(1, 1, 1, 0.4)
            border.width: 2
        }
    }
    Rectangle {  // back to the shelf
        visible: root.here && root.unfolded >= 0
        x: root.backBar.x; y: root.backBar.y; width: root.backBar.width; height: root.backBar.height
        radius: height / 2
        color: root.inside(root.backBar, root.cur) ? root.accent : Qt.rgba(0.09, 0.09, 0.11, 0.9)
        border.color: Qt.rgba(1, 1, 1, 0.15)
        Text {
            anchors.centerIn: parent
            text: "↑  Back to layouts"
            color: "white"
            font.pixelSize: 14
        }
    }

    // Where the window will go.
    Rectangle {
        id: highlight
        readonly property bool on: root.here && root.targetLocal.width > 0
        opacity: on ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 120 } }
        x: root.targetLocal.x; y: root.targetLocal.y; width: root.targetLocal.width; height: root.targetLocal.height
        Behavior on x { enabled: highlight.on; NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        Behavior on y { enabled: highlight.on; NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        Behavior on width { enabled: highlight.on; NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        Behavior on height { enabled: highlight.on; NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        radius: 14
        color: Qt.rgba(0.18, 0.55, 0.94, 0.28)
        border.color: root.accent
        border.width: 2
        Column {
            anchors.centerIn: parent
            spacing: 4
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, highlight.width - 30)
                elide: Text.ElideRight
                text: zones.caption
                color: "white"
                font.pixelSize: 16
                font.weight: Font.DemiBold
                style: Text.Outline
                styleColor: Qt.rgba(0, 0, 0, 0.35)
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Math.round(highlight.width) + " × " + Math.round(highlight.height)
                color: Qt.rgba(1, 1, 1, 0.8)
                font.pixelSize: 12
                style: Text.Outline
                styleColor: Qt.rgba(0, 0, 0, 0.35)
            }
        }
    }

    // The shelf of layouts.
    Item {
        id: shelf
        readonly property bool on: root.here && root.shelfOpen
        x: root.shelfX; y: root.shelfY; width: root.shelfW; height: root.shelfH
        opacity: on ? 1 : 0
        visible: opacity > 0
        scale: on ? 1 : 0.94
        transformOrigin: Item.Top
        Behavior on opacity { NumberAnimation { duration: 130 } }
        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Rectangle {
            anchors.fill: parent
            radius: 20
            color: Qt.rgba(0.09, 0.09, 0.11, 0.92)
            border.color: Qt.rgba(1, 1, 1, 0.12)
        }
    }
    Repeater {
        model: shelf.visible ? root.layouts.length : 0
        delegate: Item {
            id: mini
            required property int index
            readonly property rect m: root.miniRect(index)
            readonly property bool hovered: root.hoverLayout === index || (root.hoverLayout < 0 && root.lastLayout === index)
            x: m.x; y: m.y; width: m.width; height: m.height + root.labelH
            opacity: shelf.opacity
            Rectangle {
                width: parent.width
                height: mini.m.height
                radius: 8
                color: Qt.rgba(1, 1, 1, mini.hovered ? 0.1 : 0.04)
                border.color: Qt.rgba(1, 1, 1, mini.hovered ? 0.35 : 0.1)
            }
            Repeater {
                model: root.layouts[mini.index].zones.length
                delegate: Rectangle {
                    required property int index
                    readonly property rect zr: root.miniZoneRect(mini.index, index)
                    x: zr.x - mini.m.x; y: zr.y - mini.m.y; width: zr.width; height: zr.height
                    radius: 4
                    color: mini.hovered && root.hoverZone === index ? root.accent : Qt.rgba(1, 1, 1, mini.hovered ? 0.24 : 0.16)
                    Behavior on color { ColorAnimation { duration: 90 } }
                }
            }
            Text {
                y: mini.m.height + 4
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.layouts[mini.index].name
                color: Qt.rgba(1, 1, 1, mini.hovered ? 0.95 : 0.6)
                font.pixelSize: 11
                elide: Text.ElideRight
            }
        }
    }
    Text {  // how to unfold
        visible: shelf.visible && root.lastLayout >= 0 && settings.zoneUnfold
        opacity: shelf.opacity
        x: root.shelfX
        y: root.shelfY + root.shelfH + 8
        width: root.shelfW
        horizontalAlignment: Text.AlignHCenter
        text: "Pull down to open “" + (root.lastLayout >= 0 ? root.layouts[root.lastLayout].name : "") + "” full size"
        color: "white"
        font.pixelSize: 12
        style: Text.Outline
        styleColor: Qt.rgba(0, 0, 0, 0.5)
    }

    // Snap Assist.
    Rectangle {
        anchors.fill: parent
        visible: root.assisting
        color: Qt.rgba(0, 0, 0, 0.3)
        MouseArea {
            anchors.fill: parent
            onClicked: zones.endAssist()
        }
    }
    Repeater {
        model: root.assisting ? root.assistZones : []
        delegate: Rectangle {
            id: card
            required property var modelData
            required property int index
            readonly property var avail: root.candidates.filter(c => !c.used)
            readonly property int n: Math.max(1, avail.length)
            readonly property int cols: Math.max(1, Math.min(n, Math.ceil(Math.sqrt(n * (width / Math.max(1, height)) / 1.4))))
            readonly property real thumbW: Math.min(480, (width - 40 - (cols - 1) * 14) / cols)
            readonly property real thumbH: Math.round(thumbW * 0.6)
            visible: !modelData.filled
            x: modelData.rect.x; y: modelData.rect.y; width: modelData.rect.width; height: modelData.rect.height
            radius: 14
            color: Qt.rgba(0.08, 0.08, 0.1, 0.78)
            border.color: Qt.rgba(1, 1, 1, 0.2)
            MouseArea { anchors.fill: parent }   // a click on the card isn't a click outside
            Text {
                y: 14
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: "Choose a window for this space   ·   Esc to finish"
                color: Qt.rgba(1, 1, 1, 0.8)
                font.pixelSize: 13
            }

            Flickable {
                anchors.fill: parent
                anchors.margins: 20
                anchors.topMargin: 44
                contentWidth: width
                contentHeight: flow.height
                clip: true
                interactive: contentHeight > height
                Flow {
                    id: flow
                    width: card.cols * card.thumbW + (card.cols - 1) * 14
                    x: Math.max(0, (parent.width - width) / 2)
                    y: Math.max(0, (card.height - 64 - height) / 2)
                    spacing: 14
                    Repeater {
                        model: card.avail
                        delegate: Item {
                            id: cand
                            required property var modelData
                            width: card.thumbW
                            height: card.thumbH + 28
                            TaskManager.ScreencastingRequest {
                                id: stream
                                uuid: cand.modelData.uuid
                            }
                            Rectangle {
                                width: parent.width
                                height: card.thumbH
                                radius: 8
                                color: Qt.rgba(0, 0, 0, 0.35)
                                border.color: pick.containsMouse ? root.accent : Qt.rgba(1, 1, 1, 0.14)
                                border.width: pick.containsMouse ? 2 : 1
                                clip: true
                                PipeWire.PipeWireSourceItem {
                                    id: picture
                                    anchors.fill: parent
                                    anchors.margins: 3
                                    nodeId: stream.nodeId
                                    visible: nodeId > 0
                                }
                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    visible: !picture.visible
                                    width: Math.min(parent.width, parent.height) * 0.4
                                    height: width
                                    source: cand.modelData.icon
                                }
                            }
                            Row {
                                y: card.thumbH + 6
                                spacing: 6
                                width: parent.width
                                Kirigami.Icon {
                                    width: 18
                                    height: 18
                                    source: cand.modelData.icon
                                }
                                Text {
                                    width: parent.width - 24
                                    text: cand.modelData.title
                                    color: "white"
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                            }
                            MouseArea {
                                id: pick
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.fill(card.index, cand.modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
