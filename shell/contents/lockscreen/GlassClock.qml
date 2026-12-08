// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

// The glass clock: GlassText, one character to a slot, so that a changed
// digit rolls over on its own, as macOS's lock screen clock does. A line
// sweeps up the digit: the old digit wipes out above it, its bottom first, and
// the new one wipes in below it, its bottom first. As on macOS, the two never
// show at once anywhere: each fades over its own soft edge, and an empty gap
// lies between the edges. The old digit rises a little on its way out and the
// new one rises into place. Digits that change together start one after
// another, left to right.
//
// Measured on macOS's lock screen: the edges about half the digit's height
// apart, each fading over about a third of it, and the digits rising about
// 7% of it.
//
// The digits keep their proportional widths, yet nothing that does not change
// moves, as on macOS: the clock is laid out from its separator (the colon),
// which stays put, with the hours set leftward from it and the minutes
// rightward. A changed digit swaps in place, the old one wiping out where it
// stood and the new one wiping in where it belongs. Only an unchanged digit
// whose neighbour changed width slides, easing in and out over its
// neighbour's roll. Every glyph rests on a device pixel, so none blurs.
Item {
    id: clock
    required property Backdrop backdrop
    required property Item clearBackdrop
    property string text: ""
    property font font
    // How long one digit's roll takes, and how much later the next one starts.
    property int duration: 600
    property int stagger: 90
    // How far a digit rises on its way in or out; as shares of the digit's
    // height, how far each digit's edge fades, and the gap between the old
    // digit's edge and the new one's, which must be at least the fade for the
    // two never to overlap.
    property real travel: digitHeight * 0.07
    property real softness: 0.34
    property real gap: 0.5
    // The roll's pace: quick off the mark, then a long, soft landing as the
    // new digit's top fills in.
    readonly property list<real> curve: [0.32, 0.0, 0.2, 1.0, 1.0, 1.0]
    // Glass settings for every slot.
    property real shadow: 0.25
    readonly property real digitHeight: Math.max(1, -digitBox.y)
    readonly property real baselineY: metrics.ascent
    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
    // Whether a change rolls, or the text appears at once: at once the first time.
    property bool animated: false
    property bool ready: false
    property list<Item> slots: []
    // How far the text reaches either side of the separator's centre.
    property real leftExtent: 0
    property real rightExtent: 0

    // Symmetric about the separator, so centring the clock centres it.
    implicitWidth: 2 * Math.ceil(Math.max(leftExtent, rightExtent))
    implicitHeight: metrics.height

    FontMetrics { id: metrics; font: clock.font }
    // The digits' extent above the baseline: their height, which the wipe
    // crosses. Measured again with each font.
    readonly property rect digitBox: {
        void metrics.font;
        return metrics.tightBoundingRect("0123456789");
    }

    // The separator's centre, on a device pixel of the window: the slots hang
    // from it. Wherever the clock is centred, this lands on the same pixel.
    Item {
        id: stage
        readonly property real centre: clock.width / 2
        x: {
            void clock.x;
            void clock.y;
            void clock.width;
            const scene = clock.mapToItem(null, centre, 0).x;
            return centre + (Math.round(scene * clock.dpr) / clock.dpr - scene);
        }
    }

    function snap(value: real): real {
        return Math.round(value * dpr) / dpr;
    }
    // Where each character of `value` starts, from the separator's centre (the
    // first character that is not a digit; the text's middle without one),
    // kerned against its neighbours, and how far the text reaches either side.
    // Each side is measured from the separator outward alone, so the hours
    // never move the minutes, nor the minutes the hours.
    function layout(value: string): var {
        let anchor = -1;
        for (let i = 0; i < value.length && anchor < 0; ++i)
            if (value.charAt(i) < "0" || value.charAt(i) > "9") anchor = i;
        const x = [];
        if (anchor < 0) {
            const total = metrics.advanceWidth(value);
            for (let i = 0; i < value.length; ++i)
                x.push(snap(metrics.advanceWidth(value.slice(0, i + 1)) - metrics.advanceWidth(value.charAt(i)) - total / 2));
            return { x: x, left: total / 2, right: total / 2 };
        }
        const separator = metrics.advanceWidth(value.charAt(anchor));
        for (let i = 0; i < value.length; ++i) {
            // From the separator's start: back over the hours, on over the minutes.
            const start = i <= anchor
                ? -(metrics.advanceWidth(value.slice(i, anchor + 1)) - separator)
                : metrics.advanceWidth(value.slice(anchor, i + 1)) - metrics.advanceWidth(value.charAt(i));
            x.push(snap(start - separator / 2));
        }
        return {
            x: x,
            left: metrics.advanceWidth(value.slice(0, anchor + 1)) - separator / 2,
            right: metrics.advanceWidth(value.slice(anchor)) - separator / 2
        };
    }

    function update(): void {
        const next = text;
        const placed = layout(next);
        const old = Array.from(slots);
        const kept = [];
        // Aligned on the right: the minutes keep their slots as the hours grow.
        const extra = old.length - next.length;
        let order = 0;
        for (let i = 0; i < extra; ++i) {
            // Gone at the left: wiped out where it stands, then removed.
            old[i].retire(order++ * stagger);
        }
        // Which slots roll, and when.
        const delays = [];
        for (let i = 0; i < next.length; ++i) {
            const slot = i + extra >= 0 ? old[i + extra] : null;
            delays.push(animated && (!slot || slot.glyph !== next.charAt(i)) ? order++ * stagger : -1);
        }
        for (let i = 0; i < next.length; ++i) {
            let slot = i + extra >= 0 ? old[i + extra] : null;
            if (!slot)
                slot = slotComponent.createObject(stage, { x: placed.x[i], glyph: animated ? "" : next.charAt(i) });
            if (slot.glyph !== next.charAt(i)) {
                slot.change(next.charAt(i), Math.max(0, delays[i]), placed.x[i]);
            } else if (Math.abs(slot.target - placed.x[i]) > 0.01) {
                // Unchanged but pushed aside: slides with the nearest roll.
                let delay = 0;
                for (let d = 1; d < next.length; ++d) {
                    const near = [delays[i - d], delays[i + d]].filter(value => value !== undefined && value >= 0);
                    if (near.length > 0) { delay = Math.min(...near); break; }
                }
                slot.slide(placed.x[i], animated ? delay : -1);
            }
            kept.push(slot);
        }
        slots = kept;
        leftExtent = placed.left;
        rightExtent = placed.right;
        animated = true;
    }
    onTextChanged: if (ready) update()
    // A new font or screen: every slot where it belongs, at once.
    function place(): void {
        const placed = layout(text);
        for (let i = 0; i < slots.length; ++i) slots[i].slide(placed.x[i], -1);
        leftExtent = placed.left;
        rightExtent = placed.right;
    }
    Connections {
        target: metrics
        function onFontChanged(): void { if (clock.ready) clock.place(); }
    }
    onDprChanged: if (ready) place()
    Component.onCompleted: { ready = true; update(); }

    Component {
        id: slotComponent
        Item {
            id: slot
            // The character at rest, and the one rolling out.
            property string glyph: ""
            property string outgoing: ""
            // Where the rolling-out character stood, from the slot.
            property real outgoingX: 0
            // Where the slot is headed.
            property real target: x
            property real progress: 1
            property bool retiring: false
            readonly property bool rolling: progress < 1 || roll.running
            // Half of each edge's fade, and half the gap between the edges.
            readonly property real band: clock.softness * clock.digitHeight / 2
            readonly property real half: Math.max(clock.gap, clock.softness) * clock.digitHeight / 2
            // The line midway between the edges: from where the old digit is
            // still whole and the new one not yet begun, to where the old one
            // is gone and the new one whole.
            readonly property real line: clock.baselineY + half + band
                - (clock.digitHeight + 2 * half + 2 * band) * progress
            height: clock.height

            // A new character at `place`: the old one stays where it stood.
            function change(next: string, delay: int, place: real): void {
                if (roll.running) roll.complete();
                if (sliding.running) sliding.complete();
                outgoing = glyph;
                outgoingX = x - place;
                glyph = next;
                x = place;
                target = place;
                progress = 0;
                pause.duration = delay;
                roll.start();
            }
            function retire(delay: int): void {
                retiring = true;
                change("", delay, x);
            }
            // To `place`, after `delay`; a negative delay moves it at once.
            function slide(place: real, delay: int): void {
                if (sliding.running) sliding.stop();
                target = place;
                if (delay < 0) { x = place; return; }
                slideWait.duration = delay;
                slideMove.from = x;
                slideMove.to = place;
                sliding.start();
            }

            // Rising in, below the line.
            GlassText {
                y: clock.travel * (1 - slot.progress)
                visible: text.length > 0
                backdrop: clock.backdrop
                clearBackdrop: clock.clearBackdrop
                text: slot.glyph
                font: clock.font
                shadow: clock.shadow
                ramped: slot.rolling
                rampFrom: slot.line + slot.half - slot.band - y
                rampTo: slot.line + slot.half + slot.band - y
            }
            // Rising out, above the line, where it stood.
            GlassText {
                x: slot.outgoingX
                y: -clock.travel * slot.progress
                visible: slot.rolling && text.length > 0
                backdrop: clock.backdrop
                clearBackdrop: clock.clearBackdrop
                text: slot.outgoing
                font: clock.font
                shadow: clock.shadow
                ramped: true
                rampFrom: slot.line - slot.half + slot.band - y
                rampTo: slot.line - slot.half - slot.band - y
            }
            SequentialAnimation {
                id: roll
                PauseAnimation { id: pause; duration: 0 }
                NumberAnimation {
                    target: slot
                    property: "progress"
                    from: 0
                    to: 1
                    duration: clock.duration
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: clock.curve
                }
                ScriptAction {
                    script: {
                        slot.outgoing = "";
                        slot.outgoingX = 0;
                        if (slot.retiring) slot.destroy();
                    }
                }
            }
            // A slide eases in and out, its middle under the neighbour's
            // wipe, and ends on the device pixel it was snapped to.
            SequentialAnimation {
                id: sliding
                PauseAnimation { id: slideWait; duration: 0 }
                NumberAnimation {
                    id: slideMove
                    target: slot
                    property: "x"
                    duration: clock.duration
                    easing.type: Easing.InOutSine
                }
            }
        }
    }
}
