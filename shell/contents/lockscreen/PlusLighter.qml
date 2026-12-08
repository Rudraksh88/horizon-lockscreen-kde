// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

// plus-lighter as a layer effect (plus-lighter.frag): the item's coverage adds
// `intensity` of white light to what lies behind it, tinted by it. For text
// on dark glass, where Vibrancy's darkening never applies. Draw the item in
// white; `source` is its layer.
ShaderEffect {
    property real intensity: 0.5
    fragmentShader: Qt.resolvedUrl("plus-lighter.frag.qsb")
}
