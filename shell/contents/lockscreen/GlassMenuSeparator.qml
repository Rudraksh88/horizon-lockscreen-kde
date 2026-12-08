// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Templates as T

// A GlassMenu separator: the theme's line, inset from the body's sides. It
// hides with `shown`, taking no room.
T.MenuSeparator {
    property bool shown: true
    visible: shown
    implicitWidth: 120
    implicitHeight: shown ? KvantumStyle.separatorHeight : 0
    padding: 0
    contentItem: Item {
        Rectangle {
            x: 17
            width: parent.width - 33
            anchors.verticalCenter: parent.verticalCenter
            height: KvantumStyle.separatorThickness
            color: KvantumStyle.separatorColor
        }
    }
}
