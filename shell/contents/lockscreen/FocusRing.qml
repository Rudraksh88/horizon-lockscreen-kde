// SPDX-License-Identifier: GPL-2.0-or-later
// From macdialog (qml/FocusRing.qml), unchanged.
import QtQuick

// The focus ring, macOS-style: accent at low alpha, sitting just outside the
// control instead of on its edge, so it never eats into the fill or the label.
//
// It arrives the way the platform's does — starting a few pixels wide of where
// it belongs and snapping down onto the control as it fades in. It comes to
// rest without passing through it: the ring at rest is a hairline off the
// control's edge, and an overshoot there is the ring crossing onto the fill.
// Leaving is a plain fade: the ring is handing focus on, and a second piece of
// motion there reads as the control doing something.
Rectangle {
    id: ring

    // Whether the ring should be up. Every appearance replays the snap.
    property bool active: false

    property real ringWidth: 4
    // Bare control between the edge and the ring.
    property real gap: 0
    property color ringColor: "white"

    // How far outside its resting position the ring starts. Grown into the
    // margins rather than applied as a scale so the stroke keeps its weight
    // and the corners stay concentric with the control's.
    property real snap: 6
    property int snapDuration: 260
    property int fadeInDuration: 110
    property int fadeOutDuration: 110

    property real spread: snap

    anchors.fill: parent
    anchors.margins: -(ringWidth + gap + spread)
    radius: (parent ? parent.radius : 0) + ringWidth + gap + spread
    color: "transparent"
    border.width: ringWidth
    border.color: ringColor
    Behavior on border.color { ColorAnimation { duration: 200 } }
    antialiasing: true

    opacity: 0
    visible: opacity > 0

    // The fade and the snap are driven separately, because coming back is not
    // always a fresh arrival.
    //
    // Out of sight, it is: wind `spread` back out and snap in. Still on
    // screen — clicked away from and tabbed back to inside the fade, which is
    // 110ms to hit — it is the same ring in the same place, so it only has to
    // come back to full strength. Snapping it in again from six pixels out is
    // the animation appearing to play twice.
    //
    // The snap itself is never stopped. It outlasts the fade, and a ring that
    // went away mid-flight settles where it belongs while out of sight rather
    // than parking at whatever width it had reached.
    function show() {
        fadeOut.stop()
        if (opacity === 0) {
            spread = snap
            snapIn.restart()
        }
        fadeIn.restart()
    }

    onActiveChanged: {
        if (active) {
            show()
        } else {
            // Stopped rather than left to fight the fade out: two animations
            // on one property is the other way the ring stutters.
            fadeIn.stop()
            fadeOut.restart()
        }
    }

    // A ring whose control already had focus on the first frame: the change
    // signal has nothing to fire on, so the entrance is started by hand.
    Component.onCompleted: if (active) show()

    NumberAnimation {
        id: snapIn
        target: ring; property: "spread"; to: 0
        duration: ring.snapDuration
        easing.type: Easing.OutQuint
    }

    NumberAnimation {
        id: fadeIn
        target: ring; property: "opacity"; to: 1
        duration: ring.fadeInDuration
        easing.type: Easing.OutQuad
    }

    NumberAnimation {
        id: fadeOut
        target: ring; property: "opacity"; to: 0
        duration: ring.fadeOutDuration
        easing.type: Easing.InQuad
    }
}
