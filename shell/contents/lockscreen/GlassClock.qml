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
// another, left to right. Text of a new length gains or loses slots at the
// left, and the rest slide to their new places.
//
// Measured on macOS's lock screen: the edges about half the digit's height
// apart, each fading over about a third of it, and the digits rising about
// 7% of it.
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
    // Whether slots and width move to their places over a roll, or at once:
    // at once for the first text and for a new font.
    property bool animated: false
    property bool ready: false
    property list<Item> slots: []

    implicitWidth: layoutWidth
    implicitHeight: metrics.height
    property real layoutWidth: 0
    Behavior on layoutWidth {
        enabled: clock.animated
        NumberAnimation { duration: clock.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: clock.curve }
    }

    FontMetrics { id: metrics; font: clock.font }
    // The digits' extent above the baseline: their height, which the wipe
    // crosses. Measured again with each font.
    readonly property rect digitBox: {
        void metrics.font;
        return metrics.tightBoundingRect("0123456789");
    }

    // Where character `index` of `value` starts: the advance of what precedes
    // it, kerned against it.
    function offsetOf(value: string, index: int): real {
        return metrics.advanceWidth(value.slice(0, index + 1)) - metrics.advanceWidth(value.charAt(index));
    }

    function update(): void {
        const next = text;
        const old = Array.from(slots);
        const kept = [];
        // Aligned on the right: the minutes keep their slots as the hours grow.
        const extra = old.length - next.length;
        let order = 0;
        for (let i = 0; i < extra; ++i) {
            // Gone at the left: wiped out, then removed.
            old[i].retire(order++ * stagger);
        }
        for (let i = 0; i < next.length; ++i) {
            const index = i + extra;
            let slot = index >= 0 ? old[index] : null;
            if (!slot)
                slot = slotComponent.createObject(clock, { x: offsetOf(next, i), glyph: animated ? "" : next.charAt(i) });
            if (slot.glyph !== next.charAt(i)) slot.change(next.charAt(i), order++ * stagger);
            kept.push(slot);
        }
        slots = kept;
        place();
        animated = true;
    }
    // Every slot and the width where the text puts them.
    function place(): void {
        for (let i = 0; i < slots.length; ++i) slots[i].x = offsetOf(text, i);
        layoutWidth = metrics.advanceWidth(text);
    }
    onTextChanged: if (ready) update()
    Connections {
        target: metrics
        function onFontChanged(): void {
            if (!clock.ready) return;
            clock.animated = false;
            clock.place();
            clock.animated = true;
        }
    }
    Component.onCompleted: { ready = true; update(); }

    Component {
        id: slotComponent
        Item {
            id: slot
            // The character at rest, and the one rolling out.
            property string glyph: ""
            property string outgoing: ""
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
            Behavior on x {
                enabled: clock.animated
                NumberAnimation { duration: clock.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: clock.curve }
            }

            function change(next: string, delay: int): void {
                if (roll.running) roll.complete();
                outgoing = glyph;
                glyph = next;
                progress = 0;
                pause.duration = delay;
                roll.start();
            }
            function retire(delay: int): void {
                retiring = true;
                change("", delay);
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
            // Rising out, above the line.
            GlassText {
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
                        if (slot.retiring) slot.destroy();
                    }
                }
            }
        }
    }
}
