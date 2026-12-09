// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

// The menu bar's one pill, as macOS draws it: beneath the status item whose
// menu is open (or which is pressed, or has the keyboard's focus). From one
// item to the next it glides across like a drop of liquid, swelling and
// narrowing on the way and settling back to its resting size, rather than
// fading out and in again. Placed beside `bar`, declared before it so it lies
// beneath the items.
Item {
    id: pill
    required property Item bar
    // The item it marks: an open menu's, else a pressed one, else the focused
    // one. Items may sit in Loaders.
    readonly property Item target: {
        let pressed = null;
        let focused = null;
        for (const child of bar.children) {
            const item = child.item !== undefined ? child.item : child;
            if (!item || !item.visible || item.menuOpen === undefined) continue;
            if (item.menuOpen) return item;
            if (item.down) pressed = item;
            else if (item.visualFocus && !focused) focused = item;
        }
        return pressed || focused;
    }
    // The item it last marked, held while it fades.
    property Item held: null
    readonly property bool lit: target !== null
    // Where it rests: the held item's place, in this item's parent.
    readonly property Item host: held ? (held.parent === bar ? held : held.parent) : null
    readonly property real restX: host ? bar.x + host.x : 0
    // A Loader's item sits at the Loader's place; other items are the host.
    readonly property real restY: host ? bar.y + host.y + (host === held ? 0 : held.y) : 0
    readonly property real restWidth: held ? held.width : 0
    readonly property real restHeight: held ? held.height : 26
    // Gliding between items; off while it appears, so it starts in place.
    property bool sliding: false

    onTargetChanged: {
        if (!target || target === held) return;
        if (held === null || body.opacity < 0.01) {
            sliding = false;
            held = target;
            sliding = true;
            return;
        }
        held = target;
        flow.restart();
    }

    x: restX
    y: restY
    width: restWidth
    height: restHeight
    // A spring, so it arrives and settles as a weight would, slowing to rest
    // past a small overshoot rather than stopping at a set time.
    Behavior on x { enabled: pill.sliding; SpringAnimation { spring: 3.2; damping: 0.3; epsilon: 0.02 } }
    Behavior on width { enabled: pill.sliding; SpringAnimation { spring: 3.2; damping: 0.42; epsilon: 0.02 } }

    // How far into its drop shape it is: swelling as it leaves one item,
    // easing back to its resting size as it settles on the next.
    property real blob: 0
    SequentialAnimation {
        id: flow
        NumberAnimation { target: pill; property: "blob"; to: 1; duration: 160; easing.type: Easing.OutQuad }
        NumberAnimation { target: pill; property: "blob"; to: 0; duration: 560; easing.type: Easing.OutCubic }
    }

    VibrantPill {
        id: body
        // A drop: a little narrower, and the whole swelling, about its centre.
        x: (pill.width - pillWidth) / 2 - padding
        pillWidth: pill.width * (1 - 0.17 * pill.blob)
        pillHeight: pill.height
        // A squircle, as macOS's open status item: on a narrow item a
        // capsule would turn oval.
        radius: pillHeight * 0.42 - 2
        cornerExponent: KvantumStyle.cornerExponent
        lift: pill.held && (pill.held.menuOpen || pill.held.down) ? 0.122 : 0.101
        transformOrigin: Item.Center
        scale: 1 + 0.2 * pill.blob
        opacity: pill.lit ? pill.bar.opacity : 0
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutQuad } }
    }
}
