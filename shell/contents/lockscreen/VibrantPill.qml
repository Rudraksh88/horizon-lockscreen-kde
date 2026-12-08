// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

// A capsule of light added to what lies behind it (vibrant-pill.frag), on the
// password field's squircle outline: the Surfboard grid's subdued vibrancy
// (svelte-dock stacks/ui/surfaces/VibrantRect.qml). The quad is padded so the
// antialiased edge is not clipped.
ShaderEffect {
    id: pill
    property real pillWidth: 100
    property real pillHeight: 30
    property real lift: 0.14
    property real cornerExponent: -1 / Math.log2(0.5 + 0.375 * 0.6073)
    // A capsule by default; smaller, a squircle-cornered rectangle.
    property real radius: pillHeight / 2
    readonly property size pillSize: Qt.size(pillWidth, pillHeight)
    property real padding: 1
    x: -padding
    y: -padding
    width: pillWidth + padding * 2
    height: pillHeight + padding * 2
    visible: opacity > 0 && GraphicsInfo.api !== GraphicsInfo.Software
    fragmentShader: Qt.resolvedUrl("vibrant-pill.frag.qsb")
}
