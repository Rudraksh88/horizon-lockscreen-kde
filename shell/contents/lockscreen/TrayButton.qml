// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Templates as T

// A status item in the greeter's menu bar: an optional label and its glyphs,
// vibrant as macOS's menu bar draws them (Vibrancy: plus-lighter, white light
// added to the wallpaper, or darkened over a light one), lit by a vibrant pill
// while hovered or while its menu is open. Clicking opens `menu` below it.
T.AbstractButton {
    id: button
    // The greeter's blurred backdrop: the vibrancy judges it, the menu shows it.
    required property Backdrop backdrop
    // The menu bar: every item judges the backdrop across all of it, so all
    // of them lighten or all darken.
    property Item probeItem: null
    readonly property rect probeRect: {
        if (!probeItem) return Qt.rect(0, 0, 0, 0);
        void Window.width;
        void Window.height;
        void probeItem.width;
        void probeItem.height;
        const at = probeItem.mapToItem(null, 0, 0);
        return Qt.rect(at.x, at.y, probeItem.width, probeItem.height);
    }
    property GlassMenu menu: null
    property string label: ""
    property string fontFamily: Qt.fontFamilies().includes("SF Pro Text") ? "SF Pro Text" : "Inter"
    default property alias glyphs: glyphRow.data
    readonly property bool menuOpen: menu !== null && menu.visible
    signal menuClosed()

    implicitWidth: leftPadding + rightPadding + implicitContentWidth
    implicitHeight: 26
    leftPadding: 9
    rightPadding: 9
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.role: Accessible.ButtonMenu

    contentItem: Row {
        spacing: 6
        layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
        layer.smooth: true
        layer.effect: Vibrancy {
            scene: button.backdrop
            lift: 0.92
            darken: 0.7
            windowProbe: button.probeItem !== null
            probe: button.probeItem ? button.probeRect : Qt.rect(0, 0, width, height)
            // A low battery's red and amber.
            keepColour: true
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: button.label.length > 0
            text: button.label
            color: "white"
            font { family: button.fontFamily; pixelSize: 14; weight: Font.Medium }
            textFormat: Text.PlainText
        }
        Row {
            id: glyphRow
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5
        }
    }
    background: Item {
        implicitHeight: 26
        VibrantPill {
            pillWidth: parent.width
            pillHeight: parent.height
            lift: button.down || button.menuOpen ? 0.2 : 0.14
            opacity: button.hovered || button.menuOpen || button.visualFocus || button.down ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
        }
    }

    onClicked: {
        if (!menu) return;
        if (menu.visible) menu.close();
        else menu.open();
    }
    function adopt(): void {
        if (!menu) return;
        menu.parent = button;
        menu.y = Qt.binding(() => button.height + 6);
        // The button toggles its own menu: a press on it must not close the
        // menu first and reopen it on release.
        menu.closePolicy = T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutsideParent;
    }
    onMenuChanged: adopt()
    Component.onCompleted: adopt()
    Connections {
        target: button.menu
        function onClosed(): void { button.menuClosed(); }
    }
}
