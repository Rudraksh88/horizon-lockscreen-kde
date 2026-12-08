// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

// The Wi-Fi symbol by signal, as macOS's menu bar shows it: its dot and two
// arcs, the ones beyond the signal dimmed. Off is the slashed symbol;
// on without a connection, every part dimmed.
Item {
    id: glyph
    property bool active: true
    property bool connected: true
    // Signal strength, 0 to 100.
    property int strength: 100
    property real glyphHeight: 14
    readonly property int bars: !connected ? 0 : strength >= 67 ? 3 : strength >= 34 ? 2 : 1
    implicitWidth: whole.width
    implicitHeight: whole.height

    // Measures the frame the parts share.
    SymbolIcon { id: whole; name: "wifi"; glyphHeight: glyph.glyphHeight; visible: false }
    Repeater {
        model: glyph.active ? 3 : 0
        SymbolIcon {
            required property int index
            name: "wifi." + (index + 1)
            glyphHeight: glyph.glyphHeight
            opacity: index < glyph.bars ? 1 : 0.3
        }
    }
    SymbolIcon {
        id: slash
        visible: !glyph.active
        name: "wifi.slash"
        // The slash reaches below the arcs; the tops align.
        glyphHeight: glyph.glyphHeight * 53.304 / 46.762
    }
}
