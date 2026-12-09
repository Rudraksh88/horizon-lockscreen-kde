// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

// The battery as the Zephyr icon theme draws it (battery/): the charge in
// steps of ten, with a bolt while charging, red when nearly empty and amber
// when low. Every icon shares one 291 x 200 canvas with the battery, 120 high,
// in its middle, so the glyph is framed to the battery's width and the
// canvas's height and never shifts as the icon changes. The colours survive
// the menu bar's vibrancy (BatteryTray keeps them).
Item {
    id: glyph
    property real percent: 100
    property bool charging: false
    // The canvas's height: the theme's 22 px status icons.
    property real iconHeight: 22
    readonly property int level: Math.round(Math.min(100, Math.max(0, percent)) / 10) * 10
    readonly property string name: "battery-" + String(level).padStart(3, "0") + (charging ? "-charging" : "")
    // In whole device pixels, rasterised at exactly that size, so the outline
    // stays crisp at any scale.
    readonly property real dpr: Window.window ? Window.window.devicePixelRatio : Screen.devicePixelRatio
    readonly property int pixelHeight: Math.max(1, Math.round(iconHeight * dpr))
    readonly property int pixelWidth: Math.round(pixelHeight * 291 / 200)
    // The battery spans x 17 to 273 of the canvas's 291.
    implicitWidth: Math.round(pixelWidth * 256 / 291) / dpr
    implicitHeight: pixelHeight / dpr

    Image {
        id: icon
        x: -Math.round(glyph.pixelWidth * 17 / 291) / glyph.dpr
        width: glyph.pixelWidth / glyph.dpr
        height: glyph.pixelHeight / glyph.dpr
        source: Qt.resolvedUrl("battery/" + glyph.name + ".svg")
        sourceSize: Qt.size(glyph.pixelWidth, glyph.pixelHeight)
        smooth: true
        asynchronous: false
    }
}
