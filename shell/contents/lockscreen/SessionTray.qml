// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

// The login window's desktop session: the chosen session's name, and a menu
// of the installed ones (Plasma, Hyprland and so on). `sessions` is SDDM's
// session model, whose rows have `name`.
TrayButton {
    id: tray
    property var sessions: null
    property int current: 0
    property string currentName: ""
    signal sessionChosen(int index)
    visible: sessions !== null && names.count > 1
    label: currentName
    Accessible.name: qsTr("Desktop session: %1").arg(currentName)

    // The model's names, row by row.
    Instantiator {
        id: names
        model: tray.sessions
        delegate: QtObject {
            required property int index
            required property string name
            readonly property bool chosen: index === tray.current
            onChosenChanged: if (chosen) tray.currentName = name
            Component.onCompleted: if (chosen) tray.currentName = name
        }
    }

    menu: GlassMenu {
        id: menu
        backdrop: tray.backdrop
        GlassMenuItem { heading: true; text: qsTr("Desktop Session") }
        Instantiator {
            model: tray.sessions
            delegate: GlassMenuItem {
                required property int index
                required property string name
                text: name
                checkable: true
                checked: index === tray.current
                onTriggered: {
                    checked = Qt.binding(() => index === tray.current);
                    tray.sessionChosen(index);
                }
            }
            onObjectAdded: (index, object) => menu.insertItem(index + 1, object)
            onObjectRemoved: (index, object) => menu.removeItem(object)
        }
    }
}
