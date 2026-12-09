// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

// The input menu: the current keyboard layout's short name and the keyboard
// symbol; its menu picks a layout, and shows the on-screen keyboard where one
// is installed. The greeter supplies the layouts, as objects with `shortName`
// and `longName`.
TrayButton {
    id: tray
    property var layouts: []
    property int current: 0
    property bool virtualKeyboardAvailable: false
    signal layoutChosen(int index)
    signal virtualKeyboardRequested()
    readonly property var currentLayout: layouts.length > current && current >= 0 ? layouts[current] : null

    label: currentLayout ? String(currentLayout.shortName || "").toUpperCase() : ""
    Accessible.name: qsTr("Input source: %1").arg(currentLayout ? currentLayout.longName : "")

    SymbolIcon { name: "keyboard"; glyphHeight: 12 }

    menu: GlassMenu {
        id: menu
        backdrop: tray.backdrop
        indent: 2
        Instantiator {
            model: tray.layouts
            delegate: GlassMenuItem {
                required property var modelData
                required property int index
                text: modelData.longName || modelData.shortName
                checkable: true
                checked: index === tray.current
                onTriggered: tray.layoutChosen(index)
            }
            onObjectAdded: (index, object) => menu.insertItem(index, object)
            onObjectRemoved: (index, object) => menu.removeItem(object)
        }
        GlassMenuSeparator { shown: tray.virtualKeyboardAvailable }
        GlassMenuItem {
            text: qsTr("Show On-Screen Keyboard")
            shown: tray.virtualKeyboardAvailable
            onTriggered: tray.virtualKeyboardRequested()
        }
    }
}
