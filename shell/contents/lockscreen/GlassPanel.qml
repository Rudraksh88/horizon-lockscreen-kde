// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick

// A rounded pane of liquid glass. Its children sit on the glass.
Item {
    id: pane
    // A window-sized texture of what lies behind the greeter, usually blurred.
    required property Backdrop backdrop
    property real radius: height / 2
    property real bevel: Math.min(radius, 16)
    property real refraction: 8
    property real frost: 0.08
    property real rim: 0.55
    property real shadow: 0.2
    readonly property real shadowMargin: 14
    readonly property bool glass: GraphicsInfo.api !== GraphicsInfo.Software

    ShaderEffect {
        // Extends past the pane to leave room for the shadow.
        anchors { fill: parent; margins: -pane.shadowMargin }
        visible: pane.glass
        readonly property Item source: pane.backdrop
        readonly property real shift: pane.backdrop.shift
        readonly property vector2d effectSize: Qt.vector2d(width, height)
        readonly property vector2d windowSize: Qt.vector2d(Window.width, Window.height)
        readonly property real margin: pane.shadowMargin
        readonly property real radius: pane.radius
        readonly property real bevel: pane.bevel
        readonly property real refraction: pane.refraction
        readonly property real frost: pane.frost
        readonly property real rim: pane.rim
        readonly property real shadow: pane.shadow
        // OpenGL's window coordinates start at the bottom.
        readonly property real flipY: GraphicsInfo.api === GraphicsInfo.OpenGL ? 1 : 0
        fragmentShader: Qt.resolvedUrl("glass.frag.qsb")
    }
    Rectangle {
        anchors.fill: parent
        visible: !pane.glass
        radius: pane.radius
        color: Qt.rgba(1, 1, 1, 0.16)
        border.color: Qt.rgba(1, 1, 1, 0.34)
    }
}
