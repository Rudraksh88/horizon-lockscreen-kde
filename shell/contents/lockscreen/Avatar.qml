// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

// A user's picture, or their initial, on a circular pill of glass (GlassDisc,
// the Glass Tray Control Center's disc). The picture sits inside a ring of
// the glass; the initial is vibrant, light added to the glass.
GlassDisc {
    id: avatar
    property string source: ""
    property string name: ""
    property string fontFamily: Qt.fontFamilies().includes("SF Pro Display") ? "SF Pro Display" : "Inter Display"
    // How far it is from where it will rest, while it slides in (Vibrancy.settle).
    property vector2d settle: Qt.vector2d(0, 0)
    width: 64
    height: 64

    // The picture inside the disc's glass ring: 4 px at the login's 64, in
    // proportion for the user list's smaller discs.
    readonly property real ring: Math.max(2, Math.round(width * 4 / 64))
    readonly property real dpr: Window.window ? Window.window.devicePixelRatio : Screen.devicePixelRatio
    // The share of the picture the circle shows, in from its edges.
    readonly property real zoom: 0.94
    Image {
        id: face
        anchors { fill: parent; margins: avatar.ring }
        source: avatar.source.length === 0 ? "" : avatar.source.startsWith("/") ? "file://" + avatar.source : avatar.source
        // Loaded cropped square, its middle at the circle's size in device
        // pixels, so it fills the circle whatever its shape, drawn one to one.
        sourceSize: Qt.size(Math.ceil(width * avatar.dpr / avatar.zoom), Math.ceil(height * avatar.dpr / avatar.zoom))
        fillMode: Image.PreserveAspectCrop
        smooth: true
        mipmap: true
        visible: !avatar.glass && status === Image.Ready
    }
    // In an exact, antialiased circle (avatar-photo.frag).
    ShaderEffect {
        // Room past the circle for its antialiased edge.
        readonly property real padding: 2
        anchors { fill: face; margins: -padding }
        visible: avatar.glass && face.status === Image.Ready
        readonly property Image source: face
        readonly property vector2d itemSize: Qt.vector2d(width, height)
        readonly property real zoom: avatar.zoom
        fragmentShader: Qt.resolvedUrl("avatar-photo.frag.qsb")
    }
    Text {
        anchors.centerIn: parent
        visible: face.status !== Image.Ready
        text: (avatar.name || "?").charAt(0).toUpperCase()
        color: "white"
        font { family: avatar.fontFamily; pixelSize: Math.round(avatar.height * 0.42); weight: Font.Medium }
        layer.enabled: avatar.glass
        layer.smooth: true
        layer.effect: Vibrancy {
            scene: avatar.backdrop
            settle: avatar.settle
            lift: 0.7
            darken: 0.42
        }
    }
}
