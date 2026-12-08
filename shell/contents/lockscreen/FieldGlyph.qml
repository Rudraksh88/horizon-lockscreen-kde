// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

// The password field's submit glyph, drawn in a 20 px box and scaled: SF
// Symbols' arrow.right.circle.fill, the disc of the Stacks grid's search field
// clear button (svelte-dock stacks/ui/surfaces/HeaderGlyph.qml) with a right
// arrow cut out. `color` only lends its opacity: the field's contents are
// vibrant, white light added to the glass.
Item {
    id: glyph
    property string kind: "submit"
    property color color: Qt.rgba(1, 1, 1, 0.92)
    implicitWidth: 20
    implicitHeight: 20
    SymbolIcon {
        anchors.centerIn: parent
        name: "arrow.right.circle.fill"
        // The disc's diameter, 17.4 of the 20 px box.
        glyphHeight: Math.min(glyph.width, glyph.height) * 0.87
        opacity: glyph.color.a
    }
}
