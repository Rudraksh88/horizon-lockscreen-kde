// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

// A circular pill of glass (glass-disc.frag): the Glass Tray Control
// Center's discs, with their defaults (glasstray cc/native/settings.cpp, and
// plasmaglassrc's [General] where it sets them). Its children sit on the
// glass.
Item {
    id: pill
    // A window-sized texture of what lies behind the greeter, blurred.
    required property Backdrop backdrop
    property color fillColor: Qt.rgba(1, 1, 1, 0.13)
    // The light's strength: the Control Center's discs use 0.8.
    property real light: 0.8
    property real inset: 1
    property real deepDepth: 30.7
    property real deepLight: 0.04
    property real rimDepth: 1
    property real rimLight: 0.328
    property real bellEnds: 0.7
    property real bellPeak: 1.15
    property real sideRim: 0.35
    property real sideRimMiddle: 0
    property real glowFalloff: 2.5
    // How much the light takes the hue beneath it (0: white).
    property real vibrancy: 0.75
    property real tintSaturation: 1.3
    property real outerWidth: 1
    property real outerOpacity: 0.25
    property real outerCenterStrength: 0.45
    property real outerCornerReach: 0.3
    readonly property bool glass: GraphicsInfo.api !== GraphicsInfo.Software

    ShaderEffect {
        // Room for the outline's antialiasing.
        anchors { fill: parent; margins: -2 }
        visible: pill.glass
        readonly property Item source: pill.backdrop
        readonly property real shift: pill.backdrop.shift
        readonly property vector2d itemSize: Qt.vector2d(width, height)
        readonly property rect disc: Qt.rect(2, 2, pill.width, pill.height)
        readonly property real inset: pill.inset
        readonly property color fillColor: pill.fillColor
        readonly property real deepDepth: Math.max(0, Math.min(64, pill.deepDepth))
        readonly property real deepLight: pill.deepLight
        readonly property real rimDepth: Math.max(0, Math.min(12, pill.rimDepth))
        readonly property real rimLight: pill.rimLight
        readonly property real bellEnds: pill.bellEnds
        readonly property real bellPeak: pill.bellPeak
        readonly property real sideRim: pill.sideRim
        readonly property real sideRimMiddle: pill.sideRimMiddle
        readonly property real glowFalloffK: pill.glowFalloff
        readonly property real lightScale: pill.light
        readonly property real vibrancy: pill.vibrancy
        readonly property real tintSaturation: pill.tintSaturation
        readonly property real outerWidth: Math.max(0.25, Math.min(3, pill.outerWidth))
        readonly property real outerOpacity: pill.outerOpacity
        readonly property real outerCenterStrength: pill.outerCenterStrength
        readonly property real outerCornerReach: pill.outerCornerReach
        readonly property vector2d windowSize: Qt.vector2d(Window.width, Window.height)
        // OpenGL's window coordinates start at the bottom.
        readonly property real flipY: GraphicsInfo.api === GraphicsInfo.OpenGL ? 1 : 0
        fragmentShader: Qt.resolvedUrl("glass-disc.frag.qsb")
    }
    Rectangle {
        anchors.fill: parent
        visible: !pill.glass
        radius: width / 2
        color: Qt.rgba(1, 1, 1, 0.16)
        border.color: Qt.rgba(1, 1, 1, 0.34)
    }
}
