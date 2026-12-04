.pragma library

// Quay Settings' dropdowns, spin boxes and sliders ignore the mouse wheel, so scrolling a page
// past one never changes a setting: the wheel scrolls the page instead. Plasma's style turns
// the wheel on for them (wheelEnabled on combo and spin boxes; a MouseArea in the slider's
// background), so turn it off in the control and everything inside it. Only call it on a
// control, never on a page: a ScrollView with wheelEnabled off stops scrolling.
function off(item) {
    if (!item)
        return;
    if ("wheelEnabled" in item)
        item.wheelEnabled = false;
    if ("wheelDelta" in item && "acceptedButtons" in item)   // the slider's wheel MouseArea
        item.enabled = false;
    for (let i = 0; i < item.children.length; ++i)
        off(item.children[i]);
}
