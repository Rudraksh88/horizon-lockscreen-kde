// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

// An SF Symbol from icons/, white, sized by the glyph's visible height: the
// build frames each symbol tightly (scripts/symbols.py).
Image {
    id: icon
    property string name: ""
    property real glyphHeight: 16
    readonly property real aspect: implicitHeight > 0 ? implicitWidth / implicitHeight : 1
    // Whole device pixels, rasterised at exactly that size and drawn one to
    // one, so the outline is never resampled.
    // The window's own ratio: on Wayland at a fractional scale the screen
    // reports the output's whole-number scale instead.
    readonly property real dpr: Window.window ? Window.window.devicePixelRatio : Screen.devicePixelRatio
    readonly property int pixelHeight: Math.max(1, Math.round(glyphHeight * dpr))
    readonly property int pixelWidth: Math.max(1, Math.round(pixelHeight * aspect))
    source: name.length > 0 ? Qt.resolvedUrl("icons/" + name + ".svg") : ""
    height: pixelHeight / dpr
    width: pixelWidth / dpr
    sourceSize.height: pixelHeight
    fillMode: Image.Stretch
    smooth: true
    asynchronous: false
}
