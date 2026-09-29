// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Effects

Item {
    id: root
    property real progress: 0
    property real blurAmount: 0.8
    property real desktopScale: 0.94
    property bool arcEnabled: true
    property url wallpaperUrl
    property date now: new Date()
    property bool fixedTime: false
    property bool showForeground: true
    readonly property real uiProgress: Math.max(0, Math.min(1, (progress - 0.4) / 0.6))
    clip: true

    Timer {
        interval: 1000; repeat: true; running: !root.fixedTime
        onTriggered: root.now = new Date()
    }
    DesktopScene {
        id: desktop
        anchors.fill: parent
        wallpaperUrl: root.wallpaperUrl
        visible: false
        layer.enabled: true
    }
    MultiEffect {
        id: blurredDesktop
        anchors.fill: parent
        source: desktop
        visible: false
        layer.enabled: true
        blurEnabled: true
        blurMax: 48
        blur: root.blurAmount * root.progress
        autoPaddingEnabled: false
    }
    ShaderEffect {
        anchors.fill: parent
        property variant source: blurredDesktop
        property vector2d viewportSize: Qt.vector2d(width, height)
        property real progress: root.progress
        property real desktopScale: root.desktopScale
        property real arcEnabled: root.arcEnabled ? 1 : 0
        fragmentShader: "qrc:/horizon/shaders/transition.frag.qsb"
    }

    Item {
        anchors.fill: parent
        visible: root.showForeground
        opacity: root.uiProgress * root.uiProgress * (3 - 2 * root.uiProgress)
        transform: Translate { y: (1 - root.uiProgress) * 20 }

        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height * 0.235
            spacing: 6
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.fixedTime ? "21:41" : Qt.formatTime(root.now, "hh:mm")
                color: "#eef2f7"
                renderType: Text.NativeRendering
                font { family: "Inter Display"; styleName: "Light"; pixelSize: Math.min(root.height * 0.145, 112); weight: Font.Light; letterSpacing: -4 }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.fixedTime ? "Wednesday, September 30" : Qt.formatDate(root.now, "dddd, MMMM d")
                color: "#97a6ba"
                font { family: "Inter"; pixelSize: Math.max(12, root.height * 0.021) }
            }
        }

        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height * 0.58
            spacing: 14
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Welcome back"; color: "#c6d0df"
                font { family: "Inter"; pixelSize: 14; weight: Font.Medium }
            }
            // A visual placeholder, deliberately not an authentication field.
            Rectangle {
                width: 270; height: 44; radius: 22
                color: "#141e2d"; border.color: "#33445a"
                Text {
                    anchors { left: parent.left; leftMargin: 20; verticalCenter: parent.verticalCenter }
                    text: "Password"; color: "#8493a8"; font.pixelSize: 12
                }
                Rectangle {
                    anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    width: 32; height: 32; radius: 16; color: "#25354b"
                    Text { anchors.centerIn: parent; text: "→"; color: "#c2d2e7"; font.pixelSize: 18 }
                }
            }
        }
        Text {
            anchors { bottom: parent.bottom; bottomMargin: 28; horizontalCenter: parent.horizontalCenter }
            text: "A MOMENT OF STILLNESS"; color: "#52627a"
            font { family: "Inter"; pixelSize: 9; letterSpacing: 3 }
        }
    }
}
