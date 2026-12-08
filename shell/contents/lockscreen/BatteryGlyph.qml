// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

// A battery as macOS's menu bar draws it: SF Symbols' empty battery, filled in
// proportion to the charge rather than in steps, with a bolt cut into the fill
// while charging.
Item {
    id: glyph
    property real percent: 100
    property bool charging: false
    property real glyphHeight: 12.5
    // The fill's box in the symbol's frame: battery.100percent's inner bar.
    readonly property rect fillBox: Qt.rect(0.0894, 0.1947, 0.7183, 0.6113)
    readonly property string badge: charging ? "bolt.fill" : ""
    implicitWidth: outline.width
    implicitHeight: outline.height

    SymbolIcon {
        id: outline
        name: "battery.0percent"
        glyphHeight: glyph.glyphHeight
    }
    Item {
        id: fill
        x: outline.width * glyph.fillBox.x
        y: outline.height * glyph.fillBox.y
        width: outline.width * glyph.fillBox.width
        height: outline.height * glyph.fillBox.height
        layer.enabled: glyph.badge.length > 0
        layer.effect: MultiEffect {
            maskEnabled: true
            maskInverted: true
            maskSource: knockout
            maskThresholdMin: 0.3
            maskSpreadAtMin: 0.4
        }
        Rectangle {
            width: Math.max(height * 0.5, parent.width * Math.min(100, Math.max(0, glyph.percent)) / 100)
            height: parent.height
            radius: height * 0.24
            color: "white"
        }
    }
    // Room cut round the badge, so it reads against the fill.
    Item {
        id: knockout
        x: fill.x
        y: fill.y
        width: fill.width
        height: fill.height
        visible: false
        layer.enabled: glyph.badge.length > 0
        SymbolIcon {
            anchors.centerIn: parent
            name: glyph.badge
            glyphHeight: badgeIcon.glyphHeight + 2.5
        }
    }
    SymbolIcon {
        id: badgeIcon
        anchors.centerIn: fill
        visible: glyph.badge.length > 0
        name: glyph.badge
        glyphHeight: Math.round(glyph.glyphHeight * 0.82)
    }
}
