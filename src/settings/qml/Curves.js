.pragma library

// Easing curves offered for every animation, as {text, value} for combo boxes. Values are
// Qt easing names, understood by both the dock and KWin (Blur Out).
var list = [
    { text: "Ease out (gentle)", value: "OutQuad" },
    { text: "Ease out (snappy)", value: "OutCubic" },
    { text: "Ease out (very snappy)", value: "OutQuart" },
    { text: "Ease out (sudden)", value: "OutExpo" },
    { text: "Ease in (gentle)", value: "InQuad" },
    { text: "Ease in (strong)", value: "InCubic" },
    { text: "Ease in and out", value: "InOutQuad" },
    { text: "Ease in and out (strong)", value: "InOutCubic" },
    { text: "Ease in and out (sine)", value: "InOutSine" },
    { text: "Overshoot", value: "OutBack" },
    { text: "Overshoot both ways", value: "InOutBack" },
    { text: "Springy", value: "OutElastic" },
    { text: "Linear", value: "Linear" }
];

function indexOf(name) {
    for (var i = 0; i < list.length; ++i) {
        if (list[i].value === name)
            return i;
    }
    return 0;
}
