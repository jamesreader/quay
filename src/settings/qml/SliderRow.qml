import QtQuick
import org.kde.kirigamiaddons.formcard as FormCard

// A FormCard row with a label, the current value and a slider (see SliderLine).
FormCard.AbstractFormDelegate {
    id: row

    property real from: 0
    property real to: 100
    property real stepSize: 1
    property real value: 0
    property string unit: ""
    property real displayScale: 1
    property int decimals: 0
    property string description: ""
    property real defaultValue: NaN
    property string zeroText: ""
    signal moved(real value)

    focusPolicy: Qt.NoFocus
    background: null

    contentItem: SliderLine {
        text: row.text
        from: row.from
        to: row.to
        stepSize: row.stepSize
        value: row.value
        unit: row.unit
        displayScale: row.displayScale
        decimals: row.decimals
        description: row.description
        defaultValue: row.defaultValue
        zeroText: row.zeroText
        onMoved: (v) => row.moved(v)
    }
}
