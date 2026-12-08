// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

// Text cast in liquid glass.
Item {
    id: glass
    // Window-sized textures of what lies behind the greeter, blurred and not.
    required property Backdrop backdrop
    required property Item clearBackdrop
    property alias text: glyphs.text
    property alias font: glyphs.font
    // How far in from the outline the glass rounds off to its flat top.
    property real bevel: Math.max(1.5, glyphs.font.pixelSize * 0.02)
    // How far the steepest glass bends the backdrop, and how much more blue
    // bends than red there, as a share of it.
    property real refraction: glyphs.font.pixelSize * 0.1
    property real dispersion: 0.6
    // How much of the backdrop shows through blurred, from 0 to 1.
    property real blur: 0.8
    // How much light the glass adds to what it shows, as plusLighter adds it,
    // and how much it saturates the colours beneath first.
    property real lift: 0.22
    property real saturation: 1.16
    // The specular rim's strength, and the dark outline's.
    property real rim: 0.5
    property real outline: 0.13
    // A very soft drop shadow beneath the glass: its opacity, its blur's
    // deviation, and how far down it falls.
    property real shadow: 0.25
    property real shadowBlur: glyphs.font.pixelSize * 0.08
    property real shadowOffset: glyphs.font.pixelSize * 0.055
    // A vertical fade across the glass, as GlassClock wipes a digit: opacity
    // rises from 0 at y = rampFrom to 1 at y = rampTo, in this item's
    // coordinates, along smootherstep. Off, the glass is opaque.
    property bool ramped: false
    property real rampFrom: 0
    property real rampTo: 1
    readonly property bool effects: GraphicsInfo.api !== GraphicsInfo.Software
    // The field's deviation: the distance it resolves reaches 3 sigma, past the
    // bevel. The fine field's reaches past the rim at its widest, and turns only
    // a pixel or two from a corner.
    readonly property real sigma: Math.max(0.75, bevel * 0.5)
    readonly property real sigmaFine: Math.max(0.5, bevel * 0.27)
    // Room around the glyphs for the field to fall off, and for the outline and shadow.
    readonly property real pad: Math.ceil(Math.max(glyphs.font.pixelSize * 0.12, 3 * sigma + 3))
    // Room around the glyphs for the shadow's blur to fall off.
    readonly property real shadowMargin: Math.ceil(3 * shadowBlur + Math.abs(shadowOffset) + 2)
    implicitWidth: glyphs.implicitWidth - 2 * pad
    implicitHeight: glyphs.implicitHeight - 2 * pad

    // The glyph coverage. With effects, it is only a mask for the glass.
    Text {
        id: glyphs
        x: -glass.pad
        y: -glass.pad
        padding: glass.pad
        color: "white"
        // Exact outlines: distance-field text facets curves this large, and
        // its subpixel antialiasing fringes them, which the rim would trace.
        renderType: glass.effects ? Text.CurveRendering : Text.QtRendering
        opacity: glass.effects ? 1 : 0.92
        visible: !glass.effects
        layer.enabled: glass.effects
        layer.smooth: true
    }
    // The coverage, blurred along each axis in turn, broadly and finely. Half
    // floats keep its gentle slopes smooth enough to differentiate.
    ShaderEffect {
        id: across
        x: glyphs.x
        y: glyphs.y
        width: glyphs.width
        height: glyphs.height
        visible: false
        layer.enabled: glass.effects
        layer.smooth: true
        layer.format: ShaderEffectSource.RGBA16F
        readonly property Item source: glyphs
        readonly property vector2d stride: Qt.vector2d(glass.sigma / 4 / width, 0)
        fragmentShader: Qt.resolvedUrl("glass-field.frag.qsb")
    }
    ShaderEffect {
        id: blurred
        x: glyphs.x
        y: glyphs.y
        width: glyphs.width
        height: glyphs.height
        visible: false
        layer.enabled: glass.effects
        layer.smooth: true
        layer.format: ShaderEffectSource.RGBA16F
        readonly property Item source: across
        readonly property vector2d stride: Qt.vector2d(0, glass.sigma / 4 / height)
        fragmentShader: Qt.resolvedUrl("glass-field.frag.qsb")
    }
    ShaderEffect {
        id: fineAcross
        x: glyphs.x
        y: glyphs.y
        width: glyphs.width
        height: glyphs.height
        visible: false
        layer.enabled: glass.effects
        layer.smooth: true
        layer.format: ShaderEffectSource.RGBA16F
        readonly property Item source: glyphs
        readonly property vector2d stride: Qt.vector2d(glass.sigmaFine / 4 / width, 0)
        fragmentShader: Qt.resolvedUrl("glass-field.frag.qsb")
    }
    ShaderEffect {
        id: fineBlurred
        x: glyphs.x
        y: glyphs.y
        width: glyphs.width
        height: glyphs.height
        visible: false
        layer.enabled: glass.effects
        layer.smooth: true
        layer.format: ShaderEffectSource.RGBA16F
        readonly property Item source: fineAcross
        readonly property vector2d stride: Qt.vector2d(0, glass.sigmaFine / 4 / height)
        fragmentShader: Qt.resolvedUrl("glass-field.frag.qsb")
    }
    // The drop shadow: the coverage blurred widely along each axis in turn,
    // then tinted, in layers that render only when the text changes. Taps a
    // device pixel or less apart cover every stroke; the second pass reads the
    // smooth first, and so needs little resolution.
    readonly property int shadowTaps: Math.min(64, Math.ceil(3 * shadowBlur * Screen.devicePixelRatio))
    ShaderEffect {
        id: shadowAcross
        x: glyphs.x - glass.shadowMargin
        y: glyphs.y - glass.shadowMargin
        width: glyphs.width + 2 * glass.shadowMargin
        height: glyphs.height + 2 * glass.shadowMargin
        visible: false
        layer.enabled: glass.effects && glass.shadow > 0
        layer.smooth: true
        layer.format: ShaderEffectSource.RGBA16F
        readonly property Item source: glyphs
        readonly property vector2d stride: Qt.vector2d(3 * glass.shadowBlur / glass.shadowTaps / glyphs.width, 0)
        readonly property real taps: glass.shadowTaps
        readonly property vector2d origin: Qt.vector2d(-glass.shadowMargin / glyphs.width, -glass.shadowMargin / glyphs.height)
        readonly property vector2d extent: Qt.vector2d(width / glyphs.width, height / glyphs.height)
        readonly property vector4d tint: Qt.vector4d(1, 1, 1, 1)
        readonly property real rampOn: 0
        readonly property real rampFrom: 0
        readonly property real rampTo: 1
        readonly property real rampOrigin: 0
        readonly property vector2d size: Qt.vector2d(width, height)
        fragmentShader: Qt.resolvedUrl("glass-shadow.frag.qsb")
    }
    ShaderEffect {
        x: shadowAcross.x
        y: shadowAcross.y + glass.shadowOffset
        width: shadowAcross.width
        height: shadowAcross.height
        visible: glass.effects && glass.shadow > 0
        layer.enabled: visible
        layer.smooth: true
        layer.format: ShaderEffectSource.RGBA16F
        layer.textureSize: Qt.size(Math.ceil(width / 2), Math.ceil(height / 2))
        readonly property Item source: shadowAcross
        readonly property vector2d stride: Qt.vector2d(0, 3 * glass.shadowBlur / glass.shadowTaps / height)
        readonly property real taps: glass.shadowTaps
        readonly property vector2d origin: Qt.vector2d(0, 0)
        readonly property vector2d extent: Qt.vector2d(1, 1)
        readonly property vector4d tint: Qt.vector4d(0, 0, 0, glass.shadow)
        // The casting glyphs' ramp: the shadow here fell from shadowOffset above.
        readonly property real rampOn: glass.ramped ? 1 : 0
        readonly property real rampFrom: glass.rampFrom
        readonly property real rampTo: glass.rampTo
        readonly property real rampOrigin: glass.pad + glass.shadowMargin
        readonly property vector2d size: Qt.vector2d(width, height)
        fragmentShader: Qt.resolvedUrl("glass-shadow.frag.qsb")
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
        readonly property Item field: blurred
        readonly property Item fine: fineBlurred
        readonly property vector2d effectSize: Qt.vector2d(width, height)
        readonly property vector2d windowSize: Qt.vector2d(Window.width, Window.height)
        readonly property real sigma: glass.sigma
        readonly property real sigmaFine: glass.sigmaFine
        readonly property real bevel: glass.bevel
        readonly property real refraction: glass.refraction
        readonly property real dispersion: glass.dispersion
        readonly property real blur: Math.min(1, Math.max(0, glass.blur))
        readonly property real lift: glass.lift
        readonly property real saturation: glass.saturation
        readonly property real rim: glass.rim
        readonly property real outline: glass.outline
        // OpenGL's window coordinates start at the bottom.
        readonly property real flipY: GraphicsInfo.api === GraphicsInfo.OpenGL ? 1 : 0
        readonly property real rampOn: glass.ramped ? 1 : 0
        readonly property real rampFrom: glass.rampFrom
        readonly property real rampTo: glass.rampTo
        readonly property real rampOrigin: glass.pad
        fragmentShader: Qt.resolvedUrl("glass-text.frag.qsb")
    }
}
