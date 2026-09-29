// SPDX-License-Identifier: MIT
import QtQuick

Item {
    id: root
    property url wallpaperUrl

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#172f4b" }
            GradientStop { position: 0.5; color: "#507577" }
            GradientStop { position: 1; color: "#d6a989" }
        }
    }
    // Deliberately synthetic desktop, so the preview never captures private windows.
    Rectangle {
        width: parent.width * 1.3; height: parent.height * 1.15
        x: -parent.width * 0.3; y: parent.height * 0.38
        radius: width / 2; rotation: -24
        gradient: Gradient {
            GradientStop { position: 0; color: "#386776" }
            GradientStop { position: 0.7; color: "#112d4c" }
        }
    }
    Rectangle {
        width: parent.width * 1.2; height: parent.height * 0.9
        x: parent.width * 0.15; y: parent.height * 0.7
        radius: width / 2; rotation: -18
        gradient: Gradient {
            GradientStop { position: 0; color: "#233e5e" }
            GradientStop { position: 1; color: "#071a32" }
        }
    }
    Image {
        anchors.fill: parent
        source: root.wallpaperUrl
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
    }

    Rectangle {
        anchors { top: parent.top; left: parent.left; right: parent.right }
        height: 30; color: "#ad0d1724"
        Text {
            anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
            text: "Horizon   /   Desktop"; color: "#dbe5ef"; font.pixelSize: 11
        }
        Text {
            anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
            text: "Wednesday, September 30     21:41"; color: "#dbe5ef"; font.pixelSize: 11
        }
    }

    Rectangle {
        x: parent.width * 0.15; y: parent.height * 0.19
        width: parent.width * 0.48; height: parent.height * 0.57
        color: "#f0202c3e"; radius: 13; border.color: "#35b1c6d7"

        Row {
            x: 17; y: 16; spacing: 6
            Repeater {
                model: ["#d48784", "#dfbd7c", "#87b9a0"]
                Rectangle { required property color modelData; width: 9; height: 9; radius: 5; color: modelData }
            }
        }
        Text {
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 14 }
            text: "Files"; color: "#b9c9da"; font.pixelSize: 11
        }
        Rectangle { x: 0; y: 40; width: parent.width; height: 1; color: "#263e556b" }
        Column {
            x: 24; y: 64; spacing: 22
            Repeater {
                model: ["Home", "Documents", "Pictures", "Music"]
                Text { required property string modelData; text: modelData; font.pixelSize: 12; color: modelData === "Home" ? "#dceafa" : "#8599ae" }
            }
        }
        Grid {
            x: parent.width * 0.35; y: 67
            columns: 3; columnSpacing: 28; rowSpacing: 26
            Repeater {
                model: ["Projects", "Design", "Archive", "Wallpapers", "Notes", "Reference"]
                Column {
                    required property string modelData
                    spacing: 8; width: 54
                    Rectangle {
                        width: 44; height: 33; radius: 5
                        anchors.horizontalCenter: parent.horizontalCenter
                        color: "#7faec7"
                        Rectangle { y: -4; width: 19; height: 9; color: "#7faec7"; radius: 3 }
                        Rectangle { anchors { fill: parent; topMargin: 7 } radius: 4; color: "#a2c6d7" }
                    }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: parent.modelData; color: "#c6d3de"; font.pixelSize: 10 }
                }
            }
        }
    }

    Rectangle {
        x: parent.width * 0.59; y: parent.height * 0.33
        width: parent.width * 0.28; height: parent.height * 0.37
        radius: 13; color: "#f3e7e7dd"; border.color: "#70ffffff"
        Column {
            anchors { fill: parent; margins: 26 }
            spacing: 17
            Text { text: "A little room to think."; color: "#263e48"; font.pixelSize: 18; font.weight: Font.Medium }
            Text { text: "Let the desktop fall quiet."; color: "#5d7074"; font.pixelSize: 12 }
            Repeater {
                model: [0.88, 1.0, 0.72, 0.94, 0.55]
                Rectangle { required property real modelData; width: parent.width * modelData; height: 3; radius: 2; color: "#c3ccc7" }
            }
        }
    }
    Rectangle {
        anchors { bottom: parent.bottom; bottomMargin: 14; horizontalCenter: parent.horizontalCenter }
        width: 228; height: 49; color: "#80304052"; radius: 16; border.color: "#406c8599"
        Row {
            anchors.centerIn: parent; spacing: 12
            Repeater {
                model: ["#aac8d6", "#ccac91", "#a7b3d4", "#b0c9ac", "#b9a9c7"]
                Rectangle { required property color modelData; width: 29; height: 29; radius: 8; color: modelData }
            }
        }
    }
}
