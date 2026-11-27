import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard

FormCard.FormCardPage {
    id: page
    title: "Calendar, Weather, Trash"

    property var results: []
    property bool searching: false
    property string searchError: ""

    // Looks a place up with Open-Meteo's geocoding (only what you typed is sent).
    function search(text) {
        const q = text.trim();
        if (q.length < 2)
            return;
        searching = true;
        searchError = "";
        const xhr = new XMLHttpRequest();
        xhr.open("GET", "https://geocoding-api.open-meteo.com/v1/search?count=8&language=en&format=json&name="
                 + encodeURIComponent(q));
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            page.searching = false;
            if (xhr.status !== 200) {
                page.searchError = "Couldn't reach Open-Meteo (" + xhr.status + ").";
                page.results = [];
                return;
            }
            const found = JSON.parse(xhr.responseText).results || [];
            page.results = found;
            if (found.length === 0)
                page.searchError = "Nothing found for \"" + q + "\".";
        };
        xhr.send();
    }
    function choose(r) {
        settings.weatherLatitude = r.latitude;
        settings.weatherLongitude = r.longitude;
        settings.weatherPlace = r.name;
        results = [];
        placeField.text = "";
    }

    readonly property var calendarApps: {
        let apps = [{ text: "Shows this month", value: "" }];
        for (const a of bridge.appCatalog()) {
            if ((a.categories || "").indexOf("Calendar") >= 0)
                apps.push({ text: "Opens " + a.name, value: a.id });
        }
        return apps;
    }

    FormCard.FormHeader { title: "Weather" }
    FormCard.FormCard {
        FormCard.FormTextDelegate {
            text: settings.weatherPlace === ""
                  ? "Choose a place and the weather icon comes to life."
                  : "Weather for " + settings.weatherPlace + "  (" + settings.weatherLatitude.toFixed(2) + ", "
                    + settings.weatherLongitude.toFixed(2) + ")"
            textItem.wrapMode: Text.Wrap
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormTextFieldDelegate {
            id: placeField
            label: settings.weatherPlace === "" ? "Find your town or city" : "Choose another place"
            placeholderText: "Type a name and press Enter"
            onAccepted: page.search(text)
        }
        FormCard.FormButtonDelegate {
            icon.name: "search"
            text: page.searching ? "Searching…" : "Search"
            enabled: placeField.text.trim().length >= 2 && !page.searching
            onClicked: page.search(placeField.text)
        }
        Repeater {
            model: page.results
            delegate: FormCard.FormButtonDelegate {
                required property var modelData
                icon.name: "mark-location"
                text: modelData.name + (modelData.admin1 ? ", " + modelData.admin1 : "")
                      + (modelData.country ? ", " + modelData.country : "")
                onClicked: page.choose(modelData)
            }
        }
        FormCard.FormTextDelegate {
            visible: page.searchError !== ""
            text: page.searchError
            textItem.color: Kirigami.Theme.negativeTextColor
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormComboBoxDelegate {
            text: "Units"
            model: [
                { text: bridge.imperial ? "From my locale (°F, mph)" : "From my locale (°C, km/h)", value: "auto" },
                { text: "Metric (°C, km/h)", value: "metric" },
                { text: "Imperial (°F, mph)", value: "imperial" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, ["auto", "metric", "imperial"].indexOf(settings.weatherUnits))
            onActivated: settings.weatherUnits = currentValue
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormComboBoxDelegate {
            text: "Animate the sky"
            description: "Always keeps the dock drawing about 25 frames a second while it's on screen; \"While in use\" only animates when you're on the dock."
            model: [
                { text: "Always", value: "always" },
                { text: "While the dock is in use", value: "hover" },
                { text: "Never", value: "off" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, ["always", "hover", "off"].indexOf(settings.weatherAnimation))
            onActivated: settings.weatherAnimation = currentValue
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormSwitchDelegate {
            text: "Show the temperature on the icon"
            checked: settings.weatherShowTemperature
            onToggled: settings.weatherShowTemperature = checked
        }
        FormCard.FormDelegateSeparator {}
        SliderRow {
            text: "Check for new weather every"
            from: 5; to: 120; stepSize: 5
            unit: " min"
            value: settings.weatherRefreshMinutes
            defaultValue: settings.defaultWeatherRefreshMinutesValue
            onMoved: (v) => settings.weatherRefreshMinutes = Math.round(v)
        }
        FormCard.FormDelegateSeparator { visible: settings.weatherPlace !== "" }
        FormCard.FormButtonDelegate {
            visible: settings.weatherPlace !== ""
            icon.name: "edit-clear-history"
            text: "Forget this place"
            onClicked: {
                settings.weatherPlace = "";
                settings.weatherLatitude = 0;
                settings.weatherLongitude = 0;
            }
        }
        FormCard.FormSectionText {
            text: "Forecasts come from Open-Meteo.com: free, no account. Only the place you choose here is sent to them, and only from this computer."
        }
    }

    FormCard.FormHeader { title: "Calendar" }
    FormCard.FormCard {
        FormCard.FormSwitchDelegate {
            text: "Week numbers in the month view"
            checked: settings.calendarWeekNumbers
            onToggled: settings.calendarWeekNumbers = checked
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormComboBoxDelegate {
            text: "Clicking the calendar"
            model: page.calendarApps
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, page.calendarApps.findIndex(a => a.value === settings.calendarApp))
            onActivated: settings.calendarApp = currentValue
        }
    }

    FormCard.FormHeader { title: "Trash" }
    FormCard.FormCard {
        FormCard.FormTextDelegate {
            text: bridge.trashCount === 0 ? "The Trash is empty."
                  : bridge.trashCount === 1 ? "There's 1 item in the Trash." : "There are " + bridge.trashCount + " items in the Trash."
        }
        FormCard.FormDelegateSeparator {}
        FormCard.FormButtonDelegate {
            icon.name: "document-open-folder"
            text: "Open the Trash"
            onClicked: bridge.openTrash()
        }
        FormCard.FormButtonDelegate {
            icon.name: "trash-empty"
            text: "Empty the Trash…"
            enabled: bridge.trashCount > 0
            onClicked: bridge.emptyTrash()
        }
        FormCard.FormSectionText {
            text: "Drop files on the trash on the dock to move them there."
        }
    }
}
