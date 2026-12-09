// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

// The glass clock: GlassText, one character to a slot, so that a changed
// digit rolls over on its own, as macOS's lock screen clock does. A line
// sweeps up the digit: the old digit wipes out above it, its bottom first, and
// the new one wipes in below it, its bottom first. As on macOS, the two never
// show at once anywhere: each fades over its own soft edge, and an empty gap
// lies between the edges. The old digit rises on its way out and the new one
// rises into place with a slight overbounce, settling at exact y = 0. Digits
// that change together start one after another, left to right.
//
// The whole time string is visually centered horizontally on the clock, with
// the colon centered vertically to the digits' bounding box. When the string's
// width changes, unchanged characters slide together as a single unit so
// spacing never drifts apart. Every glyph rests on a device pixel.
Item {
    id: clock
    required property Backdrop backdrop
    required property Item clearBackdrop
    property string text: ""
    property font font

    // --- TEMPORARY STRESS TEST (set stressTest: false or remove when done) ---
    property bool stressTest: false
    property int testInterval: 800 // ms; drop to ~250 to test mid-roll interruptions
    property int testStep: 1       // 1 = tick every minute; 61 = roll all digits each tick
    property int _testMinutes: 55  // 55 = 12:55 (hits 12:59 -> 1:00 slot retire in 5 ticks)
                                   // 595 = 9:55 (hits 9:59 -> 10:00 slot add in 5 ticks)
    readonly property string _testText: {
        const total = ((_testMinutes % 720) + 720) % 720;
        const h = Math.floor(total / 60) || 12;
        const m = total % 60;
        return h + ":" + (m < 10 ? "0" : "") + m;
    }
    Timer {
        running: clock.stressTest && clock.ready
        interval: clock.testInterval
        repeat: true
        onTriggered: clock._testMinutes = (clock._testMinutes + clock.testStep) % 720
    }
    readonly property string displayText: stressTest ? _testText : text
    // -------------------------------------------------------------------------

    // How long one digit's wipe takes, and how much later the next one starts.
    property int duration: 480
    property int stagger: 60
    // How far a digit rises across its visible phase; as shares of the digit's
    // height, how far each edge fades and the separation between the old
    // digit's edge and the new one's.
    property real travel: digitHeight * 0.12
    property real softness: 0.40
    property real gap: 1.05
    // OutBack overshoot for the incoming digit's vertical settle
    // (0 = no bounce, 1.7 = subtle, 2.1 = natural macOS feel, 2.6 = springier).
    property real overshoot: 2.1
    // Quick launch through the wipe handoff, then a long, soft deceleration as
    // the new digit's top fills in.
    readonly property list<real> curve: [0.22, 0.0, 0.18, 1.0, 1.0, 1.0]
    // Glass settings for every slot.
    property real shadow: 0.25
    readonly property real digitHeight: Math.max(1, -digitBox.y)
    readonly property real baselineY: metrics.ascent
    // The window's own ratio: on Wayland at a fractional scale the screen
    // reports the output's whole-number scale instead.
    readonly property real dpr: Window.window && Window.window.devicePixelRatio > 0
        ? Window.window.devicePixelRatio : Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
    // Whether a change rolls, or the text appears at once: at once the first time.
    property bool animated: false
    property bool ready: false
    property list<Item> slots: []
    // Symmetric total width around the visual centre of the string.
    property real contentWidth: 0

    implicitWidth: contentWidth
    implicitHeight: metrics.height

    FontMetrics { id: metrics; font: clock.font }
    // The digits' extent above the baseline: their height, which the wipe
    // crosses. Measured again with each font.
    readonly property rect digitBox: {
        void metrics.font;
        return metrics.tightBoundingRect("0123456789");
    }
    // Vertical shift that centers ":" to the digits' tight bounding box.
    readonly property rect colonBox: {
        void metrics.font;
        return metrics.tightBoundingRect(":");
    }
    readonly property real colonOffsetY: colonBox.height > 0
        ? snap((digitBox.y + digitBox.height / 2) - (colonBox.y + colonBox.height / 2))
        : 0

    // The clock's visual centre, snapped to a device pixel of the window:
    // slots are positioned symmetrically around this origin.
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

    // Where each character of `value` starts, relative to the visual horizontal
    // centre of the full string's tight bounding box, kerned against its
    // neighbours.
    function layout(value: string): var {
        if (value.length === 0)
            return { x: [], width: 0 };
        const tight = metrics.tightBoundingRect(value);
        const advance = metrics.advanceWidth(value);
        const visualCenter = tight.width > 0 ? (tight.x + tight.width / 2) : (advance / 2);
        const x = [];
        for (let i = 0; i < value.length; ++i) {
            const pen = metrics.advanceWidth(value.slice(0, i + 1)) - metrics.advanceWidth(value.charAt(i));
            x.push(snap(pen - visualCenter));
        }
        const leftHalf = Math.max(visualCenter, tight.width / 2);
        const rightHalf = Math.max(advance - visualCenter, tight.width / 2);
        return {
            x: x,
            width: 2 * Math.ceil(Math.max(leftHalf, rightHalf))
        };
    }

    function update(): void {
        const next = displayText;
        const placed = layout(next);
        const old = Array.from(slots);
        const kept = [];
        // Aligned on the right: the minutes keep their slots as the hours grow.
        const extra = old.length - next.length;
        let order = 0;
        for (let i = 0; i < extra; ++i) {
            // Gone at the left: wiped out where it stands, then removed.
            if (animated)
                old[i].retire(order++ * stagger);
            else
                old[i].destroy();
        }
        // Which slots roll, and when.
        const delays = [];
        let firstDelay = -1;
        for (let i = 0; i < next.length; ++i) {
            const slot = i + extra >= 0 ? old[i + extra] : null;
            const d = animated && (!slot || slot.glyph !== next.charAt(i)) ? order++ * stagger : -1;
            delays.push(d);
            if (d >= 0 && firstDelay < 0) firstDelay = d;
        }
        // All unchanged slots that reposition slide together with the same
        // delay so relative spacing never stretches or drifts apart.
        const slideDelay = animated ? Math.max(0, firstDelay) : -1;
        for (let i = 0; i < next.length; ++i) {
            let slot = i + extra >= 0 ? old[i + extra] : null;
            if (!slot) {
                slot = slotComponent.createObject(stage, {
                    x: placed.x[i],
                    target: placed.x[i],
                    glyph: animated ? "" : next.charAt(i)
                });
            }
            if (slot.glyph !== next.charAt(i)) {
                if (animated)
                    slot.change(next.charAt(i), Math.max(0, delays[i]), placed.x[i]);
                else
                    slot.setImmediate(next.charAt(i), placed.x[i]);
            } else if (Math.abs(slot.target - placed.x[i]) > 0.01
                       || (!slot.isSliding && Math.abs(slot.x - placed.x[i]) > 0.01)) {
                slot.slide(placed.x[i], slideDelay);
            }
            kept.push(slot);
        }
        slots = kept;
        contentWidth = placed.width;
        animated = true;
    }
    onDisplayTextChanged: if (ready) update()

    // A new font or screen: every slot where it belongs, at once.
    function place(): void {
        const placed = layout(displayText);
        const count = Math.min(slots.length, placed.x.length);
        for (let i = 0; i < count; ++i) slots[i].slide(placed.x[i], -1);
        contentWidth = placed.width;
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
            // Where the slot is headed (never bound to x).
            property real target: 0
            property real progress: 1
            property real inSlide: 1
            property bool retiring: false
            readonly property bool rolling: progress < 1 || inSlide < 1 || roll.running
            readonly property bool isSliding: sliding.running

            // Vertically center ":" to the digits' bounding box.
            readonly property real baseY: glyph === ":" ? clock.colonOffsetY : 0
            readonly property real outgoingBaseY: outgoing === ":" ? clock.colonOffsetY : 0

            // Extra clearance for curved digit overshoot, rim, and overbounce.
            readonly property real margin: clock.digitHeight * 0.06
            // Half of each edge's fade, and half the gap between the edges.
            readonly property real band: Math.max(0.5, clock.softness * clock.digitHeight / 2)
            readonly property real half: Math.max(clock.gap, clock.softness) * clock.digitHeight / 2
            readonly property real lineStart: clock.baselineY + margin + half + band
            readonly property real lineEnd: clock.baselineY - clock.digitHeight - margin - half - band
            readonly property real span: Math.max(1, lineStart - lineEnd)
            // The line midway between the edges, sweeping upward across the glyph.
            readonly property real line: lineStart - span * progress

            // Remap progress to the outgoing digit's visible window so it
            // completes its upward travel before vanishing.
            readonly property real outEnd: Math.max(0.01, Math.min(1,
                (clock.digitHeight + 2 * margin + 2 * band + clock.travel) / span))
            readonly property real outProgress: Math.min(1, progress / outEnd)

            height: clock.height

            function settle(): void {
                if (roll.running) roll.stop();
                progress = 1;
                inSlide = 1;
                outgoing = "";
                outgoingX = 0;
            }
            function setImmediate(next: string, place: real): void {
                settle();
                if (sliding.running) sliding.stop();
                glyph = next;
                x = place;
                target = place;
            }
            // A new character at `place`: the old one stays where it stood.
            function change(next: string, delay: int, place: real): void {
                settle();
                if (sliding.running) sliding.stop();
                outgoing = glyph;
                outgoingX = x - place;
                glyph = next;
                x = place;
                target = place;
                progress = 0;
                inSlide = 0;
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

            // Rising in below the line with subtle OutBack overbounce;
            // guaranteed exact baseY (0 for digits) at rest.
            GlassText {
                y: slot.baseY + (slot.rolling ? clock.travel * (1 - slot.inSlide) : 0)
                visible: text.length > 0
                backdrop: clock.backdrop
                clearBackdrop: clock.clearBackdrop
                text: slot.glyph
                font: clock.font
                shadow: clock.shadow
                ramped: slot.progress < 1
                rampFrom: slot.line + slot.half - slot.band - y
                rampTo: slot.line + slot.half + slot.band - y
            }
            // Rising out above the line, where it stood.
            GlassText {
                x: slot.outgoingX
                y: slot.outgoingBaseY - clock.travel * slot.outProgress
                visible: slot.progress < 1 && text.length > 0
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
                ParallelAnimation {
                    // Monotonic wipe sweep.
                    NumberAnimation {
                        target: slot
                        property: "progress"
                        from: 0
                        to: 1
                        duration: clock.duration
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: clock.curve
                    }
                    // Incoming translate: starts just before the bottom edge
                    // enters, overshoots baseline slightly, settles to exact 0.
                    SequentialAnimation {
                        PauseAnimation { duration: Math.round(clock.duration * 0.22) }
                        NumberAnimation {
                            target: slot
                            property: "inSlide"
                            from: 0
                            to: 1
                            duration: Math.round(clock.duration * 0.86)
                            easing.type: Easing.OutBack
                            easing.overshoot: clock.overshoot
                        }
                    }
                }
                ScriptAction {
                    script: {
                        slot.progress = 1;
                        slot.inSlide = 1;
                        slot.outgoing = "";
                        slot.outgoingX = 0;
                        if (slot.retiring) slot.destroy();
                    }
                }
            }
            // A slide eases in and out, and ends on the snapped device pixel.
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
                ScriptAction {
                    script: slot.x = slot.target
                }
            }
        }
    }
}
