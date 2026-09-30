// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

// The iOS indeterminate spinner (svelte-dock stacks/ui/surfaces/Spinner.qml):
// spokes around a circle, each dimmer than the one ahead of it, stepped round
// rather than swept, which is what makes it read as that spinner.
Item {
    id: spinner
    property real size: 16
    property color color: "white"
    property int spokes: 8
    property bool running: true
    // One full turn in 0.9 s.
    property int cycle: 900
    width: size
    height: size

    Repeater {
        model: spinner.spokes
        Rectangle {
            id: spoke
            required property int index
            // No thinner than 1.8 px, so a small spinner still reads.
            width: Math.max(1.8, spinner.size * 0.115)
            height: spinner.size * 0.3
            radius: width / 2
            color: spinner.color
            // The leading spoke is solid and the trail falls away behind it.
            opacity: 0.16 + 0.84 * (spoke.index / (spinner.spokes - 1))
            x: (spinner.size - spoke.width) / 2
            y: 0
            transform: Rotation {
                origin.x: spoke.width / 2
                origin.y: spinner.size / 2
                angle: spoke.index * (360 / spinner.spokes)
            }
        }
    }
    Timer {
        running: spinner.running && spinner.visible
        interval: Math.max(16, spinner.cycle / spinner.spokes)
        repeat: true
        onTriggered: spinner.rotation = (spinner.rotation + 360 / spinner.spokes) % 360
    }
}
