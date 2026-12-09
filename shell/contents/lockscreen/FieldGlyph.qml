// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Shapes

// Vector glyphs for the password field, drawn in a 20 px box and scaled, after
// the Stacks grid's search field (svelte-dock stacks/ui/surfaces/HeaderGlyph.qml):
// submit is its clear icon's disc with a right arrow cut out in place of the
// cross (an even-odd path).
Item {
    id: glyph
    property string kind: "submit"
    property color color: Qt.rgba(1, 1, 1, 0.92)
    implicitWidth: 20
    implicitHeight: 20
    Shape {
        width: 20; height: 20
        anchors.centerIn: parent
        scale: Math.min(glyph.width, glyph.height) / 20
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            strokeWidth: -1
            fillColor: glyph.color
            fillRule: ShapePath.OddEvenFill
            PathSvg {
                path: "M 10 1.3135 C 5.202 1.3135 1.3135 5.202 1.3135 10 C 1.3135 14.798 5.202 18.6865 10 18.6865 "
                    + "C 14.798 18.6865 18.6865 14.798 18.6865 10 C 18.6865 5.202 14.798 1.3135 10 1.3135 Z "
                    + "M 5.5 9.05 L 10.863 9.05 L 9.156 7.344 L 10.5 6 L 14.5 10 L 10.5 14 L 9.156 12.656 "
                    + "L 10.863 10.95 L 5.5 10.95 Z"
            }
        }
    }
}
