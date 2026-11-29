import QtQuick
import org.kde.kirigamiaddons.formcard as FormCard

FormCard.FormCardPage {
    title: "Notifications"

    FormCard.FormHeader { title: "Popups" }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: "Show notification popups"
            description: "Quay runs Plasma's notification service, so Do Not Disturb and each app's choices in System Settings still apply. Off: notifications only go to the history."
            checked: settings.notificationPopups
            onToggled: settings.notificationPopups = checked
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormComboBoxDelegate {
            readonly property var choices: [
                { text: "Top right", value: "top-right" },
                { text: "Top left", value: "top-left" },
                { text: "Top centre", value: "top-center" },
                { text: "Bottom right", value: "bottom-right" },
                { text: "Bottom left", value: "bottom-left" }
            ]
            enabled: settings.notificationPopups
            text: "Position"
            description: "On the dock's screen, clear of the bar and the dock. The newest is nearest the corner."
            model: choices
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, choices.findIndex(c => c.value === settings.notificationPosition))
            onActivated: settings.notificationPosition = currentValue
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            enabled: settings.notificationPopups
            text: "Stay for"
            description: "Unless the app asks for its own time. Critical notifications stay until you close them. Hovering holds a popup."
            from: 2; to: 30
            unit: " s"
            value: settings.notificationSeconds
            defaultValue: settings.defaultNotificationSecondsValue
            onMoved: (v) => settings.notificationSeconds = Math.round(v)
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            enabled: settings.notificationPopups
            text: "Then fade away over"
            description: settings.notificationStyle === "translucent" ? "Hover a fading popup to bring it back." : ""
            from: 0; to: 6000; stepSize: 100
            displayScale: 0.001; decimals: 1
            unit: " s"
            zeroText: "at once"
            value: settings.notificationFadeMs
            defaultValue: settings.defaultNotificationFadeMsValue
            onMoved: (v) => settings.notificationFadeMs = Math.round(v)
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormComboBoxDelegate {
            readonly property var choices: [
                { text: "Acrylic", value: "acrylic" },
                { text: "Translucent", value: "translucent" }
            ]
            enabled: settings.notificationPopups
            text: "Style"
            description: settings.notificationStyle === "translucent"
                ? "No blur, so Quay fades the popup itself: hover a fading one to bring it back."
                : "Frosted, like the rest of Quay. Once the countdown ends it closes and KWin fades it out, blur and all (Quay's Notification Fade effect), so it can't be brought back."
            model: choices
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, choices.findIndex(c => c.value === settings.notificationStyle))
            onActivated: settings.notificationStyle = currentValue
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            enabled: settings.notificationPopups
            text: "Opacity"
            description: "How see-through the card is while it shows."
            from: 0.3; to: 1; stepSize: 0.05
            displayScale: 100; unit: "%"
            value: settings.notificationOpacity
            defaultValue: settings.defaultNotificationOpacityValue
            onMoved: (v) => settings.notificationOpacity = v
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormSwitchDelegate {
            enabled: settings.notificationPopups
            text: "Show the countdown"
            description: "A bar along the bottom of each popup that runs down until it fades."
            checked: settings.notificationCountdown
            onToggled: settings.notificationCountdown = checked
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormButtonDelegate {
            enabled: settings.notificationPopups
            icon.name: "preferences-desktop-notification-bell"
            text: "Send a test notification"
            onClicked: bridge.sendTestNotification()
        }
    }

    FormCard.FormHeader { title: "Do Not Disturb, history and each app" }
    FormCard.FormCard {
        FormCard.FormButtonDelegate {
            icon.name: "systemsettings"
            text: "Open Notifications in System Settings"
            description: "Do Not Disturb (also in the control centre), which apps can pop up and which are kept in the history (the control centre lists it), low-priority and critical notifications, sounds."
            onClicked: bridge.openSystemSettings("kcm_notifications")
        }
    }
}
