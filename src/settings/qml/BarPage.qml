import QtQuick
import org.kde.kirigamiaddons.formcard as FormCard
import "NoWheel.js" as NoWheel

FormCard.FormCardPage {
    title: "Top Bar"

    FormCard.FormHeader { title: "Quay's top bar" }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: "Show Quay's top bar"
            description: "Early days: the Quay menu, the focused app, weather and a clock. While Plasma's top bar is still there, Quay's sits just below it so you can compare."
            checked: settings.barEnabled
            onToggled: settings.barEnabled = checked
        }
        FormCard.FormDelegateSeparator {}
        Dropdown {
            readonly property var choices: [{ label: "Main screen (follows KDE's main display)", name: "primary" }].concat(bridge.screenList())
            text: "Screen"
            model: choices
            textRole: "label"
            valueRole: "name"
            currentIndex: Math.max(0, choices.findIndex(c => c.name === settings.barScreen))
            onActivated: settings.barScreen = currentValue
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Height"
            from: 18; to: 72
            unit: " px"
            value: settings.barHeight
            defaultValue: settings.defaultBarHeightValue
            onMoved: (v) => settings.barHeight = Math.round(v)
        }
        FormCard.FormDelegateSeparator {}
        Dropdown {
            readonly property var choices: [
                { text: "Acrylic", value: "frosted" },
                { text: "Clear", value: "fade" }
            ]
            text: "Style"
            description: settings.barStyle === "fade"
                ? "No blur: the tint fades out towards the desktop, so it clears to nothing where the bar meets it."
                : "Frosted (blurred) all over, with a hairline along the bottom."
            model: choices
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, choices.findIndex(c => c.value === settings.barStyle))
            onActivated: settings.barStyle = currentValue
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Background opacity"
            description: "It's frosted, so what's behind it shows through blurred."
            from: 0; to: 1; stepSize: 0.05
            displayScale: 100; unit: "%"
            value: settings.barOpacity
            defaultValue: settings.defaultBarOpacityValue
            onMoved: (v) => settings.barOpacity = v
        }
        FormCard.FormDelegateSeparator {}
        Dropdown {
            readonly property var choices: [
                { text: "Adapt to what's behind it", value: "auto" },
                { text: "Always light", value: "light" },
                { text: "Always dark", value: "dark" }
            ]
            text: "Text"
            description: settings.barTextColor === "auto"
                ? "Dark over a light wallpaper or window, white over a dark one, item by item. Quay looks at the strip of screen behind the bar every few seconds to tell (it never leaves Quay)."
                : settings.barTextColor === "dark" ? "Dark text and icons, for a light wallpaper." : "White text and icons."
            model: choices
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, choices.findIndex(c => c.value === settings.barTextColor))
            onActivated: settings.barTextColor = currentValue
        }
    }

    FormCard.FormHeader { title: "Hiding" }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: "Keep the desktop clear of the bar"
            description: settings.barAutoHide !== "off"
                ? "Off while the bar hides: maximized windows take the full height, and the bar slides over them when it shows."
                : "Desktop icons and maximized windows start below the bar, like macOS."
            enabled: settings.barAutoHide === "off"
            checked: settings.barReserveSpace && settings.barAutoHide === "off"
            onToggled: settings.barReserveSpace = checked
        }
        FormCard.FormDelegateSeparator {}
        Dropdown {
            text: "Hide the bar"
            model: [
                { text: "Never", value: "off" },
                { text: "Always, when you're not using it", value: "always" },
                { text: "When the focused window is maximized or full screen", value: "dodge" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, ["off", "always", "dodge"].indexOf(settings.barAutoHide))
            onActivated: settings.barAutoHide = currentValue
        }
        FormCard.FormDelegateSeparator {}
        PairRow {
            enabled: settings.barAutoHide !== "off"
            firstText: "Rest the pointer on the top edge for"
            secondText: "Wait after you leave before it hides"
            description: "Just rest the pointer at the top of the screen; no pushing."
            from: 0; to: 5000; stepSize: 50
            zeroText: "at once"
            firstValue: settings.barShowDelayMs
            secondValue: settings.barHideDelayMs
            firstDefault: settings.defaultBarShowDelayMsValue
            secondDefault: settings.defaultBarHideDelayMsValue
            onFirstMoved: (v) => settings.barShowDelayMs = Math.round(v)
            onSecondMoved: (v) => settings.barHideDelayMs = Math.round(v)
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            enabled: settings.barAutoHide !== "off"
            text: "Slide"
            from: 0; to: 1000; stepSize: 10
            unit: " ms"
            value: settings.barSlideMs
            defaultValue: settings.defaultBarSlideMsValue
            onMoved: (v) => settings.barSlideMs = Math.round(v)
        }
    }

    FormCard.FormHeader { title: "What it shows" }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: "The focused app's menus"
            description: "File, Edit, View and so on, for apps that publish them (most KDE and Qt apps, and GTK apps with the appmenu module)."
            checked: settings.barShowAppMenu
            onToggled: settings.barShowAppMenu = checked
        }
        FormCard.FormSwitchDelegate {
            enabled: settings.barShowAppMenu
            text: "Menus follow the pointer"
            description: "Show the menus of the window under the pointer, even if it isn't focused. Off: only the focused window's."
            checked: settings.barMenuFollowsPointer
            onToggled: settings.barMenuFollowsPointer = checked
        }
        FormCard.FormSpinBoxDelegate {
            Component.onCompleted: NoWheel.off(this)   // the wheel scrolls the page instead
            enabled: settings.barShowAppMenu && settings.barMenuFollowsPointer
            label: "Rest on a window this long first (ms), so passing over others on the way to the bar doesn't swap the menus"
            from: 0; to: 2000; stepSize: 50
            value: settings.barMenuFollowDelay
            onValueChanged: settings.barMenuFollowDelay = value
        }
        FormCard.FormSwitchDelegate {
            enabled: settings.barShowAppMenu
            text: "Switch menus by moving along the bar"
            description: "With one menu open, point at another title to open it, like a Mac."
            checked: settings.barMenuHoverSwitch
            onToggled: settings.barMenuHoverSwitch = checked
        }
        FormCard.FormSwitchDelegate {
            text: "Control centre"
            description: "Wi-Fi, Bluetooth, Do Not Disturb, display brightness, sound and what's playing."
            checked: settings.barShowControlCenter
            onToggled: settings.barShowControlCenter = checked
        }
        FormCard.FormSwitchDelegate {
            text: "Network status"
            description: "Wired, Wi-Fi strength or not connected; an amber dot while connected but not online. Click for the control centre."
            checked: settings.barShowNetwork
            onToggled: settings.barShowNetwork = checked
        }
        FormCard.FormSwitchDelegate {
            text: "Tray icons"
            description: "Apps' own tray icons: click, right-click for their menu, scroll."
            checked: settings.barShowTray
            onToggled: settings.barShowTray = checked
        }
        SliderRow {
            enabled: settings.barShowTray
            text: "Tray icon size"
            description: "0 sizes them to the bar."
            from: 0; to: 48
            unit: " px"
            zeroText: "automatic"
            value: settings.barTrayIconSize
            defaultValue: settings.defaultBarTrayIconSizeValue
            onMoved: (v) => settings.barTrayIconSize = Math.round(v)
        }
        SliderRow {
            enabled: settings.barShowTray
            text: "Space between tray icons"
            from: 0; to: 24
            unit: " px"
            value: settings.barTraySpacing
            defaultValue: settings.defaultBarTraySpacingValue
            onMoved: (v) => settings.barTraySpacing = Math.round(v)
        }
        FormCard.FormSwitchDelegate {
            text: "Weather"
            checked: settings.barShowWeather
            onToggled: settings.barShowWeather = checked
        }
        FormCard.FormSwitchDelegate {
            text: "Date"
            checked: settings.barShowDate
            onToggled: settings.barShowDate = checked
        }
        FormCard.FormSwitchDelegate {
            text: "Seconds"
            checked: settings.barShowSeconds
            onToggled: settings.barShowSeconds = checked
        }
    }
}
