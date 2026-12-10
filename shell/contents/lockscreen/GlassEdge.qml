// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

// The vibrant glass edge, as MusiK's AmGlassEdge.qml draws it on its card
// (shaders/glass-edge.frag): over a glass surface's rect,
//   - a dark 1 px outline, full strength down the sides and easing to
//     `outlineCenterStrength` of it across the top and bottom;
//   - the bell light: top and bottom light swelling from `bellEnds` where the
//     corners begin to `bellPeak` mid-edge, a rim down the sides fading out by
//     mid-height, and an exponential glow under it, added plus-lighter, even
//     round the corners;
//   - the light tinted by what it sits on, and a frosted strip of that under
//     the outline and rim.
// tintSource is a small (¼ size), mipmapped copy of the surface under this
// rect, a sibling of the surface rather than inside it. The tuned values are
// MusiK's.
ShaderEffect {
    id: root

    property real radius: 16
    property real handle: 0.757
    property bool light: true

    property real rimIntensity: 1.0
    property real rimDepthPx: 1.0
    property real rimLightLevel: 0.328
    property real glowDepthPx: 30.7
    property real glowLightLevel: 0.05
    property color outline: Qt.rgba(0, 0, 0, 0.38)
    property real outlineCenterStrength: 0.45
    property real outlineCornerReach: 0.3
    property real bellEnds: 0.45
    property real bellPeak: 1.15
    property var tintSource
    property real vibrancy: 0.75
    property real tintSaturation: 1.3
    property real frostStrength: 1.0
    property real frostSoft: 1.0
    property real frostSaturation: 1.25
    property real frostBlur: 1.0

    // Shader uniforms
    readonly property size itemSize: Qt.size(width, height)
    readonly property size tintTexels: tintSource && tintSource.textureSize
                                       ? tintSource.textureSize : Qt.size(1, 1)
    readonly property real cornerRadius: Math.max(0, Math.min(radius, width / 2, height / 2))
    readonly property real handleFactor: handle
    readonly property real outlineWidth: 1.0
    // The light starts at the outline's inner edge.
    readonly property real innerEdge: outlineWidth
    readonly property real rimDepth: rimDepthPx
    readonly property real rimLight: light ? rimLightLevel * rimIntensity : 0
    readonly property real glowDepth: glowDepthPx
    readonly property real glowLight: light ? glowLightLevel * rimIntensity : 0
    readonly property real additive: 1
    readonly property color outlineColor: outline
    readonly property real outlineCenter: outlineCenterStrength
    // Where the side strength has eased to the centre's, as a fraction of the
    // width.
    readonly property real outlineSideStop: Math.max(0.005, Math.min(0.25,
        (radius * outlineCornerReach + 1) / Math.max(width, 1)))

    blending: true
    fragmentShader: Qt.resolvedUrl("glass-edge.frag.qsb")
}
