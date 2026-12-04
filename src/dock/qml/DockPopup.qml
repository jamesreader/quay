import QtQuick
import QtQuick.Effects

// A frosted card that pops out of the dock above (or beside) an icon: the calendar and
// weather popups. Its own layer-shell surface, so it can be any size and sit anywhere.
//   openFor(cell): show it pointing at a dock icon (an Item in the dock's window)
//   dismiss():     fade it away
Window {
    id: popup

    default property alias content: body.data
    property real cardWidth: 300
    property real cardHeight: 300
    property string edge: "bottom"
    readonly property bool hovered: hover.hovered
    readonly property bool shown: visible && !closing
    property bool closing: false
    property string ownerKey: ""
    property bool bare: false   // just the content: no card, arrow, shadow or blur

    // Room around the card for its shadow and the little arrow.
    readonly property real pad: 22
    readonly property real arrow: 9
    property real arrowAt: cardWidth / 2   // along the card's edge facing the dock

    // The card's rectangle on screen (logical), for the dock's "heading for the popup" check.
    property rect cardRect: Qt.rect(0, 0, 0, 0)

    signal hoverLeft()
    signal closed()   // dismissed and gone (not the brief hide when it moves to another screen)

    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    visible: false
    width: cardWidth + 2 * pad
    height: cardHeight + 2 * pad

    Component.onCompleted: bridge.setupLayerWindow(popup, "dock", "top", false)

    // `cell` is the dock icon; `dock` is the dock's root item (its window is the dock).
    // Where it was last opened from: re-placed if its size changes while it's showing (the
    // first open can learn its content's size a moment after it's placed).
    property var placedCell: null
    property var placedDock: null
    onWidthChanged: if (visible && placedCell) place(placedCell, placedDock)
    onHeightChanged: if (visible && placedCell) place(placedCell, placedDock)

    function openFor(cell, dock, key) {
        placedCell = cell;
        placedDock = dock;
        place(cell, dock);
        ownerKey = key;
        closing = false;
        closeAnim.stop();
        if (!visible) {
            card.opacity = 0;
            card.scale = 0.94;
            visible = true;
            openAnim.restart();
        }
        Qt.callLater(updateBlur);
    }

    function place(cell, dock) {
        bridge.setLayerScreenLike(popup, dock.Window.window);   // same screen as the dock or bar
        const screenW = dock.screenWidth;
        const screenH = dock.screenHeight;
        const p = cell.mapToItem(dock, 0, 0);
        // The dock's surface runs along its edge; its far side is the screen's edge.
        const originY = screenH - dock.height;
        const originX = edge === "right" ? screenW - dock.width : 0;
        const cx = originX + p.x + cell.width / 2;
        const cy = originY + p.y + cell.height / 2;
        const gap = 6;
        let left = 0, top = 0, right = 0, bottom = 0, anchors = "", exclusive = -1;
        if (edge === "top") {
            // Hanging from the top bar: placed below every panel at the top (exclusive 0),
            // then pushed down by however much of the bar doesn't reserve space.
            const wantLeft = cx - width / 2;
            left = Math.round(Math.max(4, Math.min(screenW - width - 4, wantLeft)));
            top = Math.round(dock.popupTop + gap - pad + arrow);
            anchors = "top left";
            exclusive = 0;
            arrowAt = cx - left - pad;
        } else if (edge === "bottom") {
            const wantLeft = cx - width / 2;
            left = Math.round(Math.max(4, Math.min(screenW - width - 4, wantLeft)));
            bottom = Math.round(screenH - (originY + p.y) + gap - pad + arrow);
            anchors = "bottom left";
            arrowAt = cx - left - pad;
        } else {
            const wantTop = cy - height / 2;
            top = Math.round(Math.max(4, Math.min(screenH - height - 4, wantTop)));
            anchors = "top " + edge;
            if (edge === "left")
                left = Math.round(p.x + cell.width + gap - pad + arrow);
            else
                right = Math.round(screenW - (originX + p.x) + gap - pad + arrow);
            arrowAt = cy - top - pad;
        }
        bridge.placeLayerWindow(popup, anchors, left, top, right, bottom, exclusive);
        const wx = edge === "right" ? screenW - right - width : left;
        const wy = edge === "bottom" ? screenH - bottom - height : top;
        cardRect = Qt.rect(wx + pad, wy + pad, cardWidth, cardHeight);
        if (visible)
            Qt.callLater(updateBlur);
    }

    function dismiss() {
        if (!visible || closing)
            return;
        closing = true;
        openAnim.stop();
        closeAnim.restart();
    }

    function updateBlur() {
        if (visible && bare)
            bridge.setWindowBlur(popup, 0, 0, 0, 0, 0);
        else if (visible)
            bridge.setWindowBlur(popup, card.x, card.y, card.width, card.height, card.radius);
    }

    ParallelAnimation {
        id: openAnim
        NumberAnimation { target: card; property: "opacity"; to: 1; duration: 170; easing.type: Easing.OutCubic }
        NumberAnimation { target: card; property: "scale"; to: 1; duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
    }
    SequentialAnimation {
        id: closeAnim
        ParallelAnimation {
            NumberAnimation { target: card; property: "opacity"; to: 0; duration: 140; easing.type: Easing.InQuad }
            NumberAnimation { target: card; property: "scale"; to: 0.96; duration: 140; easing.type: Easing.InQuad }
        }
        ScriptAction {
            script: {
                popup.visible = false;
                popup.closing = false;
                popup.ownerKey = "";
                popup.closed();
            }
        }
    }

    HoverHandler {
        id: hover
        onHoveredChanged: if (!hovered) popup.hoverLeft()
    }

    // The card, its shadow and the arrow pointing at the icon.
    Item {
        id: card
        x: popup.pad
        y: popup.pad
        width: popup.cardWidth
        height: popup.cardHeight
        readonly property real radius: 16
        transformOrigin: popup.edge === "bottom" ? Item.Bottom : popup.edge === "top" ? Item.Top
                         : popup.edge === "left" ? Item.Left : Item.Right
        onXChanged: popup.updateBlur()
        onWidthChanged: popup.updateBlur()
        onHeightChanged: popup.updateBlur()

        Rectangle {
            id: plate
            visible: !popup.bare
            anchors.fill: parent
            radius: card.radius
            color: Qt.rgba(0.11, 0.11, 0.13, 0.74)
            border.color: Qt.rgba(1, 1, 1, 0.13)
            border.width: 1
            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: Qt.rgba(0, 0, 0, 0.55)
                shadowBlur: 0.9
                shadowVerticalOffset: 4
                autoPaddingEnabled: true
            }
        }
        // The arrow: the outer half of a small rotated square, on the side facing the dock.
        Item {
            visible: !popup.bare
            clip: true
            readonly property bool across: popup.edge === "bottom" || popup.edge === "top"
            x: across ? 0 : popup.edge === "left" ? -popup.arrow : card.width
            y: popup.edge === "bottom" ? card.height : popup.edge === "top" ? -popup.arrow : 0
            width: across ? card.width : popup.arrow
            height: across ? popup.arrow : card.height
            Rectangle {
                readonly property real at: Math.max(card.radius + 4, Math.min(
                    (parent.across ? card.width : card.height) - card.radius - 4, popup.arrowAt))
                width: popup.arrow * 1.45
                height: width
                rotation: 45
                color: Qt.rgba(0.11, 0.11, 0.13, 0.74)
                border.color: Qt.rgba(1, 1, 1, 0.13)
                border.width: 1
                x: parent.across ? at - width / 2 : popup.edge === "left" ? popup.arrow - width / 2 : -width / 2
                y: popup.edge === "bottom" ? -height / 2 : popup.edge === "top" ? popup.arrow - height / 2 : at - height / 2
            }
        }
        Item {
            id: body
            anchors.fill: parent
            anchors.margins: 14
        }
    }
}
