import QtQuick
import "Wx.js" as Wx

// Weather for the dock, from Open-Meteo (free, no account). Only the coordinates you chose
// in Quay's settings are sent. Nothing is fetched until a place is set.
Item {
    id: data
    visible: false

    readonly property bool configured: settings.weatherPlace !== ""
    readonly property string place: settings.weatherPlace
    readonly property real latitude: settings.weatherLatitude
    readonly property real longitude: settings.weatherLongitude
    readonly property bool imperial: settings.weatherUnits === "imperial"
                                     || (settings.weatherUnits === "auto" && bridge.imperial)
    readonly property string tempUnit: imperial ? "°F" : "°C"
    readonly property string windUnit: imperial ? "mph" : "km/h"

    property bool ready: false
    property bool loading: false
    property string error: ""
    property var updated: null

    // current
    property real temperature: 0
    property real feelsLike: 0
    property int humidity: 0
    property real wind: 0
    property real windDirection: 0
    property int code: 0
    property bool night: false
    readonly property var condition: Wx.describe(code)
    readonly property string kind: configured ? (ready ? condition.kind : "cloudy") : "unset"

    // [{time, temp, code, pop, night}] for the next 24 hours
    property var hourly: []
    // [{date, code, min, max, pop, sunrise, sunset, uv}] for 7 days
    property var daily: []

    function refresh() {
        if (!configured)
            return;
        loading = true;
        const params = [
            "latitude=" + latitude.toFixed(4),
            "longitude=" + longitude.toFixed(4),
            "current=temperature_2m,apparent_temperature,relative_humidity_2m,is_day,weather_code,wind_speed_10m,wind_direction_10m",
            "hourly=temperature_2m,weather_code,precipitation_probability,is_day",
            "daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset,uv_index_max",
            "timezone=auto",
            "forecast_days=7"
        ];
        if (imperial)
            params.push("temperature_unit=fahrenheit", "wind_speed_unit=mph", "precipitation_unit=inch");
        const xhr = new XMLHttpRequest();
        xhr.open("GET", "https://api.open-meteo.com/v1/forecast?" + params.join("&"));
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            data.loading = false;
            if (xhr.status !== 200) {
                data.error = xhr.status === 0 ? "Can't reach Open-Meteo" : "Open-Meteo said " + xhr.status;
                retry.restart();
                return;
            }
            try {
                data.parse(JSON.parse(xhr.responseText));
                data.error = "";
            } catch (e) {
                data.error = "Couldn't read the forecast";
                console.log("quay weather:", e);
            }
        };
        xhr.send();
    }

    function parse(j) {
        const c = j.current;
        temperature = c.temperature_2m;
        feelsLike = c.apparent_temperature;
        humidity = c.relative_humidity_2m;
        wind = c.wind_speed_10m;
        windDirection = c.wind_direction_10m;
        code = c.weather_code;
        night = c.is_day === 0;

        // The next 24 hours, starting with the current hour.
        const h = j.hourly;
        const nowHour = c.time.substring(0, 13);
        let start = h.time.findIndex(t => t.substring(0, 13) === nowHour);
        if (start < 0)
            start = 0;
        let hours = [];
        for (let i = start; i < Math.min(h.time.length, start + 24); ++i) {
            hours.push({
                time: h.time[i],
                temp: h.temperature_2m[i],
                code: h.weather_code[i],
                pop: h.precipitation_probability ? h.precipitation_probability[i] : 0,
                night: h.is_day[i] === 0
            });
        }
        hourly = hours;

        const d = j.daily;
        let days = [];
        for (let i = 0; i < d.time.length; ++i) {
            days.push({
                date: d.time[i],
                code: d.weather_code[i],
                min: d.temperature_2m_min[i],
                max: d.temperature_2m_max[i],
                pop: d.precipitation_probability_max ? d.precipitation_probability_max[i] : 0,
                sunrise: d.sunrise[i],
                sunset: d.sunset[i],
                uv: d.uv_index_max ? d.uv_index_max[i] : 0
            });
        }
        daily = days;
        updated = new Date();
        ready = true;
    }

    onLatitudeChanged: Qt.callLater(refresh)
    onLongitudeChanged: Qt.callLater(refresh)
    onImperialChanged: Qt.callLater(refresh)
    onConfiguredChanged: {
        if (!configured)
            ready = false;
        Qt.callLater(refresh);
    }

    Timer {
        interval: Math.max(5, settings.weatherRefreshMinutes) * 60000
        running: data.configured
        repeat: true
        onTriggered: data.refresh()
    }
    Timer {  // after a failure, try again sooner
        id: retry
        interval: 120000
        onTriggered: data.refresh()
    }
    Component.onCompleted: Qt.callLater(refresh)
}
