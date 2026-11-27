import QtQuick

// A month at a glance for the calendar popup: today in a red circle, arrows to browse
// other months (clicking the title comes back to today), optional week numbers.
Item {
    id: cal

    property date today: new Date()
    property int year: today.getFullYear()
    property int month: today.getMonth()   // 0–11
    readonly property bool weekNumbers: settings.calendarWeekNumbers
    readonly property int firstDay: Qt.locale().firstDayOfWeek   // 0 = Sunday
    readonly property real cell: 34
    readonly property real weekCol: weekNumbers ? 28 : 0

    implicitWidth: weekCol + 7 * cell
    implicitHeight: header.height + 8 + names.height + 6 * cell + 10 + footer.height

    function reset() {
        today = new Date();
        year = today.getFullYear();
        month = today.getMonth();
    }
    function shift(n) {
        const m = month + n;
        year += Math.floor(m / 12);
        month = ((m % 12) + 12) % 12;
    }
    function isoWeek(d) {
        const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
        const day = t.getUTCDay() || 7;
        t.setUTCDate(t.getUTCDate() + 4 - day);
        const yearStart = new Date(Date.UTC(t.getUTCFullYear(), 0, 1));
        return Math.ceil(((t - yearStart) / 86400000 + 1) / 7);
    }
    readonly property var days: {
        const first = new Date(year, month, 1);
        const offset = (first.getDay() - firstDay + 7) % 7;
        let out = [];
        for (let i = 0; i < 42; ++i)
            out.push(new Date(year, month, 1 - offset + i));
        return out;
    }
    function sameDay(a, b) {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
    }

    component Arrow: Rectangle {
        id: arrow
        property string glyph
        signal clicked()
        width: 26
        height: 26
        radius: 13
        color: area.containsMouse ? Qt.rgba(1, 1, 1, area.pressed ? 0.22 : 0.12) : "transparent"
        Text {
            anchors.centerIn: parent
            text: arrow.glyph
            color: "white"
            font.pixelSize: 16
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            onClicked: arrow.clicked()
        }
    }

    // ---- header: month and year, arrows ----
    Item {
        id: header
        width: parent.width
        height: 30
        Text {
            id: title
            anchors.verticalCenter: parent.verticalCenter
            x: 4
            textFormat: Text.StyledText
            text: "<b>" + Qt.locale().standaloneMonthName(cal.month) + "</b> " + cal.year
            color: "white"
            font.pixelSize: 17
            MouseArea {
                anchors.fill: parent
                onClicked: cal.reset()
            }
        }
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Arrow { glyph: "‹"; onClicked: cal.shift(-1) }
            Arrow {
                glyph: "•"
                visible: cal.year !== cal.today.getFullYear() || cal.month !== cal.today.getMonth()
                onClicked: cal.reset()
            }
            Arrow { glyph: "›"; onClicked: cal.shift(1) }
        }
    }

    // ---- weekday initials ----
    Row {
        id: names
        y: header.height + 8
        x: cal.weekCol
        Repeater {
            model: 7
            delegate: Text {
                required property int index
                width: cal.cell
                horizontalAlignment: Text.AlignHCenter
                text: Qt.locale().dayName((cal.firstDay + index) % 7, Locale.NarrowFormat)
                color: Qt.rgba(1, 1, 1, 0.5)
                font.pixelSize: 11
                font.weight: Font.DemiBold
            }
        }
    }

    // ---- the days ----
    Grid {
        id: grid
        y: names.y + names.height + 4
        x: cal.weekCol
        columns: 7
        Repeater {
            model: cal.days
            delegate: Item {
                required property var modelData
                required property int index
                readonly property bool inMonth: modelData.getMonth() === cal.month
                readonly property bool isToday: cal.sameDay(modelData, cal.today)
                readonly property int weekday: modelData.getDay()
                width: cal.cell
                height: cal.cell
                Rectangle {
                    anchors.centerIn: parent
                    width: 28
                    height: 28
                    radius: 14
                    color: "#ff3b30"
                    visible: parent.isToday
                }
                Text {
                    anchors.centerIn: parent
                    text: parent.modelData.getDate()
                    color: "white"
                    opacity: parent.isToday ? 1 : !parent.inMonth ? 0.28 : (parent.weekday === 0 || parent.weekday === 6) ? 0.62 : 0.92
                    font.pixelSize: 14
                    font.weight: parent.isToday ? Font.Bold : Font.Normal
                }
            }
        }
    }

    // ---- week numbers ----
    Column {
        visible: cal.weekNumbers
        y: grid.y
        Repeater {
            model: 6
            delegate: Text {
                required property int index
                width: cal.weekCol
                height: cal.cell
                verticalAlignment: Text.AlignVCenter
                // a week is numbered by its Thursday (ISO 8601)
                text: cal.isoWeek(cal.days.slice(index * 7, index * 7 + 7).find(d => d.getDay() === 4))
                color: Qt.rgba(1, 1, 1, 0.35)
                font.pixelSize: 11
            }
        }
    }

    // ---- today in full ----
    Text {
        id: footer
        y: grid.y + 6 * cal.cell + 10
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: Qt.formatDate(cal.today, "dddd, d MMMM yyyy") + "  ·  Week " + cal.isoWeek(cal.today)
        color: Qt.rgba(1, 1, 1, 0.62)
        font.pixelSize: 12
    }
}
