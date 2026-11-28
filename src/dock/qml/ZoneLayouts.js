.pragma library
// Window zone layouts, as fractions of the screen's usable area: [x, y, width, height].
// The set suits the screen's shape: wide, ultrawide or portrait.

function L(name, zones) { return { name: name, zones: zones }; }

const third = 1 / 3, twoThirds = 2 / 3;

function forAspect(a) {
    const fill = L("Fill screen", [[0, 0, 1, 1]]);
    if (a < 1) {
        return [fill,
            L("Halves", [[0, 0, 1, .5], [0, .5, 1, .5]]),
            L("Thirds", [[0, 0, 1, third], [0, third, 1, third], [0, twoThirds, 1, third]]),
            L("Top two-thirds", [[0, 0, 1, twoThirds], [0, twoThirds, 1, third]]),
            L("Bottom two-thirds", [[0, 0, 1, third], [0, third, 1, twoThirds]]),
            L("Quarters", [[0, 0, .5, .5], [.5, 0, .5, .5], [0, .5, .5, .5], [.5, .5, .5, .5]]),
            L("Top and pair", [[0, 0, 1, .5], [0, .5, .5, .5], [.5, .5, .5, .5]])
        ];
    }
    if (a > 2.1) {
        return [fill,
            L("Halves", [[0, 0, .5, 1], [.5, 0, .5, 1]]),
            L("Thirds", [[0, 0, third, 1], [third, 0, third, 1], [twoThirds, 0, third, 1]]),
            L("Fourths", [[0, 0, .25, 1], [.25, 0, .25, 1], [.5, 0, .25, 1], [.75, 0, .25, 1]]),
            L("Wide centre", [[0, 0, .25, 1], [.25, 0, .5, 1], [.75, 0, .25, 1]]),
            L("Centre and stacks", [[0, 0, .25, .5], [0, .5, .25, .5], [.25, 0, .5, 1], [.75, 0, .25, .5], [.75, .5, .25, .5]]),
            L("Two-thirds left", [[0, 0, twoThirds, 1], [twoThirds, 0, third, 1]]),
            L("Two-thirds right", [[0, 0, third, 1], [third, 0, twoThirds, 1]]),
            L("Centre", [[.2, 0, .6, 1]])
        ];
    }
    return [
        fill,
        L("Halves", [[0, 0, .5, 1], [.5, 0, .5, 1]]),
        L("Thirds", [[0, 0, third, 1], [third, 0, third, 1], [twoThirds, 0, third, 1]]),
        L("Two-thirds left", [[0, 0, twoThirds, 1], [twoThirds, 0, third, 1]]),
        L("Two-thirds right", [[0, 0, third, 1], [third, 0, twoThirds, 1]]),
        L("Main and stack", [[0, 0, .5, 1], [.5, 0, .5, .5], [.5, .5, .5, .5]]),
        L("Quarters", [[0, 0, .5, .5], [.5, 0, .5, .5], [0, .5, .5, .5], [.5, .5, .5, .5]]),
        L("Wide centre", [[0, 0, .25, 1], [.25, 0, .5, 1], [.75, 0, .25, 1]]),
        L("Sixths", [[0, 0, third, .5], [third, 0, third, .5], [twoThirds, 0, third, .5],
                     [0, .5, third, .5], [third, .5, third, .5], [twoThirds, .5, third, .5]]),
        L("Centre", [[1 / 6, 0, twoThirds, 1]])
    ];
}
