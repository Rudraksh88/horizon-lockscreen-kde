// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Templates as T

// The macOS login window's user list: rows of a glass avatar and a name, three
// to a column, and further columns side by side. `users` holds objects with
// `name` (the login), `realName` and `icon`; picking one emits `chosen`.
Item {
    id: grid
    required property Backdrop backdrop
    property var users: []
    property string textFont: Qt.fontFamilies().includes("SF Pro Text") ? "SF Pro Text" : "Inter"
    property int perColumn: 3
    signal chosen(var user)
    implicitWidth: layout.implicitWidth
    implicitHeight: layout.implicitHeight

    function focusFirst(): void {
        if (repeater.count > 0) (repeater.itemAt(0) as Item).forceActiveFocus(Qt.TabFocusReason);
    }

    Grid {
        id: layout
        anchors.centerIn: parent
        flow: Grid.TopToBottom
        rows: Math.max(1, Math.min(grid.perColumn, grid.users.length))
        rowSpacing: 14
        columnSpacing: 36
        Repeater {
            id: repeater
            model: grid.users
            T.AbstractButton {
                id: row
                required property var modelData
                required property int index
                readonly property string displayName: modelData.realName || modelData.name
                implicitWidth: leftPadding + rightPadding + implicitContentWidth
                implicitHeight: 52
                leftPadding: 6
                rightPadding: 16
                hoverEnabled: true
                focusPolicy: Qt.StrongFocus
                Accessible.name: displayName
                contentItem: Row {
                    spacing: 14
                    Avatar {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 44
                        height: 44
                        backdrop: grid.backdrop
                        source: row.modelData.icon || ""
                        name: row.displayName
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.displayName
                        color: "white"
                        font { family: grid.textFont; pixelSize: 15; weight: Font.DemiBold }
                        textFormat: Text.PlainText
                        layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
                        layer.smooth: true
                        layer.effect: Vibrancy {
                            scene: grid.backdrop
                            lift: 0.7
                            darken: 0.46
                            probe: Qt.rect(-row.x - row.leftPadding - 58, -row.y, grid.width, grid.height)
                        }
                    }
                }
                background: Item {
                    // A squircle-cornered rectangle, on the menus' corner (Rancho's
                    // menu_squircle_k), not a capsule.
                    VibrantPill {
                        pillWidth: parent.width
                        pillHeight: parent.height
                        radius: 16
                        cornerExponent: KvantumStyle.cornerExponent
                        lift: row.down ? 0.2 : 0.14
                        opacity: row.hovered || row.visualFocus || row.down ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                    }
                }
                Keys.onUpPressed: if (index > 0) (repeater.itemAt(index - 1) as Item).forceActiveFocus(Qt.TabFocusReason)
                Keys.onDownPressed: if (index < repeater.count - 1) (repeater.itemAt(index + 1) as Item).forceActiveFocus(Qt.TabFocusReason)
                Keys.onLeftPressed: if (index >= grid.perColumn) (repeater.itemAt(index - grid.perColumn) as Item).forceActiveFocus(Qt.TabFocusReason)
                Keys.onRightPressed: if (index + grid.perColumn < repeater.count) (repeater.itemAt(index + grid.perColumn) as Item).forceActiveFocus(Qt.TabFocusReason)
                Keys.onReturnPressed: clicked()
                Keys.onEnterPressed: clicked()
                onClicked: grid.chosen(modelData)
            }
        }
    }
}
