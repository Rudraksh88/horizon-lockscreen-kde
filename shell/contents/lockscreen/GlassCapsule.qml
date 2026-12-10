// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

// A capsule of the Surfboard dock tooltip's Glass style over the greeter's
// blurred backdrop (glass-capsule.frag), as the Stacks grid draws its search
// field (svelte-dock stacks/ui/surfaces/GlassBlob.qml). The light and ring
// defaults are the dock's tooltip settings (surfaces.tooltip, Glass), with the
// search pill's own fill and ring strength. Give it whole-pixel sizes, as the
// painter's 1x light map assumes. Its children sit on the glass.
Item {
    id: surface
    // A window-sized texture of what lies behind the greeter, blurred.
    required property Backdrop backdrop
    // The painter's cubic corner handle k as a p-norm exponent with the same
    // 45-degree extent: sqrt(2) 2^(-1/n) = 0.7071 + 0.5303 k.
    property real cornerRatio: 0.6073
    readonly property real cornerExponent: -1 / Math.log2(0.5 + 0.375 * cornerRatio)
    property color fillColor: Qt.rgba(1, 1, 1, 0.1)
    property real deepDepth: 5.7
    property real deepLight: 0.038
    property real rimDepth: 0.8
    property real rimLight: 0.208
    property real outerWidth: 1
    property real outerOpacity: 0.5 * 0.6
    property real outerCenterStrength: 0.45
    property real outerCornerReach: 0.3
    property real inset: 1
    // The corners' radius: a capsule by default; the painter caps it at 32.
    property real radius: height / 2
    // Light round the sides as well, as a share of the rim's: Kvantum's glass
    // menus have it, the dock's capsules do not.
    property real sideRim: 0
    readonly property bool glass: GraphicsInfo.api !== GraphicsInfo.Software
    // The scale its ancestors draw it at, when they animate one: the
    // backdrop then stays put under it, as a compositor's blur does.
    property real itemScale: 1

    ShaderEffect {
        // Room for the outline's antialiasing.
        anchors { fill: parent; margins: -2 }
        visible: surface.glass
        readonly property Item source: surface.backdrop
        readonly property real shift: surface.backdrop.shift
        readonly property size itemSize: Qt.size(width, height)
        readonly property rect capsule: Qt.rect(2, 2, surface.width, surface.height)
        readonly property real cornerExponent: surface.cornerExponent
        readonly property real inset: surface.inset
        readonly property real innerEdge: Math.max(surface.outerWidth * 1.5, 0.5)
        readonly property real bodyRadius: Math.min(32, surface.radius, surface.height / 2)
        readonly property color fillColor: surface.fillColor
        readonly property real deepDepth: Math.max(0, Math.min(64, surface.deepDepth))
        readonly property real deepLight: surface.deepLight
        readonly property real rimDepth: Math.max(0, Math.min(12, surface.rimDepth))
        readonly property real rimLight: surface.rimLight
        readonly property real outerWidth: Math.max(0.25, Math.min(3, surface.outerWidth))
        readonly property real outerOpacity: surface.outerOpacity
        readonly property real outerCenterStrength: surface.outerCenterStrength
        readonly property real outerCornerReach: surface.outerCornerReach
        readonly property vector2d windowSize: Qt.vector2d(Window.width, Window.height)
        readonly property real itemScale: surface.itemScale
        // OpenGL's window coordinates start at the bottom.
        readonly property real flipY: GraphicsInfo.api === GraphicsInfo.OpenGL ? 1 : 0
        readonly property real sideRim: surface.sideRim
        fragmentShader: Qt.resolvedUrl("glass-capsule.frag.qsb")
    }
    Rectangle {
        anchors.fill: parent
        visible: !surface.glass
        radius: Math.min(surface.radius, height / 2)
        color: Qt.rgba(1, 1, 1, 0.16)
        border.color: Qt.rgba(1, 1, 1, 0.34)
    }
}
