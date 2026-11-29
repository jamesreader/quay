import QtQuick
import QtQuick.Window
import QtQuick.Shapes
import Qt5Compat.GraphicalEffects as GE
import org.kde.taskmanager as TaskManager

// Quay's dock. In dev builds, save any QML file here and the running dock reloads itself.
//
// The zoom is a smooth "fisheye" along the dock. Each point's magnification falls off as
// cos^2 of its distance from the pointer, and every position is the integral of that
// magnification. So the spot under the pointer never moves, icons never overlap, and
// nothing snaps to whole pixels. Qt Quick draws on the GPU and animates on the display's
// frame clock, so it can't draw more often than the screen refreshes.
//
// What's on the dock comes from settings.launchers (resolved by the bridge into
// bridge.items): pinned apps, separators, blank spaces, the calendar, weather and trash,
// system actions and folders. Apps and their windows come from Plasma's own task model.
// Every item has a "slot" along the dock; slots glide to new places when things change.
Item {
    id: root

    // ---- Tunables: all live settings (quaysettings.kcfg, ~/.config/quayrc) ------------
    readonly property real baseSize: settings.iconSize
    readonly property real maxSize: Math.max(settings.zoomSize, settings.iconSize)
    readonly property real spacing: settings.spacing
    readonly property real padding: settings.padding
    // Between the icons and the screen edge (MDF puts the icons nearly on the edge).
    readonly property real edgeGap: settings.edgeGap < 0 ? padding : settings.edgeGap
    readonly property real separatorSlot: settings.separatorWidth
    readonly property color separatorColor: settings.separatorColor
    readonly property bool autoSeparator: settings.autoSeparator
    readonly property real reach: settings.zoomReach
    readonly property int zoomInMs: settings.zoomInMs
    readonly property int zoomInEasing: easingType(settings.zoomInCurve)
    readonly property int zoomOutMs: settings.zoomOutMs
    readonly property int zoomOutEasing: easingType(settings.zoomOutCurve)
    readonly property real restOpacity: settings.restOpacity
    readonly property int fadeInMs: settings.fadeInMs
    readonly property int lingerMs: settings.lingerMs
    readonly property int fadeOutMs: settings.fadeOutMs
    readonly property string background: settings.background
    readonly property real bounceHeight: baseSize * settings.bounceHeight
    readonly property int bounceUpMs: settings.bounceUpMs
    readonly property int bounceDownMs: settings.bounceDownMs
    readonly property int launchBounces: settings.launchBounces
    readonly property int launchTimeoutMs: settings.launchTimeoutMs
    readonly property bool showTooltips: settings.showTooltips
    readonly property int tooltipFadeMs: settings.tooltipFadeMs
    readonly property bool locked: settings.lockIcons
    readonly property int rearrangeMs: settings.rearrangeMs
    readonly property string hideMode: settings.autoHide
    // ---------------------------------------------------------------------------

    function easingType(name) {
        const curves = {
            "Linear": Easing.Linear,
            "InQuad": Easing.InQuad,
            "InCubic": Easing.InCubic,
            "OutQuad": Easing.OutQuad,
            "OutCubic": Easing.OutCubic,
            "OutQuart": Easing.OutQuart,
            "OutExpo": Easing.OutExpo,
            "OutBack": Easing.OutBack,
            "OutElastic": Easing.OutElastic,
            "InOutQuad": Easing.InOutQuad,
            "InOutCubic": Easing.InOutCubic,
            "InOutSine": Easing.InOutSine,
            "InOutBack": Easing.InOutBack
        };
        return curves[name] !== undefined ? curves[name] : Easing.OutQuad;
    }

    // ---- Geometry -------------------------------------------------------------
    readonly property string edge: settings.edge === "right" || settings.edge === "bottom" ? settings.edge : "left"
    readonly property bool vertical: edge !== "bottom"
    readonly property real dpr: Screen.devicePixelRatio
    readonly property real kMax: maxSize / baseSize - 1
    readonly property real reachPx: reach * (baseSize + spacing)
    readonly property bool shelf: background === "shelf" && !vertical
    readonly property bool reflect: settings.reflection && !vertical
    // The glass shelf and reflections need a floor under the icons.
    readonly property real floor: shelf || reflect ? Math.round(baseSize * 0.3) : 0
    readonly property real labelRoom: vertical ? 260 : 46
    readonly property real restBand: baseSize + padding + edgeGap + floor
    readonly property real zoomBand: maxSize + padding + edgeGap + floor
    readonly property real thickness: zoomBand + bounceHeight + labelRoom
    readonly property real alongLength: vertical ? height : width
    // Where the dock starts along its edge: centred, moved by the offset, kept on screen.
    readonly property real s0: Math.max(4, Math.min(alongLength - restLength - 4,
                                                    (alongLength - restLength) / 2 + settings.offset))

    onThicknessChanged: Qt.callLater(reportMetrics)
    onRestBandChanged: Qt.callLater(reportMetrics)
    function reportMetrics() {
        bridge.setDockMetrics(thickness, restBand);
    }

    // Layout depends on these, so re-lay the dock when they change.
    onBaseSizeChanged: Qt.callLater(rebuildSlots)
    onSpacingChanged: Qt.callLater(rebuildSlots)
    onPaddingChanged: Qt.callLater(rebuildSlots)
    onEdgeGapChanged: Qt.callLater(rebuildSlots)
    onSeparatorSlotChanged: Qt.callLater(rebuildSlots)
    onAutoSeparatorChanged: Qt.callLater(rebuildSlots)
    onRestOpacityChanged: {
        if (!hovering && !linger.running && !fadeAnim.running)
            content.opacity = restOpacity;
    }
    onEdgeChanged: Qt.callLater(updateInput)
    readonly property string hideStyle: settings.hideStyle
    onHideStyleChanged: Qt.callLater(updateInput)
    onS0Changed: Qt.callLater(updateInput)
    onHideModeChanged: {
        Qt.callLater(computeOverlap);
        Qt.callLater(updateInput);
        if (hideMode === "off")
            slideIn();
    }

    // Window coordinate for something `offset` away from the screen edge, `extent` deep.
    function crossPos(offset, extent) {
        if (edge === "right")
            return width - offset - extent;
        if (edge === "left")
            return offset;
        return height - offset - extent;
    }
    // Dock coordinates → screen coordinates (the dock's surface runs along its whole edge).
    readonly property real screenWidth: Screen.width
    readonly property real screenHeight: Screen.height
    function toScreen(x, y) {
        return { x: (edge === "right" ? screenWidth - width : 0) + x, y: screenHeight - height + y };
    }

    // ---- Plasma's task model ----
    TaskManager.ActivityInfo {
        id: activityInfo
    }
    TaskManager.VirtualDesktopInfo {
        id: desktopInfo
    }
    TaskManager.TasksModel {
        id: tasks
        sortMode: TaskManager.TasksModel.SortManual
        groupMode: TaskManager.TasksModel.GroupApplications
        groupInline: false
        separateLaunchers: false
        launchInPlace: true
        hideActivatedLaunchers: true
        filterByActivity: true
        activity: activityInfo.currentActivity
        launcherList: bridge.launcherUrls
    }
    // Every window on this desktop, one row each, for hiding when windows overlap.
    TaskManager.TasksModel {
        id: windowsModel
        groupMode: TaskManager.TasksModel.GroupDisabled
        filterByVirtualDesktop: true
        virtualDesktop: desktopInfo.currentDesktop
        filterByActivity: true
        activity: activityInfo.currentActivity
        filterMinimized: true
    }

    WeatherData {
        id: weatherData
    }
    readonly property alias weather: weatherData

    function role(row, r) {
        return tasks.data(tasks.makeModelIndex(row), r);
    }
    // "applications:org.kde.dolphin.desktop" or "file:///…/org.kde.dolphin.desktop"
    // → "org.kde.dolphin.desktop"
    function fileKey(url) {
        let s = url ? url.toString() : "";
        s = s.substring(s.lastIndexOf('/') + 1);
        if (s.startsWith("applications:"))
            s = s.substring(13);
        const q = s.indexOf('?');
        if (q >= 0)
            s = s.substring(0, q);
        return s.toLowerCase();
    }
    function appKey(launcherUrl, appId) {
        return fileKey(launcherUrl) || (appId ? appId.toString().toLowerCase() : "");
    }
    function groupHasActive(row) {
        const R = TaskManager.AbstractTasksModel;
        const n = role(row, R.ChildCount) || 0;
        for (let c = 0; c < n; ++c) {
            if (tasks.data(tasks.makeModelIndex(row, c), R.IsActive))
                return true;
        }
        return false;
    }

    // ---- Slots ----------------------------------------------------------------
    // slotList: everything on the dock in order, each {key, kind, size, index (its place in
    // settings.launchers, or -1), row (tasks), item (bridge.items entry)}.
    // targets: key → {start, size} where each slot belongs at rest.
    // shown: key → {start, size} where it is drawn now, gliding towards its target.
    property var rowKeys: []
    property var slotList: []
    property var targets: ({})
    property var shown: ({})
    property real restLength: 2 * padding
    property real restTarget: 2 * padding
    property bool layoutReady: false

    ListModel {
        id: extraModel
    }

    function slotByKey(key) {
        for (const s of slotList) {
            if (s.key === key)
                return s;
        }
        return null;
    }

    function rebuildSlots() {
        const R = TaskManager.AbstractTasksModel;
        const n = tasks.count;
        let keys = [];
        let info = [];
        let used = {};
        for (let r = 0; r < n; ++r) {
            const launcher = role(r, R.LauncherUrlWithoutIcon);
            const k = appKey(launcher, role(r, R.AppId));
            let uk = k || ("row" + r);
            if (used[uk] !== undefined) {
                used[uk]++;
                uk = uk + "#" + used[uk];
            } else {
                used[uk] = 1;
            }
            keys.push(uk);
            info.push({ appKey: k, file: fileKey(launcher) });
        }

        let list = [];
        let claimed = {};
        let runningPlaced = false;
        const lastIsSeparator = () => list.length > 0 && list[list.length - 1].kind === "separator";
        function add(s) {
            if (s.kind === "separator" && (list.length === 0 || lastIsSeparator()))
                return;
            if (dragActive && s.key === dragKey)
                return;   // the dragged item leaves a gap instead
            list.push(s);
        }
        function placeRunning() {
            runningPlaced = true;
            let first = true;
            for (let r = 0; r < n; ++r) {
                if (claimed[r])
                    continue;
                claimed[r] = true;
                if (first && autoSeparator && list.length > 0)
                    add({ key: "sep:auto", kind: "separator", index: -1, size: separatorSlot });
                first = false;
                add({ key: keys[r], kind: "task", row: r, index: -1, size: baseSize, appKey: info[r].appKey, pinned: false });
            }
        }
        for (const it of bridge.items) {
            if (it.type === "app") {
                let row = -1;
                for (let r = 0; r < n; ++r) {
                    if (!claimed[r] && info[r].file === it.key) {
                        row = r;
                        break;
                    }
                }
                if (row < 0)
                    continue;   // Plasma hasn't added its launcher yet
                claimed[row] = true;
                add({ key: keys[row], kind: "task", row: row, index: it.index, size: baseSize, appKey: info[row].appKey, item: it, pinned: true });
            } else if (it.type === "separator") {
                add({ key: it.key, kind: "separator", index: it.index, size: separatorSlot, item: it });
            } else if (it.type === "running") {
                placeRunning();
            } else if (it.type !== "missing") {
                add({ key: it.key, kind: it.type, index: it.index, size: baseSize, item: it });
            }
        }
        if (!runningPlaced)
            placeRunning();
        while (lastIsSeparator())
            list.pop();

        // A gap where a dragged icon (or a dropped app) would land.
        if (gapIndex >= 0) {
            const at = Math.max(0, Math.min(list.length, gapIndex));
            list.splice(at, 0, { key: "@gap", kind: "gap", index: -1, size: gapSize });
        }

        let pos = padding;
        let t = {};
        for (const s of list) {
            t[s.key] = { start: pos, size: s.size };
            pos += s.size + spacing;
        }
        rowKeys = keys;
        slotList = list;
        targets = t;
        restTarget = list.length > 0 ? pos - spacing + padding : 2 * padding;
        syncExtras(list);
        if (!layoutReady || rearrangeMs <= 0) {
            snapLayout();
            layoutReady = true;
        } else {
            layoutAnim.running = true;
        }

        if (Qt.application.arguments.indexOf("--debug-keys") >= 0) {
            for (const s of list)
                console.log("quay slot", s.key, s.kind, "index", s.index, "row", s.row === undefined ? "-" : s.row);
        }
        updateBounces(keys);
        Qt.callLater(publishGeometry);
        Qt.callLater(updateInput);
        Qt.callLater(computeOverlap);
    }

    // Non-app slots live in a ListModel keyed by slot, so their delegates (and the weather's
    // animation) survive rebuilds.
    function syncExtras(list) {
        let want = {};
        for (const s of list) {
            if (s.kind !== "task" && s.kind !== "gap")
                want[s.key] = s;
        }
        for (let i = extraModel.count - 1; i >= 0; --i) {
            if (!want[extraModel.get(i).key])
                extraModel.remove(i);
        }
        for (const key in want) {
            const s = want[key];
            const it = s.item || {};
            const row = {
                key: s.key,
                kind: s.kind,
                itemId: it.id || "",
                name: it.name || (s.kind === "separator" ? "Separator" : ""),
                icon: it.icon || "",
                url: it.url || "",
                configIndex: s.index
            };
            let found = -1;
            for (let i = 0; i < extraModel.count; ++i) {
                if (extraModel.get(i).key === key) {
                    found = i;
                    break;
                }
            }
            if (found < 0) {
                extraModel.append(row);
            } else {
                const cur = extraModel.get(found);
                if (cur.kind !== row.kind || cur.itemId !== row.itemId || cur.name !== row.name
                        || cur.icon !== row.icon || cur.url !== row.url || cur.configIndex !== row.configIndex)
                    extraModel.set(found, row);
            }
        }
    }

    function snapLayout() {
        let next = {};
        for (const k in targets)
            next[k] = { start: targets[k].start, size: targets[k].size };
        shown = next;
        restLength = restTarget;
        layoutAnim.running = false;
    }

    // Each frame, every slot moves a share of the way to where it belongs (an exponential
    // glide that finishes in about RearrangeMs). New slots grow out of their middle.
    function stepLayout(dt) {
        const tau = Math.max(1, rearrangeMs) / 4.0;
        const f = 1 - Math.exp(-dt * 1000 / tau);
        let next = {};
        let moving = false;
        for (const k in targets) {
            const t = targets[k];
            const s = shown[k] || { start: t.start + t.size / 2, size: 0 };
            let start = s.start + (t.start - s.start) * f;
            let size = s.size + (t.size - s.size) * f;
            if (Math.abs(start - t.start) < 0.05 && Math.abs(size - t.size) < 0.05) {
                start = t.start;
                size = t.size;
            } else {
                moving = true;
            }
            next[k] = { start: start, size: size };
        }
        shown = next;
        let len = restLength + (restTarget - restLength) * f;
        if (Math.abs(len - restTarget) < 0.05)
            len = restTarget;
        else
            moving = true;
        restLength = len;
        if (!moving)
            layoutAnim.running = false;
    }

    FrameAnimation {
        id: layoutAnim
        onTriggered: root.stepLayout(frameTime)
    }

    Connections {
        target: tasks
        function onCountChanged() { Qt.callLater(root.rebuildSlots); }
        function onRowsMoved() { Qt.callLater(root.rebuildSlots); }
        function onModelReset() { Qt.callLater(root.rebuildSlots); }
        function onLayoutChanged() { Qt.callLater(root.rebuildSlots); }
        function onDataChanged() { Qt.callLater(root.rebuildSlots); }
    }
    Connections {
        target: bridge
        function onShowingDesktopChanged() { Qt.callLater(root.computeOverlap); }
    }
    Connections {
        target: windowsModel
        function onDataChanged() { Qt.callLater(root.computeOverlap); }
        function onCountChanged() { Qt.callLater(root.computeOverlap); }
        function onModelReset() { Qt.callLater(root.computeOverlap); }
        function onLayoutChanged() { Qt.callLater(root.computeOverlap); }
    }

    // ---- Launch bounce ----
    // Kept per app, not per icon, and computed from a frame clock, so a bounce carries on
    // smoothly while Plasma swaps the launcher for a "starting" entry and then for the
    // real window. A bounce always finishes its hop before it stops.
    property var bounces: ({})      // key -> {start, stopAt, attention, minEnd, timeout}
    property var attentionSeen: ({}) // app keys whose current attention request has bounced
    property int bounceGen: 0       // bumped whenever `bounces` changes
    property real clock: 0
    readonly property real hopMs: bounceUpMs + bounceDownMs
    readonly property bool anyBouncing: bounceGen >= 0 && Object.keys(bounces).length > 0

    FrameAnimation {
        running: root.anyBouncing
        onTriggered: root.tickBounces()
    }

    function startBounce(key, attention) {
        if (!key || bounces[key] || bounceHeight <= 0)
            return;
        const now = Date.now();
        bounces[key] = {
            start: now,
            stopAt: 0,
            attention: attention === true,
            minEnd: now + (attention ? 3 : Math.max(1, launchBounces)) * hopMs,
            timeout: attention ? now + 3 * hopMs : now + launchTimeoutMs
        };
        clock = now;
        bounceGen++;
    }

    // Attention bounces only stop when attention ends (`force`), not when a window exists.
    function stopBounce(key, force) {
        const b = bounces[key];
        if (!b || b.stopAt || (b.attention && force !== true))
            return;
        const now = Date.now();
        const nextLanding = b.start + Math.ceil((now - b.start) / hopMs) * hopMs;
        b.stopAt = Math.max(b.minEnd, nextLanding);
        bounceGen++;
    }

    // One hop, as feedback for a click on something that isn't an app.
    function hop(key) {
        if (!key || bounces[key] || bounceHeight <= 0)
            return;
        const now = Date.now();
        bounces[key] = { start: now, stopAt: now + hopMs, attention: false, minEnd: now + hopMs, timeout: now + hopMs };
        clock = now;
        bounceGen++;
    }

    function tickBounces() {
        const now = Date.now();
        clock = now;
        let changed = false;
        for (const key of Object.keys(bounces)) {
            const b = bounces[key];
            if (!b.stopAt && now >= b.timeout)
                stopBounce(key, true);
            if (b.stopAt && now >= b.stopAt) {
                delete bounces[key];
                changed = true;
            }
        }
        if (changed)
            bounceGen++;
    }

    // How far the icon is off the dock right now: an ease-out rise, then an ease-in fall.
    function bounceOffset(key) {
        if (bounceGen < 0 || !key)
            return 0;
        const b = bounces[key];
        if (!b)
            return 0;
        const t = Math.max(0, (b.stopAt ? Math.min(clock, b.stopAt) : clock) - b.start);
        const phase = t % hopMs;
        if (phase < bounceUpMs) {
            const u = 1 - phase / bounceUpMs;
            return bounceHeight * (1 - u * u);
        }
        const d = (phase - bounceUpMs) / bounceDownMs;
        return bounceHeight * (1 - d * d);
    }

    // Bounce while an app is starting (stop once one of its windows exists), and while a
    // window demands attention (stop once it doesn't).
    function updateBounces(keys) {
        const R = TaskManager.AbstractTasksModel;
        for (let r = 0; r < tasks.count; ++r) {
            const key = appKey(role(r, R.LauncherUrlWithoutIcon), role(r, R.AppId));
            const attention = role(r, R.IsDemandingAttention) === true;
            if (attention && !attentionSeen[key]) {
                attentionSeen[key] = true;
                startBounce(key, true);
            } else if (!attention && attentionSeen[key]) {
                delete attentionSeen[key];
                stopBounce(key, true);
            } else if (attention) {
                // already bounced for this request; stay quiet until it ends
            } else if (role(r, R.IsWindow) || role(r, R.IsGroupParent)) {
                stopBounce(key);
            } else if (role(r, R.IsStartup)) {
                startBounce(key);
            }
        }
    }

    // ---- Menus and commands ----------------------------------------------------
    Connections {
        target: bridge
        function onItemsChanged() { Qt.callLater(root.rebuildSlots); }
        function onDumpMenuRequested(target, path) { root.dumpMenu(target, path); }
        function onTaskMenuAction(action, row, child) {
            const idx = child >= 0 ? tasks.makeModelIndex(row, child) : tasks.makeModelIndex(row);
            if (action === "activate") {
                if (child < 0 && role(row, TaskManager.AbstractTasksModel.IsLauncher))
                    root.activate(row);   // launch, with the bounce
                else
                    tasks.requestActivate(idx);
            } else if (action === "newInstance") {
                tasks.requestNewInstance(idx);
            } else if (action === "close") {
                tasks.requestClose(idx);
            }
        }
        function onDockCommand(name, arg) { root.command(name, arg); }
    }

    function command(name, arg) {
        if (name === "reveal")
            reveal(2500);
        else if (name === "launchpad")
            launchpad.toggle();
        else if (name === "launchpad-close")
            launchpad.close();
        else if (name === "weather-refresh")
            weatherData.refresh();
        else if (name === "show-popup")
            openPopup(arg);
        else if (name === "poof-item")
            poofItem(arg);
        else if (name === "debug")
            debugCommand(arg.command, arg.arg);
    }

    // What the right-click menu needs to know about an app.
    function taskMenuInfo(s) {
        const R = TaskManager.AbstractTasksModel;
        const row = s.row;
        const idx = tasks.makeModelIndex(row);
        let windows = [];
        if (role(row, R.IsGroupParent)) {
            const n = role(row, R.ChildCount);
            for (let c = 0; c < n; ++c) {
                const child = tasks.makeModelIndex(row, c);
                windows.push({
                    title: tasks.data(child, Qt.DisplayRole) || "",
                    active: tasks.data(child, R.IsActive) === true,
                    minimized: tasks.data(child, R.IsMinimized) === true,
                    child: c
                });
            }
        } else if (role(row, R.IsWindow)) {
            windows.push({
                title: tasks.data(idx, Qt.DisplayRole) || "",
                active: role(row, R.IsActive) === true,
                minimized: role(row, R.IsMinimized) === true,
                child: -1
            });
        }
        return {
            row: row,
            index: s.index,
            name: role(row, R.AppName) || tasks.data(idx, Qt.DisplayRole) || "",
            key: s.key,
            launcherUrl: String(role(row, R.LauncherUrlWithoutIcon) || ""),
            canNewInstance: role(row, R.CanLaunchNewInstance) === true,
            windows: windows
        };
    }
    function itemMenuInfo(s) {
        const it = s.item || {};
        return {
            key: s.key,
            type: s.kind,
            id: it.id || "",
            index: s.index,
            name: s.kind === "separator" ? "Separator" : s.kind === "space" ? "Blank Space" : (it.name || ""),
            icon: it.icon || "",
            url: it.url || ""
        };
    }
    function dumpMenu(target, path) {
        if (target === "dock") {
            bridge.dumpMenu("dock", {}, path);
            return;
        }
        if (target.startsWith("app:")) {
            const id = target.substring(4).toLowerCase() + ".desktop";
            for (const s of slotList) {
                if (s.kind === "task" && (s.appKey === id || s.key === id)) {
                    bridge.dumpMenu("task", taskMenuInfo(s), path);
                    return;
                }
            }
        } else if (target.startsWith("item:")) {
            const s = slotByKey(target.substring(5));
            if (s) {
                bridge.dumpMenu("item", itemMenuInfo(s), path);
                return;
            }
        }
        console.log("quay: nothing on the dock matches", target);
    }

    // ---- Zoom ------------------------------------------------------------------
    property real zoom: 0          // 0 = at rest, 1 = fully magnified (animated)
    property real pointer: 0       // pointer position along the dock, rest coordinates
    property bool hovering: false
    readonly property real k: kMax * zoom

    // Extra length that the zoom adds between the pointer and offset u from it.
    function falloffIntegral(u) {
        const a = Math.min(Math.abs(u), reachPx);
        const v = a / 2 + reachPx / (2 * Math.PI) * Math.sin(Math.PI * a / reachPx);
        return u < 0 ? -v : v;
    }
    // Where a rest position ends up when magnified.
    function mapPos(x) {
        return x + k * falloffIntegral(x - pointer);
    }

    readonly property string hoveredKey: hovering || dragActive || extDragActive ? keyAt(pointer) : ""
    function keyAt(p) {
        for (const s of slotList) {
            const sh = shown[s.key];
            if (!sh || s.kind === "gap")
                continue;
            if (p >= sh.start - spacing / 2 && p < sh.start + sh.size + spacing / 2)
                return s.key;
        }
        return "";
    }

    function cellForKey(key) {
        const s = slotByKey(key);
        if (!s)
            return null;
        if (s.kind === "task")
            return taskRepeater.itemAt(s.row);
        for (let i = 0; i < extraRepeater.count; ++i) {
            const c = extraRepeater.itemAt(i);
            if (c && c.key === key)
                return c;
        }
        return null;
    }

    function track(mx, my) {
        if (autoHidden) {
            edgeReveal(true);   // hidden: only the reveal strip is live
            return;
        }
        const along = vertical ? my : mx;
        const fromEdge = edge === "right" ? width - mx : edge === "left" ? mx : height - my;
        const a = s0 + mapPos(0);
        const b = s0 + mapPos(restLength);
        const band = hovering ? zoomBand : restBand;
        const inside = along >= a && along <= b && fromEdge >= -2 && fromEdge <= band;
        if (inside) {
            const p = along - s0;
            aimPoint = Qt.point((edge === "right" ? screenWidth - width : 0) + mx, screenHeight - height + my);
            if (hovering && popupKey !== "" && !dragActive && keyAt(p) !== popupKey && aimsAtPopup()) {
                // Heading for the open popup: the dock holds still (see aimsAtPopup).
                if (!aimTimer.running || fromEdge > aimFromEdge + 1)
                    aimTimer.restart();
                aimFromEdge = fromEdge;
                aimPending = p;
                return;
            }
            aimTimer.stop();
            aimFromEdge = fromEdge;
            pointer = p;
            if (popupKey !== "" && hoveredKey === popupKey)
                aimApex = aimPoint;
            if (!hovering)
                enter();
        } else if (hovering) {
            leave();
        }
    }

    function enter() {
        hovering = true;
        leaveGrace.stop();
        linger.stop();
        zoomAnim.stop();
        zoomAnim.to = 1;
        zoomAnim.duration = zoomInMs;
        zoomAnim.easing.type = zoomInEasing;
        zoomAnim.start();
        fadeAnim.stop();
        fadeAnim.to = 1;
        fadeAnim.duration = fadeInMs;
        fadeAnim.start();
        updateInput();
    }

    // Leaving towards an open popup shouldn't close it, so wait a moment first.
    function leave() {
        if (!hovering)
            return;
        if (popupKey !== "") {
            leaveGrace.restart();
            return;
        }
        settle();
    }

    function settle() {
        if (!hovering)
            return;
        hovering = false;
        popupTimer.stop();
        zoomAnim.stop();
        zoomAnim.to = 0;
        zoomAnim.duration = zoomOutMs;
        zoomAnim.easing.type = zoomOutEasing;
        zoomAnim.start();
        linger.restart();
    }

    Timer {
        id: leaveGrace
        interval: 300
        onTriggered: {
            if (!root.popupHovered && !mouse.containsMouse) {
                root.closePopups();
                root.settle();
            }
        }
    }

    // Input only over the dock: the resting strip, the magnified band while zoomed, a thin
    // strip at the screen edge while hidden, everything while dragging.
    function updateInput() {
        if (dragActive) {
            bridge.setInputRect(0, 0, width, height);
            return;
        }
        if (autoHidden && settings.hideStyle === "ghost") {
            // The ghost stays where it is, and hovering it brings it back.
            if (vertical)
                bridge.setInputRect(edge === "right" ? width - restBand : 0, s0, restBand, restLength);
            else
                bridge.setInputRect(s0, height - restBand, restLength, restBand);
            return;
        }
        if (autoHidden) {
            const t = Math.max(1, settings.edgeTriggerPx);
            const full = settings.revealZone === "edge";
            const a = full ? 0 : Math.max(0, s0 - baseSize);
            const len = full ? alongLength : Math.min(alongLength - a, restLength + 2 * baseSize);
            if (vertical)
                bridge.setInputRect(edge === "right" ? width - t : 0, a, t, len);
            else
                bridge.setInputRect(a, height - t, len, t);
            return;
        }
        const zoomed = hovering || zoom > 0 || extDragActive;
        const band = zoomed ? zoomBand + bounceHeight : restBand;
        const a = zoomed ? s0 + mapPos(0) - baseSize : s0;
        const b = zoomed ? s0 + mapPos(restLength) + baseSize : s0 + restLength;
        if (vertical)
            bridge.setInputRect(edge === "right" ? width - band : 0, a, band, b - a);
        else
            bridge.setInputRect(a, height - band, b - a, band);
    }
    onRestLengthChanged: Qt.callLater(updateInput)

    // Tells KWin where each app sits at rest, so minimizing (Magic Lamp) lands on it.
    function publishGeometry() {
        if (bridge.devBuild && Qt.application.arguments.indexOf("--publish-geometry") < 0)
            return;   // the real dock does this; two docks would fight over it
        for (const s of slotList) {
            if (s.kind !== "task")
                continue;
            const cell = taskRepeater.itemAt(s.row);
            const t = targets[s.key];
            if (!cell || !t)
                continue;
            const p = toScreen(0, 0);
            const along = s0 + t.start;
            const cross = crossPos(edgeGap + floor, baseSize);
            const rect = vertical ? Qt.rect(cross, along, baseSize, baseSize) : Qt.rect(along, cross, baseSize, baseSize);
            tasks.requestPublishDelegateGeometry(tasks.makeModelIndex(s.row), rect, cell);
        }
    }

    // ---- Clicks -----------------------------------------------------------------
    // Launch a pinned app, focus a window, minimize the focused one, or cycle through an
    // app's windows.
    function activate(row) {
        const R = TaskManager.AbstractTasksModel;
        const idx = tasks.makeModelIndex(row);
        if (role(row, R.IsLauncher)) {
            tasks.requestActivate(idx);
            startBounce(appKey(role(row, R.LauncherUrlWithoutIcon), role(row, R.AppId)));
            return;
        }
        if (role(row, R.IsGroupParent)) {
            const n = role(row, R.ChildCount);
            let active = -1;
            let recent = 0;
            let recentTime = -1;
            for (let c = 0; c < n; ++c) {
                const child = tasks.makeModelIndex(row, c);
                if (tasks.data(child, R.IsActive))
                    active = c;
                const t = tasks.data(child, R.LastActivated);
                const ms = t ? new Date(t).getTime() : 0;
                if (ms > recentTime) {
                    recentTime = ms;
                    recent = c;
                }
            }
            tasks.requestActivate(tasks.makeModelIndex(row, active < 0 ? recent : (active + 1) % n));
            return;
        }
        if (role(row, R.IsActive))
            tasks.requestToggleMinimized(idx);
        else
            tasks.requestActivate(idx);
    }

    function click(key, button) {
        const s = slotByKey(key);
        if (!s)
            return;
        if (s.kind === "task") {
            if (button === Qt.MiddleButton) {
                tasks.requestNewInstance(tasks.makeModelIndex(s.row));
                startBounce(s.appKey);
            } else {
                activate(s.row);
            }
            return;
        }
        const it = s.item || {};
        if (s.kind === "widget" && (it.id === "weather" || (it.id === "calendar" && settings.calendarApp === ""))) {
            if (popupKey === key)
                closePopups();
            else
                openPopup(key);
            return;
        }
        if (s.kind === "drawer" || (s.kind === "folder" && settings.folderOpensAs === "stack")) {
            if (popupKey === key)
                closePopups();
            else
                openPopup(key);
            return;
        }
        if (s.kind === "widget" || s.kind === "system" || s.kind === "folder") {
            bridge.activateItem(it);
            hop(key);
        }
    }

    // Where "Add to Dock" puts things when you right-click empty dock space.
    function insertIndexAt(p) {
        return configIndexForInsert(computeInsert(p));
    }

    // ---- Dragging icons around ---------------------------------------------------
    property string pressedKey: ""   // darkened while the button is down
    property string pressKey: ""
    property real pressX: 0
    property real pressY: 0
    property bool dragActive: false
    property string dragKey: ""
    property var dragSlot: null
    property bool dragOutside: false
    property int gapIndex: -1        // where a gap opens in slotList, or -1
    property real gapSize: 0

    // The index in the dock's visual order (gap excluded) a pointer position falls before.
    function computeInsert(p) {
        let pos = padding;
        let i = 0;
        for (const s of slotList) {
            if (s.key === "@gap")
                continue;
            if (p < pos + s.size / 2)
                return i;
            pos += s.size + spacing;
            i++;
        }
        return i;
    }

    // Visual position → place in settings.launchers.
    function configIndexForInsert(ins) {
        const visual = slotList.filter(s => s.key !== "@gap");
        for (let i = Math.min(ins, visual.length) - 1; i >= 0; --i) {
            const s = visual[i];
            if (s.index >= 0)
                return s.index + 1;
            if (s.kind === "task" || s.key === "sep:auto") {
                // Among the open apps: land where the pinned apps end.
                const running = bridge.items.find(it => it.type === "running");
                return running ? running.index : settings.launchers.length;
            }
        }
        return 0;
    }

    function beginDrag() {
        const s = slotByKey(pressKey);
        if (!s || locked || s.kind === "gap" || s.key === "sep:auto")
            return false;
        const cell = cellForKey(s.key);
        dragSlot = s;
        dragKey = s.key;
        dragOutside = false;
        gapSize = s.size;
        gapIndex = slotList.indexOf(s);
        dragActive = true;
        popupTimer.stop();
        closePopups();
        const drawn = cell && cell.customIcon === "" && (s.kind === "system" || (s.kind === "widget" && s.item.id === "trash"));
        fx.ghostKind = s.kind === "widget" && (s.item.id === "calendar" || s.item.id === "weather") ? s.item.id
                     : drawn ? (s.kind === "system" ? "system" : "trash")
                     : s.kind === "separator" ? "separator" : "image";
        fx.ghostSystem = s.kind === "system" ? s.item.id : "";
        fx.ghostSource = s.kind === "task" ? (cell ? cell.iconSource : "") : (cell ? cell.iconSource : "");
        fx.ghostSize = cell ? Math.max(cell.width, cell.height) : baseSize;
        fx.ghostRemove = false;
        fx.ghostShown = true;
        Qt.callLater(function () { fx.ghostSize = Math.round(maxSize); });   // held at its magnified size
        rebuildSlots();
        return true;
    }

    function updateDrag(mx, my) {
        const along = vertical ? my : mx;
        const fromEdge = edge === "right" ? width - mx : edge === "left" ? mx : height - my;
        const a = s0 + mapPos(0);
        const b = s0 + mapPos(restLength);
        const outside = fromEdge > zoomBand + 40 || fromEdge < -30 || along < a - 2 * baseSize || along > b + 2 * baseSize;
        const removable = dragSlot.kind !== "task" || dragSlot.pinned;
        fx.ghostRemove = outside && removable;
        // On the dock, the icon slides along its row; pulled well away, it comes loose
        // (to be dropped off the dock).
        const row = crossPos(edgeGap + floor, maxSize) + maxSize / 2;
        const p = outside ? toScreen(mx, my) : toScreen(vertical ? row : mx, vertical ? my : row);
        fx.ghostX = p.x;
        fx.ghostY = p.y;
        if (outside) {
            if (gapIndex >= 0) {
                gapIndex = -1;
                Qt.callLater(rebuildSlots);
            }
            if (hovering) {
                hovering = false;
                zoomAnim.stop();
                zoomAnim.to = 0;
                zoomAnim.duration = zoomOutMs;
                zoomAnim.start();
            }
        } else {
            pointer = along - s0;
            if (!hovering)
                enter();
            // Over the middle of a drawer: drop the app into it (no gap).
            const over = drawerUnder(pointer);
            const appLike = dragSlot.kind === "task" && dragAppId(dragSlot) !== "";
            extTargetKey = over && appLike ? over.key : "";
            if (extTargetKey === "") {
                const ins = computeInsert(pointer);
                if (ins !== gapIndex) {
                    gapIndex = ins;
                    Qt.callLater(rebuildSlots);
                }
            }
        }
        dragOutside = outside;
    }

    // The drawer whose middle (inner 70%) is under this rest position, if any.
    function drawerUnder(p) {
        for (const s of slotList) {
            if (s.kind !== "drawer")
                continue;
            const sh = shown[s.key];
            if (sh && p >= sh.start + sh.size * 0.15 && p <= sh.start + sh.size * 0.85)
                return s;
        }
        return null;
    }
    function dragAppId(s) {
        return bridge.desktopIdForUrl(String(role(s.row, TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon) || ""));
    }

    function endDrag(mx, my) {
        const s = dragSlot;
        const p = toScreen(mx, my);
        fx.ghostShown = false;
        let landing = null;
        const into = !dragOutside && extTargetKey !== "" ? slotByKey(extTargetKey) : null;
        extTargetKey = "";
        if (into) {
            // Into a drawer: it moves off the dock if it was pinned.
            bridge.addToDrawer(into.item.id, dragAppId(s));
            if (s.index >= 0)
                bridge.removeItem(s.index);
            hop(into.key);
        } else if (dragOutside) {
            if (s.kind !== "task" || s.pinned) {
                fx.poofAt(p.x, p.y, Math.max(56, baseSize * 1.7));
                if (s.index >= 0)
                    bridge.removeItem(s.index);
            }
        } else {
            const target = configIndexForInsert(gapIndex);
            if (s.index >= 0) {
                if (target !== s.index && target !== s.index + 1)
                    bridge.moveItem(s.index, target);
            } else if (s.kind === "task") {
                const id = bridge.desktopIdForUrl(String(role(s.row, TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon) || ""));
                if (id !== "")
                    bridge.insertItem(target, id);
            }
            // It slides in from under the pointer.
            const along = vertical ? my : mx;
            landing = { start: along - s0 - s.size / 2, size: s.size };
        }
        dragActive = false;
        dragKey = "";
        dragSlot = null;
        dragOutside = false;
        gapIndex = -1;
        rebuildSlots();
        if (landing && rearrangeMs > 0) {
            let next = Object.assign({}, shown);
            next[s.key] = landing;
            shown = next;
            layoutAnim.running = true;
        }
        updateInput();
    }

    function cancelDrag() {
        if (!dragActive)
            return;
        fx.ghostShown = false;
        dragActive = false;
        dragKey = "";
        dragSlot = null;
        gapIndex = -1;
        rebuildSlots();
    }

    // Remove an item with a puff of smoke (from a menu's "Remove from Dock").
    function poofItem(index) {
        for (const s of slotList) {
            if (s.index !== index)
                continue;
            const cell = cellForKey(s.key);
            if (cell) {
                const c = cell.mapToItem(root, cell.width / 2, cell.height / 2);
                const p = toScreen(c.x, c.y);
                fx.poofAt(p.x, p.y, Math.max(56, cell.width * 1.6));
            }
            break;
        }
        bridge.removeItem(index);
    }

    // ---- Dropping files and apps onto the dock -----------------------------------
    property bool extDragActive: false
    property var extUrls: []
    property string extTargetKey: ""

    function isAppUrl(u) {
        const s = u.toString();
        return s.endsWith(".desktop") || s.startsWith("applications:");
    }
    function extMove(x, y) {
        track(x, y);
        const pinning = extUrls.some(isAppUrl);
        const drawer = pinning ? drawerUnder(pointer) : null;
        if (drawer) {
            extTargetKey = drawer.key;
            if (gapIndex >= 0) {
                gapIndex = -1;
                Qt.callLater(rebuildSlots);
            }
            return;
        }
        if (pinning) {
            extTargetKey = "";
            const ins = computeInsert(pointer);
            if (ins !== gapIndex) {
                gapIndex = ins;
                gapSize = baseSize;
                Qt.callLater(rebuildSlots);
            }
            return;
        }
        const s = slotByKey(hoveredKey);
        const takes = s && (s.kind === "task" || s.kind === "folder" || (s.kind === "widget" && s.item.id === "trash"));
        extTargetKey = takes ? s.key : "";
    }
    function extDrop(drop) {
        const urls = drop.urls;
        const target = slotByKey(extTargetKey);
        if (target && target.kind === "drawer") {
            for (const u of urls) {
                if (isAppUrl(u))
                    bridge.addToDrawer(target.item.id, bridge.desktopIdForUrl(u.toString()));
            }
            hop(target.key);
        } else if (urls.some(isAppUrl) && gapIndex >= 0) {
            let at = configIndexForInsert(gapIndex);
            for (const u of urls) {
                if (isAppUrl(u))
                    bridge.insertItem(at++, bridge.desktopIdForUrl(u.toString()));
            }
        } else {
            const s = slotByKey(extTargetKey);
            if (s && s.kind === "task")
                tasks.requestOpenUrls(tasks.makeModelIndex(s.row), urls);
            else if (s && s.kind === "widget" && s.item.id === "trash")
                bridge.trashUrls(urls.map(u => u.toString()));
            else if (s && s.kind === "folder")
                bridge.openUrl(s.item.url);
        }
        drop.accept(Qt.CopyAction);
        extDone();
    }
    // An app dragged out of Launchpad (screen coordinates): near the dock it opens a gap where
    // it would land, or picks the drawer under it, just like a file dragged in from elsewhere.
    function launchpadDrag(id, sx, sy, near) {
        if (!near) {
            if (extDragActive)
                extDone();
            return;
        }
        if (!extDragActive) {
            extDragActive = true;
            extUrls = ["applications:" + id + ".desktop"];
            if (autoHidden)
                slideIn();
        }
        const ox = edge === "right" ? screenWidth - width : 0;
        const oy = screenHeight - height;
        // Along the dock: the pointer. Across it: just inside, so the dock tracks it from above.
        const x = edge === "left" ? 10 : edge === "right" ? width - 10 : sx - ox;
        const y = vertical ? sy - oy : height - 10;
        extMove(x, y);
    }
    function launchpadDrop(id, near) {
        if (!near || !extDragActive) {
            extDone();
            return;
        }
        const target = slotByKey(extTargetKey);
        if (target && target.kind === "drawer") {
            bridge.addToDrawer(target.item.id, id);
            hop(target.key);
        } else if (gapIndex >= 0) {
            bridge.insertItem(configIndexForInsert(gapIndex), id);   // moves it if already there
        } else {
            bridge.setPinned(id, true);
        }
        extDone();
    }
    function extDone() {
        extDragActive = false;
        extTargetKey = "";
        extUrls = [];
        if (gapIndex >= 0 && !dragActive) {
            gapIndex = -1;
            rebuildSlots();
        }
        if (!mouse.containsMouse)
            leave();
        updateInput();
    }

    // ---- Hiding -------------------------------------------------------------------
    property real hideT: 0            // 0 = shown … 1 = tucked away (animated)
    property bool autoHidden: false   // where it's headed
    property bool revealHold: false   // shown by the edge or a command; stays until used
    property bool pointerAtEdge: false
    property bool overlapAny: false
    property bool overlapActive: false
    property var overlapNames: []   // for the debug "slots" print
    property var overlapRect: ({})

    readonly property bool holdOpen: hovering || dragActive || extDragActive || bridge.menuOpen
                                     || popupKey !== "" || revealHold || pressedKey !== ""
                                     || (settings.revealOnAttention && anyBouncing)
    readonly property bool wantHidden: hideMode === "always" || (hideMode === "dodge" && overlapAny)
                                       || (hideMode === "dodge-active" && overlapActive)
    readonly property bool shouldHide: wantHidden && !holdOpen

    onShouldHideChanged: {
        if (shouldHide) {
            hideTimer.restart();
        } else {
            hideTimer.stop();
            if (autoHidden && (holdOpen || !wantHidden))
                slideIn();
        }
    }
    onHoveringChanged: {
        if (hovering)
            revealHold = false;   // in use now; hovering keeps it open
        Qt.callLater(updateInput);
    }

    Timer {
        id: hideTimer
        interval: settings.hideDelayMs
        onTriggered: if (root.shouldHide) root.slideOut()
    }
    Timer {
        id: showTimer
        interval: settings.showDelayMs
        onTriggered: root.reveal(1500)
    }
    Timer {
        id: revealTimeout
        onTriggered: root.revealHold = false
    }

    function edgeReveal(atEdge) {
        if (atEdge === pointerAtEdge)
            return;
        pointerAtEdge = atEdge;
        if (atEdge && autoHidden) {
            if (settings.showDelayMs <= 0)
                reveal(1500);
            else
                showTimer.restart();
        } else {
            showTimer.stop();
        }
    }
    function reveal(holdMs) {
        revealHold = true;
        revealTimeout.interval = holdMs;
        revealTimeout.restart();
        slideIn();
    }
    function slideIn() {
        showTimer.stop();
        if (!autoHidden && hideT === 0)
            return;
        autoHidden = false;
        pointerAtEdge = false;
        hideAnim.stop();
        hideAnim.to = 0;
        hideAnim.duration = Math.max(0, settings.slideInMs) * hideT;
        hideAnim.easing.type = easingType(settings.slideInCurve);
        hideAnim.start();
        updateInput();
    }
    function slideOut() {
        if (autoHidden)
            return;
        autoHidden = true;
        pointerAtEdge = false;
        closePopups();
        hideAnim.stop();
        hideAnim.to = 1;
        hideAnim.duration = Math.max(0, settings.slideOutMs) * (1 - hideT);
        hideAnim.easing.type = easingType(settings.slideOutCurve);
        hideAnim.start();
        updateInput();
    }
    NumberAnimation {
        id: hideAnim
        target: root
        property: "hideT"
    }

    // Which windows overlap the resting dock (for the two "dodge" modes).
    function computeOverlap() {
        if (hideMode !== "dodge" && hideMode !== "dodge-active") {
            overlapAny = false;
            overlapActive = false;
            return;
        }
        const R = TaskManager.AbstractTasksModel;
        // Window geometry is in desktop coordinates, so add where this screen sits on the desktop.
        const local = toScreen(0, 0);
        const o = { x: local.x + Screen.virtualX, y: local.y + Screen.virtualY };
        const rect = vertical ? { x: o.x + crossPos(0, restBand), y: o.y + s0, w: restBand, h: restLength }
                              : { x: o.x + s0, y: o.y + crossPos(0, restBand), w: restLength, h: restBand };
        let any = false;
        let active = false;
        let hits = [];
        overlapRect = rect;
        // Show Desktop tucks every window away, but they still count as open.
        for (let r = 0; r < (bridge.showingDesktop ? 0 : windowsModel.count); ++r) {
            const idx = windowsModel.makeModelIndex(r);
            if (windowsModel.data(idx, R.IsMinimized) === true || windowsModel.data(idx, R.IsHidden) === true)
                continue;
            const g = windowsModel.data(idx, R.Geometry);
            if (!g)
                continue;
            // Full screen only matters on this screen (a film on the other monitor shouldn't hide the dock).
            const onThisScreen = g.x < Screen.virtualX + screenWidth && g.x + g.width > Screen.virtualX
                                 && g.y < Screen.virtualY + screenHeight && g.y + g.height > Screen.virtualY;
            const full = windowsModel.data(idx, R.IsFullScreen) === true && onThisScreen;
            const hit = full || (g.x < rect.x + rect.w && g.x + g.width > rect.x
                                 && g.y < rect.y + rect.h && g.y + g.height > rect.y);
            if (hit) {
                hits.push((windowsModel.data(idx, Qt.DisplayRole) || "?") + " @" + g.x + "," + g.y + " " + g.width + "x" + g.height
                          + (full ? " fullscreen" : ""));
                any = true;
                if (windowsModel.data(idx, R.IsActive) === true)
                    active = true;
            }
        }
        overlapAny = any;
        overlapActive = active;
        overlapNames = hits;
    }

    // ---- Popups ---------------------------------------------------------------------
    property string popupKey: ""
    property string popupCandidate: ""
    readonly property bool popupHovered: calendarPopup.hovered || weatherPopup.hovered || previewPopup.hovered || drawerPopup.hovered
    property var previewWindows: []

    function previewCapable(s) {
        if (!s || s.kind !== "task" || !settings.previewsEnabled)
            return false;
        const R = TaskManager.AbstractTasksModel;
        return role(s.row, R.IsWindow) === true || role(s.row, R.IsGroupParent) === true;
    }
    function windowsFor(row) {
        const R = TaskManager.AbstractTasksModel;
        let out = [];
        const add = (idx, child) => {
            const ids = tasks.data(idx, R.WinIdList);
            out.push({
                uuid: ids && ids.length ? String(ids[0]) : "",
                title: tasks.data(idx, Qt.DisplayRole) || "",
                row: row,
                child: child,
                active: tasks.data(idx, R.IsActive) === true,
                minimized: tasks.data(idx, R.IsMinimized) === true,
                icon: taskRepeater.itemAt(row) ? taskRepeater.itemAt(row).iconSource : ""
            });
        };
        if (role(row, R.IsGroupParent)) {
            const n = role(row, R.ChildCount);
            for (let c = 0; c < n; ++c)
                add(tasks.makeModelIndex(row, c), c);
        } else if (role(row, R.IsWindow)) {
            add(tasks.makeModelIndex(row), -1);
        }
        return out;
    }
    function activateWindow(row, child) {
        tasks.requestActivate(child >= 0 ? tasks.makeModelIndex(row, child) : tasks.makeModelIndex(row));
        closePopups();
    }
    function closeWindow(row, child) {
        tasks.requestClose(child >= 0 ? tasks.makeModelIndex(row, child) : tasks.makeModelIndex(row));
    }

    function popupCapable(s) {
        return s && s.kind === "widget" && (s.item.id === "weather" || s.item.id === "calendar");
    }
    // ---- Heading for an open popup ----
    // Going from an icon up to its popup (a drawer's stack, window previews) usually drifts
    // over a neighbouring icon on the way, which would magnify it and switch or close the
    // popup. While the pointer stays inside the triangle from where it left the icon to the
    // near edge of the popup, the dock holds still instead. Stopping short (no progress
    // outwards for a moment) lets it catch up.
    property point aimPoint: Qt.point(0, 0)   // the pointer, in screen coordinates
    property point aimApex: Qt.point(0, 0)    // where it was last on the popup's own icon
    property real aimFromEdge: 0
    property real aimPending: 0               // where the pointer is along the dock while held
    function openPopupItem() {
        return [drawerPopup, previewPopup, calendarPopup, weatherPopup].find(p => p.shown) || null;
    }
    function aimsAtPopup() {
        const p = openPopupItem();
        if (!p || p.cardRect.width <= 0)
            return false;
        const r = p.cardRect, m = 24;   // a little extra width on each side of the near edge
        let b, c;
        if (edge === "bottom") { b = Qt.point(r.x - m, r.y + r.height); c = Qt.point(r.x + r.width + m, r.y + r.height); }
        else if (edge === "left") { b = Qt.point(r.x, r.y - m); c = Qt.point(r.x, r.y + r.height + m); }
        else if (edge === "right") { b = Qt.point(r.x + r.width, r.y - m); c = Qt.point(r.x + r.width, r.y + r.height + m); }
        else return false;
        const a = aimApex, q = aimPoint;
        const cross = (o, u, v) => (u.x - o.x) * (v.y - o.y) - (u.y - o.y) * (v.x - o.x);
        const d1 = cross(a, b, q), d2 = cross(b, c, q), d3 = cross(c, a, q);
        const neg = d1 < 0 || d2 < 0 || d3 < 0, pos = d1 > 0 || d2 > 0 || d3 > 0;
        return !(neg && pos);
    }
    Timer {
        id: aimTimer
        interval: 250
        onTriggered: if (!root.popupHovered && root.hovering) root.pointer = root.aimPending
    }

    onHoveredKeyChanged: {
        if (dragActive || extDragActive)
            return;
        const s = slotByKey(hoveredKey);
        const drawer = s && s.kind === "drawer" && settings.drawerOpenOnHover;
        if (popupCapable(s) || previewCapable(s) || drawer) {
            popupTimer.interval = drawer ? settings.drawerDelayMs
                                : popupCapable(s) ? settings.popupDelayMs : settings.previewDelayMs;
            popupCandidate = hoveredKey;
            if (popupKey !== "" && popupKey !== hoveredKey)
                openPopup(hoveredKey);   // already browsing popups: switch at once
            else if (popupKey === "")
                popupTimer.restart();
        } else {
            popupTimer.stop();
            popupCandidate = "";
            if (popupKey !== "" && hoveredKey !== "")
                closePopups();           // moved on to another icon
        }
    }
    Timer {
        id: popupTimer
        interval: settings.popupDelayMs
        onTriggered: if (root.popupCandidate !== "" && root.hovering) root.openPopup(root.popupCandidate)
    }
    function openPopup(key) {
        const s = slotByKey(key);
        const cell = cellForKey(key);
        if (s && cell && (s.kind === "drawer" || s.kind === "folder")) {
            previewPopup.dismiss();
            calendarPopup.dismiss();
            weatherPopup.dismiss();
            drawerView.name = s.kind === "drawer" ? s.item.id : s.item.name;
            drawerView.folder = s.kind === "folder" ? s.item.id : "";
            drawerView.rootFolder = drawerView.folder;
            drawerView.revision++;
            drawerPopup.openFor(cell, root, key);
            popupKey = key;
            aimApex = aimPoint;
            return;
        }
        drawerPopup.dismiss();
        if (s && cell && previewCapable(s)) {
            calendarPopup.dismiss();
            weatherPopup.dismiss();
            previewWindows = windowsFor(s.row);
            previewPopup.openFor(cell, root, key);
            popupKey = key;
            aimApex = aimPoint;
            return;
        }
        previewPopup.dismiss();
        if (!popupCapable(s) || !cell)
            return;
        const which = s.item.id === "calendar" ? calendarPopup : weatherPopup;
        (which === calendarPopup ? weatherPopup : calendarPopup).dismiss();
        if (which === calendarPopup)
            calendarView.reset();
        which.openFor(cell, root, key);
        popupKey = key;
    }
    function closePopups() {
        aimTimer.stop();
        drawerPopup.dismiss();
        previewPopup.dismiss();
        calendarPopup.dismiss();
        weatherPopup.dismiss();
        popupKey = "";
    }

    DockPopup {
        id: calendarPopup
        edge: root.edge
        cardWidth: calendarView.implicitWidth + 28
        cardHeight: calendarView.implicitHeight + 28
        onHoverLeft: leaveGrace.restart()
        CalendarView {
            id: calendarView
            anchors.fill: parent
        }
    }
    DockPopup {
        id: weatherPopup
        edge: root.edge
        cardWidth: weatherView.implicitWidth + 28
        cardHeight: weatherView.implicitHeight + 28
        onHoverLeft: leaveGrace.restart()
        WeatherView {
            id: weatherView
            anchors.fill: parent
            weather: weatherData
        }
    }

    DockPopup {
        id: drawerPopup
        edge: root.edge
        // The fan stands free above the dock: no card around it.
        bare: drawerView.shape === "fan"
        cardWidth: drawerView.implicitWidth + 28
        cardHeight: drawerView.implicitHeight + 28
        onHoverLeft: leaveGrace.restart()
        DrawerView {
            id: drawerView
            anchors.fill: parent
            style: root.edge === "bottom" ? settings.drawerStyle : (settings.drawerStyle === "fan" ? "list" : settings.drawerStyle)
            open: drawerPopup.visible && !drawerPopup.closing
            onLaunched: root.closePopups()
        }
    }
    DockPopup {
        id: previewPopup
        edge: root.edge
        cardWidth: previews.implicitWidth + 28
        cardHeight: previews.implicitHeight + 28
        onHoverLeft: leaveGrace.restart()
        WindowPreviews {
            id: previews
            anchors.fill: parent
            dock: root
            // Streams run only while the popup is up.
            windows: previewPopup.visible ? root.previewWindows : []
        }
    }
    // Keep the previews in step as windows open and close.
    Connections {
        target: tasks
        function onDataChanged() {
            if (!previewPopup.visible || previewPopup.closing)
                return;
            const s = root.slotByKey(root.popupKey);
            const list = s && s.kind === "task" ? root.windowsFor(s.row) : [];
            if (list.length === 0)
                root.closePopups();
            else if (JSON.stringify(list.map(w => w.uuid + w.title)) !== JSON.stringify(root.previewWindows.map(w => w.uuid + w.title)))
                root.previewWindows = list;
        }
    }

    // Hot corners (rest the pointer in a corner; no KWin edge, so no glow).
    HotCorner { where: "top left"; action: bridge.devBuild ? "none" : settings.cornerTopLeft; dockWindow: root.Window.window }
    HotCorner { where: "top right"; action: bridge.devBuild ? "none" : settings.cornerTopRight; dockWindow: root.Window.window }
    HotCorner { where: "bottom left"; action: bridge.devBuild ? "none" : settings.cornerBottomLeft; dockWindow: root.Window.window }
    HotCorner { where: "bottom right"; action: bridge.devBuild ? "none" : settings.cornerBottomRight; dockWindow: root.Window.window }

    Launchpad {
        id: launchpad
        dockWindow: root.Window.window
        dockEdge: root.edge
        onAppDragged: (id, sx, sy, near) => root.launchpadDrag(id, sx, sy, near)
        onAppDropped: (id, near) => root.launchpadDrop(id, near)
    }

    // Notification popups (Quay runs the notification service; see main.cpp). They keep clear
    // of the bar and of the dock when those don't reserve their own space.
    NotificationPopups {
        dockWindow: root.Window.window
        insetTop: settings.barEnabled && settings.barAutoHide !== "off"
                  && (settings.barAutoHide === "dodge" || !settings.barReserveSpace) ? settings.barHeight : 0
        insetBottom: root.edge === "bottom" && !settings.reserveSpace ? root.restBand : 0
        insetLeft: root.edge === "left" && !settings.reserveSpace ? root.restBand : 0
        insetRight: root.edge === "right" && !settings.reserveSpace ? root.restBand : 0
    }

    FxOverlay {
        id: fx
        dockWindow: root.Window.window
        weather: weatherData
    }

    // ---- Test hooks: qdbus6 org.kde.Quay /Quay org.kde.Quay.Debug <command> <arg> -------
    function debugCommand(cmd, arg) {
        const at = (key) => {
            const t = targets[key];
            if (!t)
                return null;
            const along = s0 + t.start + t.size / 2;
            const cross = crossPos(edgeGap + floor, baseSize) + baseSize / 2;
            return vertical ? { x: cross, y: along } : { x: along, y: cross };
        };
        const xy = (s) => {
            const p = s.split(",");
            return { x: parseFloat(p[0]), y: parseFloat(p[1]) };
        };
        if (cmd === "hover") {
            const p = at(arg);
            if (p)
                track(p.x, p.y);
        } else if (cmd === "leave") {
            closePopups();
            settle();
        } else if (cmd === "click") {
            click(arg, Qt.LeftButton);
        } else if (cmd === "popup") {
            openPopup(arg);
        } else if (cmd === "close-popups") {
            closePopups();
        } else if (cmd === "grab-popup") {
            const parts = arg.split(":");
            bridge.grabWindow(parts[0] === "weather" ? weatherPopup : parts[0] === "drawer" ? drawerPopup : parts[0] === "preview" ? previewPopup : calendarPopup, parts.slice(1).join(":"));
        } else if (cmd === "poof") {
            const p = toScreen(s0 + restLength / 2, crossPos(edgeGap + floor, baseSize));
            fx.poofAt(p.x, p.y, 80);
        } else if (cmd === "drag-start") {
            pressKey = arg;
            beginDrag();
        } else if (cmd === "drag-move") {
            const p = xy(arg);
            updateDrag(p.x, p.y);
        } else if (cmd === "drag-end") {
            const p = xy(arg);
            endDrag(p.x, p.y);
        } else if (cmd === "hide") {
            slideOut();
        } else if (cmd === "show") {
            slideIn();
        } else if (cmd === "edge") {
            edgeReveal(arg === "1");
        } else if (cmd === "slots") {
            for (const s of slotList)
                console.log("quay slot", s.key, s.kind, "index", s.index, "at", Math.round(shown[s.key] ? shown[s.key].start : -1));
            console.log("quay state: hidden", autoHidden, "hideT", hideT.toFixed(2), "overlap", overlapAny, overlapActive,
                        "hovering", hovering, "hovered", hoveredKey, "pointer", Math.round(pointer),
                        "aim", aimTimer.running, "popup", popupKey, "s0", s0.toFixed(1), "length", restLength.toFixed(1),
                        "style", stage.style, "stage", stage.opacity.toFixed(2), "content", content.opacity.toFixed(2),
                        "ghost", settings.ghostOpacity);
            console.log("quay overlap rect", JSON.stringify(overlapRect), "windows:", JSON.stringify(overlapNames));
        }
    }

    // ---- Animations -------------------------------------------------------------
    NumberAnimation {
        id: zoomAnim
        target: root
        property: "zoom"
        onFinished: root.updateInput()
    }
    NumberAnimation {
        id: fadeAnim
        target: content
        property: "opacity"
        easing.type: Easing.InOutQuad
    }
    Timer {
        id: linger
        interval: root.lingerMs
        onTriggered: {
            fadeAnim.stop();
            fadeAnim.to = root.restOpacity;
            fadeAnim.duration = root.fadeOutMs;
            fadeAnim.start();
        }
    }

    Component.onCompleted: {
        reportMetrics();
        rebuildSlots();
        updateInput();
    }

    // ---- Drawing ------------------------------------------------------------------
    // `stage` slides out of sight when the dock hides; `content` fades at rest.
    Item {
        id: stage
        width: root.width
        height: root.height
        // How it hides: slide off the edge, fade away, both, fade down to a ghost of itself
        // (it stays put, and hovering it brings it back), or shrink into the edge.
        readonly property string style: settings.hideStyle
        readonly property bool slides: style === "slide" || style === "slide-fade"
        readonly property real shift: slides ? root.hideT * (root.restBand + root.bounceHeight + 8) : 0
        // The ghost's opacity is for the whole dock, whatever its resting opacity is.
        readonly property real ghostLevel: Math.min(1, settings.ghostOpacity / Math.max(0.05, content.opacity))
        x: root.edge === "right" ? shift : root.edge === "left" ? -shift : 0
        y: root.vertical ? 0 : shift
        opacity: style === "slide" ? 1
                 : style === "ghost" ? 1 - root.hideT * (1 - ghostLevel)
                 : 1 - root.hideT
        visible: style === "ghost" || root.hideT < 0.999
        // Fade the dock as one picture, so overlapping parts don't show through each other.
        layer.enabled: (style === "ghost" || style === "fade" || style === "slide-fade" || style === "shrink") && root.hideT > 0
        transform: Scale {
            readonly property real f: stage.style === "shrink" ? 1 - 0.6 * root.hideT : 1
            origin.x: root.vertical ? (root.edge === "right" ? root.width : 0) : root.s0 + root.restLength / 2
            origin.y: root.vertical ? root.s0 + root.restLength / 2 : root.height
            xScale: f
            yScale: f
        }

        Item {
            id: content
            anchors.fill: parent
            opacity: root.restOpacity

            // ---- background ----
            Rectangle {
                id: backdrop
                // "glass": a tint. "frosted": a lighter tint over real KWin blur of whatever is
                // behind the dock, in the same rounded shape. "shelf": see below.
                readonly property bool frosted: root.background === "frosted"
                readonly property color tint: settings.backgroundColor
                visible: root.background === "glass" || frosted || (root.background === "shelf" && root.vertical)
                readonly property real a: root.s0 + root.mapPos(0)
                readonly property real b: root.s0 + root.mapPos(root.restLength)
                x: root.vertical ? root.crossPos(0, root.restBand) : a
                y: root.vertical ? a : root.crossPos(0, root.restBand)
                width: root.vertical ? root.restBand : b - a
                height: root.vertical ? b - a : root.restBand
                radius: Math.min(settings.backgroundRadius, root.restBand / 2)
                color: frosted ? Qt.rgba(tint.r, tint.g, tint.b, tint.a * 0.6) : tint
                border.color: Qt.rgba(1, 1, 1, frosted ? 0.10 : 0.14)
                border.width: 1
            }

            // A glass shelf in perspective, like the Leopard dock: narrower at the back.
            Item {
                id: shelfLayer
                visible: root.shelf
                anchors.fill: parent
                readonly property real a: root.s0 + root.mapPos(0) - root.padding
                readonly property real b: root.s0 + root.mapPos(root.restLength) + root.padding
                readonly property real frontY: root.height - root.edgeGap * 0.45
                readonly property real backY: root.height - root.edgeGap - root.floor * 0.92
                readonly property real inset: root.floor * 0.75
                readonly property real flare: root.floor * 0.2
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeWidth: 1
                        strokeColor: Qt.rgba(1, 1, 1, 0.22)
                        fillGradient: LinearGradient {
                            x1: 0; y1: shelfLayer.backY
                            x2: 0; y2: shelfLayer.frontY
                            GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.10) }
                            GradientStop { position: 0.6; color: Qt.rgba(1, 1, 1, 0.20) }
                            GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0.34) }
                        }
                        startX: shelfLayer.a + shelfLayer.inset
                        startY: shelfLayer.backY
                        PathLine { x: shelfLayer.b - shelfLayer.inset; y: shelfLayer.backY }
                        PathLine { x: shelfLayer.b + shelfLayer.flare; y: shelfLayer.frontY }
                        PathLine { x: shelfLayer.a - shelfLayer.flare; y: shelfLayer.frontY }
                        PathLine { x: shelfLayer.a + shelfLayer.inset; y: shelfLayer.backY }
                    }
                }
                Rectangle {  // the bright front edge
                    x: shelfLayer.a - shelfLayer.flare
                    width: shelfLayer.b - shelfLayer.a + 2 * shelfLayer.flare
                    y: shelfLayer.frontY - 1
                    height: 1.5
                    color: Qt.rgba(1, 1, 1, 0.75)
                }
                Rectangle {  // and its thickness
                    x: shelfLayer.a - shelfLayer.flare
                    width: shelfLayer.b - shelfLayer.a + 2 * shelfLayer.flare
                    y: shelfLayer.frontY + 0.5
                    height: Math.max(1, root.height - shelfLayer.frontY - 0.5)
                    color: Qt.rgba(0.05, 0.05, 0.08, 0.45)
                }
            }

            // ---- reflections in the floor ----
            Item {
                id: reflection
                visible: root.reflect && root.floor > 0
                readonly property real iconBottom: root.height - root.edgeGap - root.floor
                x: 0
                y: iconBottom
                width: root.width
                height: root.floor + root.edgeGap
                ShaderEffectSource {
                    id: reflectionSource
                    visible: false
                    sourceItem: reflection.visible ? icons : null
                    sourceRect: Qt.rect(0, reflection.iconBottom - reflection.height, root.width, reflection.height)
                    width: reflection.width
                    height: reflection.height
                    live: true
                    hideSource: false
                }
                Rectangle {
                    id: reflectionFade
                    visible: false
                    width: reflection.width
                    height: reflection.height
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0) }
                        GradientStop { position: 0.55; color: Qt.rgba(1, 1, 1, 0.35) }
                        GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 1) }
                    }
                }
                GE.OpacityMask {
                    width: reflection.width
                    height: reflection.height
                    source: reflectionSource
                    maskSource: reflectionFade
                    opacity: settings.reflectionOpacity
                    transform: Scale {
                        origin.y: reflection.height / 2
                        yScale: -1
                    }
                }
            }

            // ---- the icons ----
            Item {
                id: icons
                anchors.fill: parent

                Repeater {
                    id: extraRepeater
                    model: extraModel
                    delegate: ItemCell {
                        dock: root
                    }
                }
                Repeater {
                    id: taskRepeater
                    model: tasks
                    delegate: TaskCell {
                        dock: root
                    }
                }
            }

            // ---- the name of what's under the pointer ----
            Item {
                id: tip
                readonly property Item cell: root.hoveredKey !== "" ? root.cellForKey(root.hoveredKey) : null
                readonly property string text: cell && cell.label !== undefined ? cell.label : ""
                readonly property bool shown: root.showTooltips && root.hovering && cell !== null && text !== ""
                                              && root.zoom > 0.6 && root.popupKey === "" && !root.dragActive
                readonly property bool pill: settings.labelStyle === "pill"
                opacity: shown ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: root.tooltipFadeMs } }
                width: plate.width
                height: plate.height
                x: !cell ? 0
                   : root.edge === "right" ? cell.x - width - 12
                   : root.edge === "left" ? cell.x + cell.width + 12
                   : cell.x + cell.width / 2 - width / 2
                y: !cell ? 0
                   : root.vertical ? cell.y + cell.height / 2 - height / 2
                   : cell.y - height - (pill ? 12 : 8)

                Rectangle {  // the pointer towards the icon
                    visible: tip.pill
                    width: 10
                    height: 10
                    rotation: 45
                    color: plate.color
                    x: root.edge === "bottom" ? plate.width / 2 - width / 2 : root.edge === "left" ? -width / 2 + 1 : plate.width - width / 2 - 1
                    y: root.edge === "bottom" ? plate.height - height / 2 - 1 : plate.height / 2 - height / 2
                }
                Rectangle {
                    id: plate
                    width: label.implicitWidth + (tip.pill ? 22 : 16)
                    height: label.implicitHeight + (tip.pill ? 10 : 8)
                    radius: tip.pill ? height / 2 : 6
                    color: Qt.rgba(0.09, 0.09, 0.11, 0.88)
                    border.color: tip.pill ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
                    border.width: 1
                    Text {
                        id: label
                        anchors.centerIn: parent
                        text: tip.text
                        color: "white"
                        font.pixelSize: 13
                    }
                }
            }
        }
    }

    // Real KWin blur behind the frosted background or the glass shelf, following the dock
    // as it slides.
    // Sliding, the blur follows the dock; fading or shrinking, it goes as soon as hiding starts.
    readonly property bool blurHidden: stage.slides ? hideT > 0.98 : hideT > 0.02
    function updateBlur() {
        if (blurHidden || !(background === "frosted" || background === "shelf")) {
            bridge.setBlurRect(0, 0, 0, 0, 0);
            return;
        }
        if (shelf) {
            const dy = stage.y;
            bridge.setBlurPolygon([
                Qt.point(shelfLayer.a + shelfLayer.inset, shelfLayer.backY + dy),
                Qt.point(shelfLayer.b - shelfLayer.inset, shelfLayer.backY + dy),
                Qt.point(shelfLayer.b + shelfLayer.flare, root.height + dy),
                Qt.point(shelfLayer.a - shelfLayer.flare, root.height + dy)
            ]);
            return;
        }
        bridge.setBlurRect(backdrop.x + stage.x, backdrop.y + stage.y, backdrop.width, backdrop.height, backdrop.radius);
    }
    readonly property string blurKey: [background, Math.round(backdrop.x), Math.round(backdrop.y), Math.round(backdrop.width),
                                       Math.round(backdrop.height), Math.round(stage.x), Math.round(stage.y), blurHidden,
                                       Math.round(shelfLayer.a), Math.round(shelfLayer.b), shelf].join(",")
    onBlurKeyChanged: Qt.callLater(updateBlur)

    // ---- Pointer --------------------------------------------------------------------
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        onPositionChanged: (m) => {
            if (pressed && !root.dragActive && root.pressKey !== "" && (m.buttons & Qt.LeftButton)
                    && Math.hypot(m.x - root.pressX, m.y - root.pressY) > 6) {
                root.pressedKey = "";
                root.beginDrag();
            }
            if (root.dragActive)
                root.updateDrag(m.x, m.y);
            else
                root.track(m.x, m.y);
        }
        onEntered: root.track(mouseX, mouseY)
        onExited: {
            if (root.dragActive || pressed)
                return;
            if (root.autoHidden)
                root.edgeReveal(false);
            else
                root.leave();
        }
        onPressed: (m) => {
            root.track(m.x, m.y);
            root.pressKey = root.hoveredKey;
            root.pressX = m.x;
            root.pressY = m.y;
            root.pressedKey = m.button === Qt.LeftButton ? root.hoveredKey : "";
        }
        onReleased: (m) => {
            root.pressedKey = "";
            if (root.dragActive) {
                root.endDrag(m.x, m.y);
                root.pressKey = "";
                return;
            }
            const key = root.pressKey;
            root.pressKey = "";
            root.track(m.x, m.y);
            if (key === "" || key !== root.hoveredKey) {
                if (m.button === Qt.RightButton && root.hoveredKey === "" && !root.autoHidden)
                    bridge.showDockMenu(m.x, m.y, root.insertIndexAt(root.pointer));
                return;
            }
            if (m.button === Qt.RightButton) {
                const s = root.slotByKey(key);
                if (!s || s.kind === "gap")
                    bridge.showDockMenu(m.x, m.y, root.insertIndexAt(root.pointer));
                else if (s.kind === "task")
                    bridge.showTaskMenu(m.x, m.y, root.taskMenuInfo(s));
                else
                    bridge.showItemMenu(m.x, m.y, root.itemMenuInfo(s));
                return;
            }
            root.click(key, m.button);
        }
        onCanceled: {
            root.pressedKey = "";
            root.pressKey = "";
            root.cancelDrag();
        }
    }

    DropArea {
        anchors.fill: parent
        onEntered: (drag) => {
            root.extDragActive = true;
            root.extUrls = drag.urls;
            if (root.autoHidden)
                root.slideIn();
            drag.accept(Qt.CopyAction);
            root.extMove(drag.x, drag.y);
        }
        onPositionChanged: (drag) => root.extMove(drag.x, drag.y)
        onExited: root.extDone()
        onDropped: (drop) => root.extDrop(drop)
    }
}
