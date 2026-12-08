// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Effects

// A switch as macOS 26 draws one: a capsule track in the accent colour when
// on and a quiet fill when off, and a white knob, a capsule wider than it is
// tall, lifted by a soft shadow, that slides across. Its proportions are the
// Liquid Glass switch's, 63 x 28 with a 37 x 24 knob, scaled to its height.
// Display only: the menu row it sits in takes the click.
Item {
    id: toggle
    property bool checked: false
    // The Control Center's accent (glasstray's AccentColor default).
    property color accent: Qt.rgba(10 / 255, 132 / 255, 1, 1)
    readonly property real unit: height / 28
    readonly property real knobInset: 2 * unit
    implicitHeight: 20
    implicitWidth: Math.round(implicitHeight * 63 / 28)

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: toggle.checked ? toggle.accent : Qt.rgba(1, 1, 1, 0.16)
        Behavior on color { ColorAnimation { duration: 200; easing.type: Easing.OutCubic } }
    }
    RectangularShadow {
        anchors.fill: knob
        radius: knob.radius
        offset: Qt.vector2d(0, 1)
        blur: 4
        color: Qt.rgba(0, 0, 0, 0.3)
    }
    Rectangle {
        id: knob
        width: 37 * toggle.unit
        height: 24 * toggle.unit
        radius: height / 2
        y: toggle.knobInset
        x: toggle.checked ? toggle.width - width - toggle.knobInset : toggle.knobInset
        Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
        // White, a touch brighter at the top, with a hairline to hold its edge.
        gradient: Gradient {
            GradientStop { position: 0; color: "#ffffff" }
            GradientStop { position: 1; color: "#f2f2f4" }
        }
        border.width: 0.5
        border.color: Qt.rgba(0, 0, 0, 0.06)
    }
}
