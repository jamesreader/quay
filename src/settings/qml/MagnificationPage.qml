import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard

// Everything about the zoom under the pointer, in one place.
FormCard.FormCardPage {
    id: page
    title: "Magnification"

    readonly property real ratio: settings.zoomSize / Math.max(1, settings.iconSize)
    function setRatio(r) {
        settings.zoomSize = Math.max(16, Math.min(320, Math.round(settings.iconSize * r)));
    }

    FormCard.FormHeader { title: "How big" }
    FormCard.FormCard {
        FormCard.AbstractFormDelegate {
            focusPolicy: Qt.NoFocus
            background: null
            contentItem: RowLayout {
                spacing: Kirigami.Units.smallSpacing
                Controls.Label { text: "Quick pick"; Layout.fillWidth: true }
                Repeater {
                    model: [["Off", 1.0], ["Subtle", 1.5], ["Classic", 2.0], ["Big", 3.0], ["MyDockFinder", 4.4]]
                    delegate: Controls.Button {
                        required property var modelData
                        text: modelData[0]
                        checkable: true
                        checked: Math.abs(page.ratio - modelData[1]) < 0.05
                        onClicked: page.setRatio(modelData[1])
                    }
                }
            }
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Magnified size  (" + page.ratio.toFixed(2) + "× your " + settings.iconSize + " px icons)"
            description: "How big the icon under the pointer grows. Equal to the icon size turns magnification off."
            from: settings.iconSize; to: 320
            unit: " px"
            value: settings.zoomSize
            onMoved: (v) => settings.zoomSize = Math.round(v)
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Reach"
            description: "How many icons on each side of the pointer grow with it."
            from: 1; to: 8; stepSize: 0.25; decimals: 2
            unit: " icons"
            value: settings.zoomReach
            defaultValue: settings.defaultZoomReachValue
            onMoved: (v) => settings.zoomReach = v
        }
    }

    FormCard.FormHeader { title: "How fast" }
    FormCard.FormCard {
        PairRow {
            firstText: "Magnify"
            secondText: "Settle back"
            from: 0; to: 1500; stepSize: 10
            zeroText: "instant"
            firstValue: settings.zoomInMs
            secondValue: settings.zoomOutMs
            firstDefault: settings.defaultZoomInMsValue
            secondDefault: settings.defaultZoomOutMsValue
            linked: settings.linkZoom
            onFirstMoved: (v) => settings.zoomInMs = Math.round(v)
            onSecondMoved: (v) => settings.zoomOutMs = Math.round(v)
            onLinkToggled: (on) => settings.linkZoom = on
        }
        FormCard.FormDelegateSeparator {}
        CurvePair {
            firstText: "Magnify curve"
            secondText: "Settle curve"
            firstValue: settings.zoomInCurve
            secondValue: settings.zoomOutCurve
            onFirstPicked: (v) => settings.zoomInCurve = v
            onSecondPicked: (v) => settings.zoomOutCurve = v
        }
        FormCard.FormSectionText {
            text: "Changes show on the dock straight away: hover it to try them. Icon size itself is on Size & Position."
        }
    }
}
