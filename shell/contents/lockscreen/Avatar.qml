// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

// A user's picture, or their initial, on a circular pill of glass (GlassDisc,
// the Glass Tray Control Center's disc). The picture sits inside the pill's
// rim; the initial is vibrant, light added to the glass.
GlassDisc {
    id: avatar
    property string source: ""
    property string name: ""
    property string fontFamily: Qt.fontFamilies().includes("SF Pro Display") ? "SF Pro Display" : "Inter Display"
    // How far it is from where it will rest, while it slides in (Vibrancy.settle).
    property vector2d settle: Qt.vector2d(0, 0)
    width: 64
    height: 64

    Image {
        id: face
        anchors { fill: parent; margins: 2 }
        source: avatar.source.length === 0 ? "" : avatar.source.startsWith("/") ? "file://" + avatar.source : avatar.source
        sourceSize: Qt.size(width * 2, height * 2)
        fillMode: Image.PreserveAspectCrop
        visible: !avatar.glass && status === Image.Ready
        layer.enabled: avatar.glass
    }
    MultiEffect {
        anchors.fill: face
        source: face
        visible: avatar.glass && face.status === Image.Ready
        maskEnabled: true
        maskSource: faceMask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1
    }
    Item {
        id: faceMask
        anchors.fill: face
        visible: false
        layer.enabled: avatar.glass
        layer.smooth: true
        Rectangle { anchors.fill: parent; radius: width / 2 }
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
