// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: root
    required property string label
    property string displayValue: slider.value.toFixed(2)
    property alias from: slider.from
    property alias to: slider.to
    property alias value: slider.value
    property alias stepSize: slider.stepSize
    signal moved(real value)
    spacing: 4

    RowLayout {
        Layout.fillWidth: true
        Label { text: root.label; color: "#cad2de"; font.pixelSize: 12; Layout.fillWidth: true }
        Label { text: root.displayValue; color: "#8294ab"; font.pixelSize: 12 }
    }
    Slider {
        id: slider
        Layout.fillWidth: true
        implicitHeight: 24
        onMoved: root.moved(value)
        Accessible.name: root.label
    }
}
