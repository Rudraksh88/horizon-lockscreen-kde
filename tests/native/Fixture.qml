// SPDX-License-Identifier: MIT
import QtQuick
import QtQml.Models

Instantiator {
    model: Qt.application.screens
    delegate: Window {
        id: window
        required property var modelData
        required property int index
        screen: modelData
        x: modelData.virtualX; y: modelData.virtualY
        width: screen.width; height: screen.height
        visible: true
        Component.onCompleted: Qt.callLater(() => window.showFullScreen())
        color: index === 0 ? "#4075a5" : "#b2654b"
        title: "Horizon compositor test " + (index + 1)
        Column {
            anchors.centerIn: parent
            spacing: 28
            Text { text: "OUTPUT " + (window.index + 1); color: "white"; font.pixelSize: 42 }
            Text { text: "Native compositor test"; color: "#cce5efff"; font.pixelSize: 22 }
            Row {
                spacing: 10
                Repeater {
                    model: 8
                    Rectangle { required property int index; width: 26; height: 100; color: index % 2 ? "#eff3f8" : "#152941" }
                }
            }
        }
    }
}
