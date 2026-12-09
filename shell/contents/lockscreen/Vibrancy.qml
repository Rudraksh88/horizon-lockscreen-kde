// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

// Vibrancy as a layer effect (vibrant-text.frag): the item's coverage adds
// `lift` of light to what lies behind it, as plusLighter does, or where the
// backdrop across `probe` is light, takes `darken` of light from it, as
// plusDarker does. Items that share a probe choose alike. Draw the item in
// white, its opacity scaling both; `source` is its layer.
ShaderEffect {
    // The greeter's blurred backdrop, which says how light the scene behind is.
    required property Backdrop scene
    property real lift: 0.9
    property real darken: 0.35
    // Where to judge the backdrop, in the item's coordinates: itself by default.
    property rect probe: Qt.rect(0, 0, width, height)
    // The probe in window coordinates instead: for items far apart, such as
    // the menu bar's, which must all choose alike.
    property bool windowProbe: false
    readonly property real probeInWindow: windowProbe ? 1 : 0
    // Coloured pixels drawn as they are instead of vibrant: white and grey
    // stay vibrant.
    property bool keepColour: false
    readonly property real keepsColour: keepColour ? 1 : 0
    readonly property real shift: scene.shift
    // How far the item is from where it will rest, while it slides in: the
    // choice of light or dark is made there, so it holds still.
    property vector2d settle: Qt.vector2d(0, 0)
    // How much the backdrop saturates the wallpaper, which the shader undoes.
    readonly property real sceneSaturation: scene.saturation
    readonly property size itemSize: Qt.size(width, height)
    readonly property vector2d windowSize: Qt.vector2d(Window.width, Window.height)
    // OpenGL's window coordinates start at the bottom.
    readonly property real flipY: GraphicsInfo.api === GraphicsInfo.OpenGL ? 1 : 0
    fragmentShader: Qt.resolvedUrl("vibrant-text.frag.qsb")
}
