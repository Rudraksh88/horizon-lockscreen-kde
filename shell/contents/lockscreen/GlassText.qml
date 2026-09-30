// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Effects

// Text cast in liquid glass.
Item {
    id: glass
    // Window-sized textures of what lies behind the greeter, blurred and not.
    required property Backdrop backdrop
    required property Item clearBackdrop
    property alias text: glyphs.text
    property alias font: glyphs.font
    property real refraction: glyphs.font.pixelSize * 0.06
    // How much of the unblurred backdrop shows through.
    property real clarity: 0.2
    property real lift: 0.36
    property real rim: 0.9
    property real shadow: 0.3
    readonly property bool effects: GraphicsInfo.api !== GraphicsInfo.Software
    // Room around the glyphs for their bevel and shadow.
    readonly property real pad: Math.ceil(glyphs.font.pixelSize * 0.12)
    implicitWidth: glyphs.implicitWidth - 2 * pad
    implicitHeight: glyphs.implicitHeight - 2 * pad

    // The glyph coverage. With effects, it is only a mask for the glass.
    Text {
        id: glyphs
        x: -glass.pad
        y: -glass.pad
        padding: glass.pad
        color: "white"
        opacity: glass.effects ? 1 : 0.92
        visible: !glass.effects
        layer.enabled: glass.effects
    }
    // Blurring the mask gives each stroke a rounded profile.
    MultiEffect {
        id: bevelLayer
        x: glyphs.x
        y: glyphs.y
        width: glyphs.width
        height: glyphs.height
        source: glyphs
        visible: false
        layer.enabled: glass.effects
        autoPaddingEnabled: false
        blurEnabled: true
        blurMax: 64
        // blur: Math.min(1, glyphs.font.pixelSize * 0.1 / 64)
        blur: 64
    }
    ShaderEffect {
        x: glyphs.x
        y: glyphs.y
        width: glyphs.width
        height: glyphs.height
        visible: glass.effects
        readonly property Item source: glass.backdrop
        readonly property real shift: glass.backdrop.shift
        readonly property Item clear: glass.clearBackdrop
        readonly property Item mask: glyphs
        readonly property Item bevel: bevelLayer
        readonly property vector2d effectSize: Qt.vector2d(width, height)
        readonly property vector2d windowSize: Qt.vector2d(Window.width, Window.height)
        readonly property real refraction: glass.refraction
        readonly property real clarity: glass.clarity
        readonly property real lift: glass.lift
        readonly property real rim: glass.rim
        readonly property real shadow: glass.shadow
        // OpenGL's window coordinates start at the bottom.
        readonly property real flipY: GraphicsInfo.api === GraphicsInfo.OpenGL ? 1 : 0
        fragmentShader: Qt.resolvedUrl("glass-text.frag.qsb")
    }
}
