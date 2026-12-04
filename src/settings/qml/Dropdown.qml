import QtQuick
import org.kde.kirigamiaddons.formcard as FormCard
import "NoWheel.js" as NoWheel

// A FormCard dropdown that the mouse wheel scrolls past instead of changing.
FormCard.FormComboBoxDelegate {
    Component.onCompleted: NoWheel.off(this)
}
