.pragma library

// Weather helpers: WMO weather codes (what Open-Meteo reports) → a scene and a phrase,
// sky colours for the tile, and small formatting helpers.

function describe(code) {
    switch (code) {
    case 0: return { kind: "clear", text: "Clear" };
    case 1: return { kind: "mostly-clear", text: "Mostly clear" };
    case 2: return { kind: "partly", text: "Partly cloudy" };
    case 3: return { kind: "cloudy", text: "Cloudy" };
    case 45: return { kind: "fog", text: "Fog" };
    case 48: return { kind: "fog", text: "Freezing fog" };
    case 51: return { kind: "drizzle", text: "Light drizzle" };
    case 53: return { kind: "drizzle", text: "Drizzle" };
    case 55: return { kind: "drizzle", text: "Heavy drizzle" };
    case 56: case 57: return { kind: "sleet", text: "Freezing drizzle" };
    case 61: return { kind: "rain", text: "Light rain" };
    case 63: return { kind: "rain", text: "Rain" };
    case 65: return { kind: "heavy-rain", text: "Heavy rain" };
    case 66: case 67: return { kind: "sleet", text: "Freezing rain" };
    case 71: return { kind: "snow", text: "Light snow" };
    case 73: return { kind: "snow", text: "Snow" };
    case 75: return { kind: "heavy-snow", text: "Heavy snow" };
    case 77: return { kind: "snow", text: "Snow grains" };
    case 80: return { kind: "rain", text: "Showers" };
    case 81: return { kind: "rain", text: "Rain showers" };
    case 82: return { kind: "heavy-rain", text: "Violent showers" };
    case 85: return { kind: "snow", text: "Snow showers" };
    case 86: return { kind: "heavy-snow", text: "Heavy snow showers" };
    case 95: return { kind: "thunder", text: "Thunderstorm" };
    case 96: case 99: return { kind: "thunder", text: "Thunderstorm with hail" };
    }
    return { kind: "cloudy", text: "Unknown" };
}

// [top, bottom] colours of the tile's sky.
function sky(kind, night) {
    if (kind === "unset")
        return ["#3a4a63", "#26324a"];
    if (kind === "thunder")
        return night ? ["#1d1b33", "#0d0c1a"] : ["#3c3f5c", "#1f2236"];
    if (kind === "rain" || kind === "heavy-rain" || kind === "drizzle" || kind === "sleet")
        return night ? ["#1c2635", "#0f1620"] : ["#5d7088", "#36475c"];
    if (kind === "snow" || kind === "heavy-snow")
        return night ? ["#2a3448", "#171e2c"] : ["#a9bad0", "#7187a3"];
    if (kind === "fog")
        return night ? ["#2c323b", "#1a1e24"] : ["#a7b1bc", "#7b8692"];
    if (kind === "cloudy")
        return night ? ["#232b37", "#141a22"] : ["#8a9db3", "#5f7389"];
    // clear, mostly clear, partly cloudy
    return night ? ["#0c1838", "#1d3366"] : ["#3d9bf2", "#1b65c9"];
}

function hasSun(kind) {
    return kind === "clear" || kind === "mostly-clear" || kind === "partly";
}

function cloudCount(kind) {
    switch (kind) {
    case "clear": return 0;
    case "mostly-clear": return 1;
    case "partly": return 1;
    case "cloudy": case "fog": return 2;
    default: return 2;
    }
}

function compass(degrees) {
    const names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"];
    return names[Math.round(((degrees % 360) + 360) % 360 / 45) % 8];
}

// "07:12" from "2026-11-27T07:12"
function clock(iso) {
    if (!iso)
        return "";
    const t = iso.indexOf("T");
    return t >= 0 ? iso.substring(t + 1, t + 6) : iso;
}

// Short hour label: "3 PM" style for 12-hour locales, "15" otherwise.
function hourLabel(iso, twelveHour) {
    const h = parseInt(clock(iso).substring(0, 2));
    if (isNaN(h))
        return "";
    if (!twelveHour)
        return (h < 10 ? "0" : "") + h;
    const s = h % 12 === 0 ? 12 : h % 12;
    return s + (h < 12 ? "a" : "p");
}

function dayName(iso, index) {
    if (index === 0)
        return "Today";
    const d = new Date(iso + "T12:00:00");
    return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][d.getDay()];
}
