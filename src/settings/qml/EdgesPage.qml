import QtQuick
import QtQuick.Controls as Controls
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard

FormCard.FormCardPage {
    id: page
    title: "Screen Edges"

    property bool glow: kwin.effectEnabled("screenedge", true)
    property real delay: kwin.value("Windows", "ElectricBorderDelay", 75)
    property real pushback: kwin.value("Windows", "ElectricBorderPushbackPixels", 1)
    property real cooldown: kwin.value("Windows", "ElectricBorderCooldown", 350)
    function reread() {
        glow = kwin.effectEnabled("screenedge", true);
        delay = kwin.value("Windows", "ElectricBorderDelay", 75);
        pushback = kwin.value("Windows", "ElectricBorderPushbackPixels", 1);
        cooldown = kwin.value("Windows", "ElectricBorderCooldown", 350);
    }

    component CornerRow: FormCard.FormComboBoxDelegate {
        id: row
        property string key
        readonly property var choices: [{ name: "Nothing", id: "none" }].concat(bridge.systemActionList())
        model: choices
        textRole: "name"
        valueRole: "id"
        currentIndex: Math.max(0, choices.findIndex(c => c.id === settings[row.key]))
        onActivated: settings[row.key] = currentValue
    }

    FormCard.FormHeader { title: "Hot corners" }
    FormCard.FormCard {
        FormCard.FormTextDelegate {
            text: "Rest the pointer in a corner and Quay does this. No glow and no pushing."
            textItem.wrapMode: Text.Wrap
        }
        CornerRow { text: "Top left"; key: "cornerTopLeft" }
        CornerRow { text: "Top right"; key: "cornerTopRight" }
        CornerRow { text: "Bottom left"; key: "cornerBottomLeft" }
        CornerRow { text: "Bottom right"; key: "cornerBottomRight" }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Rest in the corner for"
            from: 0; to: 2000; stepSize: 50
            unit: " ms"
            zeroText: "at once"
            value: settings.cornerDelayMs
            defaultValue: settings.defaultCornerDelayMsValue
            onMoved: (v) => settings.cornerDelayMs = Math.round(v)
        }
        SliderRow {
            text: "Corner size"
            from: 1; to: 20
            unit: " px"
            value: settings.cornerSize
            defaultValue: settings.defaultCornerSizeValue
            onMoved: (v) => settings.cornerSize = Math.round(v)
        }
    }

    // KWin's snapping, while you drag a window.
    property real windowSnap: kwin.value("Windows", "WindowSnapZone", 10)
    property real borderSnap: kwin.value("Windows", "BorderSnapZone", 10)
    property real centerSnap: kwin.value("Windows", "CenterSnapZone", 0)
    property bool snapOverlapOnly: kwin.value("Windows", "SnapOnlyWhenOverlapping", false)

    FormCard.FormHeader { title: "Window zones" }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: "Drag a window to the top for zone layouts"
            description: "A shelf of layouts drops down; let go over a zone and the window fills it. (KWin's maximize-at-the-top is turned off while this is on.)"
            checked: settings.zonesEnabled
            onToggled: settings.zonesEnabled = checked
        }
        FormCard.FormSwitchDelegate {
            enabled: settings.zonesEnabled
            text: "Pull down to open a layout full size"
            description: "Rest on a layout, then pull down out of the shelf: its zones fill the screen, so you can drop anywhere."
            checked: settings.zoneUnfold
            onToggled: settings.zoneUnfold = checked
        }
        FormCard.FormSwitchDelegate {
            enabled: settings.zonesEnabled && settings.zoneUnfold
            text: "Span zones at their borders"
            description: "In a full-size layout, let go near the border between zones and the window covers both."
            checked: settings.zoneSpan
            onToggled: settings.zoneSpan = checked
        }
        FormCard.FormSwitchDelegate {
            enabled: settings.zonesEnabled
            text: "Snap Assist"
            description: "After a snap, pick windows for the zones left over (live thumbnails)."
            checked: settings.zoneSnapAssist
            onToggled: settings.zoneSnapAssist = checked
        }
        SliderRow {
            enabled: settings.zonesEnabled
            text: "Gap between windows"
            from: 0; to: 48; stepSize: 1
            unit: " px"
            zeroText: "none"
            value: settings.zoneGap
            defaultValue: settings.defaultZoneGapValue
            onMoved: (v) => settings.zoneGap = Math.round(v)
        }
    }

    FormCard.FormHeader { title: "Window snapping" }
    FormCard.FormCard {
        FormCard.FormTextDelegate {
            text: "While you drag a window, it clicks into line with other windows and the screen edges when it gets this close. 0 turns that kind off. These are KWin settings, for every window."
            textItem.wrapMode: Text.Wrap
        }
        SliderRow {
            text: "Snap to other windows within"
            from: 0; to: 100; stepSize: 1
            unit: " px"
            zeroText: "off"
            value: page.windowSnap
            defaultValue: 10
            onMoved: (v) => { page.windowSnap = Math.round(v); kwin.setOption("Windows", "WindowSnapZone", page.windowSnap); }
        }
        SliderRow {
            text: "Snap to screen edges within"
            from: 0; to: 100; stepSize: 1
            unit: " px"
            zeroText: "off"
            value: page.borderSnap
            defaultValue: 10
            onMoved: (v) => { page.borderSnap = Math.round(v); kwin.setOption("Windows", "BorderSnapZone", page.borderSnap); }
        }
        SliderRow {
            text: "Snap to the middle of the screen within"
            from: 0; to: 100; stepSize: 1
            unit: " px"
            zeroText: "off"
            value: page.centerSnap
            defaultValue: 0
            onMoved: (v) => { page.centerSnap = Math.round(v); kwin.setOption("Windows", "CenterSnapZone", page.centerSnap); }
        }
        FormCard.FormSwitchDelegate {
            text: "Only snap to windows it would overlap"
            checked: page.snapOverlapOnly
            onToggled: { page.snapOverlapOnly = checked; kwin.setOption("Windows", "SnapOnlyWhenOverlapping", checked); }
        }
    }

    FormCard.FormHeader { title: "Your top bar, corners and other edges" }
    FormCard.FormCard {
        FormCard.FormTextDelegate {
            text: "Quay's own dock doesn't use these: it never glows, and its delays are on the Hiding page. These are KWin's settings for everything else on a screen edge: your Plasma top bar when it's hidden, and the corner actions. The blue glow is KWin's Screen Edge effect, and a hidden panel waits for the pointer to push against the edge before it appears."
            textItem.wrapMode: Text.Wrap
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormSwitchDelegate {
            text: "Glow when the pointer nears an edge or corner"
            checked: page.glow
            onToggled: {
                page.glow = checked;
                kwin.setEffectEnabled("screenedge", checked);
            }
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Push-back"
            description: "KWin nudges the pointer back off the edge this far, so you have to push into it. 0 shows a hidden panel the moment the pointer touches the edge (and runs corner actions as soon as you touch a corner)."
            from: 0; to: 40
            unit: " px"
            zeroText: "none: instant"
            value: page.pushback
            onMoved: (v) => {
                page.pushback = Math.round(v);
                kwin.setOption("Windows", "ElectricBorderPushbackPixels", page.pushback);
            }
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Top bar (and corners): push for this long before it appears"
            description: page.pushback === 0 && page.delay > 0
                         ? "Push-back is 0, so KWin ignores this and reacts at once. Set push-back to at least 1 px for the wait to work."
                         : "Keep pushing the pointer against the edge this long before your hidden top bar appears. KWin uses one wait for every edge and corner, so the corner actions wait too."
            from: 0; to: 3000; stepSize: 50
            unit: " ms"
            zeroText: "at once"
            value: page.delay
            onMoved: (v) => {
                page.delay = Math.round(v);
                kwin.setOption("Windows", "ElectricBorderDelay", page.delay);
                // KWin forgets a push that's gone on longer than the re-trigger wait, so keep
                // that comfortably longer than the push itself.
                if (page.cooldown < page.delay + 500) {
                    page.cooldown = page.delay + 500;
                    kwin.setOption("Windows", "ElectricBorderCooldown", page.cooldown);
                }
            }
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Before an edge can trigger again"
            description: "Kept at least half a second longer than the push, or long pushes would never count."
            from: 0; to: 4000; stepSize: 50
            unit: " ms"
            value: page.cooldown
            onMoved: (v) => {
                page.cooldown = Math.max(Math.round(v), page.delay + 500);
                kwin.setOption("Windows", "ElectricBorderCooldown", page.cooldown);
            }
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormButtonDelegate {
            icon.name: "edit-reset"
            text: "Put these back to KDE's defaults"
            onClicked: {
                kwin.resetOption("Windows", "ElectricBorderPushbackPixels");
                kwin.resetOption("Windows", "ElectricBorderDelay");
                kwin.resetOption("Windows", "ElectricBorderCooldown");
                kwin.setEffectEnabled("screenedge", true);
                page.reread();
            }
        }
        FormCard.FormButtonDelegate {
            icon.name: "configure"
            text: "Corner actions and more in KDE's settings"
            onClicked: bridge.openSystemSettings("kcm_kwinscreenedges")
        }
    }
}
