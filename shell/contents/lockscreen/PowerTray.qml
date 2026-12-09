// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

// The power menu. `actions` lists its rows in order as objects with `text` and
// `id`; an object with `separator` set draws a line. Choosing one emits
// `triggered` with its id. The greeter offers what its session allows.
TrayButton {
    id: tray
    property var actions: []
    signal triggered(string id)
    // A narrow glyph: a little more room either side, for its pill.
    leftPadding: 13
    rightPadding: 13
    visible: actions.length > 0
    Accessible.name: qsTr("Power")

    SymbolIcon { name: "power"; glyphHeight: 14.5 }

    menu: GlassMenu {
        id: menu
        backdrop: tray.backdrop
        Instantiator {
            model: tray.actions
            delegate: GlassMenuItem {
                required property var modelData
                separator: modelData.separator === true
                text: modelData.text || ""
                onTriggered: tray.triggered(modelData.id)
            }
            onObjectAdded: (index, object) => menu.insertItem(index, object)
            onObjectRemoved: (index, object) => menu.removeItem(object)
        }
    }
}
