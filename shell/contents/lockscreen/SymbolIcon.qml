// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

// An SF Symbol from icons/, white, sized by the glyph's visible height: the
// build frames each symbol tightly (scripts/symbols.py).
Image {
    id: icon
    property string name: ""
    property real glyphHeight: 16
    readonly property real aspect: implicitHeight > 0 ? implicitWidth / implicitHeight : 1
    source: name.length > 0 ? Qt.resolvedUrl("icons/" + name + ".svg") : ""
    height: glyphHeight
    width: Math.round(glyphHeight * aspect * 4) / 4
    // Rasterised at the screen's density, so the outline stays crisp.
    sourceSize.height: Math.ceil(glyphHeight * Screen.devicePixelRatio)
    fillMode: Image.PreserveAspectFit
    smooth: true
    asynchronous: false
}
